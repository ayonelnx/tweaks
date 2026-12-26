#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#pragma mark - Keys

static const void *kHLClockLabelKey = &kHLClockLabelKey;
static const void *kHLDateLabelKey = &kHLDateLabelKey;
static const void *kHLSlotKey = &kHLSlotKey;
static const void *kHLRefreshKey = &kHLRefreshKey;

// Теги >= kHLOwnedTag принадлежат расширениям и никогда не прячутся:
// HyperLockClock: 9001 (часы), 9002 (дата); TerminfoOS: 9100 (терминал).
static const NSInteger kHLOwnedTag = 9000;

#pragma mark - Helpers

static id HLValue(id object, NSString *key) {
    if (!object) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static UILabel *HLFirstLabel(UIView *view) {
    if ([view isKindOfClass:[UILabel class]]) return (UILabel *)view;
    for (UIView *subview in view.subviews) {
        UILabel *label = HLFirstLabel(subview);
        if (label) return label;
    }
    return nil;
}

// Tries each font name in order, falls back to a system font of the same weight.
static UIFont *HLFont(NSArray<NSString *> *names, CGFloat size, UIFontWeight weight) {
    for (NSString *name in names) {
        UIFont *font = [UIFont fontWithName:name size:size];
        if (font) return font;
    }
    return [UIFont systemFontOfSize:size weight:weight];
}

static NSDateFormatter *HLDateFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateStyle = NSDateFormatterMediumStyle; // "26 Dec 2026"
        formatter.timeStyle = NSDateFormatterNoStyle;
    });
    return formatter;
}

static NSDateFormatter *HLTimeFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateStyle = NSDateFormatterNoStyle;
        formatter.timeStyle = NSDateFormatterShortStyle; // "9:41" / "21:41"
    });
    return formatter;
}

static void HLSetFont(UILabel *label, UIFont *font) {
    if (!label) return;
    // Only touch the font when it actually changes, otherwise we re-invalidate
    // layout on every pass and SpringBoard loops.
    if (![label.font.fontName isEqualToString:font.fontName] ||
        label.font.pointSize != font.pointSize) {
        label.font = font;
    }
}

static UILabel *HLSystemTimeLabel(id dateView) {
    UILabel *systemTime = HLValue(dateView, @"_timeLabel");
    if (![systemTime isKindOfClass:[UILabel class]]) systemTime = HLValue(dateView, @"timeLabel");
    if (![systemTime isKindOfClass:[UILabel class]]) {
        UIView *timeView = HLValue(dateView, @"_timeView");
        if ([timeView isKindOfClass:[UIView class]]) systemTime = HLFirstLabel(timeView);
    }
    return [systemTime isKindOfClass:[UILabel class]] ? systemTime : nil;
}

#pragma mark - System content

// Полная нейтрализация системных подписей: hidden + alpha 0 + пустой текст.
// Даже если система снова покажет метку — рисовать нечего, «раздвоения» не будет.
// Всё, что помечено тегом >= kHLOwnedTag, принадлежит расширениям (в т.ч.
// TerminfoOS) и остаётся видимым.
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

// Контейнеры часов/даты прячем, но НЕ удаляем: рамки системных меток нужны
// для запоминания слота и для TerminfoOS.
static void HLHideSystemContainers(id dateView) {
    for (NSString *name in @[@"_dateSubtitleView", @"dateSubtitleView", @"_timeView", @"timeView"]) {
        id object = HLValue(dateView, name);
        if ([object isKindOfClass:[UIView class]]) {
            UIView *view = (UIView *)object;
            if (!view.hidden) view.hidden = YES;
            if (view.alpha != 0.0) view.alpha = 0.0;
        }
    }
}

// Слот системных часов запоминаем один раз: после очистки текста метка может
// схлопнуться, а исходная позиция нам нужна стабильная.
static void HLCaptureSlot(id dateView, UIView *view) {
    if (objc_getAssociatedObject(dateView, kHLSlotKey)) return;
    UILabel *systemTime = HLSystemTimeLabel(dateView);
    if (systemTime && systemTime.superview && CGRectGetHeight(systemTime.frame) > 1.0) {
        CGRect slot = [systemTime.superview convertRect:systemTime.frame toView:view];
        objc_setAssociatedObject(dateView, kHLSlotKey, [NSValue valueWithCGRect:slot],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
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

    HLCaptureSlot(dateView, view);
    HLHideSystemContainers(dateView);
    HLNeutralizeSystemLabels(view);

    UILabel *systemTime = HLSystemTimeLabel(dateView);
    CGFloat timeSize = 96.0;
    if (systemTime && systemTime.font.pointSize > 1.0) timeSize = systemTime.font.pointSize;

    // Горизонталь: центр экрана (не view — на случай смещения).
    CGFloat width = CGRectGetWidth(view.bounds);
    CGFloat midX = CGRectGetMidX(view.bounds);
    if (view.window) {
        CGPoint windowCenter = CGPointMake(CGRectGetMidX(view.window.bounds),
                                           CGRectGetMidY(view.window.bounds));
        midX = [view convertPoint:windowCenter fromView:view.window].x;
    }

    // --- Часы: своя метка, Avenir, по центру экрана ---
    UILabel *clockLabel = objc_getAssociatedObject(dateView, kHLClockLabelKey);
    if (!clockLabel) {
        clockLabel = [[UILabel alloc] init];
        clockLabel.tag = 9001;
        clockLabel.numberOfLines = 1;
        clockLabel.textAlignment = NSTextAlignmentCenter;
        clockLabel.textColor = [UIColor whiteColor];
        clockLabel.adjustsFontSizeToFitWidth = YES;
        clockLabel.minimumScaleFactor = 0.5;
        [view addSubview:clockLabel];
        objc_setAssociatedObject(dateView, kHLClockLabelKey, clockLabel,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    HLSetFont(clockLabel, HLFont(@[@"AvenirNext-Bold", @"Avenir-Heavy", @"AvenirNext-Heavy"],
                                 timeSize, UIFontWeightBold));
    NSString *timeText = [HLTimeFormatter() stringFromDate:[NSDate date]];
    if (![clockLabel.text isEqualToString:timeText]) clockLabel.text = timeText;

    // Вертикаль: запомненный слот системных часов (или безопасный фолбэк).
    CGRect slot;
    NSValue *slotValue = objc_getAssociatedObject(dateView, kHLSlotKey);
    if (slotValue) {
        slot = slotValue.CGRectValue;
    } else {
        slot = CGRectMake(0, CGRectGetHeight(view.bounds) * 0.05, width, timeSize * 1.3);
    }

    CGFloat clockHeight = ceil(clockLabel.font.lineHeight);
    CGFloat clockY = CGRectGetMinY(slot) + MAX(0.0, (CGRectGetHeight(slot) - clockHeight) / 2.0);
    clockLabel.frame = CGRectMake(midX - width / 2.0, clockY, width, clockHeight);
    clockLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;

    // --- Дата: под часами, та же ось ---
    UILabel *dateLabel = objc_getAssociatedObject(dateView, kHLDateLabelKey);
    if (!dateLabel) {
        dateLabel = [[UILabel alloc] init];
        dateLabel.tag = 9002;
        dateLabel.numberOfLines = 1;
        dateLabel.textAlignment = NSTextAlignmentCenter;
        dateLabel.textColor = [UIColor whiteColor];
        [view addSubview:dateLabel];
        objc_setAssociatedObject(dateView, kHLDateLabelKey, dateLabel,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat dateSize = MAX(12.0, MIN(22.0, timeSize * 0.18));
    HLSetFont(dateLabel, HLFont(@[@"AvenirNext-Medium", @"Avenir-Book"],
                                dateSize, UIFontWeightMedium));
    dateLabel.textColor = [UIColor whiteColor];

    NSString *dateText = [HLDateFormatter() stringFromDate:[NSDate date]];
    if (![dateLabel.text isEqualToString:dateText]) dateLabel.text = dateText;

    CGFloat dateHeight = ceil(dateLabel.font.lineHeight);
    CGFloat dateY = CGRectGetMaxY(clockLabel.frame) + 4.0;
    if (dateY + dateHeight > CGRectGetHeight(view.bounds)) {
        dateY = MAX(0.0, CGRectGetHeight(view.bounds) - dateHeight);
    }
    dateLabel.frame = CGRectMake(midX - width / 2.0, dateY, width, dateHeight);
    dateLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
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
