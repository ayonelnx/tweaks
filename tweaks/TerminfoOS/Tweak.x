#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <sys/sysctl.h>
#import <sys/utsname.h>
#import <sys/param.h>
#import <sys/mount.h>
#import <sys/time.h>
#import <mach/mach.h>
#import <time.h>
#import <string.h>

#pragma mark - Keys

static const void *kHLInfoLabelKey = &kHLInfoLabelKey;
static const void *kHLSigKey = &kHLSigKey;
static const void *kHLRefreshKey = &kHLRefreshKey;
static const void *kHLBoundsKey = &kHLBoundsKey;

// Теги >= kHLOwnedTag принадлежат расширениям и никогда не прячутся:
// HyperLockClock: 9001 (часы), 9002 (дата); TerminfoOS: 9100 (терминал).
static const NSInteger kHLOwnedTag = 9000;

#pragma mark - Terminal label

// UILabel с внутренними полями: тёмный фон-«терминал» обступает текст,
// как рамка окна терминала.
@interface HLTerminalLabel : UILabel
@end

@implementation HLTerminalLabel

- (void)drawTextInRect:(CGRect)rect {
    [super drawTextInRect:UIEdgeInsetsInsetRect(rect, UIEdgeInsetsMake(8, 10, 8, 10))];
}

@end

#pragma mark - Helpers

static id HLValue(id object, NSString *key) {
    if (!object) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static UIFont *HLMono(CGFloat size, BOOL bold) {
    UIFont *font = [UIFont monospacedSystemFontOfSize:size
                                               weight:bold ? UIFontWeightBold : UIFontWeightRegular];
    if (font) return font;
    font = [UIFont fontWithName:bold ? @"Menlo-Bold" : @"Menlo-Regular" size:size];
    if (font) return font;
    return [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
}

static NSShadow *HLShadow(void) {
    static NSShadow *shadow = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shadow = [[NSShadow alloc] init];
        shadow.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.75];
        shadow.shadowOffset = CGSizeMake(0, 1);
        shadow.shadowBlurRadius = 3.0;
    });
    return shadow;
}

#pragma mark - System info

static NSString *HLSysctlString(const char *name) {
    char buf[128];
    size_t len = sizeof(buf);
    if (sysctlbyname(name, buf, &len, NULL, 0) != 0) return nil;
    size_t strLen = strnlen(buf, sizeof(buf));
    if (strLen == 0) return nil;
    return [[NSString alloc] initWithBytes:buf length:strLen encoding:NSUTF8StringEncoding];
}

static NSString *HLMachine(void) {
    struct utsname systemInfo;
    if (uname(&systemInfo) != 0) return @"unknown";
    NSString *machine = [NSString stringWithUTF8String:systemInfo.machine];
    return machine.length > 0 ? machine : @"unknown";
}

static NSString *HLMarketingName(NSString *machine) {
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"iPhone9,1": @"iPhone 7",            @"iPhone9,3": @"iPhone 7",
            @"iPhone9,2": @"iPhone 7 Plus",       @"iPhone9,4": @"iPhone 7 Plus",
            @"iPhone10,1": @"iPhone 8",           @"iPhone10,4": @"iPhone 8",
            @"iPhone10,2": @"iPhone 8 Plus",      @"iPhone10,5": @"iPhone 8 Plus",
            @"iPhone10,3": @"iPhone X",           @"iPhone10,6": @"iPhone X",
            @"iPhone11,2": @"iPhone XS",
            @"iPhone11,4": @"iPhone XS Max",      @"iPhone11,6": @"iPhone XS Max",
            @"iPhone11,8": @"iPhone XR",
            @"iPhone12,1": @"iPhone 11",          @"iPhone12,3": @"iPhone 11 Pro",
            @"iPhone12,5": @"iPhone 11 Pro Max",
            @"iPhone13,1": @"iPhone 12 mini",     @"iPhone13,2": @"iPhone 12",
            @"iPhone13,3": @"iPhone 12 Pro",      @"iPhone13,4": @"iPhone 12 Pro Max",
            @"iPhone14,2": @"iPhone 13 Pro",      @"iPhone14,3": @"iPhone 13 Pro Max",
            @"iPhone14,4": @"iPhone 13 mini",     @"iPhone14,5": @"iPhone 13",
            @"iPhone14,6": @"iPhone SE (3rd gen)",
            @"iPhone14,7": @"iPhone 14",          @"iPhone14,8": @"iPhone 14 Plus",
            @"iPhone15,2": @"iPhone 14 Pro",      @"iPhone15,3": @"iPhone 14 Pro Max",
            @"iPhone15,4": @"iPhone 15",          @"iPhone15,5": @"iPhone 15 Plus",
            @"iPhone16,1": @"iPhone 15 Pro",      @"iPhone16,2": @"iPhone 15 Pro Max",
            @"iPhone17,1": @"iPhone 16 Pro",      @"iPhone17,2": @"iPhone 16 Pro Max",
            @"iPhone17,3": @"iPhone 16",          @"iPhone17,4": @"iPhone 16 Plus",
        };
    });
    return map[machine];
}

static long HLUptimeSeconds(void) {
    struct timeval bootTime;
    size_t len = sizeof(bootTime);
    if (sysctlbyname("kern.boottime", &bootTime, &len, NULL, 0) != 0) return 0;
    long up = (long)time(NULL) - (long)bootTime.tv_sec;
    return up > 0 ? up : 0;
}

static NSString *HLFormatUptime(long seconds) {
    long days = seconds / 86400;
    long hours = (seconds % 86400) / 3600;
    long minutes = (seconds % 3600) / 60;
    if (days > 0) return [NSString stringWithFormat:@"%ldd %ldh %ldm", days, hours, minutes];
    if (hours > 0) return [NSString stringWithFormat:@"%ldh %ldm", hours, minutes];
    return [NSString stringWithFormat:@"%ldm", minutes];
}

static NSString *HLBytes(unsigned long long bytes) {
    const double gib = 1073741824.0;
    if (bytes >= (unsigned long long)gib) {
        return [NSString stringWithFormat:@"%.1fGiB", bytes / gib];
    }
    return [NSString stringWithFormat:@"%.0fMiB", bytes / 1048576.0];
}

static NSString *HLMemoryLine(void) {
    unsigned long long total = (unsigned long long)NSProcessInfo.processInfo.physicalMemory;
    unsigned long long used = total;
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &count) == KERN_SUCCESS) {
        unsigned long long page = (unsigned long long)vm_page_size;
        unsigned long long available =
            ((unsigned long long)vm.free_count + (unsigned long long)vm.inactive_count) * page;
        if (available < total) used = total - available;
    }
    return [NSString stringWithFormat:@"%@ / %@", HLBytes(used), HLBytes(total)];
}

static NSString *HLStorageLine(void) {
    struct statfs fs;
    if (statfs("/", &fs) != 0) return @"?";
    unsigned long long total = (unsigned long long)fs.f_blocks * (unsigned long long)fs.f_bsize;
    unsigned long long free = (unsigned long long)fs.f_bavail * (unsigned long long)fs.f_bsize;
    unsigned long long used = total > free ? total - free : 0;
    return [NSString stringWithFormat:@"%@ / %@", HLBytes(used), HLBytes(total)];
}

static NSString *HLBatteryLine(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    });
    float level = UIDevice.currentDevice.batteryLevel;
    if (level < 0) return @"unknown";
    NSString *line = [NSString stringWithFormat:@"%.0f%%", level * 100.0f];
    switch (UIDevice.currentDevice.batteryState) {
        case UIDeviceBatteryStateCharging:
            line = [line stringByAppendingString:@" (charging)"];
            break;
        case UIDeviceBatteryStateFull:
            line = [line stringByAppendingString:@" (full)"];
            break;
        default:
            break;
    }
    return line;
}

static NSString *HLJailbreakLine(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL rootless = [fm fileExistsAtPath:@"/var/jb"];
    BOOL substrate = [fm fileExistsAtPath:@"/Library/MobileSubstrate/DynamicLibraries"] ||
                     [fm fileExistsAtPath:@"/var/jb/Library/MobileSubstrate/DynamicLibraries"];
    if (rootless) return @"rootless";
    if (substrate) return @"rootful";
    return @"none";
}

static NSUInteger HLDPKGCount(void) {
    static NSUInteger count = 0;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSString *> *paths = @[
            @"/var/jb/var/lib/dpkg/status", // rootless
            @"/var/lib/dpkg/status",        // rootful
        ];
        for (NSString *path in paths) {
            NSString *content = [NSString stringWithContentsOfFile:path
                                                          encoding:NSUTF8StringEncoding
                                                             error:nil];
            if (content) {
                NSUInteger n = [[content componentsSeparatedByString:@"\nPackage: "] count];
                count = n > 0 ? n - 1 : 0;
                break;
            }
        }
    });
    return count;
}

static NSDateFormatter *HLDateFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateStyle = NSDateFormatterMediumStyle;
        formatter.timeStyle = NSDateFormatterNoStyle;
    });
    return formatter;
}

#pragma mark - Apple logo (neofetch-style ASCII art)

static NSArray<NSString *> *HLLogoLines(void) {
    static NSArray<NSString *> *lines = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lines = @[
            @"                    'c.",
            @"                 ,xNMM.",
            @"               .OMMMMo",
            @"               lMM\"",
            @"     .;loddo:.  .olloddol;.",
            @"   cKMMMMMMMMMMNWMMMMMMMMMM0:",
            @" .KMMMMMMMMMMMMMMMMMMMMMMMWd.",
            @" XMMMMMMMMMMMMMMMMMMMMMMMXo;",
            @";MMMMMMMMMMMMMMMMMMMMMMMMMM:",
            @":MMMMMMMMMMMMMMMMMMMMMMMM:",
            @".MMMMMMMMMMMMMMMMMMMMMMMMMXo.",
            @" kMMMMMMMMMMMMMMMMMMMMMMMMWd.",
            @" .XMMMMMMMMMMMMMMMMMMMMMMMMMMk",
            @"  .XMMMMMMMMMMMMMMMMMMMMMMMMK.",
            @"    kMMMMMMMMMMMMMMMMMMMMMMd",
            @"     ;KMMMMMMMWXXWMMMMMMMk.",
            @"       \"cooc*\"    \"*coo'\"",
        ];
    });
    return lines;
}

#pragma mark - Hiding system content

// Контейнеры системных часов/даты прячем, но НЕ удаляем: рамки системных меток
// нужны HyperLockClock (слот) и нам (исходная высота области даты).
static void HLHideSystemContainers(id dateView) {
    NSArray<NSString *> *names = @[
        @"_timeView", @"timeView",
        @"_dateSubtitleView", @"dateSubtitleView",
    ];
    for (NSString *name in names) {
        id object = HLValue(dateView, name);
        if ([object isKindOfClass:[UIView class]]) {
            UIView *view = (UIView *)object;
            if (!view.hidden) view.hidden = YES;
            if (view.alpha != 0.0) view.alpha = 0.0;
        }
    }
}

// Полная нейтрализация системных подписей (часы, дата, будильник):
// hidden + alpha 0 + пустой текст — даже если система покажет метку снова,
// рисовать нечего. Теги >= kHLOwnedTag (часы HyperLockClock, наш блок)
// принадлежат расширениям и остаются видимыми.
static void HLNeutralizeSystemLabels(UIView *root) {
    for (UIView *subview in root.subviews) {
        if ([subview isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)subview;
            if (label.tag < kHLOwnedTag) {
                if (!label.hidden) label.hidden = YES;
                if (label.alpha != 0.0) label.alpha = 0.0;
                if (label.text.length > 0) label.text = @"";
            }
        }
        HLNeutralizeSystemLabels(subview);
    }
}

// Ищем метку с тегом (дату часов HyperLockClock, тег 9002) — под ней
// размещаем свой терминальный блок.
static UILabel *HLFindOwnedLabel(UIView *root, NSInteger tag) {
    for (UIView *subview in root.subviews) {
        if (subview.tag == tag && [subview isKindOfClass:[UILabel class]]) {
            return (UILabel *)subview;
        }
        UILabel *found = HLFindOwnedLabel(subview, tag);
        if (found) return found;
    }
    return nil;
}

#pragma mark - Text building

static NSAttributedString *HLBuildText(NSArray<NSString *> *logo,
                                      NSArray<NSString *> *values,
                                      NSArray<NSString *> *keys,
                                      NSUInteger keyWidth,
                                      UIFont *font) {
    UIFont *bold = HLMono(font.pointSize, YES);
    NSShadow *shadow = HLShadow();
    UIColor *logoColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    UIColor *headerColor = [UIColor colorWithRed:0.49 green:0.91 blue:0.45 alpha:1.0];
    UIColor *sepColor = [UIColor colorWithWhite:1.0 alpha:0.7];
    UIColor *keyColor = [UIColor colorWithRed:0.40 green:0.66 blue:1.0 alpha:1.0];
    UIColor *valueColor = UIColor.whiteColor;

    NSUInteger logoWidth = 0;
    for (NSString *line in logo) logoWidth = MAX(logoWidth, line.length);
    NSUInteger logoColumn = logoWidth + 2;

    NSString *header = values[0];
    NSString *separator = values[1];

    NSUInteger infoCount = 2 + keys.count;
    NSUInteger lineCount = MAX(logo.count, infoCount);

    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    for (NSUInteger i = 0; i < lineCount; i++) {
        if (i > 0) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        }

        // Left column: the Apple logo, padded to a fixed width.
        NSString *logoLine = i < logo.count ? logo[i] : @"";
        NSString *paddedLogo = [logoLine stringByPaddingToLength:logoColumn
                                                      withString:@" "
                                                 startingAtIndex:0];
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:paddedLogo attributes:@{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: logoColor,
            NSShadowAttributeName: shadow,
        }]];

        if (i >= infoCount) continue;

        NSDictionary *attrs;
        NSString *text;
        if (i == 0) { // user@host
            text = header;
            attrs = @{
                NSFontAttributeName: bold,
                NSForegroundColorAttributeName: headerColor,
                NSShadowAttributeName: shadow,
            };
        } else if (i == 1) { // separator
            text = separator;
            attrs = @{
                NSFontAttributeName: font,
                NSForegroundColorAttributeName: sepColor,
                NSShadowAttributeName: shadow,
            };
        } else { // key: value
            NSUInteger field = i - 2;
            NSString *paddedKey = [[keys[field] stringByAppendingString:@":"]
                stringByPaddingToLength:keyWidth withString:@" " startingAtIndex:0];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:paddedKey attributes:@{
                NSFontAttributeName: font,
                NSForegroundColorAttributeName: keyColor,
                NSShadowAttributeName: shadow,
            }]];
            text = values[field + 2];
            attrs = @{
                NSFontAttributeName: font,
                NSForegroundColorAttributeName: valueColor,
                NSShadowAttributeName: shadow,
            };
        }
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:attrs]];
    }
    return out;
}

#pragma mark - Styling

static void HLApplyStyle(id dateView);

static void HLScheduleRefresh(id dateView) {
    __weak UIView *weakView = (UIView *)dateView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIView *view = weakView;
        if (!view) return;
        if (!view.window) {
            objc_setAssociatedObject(view, kHLRefreshKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        HLApplyStyle(view);
        HLScheduleRefresh(view);
    });
}

static void HLApplyStyle(id dateView) {
    UIView *view = (UIView *)dateView;
    if (CGRectGetWidth(view.bounds) < 1.0) return;

    UILabel *infoLabel = objc_getAssociatedObject(dateView, kHLInfoLabelKey);
    UIView *container = view.superview ?: view;
    CGPoint topLeft = [container convertPoint:CGPointZero fromView:view];

    if (!infoLabel) {
        infoLabel = [[HLTerminalLabel alloc] init];
        infoLabel.tag = 9100;
        infoLabel.numberOfLines = 0;
        infoLabel.textAlignment = NSTextAlignmentLeft;
        // Тёмный фон, как в терминале.
        infoLabel.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.94];
        infoLabel.layer.cornerRadius = 12.0;
        infoLabel.layer.masksToBounds = YES;
        infoLabel.layer.borderWidth = 1.0;
        infoLabel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
        infoLabel.userInteractionEnabled = NO;
        [container addSubview:infoLabel];
        objc_setAssociatedObject(dateView, kHLInfoLabelKey, infoLabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (infoLabel.superview != container) {
        [container addSubview:infoLabel]; // move along with the date view
    }

    // Запоминаем исходную высоту области даты ДО очистки системного текста
    // (на случай, если метки схлопнутся под autolayout).
    NSValue *boundsValue = objc_getAssociatedObject(dateView, kHLBoundsKey);
    if (!boundsValue && CGRectGetHeight(view.bounds) > 1.0) {
        boundsValue = [NSValue valueWithCGRect:view.bounds];
        objc_setAssociatedObject(dateView, kHLBoundsKey, boundsValue, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // Hide everything the system drew (clock, date, alarm) — без удаления,
    // чтобы рамки остались для слота часов.
    HLHideSystemContainers(dateView);
    HLNeutralizeSystemLabels(view);

    // --- Content -------------------------------------------------------
    NSString *machine = HLMachine();
    NSString *marketing = HLMarketingName(machine);
    NSString *hostLine = marketing.length > 0
        ? [NSString stringWithFormat:@"%@ (%@)", marketing, machine]
        : machine;

    NSString *osName = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad
        ? @"iPadOS" : @"iOS";
    NSString *build = HLSysctlString("kern.osversion");
    NSString *osLine = build.length > 0
        ? [NSString stringWithFormat:@"%@ %@ (%@)", osName, UIDevice.currentDevice.systemVersion, build]
        : [NSString stringWithFormat:@"%@ %@", osName, UIDevice.currentDevice.systemVersion];

    NSString *userName = NSUserName().length > 0 ? NSUserName() : @"mobile";
    NSString *deviceName = UIDevice.currentDevice.name.length > 0
        ? UIDevice.currentDevice.name : @"iPhone";
    if (deviceName.length > 26) {
        deviceName = [[deviceName substringToIndex:26] stringByAppendingString:@"…"];
    }
    NSString *header = [NSString stringWithFormat:@"%@@%@", userName, deviceName];
    NSString *separator = [@"" stringByPaddingToLength:header.length
                                            withString:@"─"
                                       startingAtIndex:0];

    CGSize native = UIScreen.mainScreen.nativeBounds.size;

    NSArray<NSString *> *keys = @[
        @"OS", @"Host", @"Kernel", @"Uptime", @"Date", @"Resolution",
        @"DE", @"CPU", @"Memory", @"Storage", @"Battery", @"Jailbreak", @"Packages",
    ];
    NSArray<NSString *> *values = @[
        osLine,
        hostLine,
        HLSysctlString("kern.osrelease") ?: @"?",
        HLFormatUptime(HLUptimeSeconds()),
        [HLDateFormatter() stringFromDate:[NSDate date]],
        [NSString stringWithFormat:@"%.0fx%.0f", native.width, native.height],
        @"SpringBoard",
        [NSString stringWithFormat:@"%u cores", (unsigned)NSProcessInfo.processInfo.processorCount],
        HLMemoryLine(),
        HLStorageLine(),
        HLBatteryLine(),
        HLJailbreakLine(),
        [NSString stringWithFormat:@"%lu (dpkg)", (unsigned long)HLDPKGCount()],
    ];

    // Column width for the keys ("Resolution:" is the longest + one space).
    NSUInteger keyWidth = 2;
    for (NSString *key in keys) keyWidth = MAX(keyWidth, key.length + 2);

    // HLBuildText expects [header, separator, ...field values].
    NSArray<NSString *> *allValues = [@[header, separator] arrayByAddingObjectsFromArray:values];

    // --- Sizing --------------------------------------------------------
    NSArray<NSString *> *logo = HLLogoLines();
    NSUInteger logoWidth = 0;
    for (NSString *line in logo) logoWidth = MAX(logoWidth, line.length);
    NSUInteger logoColumn = logoWidth + 2;

    NSUInteger infoCount = 2 + keys.count;
    NSUInteger lineCount = MAX(logo.count, infoCount);
    NSUInteger maxChars = logoColumn;
    maxChars = MAX(maxChars, logoColumn + MAX(header.length, separator.length));
    for (NSUInteger i = 0; i < keys.count; i++) {
        // paddedKey уже занимает keyWidth символов, дальше — значение.
        maxChars = MAX(maxChars, logoColumn + keyWidth + values[i].length);
    }

    // --- Якорь: под датой от часов HyperLockClock (тег 9002), если она
    //     установлена, иначе под штатной областью даты --------------------
    CGFloat anchorY;
    UILabel *clockDate = HLFindOwnedLabel(view, 9002);
    if (clockDate && clockDate.superview) {
        CGRect clockDateFrame = [clockDate.superview convertRect:clockDate.frame toView:container];
        anchorY = CGRectGetMaxY(clockDateFrame) + 10.0;
    } else {
        CGFloat dateViewHeight = boundsValue
            ? CGRectGetHeight(boundsValue.CGRectValue)
            : CGRectGetHeight(view.bounds);
        anchorY = topLeft.y + dateViewHeight + 8.0;
    }

    CGFloat screenW = view.window ? CGRectGetWidth(view.window.bounds) : CGRectGetWidth(view.bounds);
    // Поля терминала (10 pt слева/справа) + отступы экрана.
    CGFloat usable = screenW - 44.0;

    CGFloat size = 11.0;
    UIFont *probe = HLMono(size, NO);
    CGFloat charW = [@"MMMMMMMMMM" sizeWithAttributes:@{NSFontAttributeName: probe}].width / 10.0;
    CGFloat textW = (CGFloat)maxChars * charW;
    if (textW > usable && textW > 0) size *= (usable / textW);
    size = MAX(6.5, MIN(11.0, size));

    UIFont *font = HLMono(size, NO);
    if (view.window) {
        CGFloat bottomLimit = CGRectGetHeight(view.window.bounds) - 110.0; // quick action buttons
        CGFloat available = bottomLimit - anchorY;
        CGFloat needed = font.lineHeight * (CGFloat)lineCount + 16.0; // + поля терминала
        if (available > 40.0 && needed > available) {
            size = MAX(6.0, size * (available / needed));
            font = HLMono(size, NO);
        }
    }
    charW = [@"MMMMMMMMMM" sizeWithAttributes:@{NSFontAttributeName: font}].width / 10.0;
    textW = (CGFloat)maxChars * charW;
    CGFloat blockW = textW + 20.0;                     // поля слева/справа
    CGFloat totalH = ceil(font.lineHeight * (CGFloat)lineCount) + 16.0; // поля сверху/снизу

    // --- Rebuild text only when something changed ----------------------
    NSString *signature = [NSString stringWithFormat:@"%.1f|%@",
                           size, [allValues componentsJoinedByString:@"\u241F"]];
    NSString *cached = objc_getAssociatedObject(dateView, kHLSigKey);
    if (![signature isEqualToString:cached]) {
        infoLabel.attributedText = HLBuildText(logo, allValues, keys, keyWidth, font);
        objc_setAssociatedObject(dateView, kHLSigKey, signature, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // --- Placement: block centered on the screen, below the clock -------
    CGFloat midX;
    if (view.window) {
        CGPoint windowCenter = CGPointMake(CGRectGetMidX(view.window.bounds),
                                           CGRectGetMidY(view.window.bounds));
        midX = [container convertPoint:windowCenter fromView:view.window].x;
    } else {
        midX = CGRectGetMidX(container.bounds);
    }
    infoLabel.frame = CGRectMake(midX - blockW / 2.0, anchorY, blockW, totalH);
    infoLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleRightMargin;
}

#pragma mark - Hook

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
    HLApplyStyle(self);
}

- (void)didMoveToWindow {
    %orig;
    HLApplyStyle(self);
    UIView *view = (UIView *)self;
    if (view.window && ![objc_getAssociatedObject(self, kHLRefreshKey) boolValue]) {
        objc_setAssociatedObject(self, kHLRefreshKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        HLScheduleRefresh(self);
    }
}

%end
