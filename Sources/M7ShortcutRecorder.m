#import "M7ShortcutRecorder.h"
#import "M7HotKeyManager.h"
#import <Carbon/Carbon.h>

@interface M7ShortcutRecorder ()
@property (nonatomic, assign) BOOL recording;
@property (nonatomic, assign) BOOL hovered;
@property (nonatomic, assign) BOOL hoverClear;
@property (nonatomic, strong, nullable) id localMonitor;
@property (nonatomic, strong) NSTrackingArea *ta;
@end

@implementation M7ShortcutRecorder

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
    }
    return self;
}

- (void)dealloc {
    [self stopRecording];
}

- (BOOL)isFlipped { return YES; }

- (void)setCombo:(M7KeyCombo *)combo {
    _combo = combo;
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.ta) [self removeTrackingArea:self.ta];
    self.ta = [[NSTrackingArea alloc] initWithRect:self.bounds
                                           options:(NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways)
                                             owner:self
                                          userInfo:nil];
    [self addTrackingArea:self.ta];
}

- (NSRect)clearRect {
    CGFloat h = self.bounds.size.height;
    return NSMakeRect(self.bounds.size.width - h, 0, h, h);
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds = self.bounds;
    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;
    CGFloat radius = 6.0;

    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:radius yRadius:radius];
    if (self.recording) {
        [[[NSColor controlAccentColor] colorWithAlphaComponent:0.18] setFill];
        [bg fill];
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 0.75, 0.75) xRadius:radius - 0.5 yRadius:radius - 0.5];
        [[NSColor controlAccentColor] setStroke];
        ring.lineWidth = 1.5;
        [ring stroke];
    } else {
        NSColor *fill = isDark
            ? [NSColor colorWithWhite:1.0 alpha:(self.hovered ? 0.14 : 0.08)]
            : [NSColor colorWithWhite:0.0 alpha:(self.hovered ? 0.09 : 0.05)];
        [fill setFill];
        [bg fill];

        NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, 0.5, 0.5) xRadius:radius - 0.5 yRadius:radius - 0.5];
        [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.12] : [NSColor colorWithWhite:0.0 alpha:0.09]) setStroke];
        border.lineWidth = 0.75;
        [border stroke];
    }

    NSString *text;
    NSColor *textColor;
    NSFont *font;
    BOOL showClear = (!self.recording && self.combo != nil && self.hovered);

    if (self.recording) {
        text = @"Type keys…";
        textColor = [NSColor controlAccentColor];
        font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium];
    } else if (self.combo) {
        text = [M7HotKeyManager displayStringForCombo:self.combo];
        textColor = [NSColor labelColor];
        font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium];
    } else {
        text = @"Record";
        textColor = self.hovered ? [NSColor secondaryLabelColor] : [NSColor tertiaryLabelColor];
        font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightRegular];
    }

    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: textColor};
    NSSize sz = [text sizeWithAttributes:attrs];
    CGFloat usableW = showClear ? (bounds.size.width - 14.0) : bounds.size.width;
    NSPoint pt = NSMakePoint((usableW - sz.width) / 2.0, (bounds.size.height - sz.height) / 2.0 - 0.5);
    [text drawAtPoint:pt withAttributes:attrs];

    if (showClear) {
        NSColor *xColor = self.hoverClear ? [NSColor labelColor] : [NSColor tertiaryLabelColor];
        NSImageSymbolConfiguration *sizeCfg = [NSImageSymbolConfiguration configurationWithPointSize:9.0 weight:NSFontWeightBold];
        NSImageSymbolConfiguration *colCfg = [NSImageSymbolConfiguration configurationWithHierarchicalColor:xColor];
        NSImage *xImg = [[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Clear"]
                         imageWithSymbolConfiguration:[sizeCfg configurationByApplyingConfiguration:colCfg]];
        if (xImg) {
            NSRect cr = [self clearRect];
            NSRect ir = NSMakeRect(NSMidX(cr) - xImg.size.width / 2.0,
                                   NSMidY(cr) - xImg.size.height / 2.0,
                                   xImg.size.width, xImg.size.height);
            [xImg drawInRect:ir fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
        }
    }
}

- (void)startRecording {
    if (self.recording) return;
    self.recording = YES;
    [[M7HotKeyManager shared] setCustomHotKeysPaused:YES];
    [self setNeedsDisplay:YES];

    __weak typeof(self) weakSelf = self;
    self.localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskKeyDown | NSEventMaskLeftMouseDown)
                                                              handler:^NSEvent * _Nullable(NSEvent *event) {
        if (!weakSelf || !weakSelf.recording) return event;

        if (event.type == NSEventTypeLeftMouseDown) {
            NSPoint p = [weakSelf convertPoint:event.locationInWindow fromView:nil];
            if (!NSPointInRect(p, weakSelf.bounds)) {
                [weakSelf stopRecording];
            }
            return event;
        }

        UInt32 keyCode = event.keyCode;
        UInt32 mods = [M7HotKeyManager carbonModifiersFromEventFlags:event.modifierFlags];

        // Escape cancels recording
        if (keyCode == kVK_Escape && mods == 0) {
            [weakSelf stopRecording];
            return nil;
        }

        // Delete / Backspace with no modifiers clears shortcut
        if ((keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) && mods == 0) {
            weakSelf.combo = nil;
            [weakSelf stopRecording];
            if (weakSelf.onComboChanged) weakSelf.onComboChanged(nil);
            return nil;
        }

        // Require at least one modifier OR a function key (F1-F20)
        if (mods == 0 && ![M7HotKeyManager isFunctionKeyCode:keyCode]) {
            NSBeep();
            return nil;
        }

        M7KeyCombo *newCombo = [M7KeyCombo comboWithKeyCode:keyCode modifiers:mods];
        weakSelf.combo = newCombo;
        [weakSelf stopRecording];
        if (weakSelf.onComboChanged) weakSelf.onComboChanged(newCombo);
        return nil;
    }];
}

- (void)stopRecording {
    if (!self.recording) return;
    self.recording = NO;
    if (self.localMonitor) {
        [NSEvent removeMonitor:self.localMonitor];
        self.localMonitor = nil;
    }
    [[M7HotKeyManager shared] setCustomHotKeysPaused:NO];
    [self setNeedsDisplay:YES];
}

- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; self.hoverClear = NO; [self setNeedsDisplay:YES]; }

- (void)mouseMoved:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    BOOL overClear = (self.combo != nil && !self.recording && NSPointInRect(pt, [self clearRect]));
    if (overClear != self.hoverClear) {
        self.hoverClear = overClear;
        [self setNeedsDisplay:YES];
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (!self.recording && self.combo != nil && NSPointInRect(pt, [self clearRect])) {
        self.combo = nil;
        if (self.onComboChanged) self.onComboChanged(nil);
        [self setNeedsDisplay:YES];
        return;
    }
    if (self.recording) {
        [self stopRecording];
    } else {
        [self startRecording];
    }
}

@end
