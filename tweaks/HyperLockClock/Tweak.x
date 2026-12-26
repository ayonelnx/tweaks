#import <UIKit/UIKit.h>
#import <objc/runtime.h>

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

static void HLSetFont(UILabel *label, UIFont *font) {
    if (!label) return;
    // Only touch the font when it actually changes, otherwise we re-invalidate
    // layout on every pass and SpringBoard loops.
    if (![label.font.fontName isEqualToString:font.fontName] ||
        label.font.pointSize != font.pointSize) {
        label.font = font;
    }
}

#pragma mark - Styling

static const void *kHLDateLabelKey = &kHLDateLabelKey;

static void HLApplyStyle(id dateView) {
    UIView *view = (UIView *)dateView;
    if (CGRectGetWidth(view.bounds) < 1.0) return;

    // 1. The clock: Avenir, bold, centered.
    UILabel *timeLabel = HLValue(dateView, @"_timeLabel");
    if (![timeLabel isKindOfClass:[UILabel class]]) timeLabel = HLValue(dateView, @"timeLabel");
    if (![timeLabel isKindOfClass:[UILabel class]]) {
        UIView *timeView = HLValue(dateView, @"_timeView");
        if ([timeView isKindOfClass:[UIView class]]) timeLabel = HLFirstLabel(timeView);
    }

    CGFloat timeSize = 96.0;
    if ([timeLabel isKindOfClass:[UILabel class]]) {
        if (timeLabel.font.pointSize > 1.0) timeSize = timeLabel.font.pointSize;
        HLSetFont(timeLabel, HLFont(@[@"AvenirNext-Bold", @"Avenir-Heavy", @"AvenirNext-Heavy"],
                                    timeSize, UIFontWeightBold));
        timeLabel.textAlignment = NSTextAlignmentCenter;
        // Система позиционирует метку под метрики своего шрифта, поэтому
        // под Avenir часы уезжали вбок. Шаг 1: растягиваем метку на всю
        // ширину родителя — текст центрируется внутри неё. Шаг 2: подвинуть
        // метку так, чтобы её центр совпал с центром lock-screen view
        // (родитель может быть смещён относительно view).
        UIView *clockParent = timeLabel.superview;
        if (clockParent) {
            CGRect clockFrame = timeLabel.frame;
            clockFrame.origin.x = 0;
            clockFrame.size.width = CGRectGetWidth(clockParent.bounds);
            timeLabel.frame = clockFrame;

            CGPoint targetMid = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), 0)
                                            toView:clockParent];
            CGFloat dx = targetMid.x - CGRectGetMidX(clockFrame);
            if (fabs(dx) > 0.5) {
                clockFrame.origin.x += dx;
                timeLabel.frame = clockFrame;
            }
        }
    }

    // 2. Hide the stock date/alarm line, we draw our own HyperOS-style one.
    UIView *subtitle = HLValue(dateView, @"_dateSubtitleView");
    if (![subtitle isKindOfClass:[UIView class]]) subtitle = HLValue(dateView, @"dateSubtitleView");
    if ([subtitle isKindOfClass:[UIView class]]) subtitle.hidden = YES;

    // 3. Our date line: Avenir, right under the clock.
    UILabel *dateLabel = objc_getAssociatedObject(dateView, kHLDateLabelKey);
    if (!dateLabel) {
        dateLabel = [[UILabel alloc] init];
        dateLabel.numberOfLines = 1;
        dateLabel.textAlignment = NSTextAlignmentCenter;
        dateLabel.textColor = [UIColor whiteColor];
        [view addSubview:dateLabel];
        objc_setAssociatedObject(dateView, kHLDateLabelKey, dateLabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat dateSize = MAX(12.0, MIN(22.0, timeSize * 0.18));
    HLSetFont(dateLabel, HLFont(@[@"AvenirNext-Medium", @"Avenir-Book"],
                                dateSize, UIFontWeightMedium));
    dateLabel.textColor = [UIColor whiteColor];

    NSString *text = [HLDateFormatter() stringFromDate:[NSDate date]];
    if (![dateLabel.text isEqualToString:text]) dateLabel.text = text;

    // Position it directly below the clock (converted to our coordinate space).
    CGRect timeFrame;
    if ([timeLabel isKindOfClass:[UILabel class]] && timeLabel.superview) {
        timeFrame = [timeLabel.superview convertRect:timeLabel.frame toView:view];
    } else {
        timeFrame = CGRectMake(0, 0, CGRectGetWidth(view.bounds), CGRectGetHeight(view.bounds) * 0.6);
    }

    CGFloat height = ceil(dateLabel.font.lineHeight);
    CGFloat top = CGRectGetMaxY(timeFrame) + 4.0;
    if (top + height > CGRectGetHeight(view.bounds)) {
        top = MAX(0.0, CGRectGetHeight(view.bounds) - height);
    }
    dateLabel.frame = CGRectMake(0, top, CGRectGetWidth(view.bounds), height);
    dateLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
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
}

%end
