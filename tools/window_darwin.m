#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>
#import "window_darwin.h"
#import "_cgo_export.h"

static PortraitInput input;
static NSWindow *window;
static NSView *portrait;
static NSStackView *controls;
static NSSlider *ageSlider, *temperatureSlider;
static NSTextField *ageLabel, *temperatureLabel;
static NSSegmentedControl *tools;

@interface PortraitView : NSView
@end

@implementation PortraitView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)mouseDown:(NSEvent *)event { input.buttons |= 1; }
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
    const unsigned short codes[] = {15, 115, 29, 49, 4, 18, 19, 20, 124, 123, 125, 126, 24, 27};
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
    input.buttons = 0;
    input.keys = 0;
    input.wheel = 0;
}
- (void)ageChanged:(NSSlider *)sender {
    input.ageChanged = 1;
    input.age = sender.doubleValue;
}
- (void)temperatureChanged:(NSSlider *)sender {
    input.temperatureChanged = 1;
    input.temperature = sender.doubleValue;
}
- (void)toolChanged:(NSSegmentedControl *)sender {
    input.tool = (int)sender.selectedSegment + 1;
    [window makeFirstResponder:portrait];
}
- (void)rainChanged:(NSButton *)sender {
    input.raining = sender.state == NSControlStateValueOn;
    [window makeFirstResponder:portrait];
}
- (void)home:(id)sender {
    input.home = 1;
    [window makeFirstResponder:portrait];
}
- (void)draw:(NSTimer *)timer { drawPortrait(); }
@end

static PortraitDelegate *delegate;

void *openPortraitWindow(double age, double temperature) {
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

        NSView *container = [[NSView alloc] initWithFrame:frame];
        portrait = [[PortraitView alloc] initWithFrame:frame];
        portrait.translatesAutoresizingMaskIntoConstraints = NO;
        portrait.wantsLayer = YES;
        CAMetalLayer *layer = [CAMetalLayer layer];
        portrait.layer = layer;
        [container addSubview:portrait];

        ageSlider = [NSSlider sliderWithValue:age minValue:8 maxValue:90 target:delegate action:@selector(ageChanged:)];
        ageSlider.continuous = YES;
        ageSlider.accessibilityLabel = @"年龄";
        ageLabel = [NSTextField labelWithString:@""];
        temperatureSlider = [NSSlider sliderWithValue:temperature minValue:-15 maxValue:45 target:delegate action:@selector(temperatureChanged:)];
        temperatureSlider.continuous = YES;
        temperatureSlider.accessibilityLabel = @"温度";
        temperatureLabel = [NSTextField labelWithString:@""];
        tools = [NSSegmentedControl segmentedControlWithLabels:@[@"灯光", @"喷水", @"吹风"]
            trackingMode:NSSegmentSwitchTrackingSelectAny target:delegate action:@selector(toolChanged:)];
        NSButton *rain = [NSButton checkboxWithTitle:@"降雨" target:delegate action:@selector(rainChanged:)];
        NSButton *home = [NSButton buttonWithTitle:@"重置视角" target:delegate action:@selector(home:)];
        controls = [NSStackView stackViewWithViews:@[ageLabel, ageSlider, temperatureLabel, temperatureSlider, tools, rain, home]];
        controls.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        controls.alignment = NSLayoutAttributeCenterY;
        controls.spacing = 8;
        controls.edgeInsets = NSEdgeInsetsMake(5, 8, 5, 8);
        controls.translatesAutoresizingMaskIntoConstraints = NO;
        controls.wantsLayer = YES;
        controls.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:0.8].CGColor;
        controls.layer.cornerRadius = 6;
        controls.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [container addSubview:controls];

        [NSLayoutConstraint activateConstraints:@[
            [portrait.topAnchor constraintEqualToAnchor:container.topAnchor],
            [portrait.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
            [portrait.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
            [portrait.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
            [controls.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
            [controls.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-14],
            [ageSlider.widthAnchor constraintEqualToConstant:120],
            [temperatureSlider.widthAnchor constraintEqualToConstant:90],
        ]];

        window.contentView = container;
        updatePortraitControls(age, temperature, 0, 0);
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
    input.ageChanged = 0;
    input.temperatureChanged = 0;
    input.tool = 0;
    input.home = 0;
    return frame;
}

void updatePortraitControls(double age, double temperature, int tool, int hidden) {
    controls.hidden = hidden;
    if (ageSlider.doubleValue != age) ageSlider.doubleValue = age;
    if (temperatureSlider.doubleValue != temperature) temperatureSlider.doubleValue = temperature;
    ageLabel.stringValue = [NSString stringWithFormat:@"%.0f 岁", age];
    temperatureLabel.stringValue = [NSString stringWithFormat:@"%.0f°", temperature];
    for (int i = 0; i < tools.segmentCount; i++) {
        [tools setSelected:i + 1 == tool forSegment:i];
    }
}

void showPortraitError(const char *message) {
    @autoreleasepool {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"SPX Nobody 无法渲染";
        alert.informativeText = [NSString stringWithUTF8String:message];
        [alert runModal];
    }
}
