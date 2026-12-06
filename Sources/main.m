#import <Cocoa/Cocoa.h>
#import "M7Config.h"
#import "M7DisplayMonitor.h"
#import "M7HotKeyManager.h"
#import "M7HubStatus.h"
#import "M7PopoverViewController.h"

@interface M7FloatingPanel : NSPanel
@property (nonatomic, copy, nullable) void (^onCancel)(void);
@end

@implementation M7FloatingPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return YES; }
- (void)cancelOperation:(id)sender {
    if (self.onCancel) self.onCancel();
}
@end

@interface M7AppDelegate : NSObject <NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate>
@property (nonatomic, strong, nullable) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong, nullable) M7FloatingPanel *floatingPanel;
@property (nonatomic, strong) M7PopoverViewController *popoverVC;
@property (nonatomic, strong) M7DisplayMonitor *displayMonitor;
@property (nonatomic, strong, nullable) id eventMonitor;
@end

@implementation M7AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    // Popover & shared view controller
    self.popoverVC = [[M7PopoverViewController alloc] init];
    self.popover = [[NSPopover alloc] init];
    self.popover.contentViewController = self.popoverVC;
    self.popover.behavior = NSPopoverBehaviorTransient;
    self.popover.animates = YES;
    self.popover.delegate = self;

    __weak typeof(self) weakSelf = self;
    self.popoverVC.onPreferredSizeChanged = ^(NSSize size) {
        if (weakSelf.popover.isShown) {
            weakSelf.popover.contentSize = size;
        } else if (weakSelf.floatingPanel.isVisible) {
            NSRect f = weakSelf.floatingPanel.frame;
            CGFloat topY = NSMaxY(f);
            NSRect next = NSMakeRect(f.origin.x, topY - size.height, size.width, size.height);
            NSScreen *scr = weakSelf.floatingPanel.screen ?: [NSScreen mainScreen];
            if (scr) {
                NSRect vf = scr.visibleFrame;
                if (next.origin.y < vf.origin.y + 8.0) {
                    next.origin.y = vf.origin.y + 8.0;
                }
            }
            [weakSelf.floatingPanel setFrame:next display:YES];
        }
    };
    self.popoverVC.onMenuBarIconModeChanged = ^{
        [weakSelf updateStatusItemVisibility];
    };

    // Keep the login item pointing at this copy of the app, so moving or
    // reinstalling it never leaves login launching a stale build.
    if ([[M7Config shared] isLaunchAtLoginEnabled]) {
        [[M7Config shared] setLaunchAtLoginEnabled:YES];
    }

    // Watch connected displays so the menu bar icon can appear only when the monitor is attached
    self.displayMonitor = [[M7DisplayMonitor alloc] init];
    self.displayMonitor.onConnectionChanged = ^(BOOL connected) {
        [weakSelf updateStatusItemVisibility];
        if (connected) {
            [weakSelf.popoverVC refreshState];
        }
    };
    [self.displayMonitor start];

    // Menu bar status item (respects saved preference & monitor connection state)
    [self updateStatusItemVisibility];

    // Global hotkeys (zero Accessibility permissions needed via Carbon)
    M7HotKeyManager *hk = [M7HotKeyManager shared];
    hk.onAction = ^(M7HotKeyAction action) {
        switch (action) {
            case M7HotKeyActionBrightnessUp:
                [weakSelf.popoverVC nudgeBacklightBy:3 showHUD:YES];
                break;
            case M7HotKeyActionBrightnessDown:
                [weakSelf.popoverVC nudgeBacklightBy:-3 showHUD:YES];
                break;
            case M7HotKeyActionVolumeUp:
                [weakSelf.popoverVC nudgeVolumeBy:5 showHUD:YES];
                break;
            case M7HotKeyActionVolumeDown:
                [weakSelf.popoverVC nudgeVolumeBy:-5 showHUD:YES];
                break;
            case M7HotKeyActionMuteToggle:
                [weakSelf.popoverVC toggleMuteShowHUD:YES];
                break;
        }
    };
    [hk reloadAll];

    // Mac media keys are on but Accessibility isn't granted (first run, or the
    // grant was lost after a re-sign): ask right away instead of failing silently.
    M7Config *launchCfg = [M7Config shared];
    if ((launchCfg.macBrightnessKeysEnabled || launchCfg.macVolumeKeysEnabled) && ![hk isAccessibilityTrusted]) {
        [hk requestAccessibilityPrompt];
    }

    [M7HubStatus start];

    // Sync initial state so hotkeys know current levels immediately
    [self.popoverVC refreshState];

    // Re-sync after Mac wakes from sleep
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserverForName:NSWorkspaceDidWakeNotification
                                                                    object:nil
                                                                     queue:[NSOperationQueue mainQueue]
                                                                usingBlock:^(NSNotification *note) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf.popoverVC refreshState];
        });
    }];
}

- (BOOL)shouldShowStatusItem {
    switch ([M7Config shared].menuBarIconMode) {
        case M7MenuBarIconModeAlways:
            return YES;
        case M7MenuBarIconModeWhenConnected:
            return self.displayMonitor.isMonitorConnected;
        case M7MenuBarIconModeNever:
            return NO;
    }
}

- (void)updateStatusItemVisibility {
    [self setStatusItemVisible:[self shouldShowStatusItem]];
}

- (void)setStatusItemVisible:(BOOL)visible {
    if (visible) {
        if (self.statusItem) return;
        self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        NSStatusBarButton *btn = self.statusItem.button;
        if (btn) {
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:14.5 weight:NSFontWeightMedium];
            NSImage *icon = [[NSImage imageWithSystemSymbolName:@"display" accessibilityDescription:@"M7 Control"] imageWithSymbolConfiguration:cfg];
            icon.template = YES;
            btn.image = icon;
            btn.toolTip = @"M7 Control — Left-click for sliders, Right-click for quick presets";
            [btn sendActionOn:(NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp)];
            btn.target = self;
            btn.action = @selector(statusBarClicked:);
        }
    } else {
        if (!self.statusItem) return;
        BOOL wasPopoverShown = self.popover.isShown;
        NSRect anchorFrame = NSZeroRect;
        if (wasPopoverShown) {
            NSWindow *pw = self.popover.contentViewController.view.window;
            if (pw) anchorFrame = pw.frame;
            [self.popover close];
            [self removeEventMonitor];
        }
        [[NSStatusBar systemStatusBar] removeStatusItem:self.statusItem];
        self.statusItem = nil;

        if (wasPopoverShown) {
            [self openFloatingPanelAtFrame:anchorFrame];
        }
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    if ([self shouldShowStatusItem] && self.statusItem.button) {
        if (!self.popover.isShown) {
            [self openPopover];
        }
    } else {
        if (self.floatingPanel.isVisible) {
            [NSApp activateIgnoringOtherApps:YES];
            [self.floatingPanel makeKeyAndOrderFront:nil];
        } else {
            [self openFloatingPanelAtFrame:NSZeroRect];
        }
    }
    return YES;
}

- (void)removeEventMonitor {
    if (self.eventMonitor) {
        [NSEvent removeMonitor:self.eventMonitor];
        self.eventMonitor = nil;
    }
}

- (void)statusBarClicked:(id)sender {
    NSEvent *event = [NSApp currentEvent];
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        [self showQuickMenu];
        return;
    }

    if (self.popover.isShown) {
        [self closePopover];
    } else {
        [self openPopover];
    }
}

- (void)openPopover {
    NSStatusBarButton *btn = self.statusItem.button;
    if (!btn) return;

    if (self.floatingPanel.isVisible) {
        [self closeFloatingPanel];
    }

    (void)self.popoverVC.view;
    self.popoverVC.view.layer.cornerRadius = 0.0;
    self.popover.contentViewController = self.popoverVC;

    [self.popoverVC refreshState];
    self.popover.contentSize = self.popoverVC.preferredContentSize;
    [self.popover showRelativeToRect:btn.bounds ofView:btn preferredEdge:NSRectEdgeMinY];
    [self.popover.contentViewController.view.window makeKeyAndOrderFront:nil];

    [self removeEventMonitor];
    __weak typeof(self) weakSelf = self;
    self.eventMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown)
                                                               handler:^(NSEvent *ev) {
        if (weakSelf.popover.isShown) {
            [weakSelf closePopover];
        }
    }];
}

- (void)closePopover {
    [self.popover performClose:nil];
    [self removeEventMonitor];
}

- (void)popoverDidClose:(NSNotification *)notification {
    [self removeEventMonitor];
}

- (void)openFloatingPanelAtFrame:(NSRect)preferredFrame {
    if (self.popover.isShown) {
        [self.popover close];
        [self removeEventMonitor];
    }
    self.popover.contentViewController = nil;

    if (!self.floatingPanel) {
        M7FloatingPanel *panel = [[M7FloatingPanel alloc] initWithContentRect:NSMakeRect(0, 0, 296, 340)
                                                                    styleMask:NSWindowStyleMaskBorderless
                                                                      backing:NSBackingStoreBuffered
                                                                        defer:NO];
        panel.backgroundColor = [NSColor clearColor];
        panel.opaque = NO;
        panel.hasShadow = YES;
        panel.level = NSFloatingWindowLevel;
        panel.collectionBehavior = (NSWindowCollectionBehaviorCanJoinAllSpaces |
                                    NSWindowCollectionBehaviorTransient |
                                    NSWindowCollectionBehaviorFullScreenAuxiliary);
        panel.delegate = self;
        __weak typeof(self) weakSelf = self;
        panel.onCancel = ^{
            [weakSelf closeFloatingPanel];
        };
        self.floatingPanel = panel;
    }

    (void)self.popoverVC.view;
    self.popoverVC.view.wantsLayer = YES;
    self.popoverVC.view.layer.cornerRadius = 12.0;
    self.popoverVC.view.layer.masksToBounds = YES;
    self.floatingPanel.contentViewController = self.popoverVC;

    NSSize size = self.popoverVC.preferredContentSize;
    if (size.width <= 0 || size.height <= 0) {
        size = self.popoverVC.view.frame.size;
    }

    NSScreen *targetScreen = nil;
    NSPoint mouseLoc = [NSEvent mouseLocation];
    for (NSScreen *scr in [NSScreen screens]) {
        if (NSPointInRect(mouseLoc, scr.frame)) {
            targetScreen = scr;
            break;
        }
    }
    if (!targetScreen) targetScreen = [NSScreen mainScreen];
    NSRect vf = targetScreen ? targetScreen.visibleFrame : NSMakeRect(0, 0, 1440, 900);

    NSRect frame;
    if (!NSEqualRects(preferredFrame, NSZeroRect)) {
        CGFloat x = preferredFrame.origin.x;
        CGFloat y = NSMaxY(preferredFrame) - size.height;
        x = MAX(vf.origin.x + 8.0, MIN(x, NSMaxX(vf) - size.width - 8.0));
        y = MAX(vf.origin.y + 8.0, MIN(y, NSMaxY(vf) - size.height - 8.0));
        frame = NSMakeRect(x, y, size.width, size.height);
    } else {
        frame = NSMakeRect(NSMaxX(vf) - size.width - 12.0,
                           NSMaxY(vf) - size.height - 8.0,
                           size.width,
                           size.height);
    }

    [self.floatingPanel setFrame:frame display:YES];
    [self.popoverVC refreshState];
    [NSApp activateIgnoringOtherApps:YES];
    [self.floatingPanel makeKeyAndOrderFront:nil];

    [self removeEventMonitor];
    __weak typeof(self) weakSelf = self;
    self.eventMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown)
                                                               handler:^(NSEvent *ev) {
        if (weakSelf.floatingPanel.isVisible) {
            [weakSelf closeFloatingPanel];
        }
    }];
}

- (void)closeFloatingPanel {
    if (self.floatingPanel.isVisible) {
        [self.floatingPanel orderOut:nil];
        self.floatingPanel.contentViewController = nil;
    }
    [self removeEventMonitor];
}

- (void)windowDidResignKey:(NSNotification *)notification {
    if (notification.object == self.floatingPanel && self.floatingPanel.isVisible) {
        [self closeFloatingPanel];
    }
}

- (void)showQuickMenu {
    if (self.popover.isShown) [self closePopover];

    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *hdr = [[NSMenuItem alloc] initWithTitle:@"Brightness Presets" action:nil keyEquivalent:@""];
    hdr.enabled = NO;
    [menu addItem:hdr];

    NSMenuItem *night = [[NSMenuItem alloc] initWithTitle:@"Night (20%)" action:@selector(presetNight) keyEquivalent:@""];
    night.target = self;
    [menu addItem:night];

    NSMenuItem *work = [[NSMenuItem alloc] initWithTitle:@"Work (60%)" action:@selector(presetWork) keyEquivalent:@""];
    work.target = self;
    [menu addItem:work];

    NSMenuItem *bright = [[NSMenuItem alloc] initWithTitle:@"Bright (100%)" action:@selector(presetBright) keyEquivalent:@""];
    bright.target = self;
    [menu addItem:bright];

    [menu addItem:[NSMenuItem separatorItem]];

    NSString *muteTitle = self.popoverVC.currentMuted ? @"Unmute Speakers" : @"Mute Speakers";
    NSMenuItem *muteItem = [[NSMenuItem alloc] initWithTitle:muteTitle action:@selector(menuToggleMute) keyEquivalent:@""];
    muteItem.target = self;
    [menu addItem:muteItem];

    NSMenuItem *refItem = [[NSMenuItem alloc] initWithTitle:@"Refresh" action:@selector(menuRefresh) keyEquivalent:@""];
    refItem.target = self;
    [menu addItem:refItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit M7 Control" action:@selector(terminate:) keyEquivalent:@"q"];
    quitItem.target = NSApp;
    [menu addItem:quitItem];

    self.statusItem.menu = menu;
    [self.statusItem.button performClick:nil];
    self.statusItem.menu = nil;
}

- (void)presetNight { [self.popoverVC setPresetBacklight:10 showHUD:YES]; }
- (void)presetWork { [self.popoverVC setPresetBacklight:30 showHUD:YES]; }
- (void)presetBright { [self.popoverVC setPresetBacklight:50 showHUD:YES]; }
- (void)menuToggleMute { [self.popoverVC toggleMuteShowHUD:YES]; }
- (void)menuRefresh { [self.popoverVC refreshState]; }

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        M7AppDelegate *delegate = [[M7AppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
