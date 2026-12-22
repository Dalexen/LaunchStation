#import "IconBridge.h"
#import <dlfcn.h>
#import <os/lock.h>

#pragma mark - Icons

// Selectors are declared on a protocol so the compiler knows the types; classes are looked up by name.
@protocol IBIconServices
- (id)initWithBundleURL:(NSURL *)url;
- (id)initWithSize:(CGSize)size scale:(CGFloat)scale;
- (id)initWithCGColor:(CGColorRef)color;
- (void)setAppearance:(long long)appearance;
- (void)setAppearanceVariant:(long long)variant;
- (void)setTintColor:(id)color;
- (id)prepareImageForDescriptor:(id)descriptor;
- (CGImageRef)CGImage;
- (BOOL)placeholder;
@end

CGImageRef IBCreateIcon(NSURL *url, CGFloat points, CGFloat scale, IBAppearance appearance, BOOL monochrome, CGColorRef tint) {
    static Class iconClass, descriptorClass, colorClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices", RTLD_LAZY);
        Class icon = NSClassFromString(@"ISBundleIcon"), descriptor = NSClassFromString(@"ISImageDescriptor"), color = NSClassFromString(@"IFColor");
        if ([icon instancesRespondToSelector:@selector(initWithBundleURL:)] &&
            [icon instancesRespondToSelector:@selector(prepareImageForDescriptor:)] &&
            [descriptor instancesRespondToSelector:@selector(initWithSize:scale:)] &&
            [descriptor instancesRespondToSelector:@selector(setAppearance:)] &&
            [descriptor instancesRespondToSelector:@selector(setAppearanceVariant:)] &&
            [descriptor instancesRespondToSelector:@selector(setTintColor:)] &&
            [color instancesRespondToSelector:@selector(initWithCGColor:)]) {
            iconClass = icon; descriptorClass = descriptor; colorClass = color;
        }
    });
    if (!iconClass) return NULL;
    @try {
        id<IBIconServices> icon = [(id<IBIconServices>)[iconClass alloc] initWithBundleURL:url];
        id<IBIconServices> descriptor = [(id<IBIconServices>)[descriptorClass alloc] initWithSize:CGSizeMake(points, points) scale:scale];
        [descriptor setAppearance:appearance];
        if (monochrome || tint) [descriptor setAppearanceVariant:2];
        if (tint) [descriptor setTintColor:[(id<IBIconServices>)[colorClass alloc] initWithCGColor:tint]];
        id image = [icon prepareImageForDescriptor:descriptor];
        if (![image respondsToSelector:@selector(CGImage)]) return NULL;
        if ([image respondsToSelector:@selector(placeholder)] && [(id<IBIconServices>)image placeholder]) return NULL;
        return CGImageRetain([(id<IBIconServices>)image CGImage]);
    } @catch (NSException *exception) {
        return NULL;
    }
}

#pragma mark - Trackpad

typedef struct {
    int32_t frame; double timestamp; int32_t identifier, state, finger, hand;
    float x, y, vx, vy, size; int32_t zero; float angle, major, minor, mx, my, mvx, mvy; int32_t zero2[2]; float density;
} MTTouch;
_Static_assert(sizeof(MTTouch) == 96, "MultitouchSupport touch layout");

typedef void *MTDevice;
typedef int (*MTCallback)(MTDevice, MTTouch *, int, double, int);
static CFArrayRef (*MTCreateList)(void);
static void (*MTRegister)(MTDevice, MTCallback);
static void (*MTUnregister)(MTDevice, MTCallback);
static int (*MTStart)(MTDevice, int);
static int (*MTStop)(MTDevice);

static BOOL IBLoadMultitouch(void) {
    static BOOL loaded;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
        if (!lib) return;
        MTCreateList = dlsym(lib, "MTDeviceCreateList");
        MTRegister = dlsym(lib, "MTRegisterContactFrameCallback");
        MTUnregister = dlsym(lib, "MTUnregisterContactFrameCallback");
        MTStart = dlsym(lib, "MTDeviceStart");
        MTStop = dlsym(lib, "MTDeviceStop");
        loaded = MTCreateList && MTRegister && MTUnregister && MTStart && MTStop;
    });
    return loaded;
}

// The C callback carries no context, so the one active handler lives here.
static os_unfair_lock handlerLock = OS_UNFAIR_LOCK_INIT;
static IBTouchHandler activeHandler;

static int IBContactFrame(MTDevice device, MTTouch *touches, int count, double timestamp, int frame) {
    os_unfair_lock_lock(&handlerLock);
    IBTouchHandler handler = activeHandler;
    os_unfair_lock_unlock(&handlerLock);
    if (!handler) return 0;
    IBTouch out[16];
    NSInteger n = 0;
    for (int i = 0; i < count && n < 16; i++) {
        // 3 is touch down, 4 touching, 5 lifting. Others are hovering or gone.
        if (touches[i].state < 3 || touches[i].state > 5) continue;
        out[n++] = (IBTouch){ touches[i].identifier, touches[i].x, touches[i].y };
    }
    handler(out, n, timestamp);
    return 0;
}

@implementation IBTrackpad {
    IBTouchHandler _handler;
    NSArray *_devices;
}

+ (BOOL)isAvailable { return IBLoadMultitouch(); }

- (instancetype)initWithHandler:(IBTouchHandler)handler {
    if ((self = [super init])) _handler = [handler copy];
    return self;
}

- (NSInteger)start {
    [self stop];
    if (!IBLoadMultitouch()) return 0;
    os_unfair_lock_lock(&handlerLock);
    activeHandler = _handler;
    os_unfair_lock_unlock(&handlerLock);
    _devices = CFBridgingRelease(MTCreateList());
    for (id device in _devices) {
        MTRegister((__bridge MTDevice)device, IBContactFrame);
        MTStart((__bridge MTDevice)device, 0);
    }
    return _devices.count;
}

- (void)stop {
    for (id device in _devices) {
        MTUnregister((__bridge MTDevice)device, IBContactFrame);
        MTStop((__bridge MTDevice)device);
    }
    _devices = nil;
    os_unfair_lock_lock(&handlerLock);
    activeHandler = nil;
    os_unfair_lock_unlock(&handlerLock);
}

- (void)dealloc { [self stop]; }
@end

// The Dock's settings go through HIServices, which AppKit has already loaded.
NSDictionary *IBDockPreferences(NSArray<NSString *> *keys) {
    OSStatus (*copy)(CFArrayRef, CFDictionaryRef *) = dlsym(RTLD_DEFAULT, "CoreDockCopyPreferences");
    CFDictionaryRef result = NULL;
    if (!copy || copy((__bridge CFArrayRef)keys, &result) != noErr || !result) return nil;
    return CFBridgingRelease(result);
}

void IBSetDockPreferences(NSDictionary<NSString *, id> *values) {
    OSStatus (*set)(CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CoreDockSetPreferences");
    if (set) set((__bridge CFDictionaryRef)values);
}
