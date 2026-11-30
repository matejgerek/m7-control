#import <Cocoa/Cocoa.h>
#import "M7Config.h"
#import "M7HotKeyManager.h"
#import "M7PopoverViewController.h"

@interface M7AppDelegate : NSObject <NSApplicationDelegate, NSPopoverDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) M7PopoverViewController *popoverVC;
@property (nonatomic, strong) id eventMonitor;
@end

@implementation M7AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    // Menu bar status item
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

    // Popover
    self.popoverVC = [[M7PopoverViewController alloc] init];
    self.popover = [[NSPopover alloc] init];
    self.popover.contentViewController = self.popoverVC;
    self.popover.behavior = NSPopoverBehaviorTransient;
    self.popover.animates = YES;
    self.popover.delegate = self;

    __weak typeof(self) weakSelf = self;
    self.popoverVC.onPreferredSizeChanged = ^(NSSize size) {
        weakSelf.popover.contentSize = size;
    };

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

    [self.popoverVC refreshState];
    self.popover.contentSize = self.popoverVC.preferredContentSize;
    [self.popover showRelativeToRect:btn.bounds ofView:btn preferredEdge:NSRectEdgeMinY];
    [self.popover.contentViewController.view.window makeKeyAndOrderFront:nil];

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
    if (self.eventMonitor) {
        [NSEvent removeMonitor:self.eventMonitor];
        self.eventMonitor = nil;
    }
}

- (void)popoverDidClose:(NSNotification *)notification {
    if (self.eventMonitor) {
        [NSEvent removeMonitor:self.eventMonitor];
        self.eventMonitor = nil;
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
