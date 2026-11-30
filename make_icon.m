#import <Cocoa/Cocoa.h>

static void renderIcon(CGFloat size, NSString *outPath) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:(NSInteger)size
                      pixelsHigh:(NSInteger)size
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:0
                    bitsPerPixel:0];
    rep.size = NSMakeSize(size, size);

    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:ctx];

    // macOS Big Sur+ squircle padding (~10% inset)
    CGFloat inset = size * 0.095;
    NSRect card = NSInsetRect(NSMakeRect(0, 0, size, size), inset, inset);
    CGFloat radius = card.size.width * 0.225;

    NSBezierPath *bgPath = [NSBezierPath bezierPathWithRoundedRect:card xRadius:radius yRadius:radius];
    NSGradient *grad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithRed:0.10 green:0.12 blue:0.18 alpha:1.0]
                                                     endingColor:[NSColor colorWithRed:0.19 green:0.24 blue:0.38 alpha:1.0]];
    [grad drawInBezierPath:bgPath angle:65.0];

    // Subtle specular top rim
    NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(card, size * 0.008, size * 0.008)
                                                        xRadius:radius * 0.96
                                                        yRadius:radius * 0.96];
    [[NSColor colorWithWhite:1.0 alpha:0.18] setStroke];
    rim.lineWidth = MAX(1.0, size * 0.012);
    [rim stroke];

    // Monitor outline + sun glyph inside
    CGFloat monW = card.size.width * 0.62;
    CGFloat monH = card.size.height * 0.42;
    NSRect monRect = NSMakeRect((size - monW) / 2.0, size * 0.40, monW, monH);
    NSBezierPath *monPath = [NSBezierPath bezierPathWithRoundedRect:monRect xRadius:size * 0.04 yRadius:size * 0.04];

    // Soft screen glow
    NSGradient *screenGrad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithRed:0.30 green:0.55 blue:0.98 alpha:0.30]
                                                           endingColor:[NSColor colorWithRed:0.98 green:0.78 blue:0.35 alpha:0.25]];
    [screenGrad drawInBezierPath:monPath angle:45.0];
    [[NSColor colorWithWhite:1.0 alpha:0.92] setStroke];
    monPath.lineWidth = MAX(1.5, size * 0.032);
    [monPath stroke];

    // Monitor stand
    CGFloat neckW = size * 0.06;
    CGFloat neckH = size * 0.08;
    NSRect neck = NSMakeRect((size - neckW) / 2.0, size * 0.30, neckW, neckH);
    [[NSColor colorWithWhite:1.0 alpha:0.88] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:neck xRadius:neckW * 0.3 yRadius:neckW * 0.3] fill];

    CGFloat baseW = size * 0.24;
    CGFloat baseH = MAX(1.5, size * 0.032);
    NSRect base = NSMakeRect((size - baseW) / 2.0, size * 0.275, baseW, baseH);
    [[NSBezierPath bezierPathWithRoundedRect:base xRadius:baseH / 2.0 yRadius:baseH / 2.0] fill];

    // Crisp sun symbol centered inside the monitor screen
    NSImageSymbolConfiguration *sizeCfg = [NSImageSymbolConfiguration configurationWithPointSize:size * 0.22 weight:NSFontWeightMedium];
    NSImageSymbolConfiguration *colorCfg = [NSImageSymbolConfiguration configurationWithHierarchicalColor:[NSColor colorWithRed:1.0 green:0.88 blue:0.48 alpha:1.0]];
    NSImageSymbolConfiguration *symCfg = [sizeCfg configurationByApplyingConfiguration:colorCfg];
    NSImage *sun = [[NSImage imageWithSystemSymbolName:@"sun.max.fill" accessibilityDescription:nil] imageWithSymbolConfiguration:symCfg];
    if (sun) {
        CGFloat sw = size * 0.24;
        CGFloat aspect = sun.size.width / MAX(1.0, sun.size.height);
        CGFloat w = sw * aspect;
        CGFloat h = sw;
        NSRect sunRect = NSMakeRect(NSMidX(monRect) - w / 2.0, NSMidY(monRect) - h / 2.0, w, h);
        [sun drawInRect:sunRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
    }

    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:outPath atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2) return 1;
        NSString *dir = [NSString stringWithUTF8String:argv[1]];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        NSDictionary *specs = @{
            @"icon_16x16.png": @16,
            @"icon_16x16@2x.png": @32,
            @"icon_32x32.png": @32,
            @"icon_32x32@2x.png": @64,
            @"icon_128x128.png": @128,
            @"icon_128x128@2x.png": @256,
            @"icon_256x256.png": @256,
            @"icon_256x256@2x.png": @512,
            @"icon_512x512.png": @512,
            @"icon_512x512@2x.png": @1024
        };
        for (NSString *name in specs) {
            CGFloat sz = [specs[name] doubleValue];
            renderIcon(sz, [dir stringByAppendingPathComponent:name]);
        }
    }
    return 0;
}
