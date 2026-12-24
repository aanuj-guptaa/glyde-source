#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H
#include <stdint.h>

// One finger on the trackpad. x and y go from 0 to 1; y = 0 is the bottom edge.
typedef struct {
    int32_t identifier;
    int32_t state;      // 3 = touch starting, 4 = touching; other values = not on the surface
    float x;
    float y;
} EPTouch;

typedef void (*EPTouchCallback)(void *context, uintptr_t device, const EPTouch *touches, int count, double timestamp);

// Starts listening to every trackpad. Returns the number of trackpads found, or -1 if the
// system multitouch library could not be loaded.
int ep_multitouch_start(EPTouchCallback callback, void *context);
void ep_multitouch_stop(void);
/// How many trackpads are connected right now (-1 if the framework can't be loaded).
int ep_multitouch_device_count(void);

#endif
