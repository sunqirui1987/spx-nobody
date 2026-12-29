#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>
#import "window_darwin.h"
#import "_cgo_export.h"

static PortraitInput input;
static int pressed;
static NSWindow *window;
static NSView *portrait;
@interface PortraitView : NSView
@end

@implementation PortraitView
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    return NSDragOperationCopy;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSPasteboard *pasteboard = sender.draggingPasteboard;
    NSURL *url = [pasteboard readObjectsForClasses:@[[NSURL class]]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}].firstObject;
    if (!url || ![url.pathExtension.lowercaseString isEqualToString:@"json"]) return NO;
    NSNumber *size;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.unsignedLongLongValue>65536) {
        profileError("角色 JSON 不能超过 64 KB");
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || data.length>65536) return NO;
    loadPortraitProfile((void *)data.bytes, (int)data.length);
    return YES;
}
- (BOOL)acceptsFirstResponder { return YES; }
- (void)mouseDown:(NSEvent *)event { input.buttons |= 1; pressed = 1; }
- (void)mouseUp:(NSEvent *)event { input.buttons &= ~1; }
- (void)rightMouseDown:(NSEvent *)event { input.buttons |= 2; }
- (void)rightMouseUp:(NSEvent *)event { input.buttons &= ~2; }
- (void)otherMouseDown:(NSEvent *)event { input.buttons |= 4; }
- (void)otherMouseUp:(NSEvent *)event { input.buttons &= ~4; }
- (void)scrollWheel:(NSEvent *)event {
    input.wheel += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12);
}
- (void)magnifyWithEvent:(NSEvent *)event { input.wheel += 600 * event.magnification; }

static uint32_t keyMask(unsigned short code) {
    // Physical macOS key codes in the same order as the Go input table.
    const unsigned short codes[] = {15, 115, 29, 49, 4, 18, 19, 20, 124, 123, 125, 126, 24, 27, 56, 60, 53, 36};
    for (unsigned int i = 0; i < sizeof(codes) / sizeof(codes[0]); i++) {
        if (codes[i] == code) return (uint32_t)1 << i;
    }
    return 0;
}
- (void)keyDown:(NSEvent *)event { input.keys |= keyMask(event.keyCode); }
- (void)keyUp:(NSEvent *)event { input.keys &= ~keyMask(event.keyCode); }
@end

@interface PortraitDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end

@implementation PortraitDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    closePortraitWindow();
    return NSTerminateCancel;
}
- (void)windowDidResignKey:(NSNotification *)notification {
    input.buttons = 0; pressed = 0;
    input.keys = 0;
    input.wheel = 0;
}
- (void)draw:(NSTimer *)timer { drawPortrait(); }
@end

static PortraitDelegate *delegate;

void *openPortraitWindow(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        delegate = [[PortraitDelegate alloc] init];
        NSApp.delegate = delegate;

        NSMenu *menu = [[NSMenu alloc] init];
        NSMenuItem *appItem = [[NSMenuItem alloc] init];
        NSMenu *appMenu = [[NSMenu alloc] init];
        [appMenu addItemWithTitle:@"退出 SPX Nobody" action:@selector(terminate:) keyEquivalent:@"q"];
        appItem.submenu = appMenu;
        [menu addItem:appItem];
        NSApp.mainMenu = menu;

        NSRect frame = NSMakeRect(0, 0, 800, 720);
        window = [[NSWindow alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                      NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        window.delegate = delegate;
        window.releasedWhenClosed = NO;
        window.title = @"SPX · Nobody";
        window.contentMinSize = NSMakeSize(600, 360);

        portrait = [[PortraitView alloc] initWithFrame:frame];
        [portrait registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        portrait.wantsLayer = YES;
        CAMetalLayer *layer = [CAMetalLayer layer];
        portrait.layer = layer;
        window.contentView = portrait;
        [window center];
        [window makeFirstResponder:portrait];
        return (__bridge void *)layer;
    }
}

void runPortraitWindow(void) {
    @autoreleasepool {
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        NSTimer *timer = [NSTimer timerWithTimeInterval:1.0/60 target:delegate selector:@selector(draw:)
            userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        [NSApp run];
        [timer invalidate];
    }
}

void closePortraitWindow(void) {
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:YES];
}

PortraitInput readPortraitInput(void) {
    NSRect bounds = portrait.bounds;
    NSPoint mouse = [portrait convertPoint:window.mouseLocationOutsideOfEventStream fromView:nil];
    PortraitInput frame = input;
    frame.buttons |= pressed;
    pressed = 0;
    frame.x = mouse.x;
    frame.y = NSHeight(bounds) - mouse.y;
    frame.width = NSWidth(bounds);
    frame.height = NSHeight(bounds);
    frame.scale = window.backingScaleFactor;
    frame.visible = window.visible && !window.miniaturized;
    if (window.keyWindow && (NSEvent.modifierFlags & NSEventModifierFlagShift)) {
        frame.keys |= (uint32_t)1 << 14;
    }
    input.wheel = 0;
    return frame;
}

void showPortraitError(const char *message) {
    @autoreleasepool {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"SPX Nobody 无法渲染";
        alert.informativeText = [NSString stringWithUTF8String:message];
        [alert runModal];
    }
}

#import <AVFoundation/AVFoundation.h>
static AVAudioPlayer *player;
void playEnvironment(const void *data, int size) {
    [player stop];
    player = nil;
    if (!data) return;
    NSData *wav = [NSData dataWithBytes:data length:size];
    player = [[AVAudioPlayer alloc] initWithData:wav error:nil];
    player.numberOfLoops = -1;
    [player play];
}

void profileError(const char *message) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"无法读取或写入角色文件";
    alert.informativeText = [NSString stringWithUTF8String:message];
    [alert beginSheetModalForWindow:window completionHandler:nil];
}
void exportProfile(const char *json) {
    NSString *text = [NSString stringWithUTF8String:json];
    NSSavePanel *dialog = [NSSavePanel savePanel];
    dialog.nameFieldStringValue = @"character.json";
    [dialog beginSheetModalForWindow:window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) return;
        NSError *error = nil;
        if (![text writeToURL:dialog.URL atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
            profileError(error.localizedDescription.UTF8String);
        }
    }];
}
