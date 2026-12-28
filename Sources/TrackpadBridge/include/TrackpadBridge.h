#ifndef EDGEGLIDE_TRACKPAD_BRIDGE_H
#define EDGEGLIDE_TRACKPAD_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    int32_t identifier;
    float x;
    float y;
} EGTrackpadContact;

typedef void (*EGTrackpadHandler)(int32_t count, EGTrackpadContact first, EGTrackpadContact second);

bool EGStartTrackpad(EGTrackpadHandler handler);
void EGStopTrackpad(void);

#endif
