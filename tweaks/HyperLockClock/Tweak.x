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

#pragma mark - Styling

static const void *kHLClockLabelKey = &kHLClockLabelKey;
static const void *kHLDateLabelKey = &kHLDateLabelKey;

static UILabel *HLCachedLabel(id dateView, const void *key, void (^create)(UILabel *)) {
    UILabel *label = objc_getAssociatedObject(dateView, key);
    if (!label) {
        label = [[UILabel alloc] init];
        label.numberOfLines = 1;
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = [UIColor whiteColor];
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.5;
        create(label);
        objc_setAssociatedObject(dateView, key, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return label;
}

static void HLApplyStyle(id dateView) {
    UIView *view = (UIView *)dateView;
    if (CGRectGetWidth(view.bounds) < 1.0) return;

    // 1. The stock clock label. We only borrow three things from it: the font
    //    size, the text and the vertical slot it occupies. Horizontally it is
    //    laid out for the system font metrics, so with Avenir it always drifts
    //    off-center — we hide it and draw our own instead.
    UILabel *systemTime = HLValue(dateView, @"_timeLabel");
    if (![systemTime isKindOfClass:[UILabel class]]) systemTime = HLValue(dateView, @"timeLabel");
    if (![systemTime isKindOfClass:[UILabel class]]) {
        UIView *timeView = HLValue(dateView, @"_timeView");
        if ([timeView isKindOfClass:[UIView class]]) systemTime = HLFirstLabel(timeView);
    }

    CGFloat timeSize = 96.0;
    if ([systemTime isKindOfClass:[UILabel class]] && systemTime.font.pointSize > 1.0) {
        timeSize = systemTime.font.pointSize;
    }
    if ([systemTime isKindOfClass:[UILabel class]]) {
        systemTime.hidden = YES;   // re-hidden every pass: the system may show it again
        systemTime.alpha = 0.0;
    }

    // 2. Our clock: spans the full width of the lock screen view, text centered
    //    inside it, and the whole label shifted so its middle sits exactly on
    //    the horizontal center of the *screen* (view center as a fallback).
    UILabel *clockLabel = HLCachedLabel(dateView, kHLClockLabelKey, ^(UILabel *label) {
        [view addSubview:label];
    });
    HLSetFont(clockLabel, HLFont(@[@"AvenirNext-Bold", @"Avenir-Heavy", @"AvenirNext-Heavy"],
                                  timeSize, UIFontWeightBold));

    NSString *timeText = nil;
    if ([systemTime isKindOfClass:[UILabel class]] && systemTime.text.length > 0) {
        timeText = systemTime.text; // the system keeps updating it even when hidden
    } else {
        timeText = [HLTimeFormatter() stringFromDate:[NSDate date]];
    }
    if (![clockLabel.text isEqualToString:timeText]) clockLabel.text = timeText;

    CGFloat width = CGRectGetWidth(view.bounds);
    CGFloat midX = CGRectGetMidX(view.bounds);
    if (view.window) {
        CGPoint windowCenter = CGPointMake(CGRectGetMidX(view.window.bounds),
                                           CGRectGetMidY(view.window.bounds));
        midX = [view convertPoint:windowCenter fromView:view.window].x;
    }

    // Vertical slot: wherever the system put its label (converted to our space).
    CGFloat slotY = CGRectGetHeight(view.bounds) * 0.05;
    CGFloat slotH = timeSize * 1.3;
    if ([systemTime isKindOfClass:[UILabel class]] && systemTime.superview) {
        CGRect slot = [systemTime.superview convertRect:systemTime.frame toView:view];
        if (CGRectGetHeight(slot) > 1.0) {
            slotY = CGRectGetMinY(slot);
            slotH = CGRectGetHeight(slot);
        }
    }

    CGFloat clockHeight = ceil(clockLabel.font.lineHeight);
    CGFloat clockY = slotY + MAX(0.0, (slotH - clockHeight) / 2.0);
    clockLabel.frame = CGRectMake(midX - width / 2.0, clockY, width, clockHeight);
    clockLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;

    // 3. Hide the stock date/alarm line, we draw our own HyperOS-style one.
    UIView *subtitle = HLValue(dateView, @"_dateSubtitleView");
    if (![subtitle isKindOfClass:[UIView class]]) subtitle = HLValue(dateView, @"dateSubtitleView");
    if ([subtitle isKindOfClass:[UIView class]]) subtitle.hidden = YES;

    // 4. Our date line: Avenir, right under the clock, same horizontal axis.
    UILabel *dateLabel = HLCachedLabel(dateView, kHLDateLabelKey, ^(UILabel *label) {
        [view addSubview:label];
    });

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
}

%end
