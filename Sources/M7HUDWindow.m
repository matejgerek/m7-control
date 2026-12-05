#import "M7HUDWindow.h"
#import <QuartzCore/QuartzCore.h>

// Geometry. The glass card sits inside a transparent margin so the system
// shadow has room to fall off softly instead of being clipped at the window edge.
static const CGFloat kHUDSize    = 172.0;
static const CGFloat kHUDRadius  = 30.0;
static const CGFloat kHUDMargin  = 28.0;
static const CGFloat kBarHeight  = 6.0;
static const CGFloat kBarInset   = 26.0;

#pragma mark - Level bar

/// Continuous capsule level bar, layer-backed so level changes animate smoothly.
@interface M7HUDBarView : NSView
@property (nonatomic, assign) double fraction;
@property (nonatomic, assign) BOOL dimmed;
- (void)setFraction:(double)fraction dimmed:(BOOL)dimmed animated:(BOOL)animated;
@end

@implementation M7HUDBarView {
    CALayer *_track;
    CALayer *_fill;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;

        _track = [CALayer layer];
        _track.cornerCurve = kCACornerCurveContinuous;
        _track.masksToBounds = YES;

        _fill = [CALayer layer];
        _fill.anchorPoint = CGPointMake(0, 0.5);
        _fill.cornerCurve = kCACornerCurveContinuous;

        [_track addSublayer:_fill];
        [self.layer addSublayer:_track];
    }
    return self;
}

- (BOOL)wantsUpdateLayer { return YES; }

- (void)layout {
    [super layout];
    [self layoutBarAnimated:NO];
}

- (void)layoutBarAnimated:(BOOL)animated {
    NSRect b = self.bounds;
    CGFloat r = b.size.height / 2.0;
    double f = MAX(0.0, MIN(1.0, self.fraction));
    // Keep a visible nub at small non-zero values so 1–3% doesn't look empty.
    CGFloat w = f <= 0.0 ? 0.0 : MAX(b.size.height, round(b.size.width * f));

    [CATransaction begin];
    if (animated) {
        [CATransaction setAnimationDuration:0.16];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    } else {
        [CATransaction setDisableActions:YES];
    }
    _track.frame = b;
    _track.cornerRadius = r;
    _fill.bounds = CGRectMake(0, 0, w, b.size.height);
    _fill.position = CGPointMake(0, b.size.height / 2.0);
    _fill.cornerRadius = r;
    [CATransaction commit];
}

- (void)updateLayer {
    __block CGColorRef trackColor = NULL;
    __block CGColorRef fillColor = NULL;
    BOOL dimmed = self.dimmed;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        trackColor = CGColorRetain([[NSColor labelColor] colorWithAlphaComponent:0.12].CGColor);
        fillColor = CGColorRetain([[NSColor labelColor] colorWithAlphaComponent:dimmed ? 0.30 : 0.85].CGColor);
    }];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _track.backgroundColor = trackColor;
    _fill.backgroundColor = fillColor;
    [CATransaction commit];
    CGColorRelease(trackColor);
    CGColorRelease(fillColor);
}

- (void)setFraction:(double)fraction dimmed:(BOOL)dimmed animated:(BOOL)animated {
    _fraction = fraction;
    _dimmed = dimmed;
    [self layoutBarAnimated:animated];
    self.needsDisplay = YES;
}

@end

#pragma mark - HUD window

@interface M7HUDWindow ()
@property (nonatomic, strong) NSPanel *panel;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *labelField;
@property (nonatomic, strong) M7HUDBarView *barView;
@property (nonatomic, strong) NSTimer *hideTimer;
@property (nonatomic, assign) BOOL visible;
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

/// Rounded-rect mask with continuous-looking corners for the pre-Tahoe
/// NSVisualEffectView fallback. Unlike layer.cornerRadius, a maskImage also
/// clips the behind-window blur and the window shadow, so no square corners leak.
static NSImage *M7RoundedMask(CGFloat radius) {
    CGFloat side = radius * 2.0 + 1.0;
    NSImage *mask = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    mask.resizingMode = NSImageResizingModeStretch;
    return mask;
}

- (void)buildPanel {
    CGFloat outer = kHUDSize + kHUDMargin * 2.0;
    NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, outer, outer)
                                            styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
    p.opaque = NO;
    p.backgroundColor = [NSColor clearColor];
    p.level = NSScreenSaverWindowLevel;
    p.ignoresMouseEvents = YES;
    p.hasShadow = NO;   // glass draws its own edge + depth; a window shadow here doubles up
    p.animationBehavior = NSWindowAnimationBehaviorNone;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                           NSWindowCollectionBehaviorFullScreenAuxiliary |
                           NSWindowCollectionBehaviorStationary |
                           NSWindowCollectionBehaviorIgnoresCycle;

    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, outer, outer)];
    NSRect cardFrame = NSMakeRect(kHUDMargin, kHUDMargin, kHUDSize, kHUDSize);

    // Content laid out in card coordinates.
    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kHUDSize, kHUDSize)];
    content.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 70, kHUDSize, 70)];
    iv.imageAlignment = NSImageAlignCenter;
    iv.imageScaling = NSImageScaleNone;
    iv.contentTintColor = [NSColor labelColor];
    [content addSubview:iv];

    NSTextField *lbl = [NSTextField labelWithString:@""];
    lbl.frame = NSMakeRect(12, 40, kHUDSize - 24, 18);
    lbl.alignment = NSTextAlignmentCenter;
    NSFont *base = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightSemibold];
    NSFontDescriptor *rounded = [base.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded];
    lbl.font = (rounded ? [NSFont fontWithDescriptor:rounded size:13] : nil) ?: base;
    lbl.textColor = [NSColor secondaryLabelColor];
    [content addSubview:lbl];

    M7HUDBarView *bar = [[M7HUDBarView alloc] initWithFrame:NSMakeRect(kBarInset, 24, kHUDSize - kBarInset * 2.0, kBarHeight)];
    [content addSubview:bar];

    NSView *card = nil;
    if (@available(macOS 26.0, *)) {
        NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:cardFrame];
        glass.style = NSGlassEffectViewStyleRegular;
        glass.cornerRadius = kHUDRadius;
        glass.contentView = content;
        card = glass;
    } else {
        NSVisualEffectView *vev = [[NSVisualEffectView alloc] initWithFrame:cardFrame];
        vev.material = NSVisualEffectMaterialHUDWindow;
        vev.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        vev.state = NSVisualEffectStateActive;
        vev.maskImage = M7RoundedMask(kHUDRadius);
        [vev addSubview:content];
        card = vev;
        p.hasShadow = YES;  // fallback material has no depth of its own
    }
    [root addSubview:card];
    p.contentView = root;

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
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:54
                                                                                          weight:NSFontWeightMedium
                                                                                           scale:NSImageSymbolScaleMedium];
        NSImage *img = [[NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
        self.iconView.image = img;
        self.iconView.alphaValue = dimmed ? 0.45 : 1.0;
        self.labelField.stringValue = label ?: @"";
        [self.barView setFraction:fraction dimmed:dimmed animated:self.visible];

        BOOL wasVisible = self.visible;
        if (!wasVisible) {
            NSScreen *screen = [self activeScreen];
            if (screen) {
                NSRect sf = screen.visibleFrame;
                CGFloat outer = self.panel.frame.size.width;
                CGFloat x = sf.origin.x + (sf.size.width - outer) / 2.0;
                CGFloat y = sf.origin.y + 84.0 - kHUDMargin;
                [self.panel setFrameOrigin:NSMakePoint(round(x), round(y))];
            }
        }

        [self.hideTimer invalidate];
        self.visible = YES;
        if (!wasVisible) self.panel.alphaValue = 0.0;
        [self.panel orderFrontRegardless];
        if (self.panel.hasShadow) [self.panel invalidateShadow];

        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = wasVisible ? 0.08 : 0.14;
            ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            self.panel.animator.alphaValue = 1.0;
        } completionHandler:nil];

        __weak typeof(self) weakSelf = self;
        self.hideTimer = [NSTimer scheduledTimerWithTimeInterval:1.2 repeats:NO block:^(NSTimer *timer) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.32;
                ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
                weakSelf.panel.animator.alphaValue = 0.0;
            } completionHandler:^{
                if (weakSelf.panel.alphaValue < 0.05) {
                    [weakSelf.panel orderOut:nil];
                    weakSelf.visible = NO;
                }
            }];
        }];
    });
}

@end
