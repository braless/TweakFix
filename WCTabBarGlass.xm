#import <sys/sysctl.h>
#import <unistd.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *const WCEnabled = @"com.mjh.wctabbarglass.enabled";
static NSString *const WCHideLargeText = @"com.mjh.wctabbarglass.hideLargeText";
static NSString *const WCCapsule = @"com.mjh.wctabbarglass.capsule";
static NSString *const WCCapsuleHaptic = @"com.mjh.wctabbarglass.capsule.haptic";
static NSString *const WCRim = @"com.mjh.wctabbarglass.rim";
static char WCStateKey, WCBarSnapshotKey, WCCompositedSnapshotKey;
static char WCCapsuleStateKey, WCCapsuleScrollKey;
static const CGFloat WCGCapsuleSize = 44.0;
static NSHashTable<UIView *> *WCBars;
static NSDate *WCLastCapsuleInteraction = nil;
static NSTimer *WCGAutoCollapseTimer = nil;
static NSDate *WCLastTabTapFeedbackDate = nil;
static BOOL WCGUserTouchInProgress = NO;
static UIImpactFeedbackGenerator *WCTapFeedbackGenerator = nil;
static NSInteger WCTapFeedbackStyle = -1;

extern "C" BOOL WCTabBarGlassEnabled(void);
extern "C" BOOL WCTabBarGlassCapsuleEnabled(void);
extern "C" BOOL WCTabBarGlassCapsuleHapticEnabled(void);
extern "C" void WCTabBarGlassSetCapsuleHapticEnabled(BOOL enabled);
extern "C" BOOL WCTabBarGlassRimEnabled(void);
extern "C" void WCTabBarGlassSetRimEnabled(BOOL enabled);
extern "C" float WCTabBarGlassCapsuleParameterValue(NSInteger parameter);
extern "C" void WCTabBarGlassSetCapsuleParameterValue(NSInteger parameter, float value);

@class WCGCapsuleState;
static void WCGCapsuleCleanupForHost(UIView *host);
static void WCGCapsuleDetachVisualForHost(UIView *host, UIView *bar);
static void WCGCapsuleSyncForHost(UIView *host, UIView *bar);
static void WCGCapsuleSyncForAllBars(void);
static BOOL WCGHostCanShowCapsule(UIView *host);
static UIViewController *WCGWindowTopViewController(UIWindow *window);
static void WCGHandleCapsuleScrollView(UIScrollView *scrollView);
static void WCGSetCapsuleCollapsed(WCGCapsuleState *state, BOOL collapsed);
static void WCGUpdateAutoCollapseTimer(void);
static void WCGMarkCapsuleInteraction(void);
static void WCGPlayTabTapFeedback(void);
static void WCGTriggerTabTapFeedbackOnceOnMain(void);
static void WCGTriggerTabTapFeedbackOnce(void);
static WCGCapsuleState *WCGCapsuleStateForBar(UIView *bar);

static NSInteger WCGSystemMajorVersion(void) {
    static NSInteger majorVersion = -1;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        majorVersion = [NSProcessInfo processInfo].operatingSystemVersion.majorVersion;
    });
    return majorVersion;
}

static BOOL WCGUseNativeTabBarGlass(void) {
    BOOL sdkSupports = NO;
    if (@available(iOS 26.0, *)) sdkSupports = YES;
    NSInteger major = WCGSystemMajorVersion();
    BOOL isIOS26 = (major == 26);
    BOOL isIOS27OrLater = (major >= 27);
    return sdkSupports && (isIOS26 || isIOS27OrLater);
}

@interface WCBarSnapshotContext : NSObject
@property(nonatomic) UIEdgeInsets insets;
@property(nonatomic) NSUInteger itemCount;
@property(nonatomic) NSUInteger selectedIndex;
@end
@implementation WCBarSnapshotContext
@end

@interface WCGCapsuleState : NSObject
@property(nonatomic,weak) UIView *host;
@property(nonatomic,weak) UIView *bar;
@property(nonatomic,weak) UIView *container;
@property(nonatomic,strong) UIButton *button;
@property(nonatomic) BOOL collapsed;
@property(nonatomic) BOOL visualSuppressed;
@end

@implementation WCGCapsuleState
- (void)restoreTapped {
    WCGSetCapsuleCollapsed(self, NO);
}
@end

extern const unsigned char WCRimStart[], WCRimEnd[];
static UIImageView *WCArtwork(const unsigned char *start, const unsigned char *end, CGFloat cap) {
    NSData *data = [NSData dataWithBytesNoCopy:(void *)start length:(uintptr_t)end-(uintptr_t)start freeWhenDone:NO];
    UIImage *image = [UIImage imageWithData:data scale:3];
    return [[UIImageView alloc] initWithImage:[image resizableImageWithCapInsets:UIEdgeInsetsMake(0,cap,0,cap) resizingMode:UIImageResizingModeStretch]];
}

static void WCStopBlurAnimator(UIViewPropertyAnimator *animator) {
    if (animator.state == UIViewAnimatingStateActive) [animator stopAnimation:YES];
    else if (animator.state == UIViewAnimatingStateStopped) [animator finishAnimationAtPosition:UIViewAnimatingPositionCurrent];
}

@interface WCGlassState : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIView *bar;
@property(nonatomic,strong) UIView *plate;
@property(nonatomic,strong) UIVisualEffectView *blur;
@property(nonatomic,strong) UIView *baseFill;
@property(nonatomic,strong) UIViewPropertyAnimator *blurAnimator;
@property(nonatomic,strong) UIImageView *rim;
@property(nonatomic,strong) UIView *selection;
@property(nonatomic,strong) UIPanGestureRecognizer *pan;
@property(nonatomic,strong) UISelectionFeedbackGenerator *haptic;
@property(nonatomic) NSUInteger itemCount;
@property(nonatomic) CGFloat slotWidth;
@property(nonatomic) CGFloat slotStep;
@property(nonatomic) CGFloat dragOffsetX;
@property(nonatomic) NSUInteger dragTargetIndex;
@property(nonatomic) BOOL dragging;
@property(nonatomic) BOOL settling;
@property(nonatomic,strong) UITabBarAppearance *appearance;
@property(nonatomic,strong) UITabBarAppearance *scrollAppearance;
@property(nonatomic,strong) UIColor *background;
@property(nonatomic,strong) NSMapTable<UIView *,NSNumber *> *backgrounds;
@property(nonatomic,strong) NSMapTable<UIView *,NSValue *> *itemTransforms;
@property(nonatomic,strong) NSMapTable<UIView *,NSValue *> *iconTransforms;
@property(nonatomic,strong) NSMapTable<UIView *,NSValue *> *badgeCenters;
@property(nonatomic,strong) NSMapTable<UILabel *,UIFont *> *labelFonts;
@property(nonatomic,strong) NSMapTable<UILabel *,NSValue *> *labelFrames;
@property(nonatomic,strong) NSMapTable<UILabel *,NSNumber *> *labelHidden;
@property(nonatomic,strong) CAGradientLayer *wash;
@property(nonatomic) NSUInteger displayedIndex;
@property(nonatomic) BOOL updating;
@end
@implementation WCGlassState
- (void)dealloc {
    WCStopBlurAnimator(self.blurAnimator);
}
@end

static void WCInvalidateBlur(WCGlassState *state) {
    if (!state.wash) return;
    WCStopBlurAnimator(state.blurAnimator);
    state.blurAnimator = nil;
}

static void WCUpdateBlur(WCGlassState *state, CGFloat fraction) {
    if (!state.wash) return;
    BOOL rebuild = !state.blurAnimator || state.blurAnimator.state != UIViewAnimatingStateActive;
    if (rebuild) {
        WCInvalidateBlur(state);
        UIVisualEffectView *blurView = state.blur;
        blurView.effect = nil;
        UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:1 curve:UIViewAnimationCurveLinear animations:^{
            blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        }];
        animator.pausesOnCompletion = YES;
        [animator pauseAnimation];
        state.blurAnimator = animator;
    }
    if (rebuild || state.blurAnimator.fractionComplete != fraction) state.blurAnimator.fractionComplete = fraction;
}

typedef NS_ENUM(NSInteger, WCParameter) { WCDuration, WCTransparency, WCBlur, WCParameterCount };
static NSString *WCKey(WCParameter p) {
    return @[@"com.mjh.wctabbarglass.duration", @"com.mjh.wctabbarglass.transparency", @"com.mjh.wctabbarglass.blur"][p];
}
static const float WCMinimum[] = {0, 0, 0};
static const float WCMaximum[] = {0.6, 1, 1};
static const float WCDefault[] = {0.4, 0.4, 0.6};
static CGFloat WCValue(WCParameter p) {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:WCKey(p)];
    if (![saved respondsToSelector:@selector(doubleValue)]) return WCDefault[p];
    double value = [saved doubleValue];
    return isfinite(value) ? MIN(WCMaximum[p], MAX(WCMinimum[p], value)) : WCDefault[p];
}

typedef NS_ENUM(NSInteger, WCCapsuleParameter) {
    WCCapsuleSensitivity,
    WCCapsuleAnimation,
    WCCapsuleHapticStrength,
    WCCapsuleAutoDelay,
    WCCapsuleParameterCount
};
static NSString *WCCapsuleKey(WCCapsuleParameter p) {
    return @[@"com.mjh.wctabbarglass.capsule.sensitivity",
             @"com.mjh.wctabbarglass.capsule.animation",
             @"com.mjh.wctabbarglass.capsule.hapticStrength",
             @"com.mjh.wctabbarglass.capsule.autoDelay"][p];
}
static const float WCCapsuleMinimum[] = {8, 0.05, 0, 0};
static const float WCCapsuleMaximum[] = {80, 0.8, 1, 30};
static const float WCCapsuleDefault[] = {10, 0.26, 0.5, 0};
static CGFloat WCCapsuleValue(WCCapsuleParameter p) {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:WCCapsuleKey(p)];
    if (![saved respondsToSelector:@selector(doubleValue)]) return WCCapsuleDefault[p];
    double value = [saved doubleValue];
    return isfinite(value) ? MIN(WCCapsuleMaximum[p], MAX(WCCapsuleMinimum[p], value)) : WCCapsuleDefault[p];
}
static void WCRefresh(void);

static void WCHideDecoration(WCGlassState *state, UIView *view) {
    if (![state.backgrounds objectForKey:view]) [state.backgrounds setObject:@(view.hidden) forKey:view];
    if (!view.hidden) view.hidden = YES;
}
@interface WCTabBarView : UIView
@property(nonatomic,readonly) NSInteger tabBarItemCount;
@property(nonatomic,readonly) NSUInteger selectedIndex;
@property(nonatomic,readonly) UIView *backgroundContentView;
@property(nonatomic,readonly) NSArray<UITabBarItem *> *items;
- (UIView *)itemViewAtIndex:(NSUInteger)index;
- (void)onItemViewTouchUpInside:(UIView *)item;
@end

// UIKit recreates its glass filter when the appearance or platter geometry changes.
static char WCGOpticsKey;
static void WCGApplyOptics(CALayer *layer, CGFloat face, CGFloat blur) {
    NSArray *filters = layer.filters;
    for (NSUInteger i=0; i<filters.count; i++) {
        id filter = filters[i];
        @try {
            if (![[filter valueForKey:@"name"] isEqual:@"glassBackground"]) continue;
            NSDictionary *previous = objc_getAssociatedObject(layer,&WCGOpticsKey);
            NSMutableDictionary *state = [NSMutableDictionary dictionary];
            id copy = nil;
            for (NSString *key in @[@"inputFaceOpacity",@"inputBlurRadius"]) {
                NSNumber *current = [filter valueForKey:key];
                if (![current isKindOfClass:NSNumber.class]) continue;
                NSArray *record = previous[key];
                NSNumber *original = record && fabs(current.doubleValue-[record[1] doubleValue]) < 0.0001 ? record[0] : current;
                NSNumber *target = @(original.doubleValue * ([key isEqual:@"inputFaceOpacity"] ? face : blur));
                state[key] = @[original,target];
                if (fabs(current.doubleValue-target.doubleValue) > 0.0001) {
                    if (!copy) copy = [filter copy];
                    [copy setValue:target forKey:key];
                }
            }
            if (copy) {
                NSMutableArray *updated = [filters mutableCopy];
                updated[i] = copy;
                [CATransaction begin];
                @try {
                    [CATransaction setDisableActions:YES];
                    layer.filters = updated;
                } @finally { [CATransaction commit]; }
            }
            objc_setAssociatedObject(layer,&WCGOpticsKey,state,OBJC_ASSOCIATION_COPY_NONATOMIC);
        } @catch (NSException *exception) { /* Leave unsupported UIKit filters intact. */ }
    }
    for (CALayer *child in layer.sublayers) WCGApplyOptics(child,face,blur);
}

static void WCGSetLensTiming(UIView *view, CGFloat duration) {
    if ([NSStringFromClass(view.class) isEqualToString:@"_UILiquidLensView"]) {
        CALayer *layer = view.layer;
        CGFloat speed = duration > 0 ? 0.4 / duration : 1000;
        if (fabs(layer.speed-speed) > 0.001) {
            CFTimeInterval now = CACurrentMediaTime();
            CFTimeInterval local = [layer convertTime:now fromLayer:nil];
            layer.beginTime = [layer.superlayer convertTime:now fromLayer:nil];
            layer.timeOffset = local;
            layer.speed = speed;
        }
        return;
    }
    for (UIView *child in view.subviews) WCGSetLensTiming(child,duration);
}

@interface UIView (WCGUIKitInsets)
- (void)setSafeAreaInsets:(UIEdgeInsets)insets;
@end

@interface WCGNativeTabBar : UITabBar
@property(nonatomic) BOOL updatingGlassInsets;
- (void)applyParameters;
@end
static UIEdgeInsets WCGBarInsets(UIEdgeInsets insets, UIWindow *window) {
    // During an interactive pop the host can report hundreds of points of bottom inset.
    if (window) insets.bottom = MIN(insets.bottom, window.safeAreaInsets.bottom);
    return insets;
}

@implementation WCGNativeTabBar
- (void)applyParameters {
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    WCGApplyOptics(self.layer,solid ? 1 : 1-WCValue(WCTransparency),solid ? 1 : WCValue(WCBlur));
    WCGSetLensTiming(self,WCValue(WCDuration));
}
- (void)layoutSubviews {
    WCTabBarView *host = (WCTabBarView *)self.superview;
    if (!self.updatingGlassInsets && self.window &&
        [host isKindOfClass:NSClassFromString(@"WCTabBarView")]) {
        self.updatingGlassInsets = YES;
        // UIKit's floating provider also uses the containing bar's safe area.
        for (UIView *view in @[host, self]) {
            UIEdgeInsets current = view.safeAreaInsets;
            UIEdgeInsets insets = WCGBarInsets(current, self.window);
            if (insets.bottom != current.bottom && [view respondsToSelector:@selector(setSafeAreaInsets:)]) {
                [view setSafeAreaInsets:insets];
            }
        }
        self.updatingGlassInsets = NO;
    }
    [super layoutSubviews];
    [self applyParameters];
}
@end

static UIColor *WCGHostTitleColor(UIView *view) {
    for (UIView *child in view.subviews) {
        if (child.class == UILabel.class) return ((UILabel *)child).textColor;
        if ([child isKindOfClass:NSClassFromString(@"MMTabBarItemView")]) return WCGHostTitleColor(child);
    }
    return nil;
}
static const CGFloat WCGMaxTabIconDimension = 26.0;
static const CGFloat WCGMaxLargeIconDimension = 34.0;
static UIImage *WCGNormalizeTabIcon(UIImage *image, CGFloat maxDimension, NSMapTable<UIImage *,UIImage *> *cache) {
    if (!image) return nil;
    CGSize size = image.size;
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0 || size.height <= 0) return nil;
    CGFloat maxSide = MAX(size.width, size.height);
    if (maxSide <= maxDimension + 0.5) return image;
    UIImage *cached = [cache objectForKey:image];
    if (cached) return cached;
    CGFloat scale = maxDimension / maxSide;
    CGSize target = CGSizeMake(round(size.width * scale * 2.0) / 2.0, round(size.height * scale * 2.0) / 2.0);
    target.width = MAX(0.5,target.width);
    target.height = MAX(0.5,target.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = image.scale > 0 ? image.scale : UIScreen.mainScreen.scale;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    UIImage *resized = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
    if (image.renderingMode != resized.renderingMode) {
        resized = [resized imageWithRenderingMode:image.renderingMode];
    }
    [cache setObject:resized forKey:image];
    return resized;
}

static char WCNativeBridgeKey;
@interface WCGSystemTabs : NSObject <UITabBarDelegate>
@property(nonatomic,weak) WCTabBarView *host;
@property(nonatomic,strong) WCGNativeTabBar *bar;
@property(nonatomic,strong) NSMapTable<UIView *,NSNumber *> *hidden;
@property(nonatomic,strong) NSMapTable<UIImage *,UIImage *> *scaledIcons;
@property(nonatomic,strong) NSMapTable<UIImage *,UIImage *> *scaledLargeIcons;
@property(nonatomic,strong) UIColor *background;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) UIEdgeInsets laidOutInsets;
@end
@implementation WCGSystemTabs
- (void)tabBar:(UITabBar *)tabBar didSelectItem:(UITabBarItem *)item {
    NSUInteger index = [tabBar.items indexOfObjectIdenticalTo:item];
    if (index >= self.host.items.count || index >= MAX(0,self.host.tabBarItemCount) ||
        !self.host.items[index].enabled) {
        [self.host setNeedsLayout];
        return;
    }
    UIView *button = [self.host itemViewAtIndex:index];
    if (button) [self.host onItemViewTouchUpInside:button];
    [self.host setNeedsLayout];
}
- (void)refresh {
    WCTabBarView *host = self.host;
    NSArray<UITabBarItem *> *items = host.items;
    if (!self.scaledIcons) self.scaledIcons = [NSMapTable weakToStrongObjectsMapTable];
    if (!self.scaledLargeIcons) self.scaledLargeIcons = [NSMapTable weakToStrongObjectsMapTable];
    BOOL hideTitles = [NSUserDefaults.standardUserDefaults boolForKey:WCHideLargeText];
    CGFloat maxIconDim = hideTitles ? WCGMaxLargeIconDimension : WCGMaxTabIconDimension;
    NSMapTable<UIImage *,UIImage *> *iconCache = hideTitles ? self.scaledLargeIcons : self.scaledIcons;
    if (host.selectedIndex < items.count) {
        UIColor *green = WCGHostTitleColor([host itemViewAtIndex:host.selectedIndex]);
        if (!green) green = [UIColor colorWithRed:7/255.0 green:193/255.0 blue:96/255.0 alpha:1];
        if (![self.bar.tintColor isEqual:green]) self.bar.tintColor = green;
    }
    [self.bar applyParameters];
    BOOL rebuild = self.bar.items.count != items.count;
    NSMutableArray *copies = rebuild ? [NSMutableArray array] : nil;
    for (NSUInteger i=0;i<items.count;i++) {
        UITabBarItem *source = items[i];
        UITabBarItem *item = rebuild ? [UITabBarItem new] : self.bar.items[i];
        NSString *targetTitle = hideTitles ? nil : source.title;
        UIImage *image = WCGNormalizeTabIcon(source.image, maxIconDim, iconCache);
        UIImage *selectedImage = WCGNormalizeTabIcon(source.selectedImage, maxIconDim, iconCache);
        if (item.title != targetTitle && ![item.title isEqualToString:targetTitle]) item.title = targetTitle;
        NSString *spokenTitle = source.accessibilityLabel ?: source.title;
        if (item.accessibilityLabel != spokenTitle && ![item.accessibilityLabel isEqualToString:spokenTitle])
            item.accessibilityLabel = spokenTitle;
        if (item.image != image) item.image = image;
        if (item.selectedImage != selectedImage) item.selectedImage = selectedImage;
        if (item.badgeValue != source.badgeValue && ![item.badgeValue isEqualToString:source.badgeValue]) item.badgeValue = source.badgeValue;
        if (item.enabled != source.enabled) item.enabled = source.enabled;
        [copies addObject:item];
    }
    if (rebuild) [self.bar setItems:copies animated:NO];
    if (host.selectedIndex < items.count && self.bar.selectedItem != self.bar.items[host.selectedIndex])
        self.bar.selectedItem = self.bar.items[host.selectedIndex];
    for (UIView *view in host.subviews) {
        if (view == self.bar) continue;
        if (view == host.backgroundContentView || [view isKindOfClass:NSClassFromString(@"MMMainTabBarItemView")] ||
            (view.class == UIView.class && view.frame.size.width == host.bounds.size.width && view.frame.size.height <= 1)) {
            if (![self.hidden objectForKey:view]) [self.hidden setObject:@(view.hidden) forKey:view];
            if (!view.hidden) view.hidden = YES;
        }
    }
    if (host.subviews.lastObject != self.bar) [host bringSubviewToFront:self.bar];
    WCGCapsuleState *capsule = objc_getAssociatedObject(host, &WCCapsuleStateKey);
    if (capsule.button.superview) [capsule.button.superview bringSubviewToFront:capsule.button];
}
@end

static CGRect WCGSystemBarFrame(CGRect hostBounds, UIEdgeInsets insets) {
    CGFloat maxHeight = 49 + MAX(0, insets.bottom);
    CGFloat height = MIN(CGRectGetHeight(hostBounds), maxHeight);
    return CGRectMake(0, CGRectGetHeight(hostBounds) - height, CGRectGetWidth(hostBounds), height);
}

static BOOL WCGSystemLayout(WCTabBarView *host, BOOL enabled) {
    WCGSystemTabs *bridge = objc_getAssociatedObject(host,&WCNativeBridgeKey);
    if (bridge.refreshing) return YES;
    if (!WCGUseNativeTabBarGlass()) return NO;
    BOOL ready = enabled && [host respondsToSelector:@selector(itemViewAtIndex:)] &&
                 [host respondsToSelector:@selector(onItemViewTouchUpInside:)] &&
                 host.items.count > 0 && host.items.count <= 5 &&
                 host.tabBarItemCount == (NSInteger)host.items.count &&
                 host.selectedIndex < host.items.count && !CGRectIsEmpty(host.bounds);
    if (!ready) {
        if (enabled) WCGCapsuleDetachVisualForHost((UIView *)host, (UIView *)host);
        else WCGCapsuleCleanupForHost((UIView *)host);
        if (bridge) {
            bridge.refreshing = YES;
            [bridge.bar removeFromSuperview];
            for (UIView *v in bridge.hidden) v.hidden = [bridge.hidden objectForKey:v].boolValue;
            host.backgroundColor = bridge.background;
            objc_setAssociatedObject(host,&WCNativeBridgeKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return YES;
    }
    WCBarSnapshotContext *snapshot = objc_getAssociatedObject(host,&WCBarSnapshotKey);
    if (!host.window && !snapshot) return YES;
    BOOL firstLayout = !bridge;
    UIEdgeInsets layoutInsets = snapshot ? snapshot.insets : WCGBarInsets(host.safeAreaInsets, host.window);
    CGRect targetFrame = WCGSystemBarFrame(host.bounds, layoutInsets);
    if (!bridge) {
        bridge = [WCGSystemTabs new];
        bridge.refreshing = YES;
        bridge.host = host;
        bridge.background = host.backgroundColor;
        bridge.hidden = [NSMapTable weakToStrongObjectsMapTable];
        bridge.bar = [[WCGNativeTabBar alloc] initWithFrame:targetFrame];
        bridge.bar.delegate = bridge;
        bridge.bar.backgroundColor = UIColor.clearColor;
        objc_setAssociatedObject(host,&WCNativeBridgeKey,bridge,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        host.backgroundColor = UIColor.clearColor;
    }
    bridge.refreshing = YES;
    BOOL geometryChanged = fabs(CGRectGetMinX(bridge.bar.frame) - CGRectGetMinX(targetFrame)) > 0.5 ||
                           fabs(CGRectGetMinY(bridge.bar.frame) - CGRectGetMinY(targetFrame)) > 0.5 ||
                           fabs(CGRectGetWidth(bridge.bar.frame) - CGRectGetWidth(targetFrame)) > 0.5 ||
                           fabs(CGRectGetHeight(bridge.bar.frame) - CGRectGetHeight(targetFrame)) > 0.5 ||
                           fabs(bridge.laidOutInsets.bottom - layoutInsets.bottom) > 0.5;
    if (firstLayout || geometryChanged || bridge.bar.items.count != host.items.count) {
        WCGCapsuleState *existingCapsule = objc_getAssociatedObject(host, &WCCapsuleStateKey);
        [UIView performWithoutAnimation:^{
            bridge.bar.frame = targetFrame;
            if (firstLayout) {
                if (existingCapsule.collapsed && !existingCapsule.visualSuppressed) {
                    bridge.bar.transform = CGAffineTransformMakeTranslation(-MAX(0, CGRectGetWidth(targetFrame) - 70), 0);
                    bridge.bar.alpha = 0;
                    bridge.bar.userInteractionEnabled = NO;
                }
                [host addSubview:bridge.bar];
            }
            [bridge refresh];
            if (firstLayout || bridge.bar.items.count != host.items.count) {
                [bridge.bar setNeedsLayout];
                [bridge.bar layoutIfNeeded];
            }
        }];
        bridge.laidOutInsets = layoutInsets;
    } else {
        [bridge refresh];
    }
    bridge.refreshing = NO;
    return YES;
}

static BOOL WCGIsBadgeLikeView(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    return [name rangeOfString:@"Badge" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [name rangeOfString:@"RedDot" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [name rangeOfString:@"Unread" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void WCGInspectFallback(UIView *root, UIView *current, UIView *skipBadge, NSString *expectedTitle,
                               UILabel *__strong *titleLabel, UIView *__strong *iconView, CGRect *iconRect, UIView *__strong *badgeView) {
    CGFloat rootMidX = CGRectGetMidX(root.bounds);
    for (UIView *child in current.subviews) {
        if (child == skipBadge || WCGIsBadgeLikeView(child)) {
            if (!*badgeView && !child.hidden && child.alpha >= 0.01 && !CGRectIsEmpty(child.frame)) *badgeView = child;
            continue;
        }
        if (child.hidden || child.alpha < 0.01 || CGRectIsEmpty(child.frame)) continue;
        CGRect rect = [root convertRect:child.frame fromView:current];
        if ([child isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)child;
            if (!*titleLabel && expectedTitle.length > 0 && [label.text isEqualToString:expectedTitle]) {
                *titleLabel = label;
            }
            continue;
        }
        if ([child isKindOfClass:UIImageView.class]) {
            UIImageView *imgView = (UIImageView *)child;
            CGFloat w = CGRectGetWidth(rect), h = CGRectGetHeight(rect);
            BOOL centered = fabs(CGRectGetMidX(rect) - rootMidX) <= 8.0;
            if (centered && imgView.image && w >= 16 && h >= 16 && w <= CGRectGetWidth(root.bounds) * 0.85 &&
                fabs(w - h) <= MAX(w, h) * 0.45) {
                if (CGRectIsEmpty(*iconRect) || w * h > CGRectGetWidth(*iconRect) * CGRectGetHeight(*iconRect)) {
                    *iconView = child;
                    *iconRect = rect;
                }
            }
            continue;
        }
        WCGInspectFallback(root, child, skipBadge, expectedTitle, titleLabel, iconView, iconRect, badgeView);
    }
}

static void WCGInspectItemContent(UIView *root, NSString *expectedTitle,
                                  UILabel *__strong *titleLabel, UIView *__strong *iconView, CGRect *iconRect, UIView *__strong *badgeOut) {
    UIView *inner = root;
    SEL itemViewSel = NSSelectorFromString(@"itemView");
    if ([root respondsToSelector:itemViewSel]) {
        id candidate = ((id (*)(id, SEL))objc_msgSend)(root, itemViewSel);
        if ([candidate isKindOfClass:UIView.class]) inner = candidate;
    }
    UIView *badgeView = nil;
    SEL badgeSel = NSSelectorFromString(@"badgeView");
    if ([inner respondsToSelector:badgeSel]) {
        id candidate = ((id (*)(id, SEL))objc_msgSend)(inner, badgeSel);
        if ([candidate isKindOfClass:UIView.class]) badgeView = candidate;
    }
    if (badgeView && !badgeView.hidden && badgeView.alpha >= 0.01 && !CGRectIsEmpty(badgeView.frame)) {
        *badgeOut = badgeView;
    }
    SEL textLabelSel = NSSelectorFromString(@"textLabel");
    if ([inner respondsToSelector:textLabelSel]) {
        id candidate = ((id (*)(id, SEL))objc_msgSend)(inner, textLabelSel);
        if ([candidate isKindOfClass:UILabel.class]) {
            *titleLabel = (UILabel *)candidate;
        }
    }
    for (NSString *selName in @[@"customIconView", @"imageView"]) {
        SEL iconSel = NSSelectorFromString(selName);
        if (![inner respondsToSelector:iconSel]) continue;
        id candidate = ((id (*)(id, SEL))objc_msgSend)(inner, iconSel);
        if (![candidate isKindOfClass:UIView.class]) continue;
        UIView *candidateView = (UIView *)candidate;
        if (candidateView == badgeView || candidateView.hidden || candidateView.alpha < 0.01 || CGRectIsEmpty(candidateView.frame) || !candidateView.superview) continue;
        if ([candidateView isKindOfClass:UIImageView.class] && !((UIImageView *)candidateView).image) continue;
        *iconView = candidateView;
        *iconRect = [root convertRect:candidateView.frame fromView:candidateView.superview];
        break;
    }
    if (!*titleLabel || CGRectIsEmpty(*iconRect) || !*badgeOut) {
        WCGInspectFallback(root, inner, badgeView, expectedTitle, titleLabel, iconView, iconRect, badgeOut);
    }
}

static UIImage *WCGCapsuleImageFromIconView(UIView *iconView) {
    if (![iconView isKindOfClass:UIView.class] || iconView.hidden || iconView.alpha < 0.01 || CGRectIsEmpty(iconView.bounds)) return nil;
    if ([iconView isKindOfClass:UIImageView.class]) {
        UIImage *image = ((UIImageView *)iconView).image;
        if (image) return image;
    }
    id contents = iconView.layer.contents;
    if ([contents isKindOfClass:UIImage.class]) return (UIImage *)contents;
    if (@available(iOS 10.0, *)) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:iconView.bounds];
        return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [iconView drawViewHierarchyInRect:iconView.bounds afterScreenUpdates:NO];
        }];
    }
    return nil;
}

static UIView *WCGCapsuleSelectedItemView(UIView *bar, NSUInteger selectedIndex) {
    UIView *custom = nil;
    if ([bar isKindOfClass:NSClassFromString(@"WCTabBarView")]) custom = bar;
    if (custom && [custom respondsToSelector:@selector(itemViewAtIndex:)]) {
        UIView *view = ((UIView * (*)(id, SEL, NSUInteger))objc_msgSend)(custom, NSSelectorFromString(@"itemViewAtIndex:"), selectedIndex);
        if ([view isKindOfClass:UIView.class]) return view;
    }
    NSString *itemClass = custom ? @"MMMainTabBarItemView" : @"MMTabBarItemView";
    NSMutableArray<UIView *> *items = [NSMutableArray array];
    for (UIView *view in bar.subviews) {
        if ([NSStringFromClass(view.class) isEqualToString:itemClass] && !view.hidden && view.alpha >= 0.01) [items addObject:view];
    }
    if (items.count > 1) {
        [items sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            return [@(CGRectGetMinX(a.frame)) compare:@(CGRectGetMinX(b.frame))];
        }];
    }
    return selectedIndex < items.count ? items[selectedIndex] : nil;
}

static void WCGFindCapsuleTargets(UIScrollView *scrollView, UIView *__strong *hostOut, UIView *__strong *barOut) {
    if (hostOut) *hostOut = nil;
    if (barOut) *barOut = nil;
    for (UIView *view = scrollView; view; view = view.superview) {
        if ([view isKindOfClass:NSClassFromString(@"WCTabBarView")]) {
            WCGSystemTabs *bridge = objc_getAssociatedObject(view, &WCNativeBridgeKey);
            if (hostOut) *hostOut = view;
            if (barOut) *barOut = bridge.bar ?: view;
            return;
        }
        if ([view isKindOfClass:NSClassFromString(@"MMTabBar")] || [view isKindOfClass:UITabBar.class]) {
            if (hostOut) *hostOut = view;
            if (barOut) *barOut = view;
            return;
        }
    }
    UIWindow *window = scrollView.window;
    if (!window || !WCBars) return;
    UIView *best = nil;
    for (UIView *candidate in WCBars.allObjects) {
        if (candidate.window != window || !candidate.superview) continue;
        UIView *bar = candidate;
        if ([candidate isKindOfClass:NSClassFromString(@"WCTabBarView")]) {
            WCGSystemTabs *bridge = objc_getAssociatedObject(candidate, &WCNativeBridgeKey);
            if (!bridge.bar) continue;
            bar = bridge.bar;
        }
        if (!best || CGRectGetWidth(bar.bounds) > CGRectGetWidth(best.bounds)) best = candidate;
    }
    if (!best) return;
    if (hostOut) *hostOut = best;
    if ([best isKindOfClass:NSClassFromString(@"WCTabBarView")]) {
        WCGSystemTabs *bridge = objc_getAssociatedObject(best, &WCNativeBridgeKey);
        if (barOut) *barOut = bridge.bar ?: best;
    } else if (barOut) {
        *barOut = best;
    }
}

static void WCGSetCapsuleCollapsed(WCGCapsuleState *state, BOOL collapsed) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGSetCapsuleCollapsed(state, collapsed); });
        return;
    }
    if (!state || !state.bar || !state.button) return;
    if (state.visualSuppressed) return;
    UIView *bar = state.bar;
    UIButton *button = state.button;
    if (state.collapsed == collapsed) {
        if (collapsed && button.superview) [button.superview bringSubviewToFront:button];
        return;
    }
    state.collapsed = collapsed;
    NSTimeInterval duration = UIAccessibilityIsReduceMotionEnabled() ? 0 : WCCapsuleValue(WCCapsuleAnimation);
    [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        if (collapsed) {
            bar.transform = CGAffineTransformMakeTranslation(-MAX(0, CGRectGetWidth(bar.bounds) - 70), 0);
            bar.alpha = 0;
            bar.userInteractionEnabled = NO;
            button.hidden = NO;
            button.alpha = 1;
            button.transform = CGAffineTransformIdentity;
        } else {
            bar.transform = CGAffineTransformIdentity;
            bar.alpha = 1;
            bar.userInteractionEnabled = YES;
            button.alpha = 0;
            button.transform = CGAffineTransformMakeScale(0.7, 0.7);
        }
    } completion:^(BOOL finished) {
        if (state.collapsed != collapsed || !state.button) return;
        if (collapsed) {
            button.hidden = NO;
            button.alpha = 1;
            button.transform = CGAffineTransformIdentity;
            if (button.superview) [button.superview bringSubviewToFront:button];
        } else {
            button.hidden = YES;
            button.alpha = 0;
            button.transform = CGAffineTransformIdentity;
            if (button.superview) [button.superview bringSubviewToFront:button];
        }
    }];
}

static void WCGCapsuleCleanupForHost(UIView *host) {
    if (![NSThread isMainThread] || !host) return;
    WCGCapsuleState *state = objc_getAssociatedObject(host, &WCCapsuleStateKey);
    if (!state) return;
    UIView *bar = state.bar;
    [UIView performWithoutAnimation:^{
        bar.transform = CGAffineTransformIdentity;
        bar.alpha = 1;
        bar.userInteractionEnabled = YES;
        state.button.hidden = YES;
        [state.button removeFromSuperview];
    }];
    state.button.transform = CGAffineTransformIdentity;
    objc_setAssociatedObject(host, &WCCapsuleStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void WCGCapsuleDetachVisualForHost(UIView *host, UIView *bar) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGCapsuleDetachVisualForHost(host, bar); });
        return;
    }
    WCGCapsuleState *state = objc_getAssociatedObject(host, &WCCapsuleStateKey);
    if (!state) {
        if (bar == host) state = objc_getAssociatedObject(bar, &WCCapsuleStateKey);
    }
    if (!state) return;
    state.visualSuppressed = YES;
    [UIView performWithoutAnimation:^{
        state.button.hidden = YES;
        state.button.alpha = 0;
        state.button.transform = CGAffineTransformIdentity;
        [state.button removeFromSuperview];
    }];
}

static UIViewController *WCGWindowTopViewController(UIWindow *window) {
    UIViewController *top = window.rootViewController;
    while (top) {
        if (top.presentedViewController) {
            top = top.presentedViewController;
            continue;
        }
        if ([top isKindOfClass:UINavigationController.class]) {
            UIViewController *visible = ((UINavigationController *)top).visibleViewController;
            if (visible && visible != top) {
                top = visible;
                continue;
            }
        } else if ([top isKindOfClass:UITabBarController.class]) {
            UIViewController *selected = ((UITabBarController *)top).selectedViewController;
            if (selected && selected != top) {
                top = selected;
                continue;
            }
        }
        break;
    }
    return top;
}

static BOOL WCGHostCanShowCapsule(UIView *host) {
    if (!host || !host.window) return NO;

    UIViewController *top = WCGWindowTopViewController(host.window);
    if (!top) return YES;

    // Presented pages (chat详情页 / 网页 / 半屏弹窗) should hide the capsule.
    UIViewController *presented = top;
    while (presented) {
        if (presented.presentingViewController) return NO;
        presented = presented.presentedViewController;
    }

    // Pushed pages (聊天页 / 联系人详情 / 设置二级页) should hide the capsule.
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1) return NO;

    // Root tabs: 主页 / 通讯录 / 发现 / 我.
    // The custom tabBar host may not live inside the top VC's view, so allow it.
    return YES;
}

static void WCGMarkCapsuleInteraction(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGMarkCapsuleInteraction(); });
        return;
    }
    WCLastCapsuleInteraction = [NSDate date];
}

static void WCGPlayTabTapFeedback(void) {
    if (![NSThread isMainThread]) return;
    if (!WCTabBarGlassCapsuleEnabled()) return;
    if (!WCTabBarGlassCapsuleHapticEnabled()) return;
    CGFloat strength = WCCapsuleValue(WCCapsuleHapticStrength);
    if (strength <= 0) return;
    UIImpactFeedbackStyle style = UIImpactFeedbackStyleLight;
    if (@available(iOS 13.0, *)) {
        if (strength >= 0.8) {
            style = UIImpactFeedbackStyleRigid;
        } else if (strength >= 0.6) {
            style = UIImpactFeedbackStyleHeavy;
        } else if (strength >= 0.4) {
            style = UIImpactFeedbackStyleMedium;
        }
    }
    if (WCTapFeedbackStyle != style || !WCTapFeedbackGenerator) {
        WCTapFeedbackGenerator = nil;
        if (@available(iOS 13.0, *)) {
            WCTapFeedbackGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
        } else {
            WCTapFeedbackGenerator = [UIImpactFeedbackGenerator new];
        }
        WCTapFeedbackStyle = style;
    }
    UIImpactFeedbackGenerator *generator = WCTapFeedbackGenerator;
    if ([generator respondsToSelector:@selector(prepare)]) [generator prepare];
    if ([generator respondsToSelector:@selector(impactOccurredWithIntensity:)]) {
        [generator impactOccurredWithIntensity:strength];
    } else if ([generator respondsToSelector:@selector(impactOccurred)]) {
        [generator impactOccurred];
    }
}

static void WCGTriggerTabTapFeedbackOnceOnMain(void) {
    NSDate *now = [NSDate date];
    if (WCLastTabTapFeedbackDate && [now timeIntervalSinceDate:WCLastTabTapFeedbackDate] < 0.12) return;
    WCLastTabTapFeedbackDate = now;
    WCGPlayTabTapFeedback();
}

static void WCGTriggerTabTapFeedbackOnce(void) {
    if (!WCGUserTouchInProgress) return;

    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (WCGUserTouchInProgress) WCGTriggerTabTapFeedbackOnceOnMain();
        });
        return;
    }

    WCGTriggerTabTapFeedbackOnceOnMain();
}

static void WCGCapsuleSyncForHost(UIView *host, UIView *bar) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGCapsuleSyncForHost(host, bar); });
        return;
    }
    BOOL enabled = WCTabBarGlassEnabled() && [NSUserDefaults.standardUserDefaults boolForKey:WCCapsule];
    if (!enabled) {
        WCGCapsuleCleanupForHost(host);
        if (host != bar) WCGCapsuleCleanupForHost(bar);
        return;
    }
    if (!host || !bar) return;
    if (!bar.window || !WCGHostCanShowCapsule(host)) {
        WCGCapsuleDetachVisualForHost(host, bar);
        return;
    }
    UIView *container = host;
    if (![host isKindOfClass:NSClassFromString(@"WCTabBarView")]) container = bar.superview ?: bar;
    if (!container) return;

    WCGCapsuleState *state = objc_getAssociatedObject(host, &WCCapsuleStateKey);
    BOOL preservedCollapsed = NO;
    if (state && state.bar != bar) {
        preservedCollapsed = state.collapsed;
        WCGCapsuleCleanupForHost(host);
        state = nil;
    }
    if (!state) {
        state = [WCGCapsuleState new];
        state.collapsed = preservedCollapsed;
        state.host = host;
        state.bar = bar;
        state.container = container;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(0, 0, WCGCapsuleSize, WCGCapsuleSize);
        button.layer.cornerRadius = WCGCapsuleSize / 2;
        button.layer.masksToBounds = NO;
        button.layer.shadowColor = UIColor.blackColor.CGColor;
        button.layer.shadowOpacity = 0.18;
        button.layer.shadowRadius = 3;
        button.layer.shadowOffset = CGSizeMake(0, 1);
        button.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:button.bounds
                                                             cornerRadius:button.layer.cornerRadius].CGPath;
        button.accessibilityLabel = @"展开底部导航栏";
        [button addTarget:state action:@selector(restoreTapped) forControlEvents:UIControlEventTouchUpInside];
        state.button = button;
        objc_setAssociatedObject(host, &WCCapsuleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.container = container;
    state.visualSuppressed = NO;
    UIButton *button = state.button;
    if (button.superview != container) [container addSubview:button];

    CGRect barRect = [container convertRect:bar.bounds fromView:bar];
    UIEdgeInsets insets = container.safeAreaInsets;
    CGFloat x = CGRectGetMinX(barRect) + 12 + insets.left;
    CGFloat y = CGRectGetMaxY(barRect) - WCGCapsuleSize - 8;
    if (!CGRectIsEmpty(container.bounds)) y = MIN(y, CGRectGetHeight(container.bounds) - WCGCapsuleSize - insets.bottom);
    y = MAX(insets.top + 4, y);
    button.frame = CGRectMake(x, y, WCGCapsuleSize, WCGCapsuleSize);
    button.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:button.bounds
                                                         cornerRadius:button.layer.cornerRadius].CGPath;
    BOOL dark = container.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    button.backgroundColor = [UIColor colorWithWhite:dark ? 0.12 : 1.0 alpha:0.88];
    button.tintColor = [UIColor colorWithRed:7/255.0 green:193/255.0 blue:96/255.0 alpha:1];

    UIImage *icon = nil;
    WCGSystemTabs *bridge = objc_getAssociatedObject(host, &WCNativeBridgeKey);
    if (bridge.bar == bar && [bar isKindOfClass:UITabBar.class]) {
        UITabBar *tabBar = (UITabBar *)bar;
        UITabBarItem *item = tabBar.selectedItem ?: tabBar.items.firstObject;
        icon = item.selectedImage ?: item.image;
    } else {
        NSUInteger selected = NSNotFound;
        if ([host isKindOfClass:NSClassFromString(@"WCTabBarView")] && [host respondsToSelector:@selector(selectedIndex)]) {
            selected = ((NSUInteger (*)(id, SEL))objc_msgSend)(host, NSSelectorFromString(@"selectedIndex"));
        } else if ([bar isKindOfClass:UITabBar.class]) {
            selected = [((UITabBar *)bar).items indexOfObjectIdenticalTo:((UITabBar *)bar).selectedItem];
        }
        UIView *itemView = selected != NSNotFound ? WCGCapsuleSelectedItemView(bar, selected) : nil;
        UILabel *titleLabel = nil;
        UIView *iconView = nil;
        CGRect iconRect = CGRectNull;
        UIView *badge = nil;
        if (itemView) WCGInspectItemContent(itemView, nil, &titleLabel, &iconView, &iconRect, &badge);
        icon = WCGCapsuleImageFromIconView(iconView);
        if (!icon && [bar isKindOfClass:UITabBar.class]) {
            UITabBarItem *item = ((UITabBar *)bar).selectedItem ?: ((UITabBar *)bar).items.firstObject;
            icon = item.selectedImage ?: item.image;
        }
    }
    if (!icon) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
        icon = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [button.tintColor setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6, 6, 12, 12)] fill];
        }];
    }
    [button setImage:icon forState:UIControlStateNormal];
    button.imageEdgeInsets = UIEdgeInsetsMake(9, 9, 9, 9);

    if (state.collapsed) {
        button.hidden = NO;
        button.alpha = 1;
        button.transform = CGAffineTransformIdentity;
        [UIView performWithoutAnimation:^{
            bar.transform = CGAffineTransformMakeTranslation(-MAX(0, CGRectGetWidth(bar.bounds) - 70), 0);
            bar.alpha = 0;
            bar.userInteractionEnabled = NO;
        }];
    } else {
        button.hidden = YES;
        button.alpha = 0;
        button.transform = CGAffineTransformIdentity;
        [UIView performWithoutAnimation:^{
            bar.transform = CGAffineTransformIdentity;
            bar.alpha = 1;
            bar.userInteractionEnabled = YES;
        }];
    }
    [container bringSubviewToFront:button];
}

static void WCGCapsuleSyncForAllBars(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGCapsuleSyncForAllBars(); });
        return;
    }
    if (!WCBars) return;
    for (UIView *candidate in WCBars.allObjects) {
        WCTabBarView *custom = [candidate isKindOfClass:NSClassFromString(@"WCTabBarView")] ? (WCTabBarView *)candidate : nil;
        if (custom) {
            WCGSystemTabs *bridge = objc_getAssociatedObject(custom, &WCNativeBridgeKey);
            WCGCapsuleSyncForHost((UIView *)custom, bridge.bar ?: (UIView *)custom);
        } else {
            WCGCapsuleSyncForHost(candidate, candidate);
        }
    }
}

static void WCGHandleCapsuleScrollView(UIScrollView *scrollView) {
    if (![NSThread isMainThread] || ![scrollView isKindOfClass:UIScrollView.class] || !scrollView.window) return;
    if (!WCTabBarGlassEnabled() || ![NSUserDefaults.standardUserDefaults boolForKey:WCCapsule]) return;
    WCGMarkCapsuleInteraction();
    if (!scrollView.tracking && !scrollView.decelerating) return;
    if (CGRectGetHeight(scrollView.bounds) < 160) return;

    NSValue *lastValue = objc_getAssociatedObject(scrollView, &WCCapsuleScrollKey);
    CGPoint last = lastValue ? lastValue.CGPointValue : scrollView.contentOffset;
    objc_setAssociatedObject(scrollView, &WCCapsuleScrollKey, [NSValue valueWithCGPoint:scrollView.contentOffset], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!lastValue) return;

    CGFloat dy = scrollView.contentOffset.y - last.y;
    CGFloat dx = scrollView.contentOffset.x - last.x;
    if (fabs(dx) > fabs(dy) * 1.2) return;

    UIView *host = nil;
    UIView *bar = nil;
    WCGFindCapsuleTargets(scrollView, &host, &bar);
    if (!host || !bar) return;
    if (!WCGHostCanShowCapsule(host)) {
        WCGCapsuleDetachVisualForHost(host, bar);
        return;
    }
    WCGCapsuleSyncForHost(host, bar);
    WCGCapsuleState *state = objc_getAssociatedObject(host, &WCCapsuleStateKey);
    if (!state) return;
    CGFloat threshold = WCCapsuleValue(WCCapsuleSensitivity);
    BOOL collapse = dy > 2.5 && scrollView.contentOffset.y > last.y + threshold;
    BOOL restore = dy < -2.5 && (last.y - scrollView.contentOffset.y > threshold || scrollView.contentOffset.y <= 20);
    if (collapse) WCGSetCapsuleCollapsed(state, YES);
    else if (restore) WCGSetCapsuleCollapsed(state, NO);
}

static void WCLayout(UIView *bar);

@implementation WCGlassState (WCGDrag)
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer != self.pan) return YES;
    UIView *bar = self.bar;
    if (!bar || self.plate.superview != bar || self.selection.hidden || self.itemCount < 2) return NO;
    CGPoint loc = [gestureRecognizer locationInView:bar];
    if (!CGRectContainsPoint(CGRectInset(self.plate.frame, -8, -8), loc)) return NO;
    CGPoint vel = [self.pan velocityInView:bar];
    return fabs(vel.x) >= fabs(vel.y) * 0.45;
}

- (NSUInteger)wcg_indexForCenterX:(CGFloat)centerX {
    NSUInteger count = self.itemCount;
    if (count <= 1 || self.slotStep <= 0) return 0;
    CGFloat raw = (centerX - (3.0 + self.slotWidth * 0.5)) / self.slotStep;
    NSInteger physical = (NSInteger)llround(raw);
    if (physical < 0) physical = 0;
    if ((NSUInteger)physical >= count) physical = (NSInteger)(count - 1);
    BOOL rtl = self.bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    return rtl ? (count - 1 - (NSUInteger)physical) : (NSUInteger)physical;
}

- (CGFloat)wcg_centerXForIndex:(NSUInteger)index {
    NSUInteger count = self.itemCount;
    BOOL rtl = self.bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSUInteger physical = rtl ? (count - 1 - index) : index;
    return 3.0 + physical * self.slotStep + self.slotWidth * 0.5;
}

- (void)wcg_selectTabAtIndex:(NSUInteger)index {
    UIView *bar = self.bar;
    if (!bar || index >= self.itemCount) return;
    if ([bar isKindOfClass:NSClassFromString(@"WCTabBarView")]) {
        WCTabBarView *custom = (WCTabBarView *)bar;
        if (index >= custom.items.count || index >= MAX(0,custom.tabBarItemCount) || !custom.items[index].enabled) return;
        if (custom.selectedIndex != index &&
            [custom respondsToSelector:@selector(itemViewAtIndex:)] &&
            [custom respondsToSelector:@selector(onItemViewTouchUpInside:)]) {
            UIView *btn = [custom itemViewAtIndex:index];
            if (btn) [custom onItemViewTouchUpInside:btn];
        }
    } else if ([bar isKindOfClass:UITabBar.class]) {
        UITabBar *system = (UITabBar *)bar;
        if (index >= system.items.count || !system.items[index].enabled) return;
        UITabBarController *tbc = nil;
        if ([system.delegate isKindOfClass:UITabBarController.class]) {
            tbc = (UITabBarController *)system.delegate;
        } else {
            for (UIResponder *r = system.nextResponder; r; r = r.nextResponder) {
                if ([r isKindOfClass:UITabBarController.class]) {
                    tbc = (UITabBarController *)r;
                    break;
                }
            }
        }
        if (tbc) {
            if (index < tbc.viewControllers.count && tbc.selectedIndex != index) {
                UIViewController *vc = tbc.viewControllers[index];
                BOOL allow = YES;
                if ([tbc.delegate respondsToSelector:@selector(tabBarController:shouldSelectViewController:)]) {
                    allow = [tbc.delegate tabBarController:tbc shouldSelectViewController:vc];
                }
                if (allow && index < tbc.viewControllers.count && tbc.viewControllers[index] == vc) {
                    tbc.selectedIndex = index;
                    if ([tbc.delegate respondsToSelector:@selector(tabBarController:didSelectViewController:)]) {
                        [tbc.delegate tabBarController:tbc didSelectViewController:vc];
                    }
                }
            }
        } else if (index < system.items.count) {
            UITabBarItem *target = system.items[index];
            if (system.selectedItem != target) {
                system.selectedItem = target;
                if ([system.delegate respondsToSelector:@selector(tabBar:didSelectItem:)]) {
                    [system.delegate tabBar:system didSelectItem:target];
                }
            }
        }
    }
}

- (void)wcg_handlePan:(UIPanGestureRecognizer *)pan {
    UIView *bar = self.bar;
    if (!bar || self.plate.superview != bar || self.itemCount < 2) {
        if (self.dragging || self.settling) {
            self.dragging = NO;
            self.settling = NO;
            [self.selection.layer removeAllAnimations];
            self.selection.transform = CGAffineTransformIdentity;
            self.selection.layer.borderWidth = 0;
            if (bar && self.plate.superview == bar) WCLayout(bar);
        }
        return;
    }
    BOOL dark = bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    CGFloat minX = 3.0 + self.slotWidth * 0.5;
    CGFloat maxX = MAX(minX, CGRectGetWidth(self.plate.bounds) - 3.0 - self.slotWidth * 0.5);
    CGFloat midY = CGRectGetMidY(self.plate.bounds);
    CGPoint loc = [pan locationInView:self.plate];

    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.settling = NO;
        CALayer *lens = self.selection.layer;
        CGFloat currentX = lens.presentationLayer ? lens.presentationLayer.position.x : self.selection.center.x;
        [lens removeAllAnimations];
        self.selection.center = CGPointMake(currentX, midY);
        BOOL touchedLens = fabs(loc.x - currentX) <= self.slotWidth * 0.65;
        self.dragOffsetX = touchedLens ? (currentX - loc.x) : 0;
        self.dragTargetIndex = [self wcg_indexForCenterX:currentX];
        if (!self.haptic) self.haptic = [UISelectionFeedbackGenerator new];
        [self.haptic prepare];
        CGFloat targetX = MAX(minX, MIN(maxX, loc.x + self.dragOffsetX));
        NSUInteger newIdx = [self wcg_indexForCenterX:targetX];
        if (newIdx != self.dragTargetIndex) {
            self.dragTargetIndex = newIdx;
            [self.haptic selectionChanged];
        }
        [UIView animateWithDuration:reduceMotion ? 0.1 : 0.22 delay:0 usingSpringWithDamping:0.74 initialSpringVelocity:0.6 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
            self.selection.center = CGPointMake(targetX, midY);
            if (!reduceMotion) self.selection.transform = CGAffineTransformMakeScale(1.06, 1.08);
            self.selection.backgroundColor = dark ? [UIColor colorWithWhite:1 alpha:0.16] : [UIColor colorWithWhite:0 alpha:0.09];
            self.selection.layer.borderWidth = 0.75;
            self.selection.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? 0.28 : 0.75].CGColor;
        } completion:nil];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        if (!self.dragging) return;
        CGFloat rawX = loc.x + self.dragOffsetX;
        CGFloat x = rawX;
        if (rawX < minX) x = minX + (rawX - minX) * 0.18;
        else if (rawX > maxX) x = maxX + (rawX - maxX) * 0.18;
        self.selection.center = CGPointMake(x, midY);
        NSUInteger hoverIdx = [self wcg_indexForCenterX:MAX(minX, MIN(maxX, rawX))];
        if (hoverIdx != self.dragTargetIndex) {
            self.dragTargetIndex = hoverIdx;
            [self.haptic selectionChanged];
        }
    } else {
        if (!self.dragging) return;
        self.dragging = NO;
        NSUInteger finalIndex = self.dragTargetIndex;
        if (pan.state == UIGestureRecognizerStateEnded) {
            CGFloat velX = [pan velocityInView:self.plate].x;
            CGFloat projectedX = self.selection.center.x + velX * 0.04;
            finalIndex = [self wcg_indexForCenterX:MAX(minX, MIN(maxX, projectedX))];
        } else {
            finalIndex = self.displayedIndex < self.itemCount ? self.displayedIndex : self.dragTargetIndex;
        }
        self.settling = YES;
        if (pan.state == UIGestureRecognizerStateEnded) [self wcg_selectTabAtIndex:finalIndex];
        if ([bar isKindOfClass:UITabBar.class]) {
            UITabBar *system = (UITabBar *)bar;
            finalIndex = [system.items indexOfObjectIdenticalTo:system.selectedItem];
        } else if ([bar respondsToSelector:@selector(selectedIndex)]) {
            finalIndex = ((WCTabBarView *)bar).selectedIndex;
        }
        self.displayedIndex = finalIndex;
        CGFloat finalX = finalIndex < self.itemCount ? [self wcg_centerXForIndex:finalIndex] : self.selection.center.x;
        [UIView animateWithDuration:reduceMotion ? 0.12 : 0.34 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
            self.selection.transform = CGAffineTransformIdentity;
            self.selection.center = CGPointMake(finalX, midY);
            self.selection.backgroundColor = [UIColor colorWithWhite:0 alpha:dark ? 0.4 : 15.0/255.0];
            self.selection.layer.borderWidth = 0;
            self.selection.layer.borderColor = nil;
        } completion:^(BOOL finished) {
            self.settling = NO;
            if (!self.dragging && self.bar) WCLayout(self.bar);
        }];
    }
}
@end

static void WCLayout(UIView *bar) {
    WCTabBarView *custom = [bar isKindOfClass:NSClassFromString(@"WCTabBarView")] ? (WCTabBarView *)bar : nil;
    UITabBar *system = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    WCBarSnapshotContext *snapshot = objc_getAssociatedObject(bar,&WCBarSnapshotKey);
    WCGlassState *state = objc_getAssociatedObject(bar, &WCStateKey);
    if (state.updating) return;
    BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:WCEnabled];
    if (custom && (![custom respondsToSelector:@selector(items)] ||
                   ![custom respondsToSelector:@selector(tabBarItemCount)] ||
                   ![custom respondsToSelector:@selector(selectedIndex)] ||
                   ![custom respondsToSelector:@selector(backgroundContentView)])) enabled = NO;
    if (custom && WCGSystemLayout(custom,enabled)) {
        WCGSystemTabs *bridge = objc_getAssociatedObject(custom, &WCNativeBridgeKey);
        WCGCapsuleSyncForHost((UIView *)custom, bridge.bar ?: (UIView *)custom);
        return;
    }
    if (!enabled) {
        if (!state) return;
        state.updating = YES;
        system.standardAppearance = state.appearance;
        if (@available(iOS 15.0,*)) system.scrollEdgeAppearance = state.scrollAppearance;
        bar.backgroundColor = state.background;
        for (UIView *view in state.backgrounds) view.hidden = [state.backgrounds objectForKey:view].boolValue;
        for (UIView *icon in state.iconTransforms) icon.transform = [state.iconTransforms objectForKey:icon].CGAffineTransformValue;
        for (UIView *badge in state.badgeCenters) badge.center = [state.badgeCenters objectForKey:badge].CGPointValue;
        for (UILabel *label in state.labelFonts) label.font = [state.labelFonts objectForKey:label];
        for (UILabel *label in state.labelFrames) label.frame = [state.labelFrames objectForKey:label].CGRectValue;
        for (UILabel *label in state.labelHidden) label.hidden = [state.labelHidden objectForKey:label].boolValue;
        for (UIView *view in state.itemTransforms) {
            view.layer.sublayerTransform = [state.itemTransforms objectForKey:view].CATransform3DValue;
            [view setNeedsLayout];
        }
        WCStopBlurAnimator(state.blurAnimator);
        if (state.pan) [bar removeGestureRecognizer:state.pan];
        [state.wash removeFromSuperlayer];
        [state.plate removeFromSuperview];
        WCGCapsuleCleanupForHost(bar);
        objc_setAssociatedObject(bar,&WCStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!bar.window && !snapshot) return;
    if (!state) {
        state = [WCGlassState new];
        state.bar = bar;
        state.updating = YES;
        state.displayedIndex = NSNotFound;
        state.appearance = [system.standardAppearance copy];
        if (@available(iOS 15.0,*)) state.scrollAppearance = [system.scrollEdgeAppearance copy];
        state.background = bar.backgroundColor;
        state.backgrounds = [NSMapTable weakToStrongObjectsMapTable];
        state.itemTransforms = [NSMapTable weakToStrongObjectsMapTable];
        state.iconTransforms = [NSMapTable weakToStrongObjectsMapTable];
        state.badgeCenters = [NSMapTable weakToStrongObjectsMapTable];
        state.labelFonts = [NSMapTable weakToStrongObjectsMapTable];
        state.labelFrames = [NSMapTable weakToStrongObjectsMapTable];
        state.labelHidden = [NSMapTable weakToStrongObjectsMapTable];
        state.plate = [UIView new];
        state.plate.userInteractionEnabled = NO;
        state.plate.accessibilityElementsHidden = YES;
        // The native tab-bar bridge handles supported iOS 26 hosts. Stand-alone
        // plates use an adjustable blur, including MMTabBar on newer systems.
        state.wash = [CAGradientLayer layer];
        [bar.layer insertSublayer:state.wash atIndex:0];
        UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:nil];
        state.blur = blurView;
        state.baseFill = [UIView new];
        [state.plate addSubview:blurView];
        [state.plate addSubview:state.baseFill];
        state.rim = WCArtwork(WCRimStart,WCRimEnd,32);
        state.rim.hidden = !WCTabBarGlassRimEnabled();
        [state.plate addSubview:state.rim];
        state.selection = [UIView new];
        [state.plate addSubview:state.selection];
        if (!snapshot) {
            state.pan = [[UIPanGestureRecognizer alloc] initWithTarget:state action:@selector(wcg_handlePan:)];
            state.pan.maximumNumberOfTouches = 1;
            state.pan.cancelsTouchesInView = YES;
            state.pan.delegate = state;
            [bar addGestureRecognizer:state.pan];
        }
        objc_setAssociatedObject(bar,&WCStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UITabBarAppearance *clear = [system.standardAppearance copy];
        [clear configureWithTransparentBackground];
        system.standardAppearance = clear;
        if (@available(iOS 15.0,*)) system.scrollEdgeAppearance = clear;
        bar.backgroundColor = UIColor.clearColor;
    }
    state.updating = YES;
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    CGFloat opacity = solid ? 1 : 1-WCValue(WCTransparency);
    CGFloat fraction = WCValue(WCBlur)*opacity;
    WCUpdateBlur(state,fraction);
    [UIView performWithoutAnimation:^{
        BOOL hideTitles = [NSUserDefaults.standardUserDefaults boolForKey:WCHideLargeText];
        if (!hideTitles && state.labelHidden.count) {
            for (UILabel *label in state.labelHidden) label.hidden = [state.labelHidden objectForKey:label].boolValue;
            [state.labelHidden removeAllObjects];
        }
        CGFloat barWidth = CGRectGetWidth(bar.bounds);
        CGFloat barHeight = CGRectGetHeight(bar.bounds);
        CGFloat safeBottom = snapshot ? snapshot.insets.bottom : WCGBarInsets(bar.safeAreaInsets,bar.window).bottom;
        CGFloat height = MIN(60, barHeight);
        CGFloat y = safeBottom > 0 ? barHeight - MAX(0, safeBottom - 10) - height : barHeight - height;
        CGFloat inset = 21;
        CGRect frame = CGRectMake(CGRectGetMinX(bar.bounds)+inset, CGRectGetMinY(bar.bounds)+y, MAX(0,barWidth-2*inset),height);
        NSUInteger count = snapshot ? snapshot.itemCount : (custom ? MAX(0,custom.tabBarItemCount) : system.items.count);
        NSString *itemClass = custom ? @"MMMainTabBarItemView" : @"MMTabBarItemView";
        CGFloat width = count ? MIN(84,MAX(0,(CGRectGetWidth(frame)-6)/count)) : 0;
        CGFloat step = count > 1 ? (CGRectGetWidth(frame)-6-width)/(count-1) : 0;
        BOOL hasItems = NO;
        for (UIView *view in bar.subviews) {
            if ([NSStringFromClass(view.class) isEqualToString:itemClass]) hasItems = YES;
        }
        for (UIView *view in bar.subviews) {
            NSString *name = NSStringFromClass(view.class);
            // MMTabBar's plain UIView snapshot contains item images plus its own backdrop/divider.
            if (snapshot && !custom && view != state.plate && ![view isKindOfClass:UIImageView.class])
                WCHideDecoration(state,view);
            if (custom && (view == custom.backgroundContentView ||
                (view.class == UIView.class && CGRectGetWidth(view.frame) == barWidth &&
                 CGRectGetMinY(view.frame) == 0 && CGRectGetHeight(view.frame) <= 1)))
                WCHideDecoration(state,view);
            if ([name isEqualToString:@"_UIBarBackground"]) WCHideDecoration(state,view);
            if (view != state.plate && view.class == UIView.class && CGRectEqualToRect(view.frame,bar.bounds) && view.subviews.count == 1) {
                UIView *effect = view.subviews.firstObject;
                if ([effect isKindOfClass:UIVisualEffectView.class] && CGRectEqualToRect(CGRectIntegral(effect.frame),CGRectIntegral(view.bounds))) WCHideDecoration(state,effect);
            }
            if (hasItems && [name isEqualToString:@"UITabBarButton"]) {
                for (UIView *label in view.subviews)
                    if ([NSStringFromClass(label.class) isEqualToString:@"UITabBarButtonLabel"]) WCHideDecoration(state,label);
            }
            if (count && barWidth > 0 && [name isEqualToString:itemClass]) {
                NSUInteger index = MIN(count-1,(NSUInteger)MAX(0,floor((view.center.x-CGRectGetMinX(bar.bounds))*count/barWidth)));
                CGFloat center = CGRectGetMinX(frame)+3+width/2+index*step;
                NSValue *original = [state.itemTransforms objectForKey:view];
                if (!original) {
                    original = [NSValue valueWithCATransform3D:view.layer.sublayerTransform];
                    [state.itemTransforms setObject:original forKey:view];
                }
                // convertRect includes the previous layout's sublayer transform.
                if (!CATransform3DEqualToTransform(view.layer.sublayerTransform, original.CATransform3DValue))
                    view.layer.sublayerTransform = original.CATransform3DValue;
                NSArray<UITabBarItem *> *tabItems = custom ? custom.items : system.items;
                NSString *expectedTitle = index < tabItems.count ? tabItems[index].title : nil;
                UILabel *titleLabel = nil;
                UIView *iconView = nil;
                UIView *badgeView = nil;
                CGRect iconRect = CGRectNull;
                WCGInspectItemContent(view, expectedTitle, &titleLabel, &iconView, &iconRect, &badgeView);
                CGFloat rawIconMaxSide = iconView ? MAX(iconView.bounds.size.width, iconView.bounds.size.height) : 0;
                CGFloat maxIconDim = hideTitles ? WCGMaxLargeIconDimension : WCGMaxTabIconDimension;
                BOOL resizedIcon = NO;
                if (iconView && iconView.superview) {
                    if (rawIconMaxSide > maxIconDim + 0.5) {
                        NSValue *origIconVal = [state.iconTransforms objectForKey:iconView];
                        if (!origIconVal) {
                            origIconVal = [NSValue valueWithCGAffineTransform:iconView.transform];
                            [state.iconTransforms setObject:origIconVal forKey:iconView];
                        }
                        CGFloat iconScale = maxIconDim / rawIconMaxSide;
                        CGAffineTransform targetTransform = CGAffineTransformScale(origIconVal.CGAffineTransformValue, iconScale, iconScale);
                        if (!CGAffineTransformEqualToTransform(iconView.transform, targetTransform)) {
                            iconView.transform = targetTransform;
                        }
                        iconRect = [view convertRect:iconView.frame fromView:iconView.superview];
                        resizedIcon = YES;
                    } else {
                        NSValue *origIconVal = [state.iconTransforms objectForKey:iconView];
                        if (origIconVal) {
                            iconView.transform = origIconVal.CGAffineTransformValue;
                            [state.iconTransforms removeObjectForKey:iconView];
                            iconRect = [view convertRect:iconView.frame fromView:iconView.superview];
                        }
                    }
                }
                CGRect labelRect = CGRectNull;
                if (titleLabel && titleLabel.superview) {
                    if (hideTitles) {
                        if (![state.labelHidden objectForKey:titleLabel]) {
                            [state.labelHidden setObject:@(titleLabel.hidden) forKey:titleLabel];
                        }
                        if (!titleLabel.hidden) titleLabel.hidden = YES;
                    } else {
                        if (!titleLabel.hidden && titleLabel.alpha >= 0.01) {
                            static const CGFloat kMaxTitleFontSize = 10.5;
                            BOOL resizedFont = NO;
                            if (titleLabel.font.pointSize > kMaxTitleFontSize + 0.01) {
                                if (![state.labelFonts objectForKey:titleLabel]) {
                                    [state.labelFonts setObject:titleLabel.font forKey:titleLabel];
                                }
                                titleLabel.font = [titleLabel.font fontWithSize:kMaxTitleFontSize];
                                resizedFont = YES;
                            }
                            labelRect = [view convertRect:titleLabel.frame fromView:titleLabel.superview];
                            CGFloat maxLabelWidth = MAX(width - 4, 24);
                            CGSize fit = [titleLabel sizeThatFits:CGSizeMake(maxLabelWidth, CGFLOAT_MAX)];
                            CGFloat targetWidth = MIN(maxLabelWidth, ceil(fit.width));
                            CGFloat targetHeight = ceil(fit.height);
                            BOOL tooFar = !CGRectIsEmpty(iconRect) && (CGRectGetMinY(labelRect) - CGRectGetMaxY(iconRect) > 3.5);
                            if (resizedIcon || resizedFont || tooFar || CGRectGetWidth(labelRect) > maxLabelWidth + 0.5) {
                                if (![state.labelFrames objectForKey:titleLabel]) {
                                    [state.labelFrames setObject:[NSValue valueWithCGRect:titleLabel.frame] forKey:titleLabel];
                                }
                                CGFloat targetMidX = !CGRectIsEmpty(iconRect) ? CGRectGetMidX(iconRect) : CGRectGetMidX(view.bounds);
                                CGFloat targetY = !CGRectIsEmpty(iconRect) ? CGRectGetMaxY(iconRect) + 2.5 : CGRectGetMinY(labelRect);
                                CGRect targetInItem = CGRectMake(targetMidX - targetWidth * 0.5, targetY, targetWidth, targetHeight);
                                CGRect targetInSuper = [titleLabel.superview convertRect:targetInItem fromView:view];
                                if (fabs(targetInSuper.origin.x - titleLabel.frame.origin.x) > 0.5 ||
                                    fabs(targetInSuper.origin.y - titleLabel.frame.origin.y) > 0.5 ||
                                    fabs(targetInSuper.size.width - titleLabel.frame.size.width) > 0.5 ||
                                    fabs(targetInSuper.size.height - titleLabel.frame.size.height) > 0.5) {
                                    titleLabel.frame = targetInSuper;
                                }
                                labelRect = targetInItem;
                            }
                        }
                    }
                }
                CGRect contentRect = CGRectNull;
                if (!CGRectIsEmpty(iconRect) && !CGRectIsEmpty(labelRect)) contentRect = CGRectUnion(iconRect, labelRect);
                else if (!CGRectIsEmpty(iconRect)) contentRect = iconRect;
                else if (!CGRectIsEmpty(labelRect)) contentRect = labelRect;

                CGFloat contentMidY = CGRectIsEmpty(contentRect) ? 25.5 : CGRectGetMidY(contentRect);
                CGFloat dx = center - view.center.x;
                CGFloat dy = CGRectGetMidY(frame) - (CGRectGetMinY(view.frame) + contentMidY);
                CGFloat scale = 1.0;
                CGFloat maxContentHeight = MAX(0, height - 12);
                if (!CGRectIsEmpty(contentRect) && maxContentHeight > 0 && CGRectGetHeight(contentRect) > maxContentHeight) {
                    scale = MAX(0.75, maxContentHeight / CGRectGetHeight(contentRect));
                }
                CATransform3D transform = original.CATransform3DValue;
                if (scale < 0.999) {
                    CGFloat cx = CGRectGetMidX(contentRect);
                    CGFloat cy = contentMidY;
                    CGFloat ox = CGRectGetMidX(view.bounds);
                    CGFloat oy = CGRectGetMidY(view.bounds);
                    transform = CATransform3DTranslate(transform, dx + (cx - ox) * (1.0 - scale), dy + (cy - oy) * (1.0 - scale), 0);
                    transform = CATransform3DScale(transform, scale, scale, 1.0);
                } else {
                    transform = CATransform3DTranslate(transform, dx, dy, 0);
                }
                if (badgeView && badgeView.superview) {
                    CGRect badgeRectInView = [view convertRect:badgeView.frame fromView:badgeView.superview];
                    CGFloat renderedBadgeMinY = CGRectGetMinY(view.frame) + (CGRectGetMinY(badgeRectInView) - contentMidY) * scale + contentMidY + dy;
                    CGFloat safeTopInBar = CGRectGetMinY(frame) + 2.5;
                    if (renderedBadgeMinY < safeTopInBar - 0.5) {
                        if (![state.badgeCenters objectForKey:badgeView]) {
                            [state.badgeCenters setObject:[NSValue valueWithCGPoint:badgeView.center] forKey:badgeView];
                        }
                        CGFloat pushDown = (safeTopInBar - renderedBadgeMinY) / scale;
                        CGPoint c = badgeView.center;
                        c.y += pushDown;
                        badgeView.center = c;
                    }
                }
                view.layer.sublayerTransform = transform;
            }
        }
        if (state.plate.superview != bar) [bar insertSubview:state.plate atIndex:0];
        if (!CGRectEqualToRect(state.plate.frame,frame)) state.plate.frame = frame;
        CGFloat radius = height * 0.5;
        state.plate.layer.cornerRadius = radius;
        state.plate.layer.cornerCurve = kCACornerCurveContinuous;
        BOOL dark = bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        state.blur.frame = state.plate.bounds;
        state.blur.layer.cornerRadius = radius;
        state.blur.clipsToBounds = state.blurAnimator != nil;
        if (state.blurAnimator) {
            UIColor *washColor = dark ? UIColor.blackColor : UIColor.whiteColor;
            state.wash.frame = CGRectMake(CGRectGetMinX(bar.bounds),CGRectGetMinY(frame)-15.5,barWidth,barHeight-y+15.5);
            state.wash.locations = @[@0.18296,@0.97128];
            state.wash.colors = @[(id)[washColor colorWithAlphaComponent:0].CGColor,(id)[washColor colorWithAlphaComponent:0.6].CGColor];
            if (state.wash != bar.layer.sublayers.firstObject) [bar.layer insertSublayer:state.wash atIndex:0];
            state.rim.frame = CGRectInset(state.plate.bounds,-2,-2);
            state.rim.hidden = !WCTabBarGlassRimEnabled();
            state.wash.opacity = opacity;
            state.rim.alpha = opacity;
            state.blur.hidden = solid || fraction == 0;
            UIColor *neutral = [UIColor colorWithWhite:dark ? 0.12 : 1 alpha:1];
            state.baseFill.frame = state.plate.bounds;
            state.baseFill.layer.cornerRadius = radius;
            state.baseFill.backgroundColor = [neutral colorWithAlphaComponent:solid ? 1 : opacity*opacity];
        }
        state.itemCount = count;
        state.slotWidth = width;
        state.slotStep = step;
        NSUInteger selected = snapshot ? snapshot.selectedIndex : (custom ? custom.selectedIndex : [system.items indexOfObjectIdenticalTo:system.selectedItem]);
        if (selected < count) {
            NSUInteger physical = bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ? count-1-selected : selected;
            CGFloat x = 3 + physical * step;
            CGRect target = CGRectMake(x,3,width,height-6);
            CALayer *lens = state.selection.layer;
            NSString *key = @"wc.selection.slide";
            BOOL changed = state.displayedIndex != NSNotFound && state.displayedIndex != selected;
            BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
            if (!state.dragging && !state.settling) {
                if (!CGRectEqualToRect(state.selection.frame,target)) {
                    BOOL animating = [lens animationForKey:key] != nil;
                    CGFloat start = lens.position.x;
                    if (animating && lens.presentationLayer)
                        start = lens.presentationLayer.position.x;
                    BOOL hadSize = !CGRectIsEmpty(state.selection.bounds);
                    BOOL slide = (changed || animating) && hadSize && !reduceMotion;
                    state.selection.frame = target;
                    if (slide && WCValue(WCDuration) > 0 && fabs(start - CGRectGetMidX(target)) > 0.5) {
                        CABasicAnimation *motion = [CABasicAnimation animationWithKeyPath:@"position.x"];
                        motion.fromValue = @(start);
                        motion.toValue = @(CGRectGetMidX(target));
                        motion.duration = WCValue(WCDuration);
                        motion.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
                        [lens addAnimation:motion forKey:key];
                    } else if (!animating || reduceMotion || WCValue(WCDuration) <= 0) {
                        [lens removeAnimationForKey:key];
                    }
                }
                if (reduceMotion) [lens removeAnimationForKey:key];
                state.displayedIndex = selected;
                state.selection.layer.cornerRadius = (height-6)/2;
                state.selection.backgroundColor = [UIColor colorWithWhite:0 alpha:dark ? 0.4 : 15.0/255.0];
            }
            state.selection.hidden = NO;
        } else {
            if (count == 0) state.displayedIndex = NSNotFound;
            state.selection.hidden = YES;
        }
    }];
    WCGCapsuleSyncForHost(bar, bar);
    state.updating = NO;
}
static void WCRefresh(void) { for (UIView *bar in WCBars.allObjects) WCLayout(bar); }

@interface WCGAutoCollapseTicket : NSObject
@end
%hook UIWindow
- (void)sendEvent:(UIEvent *)event {
    BOOL touchEvent = (event.type == UIEventTypeTouches);
    if (touchEvent) WCGUserTouchInProgress = YES;
    %orig;
    if (touchEvent) {
        WCGMarkCapsuleInteraction();
        WCGUserTouchInProgress = NO;
    }
}
%end
@implementation WCGAutoCollapseTicket
- (void)fire:(NSTimer *)timer {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self fire:timer]; });
        return;
    }
    if (!WCTabBarGlassCapsuleEnabled()) {
        [timer invalidate];
        if (WCGAutoCollapseTimer == timer) WCGAutoCollapseTimer = nil;
        return;
    }
    NSTimeInterval delay = WCCapsuleValue(WCCapsuleAutoDelay);
    if (delay <= 0) {
        [timer invalidate];
        if (WCGAutoCollapseTimer == timer) WCGAutoCollapseTimer = nil;
        return;
    }
    NSDate *last = WCLastCapsuleInteraction ?: [NSDate date];
    if ([[NSDate date] timeIntervalSinceDate:last] < delay) return;
    for (UIView *host in WCBars.allObjects) {
        WCGCapsuleState *state = objc_getAssociatedObject(host, &WCCapsuleStateKey);
        if (!state || state.collapsed || !state.bar.window || !WCGHostCanShowCapsule(host)) continue;
        WCGSetCapsuleCollapsed(state, YES);
    }
}
@end

static WCGAutoCollapseTicket *WCGAutoCollapseTicketShared(void) {
    static WCGAutoCollapseTicket *ticket = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ ticket = [WCGAutoCollapseTicket new]; });
    return ticket;
}

static void WCGUpdateAutoCollapseTimer(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ WCGUpdateAutoCollapseTimer(); });
        return;
    }
    NSTimeInterval delay = WCTabBarGlassCapsuleEnabled() ? WCCapsuleValue(WCCapsuleAutoDelay) : 0;
    [WCGAutoCollapseTimer invalidate];
    WCGAutoCollapseTimer = nil;
    if (delay <= 0) {
        return;
    }
    WCLastCapsuleInteraction = [NSDate date];
    WCGAutoCollapseTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                            target:WCGAutoCollapseTicketShared()
                                                          selector:@selector(fire:)
                                                          userInfo:nil
                                                           repeats:YES];
}

static void WCRefreshAfterActivation(void) {
    for (UIView *bar in WCBars.allObjects) {
        WCGlassState *state = objc_getAssociatedObject(bar,&WCStateKey);
        if (!state.wash) continue;
        // Foregrounding can replace the backdrop even when the animator's fraction is unchanged.
        WCInvalidateBlur(state);
        WCLayout(bar);
    }
}

static void WCConnectBar(UIView *bar) {
    if (objc_getAssociatedObject(bar,&WCBarSnapshotKey)) { WCLayout(bar); return; }
    if (bar.window) WCInvalidateBlur(objc_getAssociatedObject(bar,&WCStateKey));
    if (!WCBars) WCBars = [NSHashTable weakObjectsHashTable];
    [WCBars addObject:bar];
    WCLayout(bar);
}
static UIView *WCPrepareBarSnapshot(UIView *view, UIView *bar) {
    if (!view || view == bar || CGRectIsEmpty(bar.bounds)) return view;
    if (![NSUserDefaults.standardUserDefaults boolForKey:WCEnabled]) return view;
    WCTabBarView *custom = [bar isKindOfClass:NSClassFromString(@"WCTabBarView")] ? (WCTabBarView *)bar : nil;
    // Preserve WeChat's fresh item/badge copies; only style its known transition view shapes.
    if (custom ? ![view isKindOfClass:NSClassFromString(@"WCTabBarView")] : view.class != UIView.class) return view;
    if (custom && (![custom respondsToSelector:@selector(tabBarItemCount)] ||
                   ![custom respondsToSelector:@selector(selectedIndex)])) return view;
    UITabBar *system = custom ? nil : (UITabBar *)bar;
    WCBarSnapshotContext *context = [WCBarSnapshotContext new];
    context.insets = WCGBarInsets(bar.safeAreaInsets,bar.window);
    context.itemCount = custom ? MAX(0,custom.tabBarItemCount) : system.items.count;
    context.selectedIndex = custom ? custom.selectedIndex : [system.items indexOfObjectIdenticalTo:system.selectedItem];
    objc_setAssociatedObject(view,&WCBarSnapshotKey,context,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    WCGCapsuleState *sourceCapsule = WCGCapsuleStateForBar(bar);
    if (sourceCapsule) {
        WCGCapsuleState *snapshotCapsule = objc_getAssociatedObject(view,&WCCapsuleStateKey);
        if (!snapshotCapsule) {
            snapshotCapsule = [WCGCapsuleState new];
            snapshotCapsule.host = view;
            objc_setAssociatedObject(view,&WCCapsuleStateKey,snapshotCapsule,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        snapshotCapsule.collapsed = sourceCapsule.collapsed;
        snapshotCapsule.visualSuppressed = NO;
    }
    view.overrideUserInterfaceStyle = bar.traitCollection.userInterfaceStyle;
    view.semanticContentAttribute = bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
    // A transition view must be ready before attachment; the real bar may stay hidden throughout.
    WCLayout(view);
    return view;
}
static WCGCapsuleState *WCGCapsuleStateForBar(UIView *bar) {
    if (!bar) return nil;
    WCGCapsuleState *state = objc_getAssociatedObject(bar,&WCCapsuleStateKey);
    if (state) return state;
    if (!WCBars) return nil;
    for (UIView *candidate in WCBars.allObjects) {
        WCTabBarView *host = [candidate isKindOfClass:NSClassFromString(@"WCTabBarView")] ? (WCTabBarView *)candidate : nil;
        if (!host) {
            if (candidate == bar) {
                state = objc_getAssociatedObject(candidate,&WCCapsuleStateKey);
                if (state) return state;
            }
            continue;
        }
        WCGSystemTabs *bridge = objc_getAssociatedObject(host,&WCNativeBridgeKey);
        if (bridge.bar == bar || (UIView *)host == bar) {
            state = objc_getAssociatedObject(host,&WCCapsuleStateKey);
            if (state) return state;
        }
    }
    return nil;
}
static BOOL WCGIsCapsuleCollapsedForBar(UIView *bar) {
    WCGCapsuleState *state = WCGCapsuleStateForBar(bar);
    return state && state.collapsed && !state.visualSuppressed;
}
static UIImage *WCGTransparentImageForBar(UIView *bar) {
    UIWindow *window = bar.window ?: [UIApplication sharedApplication].keyWindow;
    CGFloat scale = window.screen.scale ?: [UIScreen mainScreen].scale;
    if (scale <= 0) scale = 1;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bar.bounds.size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
}
static UIImage *WCCaptureCompositedBar(UIView *bar) {
    if (![NSThread isMainThread] || ![NSUserDefaults.standardUserDefaults boolForKey:WCEnabled]) return nil;
    if (![bar isKindOfClass:NSClassFromString(@"WCTabBarView")] && ![bar isKindOfClass:NSClassFromString(@"MMTabBar")]) return nil;
    if (!objc_getAssociatedObject(bar,&WCStateKey) && !objc_getAssociatedObject(bar,&WCNativeBridgeKey)) return nil;
    UIWindow *window = bar.window;
    if (!window || CGRectIsEmpty(bar.bounds)) return nil;
    if (WCGIsCapsuleCollapsedForBar(bar)) return WCGTransparentImageForBar(bar);
    for (UIView *ancestor = bar; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0) return nil;
    }
    CGRect rect = [bar convertRect:bar.bounds toView:window];
    if (CGRectIsEmpty(rect) || !CGRectContainsRect(window.bounds,rect)) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = window.screen.scale;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:rect.size format:format];
    __block BOOL drawn = NO;
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        // CUtility's default CALayer render loses backdrop filters; include the live window hierarchy.
        drawn = [window drawViewHierarchyInRect:CGRectOffset(window.bounds,-rect.origin.x,-rect.origin.y) afterScreenUpdates:NO];
    }];
    return drawn ? image : nil;
}
static char WCPreparedTabBarImageKey, WCSidebarCompositionKey;
static char WCPreparedHomePageKey, WCSidebarPageKey;

// The animator moves a single image of Home. A settled window frame already
// contains the list, the backdrop sampled by the capsule, and the bottom inset.
static UIImage *WCGVisibleHomePage(UIView *bar, UIView *home) {
    if (![bar isKindOfClass:UIView.class]) return nil;
    WCGlassState *state = objc_getAssociatedObject(bar,&WCStateKey);
    UIWindow *window = bar.window;
    if (![NSThread isMainThread] || !state.wash || !window || CGRectIsEmpty(window.bounds) ||
        ![NSUserDefaults.standardUserDefaults boolForKey:WCEnabled]) return nil;
    if (home && home.window != window) return nil;
    for (UIView *v = bar; v; v = v.superview) if (v.hidden || v.alpha <= 0.01) return nil;
    CGRect plate = [state.plate convertRect:state.plate.bounds toView:window];
    if (CGRectIsEmpty(plate) || !CGRectContainsRect(window.bounds,plate)) return nil;
    UIView *hit = [window hitTest:CGPointMake(CGRectGetMidX(plate),CGRectGetMidY(plate)) withEvent:nil];
    BOOL visibleCopy = home && objc_getAssociatedObject(bar,&WCBarSnapshotKey) &&
                       [bar isDescendantOfView:home] && [hit isDescendantOfView:home];
    // UIKit can suspend hit testing during an interactive transition.
    if (hit && ![hit isDescendantOfView:bar] && !visibleCopy) return nil;
    if (home) {
        UIView *content = [window hitTest:CGPointMake(CGRectGetMidX(window.bounds),CGRectGetMidY(window.bounds)) withEvent:nil];
        if (content && ![content isDescendantOfView:home]) return nil;
        for (UIView *v = home; v; v = v.superview) if (v.hidden || v.alpha <= 0.01) return nil;
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = window.screen.scale;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size format:format];
    __block BOOL drawn = NO;
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        drawn = [window drawViewHierarchyInRect:(CGRect){CGPointZero,window.bounds.size} afterScreenUpdates:NO];
    }];
    return drawn ? image : nil;
}

static UIImage *WCGPageBeforeSwap(UIView *bar, id transition) {
    SEL selector = NSSelectorFromString(@"destinationViewController");
    if (![transition respondsToSelector:selector]) return nil;
    UIViewController *destination = ((id (*)(id,SEL))objc_msgSend)(transition,selector);
    if ([destination isKindOfClass:UINavigationController.class]) destination = ((UINavigationController *)destination).topViewController;
    if (![destination isKindOfClass:NSClassFromString(@"ChatBotTransitionBaseViewController")] &&
        ![destination isKindOfClass:NSClassFromString(@"ChatBotBrandBaseVoIPViewController")]) return nil;
    return WCGVisibleHomePage(bar,nil);
}

static UIImage *WCGPageForSidebar(id<UIViewControllerContextTransitioning> context, UITabBarController *tabs) {
    if (![NSUserDefaults.standardUserDefaults boolForKey:WCEnabled]) return nil;
    UIViewController *from = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    UITabBarController *sourceTabs = [from isKindOfClass:UITabBarController.class] ? (UITabBarController *)from : from.tabBarController;
    UITabBarController *owner = sourceTabs ?: tabs;
    SEL active = NSSelectorFromString(@"activeNavigationTransition");
    id transition = [owner respondsToSelector:active] ? ((id (*)(id,SEL))objc_msgSend)(owner,active) : nil;
    if (transition) {
        UIImage *page = objc_getAssociatedObject(transition,&WCPreparedHomePageKey);
        if (page) return page;
    }
    if (!from.viewIfLoaded.window) return nil;
    SEL live = NSSelectorFromString(@"tabBarView");
    UIView *bar = [owner respondsToSelector:live] ? ((id (*)(id,SEL))objc_msgSend)(owner,live) : owner.tabBar;
    UIImage *page = WCGVisibleHomePage(bar,from.viewIfLoaded);
    SEL snapshot = NSSelectorFromString(@"snapshot");
    if (!page && [transition respondsToSelector:snapshot]) {
        UIView *copy = ((id (*)(id,SEL))objc_msgSend)(transition,snapshot);
        if ([copy isKindOfClass:UIView.class] && objc_getAssociatedObject(copy,&WCBarSnapshotKey))
            page = WCGVisibleHomePage(copy,from.viewIfLoaded);
    }
    return page;
}

static BOOL WCGPageFits(UIImage *page, CGFloat width, CGFloat height) {
    return page && width > 0 && height > 0 && fabs(page.size.width-width)*page.scale < 1 &&
           fabs(page.size.height-height)*page.scale < 1;
}


@interface WCTabBarController : UITabBarController
@property(nonatomic,readonly) UIView *tabBarView;
@end

%hook WCTabBarController
- (void)prepareTabBarForTransition:(id)transition {
    // The live bar still has its settled backdrop before WeChat swaps in its copies.
    UIView *bar = [(id)self respondsToSelector:@selector(tabBarView)] ? self.tabBarView : nil;
    UIImage *page = WCGPageBeforeSwap(bar,transition);
    UIImage *image = WCCaptureCompositedBar(bar);
    %orig;
    if (transition) {
        objc_setAssociatedObject(transition,&WCPreparedHomePageKey,page,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(transition,&WCPreparedTabBarImageKey,image,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
%end

static UIImage *WCCaptureSidebarBar(UITabBarController *controller, UIView *requestedBar) {
    SEL active = NSSelectorFromString(@"activeNavigationTransition");
    SEL target = NSSelectorFromString(@"transitionTabBarView");
    SEL visible = NSSelectorFromString(@"snapshot");
    if ([controller respondsToSelector:active]) {
        id transition = ((id (*)(id,SEL))objc_msgSend)(controller,active);
        UIImage *prepared = objc_getAssociatedObject(transition,&WCPreparedTabBarImageKey);
        if (prepared && [NSUserDefaults.standardUserDefaults boolForKey:WCEnabled] &&
            (!requestedBar || ([transition respondsToSelector:target] &&
             ((id (*)(id,SEL))objc_msgSend)(transition,target) == requestedBar))) return prepared;
        if (requestedBar && [transition respondsToSelector:target] && [transition respondsToSelector:visible] &&
            ((id (*)(id,SEL))objc_msgSend)(transition,target) == requestedBar) {
            // WeChat returns the detached copy through tabBar; its other copy is visible on Home.
            UIView *source = ((id (*)(id,SEL))objc_msgSend)(transition,visible);
            UIImage *image = WCCaptureCompositedBar(source);
            if (image) return image;
        }
    }
    return WCCaptureCompositedBar(requestedBar);
}
%hook CUtility
+ (UIImage *)snapshotForUIView:(UIView *)view opaque:(BOOL)opaque checkCustomImpl:(BOOL)checkCustomImpl renderWithLayer:(BOOL)renderWithLayer {
    UIImage *image = objc_getAssociatedObject(view,&WCCompositedSnapshotKey) ?: WCCaptureCompositedBar(view);
    return image ?: %orig;
}
%end

%hook ChatBotPushAnimator
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)transition {
    UIViewController *controller = [transition viewControllerForKey:UITransitionContextToViewControllerKey];
    UITabBarController *tabs = controller.tabBarController;
    UIView *bar = (UIView *)tabs.tabBar;
    UIImage *image = WCCaptureSidebarBar(tabs,bar);
    NSThread *thread = NSThread.currentThread;
    UIImage *page = WCGPageForSidebar(transition,tabs);
    UIImage *outerPage = objc_getAssociatedObject(thread,&WCSidebarPageKey);
    objc_setAssociatedObject(thread,&WCSidebarPageKey,page,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIImage *outerImage = objc_getAssociatedObject(thread,&WCSidebarCompositionKey);
    objc_setAssociatedObject(thread,&WCSidebarCompositionKey,image,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIImage *previous = objc_getAssociatedObject(bar,&WCCompositedSnapshotKey);
    if (bar) objc_setAssociatedObject(bar,&WCCompositedSnapshotKey,image,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // WeChat hides Home before requesting the bar image; retain this frame only for that call.
    @try {
        %orig;
    }
    @finally {
        if (bar) objc_setAssociatedObject(bar,&WCCompositedSnapshotKey,previous,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(thread,&WCSidebarPageKey,outerPage,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(thread,&WCSidebarCompositionKey,outerImage,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
%end

%hook ChatBotTransitionAnimatorHelper
+ (UIImage *)buildFakeSnapshotImageWithContent:(UIImage *)content navBarSnapshot:(UIImage *)nav
                                   navBarFrame:(CGRect)frame tabBarSnapshot:(UIImage *)tab
                                     pageWidth:(CGFloat)width pageHeight:(CGFloat)height {
    UIImage *page = objc_getAssociatedObject(NSThread.currentThread,&WCSidebarPageKey);
    if (WCGPageFits(page,width,height)) return page;
    // WeChat also calls the compositor when it skipped the individual tab-bar snapshot.
    UIImage *prepared = objc_getAssociatedObject(NSThread.currentThread,&WCSidebarCompositionKey);
    return %orig(content,nav,frame,prepared ?: tab,width,height);
}
%end

%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    WCGCapsuleSyncForAllBars();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    WCGCapsuleSyncForAllBars();
}
%end

%hook WCTabBarView
- (void)didMoveToWindow {
    %orig;
    WCConnectBar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    WCLayout((UIView *)self);
}
- (void)setSelectedIndex:(NSUInteger)index {
    NSUInteger oldIndex = self.selectedIndex;
    %orig;
    if (oldIndex != self.selectedIndex) WCGTriggerTabTapFeedbackOnce();
    WCLayout((UIView *)self);
}
- (void)onItemViewTouchUpInside:(UIView *)item {
    WCGTriggerTabTapFeedbackOnce();
    %orig;
}
- (UIView *)snapshotViewAfterScreenUpdates:(BOOL)afterUpdates {
    UIView *snapshot = %orig;
    return WCPrepareBarSnapshot(snapshot, (UIView *)self);
}
%end

%hook MMTabBar
- (void)didMoveToWindow {
    %orig;
    WCConnectBar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    WCLayout((UITabBar *)self);
}
- (void)setSelectedItem:(UITabBarItem *)item {
    id mmSelf = (id)self;
    SEL selectedItemSEL = NSSelectorFromString(@"selectedItem");
    UITabBarItem *oldItem = [mmSelf respondsToSelector:selectedItemSEL]
        ? ((UITabBarItem *(*)(id, SEL))objc_msgSend)(mmSelf, selectedItemSEL) : nil;
    %orig;
    UITabBarItem *newItem = [mmSelf respondsToSelector:selectedItemSEL]
        ? ((UITabBarItem *(*)(id, SEL))objc_msgSend)(mmSelf, selectedItemSEL) : nil;
    if (oldItem != newItem) WCGTriggerTabTapFeedbackOnce();
    WCLayout((UITabBar *)self);
}
- (UIView *)snapshotViewAfterScreenUpdates:(BOOL)afterUpdates {
    UIView *snapshot = %orig;
    return WCPrepareBarSnapshot(snapshot, (UIView *)self);
}
%end

%hook UIScrollView
- (void)setContentOffset:(CGPoint)offset {
    %orig;
    WCGHandleCapsuleScrollView(self);
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    %orig;
    WCGHandleCapsuleScrollView(self);
}
%end

%group WCGNativeDesign
%hook UITabBar
+ (Class)_visualProviderClassForTabBar:(UITabBar *)bar {
    if (![bar isKindOfClass:WCGNativeTabBar.class]) return %orig;
    // The factory selects the floating provider directly, without global UIKit design flags.
    Class factory = NSClassFromString(@"_UITabBarVisualProviderFactory");
    SEL sel = NSSelectorFromString(@"visualProviderClassForIdiom:");
    if ([factory respondsToSelector:sel]) {
        Class cls = ((Class (*)(id, SEL, NSInteger))objc_msgSend)(factory, sel, 0);
        if (cls) return cls;
    }
    return %orig;
}
%end
%end

%ctor {
    struct kinfo_proc process = {{0}};
    int keys[] = {CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()};
    size_t length = sizeof(process);
    if (sysctl(keys,4,&process,&length,NULL,0) == 0 && (process.kp_proc.p_flag & P_TRACED)) return;
    if (WCGUseNativeTabBarGlass()) {
        %init(WCGNativeDesign);
    }
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        WCRefreshAfterActivation();
        WCGUpdateAutoCollapseTimer();
    }];
}

extern "C" BOOL WCTabBarGlassEnabled(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:WCEnabled];
}

extern "C" void WCTabBarGlassSetEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:WCEnabled];
    if (!enabled) [NSUserDefaults.standardUserDefaults setBool:NO forKey:WCCapsule];
    WCGUpdateAutoCollapseTimer();
    WCRefresh();
}

extern "C" BOOL WCTabBarGlassCapsuleEnabled(void) {
    if (!WCTabBarGlassEnabled()) return NO;
    return [NSUserDefaults.standardUserDefaults boolForKey:WCCapsule];
}

extern "C" void WCTabBarGlassSetCapsuleEnabled(BOOL enabled) {
    if (!WCTabBarGlassEnabled()) enabled = NO;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:WCCapsule];
    WCGUpdateAutoCollapseTimer();
    WCRefresh();
}

extern "C" BOOL WCTabBarGlassCapsuleHapticEnabled(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:WCCapsuleHaptic];
    return value ? [value boolValue] : YES;
}

extern "C" void WCTabBarGlassSetCapsuleHapticEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:WCCapsuleHaptic];
    WCGUpdateAutoCollapseTimer();
    WCRefresh();
}

extern "C" float WCTabBarGlassCapsuleParameterValue(NSInteger parameter) {
    if (parameter < 0 || parameter >= WCCapsuleParameterCount) return 0;
    return (float)WCCapsuleValue((WCCapsuleParameter)parameter);
}

extern "C" void WCTabBarGlassSetCapsuleParameterValue(NSInteger parameter, float value) {
    if (parameter < 0 || parameter >= WCCapsuleParameterCount) return;
    value = MIN(WCCapsuleMaximum[parameter], MAX(WCCapsuleMinimum[parameter], value));
    [NSUserDefaults.standardUserDefaults setFloat:value forKey:WCCapsuleKey((WCCapsuleParameter)parameter)];
    WCGUpdateAutoCollapseTimer();
    WCRefresh();
}

extern "C" BOOL WCTabBarGlassRimEnabled(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:WCRim];
    return value ? [value boolValue] : YES;
}

extern "C" void WCTabBarGlassSetRimEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:WCRim];
    WCRefresh();
}

extern "C" BOOL WCTabBarGlassHideLargeText(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:WCHideLargeText];
}

extern "C" void WCTabBarGlassSetHideLargeText(BOOL hide) {
    [NSUserDefaults.standardUserDefaults setBool:hide forKey:WCHideLargeText];
    WCRefresh();
}

extern "C" float WCTabBarGlassParameterValue(NSInteger parameter) {
    if (parameter < 0 || parameter >= WCParameterCount) return 0;
    return (float)WCValue((WCParameter)parameter);
}

extern "C" void WCTabBarGlassSetParameterValue(NSInteger parameter, float value) {
    if (parameter < 0 || parameter >= WCParameterCount) return;
    value = MIN(WCMaximum[parameter], MAX(WCMinimum[parameter], value));
    [NSUserDefaults.standardUserDefaults setFloat:value forKey:WCKey((WCParameter)parameter)];
    WCRefresh();
}

extern "C" void WCTabBarGlassResetParameters(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.duration"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.transparency"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.blur"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.hideLargeText"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.inset"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.lensWidth"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.capsule.sensitivity"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.capsule.animation"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.capsule.hapticStrength"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.capsule.autoDelay"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.capsule.haptic"];
    [defaults removeObjectForKey:@"com.mjh.wctabbarglass.rim"];
    WCGUpdateAutoCollapseTimer();
    WCRefresh();
}

extern "C" void WCTabBarGlassRefresh(void) {
    WCRefresh();
}
