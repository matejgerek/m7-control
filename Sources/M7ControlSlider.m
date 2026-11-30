#import "M7ControlSlider.h"

@interface M7ControlSlider ()
@property (nonatomic, assign) BOOL isDragging;
@property (nonatomic, assign) BOOL isHovering;
@property (nonatomic, assign) BOOL isHoveringIcon;
@property (nonatomic, assign) BOOL iconPressActive;
@property (nonatomic, strong) NSTrackingArea *trackingArea;
@property (nonatomic, assign) double scrollAccumulator;
@end

@implementation M7ControlSlider

- (instancetype)initWithMin:(double)min max:(double)max symbol:(nullable NSString *)symbol {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _minValue = min;
        _maxValue = max;
        _value = min;
        _symbolName = [symbol copy];
        self.wantsLayer = YES;
    }
    return self;
}

- (void)setValue:(double)value {
    double clamped = MAX(self.minValue, MIN(self.maxValue, value));
    if (fabs(_value - clamped) > 0.0001) {
        _value = clamped;
        [self setNeedsDisplay:YES];
    }
}

- (void)setSymbolName:(NSString *)symbolName {
    if (![_symbolName isEqualToString:symbolName]) {
        _symbolName = [symbolName copy];
        [self setNeedsDisplay:YES];
    }
}

- (void)setDimmed:(BOOL)dimmed {
    if (_dimmed != dimmed) {
        _dimmed = dimmed;
        [self setNeedsDisplay:YES];
    }
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.trackingArea) {
        [self removeTrackingArea:self.trackingArea];
    }
    self.trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                     options:(NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways)
                                                       owner:self
                                                    userInfo:nil];
    [self addTrackingArea:self.trackingArea];
}

- (BOOL)isFlipped {
    return YES;
}

- (double)normalizedFraction {
    double span = self.maxValue - self.minValue;
    if (span <= 0) return 0;
    return MAX(0.0, MIN(1.0, (self.value - self.minValue) / span));
}

- (BOOL)pointInIconZone:(NSPoint)pt {
    if (!self.onIconClicked || self.symbolName.length == 0) return NO;
    CGFloat h = self.bounds.size.height;
    return pt.x <= h + 2.0;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds = self.bounds;
    CGFloat w = bounds.size.width;
    CGFloat h = bounds.size.height;
    if (w <= 0 || h <= 0) return;

    CGFloat radius = h / 2.0;
    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;

    // 1. Track background (Control Center recessed glass)
    NSBezierPath *trackPath = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:radius yRadius:radius];
    NSColor *trackFill = isDark
        ? [NSColor colorWithWhite:1.0 alpha:(self.isHovering ? 0.14 : 0.10)]
        : [NSColor colorWithWhite:0.0 alpha:(self.isHovering ? 0.11 : 0.08)];
    [trackFill setFill];
    [trackPath fill];

    // Subtle hairline border
    NSRect insetRect = NSInsetRect(bounds, 0.5, 0.5);
    NSBezierPath *borderPath = [NSBezierPath bezierPathWithRoundedRect:insetRect xRadius:(radius - 0.5) yRadius:(radius - 0.5)];
    NSColor *borderColor = isDark
        ? [NSColor colorWithWhite:1.0 alpha:(self.isHovering ? 0.16 : 0.10)]
        : [NSColor colorWithWhite:0.0 alpha:(self.isHovering ? 0.12 : 0.08)];
    [borderColor setStroke];
    borderPath.lineWidth = 0.75;
    [borderPath stroke];

    // 2. Fill capsule (clamped to min width = h so left icon sits cleanly inside pill)
    double frac = [self normalizedFraction];
    CGFloat minFillW = self.symbolName.length > 0 ? h : (h * 0.85);
    CGFloat fillW = minFillW + (w - minFillW) * frac;
    NSRect fillRect = NSMakeRect(0.5, 0.5, MAX(minFillW - 1.0, fillW - 1.0), h - 1.0);

    [NSGraphicsContext saveGraphicsState];
    [trackPath addClip];

    NSBezierPath *fillPath = [NSBezierPath bezierPathWithRoundedRect:fillRect xRadius:(radius - 0.5) yRadius:(radius - 0.5)];
    NSColor *fillColor;
    if (self.dimmed) {
        fillColor = isDark
            ? [NSColor colorWithWhite:0.85 alpha:0.28]
            : [NSColor colorWithWhite:1.0 alpha:0.45];
    } else if (self.compact) {
        fillColor = isDark
            ? [NSColor colorWithWhite:0.96 alpha:0.82]
            : [NSColor colorWithWhite:1.0 alpha:0.95];
    } else {
        fillColor = isDark
            ? [NSColor colorWithWhite:0.98 alpha:0.93]
            : [NSColor colorWithWhite:1.0 alpha:0.98];
    }

    if (!self.dimmed) {
        NSShadow *shadow = [[NSShadow alloc] init];
        shadow.shadowColor = [NSColor colorWithWhite:0.0 alpha:isDark ? 0.25 : 0.14];
        shadow.shadowOffset = NSMakeSize(0, 0);
        shadow.shadowBlurRadius = 3.0;
        [shadow set];
    }
    [fillColor setFill];
    [fillPath fill];

    // Subtle specular rim on the thumb end
    CGFloat knobD = h - 5.0;
    NSRect knobRect = NSMakeRect(NSMaxX(fillRect) - knobD - 2.0, 2.5, knobD, knobD);
    if (!self.dimmed && !self.compact && frac > 0.04) {
        NSBezierPath *knobPath = [NSBezierPath bezierPathWithOvalInRect:knobRect];
        [[NSColor colorWithWhite:0.0 alpha:isDark ? 0.05 : 0.04] setStroke];
        knobPath.lineWidth = 0.5;
        [knobPath stroke];
    }

    [NSGraphicsContext restoreGraphicsState];

    // 3. Embedded SF Symbol inside left side of pill (vector Retina sharp)
    if (self.symbolName.length > 0) {
        CGFloat pointSize = self.compact ? 10.5 : 12.5;
        NSColor *iconTint;
        if (self.dimmed) {
            iconTint = isDark ? [NSColor colorWithWhite:1.0 alpha:0.65] : [NSColor colorWithWhite:0.2 alpha:0.65];
        } else {
            iconTint = [NSColor colorWithWhite:0.16 alpha:(self.isHoveringIcon ? 1.0 : 0.85)];
        }

        NSImageSymbolConfiguration *sizeCfg = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightSemibold];
        NSImageSymbolConfiguration *colorCfg = [NSImageSymbolConfiguration configurationWithHierarchicalColor:iconTint];
        NSImageSymbolConfiguration *symCfg = [sizeCfg configurationByApplyingConfiguration:colorCfg];
        NSImage *img = [[NSImage imageWithSystemSymbolName:self.symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:symCfg];
        if (img) {
            NSSize imgSize = img.size;
            CGFloat cx = h / 2.0;
            CGFloat cy = h / 2.0;
            NSRect iconRect = NSMakeRect(cx - imgSize.width / 2.0, cy - imgSize.height / 2.0, imgSize.width, imgSize.height);

            // Subtle hover ring if icon is clickable (e.g. Mute)
            if (self.onIconClicked && self.isHoveringIcon) {
                NSRect ring = NSMakeRect(3, 3, h - 6, h - 6);
                NSBezierPath *ringPath = [NSBezierPath bezierPathWithOvalInRect:ring];
                [[NSColor colorWithWhite:0.0 alpha:0.09] setFill];
                [ringPath fill];
            }

            [img drawInRect:iconRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        }
    }
}

#pragma mark - Interaction (Click, Drag, Hover, Scroll)

- (double)valueForPoint:(NSPoint)pt {
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat minFillW = self.symbolName.length > 0 ? h : (h * 0.85);
    CGFloat usable = MAX(1.0, w - minFillW);
    double frac = MAX(0.0, MIN(1.0, (pt.x - (minFillW / 2.0)) / usable));
    // Map full width smoothly so reaching 0 and max is effortless
    if (pt.x <= minFillW * 0.55) frac = 0.0;
    if (pt.x >= w - 4.0) frac = 1.0;
    return round(self.minValue + frac * (self.maxValue - self.minValue));
}

- (void)mouseEntered:(NSEvent *)event {
    self.isHovering = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    self.isHovering = NO;
    self.isHoveringIcon = NO;
    [self setNeedsDisplay:YES];
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    BOOL overIcon = [self pointInIconZone:pt];
    if (overIcon != self.isHoveringIcon) {
        self.isHoveringIcon = overIcon;
        [self setNeedsDisplay:YES];
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if ([self pointInIconZone:pt]) {
        self.iconPressActive = YES;
        return;
    }
    self.iconPressActive = NO;
    self.isDragging = YES;
    double newVal = [self valueForPoint:pt];
    self.value = newVal;
    if (self.onValueChanged) self.onValueChanged(newVal, NO);
}

- (void)mouseDragged:(NSEvent *)event {
    if (self.iconPressActive) return;
    self.isDragging = YES;
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    double newVal = [self valueForPoint:pt];
    if (fabs(newVal - self.value) >= 0.5) {
        self.value = newVal;
        if (self.onValueChanged) self.onValueChanged(newVal, NO);
    }
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.iconPressActive) {
        self.iconPressActive = NO;
        if ([self pointInIconZone:pt] && self.onIconClicked) {
            self.onIconClicked();
        }
        return;
    }
    if (self.isDragging) {
        double newVal = [self valueForPoint:pt];
        self.value = newVal;
        self.isDragging = NO;
        if (self.onValueChanged) self.onValueChanged(newVal, YES);
    }
}

- (void)scrollWheel:(NSEvent *)event {
    CGFloat delta = event.scrollingDeltaY;
    if (fabs(delta) < 0.01) delta = -event.scrollingDeltaX;
    if (fabs(delta) < 0.01) return;

    double sensitivity = event.hasPreciseScrollingDeltas ? 0.18 : 1.0;
    self.scrollAccumulator += delta * sensitivity;
    NSInteger steps = (NSInteger)trunc(self.scrollAccumulator);
    if (steps != 0) {
        self.scrollAccumulator -= steps;
        double target = MAX(self.minValue, MIN(self.maxValue, round(self.value + steps)));
        if (fabs(target - self.value) >= 0.5) {
            self.value = target;
            if (self.onValueChanged) self.onValueChanged(target, YES);
        }
    }
}

@end
