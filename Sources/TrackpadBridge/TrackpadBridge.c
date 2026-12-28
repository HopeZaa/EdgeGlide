#include "TrackpadBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <stddef.h>

// Contact-frame ABI used by MultitouchSupport on 64-bit macOS.
typedef struct {
    float x;
    float y;
} ContactPoint;

typedef struct {
    ContactPoint position;
    ContactPoint velocity;
} Vector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    Vector normalized;
    float capacitance;
    int32_t reserved1;
    float angle;
    float majorAxis;
    float minorAxis;
    Vector absolute;
    int32_t reserved2;
    int32_t reserved3;
    float density;
} Contact;

_Static_assert(sizeof(Contact) == 96, "Unexpected contact stride");
_Static_assert(offsetof(Contact, normalized) == 32, "Unexpected contact position offset");

enum { contactMaking = 3, contactTouching = 4 };
typedef CFTypeRef Device;
typedef int32_t (*FrameCallback)(Device, const Contact *, int32_t, double, int32_t);
typedef void (*RegisterCallback)(Device, FrameCallback);

static void *framework;
static CFArrayRef devices;
static Device trackpad;
static RegisterCallback unregisterFrame;
static int32_t (*stopDevice)(Device);
static _Atomic(EGTrackpadHandler) receiver;

static int32_t receiveFrame(Device device, const Contact *contacts, int32_t count,
                            double timestamp, int32_t frame) {
    EGTrackpadHandler handler = atomic_load(&receiver);
    if (handler != NULL) {
        int32_t activeCount = 0;
        EGTrackpadContact active[2] = {0};
        for (int32_t index = 0; contacts != NULL && index < count; index++) {
            const Contact *contact = &contacts[index];
            if (contact->state != contactMaking && contact->state != contactTouching) {
                continue;
            }
            if (activeCount == 2) {
                activeCount++;
                break;
            }
            active[activeCount++] = (EGTrackpadContact) {
                .identifier = contact->identifier,
                .x = contact->normalized.position.x,
                .y = contact->normalized.position.y,
            };
        }
        handler(activeCount, active[0], active[1]);
    }

    // Leave the contact frame available to the macOS gesture recognizer.
    return 0;
}

bool EGStartTrackpad(EGTrackpadHandler handler) {
    if (trackpad != NULL) {
        return true;
    }
    if (framework == NULL) {
        framework = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                           RTLD_NOW | RTLD_LOCAL);
        if (framework == NULL) {
            return false;
        }
    }

    CFArrayRef (*createList)(void) = dlsym(framework, "MTDeviceCreateList");
    bool (*isBuiltIn)(Device) = dlsym(framework, "MTDeviceIsBuiltIn");
    RegisterCallback registerFrame = dlsym(framework, "MTRegisterContactFrameCallback");
    unregisterFrame = dlsym(framework, "MTUnregisterContactFrameCallback");
    int32_t (*startDevice)(Device, int32_t) = dlsym(framework, "MTDeviceStart");
    stopDevice = dlsym(framework, "MTDeviceStop");
    if (!createList || !isBuiltIn || !registerFrame || !unregisterFrame ||
        !startDevice || !stopDevice) {
        return false;
    }

    devices = createList();
    if (devices == NULL) {
        return false;
    }
    for (CFIndex index = 0; index < CFArrayGetCount(devices); index++) {
        Device device = CFArrayGetValueAtIndex(devices, index);
        if (isBuiltIn(device)) {
            trackpad = device;
            break;
        }
    }
    if (trackpad == NULL) {
        CFRelease(devices);
        devices = NULL;
        return false;
    }

    atomic_store(&receiver, handler);
    registerFrame(trackpad, receiveFrame);
    if (startDevice(trackpad, 0) != 0) {
        atomic_store(&receiver, NULL);
        unregisterFrame(trackpad, receiveFrame);
        trackpad = NULL;
        CFRelease(devices);
        devices = NULL;
        return false;
    }
    return true;
}

void EGStopTrackpad(void) {
    if (trackpad == NULL) {
        return;
    }
    atomic_store(&receiver, NULL);
    unregisterFrame(trackpad, receiveFrame);
    stopDevice(trackpad);
    trackpad = NULL;
    CFRelease(devices);
    devices = NULL;
}
