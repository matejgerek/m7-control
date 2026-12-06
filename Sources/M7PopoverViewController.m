#import "M7PopoverViewController.h"
#import "M7Client.h"
#import "M7Config.h"
#import "M7ControlSlider.h"
#import "M7HotKeyManager.h"
#import "M7HUDWindow.h"
#import "M7SegmentedPill.h"
#import "M7ShortcutRecorder.h"

#pragma mark - Helper Views (Flipped Container, Glass Card, Hover Circle Button)

@interface M7FlippedView : NSView
@end
@implementation M7FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface M7CardView : M7FlippedView
@end
@implementation M7CardView
- (void)drawRect:(NSRect)dirtyRect {
    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:12.0 yRadius:12.0];
    [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.06] : [NSColor colorWithWhite:1.0 alpha:0.55]) setFill];
    [path fill];

    NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:11.5 yRadius:11.5];
    [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.09] : [NSColor colorWithWhite:0.0 alpha:0.06]) setStroke];
    border.lineWidth = 0.75;
    [border stroke];
}
@end

@interface M7CircleIconButton : NSView
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, strong, nullable) NSColor *activeTint;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, copy, nullable) void (^onClick)(void);
@property (nonatomic, assign) BOOL hovered;
@property (nonatomic, strong) NSTrackingArea *ta;
@end

@implementation M7CircleIconButton

- (instancetype)initWithSymbol:(NSString *)symbol tooltip:(NSString *)tooltip {
    self = [super initWithFrame:NSMakeRect(0, 0, 28, 28)];
    if (self) {
        _symbolName = [symbol copy];
        self.toolTip = tooltip;
        self.wantsLayer = YES;
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setSymbolName:(NSString *)symbolName {
    _symbolName = [symbolName copy];
    [self setNeedsDisplay:YES];
}

- (void)setActive:(BOOL)active {
    _active = active;
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.ta) [self removeTrackingArea:self.ta];
    self.ta = [[NSTrackingArea alloc] initWithRect:self.bounds
                                           options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways)
                                             owner:self
                                          userInfo:nil];
    [self addTrackingArea:self.ta];
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua, NSAppearanceNameAqua]] == NSAppearanceNameDarkAqua;
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds, 1, 1)];
    if (self.active && self.activeTint) {
        [[self.activeTint colorWithAlphaComponent:(self.hovered ? 0.28 : 0.18)] setFill];
        [circle fill];
    } else if (self.hovered) {
        [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.13] : [NSColor colorWithWhite:0.0 alpha:0.08]) setFill];
        [circle fill];
    } else {
        [(isDark ? [NSColor colorWithWhite:1.0 alpha:0.06] : [NSColor colorWithWhite:0.0 alpha:0.04]) setFill];
        [circle fill];
    }

    NSColor *tint = (self.active && self.activeTint) ? self.activeTint : [NSColor labelColor];
    if (!self.active && !self.hovered) tint = [NSColor secondaryLabelColor];
    NSImageSymbolConfiguration *sizeCfg = [NSImageSymbolConfiguration configurationWithPointSize:12.5 weight:NSFontWeightMedium];
    NSImageSymbolConfiguration *colorCfg = [NSImageSymbolConfiguration configurationWithHierarchicalColor:tint];
    NSImageSymbolConfiguration *cfg = [sizeCfg configurationByApplyingConfiguration:colorCfg];
    NSImage *img = [[NSImage imageWithSystemSymbolName:self.symbolName accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
    if (img) {
        NSRect r = NSMakeRect((self.bounds.size.width - img.size.width) / 2.0,
                              (self.bounds.size.height - img.size.height) / 2.0,
                              img.size.width, img.size.height);
        [img drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
    }
}

- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; [self setNeedsDisplay:YES]; }
- (void)mouseDown:(NSEvent *)event { if (self.onClick) self.onClick(); }

@end

#pragma mark - M7PopoverViewController

static const CGFloat kPopoverWidth = 296.0;
static const CGFloat kPad = 14.0;

@interface M7PopoverViewController ()

// State
@property (nonatomic, assign) NSInteger currentBacklight;
@property (nonatomic, assign) NSInteger currentVolume;
@property (nonatomic, assign) BOOL currentMuted;
@property (nonatomic, assign) BOOL currentPowerOn;
@property (nonatomic, copy) NSString *currentInput;
@property (nonatomic, assign) BOOL isConnected;
@property (nonatomic, assign) BOOL isOffline;
@property (nonatomic, assign) BOOL showingSettings;
@property (nonatomic, assign) BOOL pictureExpanded;
@property (nonatomic, assign) BOOL pictureLoaded;

// Picture state
@property (nonatomic, assign) NSInteger contrastVal;
@property (nonatomic, assign) NSInteger colorVal;
@property (nonatomic, assign) NSInteger sharpnessVal;
@property (nonatomic, assign) NSInteger blackLevelVal;

// Coalescing RPC dispatch state (prevents request queuing while dragging)
@property (nonatomic, assign) BOOL backlightInFlight;
@property (nonatomic, strong, nullable) NSNumber *pendingBacklight;
@property (nonatomic, assign) BOOL volumeInFlight;
@property (nonatomic, strong, nullable) NSNumber *pendingVolume;

// Root views
@property (nonatomic, strong) NSVisualEffectView *effectView;
@property (nonatomic, strong) M7FlippedView *mainContainer;
@property (nonatomic, strong) M7FlippedView *settingsContainer;

// Header
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSView *statusDot;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) M7CircleIconButton *powerButton;
@property (nonatomic, strong) M7CircleIconButton *settingsButton;

// Primary controls
@property (nonatomic, strong) NSTextField *brightnessValueLabel;
@property (nonatomic, strong) M7ControlSlider *brightnessSlider;
@property (nonatomic, strong) NSTextField *volumeValueLabel;
@property (nonatomic, strong) M7ControlSlider *volumeSlider;
@property (nonatomic, strong) M7SegmentedPill *inputPill;

// Picture disclosure
@property (nonatomic, strong) M7CardView *pictureCard;
@property (nonatomic, strong) NSButton *pictureToggleButton;
@property (nonatomic, strong) NSImageView *pictureChevron;
@property (nonatomic, strong) M7FlippedView *pictureBody;
@property (nonatomic, strong) M7ControlSlider *contrastSlider;
@property (nonatomic, strong) NSTextField *contrastLabel;
@property (nonatomic, strong) M7ControlSlider *colorSlider;
@property (nonatomic, strong) NSTextField *colorLabel;
@property (nonatomic, strong) M7ControlSlider *sharpnessSlider;
@property (nonatomic, strong) NSTextField *sharpnessLabel;
@property (nonatomic, strong) M7ControlSlider *blackLevelSlider;
@property (nonatomic, strong) NSTextField *blackLevelLabel;

// Footer
@property (nonatomic, strong) NSView *footerDivider;
@property (nonatomic, strong) NSButton *refreshButton;
@property (nonatomic, strong) NSButton *quitButton;

// Settings views
@property (nonatomic, strong) NSTextField *ipField;
@property (nonatomic, strong) NSButton *findButton;
@property (nonatomic, strong) NSTextField *pairStatusLabel;
@property (nonatomic, strong) NSButton *pairButton;
@property (nonatomic, strong) NSProgressIndicator *settingsSpinner;
@property (nonatomic, strong) NSTextField *settingsFeedbackLabel;
@property (nonatomic, strong) NSSwitch *macBriKeysSwitch;
@property (nonatomic, strong) NSSwitch *macVolKeysSwitch;
@property (nonatomic, strong) NSTextField *macKeysHintLabel;
@property (nonatomic, strong) NSMutableDictionary<NSString *, M7ShortcutRecorder *> *shortcutRecorders;
@property (nonatomic, strong) M7SegmentedPill *menuBarIconPill;
@property (nonatomic, strong) NSTextField *menuBarIconHintLabel;
@property (nonatomic, strong) NSSwitch *loginSwitch;

@end

@implementation M7PopoverViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _currentBacklight = 25;
        _currentVolume = 30;
        _currentMuted = NO;
        _currentPowerOn = YES;
        _currentInput = @"USB-C";
        _contrastVal = 50;
        _colorVal = 25;
        _sharpnessVal = 10;
        _blackLevelVal = 0;
    }
    return self;
}

- (void)viewWillDisappear {
    [super viewWillDisappear];
    for (M7ShortcutRecorder *rec in self.shortcutRecorders.allValues) {
        [rec stopRecording];
    }
}

- (void)loadView {
    NSVisualEffectView *vev = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, kPopoverWidth, 340)];
    vev.material = NSVisualEffectMaterialPopover;
    vev.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    vev.state = NSVisualEffectStateActive;
    self.effectView = vev;
    self.view = vev;

    [self buildMainView];
    [self buildSettingsView];
    [self updateLayoutAnimated:NO];
    [self syncUIFromState];
}

#pragma mark - Build Main View

- (NSTextField *)makeLabel:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color monoDigits:(BOOL)mono {
    NSTextField *tf = [NSTextField labelWithString:text];
    tf.font = mono
        ? [NSFont monospacedDigitSystemFontOfSize:size weight:weight]
        : [NSFont systemFontOfSize:size weight:weight];
    tf.textColor = color;
    tf.lineBreakMode = NSLineBreakByTruncatingTail;
    return tf;
}

- (void)buildMainView {
    M7FlippedView *root = [[M7FlippedView alloc] initWithFrame:NSMakeRect(0, 0, kPopoverWidth, 340)];
    self.mainContainer = root;
    [self.effectView addSubview:root];

    CGFloat innerW = kPopoverWidth - kPad * 2;

    // Header
    self.titleLabel = [self makeLabel:@"Samsung M7" size:13.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    self.titleLabel.frame = NSMakeRect(kPad, 13, 175, 18);
    [root addSubview:self.titleLabel];

    self.statusDot = [[NSView alloc] initWithFrame:NSMakeRect(kPad, 34, 7, 7)];
    self.statusDot.wantsLayer = YES;
    self.statusDot.layer.cornerRadius = 3.5;
    self.statusDot.layer.backgroundColor = [NSColor systemGrayColor].CGColor;
    [root addSubview:self.statusDot];

    self.statusLabel = [self makeLabel:@"Connecting…" size:11.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor] monoDigits:NO];
    self.statusLabel.frame = NSMakeRect(kPad + 11, 30, 170, 15);
    [root addSubview:self.statusLabel];

    __weak typeof(self) weakSelf = self;
    self.settingsButton = [[M7CircleIconButton alloc] initWithSymbol:@"gearshape" tooltip:@"Settings & Pairing"];
    self.settingsButton.frame = NSMakeRect(kPopoverWidth - kPad - 28, 15, 28, 28);
    self.settingsButton.onClick = ^{ [weakSelf toggleSettingsView]; };
    [root addSubview:self.settingsButton];

    self.powerButton = [[M7CircleIconButton alloc] initWithSymbol:@"power" tooltip:@"Standby / Wake Monitor"];
    self.powerButton.frame = NSMakeRect(kPopoverWidth - kPad - 28 - 34, 15, 28, 28);
    self.powerButton.activeTint = [NSColor systemGreenColor];
    self.powerButton.onClick = ^{ [weakSelf togglePower]; };
    [root addSubview:self.powerButton];

    // Card 1: Display (Brightness)
    M7CardView *briCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 54, innerW, 64)];
    [root addSubview:briCard];

    NSTextField *briTitle = [self makeLabel:@"Display" size:11.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    briTitle.frame = NSMakeRect(12, 9, 100, 15);
    [briCard addSubview:briTitle];

    self.brightnessValueLabel = [self makeLabel:@"50%" size:11.5 weight:NSFontWeightMedium color:[NSColor secondaryLabelColor] monoDigits:YES];
    self.brightnessValueLabel.alignment = NSTextAlignmentRight;
    self.brightnessValueLabel.frame = NSMakeRect(innerW - 72, 9, 60, 15);
    [briCard addSubview:self.brightnessValueLabel];

    self.brightnessSlider = [[M7ControlSlider alloc] initWithMin:0 max:50 symbol:@"sun.max.fill"];
    self.brightnessSlider.frame = NSMakeRect(10, 28, innerW - 20, 26);
    self.brightnessSlider.onValueChanged = ^(double val, BOOL isFinal) {
        [weakSelf handleBrightnessSliderChanged:(NSInteger)llround(val) isFinal:isFinal];
    };
    [briCard addSubview:self.brightnessSlider];

    // Card 2: Sound (Volume + Mute)
    M7CardView *volCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 126, innerW, 64)];
    [root addSubview:volCard];

    NSTextField *volTitle = [self makeLabel:@"Sound" size:11.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    volTitle.frame = NSMakeRect(12, 9, 100, 15);
    [volCard addSubview:volTitle];

    self.volumeValueLabel = [self makeLabel:@"30%" size:11.5 weight:NSFontWeightMedium color:[NSColor secondaryLabelColor] monoDigits:YES];
    self.volumeValueLabel.alignment = NSTextAlignmentRight;
    self.volumeValueLabel.frame = NSMakeRect(innerW - 72, 9, 60, 15);
    [volCard addSubview:self.volumeValueLabel];

    self.volumeSlider = [[M7ControlSlider alloc] initWithMin:0 max:100 symbol:@"speaker.wave.2.fill"];
    self.volumeSlider.frame = NSMakeRect(10, 28, innerW - 20, 26);
    self.volumeSlider.onValueChanged = ^(double val, BOOL isFinal) {
        [weakSelf handleVolumeSliderChanged:(NSInteger)llround(val) isFinal:isFinal];
    };
    self.volumeSlider.onIconClicked = ^{
        [weakSelf toggleMuteShowHUD:NO];
    };
    [volCard addSubview:self.volumeSlider];

    // Card 3: Input Source
    M7CardView *inCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 198, innerW, 64)];
    [root addSubview:inCard];

    NSTextField *inTitle = [self makeLabel:@"Input" size:11.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    inTitle.frame = NSMakeRect(12, 9, 100, 15);
    [inCard addSubview:inTitle];

    self.inputPill = [[M7SegmentedPill alloc] initWithTitles:@[@"USB-C", @"HDMI 1", @"HDMI 2"]];
    self.inputPill.frame = NSMakeRect(10, 28, innerW - 20, 26);
    self.inputPill.onSelectionChanged = ^(NSInteger idx) {
        [weakSelf handleInputSelected:idx];
    };
    [inCard addSubview:self.inputPill];

    // Card 4: Collapsible Picture Section (starts collapsed!)
    self.pictureCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 270, innerW, 34)];
    [root addSubview:self.pictureCard];

    self.pictureToggleButton = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, innerW, 34)];
    self.pictureToggleButton.bordered = NO;
    self.pictureToggleButton.title = @"";
    self.pictureToggleButton.target = self;
    self.pictureToggleButton.action = @selector(togglePictureExpanded);
    [self.pictureCard addSubview:self.pictureToggleButton];

    NSTextField *picTitle = [self makeLabel:@"Picture" size:11.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    picTitle.frame = NSMakeRect(12, 9, 120, 15);
    [self.pictureCard addSubview:picTitle];

    self.pictureChevron = [[NSImageView alloc] initWithFrame:NSMakeRect(innerW - 24, 10, 12, 14)];
    self.pictureChevron.image = [[NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:nil]
                                 imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];
    self.pictureChevron.contentTintColor = [NSColor secondaryLabelColor];
    [self.pictureCard addSubview:self.pictureChevron];

    self.pictureBody = [[M7FlippedView alloc] initWithFrame:NSMakeRect(0, 34, innerW, 170)];
    self.pictureBody.hidden = YES;
    [self.pictureCard addSubview:self.pictureBody];

    // 4 compact picture sliders inside pictureBody
    CGFloat py = 4;
    self.contrastSlider = [self addCompactSliderTo:self.pictureBody y:py title:@"Contrast" min:0 max:50 valueLabelOut:&_contrastLabel onChange:^(double v, BOOL f) {
        weakSelf.contrastVal = (NSInteger)llround(v);
        weakSelf.contrastLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)weakSelf.contrastVal];
        if (f) [[M7Client shared] setContrast:weakSelf.contrastVal completion:nil];
    }];
    py += 40;
    self.colorSlider = [self addCompactSliderTo:self.pictureBody y:py title:@"Color" min:0 max:50 valueLabelOut:&_colorLabel onChange:^(double v, BOOL f) {
        weakSelf.colorVal = (NSInteger)llround(v);
        weakSelf.colorLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)weakSelf.colorVal];
        if (f) [[M7Client shared] setColor:weakSelf.colorVal completion:nil];
    }];
    py += 40;
    self.sharpnessSlider = [self addCompactSliderTo:self.pictureBody y:py title:@"Sharpness" min:0 max:20 valueLabelOut:&_sharpnessLabel onChange:^(double v, BOOL f) {
        weakSelf.sharpnessVal = (NSInteger)llround(v);
        weakSelf.sharpnessLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)weakSelf.sharpnessVal];
        if (f) [[M7Client shared] setSharpness:weakSelf.sharpnessVal completion:nil];
    }];
    py += 40;
    self.blackLevelSlider = [self addCompactSliderTo:self.pictureBody y:py title:@"Black Level" min:-5 max:5 valueLabelOut:&_blackLevelLabel onChange:^(double v, BOOL f) {
        weakSelf.blackLevelVal = (NSInteger)llround(v);
        weakSelf.blackLevelLabel.stringValue = weakSelf.blackLevelVal > 0
            ? [NSString stringWithFormat:@"+%ld", (long)weakSelf.blackLevelVal]
            : [NSString stringWithFormat:@"%ld", (long)weakSelf.blackLevelVal];
        if (f) [[M7Client shared] setBlackLevel:weakSelf.blackLevelVal completion:nil];
    }];

    // Footer
    self.footerDivider = [[NSView alloc] initWithFrame:NSMakeRect(kPad, 314, innerW, 0.5)];
    self.footerDivider.wantsLayer = YES;
    self.footerDivider.layer.backgroundColor = [NSColor separatorColor].CGColor;
    [root addSubview:self.footerDivider];

    self.refreshButton = [NSButton buttonWithTitle:@"Refresh" target:self action:@selector(refreshState)];
    self.refreshButton.bordered = NO;
    self.refreshButton.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    self.refreshButton.contentTintColor = [NSColor secondaryLabelColor];
    self.refreshButton.image = [[NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:nil]
                                imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightMedium]];
    self.refreshButton.imagePosition = NSImageLeft;
    [root addSubview:self.refreshButton];

    self.quitButton = [NSButton buttonWithTitle:@"Quit" target:NSApp action:@selector(terminate:)];
    self.quitButton.bordered = NO;
    self.quitButton.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    self.quitButton.contentTintColor = [NSColor secondaryLabelColor];
    [root addSubview:self.quitButton];
}

- (M7ControlSlider *)addCompactSliderTo:(NSView *)parent
                                      y:(CGFloat)y
                                  title:(NSString *)title
                                    min:(double)min
                                    max:(double)max
                          valueLabelOut:(NSTextField * __strong *)labelOut
                               onChange:(void (^)(double, BOOL))onChange {
    CGFloat w = parent.bounds.size.width;
    NSTextField *t = [self makeLabel:title size:10.5 weight:NSFontWeightMedium color:[NSColor secondaryLabelColor] monoDigits:NO];
    t.frame = NSMakeRect(12, y, 110, 14);
    [parent addSubview:t];

    NSTextField *v = [self makeLabel:@"0" size:10.5 weight:NSFontWeightMedium color:[NSColor secondaryLabelColor] monoDigits:YES];
    v.alignment = NSTextAlignmentRight;
    v.frame = NSMakeRect(w - 56, y, 44, 14);
    [parent addSubview:v];
    if (labelOut) *labelOut = v;

    M7ControlSlider *s = [[M7ControlSlider alloc] initWithMin:min max:max symbol:nil];
    s.compact = YES;
    s.frame = NSMakeRect(10, y + 16, w - 20, 18);
    s.onValueChanged = onChange;
    [parent addSubview:s];
    return s;
}

#pragma mark - Build Settings View

- (void)buildSettingsView {
    M7FlippedView *root = [[M7FlippedView alloc] initWithFrame:NSMakeRect(0, 0, kPopoverWidth, 570)];
    root.hidden = YES;
    self.settingsContainer = root;
    [self.effectView addSubview:root];

    CGFloat innerW = kPopoverWidth - kPad * 2;

    NSTextField *hdr = [self makeLabel:@"Settings" size:13.5 weight:NSFontWeightSemibold color:[NSColor labelColor] monoDigits:NO];
    hdr.frame = NSMakeRect(kPad, 15, 160, 18);
    [root addSubview:hdr];

    NSButton *doneBtn = [NSButton buttonWithTitle:@"Done" target:self action:@selector(toggleSettingsView)];
    doneBtn.bezelStyle = NSBezelStyleRounded;
    doneBtn.controlSize = NSControlSizeSmall;
    doneBtn.frame = NSMakeRect(kPopoverWidth - kPad - 54, 12, 54, 24);
    [root addSubview:doneBtn];

    // Card 1: Connection
    M7CardView *connCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 48, innerW, 126)];
    [root addSubview:connCard];

    NSTextField *ipLbl = [self makeLabel:@"Monitor IP" size:11.0 weight:NSFontWeightSemibold color:[NSColor secondaryLabelColor] monoDigits:NO];
    ipLbl.frame = NSMakeRect(12, 10, 120, 14);
    [connCard addSubview:ipLbl];

    self.ipField = [[NSTextField alloc] initWithFrame:NSMakeRect(12, 28, innerW - 88, 24)];
    self.ipField.font = [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightRegular];
    self.ipField.placeholderString = @"192.168.1.100";
    self.ipField.stringValue = [M7Config shared].ip ?: @"";
    self.ipField.bezelStyle = NSTextFieldRoundedBezel;
    self.ipField.target = self;
    self.ipField.action = @selector(ipFieldCommitted);
    [connCard addSubview:self.ipField];

    self.findButton = [NSButton buttonWithTitle:@"Find" target:self action:@selector(autoFindMonitor)];
    self.findButton.bezelStyle = NSBezelStyleRounded;
    self.findButton.controlSize = NSControlSizeSmall;
    self.findButton.frame = NSMakeRect(innerW - 70, 28, 58, 24);
    [connCard addSubview:self.findButton];

    self.pairStatusLabel = [self makeLabel:@"Paired" size:11.5 weight:NSFontWeightMedium color:[NSColor systemGreenColor] monoDigits:NO];
    self.pairStatusLabel.frame = NSMakeRect(12, 64, 150, 16);
    [connCard addSubview:self.pairStatusLabel];

    self.pairButton = [NSButton buttonWithTitle:@"Re-Pair" target:self action:@selector(startPairing)];
    self.pairButton.bezelStyle = NSBezelStyleRounded;
    self.pairButton.controlSize = NSControlSizeSmall;
    self.pairButton.frame = NSMakeRect(innerW - 80, 60, 68, 24);
    [connCard addSubview:self.pairButton];

    self.settingsSpinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(12, 93, 14, 14)];
    self.settingsSpinner.style = NSProgressIndicatorStyleSpinning;
    self.settingsSpinner.controlSize = NSControlSizeSmall;
    self.settingsSpinner.hidden = YES;
    [connCard addSubview:self.settingsSpinner];

    self.settingsFeedbackLabel = [self makeLabel:@"Requires IP Remote enabled in M7 Network → Expert Settings." size:10.0 weight:NSFontWeightRegular color:[NSColor tertiaryLabelColor] monoDigits:NO];
    self.settingsFeedbackLabel.lineBreakMode = NSLineBreakByWordWrapping;
    self.settingsFeedbackLabel.maximumNumberOfLines = 2;
    self.settingsFeedbackLabel.frame = NSMakeRect(12, 90, innerW - 24, 28);
    [connCard addSubview:self.settingsFeedbackLabel];

    // Card 2: Keyboard Shortcuts (Native Mac Media Keys + Custom Recorders)
    M7CardView *keysCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 184, innerW, 246)];
    [root addSubview:keysCard];

    NSTextField *macBriLbl = [self makeLabel:@"⌘ + Brightness Keys" size:11.5 weight:NSFontWeightMedium color:[NSColor labelColor] monoDigits:NO];
    macBriLbl.frame = NSMakeRect(12, 11, 175, 16);
    [keysCard addSubview:macBriLbl];

    self.macBriKeysSwitch = [[NSSwitch alloc] initWithFrame:NSMakeRect(innerW - 48, 7, 38, 24)];
    self.macBriKeysSwitch.controlSize = NSControlSizeSmall;
    self.macBriKeysSwitch.target = self;
    self.macBriKeysSwitch.action = @selector(macKeysSwitchChanged);
    [keysCard addSubview:self.macBriKeysSwitch];

    NSTextField *macVolLbl = [self makeLabel:@"Mac Volume Keys" size:11.5 weight:NSFontWeightMedium color:[NSColor labelColor] monoDigits:NO];
    macVolLbl.frame = NSMakeRect(12, 37, 175, 16);
    [keysCard addSubview:macVolLbl];

    self.macVolKeysSwitch = [[NSSwitch alloc] initWithFrame:NSMakeRect(innerW - 48, 33, 38, 24)];
    self.macVolKeysSwitch.controlSize = NSControlSizeSmall;
    self.macVolKeysSwitch.target = self;
    self.macVolKeysSwitch.action = @selector(macKeysSwitchChanged);
    [keysCard addSubview:self.macVolKeysSwitch];

    self.macKeysHintLabel = [self makeLabel:@"⌘ + Brightness keys control M7 (uses Accessibility)." size:10.0 weight:NSFontWeightRegular color:[NSColor tertiaryLabelColor] monoDigits:NO];
    self.macKeysHintLabel.frame = NSMakeRect(12, 60, innerW - 24, 14);
    [keysCard addSubview:self.macKeysHintLabel];

    NSView *sep1 = [[NSView alloc] initWithFrame:NSMakeRect(12, 82, innerW - 24, 0.5)];
    sep1.wantsLayer = YES;
    sep1.layer.backgroundColor = [NSColor separatorColor].CGColor;
    [keysCard addSubview:sep1];

    NSTextField *customHdr = [self makeLabel:@"Custom Shortcuts" size:10.5 weight:NSFontWeightSemibold color:[NSColor secondaryLabelColor] monoDigits:NO];
    customHdr.frame = NSMakeRect(12, 90, 160, 14);
    [keysCard addSubview:customHdr];

    self.shortcutRecorders = [NSMutableDictionary dictionary];
    NSArray<NSArray<NSString *> *> *rows = @[
        @[@"Brightness Up",   kM7ActionBrightnessUp],
        @[@"Brightness Down", kM7ActionBrightnessDown],
        @[@"Volume Up",       kM7ActionVolumeUp],
        @[@"Volume Down",     kM7ActionVolumeDown],
        @[@"Mute Toggle",     kM7ActionMute]
    ];

    CGFloat ry = 109.0;
    for (NSArray<NSString *> *row in rows) {
        NSString *labelText = row[0];
        NSString *actionKey = row[1];

        NSTextField *lbl = [self makeLabel:labelText size:11.5 weight:NSFontWeightRegular color:[NSColor labelColor] monoDigits:NO];
        lbl.frame = NSMakeRect(12, ry + 3, 130, 16);
        [keysCard addSubview:lbl];

        M7ShortcutRecorder *rec = [[M7ShortcutRecorder alloc] initWithFrame:NSMakeRect(innerW - 104, ry, 92, 22)];
        rec.combo = [[M7Config shared] shortcutForAction:actionKey];
        rec.onComboChanged = ^(M7KeyCombo * _Nullable combo) {
            [[M7Config shared] setShortcut:combo forAction:actionKey];
            [[M7HotKeyManager shared] reloadAll];
        };
        [keysCard addSubview:rec];
        self.shortcutRecorders[actionKey] = rec;
        ry += 26.0;
    }

    // Card 3: General (Menu Bar Icon + Launch at Login)
    M7CardView *generalCard = [[M7CardView alloc] initWithFrame:NSMakeRect(kPad, 440, innerW, 116)];
    [root addSubview:generalCard];

    NSTextField *menuBarLbl = [self makeLabel:@"Menu Bar Icon" size:11.5 weight:NSFontWeightMedium color:[NSColor labelColor] monoDigits:NO];
    menuBarLbl.frame = NSMakeRect(12, 10, 170, 16);
    [generalCard addSubview:menuBarLbl];

    self.menuBarIconPill = [[M7SegmentedPill alloc] initWithTitles:@[@"Always", @"Connected", @"Off"]];
    self.menuBarIconPill.frame = NSMakeRect(12, 30, innerW - 24, 26);
    self.menuBarIconPill.selectedIndex = [M7Config shared].menuBarIconMode;
    __weak typeof(self) weakSelf = self;
    self.menuBarIconPill.onSelectionChanged = ^(NSInteger idx) {
        [weakSelf menuBarIconModeChanged:idx];
    };
    [generalCard addSubview:self.menuBarIconPill];

    self.menuBarIconHintLabel = [self makeLabel:@"" size:10.0 weight:NSFontWeightRegular color:[NSColor tertiaryLabelColor] monoDigits:NO];
    self.menuBarIconHintLabel.frame = NSMakeRect(12, 60, innerW - 24, 14);
    [generalCard addSubview:self.menuBarIconHintLabel];

    NSView *sep2 = [[NSView alloc] initWithFrame:NSMakeRect(12, 80, innerW - 24, 0.5)];
    sep2.wantsLayer = YES;
    sep2.layer.backgroundColor = [NSColor separatorColor].CGColor;
    [generalCard addSubview:sep2];

    NSTextField *loginLbl = [self makeLabel:@"Launch at Login" size:11.5 weight:NSFontWeightMedium color:[NSColor labelColor] monoDigits:NO];
    loginLbl.frame = NSMakeRect(12, 89, 160, 16);
    [generalCard addSubview:loginLbl];

    self.loginSwitch = [[NSSwitch alloc] initWithFrame:NSMakeRect(innerW - 48, 85, 38, 24)];
    self.loginSwitch.controlSize = NSControlSizeSmall;
    self.loginSwitch.state = [[M7Config shared] isLaunchAtLoginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
    self.loginSwitch.target = self;
    self.loginSwitch.action = @selector(loginSwitchChanged);
    [generalCard addSubview:self.loginSwitch];
}

#pragma mark - Layout Sizing

- (void)updateLayoutAnimated:(BOOL)animated {
    CGFloat innerW = kPopoverWidth - kPad * 2;
    CGFloat totalH;

    if (self.showingSettings) {
        self.mainContainer.hidden = YES;
        self.settingsContainer.hidden = NO;
        totalH = 570.0;
        self.settingsContainer.frame = NSMakeRect(0, 0, kPopoverWidth, totalH);
        [self refreshSettingsLabels];
    } else {
        self.mainContainer.hidden = NO;
        self.settingsContainer.hidden = YES;

        CGFloat picH = self.pictureExpanded ? 206.0 : 34.0;
        self.pictureCard.frame = NSMakeRect(kPad, 270, innerW, picH);
        self.pictureBody.hidden = !self.pictureExpanded;
        NSString *chev = self.pictureExpanded ? @"chevron.down" : @"chevron.right";
        self.pictureChevron.image = [[NSImage imageWithSystemSymbolName:chev accessibilityDescription:nil]
                                     imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10.5 weight:NSFontWeightSemibold]];

        CGFloat footerY = CGRectGetMaxY(self.pictureCard.frame) + 12.0;
        self.footerDivider.frame = NSMakeRect(kPad, footerY, innerW, 0.5);
        self.refreshButton.frame = NSMakeRect(kPad - 4, footerY + 6, 78, 22);
        self.quitButton.frame = NSMakeRect(kPopoverWidth - kPad - 40, footerY + 6, 44, 22);

        totalH = footerY + 34.0;
        self.mainContainer.frame = NSMakeRect(0, 0, kPopoverWidth, totalH);
    }

    NSSize newSize = NSMakeSize(kPopoverWidth, totalH);
    self.preferredContentSize = newSize;
    self.view.frame = NSMakeRect(0, 0, newSize.width, newSize.height);
    if (self.onPreferredSizeChanged) {
        self.onPreferredSizeChanged(newSize);
    }
}

#pragma mark - State & UI Sync

- (NSString *)speakerSymbolForVolume:(NSInteger)vol muted:(BOOL)muted {
    if (muted || vol <= 0) return @"speaker.slash.fill";
    if (vol < 34) return @"speaker.wave.1.fill";
    if (vol < 68) return @"speaker.wave.2.fill";
    return @"speaker.wave.3.fill";
}

- (NSString *)sunSymbolForBacklight:(NSInteger)bl {
    return bl <= 10 ? @"sun.min.fill" : @"sun.max.fill";
}

- (NSInteger)percentForBacklight:(NSInteger)bl {
    return (NSInteger)llround((double)bl * 2.0); // 0..50 -> 0..100%
}

- (void)syncUIFromState {
    // Status dot & text
    if ([M7Config shared].token.length == 0) {
        self.statusDot.layer.backgroundColor = [NSColor systemOrangeColor].CGColor;
        self.statusLabel.stringValue = @"Not paired — open Settings";
    } else if (self.isOffline) {
        self.statusDot.layer.backgroundColor = [NSColor systemGrayColor].CGColor;
        self.statusLabel.stringValue = @"Standby / Offline";
    } else if (!self.isConnected) {
        self.statusDot.layer.backgroundColor = [NSColor systemGrayColor].CGColor;
        self.statusLabel.stringValue = @"Connecting…";
    } else if (!self.currentPowerOn) {
        self.statusDot.layer.backgroundColor = [NSColor systemOrangeColor].CGColor;
        self.statusLabel.stringValue = @"Standby";
    } else {
        self.statusDot.layer.backgroundColor = [NSColor systemGreenColor].CGColor;
        self.statusLabel.stringValue = [NSString stringWithFormat:@"Connected · %@", self.currentInput ?: @"USB-C"];
    }

    self.powerButton.active = (self.isConnected && self.currentPowerOn);

    // Brightness
    if (!self.brightnessSlider.isDragging) {
        self.brightnessSlider.value = self.currentBacklight;
    }
    self.brightnessSlider.symbolName = [self sunSymbolForBacklight:self.currentBacklight];
    self.brightnessSlider.dimmed = self.isOffline || !self.currentPowerOn;
    self.brightnessValueLabel.stringValue = [NSString stringWithFormat:@"%ld%%", (long)[self percentForBacklight:self.currentBacklight]];

    // Volume
    if (!self.volumeSlider.isDragging) {
        self.volumeSlider.value = self.currentVolume;
    }
    self.volumeSlider.symbolName = [self speakerSymbolForVolume:self.currentVolume muted:self.currentMuted];
    self.volumeSlider.dimmed = self.currentMuted || self.isOffline || !self.currentPowerOn;
    self.volumeValueLabel.stringValue = self.currentMuted ? @"Muted" : [NSString stringWithFormat:@"%ld%%", (long)self.currentVolume];

    // Input
    NSString *up = [[self.currentInput ?: @"" stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
    if ([up isEqualToString:@"USB-C"] || [up isEqualToString:@"USBC"]) {
        self.inputPill.selectedIndex = 0;
    } else if ([up isEqualToString:@"HDMI1"]) {
        self.inputPill.selectedIndex = 1;
    } else if ([up isEqualToString:@"HDMI2"]) {
        self.inputPill.selectedIndex = 2;
    } else {
        self.inputPill.selectedIndex = -1;
    }

    // Picture sliders
    self.contrastSlider.value = self.contrastVal;
    self.contrastLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)self.contrastVal];
    self.colorSlider.value = self.colorVal;
    self.colorLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)self.colorVal];
    self.sharpnessSlider.value = self.sharpnessVal;
    self.sharpnessLabel.stringValue = [NSString stringWithFormat:@"%ld", (long)self.sharpnessVal];
    self.blackLevelSlider.value = self.blackLevelVal;
    self.blackLevelLabel.stringValue = self.blackLevelVal > 0
        ? [NSString stringWithFormat:@"+%ld", (long)self.blackLevelVal]
        : [NSString stringWithFormat:@"%ld", (long)self.blackLevelVal];
}

- (void)refreshState {
    if ([M7Config shared].token.length == 0) {
        self.isConnected = NO;
        self.isOffline = NO;
        [self syncUIFromState];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [[M7Client shared] fetchStateWithCompletion:^(M7MonitorState *state, NSError *error) {
        if (!weakSelf) return;
        if (error || !state) {
            weakSelf.isConnected = NO;
            weakSelf.isOffline = (error.code != 401);
            if (error.code == 401) {
                weakSelf.statusDot.layer.backgroundColor = [NSColor systemOrangeColor].CGColor;
                weakSelf.statusLabel.stringValue = @"Pairing needed (Settings)";
            } else {
                [weakSelf syncUIFromState];
            }
            return;
        }

        weakSelf.isConnected = YES;
        weakSelf.isOffline = NO;
        if (!weakSelf.brightnessSlider.isDragging && !weakSelf.backlightInFlight) {
            weakSelf.currentBacklight = state.backlight;
        }
        if (!weakSelf.volumeSlider.isDragging && !weakSelf.volumeInFlight) {
            weakSelf.currentVolume = state.volume;
        }
        weakSelf.currentMuted = state.muted;
        weakSelf.currentPowerOn = state.powerOn;
        weakSelf.currentInput = state.inputSource ?: @"USB-C";
        [weakSelf syncUIFromState];

        if (weakSelf.pictureExpanded && !weakSelf.pictureLoaded) {
            [weakSelf loadPictureSettings];
        }
    }];
}

- (void)loadPictureSettings {
    __weak typeof(self) weakSelf = self;
    [[M7Client shared] fetchPictureStateWithCompletion:^(M7PictureState *ps, NSError *err) {
        if (!weakSelf || !ps) return;
        weakSelf.pictureLoaded = YES;
        weakSelf.contrastVal = ps.contrast;
        weakSelf.colorVal = ps.color;
        weakSelf.sharpnessVal = ps.sharpness;
        weakSelf.blackLevelVal = ps.blackLevel;
        [weakSelf syncUIFromState];
    }];
}

#pragma mark - Coalesced Slider & Hardware Actions

- (void)handleBrightnessSliderChanged:(NSInteger)val isFinal:(BOOL)isFinal {
    self.currentBacklight = MAX(0, MIN(50, val));
    self.brightnessSlider.symbolName = [self sunSymbolForBacklight:self.currentBacklight];
    self.brightnessValueLabel.stringValue = [NSString stringWithFormat:@"%ld%%", (long)[self percentForBacklight:self.currentBacklight]];
    [self enqueueBacklightWrite:self.currentBacklight];
}

- (void)enqueueBacklightWrite:(NSInteger)val {
    self.pendingBacklight = @(val);
    if (self.backlightInFlight) return;
    [self flushBacklightWrite];
}

- (void)flushBacklightWrite {
    if (!self.pendingBacklight) {
        self.backlightInFlight = NO;
        return;
    }
    NSInteger target = self.pendingBacklight.integerValue;
    self.pendingBacklight = nil;
    self.backlightInFlight = YES;

    __weak typeof(self) weakSelf = self;
    [[M7Client shared] setBacklight:target completion:^(NSInteger applied, NSError *err) {
        if (!weakSelf) return;
        if (!err) {
            weakSelf.isConnected = YES;
            weakSelf.isOffline = NO;
        }
        if (weakSelf.pendingBacklight) {
            [weakSelf flushBacklightWrite];
        } else {
            weakSelf.backlightInFlight = NO;
        }
    }];
}

- (void)handleVolumeSliderChanged:(NSInteger)val isFinal:(BOOL)isFinal {
    self.currentVolume = MAX(0, MIN(100, val));
    if (self.currentMuted && self.currentVolume > 0) {
        self.currentMuted = NO;
        [[M7Client shared] setMuted:NO completion:nil];
    }
    self.volumeSlider.symbolName = [self speakerSymbolForVolume:self.currentVolume muted:self.currentMuted];
    self.volumeSlider.dimmed = NO;
    self.volumeValueLabel.stringValue = [NSString stringWithFormat:@"%ld%%", (long)self.currentVolume];
    [self enqueueVolumeWrite:self.currentVolume];
}

- (void)enqueueVolumeWrite:(NSInteger)val {
    self.pendingVolume = @(val);
    if (self.volumeInFlight) return;
    [self flushVolumeWrite];
}

- (void)flushVolumeWrite {
    if (!self.pendingVolume) {
        self.volumeInFlight = NO;
        return;
    }
    NSInteger target = self.pendingVolume.integerValue;
    self.pendingVolume = nil;
    self.volumeInFlight = YES;

    __weak typeof(self) weakSelf = self;
    [[M7Client shared] setVolume:target completion:^(NSInteger applied, NSError *err) {
        if (!weakSelf) return;
        if (weakSelf.pendingVolume) {
            [weakSelf flushVolumeWrite];
        } else {
            weakSelf.volumeInFlight = NO;
        }
    }];
}

- (void)handleInputSelected:(NSInteger)idx {
    NSArray<NSString *> *apiSources = @[@"USB-C", @"HDMI1", @"HDMI2"];
    if (idx < 0 || idx >= (NSInteger)apiSources.count) return;
    NSString *source = apiSources[idx];
    self.currentInput = source;
    [self syncUIFromState];

    __weak typeof(self) weakSelf = self;
    [[M7Client shared] setInputSource:source completion:^(NSString *applied, NSError *err) {
        if (!weakSelf) return;
        if (!err && applied.length > 0) {
            weakSelf.currentInput = applied;
            [weakSelf syncUIFromState];
        }
    }];
}

- (void)togglePower {
    BOOL targetOn = !(self.isConnected && self.currentPowerOn);
    self.currentPowerOn = targetOn;
    [self syncUIFromState];

    __weak typeof(self) weakSelf = self;
    [[M7Client shared] setPower:targetOn completion:^(BOOL applied, NSError *err) {
        if (!weakSelf) return;
        if (!err) {
            weakSelf.isConnected = YES;
            weakSelf.isOffline = NO;
            weakSelf.currentPowerOn = applied;
        }
        [weakSelf syncUIFromState];
        if (targetOn) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf refreshState];
            });
        }
    }];
}

- (void)togglePictureExpanded {
    self.pictureExpanded = !self.pictureExpanded;
    [self updateLayoutAnimated:YES];
    if (self.pictureExpanded) {
        [self loadPictureSettings];
    }
}

#pragma mark - Global Hotkey & Quick Preset Entry Points

- (void)nudgeBacklightBy:(NSInteger)delta showHUD:(BOOL)showHUD {
    NSInteger next = MAX(0, MIN(50, self.currentBacklight + delta));
    self.currentBacklight = next;
    [self syncUIFromState];
    [self enqueueBacklightWrite:next];
    if (showHUD) {
        NSInteger pct = [self percentForBacklight:next];
        [[M7HUDWindow shared] showWithSymbol:[self sunSymbolForBacklight:next]
                                    fraction:(double)next / 50.0
                                       label:[NSString stringWithFormat:@"%ld%%", (long)pct]
                                      dimmed:NO];
    }
}

- (void)setPresetBacklight:(NSInteger)backlight showHUD:(BOOL)showHUD {
    NSInteger clamped = MAX(0, MIN(50, backlight));
    self.currentBacklight = clamped;
    [self syncUIFromState];
    [self enqueueBacklightWrite:clamped];
    if (showHUD) {
        NSInteger pct = [self percentForBacklight:clamped];
        [[M7HUDWindow shared] showWithSymbol:[self sunSymbolForBacklight:clamped]
                                    fraction:(double)clamped / 50.0
                                       label:[NSString stringWithFormat:@"%ld%%", (long)pct]
                                      dimmed:NO];
    }
}

- (void)nudgeVolumeBy:(NSInteger)delta showHUD:(BOOL)showHUD {
    NSInteger next = MAX(0, MIN(100, self.currentVolume + delta));
    self.currentVolume = next;
    if (self.currentMuted && next > 0) {
        self.currentMuted = NO;
        [[M7Client shared] setMuted:NO completion:nil];
    }
    [self syncUIFromState];
    [self enqueueVolumeWrite:next];
    if (showHUD) {
        [[M7HUDWindow shared] showWithSymbol:[self speakerSymbolForVolume:next muted:NO]
                                    fraction:(double)next / 100.0
                                       label:[NSString stringWithFormat:@"%ld%%", (long)next]
                                      dimmed:NO];
    }
}

- (void)toggleMuteShowHUD:(BOOL)showHUD {
    BOOL next = !self.currentMuted;
    self.currentMuted = next;
    [self syncUIFromState];
    [[M7Client shared] setMuted:next completion:nil];
    if (showHUD) {
        [[M7HUDWindow shared] showWithSymbol:[self speakerSymbolForVolume:self.currentVolume muted:next]
                                    fraction:next ? 0.0 : ((double)self.currentVolume / 100.0)
                                       label:next ? @"Muted" : [NSString stringWithFormat:@"%ld%%", (long)self.currentVolume]
                                      dimmed:next];
    }
}

#pragma mark - Settings Actions

- (void)toggleSettingsView {
    if (self.showingSettings) {
        for (M7ShortcutRecorder *rec in self.shortcutRecorders.allValues) {
            [rec stopRecording];
        }
        [self ipFieldCommitted];
    }
    self.showingSettings = !self.showingSettings;
    [self updateLayoutAnimated:NO];
    if (!self.showingSettings) {
        [self refreshState];
    }
}

- (void)refreshSettingsLabels {
    M7Config *cfg = [M7Config shared];
    self.ipField.stringValue = cfg.ip ?: @"";
    BOOL paired = cfg.token.length > 0;
    self.pairStatusLabel.stringValue = paired ? @"Paired ✓" : @"Not paired";
    self.pairStatusLabel.textColor = paired ? [NSColor systemGreenColor] : [NSColor systemOrangeColor];
    self.pairButton.title = paired ? @"Re-Pair" : @"Pair Now";
    self.macBriKeysSwitch.state = cfg.macBrightnessKeysEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.macVolKeysSwitch.state = cfg.macVolumeKeysEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    for (NSString *k in self.shortcutRecorders) {
        self.shortcutRecorders[k].combo = [cfg shortcutForAction:k];
    }
    [self updateMacKeysHint];
    self.menuBarIconPill.selectedIndex = cfg.menuBarIconMode;
    [self updateMenuBarIconHint];
    self.loginSwitch.state = [cfg isLaunchAtLoginEnabled] ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)updateMacKeysHint {
    M7Config *cfg = [M7Config shared];
    BOOL anyMacKey = cfg.macBrightnessKeysEnabled || cfg.macVolumeKeysEnabled;
    if (anyMacKey && ![[M7HotKeyManager shared] isAccessibilityTrusted]) {
        self.macKeysHintLabel.stringValue = @"Enable M7 Control in Privacy → Accessibility.";
        self.macKeysHintLabel.textColor = [NSColor systemOrangeColor];
    } else if (anyMacKey) {
        self.macKeysHintLabel.stringValue = @"Active — use ⌘ + Brightness keys from anywhere.";
        self.macKeysHintLabel.textColor = [NSColor systemGreenColor];
    } else {
        self.macKeysHintLabel.stringValue = @"⌘ + Brightness keys control M7 (uses Accessibility).";
        self.macKeysHintLabel.textColor = [NSColor tertiaryLabelColor];
    }
}

- (void)ipFieldCommitted {
    NSString *trimmed = [self.ipField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0 && ![trimmed isEqualToString:[M7Config shared].ip]) {
        [M7Config shared].ip = trimmed;
        [[M7Config shared] save];
    }
}

- (void)setSettingsBusy:(BOOL)busy message:(NSString *)msg {
    self.settingsSpinner.hidden = !busy;
    if (busy) [self.settingsSpinner startAnimation:nil];
    else [self.settingsSpinner stopAnimation:nil];

    CGFloat innerW = kPopoverWidth - kPad * 2;
    self.settingsFeedbackLabel.frame = busy
        ? NSMakeRect(32, 90, innerW - 44, 28)
        : NSMakeRect(12, 90, innerW - 24, 28);
    self.settingsFeedbackLabel.stringValue = msg;
    self.findButton.enabled = !busy;
    self.pairButton.enabled = !busy;
}

- (void)autoFindMonitor {
    [self setSettingsBusy:YES message:@"Scanning local Wi-Fi for Samsung M7…"];
    __weak typeof(self) weakSelf = self;
    [[M7Client shared] discoverMonitorWithCompletion:^(NSString *ip, NSString *mac, NSString *name) {
        if (!weakSelf) return;
        if (ip.length > 0) {
            M7Config *cfg = [M7Config shared];
            cfg.ip = ip;
            if (mac.length > 0) cfg.mac = mac;
            [cfg save];
            weakSelf.ipField.stringValue = ip;
            [weakSelf setSettingsBusy:NO message:[NSString stringWithFormat:@"Found %@ at %@", name ?: @"Samsung M7", ip]];
        } else {
            [weakSelf setSettingsBusy:NO message:@"No Samsung M7 found on this Wi-Fi subnet."];
        }
    }];
}

- (void)startPairing {
    [self ipFieldCommitted];
    NSString *ip = [M7Config shared].ip;
    if (ip.length == 0) {
        [self setSettingsBusy:NO message:@"Enter the monitor IP or click Find first."];
        return;
    }
    [self setSettingsBusy:YES message:@"Click Allow on your Samsung M7 using the remote…"];
    __weak typeof(self) weakSelf = self;
    [[M7Client shared] pairWithIP:ip completion:^(NSString *token, NSError *err) {
        if (!weakSelf) return;
        if (token.length > 0) {
            [weakSelf refreshSettingsLabels];
            [weakSelf setSettingsBusy:NO message:@"Paired successfully! Ready to control your M7."];
            [weakSelf refreshState];
        } else {
            [weakSelf setSettingsBusy:NO message:err.localizedDescription ?: @"Pairing failed."];
        }
    }];
}

- (void)macKeysSwitchChanged {
    M7Config *cfg = [M7Config shared];
    cfg.macBrightnessKeysEnabled = (self.macBriKeysSwitch.state == NSControlStateValueOn);
    cfg.macVolumeKeysEnabled = (self.macVolKeysSwitch.state == NSControlStateValueOn);
    [cfg save];

    if ((cfg.macBrightnessKeysEnabled || cfg.macVolumeKeysEnabled) && ![[M7HotKeyManager shared] isAccessibilityTrusted]) {
        __weak typeof(self) weakSelf = self;
        [M7HotKeyManager shared].onTrustStateChanged = ^(BOOL trusted) {
            [weakSelf updateMacKeysHint];
        };
        [[M7HotKeyManager shared] requestAccessibilityPrompt];
    }
    [[M7HotKeyManager shared] reloadAll];
    [self updateMacKeysHint];
}

- (void)updateMenuBarIconHint {
    switch ([M7Config shared].menuBarIconMode) {
        case M7MenuBarIconModeAlways:
            self.menuBarIconHintLabel.stringValue = @"Always shown in the menu bar.";
            break;
        case M7MenuBarIconModeWhenConnected:
            self.menuBarIconHintLabel.stringValue = @"Shown only when monitor is connected to Mac.";
            break;
        case M7MenuBarIconModeNever:
            self.menuBarIconHintLabel.stringValue = @"Re-open app from Spotlight to show controls.";
            break;
    }
}

- (void)menuBarIconModeChanged:(NSInteger)idx {
    M7MenuBarIconMode mode = (idx == 0) ? M7MenuBarIconModeAlways
                           : (idx == 2) ? M7MenuBarIconModeNever
                                        : M7MenuBarIconModeWhenConnected;
    M7Config *cfg = [M7Config shared];
    cfg.menuBarIconMode = mode;
    [cfg save];
    [self updateMenuBarIconHint];
    if (self.onMenuBarIconModeChanged) {
        self.onMenuBarIconModeChanged();
    }
}

- (void)loginSwitchChanged {
    BOOL on = (self.loginSwitch.state == NSControlStateValueOn);
    [[M7Config shared] setLaunchAtLoginEnabled:on];
}

@end
