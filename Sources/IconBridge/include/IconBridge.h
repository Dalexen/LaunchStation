#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, IBAppearance) { IBAppearanceLight = 0, IBAppearanceDark = 1 };

/// Renders an app icon with macOS's own icon renderer. Monochrome and tinted icons use the artwork
/// the app ships for them, as the Dock does. Returns NULL if the renderer is unavailable.
CGImageRef _Nullable IBCreateIcon(NSURL *url, CGFloat points, CGFloat scale, IBAppearance appearance,
                                  BOOL monochrome, CGColorRef _Nullable tint) CF_RETURNS_RETAINED;

typedef struct { int32_t identifier; float x, y; } IBTouch;
typedef void (^IBTouchHandler)(const IBTouch *touches, NSInteger count, double timestamp);

/// Reads touches from every connected trackpad. The handler runs on a private thread.
@interface IBTrackpad : NSObject
@property (class, readonly) BOOL isAvailable;
- (instancetype)initWithHandler:(IBTouchHandler)handler;
/// Starts, or picks up trackpads connected since. Returns the number of trackpads.
- (NSInteger)start;
- (void)stop;
@end

/// Reads the Dock's settings, as System Settings does. Nil if macOS no longer offers this.
NSDictionary<NSString *, id> *_Nullable IBDockPreferences(NSArray<NSString *> *keys);
/// Changes the Dock's settings, which take effect at once.
void IBSetDockPreferences(NSDictionary<NSString *, id> *values);

NS_ASSUME_NONNULL_END
