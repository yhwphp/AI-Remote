#include "RemoteAudio.h"
#include <AudioUnit/AudioUnit.h>
#include <CoreAudio/CoreAudio.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// One producer (Bluetooth on the main queue), one real-time consumer (AUHAL).
// Each take gets a fresh queue. No allocations, locks or device queries in render.
enum { capacity = 1 << 18 };
struct RemoteAudio {
    AudioUnit unit;
    AudioDeviceID device;
    uint32_t inputRate, outputRate, phase;
    float previous;
    bool initialized, started, havePrevious;
    _Atomic uint32_t head, tail;
    float samples[capacity];
};

static bool getProperty(AudioObjectID object, uint32_t selector, void *out, UInt32 size) {
    AudioObjectPropertyAddress a = {selector, kAudioObjectPropertyScopeGlobal,
                                    kAudioObjectPropertyElementMain};
    return AudioObjectGetPropertyData(object, &a, 0, NULL, &size, out) == noErr;
}

static bool validDevice(AudioDeviceID device, uint32_t rate) {
    if (!device) return false;
    CFStringRef uid = NULL;
    if (!getProperty(device, kAudioDevicePropertyDeviceUID, &uid, sizeof(uid)) || !uid) return false;
    bool matches = CFEqual(uid, CFSTR("BlackHole2ch_UID"));
    CFRelease(uid);
    if (!matches) return false;
    const uint32_t defaults[] = { kAudioHardwarePropertyDefaultInputDevice,
        kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice };
    for (int i = 0; i < 3; ++i) {
        AudioDeviceID current = 0;
        if (!getProperty(kAudioObjectSystemObject, defaults[i], &current, sizeof(current))
            || current == device) return false;
    }
    UInt32 alive = 0;
    Float64 hz = 0;
    return getProperty(device, kAudioDevicePropertyDeviceIsAlive, &alive, sizeof(alive)) && alive
        && getProperty(device, kAudioDevicePropertyNominalSampleRate, &hz, sizeof(hz)) && hz == rate;
}

static OSStatus render(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 frames, AudioBufferList *buffers) {
    (void)flags; (void)time; (void)bus;
    RemoteAudio *r = context;
    if (!buffers || buffers->mNumberBuffers != 1 || !buffers->mBuffers[0].mData ||
        buffers->mBuffers[0].mDataByteSize / (2 * sizeof(float)) < frames) return kAudio_ParamError;
    float *out = buffers->mBuffers[0].mData;
    uint32_t tail = atomic_load_explicit(&r->tail, memory_order_relaxed);
    uint32_t available = atomic_load_explicit(&r->head, memory_order_acquire) - tail;
    uint32_t n = frames < available ? frames : available;
    for (uint32_t i = 0; i < n; ++i)
        out[2*i] = out[2*i+1] = r->samples[(tail+i) & (capacity-1)];
    memset(out + 2*n, 0, (frames-n) * 2 * sizeof(float));
    atomic_store_explicit(&r->tail, tail+n, memory_order_release);
    return noErr;
}

uint32_t RAPending(RemoteAudio *r) {
    uint32_t head = atomic_load_explicit(&r->head, memory_order_relaxed);
    return head - atomic_load_explicit(&r->tail, memory_order_acquire);
}

bool RAAppend(RemoteAudio *r, const int16_t *pcm, uint32_t count) {
    if (!r || !pcm || !count || !r->inputRate || !r->outputRate) return false;
    uint64_t required = ((uint64_t)count * r->outputRate + r->inputRate-1) / r->inputRate;
    if (required > capacity - RAPending(r)) return false;
    uint32_t head = atomic_load_explicit(&r->head, memory_order_relaxed);
    // Preserve fractional position across packets, including 16 kHz -> 44.1 kHz.
    for (uint32_t i = 0; i < count; ++i) {
        float sample = pcm[i] / 32768.f;
        if (!r->havePrevious) { r->previous = sample; r->havePrevious = true; }
        while (r->phase < r->outputRate) {
            float t = (float)r->phase / r->outputRate;
            r->samples[head++ & (capacity-1)] = r->previous + t*(sample - r->previous);
            r->phase += r->inputRate;
        }
        r->phase -= r->outputRate;
        r->previous = sample;
    }
    atomic_store_explicit(&r->head, head, memory_order_release);
    return true;
}

bool RAValid(RemoteAudio *r) {
    if (!r || !r->unit || !validDevice(r->device, r->outputRate)) return false;
    UInt32 size = sizeof(AudioDeviceID);
    AudioDeviceID actual = 0;
    return AudioUnitGetProperty(r->unit, kAudioOutputUnitProperty_CurrentDevice,
        kAudioUnitScope_Global, 0, &actual, &size) == noErr && actual == r->device;
}

void RAClose(RemoteAudio *r) {
    if (!r) return;
    if (r->started) AudioOutputUnitStop(r->unit);
    if (r->initialized) AudioUnitUninitialize(r->unit);
    if (r->unit) AudioComponentInstanceDispose(r->unit);
    free(r);
}

RemoteAudio *RAOpen(uint32_t device, int inputRate) {
    if (inputRate != 8000 && inputRate != 16000) return NULL;
    Float64 hz = 0;
    if (!device || !getProperty(device, kAudioDevicePropertyNominalSampleRate, &hz, sizeof(hz)) ||
        !(hz >= 16000 && hz <= 96000) || !validDevice(device, (uint32_t)hz)) return NULL;
    RemoteAudio *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    r->device = device;
    r->inputRate = inputRate;
    r->outputRate = (uint32_t)hz;
    atomic_init(&r->head, 0);
    atomic_init(&r->tail, 0);
    AudioComponentDescription desc = { kAudioUnitType_Output, kAudioUnitSubType_HALOutput,
        kAudioUnitManufacturer_Apple, 0, 0 };
    AudioComponent comp = AudioComponentFindNext(NULL, &desc);
    if (!comp || AudioComponentInstanceNew(comp, &r->unit)) goto failed;
    UInt32 off = 0, on = 1;
    // AUHAL has a fixed device, unlike DefaultOutput. Disable the input bus entirely.
    if (AudioUnitSetProperty(r->unit, kAudioOutputUnitProperty_EnableIO,
            kAudioUnitScope_Input, 1, &off, sizeof(off)) ||
        AudioUnitSetProperty(r->unit, kAudioOutputUnitProperty_EnableIO,
            kAudioUnitScope_Output, 0, &on, sizeof(on)) ||
        AudioUnitSetProperty(r->unit, kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global, 0, &device, sizeof(device)) || !RAValid(r)) goto failed;
    AudioStreamBasicDescription fmt = { .mSampleRate = hz, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mBytesPerPacket = 8,
        .mFramesPerPacket = 1, .mBytesPerFrame = 8, .mChannelsPerFrame = 2, .mBitsPerChannel = 32 };
    AURenderCallbackStruct callback = {render, r};
    if (AudioUnitSetProperty(r->unit, kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input, 0, &fmt, sizeof(fmt)) ||
        AudioUnitSetProperty(r->unit, kAudioUnitProperty_SetRenderCallback,
            kAudioUnitScope_Input, 0, &callback, sizeof(callback)) ||
        AudioUnitInitialize(r->unit)) goto failed;
    r->initialized = true;
    if (!RAValid(r) || AudioOutputUnitStart(r->unit)) goto failed;
    r->started = true;
    return r;
failed:
    RAClose(r);
    return NULL;
}
