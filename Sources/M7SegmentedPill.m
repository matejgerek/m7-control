#import "M7SegmentedPill.h"

@interface M7SegmentedPill ()
@property (nonatomic, assign) NSInteger hoveredIndex;
@property (nonatomic, strong) NSTrackingArea *trackingArea;
@end

@implementation M7SegmentedPill

- (instancetype)initWithTitles:(NSArray<NSString *> *)titles {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _titles = [titles copy];
        _selectedIndex = -1;
        _hoveredIndex = -1;
        self.wantsLayer = YES;
    }
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
    if (_selectedIndex != selectedIndex) {
        _selectedIndex = selectedIndex;
        [self setNeedsDisplay:YES];
    }
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.trackingArea) [self removeTrackingArea:self.trackingArea];
    self.trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                     options:(NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways)
                                                       owner:self
                                                    userInfo:nil];
    [self addTrackingArea:self.trackingArea];
}

- (NSInteger)indexAtPoint:(NSPoint)pt {
    if (self.titles.count == 0) return -1;
    CGFloat segW = self.bounds.size.width / (CGFloat)self.titles.count;
    NSInteger idx = (NSInteger)floor(pt.x / segW);
    if (idx < 0 || idx >= (NSInteger)self.titles.count) return -1;
    return idx;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds = self.bounds;
    if (bounds.size.width <= 0 || bounds.size.height <= 0 || self.titles.count == 0) return;

    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;
    CGFloat radius = 8.0;

    // Outer recessed pill container
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:radius yRadius:radius];
    [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.08] : [NSColor colorWithWhite:0.0 alpha:0.06]) setFill];
    [bg fill];

    NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 0.5, 0.5) xRadius:radius - 0.5 yRadius:radius - 0.5];
    [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.09] : [NSColor colorWithWhite:0.0 alpha:0.07]) setStroke];
    border.lineWidth = 0.75;
    [border stroke];

    CGFloat pad = 2.5;
    CGFloat segW = (bounds.size.width - pad * 2.0) / (CGFloat)self.titles.count;
    CGFloat segH = bounds.size.height - pad * 2.0;

    for (NSInteger i = 0; i < (NSInteger)self.titles.count; i++) {
        NSRect segRect = NSMakeRect(pad + i * segW, pad, segW, segH);
        BOOL selected = (i == self.selectedIndex);
        BOOL hovered = (i == self.hoveredIndex && !selected);

        if (selected) {
            [NSGraphicsContext saveGraphicsState];
            NSShadow *sh = [[NSShadow alloc] init];
            sh.shadowColor = [NSColor colorWithWhite:0.0 alpha:isDark ? 0.30 : 0.14];
            sh.shadowOffset = NSMakeSize(0, -1);
            sh.shadowBlurRadius = 2.5;
            [sh set];
            NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:segRect xRadius:6.0 yRadius:6.0];
            [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.22] : [NSColor colorWithWhite:1.0 alpha:0.96]) setFill];
            [pill fill];
            [NSGraphicsContext restoreGraphicsState];
        } else if (hovered) {
            NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:segRect xRadius:6.0 yRadius:6.0];
            [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.07] : [NSColor colorWithWhite:0.0 alpha:0.04]) setFill];
            [pill fill];
        }

        NSColor *textColor = selected
            ? [NSColor labelColor]
            : (hovered ? [NSColor labelColor] : [NSColor secondaryLabelColor]);
        NSFont *font = [NSFont systemFontOfSize:11.5 weight:(selected ? NSFontWeightSemibold : NSFontWeightMedium)];
        NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: textColor};
        NSString *title = self.titles[i];
        NSSize sz = [title sizeWithAttributes:attrs];
        NSPoint textPt = NSMakePoint(segRect.origin.x + (segRect.size.width - sz.width) / 2.0,
                                     segRect.origin.y + (segRect.size.height - sz.height) / 2.0 - 0.5);
        [title drawAtPoint:textPt withAttributes:attrs];
    }
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger idx = [self indexAtPoint:pt];
    if (idx != self.hoveredIndex) {
        self.hoveredIndex = idx;
        [self setNeedsDisplay:YES];
    }
}

- (void)mouseExited:(NSEvent *)event {
    self.hoveredIndex = -1;
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger idx = [self indexAtPoint:pt];
    if (idx >= 0 && idx < (NSInteger)self.titles.count) {
        self.selectedIndex = idx;
        if (self.onSelectionChanged) {
            self.onSelectionChanged(idx);
        }
    }
}

@end
