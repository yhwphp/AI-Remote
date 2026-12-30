#include "../Sources/RemoteAudio.c"
#include <assert.h>
#include <stdio.h>
#include <math.h>

static void run(uint32_t from, uint32_t to) {
    RemoteAudio *r = calloc(1, sizeof(*r));
    r->inputRate=from; r->outputRate=to;
    atomic_init(&r->head, UINT32_MAX-175);
    atomic_init(&r->tail, UINT32_MAX-175);
    int16_t input[241];
    float output[4096];
    AudioBufferList list = { .mNumberBuffers=1, .mBuffers={{2,sizeof(output),output}} };
    uint32_t fed=0, got=0;
    double power=0;
    const int seconds = 18;
    while (fed < seconds * from) {
        uint32_t count = seconds * from - fed;
        if (count > 241) count = 241;
        for (uint32_t i=0;i<count;i++)
            input[i]=(int16_t)(16000.0 * sin(2*M_PI*(fed+i)*330/from));
        assert(RAAppend(r,input,count));
        fed += count;
        while (RAPending(r)>=512 || (fed==seconds*from && RAPending(r))) {
            uint32_t frames=RAPending(r)<512 ? RAPending(r) : 512;
            assert(render(r,NULL,NULL,0,frames,&list)==0);
            for(uint32_t i=0;i<frames;i++) {
                assert(output[i*2]==output[i*2+1]);
                double desired=16000.0/32768 * sin(2*M_PI*330*((got+i)/(double)to - 1.0/from));
                if (got+i >= (to+from-1)/from) assert(fabs(output[i*2]-desired)<0.006);
                power += output[i*2]*output[i*2];
            }
            got += frames;
        }
    }
    assert(got==to*seconds && RAPending(r)==0 && power/got>0.10);
    assert(render(r,NULL,NULL,0,512,&list)==0);
    for(int i=0;i<1024;i++) assert(output[i]==0);
    assert(!RAAppend(r,input,UINT32_MAX));
    assert(RAPending(r)==0);
    RAClose(r);
    printf("PASS: %u -> %u Hz, %u stereo frames, continuity, drain and silence\n",from,to,got);
}

int main(void) {
    const uint32_t rates[]={16000,44100,48000,96000};
    for(int i=0;i<4;i++) {run(8000,rates[i]); run(16000,rates[i]);}
    assert(!RAOpen(0,16000));
    assert(!RAOpen(0,0));
    AudioDeviceID current=0;
    assert(getProperty(1,kAudioHardwarePropertyDefaultOutputDevice,&current,sizeof(current)));
    assert(!RAOpen(current,16000));
    puts("PASS: missing and default devices rejected");
}
