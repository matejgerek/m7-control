#import "M7HotKeyManager.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <IOKit/hidsystem/ev_keymap.h>

static const OSType kM7HotKeySignature = 'M7CT';

@interface M7HotKeyManager ()
@property (nonatomic, assign) EventHandlerRef handlerRef;
@property (nonatomic, strong) NSMutableArray<NSValue *> *registeredRefs;
@property (nonatomic, assign) BOOL customPaused;
@property (nonatomic, assign) CFMachPortRef mediaTap;
@property (nonatomic, assign) CFRunLoopSourceRef mediaRunLoopSource;
@property (nonatomic, strong, nullable) NSTimer *trustPollTimer;
@end

static OSStatus M7CarbonHotKeyHandler(EventHandlerCallRef nextHandler, EventRef theEvent, void *userData) {
    EventHotKeyID hkID;
    OSStatus status = GetEventParameter(theEvent, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hkID), NULL, &hkID);
    if (status == noErr && hkID.signature == kM7HotKeySignature) {
        M7HotKeyManager *mgr = (__bridge M7HotKeyManager *)userData;
        if (mgr.onAction) {
            M7HotKeyAction action = (M7HotKeyAction)hkID.id;
            dispatch_async(dispatch_get_main_queue(), ^{
                mgr.onAction(action);
            });
        }
    }
    return noErr;
}

static BOOL M7OnlyCommandHeld(CGEventRef event, NSEvent * _Nullable nsEvent) {
    CGEventFlags flags = CGEventGetFlags(event);
    BOOL hasCmd = (flags & kCGEventFlagMaskCommand) != 0;
    BOOL hasOther = (flags & (kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskShift)) != 0;
    if (nsEvent) {
        NSEventModifierFlags mf = nsEvent.modifierFlags;
        if (mf & NSEventModifierFlagCommand) hasCmd = YES;
        if (mf & (NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift)) hasOther = YES;
    }
    return hasCmd && !hasOther;
}

static CGEventRef M7MediaEventTapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    M7HotKeyManager *mgr = (__bridge M7HotKeyManager *)refcon;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (mgr.mediaTap) {
            CGEventTapEnable(mgr.mediaTap, true);
        }
        return event;
    }

    M7Config *cfg = [M7Config shared];
    BOOL wantBri = cfg.macBrightnessKeysEnabled;
    BOOL wantVol = cfg.macVolumeKeysEnabled;
    if (!wantBri && !wantVol) return event;

    // 1. Standard macOS NX_SYSDEFINED media/brightness keys (subtype == 8)
    if (type == (CGEventType)NX_SYSDEFINED) {
        NSEvent *nsEvent = [NSEvent eventWithCGEvent:event];
        if (!nsEvent || nsEvent.subtype != 8) return event;

        NSInteger data1 = nsEvent.data1;
        int keyCode = (int)((data1 & 0xFFFF0000) >> 16);
        int keyFlags = (int)(data1 & 0x0000FFFF);
        int keyState = (keyFlags & 0xFF00) >> 8;
        BOOL isKeyDown = (keyState == 0x0A); // NX_KEYDOWN

        M7HotKeyAction action = 0;
        BOOL isBrightnessKey = (keyCode == NX_KEYTYPE_BRIGHTNESS_UP || keyCode == NX_KEYTYPE_BRIGHTNESS_DOWN);
        BOOL isVolumeKey = (keyCode == NX_KEYTYPE_SOUND_UP || keyCode == NX_KEYTYPE_SOUND_DOWN || keyCode == NX_KEYTYPE_MUTE);

        if (isBrightnessKey && wantBri) {
            // Only intercept when Cmd is held (bare brightness keys stay for MacBook screen)
            if (!M7OnlyCommandHeld(event, nsEvent)) return event;
            action = (keyCode == NX_KEYTYPE_BRIGHTNESS_UP) ? M7HotKeyActionBrightnessUp : M7HotKeyActionBrightnessDown;
        } else if (isVolumeKey && wantVol) {
            if (keyCode == NX_KEYTYPE_SOUND_UP) action = M7HotKeyActionVolumeUp;
            else if (keyCode == NX_KEYTYPE_SOUND_DOWN) action = M7HotKeyActionVolumeDown;
            else if (keyCode == NX_KEYTYPE_MUTE) action = M7HotKeyActionMuteToggle;
        } else {
            return event;
        }

        // Consume both keyDown and keyUp (also prevents Cmd+BrightnessDown display mirroring!)
        if (isKeyDown && mgr.onAction) {
            dispatch_async(dispatch_get_main_queue(), ^{
                mgr.onAction(action);
            });
        }
        return NULL;
    }

    // 2. External keyboards sometimes emit raw key codes 144 (Brightness Up) / 145 (Brightness Down)
    if (wantBri && (type == kCGEventKeyDown || type == kCGEventKeyUp)) {
        int64_t keyCode = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        if ((keyCode == 144 || keyCode == 145) && M7OnlyCommandHeld(event, nil)) {
            if (type == kCGEventKeyDown && mgr.onAction) {
                M7HotKeyAction action = (keyCode == 144) ? M7HotKeyActionBrightnessUp : M7HotKeyActionBrightnessDown;
                dispatch_async(dispatch_get_main_queue(), ^{
                    mgr.onAction(action);
                });
            }
            return NULL;
        }
    }

    return event;
}

@implementation M7HotKeyManager

+ (instancetype)shared {
    static M7HotKeyManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[M7HotKeyManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _registeredRefs = [NSMutableArray array];
    }
    return self;
}

#pragma mark - Custom Carbon Shortcuts (Zero Permissions Needed)

- (void)unregisterAllCustom {
    for (NSValue *v in self.registeredRefs) {
        EventHotKeyRef ref = (EventHotKeyRef)[v pointerValue];
        if (ref) UnregisterEventHotKey(ref);
    }
    [self.registeredRefs removeAllObjects];
}

- (void)registerCombo:(M7KeyCombo *)combo action:(M7HotKeyAction)action {
    if (!combo) return;
    EventHotKeyID hkID;
    hkID.signature = kM7HotKeySignature;
    hkID.id = (UInt32)action;
    EventHotKeyRef ref = NULL;
    if (RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr && ref) {
        [self.registeredRefs addObject:[NSValue valueWithPointer:ref]];
    }
}

- (void)reloadCustomHotKeys {
    [self unregisterAllCustom];
    if (self.customPaused) return;

    M7Config *cfg = [M7Config shared];
    if (cfg.customShortcuts.count == 0) return;

    if (!self.handlerRef) {
        EventTypeSpec spec = {kEventClassKeyboard, kEventHotKeyPressed};
        InstallApplicationEventHandler(&M7CarbonHotKeyHandler, 1, &spec, (__bridge void *)self, &_handlerRef);
    }

    [self registerCombo:[cfg shortcutForAction:kM7ActionBrightnessUp] action:M7HotKeyActionBrightnessUp];
    [self registerCombo:[cfg shortcutForAction:kM7ActionBrightnessDown] action:M7HotKeyActionBrightnessDown];
    [self registerCombo:[cfg shortcutForAction:kM7ActionVolumeUp] action:M7HotKeyActionVolumeUp];
    [self registerCombo:[cfg shortcutForAction:kM7ActionVolumeDown] action:M7HotKeyActionVolumeDown];
    [self registerCombo:[cfg shortcutForAction:kM7ActionMute] action:M7HotKeyActionMuteToggle];
}

- (void)setCustomHotKeysPaused:(BOOL)paused {
    self.customPaused = paused;
    [self reloadCustomHotKeys];
}

#pragma mark - Native Mac Media Keys (CGEventTap)

- (BOOL)isAccessibilityTrusted {
    return AXIsProcessTrusted() ? YES : NO;
}

- (void)requestAccessibilityPrompt {
    NSDictionary *opts = @{(__bridge id)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
    [self startTrustPolling];
}

/// Watches for the Accessibility grant so the media-key tap turns on the moment
/// the user enables it — including at launch, when the grant was lost (e.g. after
/// an update) and the user re-enables it in System Settings without touching our UI.
- (void)startTrustPolling {
    if (self.trustPollTimer) return;
    __weak typeof(self) weakSelf = self;
    self.trustPollTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
        M7Config *cfg = [M7Config shared];
        BOOL needed = cfg.macBrightnessKeysEnabled || cfg.macVolumeKeysEnabled;
        if (!needed) {
            [timer invalidate];
            weakSelf.trustPollTimer = nil;
        } else if ([weakSelf isAccessibilityTrusted]) {
            [timer invalidate];
            weakSelf.trustPollTimer = nil;
            [weakSelf reloadMediaTap];
            if (weakSelf.onTrustStateChanged) weakSelf.onTrustStateChanged(YES);
        }
    }];
}

- (BOOL)isMediaTapActive {
    return self.mediaTap != NULL && CGEventTapIsEnabled(self.mediaTap);
}

- (void)teardownMediaTap {
    if (self.mediaRunLoopSource) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), self.mediaRunLoopSource, kCFRunLoopCommonModes);
        CFRelease(self.mediaRunLoopSource);
        self.mediaRunLoopSource = NULL;
    }
    if (self.mediaTap) {
        CGEventTapEnable(self.mediaTap, false);
        CFRelease(self.mediaTap);
        self.mediaTap = NULL;
    }
}

- (void)reloadMediaTap {
    M7Config *cfg = [M7Config shared];
    BOOL needed = cfg.macBrightnessKeysEnabled || cfg.macVolumeKeysEnabled;
    if (!needed) {
        [self teardownMediaTap];
        return;
    }
    if (self.mediaTap) {
        CGEventTapEnable(self.mediaTap, true);
        return;
    }
    if (![self isAccessibilityTrusted]) {
        [self startTrustPolling];
        return;
    }

    CGEventMask mask = CGEventMaskBit(NX_SYSDEFINED) | CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp);
    CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap,
                                         kCGHeadInsertEventTap,
                                         kCGEventTapOptionDefault,
                                         mask,
                                         M7MediaEventTapCallback,
                                         (__bridge void *)self);
    if (!tap) return;

    CFRunLoopSourceRef src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), src, kCFRunLoopCommonModes);
    CGEventTapEnable(tap, true);
    self.mediaTap = tap;
    self.mediaRunLoopSource = src;
}

- (void)reloadAll {
    [self reloadCustomHotKeys];
    [self reloadMediaTap];
}

#pragma mark - Key Formatting Helpers

+ (UInt32)carbonModifiersFromEventFlags:(NSEventModifierFlags)flags {
    UInt32 mods = 0;
    if (flags & NSEventModifierFlagControl) mods |= controlKey;
    if (flags & NSEventModifierFlagOption)  mods |= optionKey;
    if (flags & NSEventModifierFlagShift)   mods |= shiftKey;
    if (flags & NSEventModifierFlagCommand) mods |= cmdKey;
    return mods;
}

+ (BOOL)isFunctionKeyCode:(UInt32)keyCode {
    switch (keyCode) {
        case kVK_F1: case kVK_F2: case kVK_F3: case kVK_F4:
        case kVK_F5: case kVK_F6: case kVK_F7: case kVK_F8:
        case kVK_F9: case kVK_F10: case kVK_F11: case kVK_F12:
        case kVK_F13: case kVK_F14: case kVK_F15: case kVK_F16:
        case kVK_F17: case kVK_F18: case kVK_F19: case kVK_F20:
            return YES;
        default:
            return NO;
    }
}

+ (NSString *)keyNameForKeyCode:(UInt32)keyCode {
    static NSDictionary<NSNumber *, NSString *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @(kVK_ANSI_A): @"A", @(kVK_ANSI_B): @"B", @(kVK_ANSI_C): @"C", @(kVK_ANSI_D): @"D",
            @(kVK_ANSI_E): @"E", @(kVK_ANSI_F): @"F", @(kVK_ANSI_G): @"G", @(kVK_ANSI_H): @"H",
            @(kVK_ANSI_I): @"I", @(kVK_ANSI_J): @"J", @(kVK_ANSI_K): @"K", @(kVK_ANSI_L): @"L",
            @(kVK_ANSI_M): @"M", @(kVK_ANSI_N): @"N", @(kVK_ANSI_O): @"O", @(kVK_ANSI_P): @"P",
            @(kVK_ANSI_Q): @"Q", @(kVK_ANSI_R): @"R", @(kVK_ANSI_S): @"S", @(kVK_ANSI_T): @"T",
            @(kVK_ANSI_U): @"U", @(kVK_ANSI_V): @"V", @(kVK_ANSI_W): @"W", @(kVK_ANSI_X): @"X",
            @(kVK_ANSI_Y): @"Y", @(kVK_ANSI_Z): @"Z",
            @(kVK_ANSI_0): @"0", @(kVK_ANSI_1): @"1", @(kVK_ANSI_2): @"2", @(kVK_ANSI_3): @"3",
            @(kVK_ANSI_4): @"4", @(kVK_ANSI_5): @"5", @(kVK_ANSI_6): @"6", @(kVK_ANSI_7): @"7",
            @(kVK_ANSI_8): @"8", @(kVK_ANSI_9): @"9",
            @(kVK_ANSI_Minus): @"-", @(kVK_ANSI_Equal): @"=",
            @(kVK_ANSI_LeftBracket): @"[", @(kVK_ANSI_RightBracket): @"]",
            @(kVK_ANSI_Semicolon): @";", @(kVK_ANSI_Quote): @"'",
            @(kVK_ANSI_Comma): @",", @(kVK_ANSI_Period): @".",
            @(kVK_ANSI_Slash): @"/", @(kVK_ANSI_Backslash): @"\\",
            @(kVK_ANSI_Grave): @"`",
            @(kVK_Space): @"Space", @(kVK_Return): @"↩", @(kVK_Tab): @"⇥",
            @(kVK_UpArrow): @"↑", @(kVK_DownArrow): @"↓",
            @(kVK_LeftArrow): @"←", @(kVK_RightArrow): @"→",
            @(kVK_PageUp): @"⇞", @(kVK_PageDown): @"⇟",
            @(kVK_Home): @"↖", @(kVK_End): @"↘",
            @(kVK_F1): @"F1", @(kVK_F2): @"F2", @(kVK_F3): @"F3", @(kVK_F4): @"F4",
            @(kVK_F5): @"F5", @(kVK_F6): @"F6", @(kVK_F7): @"F7", @(kVK_F8): @"F8",
            @(kVK_F9): @"F9", @(kVK_F10): @"F10", @(kVK_F11): @"F11", @(kVK_F12): @"F12",
            @(kVK_F13): @"F13", @(kVK_F14): @"F14", @(kVK_F15): @"F15", @(kVK_F16): @"F16",
            @(kVK_F17): @"F17", @(kVK_F18): @"F18", @(kVK_F19): @"F19", @(kVK_F20): @"F20",
            @(kVK_ANSI_KeypadPlus): @"Num+", @(kVK_ANSI_KeypadMinus): @"Num-"
        };
    });
    return map[@(keyCode)] ?: [NSString stringWithFormat:@"Key%u", (unsigned)keyCode];
}

+ (NSString *)displayStringForCombo:(M7KeyCombo *)combo {
    if (!combo) return @"";
    NSMutableString *s = [NSMutableString string];
    if (combo.carbonModifiers & controlKey) [s appendString:@"⌃"];
    if (combo.carbonModifiers & optionKey)  [s appendString:@"⌥"];
    if (combo.carbonModifiers & shiftKey)   [s appendString:@"⇧"];
    if (combo.carbonModifiers & cmdKey)     [s appendString:@"⌘"];
    [s appendString:[self keyNameForKeyCode:combo.keyCode]];
    return s;
}

@end
