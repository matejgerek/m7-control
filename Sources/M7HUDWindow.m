#import "M7HUDWindow.h"

@interface M7HUDBarView : NSView
@property (nonatomic, assign) double fraction;
@property (nonatomic, assign) BOOL dimmed;
@end

@implementation M7HUDBarView

- (void)drawRect:(NSRect)dirtyRect {
    NSInteger segments = 16;
    CGFloat gap = 2.5;
    CGFloat totalW = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat segW = (totalW - gap * (segments - 1)) / (CGFloat)segments;
    double filled = MAX(0.0, MIN(1.0, self.fraction)) * segments;

    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;
    NSColor *emptyColor = isDark ? [NSColor colorWithWhite:1.0 alpha:0.16] : [NSColor colorWithWhite:0.0 alpha:0.12];
    NSColor *fullColor = self.dimmed
        ? (isDark ? [NSColor colorWithWhite:1.0 alpha:0.35] : [NSColor colorWithWhite:0.0 alpha:0.25])
        : (isDark ? [NSColor colorWithWhite:1.0 alpha:0.92] : [NSColor colorWithWhite:0.1 alpha:0.88]);

    for (NSInteger i = 0; i < segments; i++) {
        NSRect r = NSMakeRect(i * (segW + gap), 0, segW, h);
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:1.5 yRadius:1.5];
        if ((double)i + 0.5 <= filled) {
            [fullColor setFill];
        } else {
            [emptyColor setFill];
        }
        [p fill];
    }
}

@end

@interface M7HUDWindow ()
@property (nonatomic, strong) NSPanel *panel;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *labelField;
@property (nonatomic, strong) M7HUDBarView *barView;
@property (nonatomic, strong) NSTimer *hideTimer;
@end

@implementation M7HUDWindow

+ (instancetype)shared {
    static M7HUDWindow *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[M7HUDWindow alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self buildPanel];
    }
    return self;
}

- (void)buildPanel {
    CGFloat size = 166.0;
    NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size, size)
                                            styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
    p.opaque = NO;
    p.backgroundColor = [NSColor clearColor];
    p.level = NSScreenSaverWindowLevel;
    p.ignoresMouseEvents = YES;
    p.hasShadow = YES;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;

    NSVisualEffectView *vev = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, size, size)];
    vev.material = NSVisualEffectMaterialHUDWindow;
    vev.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    vev.state = NSVisualEffectStateActive;
    vev.wantsLayer = YES;
    vev.layer.cornerRadius = 20.0;
    vev.layer.masksToBounds = YES;
    vev.layer.borderWidth = 0.5;
    vev.layer.borderColor = [NSColor colorWithWhite:0.5 alpha:0.25].CGColor;

    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(43, 62, 80, 68)];
    iv.imageAlignment = NSImageAlignCenter;
    iv.imageScaling = NSImageScaleProportionallyUpOrDown;
    iv.contentTintColor = [NSColor labelColor];
    [vev addSubview:iv];

    NSTextField *lbl = [NSTextField labelWithString:@""];
    lbl.frame = NSMakeRect(14, 38, size - 28, 18);
    lbl.alignment = NSTextAlignmentCenter;
    lbl.font = [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium];
    lbl.textColor = [NSColor secondaryLabelColor];
    [vev addSubview:lbl];

    M7HUDBarView *bar = [[M7HUDBarView alloc] initWithFrame:NSMakeRect(18, 20, size - 36, 7)];
    [vev addSubview:bar];

    p.contentView = vev;

    self.panel = p;
    self.iconView = iv;
    self.labelField = lbl;
    self.barView = bar;
}

- (NSScreen *)activeScreen {
    NSPoint mouse = [NSEvent mouseLocation];
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(mouse, s.frame)) return s;
    }
    return [NSScreen mainScreen] ?: [[NSScreen screens] firstObject];
}

- (void)showWithSymbol:(NSString *)symbolName fraction:(double)fraction label:(NSString *)label dimmed:(BOOL)dimmed {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:48 weight:NSFontWeightLight];
        NSImage *img = [[NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
        self.iconView.image = img;
        self.iconView.alphaValue = dimmed ? 0.55 : 0.92;
        self.labelField.stringValue = label ?: @"";
        self.barView.fraction = fraction;
        self.barView.dimmed = dimmed;
        [self.barView setNeedsDisplay:YES];

        NSScreen *screen = [self activeScreen];
        if (screen) {
            NSRect sf = screen.visibleFrame;
            CGFloat size = self.panel.frame.size.width;
            CGFloat x = sf.origin.x + (sf.size.width - size) / 2.0;
            CGFloat y = sf.origin.y + 84.0;
            [self.panel setFrameOrigin:NSMakePoint(round(x), round(y))];
        }

        [self.hideTimer invalidate];
        self.panel.alphaValue = 1.0;
        [self.panel orderFrontRegardless];

        __weak typeof(self) weakSelf = self;
        self.hideTimer = [NSTimer scheduledTimerWithTimeInterval:1.05 repeats:NO block:^(NSTimer *timer) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.28;
                weakSelf.panel.animator.alphaValue = 0.0;
            } completionHandler:^{
                if (weakSelf.panel.alphaValue < 0.05) {
                    [weakSelf.panel orderOut:nil];
                }
            }];
        }];
    });
}

@end
