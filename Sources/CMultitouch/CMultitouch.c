#include "CMultitouch.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

// Layout of a touch as delivered by the private MultitouchSupport framework.
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    MTVector normalized;
    float size;
    int32_t zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;
    int32_t zero2[2];
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int, double, int);

static CFMutableArrayRef (*pCreateList)(void);
static void (*pRegister)(MTDeviceRef, MTContactCallback);
static void (*pUnregister)(MTDeviceRef, MTContactCallback);
static int (*pStart)(MTDeviceRef, int);
static int (*pStop)(MTDeviceRef);

static EPTouchCallback gCallback;
static void *gContext;
static CFMutableArrayRef gDevices;

static int contactFrame(MTDeviceRef device, MTTouch *touches, int count, double timestamp, int frame) {
    (void)frame;
    EPTouch buffer[16];
    int n = count > 16 ? 16 : count;
    for (int i = 0; i < n; i++) {
        buffer[i].identifier = touches[i].identifier;
        buffer[i].state = touches[i].state;
        buffer[i].x = touches[i].normalized.position.x;
        buffer[i].y = touches[i].normalized.position.y;
    }
    if (gCallback) gCallback(gContext, (uintptr_t)device, buffer, n, timestamp);
    return 0;
}

static int load(void) {
    static void *handle;
    if (handle) return 1;
    handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!handle) return 0;
    pCreateList = dlsym(handle, "MTDeviceCreateList");
    pRegister = dlsym(handle, "MTRegisterContactFrameCallback");
    pUnregister = dlsym(handle, "MTUnregisterContactFrameCallback");
    pStart = dlsym(handle, "MTDeviceStart");
    pStop = dlsym(handle, "MTDeviceStop");
    return pCreateList && pRegister && pStart;
}

int ep_multitouch_start(EPTouchCallback callback, void *context) {
    if (!load()) return -1;
    ep_multitouch_stop();
    gCallback = callback;
    gContext = context;
    gDevices = pCreateList();
    if (!gDevices) return 0;
    CFIndex count = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        pRegister(device, contactFrame);
        pStart(device, 0);
    }
    return (int)count;
}

void ep_multitouch_stop(void) {
    if (!gDevices) return;
    CFIndex count = CFArrayGetCount(gDevices);
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(gDevices, i);
        if (pUnregister) pUnregister(device, contactFrame);
        if (pStop) pStop(device);
    }
    CFRelease(gDevices);
    gDevices = NULL;
}

int ep_multitouch_device_count(void) {
    if (!load()) return -1;
    CFArrayRef list = pCreateList();
    if (!list) return 0;
    int count = (int)CFArrayGetCount(list);
    CFRelease(list);
    return count;
}
