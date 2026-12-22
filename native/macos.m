// [FLUTTER-RENDERER-HOST] The macOS shell of the native host (host.h; docs/c-abi.md of FerroUI, section 19): AppKit
// runs the app in one phone-sized window titled `--title`, whose content view holds the FerroUI view; the fonts are
// in `--fonts`. `OSPREY_MACOS_SMOKE_TAPS=<n>` taps the floating action button n times, reports and exits. A benchmark
// (`BENCH_OUT`, host.c) opens at `BENCH_X`, `BENCH_Y` (points, top-left origin of the primary screen, as the stock
// Flutter bench window reads them) without a Dock icon and without taking focus.
#import <AppKit/AppKit.h>
#include "host.h"

static void quit(int status) { exit(status); }

@interface FlospreyHostDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic) FerroHandle ferroView;
@property(nonatomic, copy) NSString *title, *fonts;
@end

@implementation FlospreyHostDelegate
- (void)applicationDidFinishLaunching:(__unused NSNotification *)notification {
    if (!host_start(self.fonts.UTF8String, NSScreen.mainScreen.backingScaleFactor,
                    NSHomeDirectory().fileSystemRepresentation, NSLocale.preferredLanguages.firstObject.UTF8String)) exit(1);
    const char *x = getenv("BENCH_X"), *y = getenv("BENCH_Y");
    NSRect screen = NSScreen.screens.firstObject.frame;
    NSRect frame = NSMakeRect(x ? atof(x) : 160, 0, 1280, 800);
    frame.origin.y = NSMaxY(screen) - (y ? atof(y) : 120) - frame.size.height;
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                        NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = self.title;
    self.window.delegate = self;
    self.window.releasedWhenClosed = NO;
    self.ferroView = ferro_view_create((__bridge void *)self.window.contentView, FERRO_VIEW_NSVIEW);
    host_show(self.ferroView);
    [self layout];
    if (host_benchmarking()) {
        [self.window orderFrontRegardless];
    } else {
        [self.window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
    }
    host_drive("OSPREY_MACOS_SMOKE_TAPS", quit);
}

- (void)layout {
    NSSize size = self.window.contentView.bounds.size;
    ferro_view_set_bounds(self.ferroView, 0, 0, size.width, size.height);
    host_resize(size.width, size.height, 0);
}

- (void)windowDidResize:(__unused NSNotification *)notification { [self layout]; }

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(__unused NSApplication *)application { return YES; }
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        FlospreyHostDelegate *delegate = [FlospreyHostDelegate new];
        delegate.title = @"Osprey";
        delegate.fonts = @"";
        for (int i = 1; i + 1 < argc; i += 2) {
            NSString *value = @(argv[i + 1]);
            if (strcmp(argv[i], "--title") == 0) delegate.title = value;
            if (strcmp(argv[i], "--fonts") == 0) delegate.fonts = value;
        }
        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = host_benchmarking() ? NSApplicationActivationPolicyAccessory
                                                    : NSApplicationActivationPolicyRegular;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
