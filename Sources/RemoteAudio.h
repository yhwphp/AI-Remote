#pragma once
#include <stdbool.h>
#include <stdint.h>
typedef struct RemoteAudio RemoteAudio;

// Only accepts a BlackHole 2ch device and never changes the system default.
RemoteAudio *RAOpen(uint32_t device, int inputRate);
bool RAAppend(RemoteAudio *route, const int16_t *pcm, uint32_t count);
uint32_t RAPending(RemoteAudio *route);
bool RAValid(RemoteAudio *route);
void RAClose(RemoteAudio *route);
