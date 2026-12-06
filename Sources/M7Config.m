#import "M7Config.h"
#import <sys/stat.h>

NSString *const kM7ActionBrightnessUp = @"brightnessUp";
NSString *const kM7ActionBrightnessDown = @"brightnessDown";
NSString *const kM7ActionVolumeUp = @"volumeUp";
NSString *const kM7ActionVolumeDown = @"volumeDown";
NSString *const kM7ActionMute = @"mute";

static NSString *const kLaunchAgentLabel = @"com.m7control.app";

@implementation M7KeyCombo
+ (instancetype)comboWithKeyCode:(UInt32)keyCode modifiers:(UInt32)carbonModifiers {
    M7KeyCombo *c = [[M7KeyCombo alloc] init];
    c.keyCode = keyCode;
    c.carbonModifiers = carbonModifiers;
    return c;
}
@end

@implementation M7Config

+ (instancetype)shared {
    static M7Config *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[M7Config alloc] init];
        [instance load];
    });
    return instance;
}

- (NSString *)configDir {
    return [@"~/.config/m7ctl" stringByExpandingTildeInPath];
}

- (NSString *)configPath {
    return [[self configDir] stringByAppendingPathComponent:@"config.json"];
}

- (NSString *)launchAgentPath {
    NSString *dir = [@"~/Library/LaunchAgents" stringByExpandingTildeInPath];
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.plist", kLaunchAgentLabel]];
}

- (void)load {
    self.ip = @"";
    self.mac = @"";
    self.token = nil;
    self.macBrightnessKeysEnabled = NO;
    self.macVolumeKeysEnabled = NO;
    self.menuBarIconMode = M7MenuBarIconModeWhenConnected;
    self.customShortcuts = [NSMutableDictionary dictionary];

    NSData *data = [NSData dataWithContentsOfFile:[self configPath]];
    if (!data) return;

    NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![dict isKindOfClass:[NSDictionary class]]) return;

    if ([dict[@"ip"] isKindOfClass:[NSString class]] && [dict[@"ip"] length] > 0) {
        self.ip = dict[@"ip"];
    }
    if ([dict[@"token"] isKindOfClass:[NSString class]] && [dict[@"token"] length] > 0) {
        self.token = dict[@"token"];
    }
    if ([dict[@"mac"] isKindOfClass:[NSString class]] && [dict[@"mac"] length] > 0) {
        self.mac = dict[@"mac"];
    }
    if ([dict[@"macBrightnessKeysEnabled"] isKindOfClass:[NSNumber class]]) {
        self.macBrightnessKeysEnabled = [dict[@"macBrightnessKeysEnabled"] boolValue];
    }
    if ([dict[@"macVolumeKeysEnabled"] isKindOfClass:[NSNumber class]]) {
        self.macVolumeKeysEnabled = [dict[@"macVolumeKeysEnabled"] boolValue];
    }
    if ([dict[@"menuBarIconMode"] isKindOfClass:[NSString class]]) {
        NSString *mode = dict[@"menuBarIconMode"];
        if ([mode isEqualToString:@"always"]) {
            self.menuBarIconMode = M7MenuBarIconModeAlways;
        } else if ([mode isEqualToString:@"never"]) {
            self.menuBarIconMode = M7MenuBarIconModeNever;
        } else {
            self.menuBarIconMode = M7MenuBarIconModeWhenConnected;
        }
    } else if ([dict[@"showMenuBarIcon"] isKindOfClass:[NSNumber class]] && ![dict[@"showMenuBarIcon"] boolValue]) {
        self.menuBarIconMode = M7MenuBarIconModeNever;
    }
    if ([dict[@"customShortcuts"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *raw = dict[@"customShortcuts"];
        for (NSString *k in raw) {
            NSDictionary *entry = raw[k];
            if ([entry isKindOfClass:[NSDictionary class]] &&
                [entry[@"keyCode"] isKindOfClass:[NSNumber class]] &&
                [entry[@"modifiers"] isKindOfClass:[NSNumber class]]) {
                self.customShortcuts[k] = [M7KeyCombo comboWithKeyCode:[entry[@"keyCode"] unsignedIntValue]
                                                             modifiers:[entry[@"modifiers"] unsignedIntValue]];
            }
        }
    }
}

- (void)save {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[self configDir] withIntermediateDirectories:YES attributes:nil error:nil];

    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"ip"] = self.ip ?: @"";
    dict[@"mac"] = self.mac ?: @"";
    dict[@"macBrightnessKeysEnabled"] = @(self.macBrightnessKeysEnabled);
    dict[@"macVolumeKeysEnabled"] = @(self.macVolumeKeysEnabled);
    NSString *modeStr = @"whenConnected";
    if (self.menuBarIconMode == M7MenuBarIconModeAlways) modeStr = @"always";
    else if (self.menuBarIconMode == M7MenuBarIconModeNever) modeStr = @"never";
    dict[@"menuBarIconMode"] = modeStr;
    dict[@"showMenuBarIcon"] = @(self.menuBarIconMode != M7MenuBarIconModeNever);
    if (self.token.length > 0) {
        dict[@"token"] = self.token;
    }

    NSMutableDictionary *scDict = [NSMutableDictionary dictionary];
    for (NSString *k in self.customShortcuts) {
        M7KeyCombo *c = self.customShortcuts[k];
        scDict[k] = @{@"keyCode": @(c.keyCode), @"modifiers": @(c.carbonModifiers)};
    }
    dict[@"customShortcuts"] = scDict;

    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        NSString *path = [self configPath];
        [data writeToFile:path atomically:YES];
        chmod(path.fileSystemRepresentation, 0600);
    }
}

- (nullable M7KeyCombo *)shortcutForAction:(NSString *)actionKey {
    return self.customShortcuts[actionKey];
}

- (void)setShortcut:(nullable M7KeyCombo *)combo forAction:(NSString *)actionKey {
    if (combo) {
        self.customShortcuts[actionKey] = combo;
    } else {
        [self.customShortcuts removeObjectForKey:actionKey];
    }
    [self save];
}

- (BOOL)isLaunchAtLoginEnabled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self launchAgentPath]];
}

- (BOOL)setLaunchAtLoginEnabled:(BOOL)enabled {
    NSString *plistPath = [self launchAgentPath];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (!enabled) {
        if ([fm fileExistsAtPath:plistPath]) {
            return [fm removeItemAtPath:plistPath error:nil];
        }
        return YES;
    }

    NSString *dir = [plistPath stringByDeletingLastPathComponent];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *execPath = [[NSBundle mainBundle] executablePath];
    if (!execPath) return NO;

    NSDictionary *plist = @{
        @"Label": kLaunchAgentLabel,
        @"ProgramArguments": @[execPath],
        @"RunAtLoad": @YES,
        @"KeepAlive": @NO
    };

    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (!data) return NO;
    return [data writeToFile:plistPath atomically:YES];
}

@end
