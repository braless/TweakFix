#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <Security/Security.h>
#import <CoreSpotlight/CoreSpotlight.h>
#import <MobileCoreServices/MobileCoreServices.h>
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 140000
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif
#import <objc/message.h>
#import <objc/runtime.h>
#include <substrate.h>
#include <objc/message.h>
#include <stdarg.h>
#include <dlfcn.h>
#include <math.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>

// Linux clang 不带 compiler-rt 的可用性检查实现，@available 会生成对
// __isPlatformVersionAtLeast 的未定义引用，dyld 加载时直接 SIGABRT
// （2026-12-30 崩溃日志：symbol not found in flat namespace）。
// 这里自带一份实现；Mac 上 Apple clang 链接时归档库不会重复拉入。
extern "C" int __isPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t subminor) {
    (void)platform;
    static NSOperatingSystemVersion current;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        current = [NSProcessInfo processInfo].operatingSystemVersion;
    });
    if (current.majorVersion != (NSInteger)major) return current.majorVersion > (NSInteger)major;
    if (current.minorVersion != (NSInteger)minor) return current.minorVersion > (NSInteger)minor;
    return current.patchVersion >= (NSInteger)subminor;
}

extern "C" BOOL WCTabBarGlassEnabled(void);
extern "C" void WCTabBarGlassSetEnabled(BOOL enabled);
extern "C" BOOL WCTabBarGlassCapsuleEnabled(void);
extern "C" void WCTabBarGlassSetCapsuleEnabled(BOOL enabled);
extern "C" BOOL WCTabBarGlassCapsuleHapticEnabled(void);
extern "C" void WCTabBarGlassSetCapsuleHapticEnabled(BOOL enabled);
extern "C" BOOL WCTabBarGlassRimEnabled(void);
extern "C" void WCTabBarGlassSetRimEnabled(BOOL enabled);
extern "C" float WCTabBarGlassCapsuleParameterValue(NSInteger parameter);
extern "C" void WCTabBarGlassSetCapsuleParameterValue(NSInteger parameter, float value);
extern "C" BOOL WCTabBarGlassHideLargeText(void);
extern "C" void WCTabBarGlassSetHideLargeText(BOOL hide);
extern "C" float WCTabBarGlassParameterValue(NSInteger parameter);
extern "C" void WCTabBarGlassSetParameterValue(NSInteger parameter, float value);
extern "C" void WCTabBarGlassResetParameters(void);
extern "C" void WCTabBarGlassRefresh(void);

// 微信插件收纳接口（微信->我->插件）
@interface WCPluginsMgr : NSObject
+ (instancetype)sharedInstance;
- (void)registerControllerWithTitle:(NSString *)title version:(NSString *)version controller:(NSString *)controller;
- (void)registerSwitchWithTitle:(NSString *)title key:(NSString *)key;
@end

static NSString *const kBlockedText = @"请求已被拦截";
static NSString *const kSwitchKey = @"TweakFixEnabled";
static NSString *const kURLsKey = @"TweakFixURLs";
static NSString *const kDisabledURLsKey = @"TweakFixDisabledURLs";
static NSString *const kHideBrowserURLKey = @"TweakFixHideBrowserURL";
static NSString *const kResponseTypeKey = @"TweakFixResponseType";
static NSString *const kResponseBodyKey = @"TweakFixResponseBody";
static NSString *const kResponseTypeEmpty = @"empty";
static NSString *const kOldCardPageKey = @"TweakFixOldCardPage";
static NSString *const kOldCardPageClassKey = @"TweakFixOldCardPageClass";
static NSString *const kForceCallKitKey = @"TweakFixForceCallKit";
static NSString *const kIgnoreCallKitReconfirmKey = @"TweakFixIgnoreCallKitReconfirm";
static NSString *const kSpotlightContactsKey = @"TweakFixSpotlightContacts";
static NSString *const kSpotlightSelfHealKey = @"TweakFixSpotlightSelfHeal";
static NSString *const kOpenUrlSchemeKey = @"TweakFixOpenUrlScheme";
static NSString *const kBlockRevokeKey = @"TweakFixBlockRevoke";
static NSString *const kBlockRevokeTipKey = @"TweakFixBlockRevokeTip";
static NSString *const kBlockPatKey = @"TweakFixBlockPat";
static NSString *const kBlockGroupUndoneKey = @"TweakFixBlockGroupUndone";
static NSString *const kPatOverridesKey = @"TweakFixPatOverrides";
static NSString *const kGroupUndoneOverridesKey = @"TweakFixGroupUndoneOverrides";
static NSString *const kLogEnabledKey = @"TweakFixLogEnabled";
static NSString *const kCallKitHideNameKey = @"TweakFixCallKitHideName";
static NSString *const kCallKitCustomNameKey = @"TweakFixCallKitCustomName";
static NSString *const kCallKitHideIconKey = @"TweakFixCallKitHideIcon";
static NSString *const kCallDNDEnabledKey = @"TweakFixCallDNDEnabled";
static NSString *const kCallDNDRejectModeKey = @"TweakFixCallDNDRejectMode";
static NSString *const kCallDNDAutoReplyKey = @"TweakFixCallDNDAutoReply";
static NSString *const kVideoCallMirrorKey = @"TweakFixVideoCallMirror";
static NSString *const kShowPayBalanceKey = @"TweakFixShowPayBalance";
static NSString *const kBlockServiceArticleKey = @"TweakFixBlockServiceArticle";
static NSString *const kMarkBrandReadKey = @"TweakFixMarkBrandRead";
static NSString *const kMarkBrandReadTipKey = @"TweakFixMarkBrandReadTip";
static NSString *const kMarkBrandReadTipTextKey = @"TweakFixMarkBrandReadTipText";
static NSString *const kAutoMarkBrandReadKey = @"TweakFixAutoMarkBrandRead";
static NSString *const kAutoMarkBrandReadLastKey = @"TweakFixAutoMarkBrandReadLast";
static NSString *const kMainReadKey = @"TweakFixMainRead";
static NSString *const kMainReadSpeedKey = @"TweakFixMainReadSpeed";
static NSString *const kAutoReadMessagesKey = @"TweakFixAutoReadMessages";
static NSString *const kAutoReadMessagesMinutesKey = @"TweakFixAutoReadMessagesMinutes";
static NSString *const kAutoReadMessagesLastKey = @"TweakFixAutoReadMessagesLast";
static NSString *const kIndependentCardKey = @"TweakFixIndependentCard";
static NSString *const kBlockXiaoWeiKey = @"TweakFixBlockXiaoWei";
static NSString *const kBlockWorksKey = @"TweakFixBlockWorks";
static NSString *const kBlockShopKey = @"TweakFixBlockShop";
static NSString *const kTopLiquidKey = @"TweakFixTopLiquid";
static NSString *const kTabBarOffsetKey = @"TweakFixTabBarOffset";
static NSString *const kTabBarOffsetValueKey = @"TweakFixTabBarOffsetValue";
static NSString *const kPluginVersion = @"2.0.0";


// 兼容旧版本配置：旧前缀用拼接方式构造，源码里不保留旧命名。
// 老用户升级后设置不会丢；只在新 key 没有值时回填，不删除旧值。
static void TweakFixMigrateLegacyDefaults(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *legacyPrefix = [@"API" stringByAppendingString:@"Blocker"];
        NSDictionary<NSString *, NSString *> *keyMap = @{        @"TweakFixAutoMarkBrandRead": @"TweakFixAutoMarkBrandRead",
        @"TweakFixAutoMarkBrandReadLast": @"TweakFixAutoMarkBrandReadLast",
        @"TweakFixBlockGroupUndone": @"TweakFixBlockGroupUndone",
        @"TweakFixBlockPat": @"TweakFixBlockPat",
        @"TweakFixBlockServiceArticle": @"TweakFixBlockServiceArticle",
        @"TweakFixCallKitCustomName": @"TweakFixCallKitCustomName",
        @"TweakFixCallKitHideIcon": @"TweakFixCallKitHideIcon",
        @"TweakFixCallKitHideName": @"TweakFixCallKitHideName",
        @"TweakFixDisabledURLs": @"TweakFixDisabledURLs",
        @"TweakFixEmptyServiceCell": @"TweakFixEmptyServiceCell",
        @"TweakFixEnabled": @"TweakFixEnabled",
        @"TweakFixForceCallKit": @"TweakFixForceCallKit",
        @"TweakFixForwardEnabled": @"TweakFixForwardEnabled",
        @"TweakFixForwardGroups": @"TweakFixForwardGroups",
        @"TweakFixForwardMaxMinutes": @"TweakFixForwardMaxMinutes",
        @"TweakFixForwardPrivate": @"TweakFixForwardPrivate",
        @"TweakFixForwardWebhook": @"TweakFixForwardWebhook",
        @"TweakFixGroupUndoneOverrides": @"TweakFixGroupUndoneOverrides",
        @"TweakFixHideBrowserURL": @"TweakFixHideBrowserURL",
        @"TweakFixIgnoreCallKitReconfirm": @"TweakFixIgnoreCallKitReconfirm",
        @"TweakFixKeepAliveEnabled": @"TweakFixKeepAliveEnabled",
        @"TweakFixLocalAPIEnabled": @"TweakFixLocalAPIEnabled",
        @"TweakFixLocalAPIIP": @"TweakFixLocalAPIIP",
        @"TweakFixLocalAPIPort": @"TweakFixLocalAPIPort",
        @"TweakFixLocalAPIToken": @"TweakFixLocalAPIToken",
        @"TweakFixLogEnabled": @"TweakFixLogEnabled",
        @"TweakFixMainRead": @"TweakFixMainRead",
        @"TweakFixMainReadSpeed": @"TweakFixMainReadSpeed",
        @"TweakFixMarkBrandRead": @"TweakFixMarkBrandRead",
        @"TweakFixMarkBrandReadTip": @"TweakFixMarkBrandReadTip",
        @"TweakFixMarkBrandReadTipText": @"TweakFixMarkBrandReadTipText",
        @"TweakFixOldCardPage": @"TweakFixOldCardPage",
        @"TweakFixOldCardPageClass": @"TweakFixOldCardPageClass",
        @"TweakFixPatOverrides": @"TweakFixPatOverrides",
        @"TweakFixResponseBody": @"TweakFixResponseBody",
        @"TweakFixResponseType": @"TweakFixResponseType",
        @"TweakFixShowPayBalance": @"TweakFixShowPayBalance",
        @"TweakFixSpotlightContacts": @"TweakFixSpotlightContacts",
        @"TweakFixTabBarOffset": @"TweakFixTabBarOffset",
        @"TweakFixTabBarOffsetValue": @"TweakFixTabBarOffsetValue",
        @"TweakFixTopLiquid": @"TweakFixTopLiquid",
        @"TweakFixURLs": @"TweakFixURLs",
        };
        [keyMap enumerateKeysAndObjectsUsingBlock:^(NSString *newKey, NSString *suffix, BOOL *stop) {
            if ([defaults objectForKey:newKey] != nil) return;
            NSString *oldKey = [legacyPrefix stringByAppendingString:suffix];
            id value = [defaults objectForKey:oldKey];
            if (value != nil) {
                [defaults setObject:value forKey:newKey];
            }
        }];
    });
}

// 插件开关状态：默认开启；用户可在 微信->我->插件 里关闭
static BOOL TweakFixEnabled(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kSwitchKey] == nil) {
        return YES;
    }
    return [defaults boolForKey:kSwitchKey];
}

// 浏览器标题栏隐藏网址：默认开启（恢复旧版样式）
static BOOL BrowserURLHideEnabled(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kHideBrowserURLKey] == nil) {
        return YES;
    }
    return [defaults boolForKey:kHideBrowserURLKey];
}

// 恢复旧版卡包页面：默认关闭
static BOOL OldCardPageEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kOldCardPageKey];
}

// 以下四项移植自 J5100/WxOpt（只抄功能）：原版默认全开，
// 这里按 TweakFix 其它开关的习惯改成默认关闭，需要时手动打开。
// 独立卡包：「我」页「服务」下显示原生卡包入口
static BOOL IndependentCardEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kIndependentCardKey];
}
// 屏蔽小薇：隐藏入口（加号面板 / 左上角眼睛 / 聊天浮窗）并拦截小薇页面
static BOOL BlockXiaoWeiEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockXiaoWeiKey];
}
// 屏蔽作品：隐藏「我」页「作品」行
static BOOL BlockWorksEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockWorksKey];
}
// 屏蔽小店：隐藏「我」页「小店与卡包」行
static BOOL BlockShopEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockShopKey];
}

// 付款页面（收付款码页）在付款方式“零钱”后显示真实余额：默认关闭
static BOOL ShowPayBalanceEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kShowPayBalanceKey];
}

// 屏蔽服务号收纳页的下方文章（只保留上方通知）：默认关闭
static BOOL BlockServiceArticleEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockServiceArticleKey];
}

// 长按公众号列表页顶部“公众号”标题，一键把所有公众号未读标记为已读：默认关闭
static BOOL MarkBrandReadEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kMarkBrandReadKey];
}

// 一键已读完成后提示+震动：默认开启（依赖“长按公众号标题已读”功能）
static BOOL MarkBrandReadTipEnabled(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kMarkBrandReadTipKey] == nil) {
        return YES;
    }
    return [defaults boolForKey:kMarkBrandReadTipKey];
}

// 一键已读完成提示文本（可自定义）
static NSString *MarkBrandReadTipText(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kMarkBrandReadTipTextKey];
    return value.length > 0 ? value : @"已全部标记为已读";
}

// 进入公众号列表页后自动一键已读：默认关闭
static BOOL AutoMarkBrandReadEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kAutoMarkBrandReadKey];
}

// 一键已读完成震动：固定极轻微短反馈（约 0.1s、力度极轻）。
// 不使用 AudioServicesPlaySystemSoundWithVibration（私有 API 在部分设备会崩溃），
// 改用系统公开的 UIImpactFeedbackGenerator light 轻拍，绝对稳定。
static void TweakFixDoVibrate(void) {
    @try {
        if (@available(iOS 10.0, *)) {
            UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [g prepare];
            [g impactOccurred];
        }
    } @catch (NSException *e) {}
}

// 主页消息一键已读（消息列表页底部“微信”tab 向上拖动触发）：默认关闭
static BOOL MainReadEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kMainReadKey];
}

// 上滑触发阈值（绝对值）：向上滑动速度达到该值即触发已读（50~800，越小越灵敏，默认 120）
static CGFloat MainReadSpeedThreshold(void) {
    float v = [[NSUserDefaults standardUserDefaults] floatForKey:kMainReadSpeedKey];
    return (v >= 50 && v <= 800) ? v : 120.0;
}

// 消息自动已读：默认关闭，间隔单位分钟，默认 5，范围 1~1440
static BOOL AutoReadMessagesEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kAutoReadMessagesKey];
}

static NSInteger AutoReadMessagesMinutes(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSInteger v = [d integerForKey:kAutoReadMessagesMinutesKey];
    if (v < 1 || v > 1440) return 5;
    return v;
}

// 顶部去液态：隐藏导航栏按钮上的液态玻璃包裹。默认开
static BOOL TopLiquidEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kTopLiquidKey] == nil) return YES;
    return [d boolForKey:kTopLiquidKey];
}
// 底栏下沉：iOS27 隐藏 home bar 后底部留白过多，把底栏整体下移填补。默认关
static BOOL TabBarOffsetEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kTabBarOffsetKey] == nil) return NO;
    return [d boolForKey:kTabBarOffsetKey];
}
// 下沉距离（pt，0~80），默认 20
static NSInteger TabBarOffsetValue(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kTabBarOffsetValueKey] == nil) return 20;
    NSInteger v = [d integerForKey:kTabBarOffsetValueKey];
    return MIN(80, MAX(0, v));
}

// 强制 CallKit 系统来电：默认关闭
static BOOL ForceCallKitEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kForceCallKitKey];
}

// 忽略系统来电回拨微信时的二次确认弹窗：默认关闭
static BOOL IgnoreCallKitReconfirmEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kIgnoreCallKitReconfirmKey];
}

// 微信联系人索引到桌面 Spotlight：默认关闭
static BOOL SpotlightContactsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kSpotlightContactsKey];
}

// Spotlight 自动自愈（启动/回前台刷新索引）：默认关闭
static BOOL SpotlightSelfHealEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kSpotlightSelfHealKey];
}

// 打开 Url Scheme（weixin://send/...）：默认关闭
static BOOL OpenUrlSchemeEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kOpenUrlSchemeKey];
}

// 拦截撤回：默认关闭；自定义提示留空时使用微信默认提示
static BOOL BlockRevokeEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockRevokeKey];
}

static NSString *BlockRevokeTipText(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kBlockRevokeTipKey];
    value = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return value.length > 0 ? value : nil;
}

// 锁屏来电界面的名称 / 图标处理
static BOOL CallKitHideNameEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kCallKitHideNameKey];
}

static NSString *CallKitCustomName(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kCallKitCustomNameKey];
    return value.length > 0 ? value : nil;
}

static BOOL CallKitHideIconEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kCallKitHideIconKey];
}

// 勿扰模式 helper 前置声明（实现在本文件后段）
static void TweakFixLog(NSString *format, ...);
static NSString *TweakFixAppStateDescription(void);
static BOOL TweakFixScreenIsLocked(void);
static id TweakFixService(NSString *className);
static id TweakFixGetObject(id object, NSString *selectorName);
static NSString *TweakFixDisplayNameForUsr(NSString *usr);
static BOOL TweakFixSendTextMessage(NSString *toUser, NSString *text);

// 通话镜像：默认关闭
static BOOL VideoCallMirrorEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kVideoCallMirrorKey];
}

// 语音来电勿扰模式：默认关闭
static BOOL CallDNDEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kCallDNDEnabledKey];
}

// 0=直接拒接 1=用户占线（尽力） 2=用户忙（尽力）
static NSInteger CallDNDRejectMode(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kCallDNDRejectModeKey] == nil) return 0;
    NSInteger mode = [defaults integerForKey:kCallDNDRejectModeKey];
    return MIN(2, MAX(0, mode));
}

static NSString *CallDNDAutoReplyText(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kCallDNDAutoReplyKey];
    value = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return value.length > 0 ? value : @"当前用户忙碌，暂无法接听，请稍后再拨。";
}

static NSString *CallDNDRejectModeLabel(void) {
    switch (CallDNDRejectMode()) {
        case 1: return @"用户占线（尽力，系统拒接兜底）";
        case 2: return @"用户忙（尽力，系统拒接兜底）";
        default: return @"直接拒接";
    }
}

// 勿扰模式运行时状态：仅记录 CallKit 来电名和已处理过的通话 UUID，避免重复拒接。
static NSString *gTweakFixDNDIncomingCallerName = nil;
static NSMutableSet<NSString *> *gTweakFixDNDHandledCallUUIDs = nil;
static id gTweakFixDNDCallObserver = nil;
static id gTweakFixDNDCallObserverDelegate = nil;

static NSString *TweakFixDNDCallUUIDKey(id uuid) {
    if (!uuid) return nil;
    if ([uuid respondsToSelector:@selector(UUIDString)]) {
        NSString *value = ((id (*)(id, SEL))objc_msgSend)(uuid, NSSelectorFromString(@"UUIDString"));
        if ([value isKindOfClass:[NSString class]] && value.length > 0) return value;
    }
    NSString *desc = [uuid description];
    return desc.length > 0 ? desc : nil;
}

static NSString *TweakFixDNDMatchedWxidForCallerName(NSString *callerName) {
    if (![callerName isKindOfClass:[NSString class]] || callerName.length == 0) return nil;

    @try {
        id contactMgr = TweakFixService(@"CContactMgr");
        if (!contactMgr) return nil;
        SEL listSel = NSSelectorFromString(@"getContactList:contactType:");
        if (![contactMgr respondsToSelector:listSel]) return nil;
        NSArray *rows = ((id (*)(id, SEL, int, int))objc_msgSend)(contactMgr, listSel, 1, 0);
        if (![rows isKindOfClass:[NSArray class]]) return nil;

        NSString *normalizedCaller = [callerName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        for (id contact in rows) {
            NSString *wxid = TweakFixGetObject(contact, @"m_nsUsrName");
            if (![wxid isKindOfClass:[NSString class]] || wxid.length == 0 || [wxid hasSuffix:@"@chatroom"] || [wxid hasPrefix:@"gh_"]) continue;

            NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObject:wxid];
            for (NSString *key in @[ @"m_nsRemark", @"m_nsNickName", @"m_nsBrandName" ]) {
                NSString *value = TweakFixGetObject(contact, key);
                if ([value isKindOfClass:[NSString class]] && value.length > 0) [candidates addObject:value];
            }
            NSString *display = TweakFixDisplayNameForUsr(wxid);
            if (display.length > 0) [candidates addObject:display];

            for (NSString *candidate in candidates) {
                NSString *normalized = [candidate stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (normalized.length > 0 && [normalized isEqualToString:normalizedCaller]) {
                    return wxid;
                }
            }
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[DND] 匹配联系人异常：%@", exception.reason);
    }
    return nil;
}

static void TweakFixDNDSendAutoReplyIfPossible(void) {
    NSString *caller = gTweakFixDNDIncomingCallerName;
    NSString *wxid = TweakFixDNDMatchedWxidForCallerName(caller);
    if (wxid.length == 0) {
        TweakFixLog(@"[DND] 未匹配到来电联系人，仅执行系统拒接：%@", caller ?: @"（空）");
        return;
    }
    NSString *text = CallDNDAutoReplyText();
    TweakFixLog(@"[DND] 自动回复 -> %@ : %@", wxid, text);
    dispatch_async(dispatch_get_main_queue(), ^{
        TweakFixSendTextMessage(wxid, text);
    });
}

static void TweakFixDNDRejectCallWithUUID(id uuid) {
    if (!uuid) return;

    NSUUID *callUUID = nil;
    if ([uuid isKindOfClass:[NSUUID class]]) {
        callUUID = (NSUUID *)uuid;
    } else if ([uuid respondsToSelector:NSSelectorFromString(@"UUIDString")]) {
        NSString *value = ((id (*)(id, SEL))objc_msgSend)(uuid, NSSelectorFromString(@"UUIDString"));
        if ([value isKindOfClass:[NSString class]] && value.length > 0) {
            callUUID = [[NSUUID alloc] initWithUUIDString:value];
        }
    }
    if (!callUUID) {
        TweakFixLog(@"[DND] 来电 UUID 无法转换，跳过拒接：%@", NSStringFromClass([uuid class]));
        return;
    }

    @try {
        Class actionClass = NSClassFromString(@"CXEndCallAction");
        Class transactionClass = NSClassFromString(@"CXTransaction");
        Class controllerClass = NSClassFromString(@"CXCallController");
        if (!actionClass || !transactionClass || !controllerClass) {
            TweakFixLog(@"[DND] CallKit 类缺失，无法自动拒接");
            return;
        }

        SEL actionSel = NSSelectorFromString(@"initWithCallUUID:");
        SEL transactionSel = NSSelectorFromString(@"initWithAction:");
        SEL requestSel = NSSelectorFromString(@"requestTransaction:completion:");
        if (![actionClass instancesRespondToSelector:actionSel] ||
            ![transactionClass instancesRespondToSelector:transactionSel] ||
            ![controllerClass instancesRespondToSelector:requestSel]) {
            TweakFixLog(@"[DND] CallKit API 不可用，无法自动拒接");
            return;
        }

        id action = ((id (*)(id, SEL, id))objc_msgSend)([[actionClass alloc] init], actionSel, callUUID);
        id transaction = ((id (*)(id, SEL, id))objc_msgSend)([[transactionClass alloc] init], transactionSel, action);
        id controller = [[controllerClass alloc] init];
        if (!action || !transaction || !controller) {
            TweakFixLog(@"[DND] 构造 CallKit 拒接事务失败");
            return;
        }

        TweakFixLog(@"[DND] 提交系统拒接：mode=%ld name=%@", (long)CallDNDRejectMode(), gTweakFixDNDIncomingCallerName ?: @"（空）");
        void (^completion)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
            TweakFixLog(@"[DND] 系统拒接结果：%@ error=%@", success ? @"成功" : @"失败", error ? error.localizedDescription : @"无");
        };
        ((void (*)(id, SEL, id, id))objc_msgSend)(controller, requestSel, transaction, completion);
    } @catch (NSException *exception) {
        TweakFixLog(@"[DND] 自动拒接异常：%@", exception.reason);
    }
}

// 统一勿扰处理：避免 CXProvider 与 CXCallObserver 两条路径重复拒接 / 重复回复。
static void TweakFixDNDHandleIncomingUUID(id uuid, NSString *source) {
    if (!CallDNDEnabled()) return;
    NSString *uuidKey = TweakFixDNDCallUUIDKey(uuid);
    if (uuidKey.length == 0) return;

    @synchronized (gTweakFixDNDHandledCallUUIDs ?: (gTweakFixDNDHandledCallUUIDs = [NSMutableSet set])) {
        if ([gTweakFixDNDHandledCallUUIDs containsObject:uuidKey]) return;
        [gTweakFixDNDHandledCallUUIDs addObject:uuidKey];
    }

    id capturedUUID = uuid;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!CallDNDEnabled()) return;
        TweakFixLog(@"[DND] 命中来电（%@），准备自动拒接：%@", source ?: @"未知来源", gTweakFixDNDIncomingCallerName ?: @"（空）");
        TweakFixDNDRejectCallWithUUID(capturedUUID);

        // 自动回复不依赖 CallKit 拒接 completion，避免 completion 不触发时漏发。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (CallDNDEnabled()) TweakFixDNDSendAutoReplyIfPossible();
        });

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @synchronized (gTweakFixDNDHandledCallUUIDs) {
                [gTweakFixDNDHandledCallUUIDs removeObject:uuidKey];
            }
        });
    });
}

// 系统级兜底：不依赖微信是否调用 CXProvider 的 reportNewIncomingCall。
@interface TweakFixDNDCallObserverDelegate : NSObject
@end

@implementation TweakFixDNDCallObserverDelegate

- (void)callObserver:(id)observer callChanged:(id)call {
    if (!CallDNDEnabled()) return;

    SEL outgoingSel = NSSelectorFromString(@"isOutgoing");
    SEL endedSel = NSSelectorFromString(@"hasEnded");
    SEL uuidSel = NSSelectorFromString(@"UUID");
    BOOL outgoing = [call respondsToSelector:outgoingSel] ? ((BOOL (*)(id, SEL))objc_msgSend)(call, outgoingSel) : NO;
    BOOL ended = [call respondsToSelector:endedSel] ? ((BOOL (*)(id, SEL))objc_msgSend)(call, endedSel) : NO;
    id uuid = [call respondsToSelector:uuidSel] ? ((id (*)(id, SEL))objc_msgSend)(call, uuidSel) : nil;

    TweakFixLog(@"[DND] 通话变化：outgoing=%@ ended=%@ uuid=%@", outgoing ? @"YES" : @"NO", ended ? @"YES" : @"NO", uuid ?: @"nil");
    if (outgoing || ended || !uuid) return;
    TweakFixDNDHandleIncomingUUID(uuid, @"CXCallObserver");
}

@end

static void TweakFixInstallDNDCallObserver(void) {
    Class observerClass = NSClassFromString(@"CXCallObserver");
    if (!observerClass) {
        dlopen("/System/Library/Frameworks/CallKit.framework/CallKit", RTLD_LAZY);
        observerClass = NSClassFromString(@"CXCallObserver");
    }
    if (!observerClass) {
        TweakFixLog(@"[DND] CXCallObserver 类不存在，系统级兜底不可用");
        return;
    }
    if (gTweakFixDNDCallObserver) return;

    SEL setDelegateSel = NSSelectorFromString(@"setDelegate:");
    id observer = [[observerClass alloc] init];
    if (![observer respondsToSelector:setDelegateSel]) {
        TweakFixLog(@"[DND] CXCallObserver 不支持 setDelegate:");
        return;
    }
    gTweakFixDNDCallObserverDelegate = [[TweakFixDNDCallObserverDelegate alloc] init];
    ((void (*)(id, SEL, id))objc_msgSend)(observer, setDelegateSel, gTweakFixDNDCallObserverDelegate);
    gTweakFixDNDCallObserver = observer;
    TweakFixLog(@"[DND] CXCallObserver 已安装");
}

// ============ 拍一拍 / 群待办 显示控制 ============
//
// 全局开关：屏蔽全部聊天的拍一拍 / 群待办（默认关闭）。
// 单聊覆盖：聊天详情页里的开关按会话（群或私聊）单独设置，一旦设置过就优先于全局开关。

static BOOL GlobalBlockPat(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockPatKey];
}

static BOOL GlobalBlockGroupUndone(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBlockGroupUndoneKey];
}

static NSDictionary *ChatOverrides(NSString *key) {
    id stored = [[NSUserDefaults standardUserDefaults] dictionaryForKey:key];
    return [stored isKindOfClass:[NSDictionary class]] ? stored : @{};
}

static BOOL OverrideValue(NSString *key, NSString *chat, BOOL fallback) {
    if (chat.length == 0) {
        return fallback;
    }
    NSNumber *value = ChatOverrides(key)[chat];
    return [value isKindOfClass:[NSNumber class]] ? value.boolValue : fallback;
}

static void SetOverride(NSString *key, NSString *chat, BOOL value) {
    if (chat.length == 0) {
        return;
    }
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:ChatOverrides(key)];
    dict[chat] = @(value);
    [[NSUserDefaults standardUserDefaults] setObject:dict forKey:key];
}

static BOOL IsGroupChatName(NSString *chat) {
    return chat.length > 0 && [chat rangeOfString:@"@chatroom"].location != NSNotFound;
}

// 某会话是否显示拍一拍：全局开关只作用于群聊，私聊（或无法识别的会话）一律显示
static BOOL ShouldShowPatInChat(NSString *chat) {
    if (!IsGroupChatName(chat)) {
        return YES;
    }
    return OverrideValue(kPatOverridesKey, chat, !GlobalBlockPat());
}

// 群待办只存在于群聊；非群聊（或无法识别）一律不隐藏
static BOOL ShouldShowGroupUndoneInChat(NSString *chat) {
    if (!IsGroupChatName(chat)) {
        return YES;
    }
    return OverrideValue(kGroupUndoneOverridesKey, chat, !GlobalBlockGroupUndone());
}

static void SetPatShownInChat(NSString *chat, BOOL show) {
    SetOverride(kPatOverridesKey, chat, show);
}

static void SetGroupUndoneShownInChat(NSString *chat, BOOL show) {
    SetOverride(kGroupUndoneOverridesKey, chat, show);
}

// ============ 日志文件 ============
//
// 之前只能靠 syslog 看日志，比较麻烦，现在同时写一份到微信容器里：
//   <微信容器>/Documents/TweakFix.log
// 用插件里的「文件管理 → Documents → TweakFix.log」或设置页的「查看日志」就能直接看。

static NSString *TweakFixLogFilePath(void) {
    static NSString *path;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *documents = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        path = [documents stringByAppendingPathComponent:@"TweakFix.log"];
    });
    return path;
}

// 日志记录开关：默认关闭（关闭时既不写文件也不进系统日志，避免额外开销）
static BOOL LogEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kLogEnabledKey];
}

static void TweakFixLog(NSString *format, ...) {
    if (!LogEnabled()) {
        return;
    }
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    if (message == nil) {
        return;
    }
    NSLog(@"[TweakFix] %@", message);

    static NSLock *logLock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        logLock = [[NSLock alloc] init];
    });
    [logLock lock];
    @try {
        NSFileManager *manager = [NSFileManager defaultManager];
        NSString *path = TweakFixLogFilePath();
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"MM-dd HH:mm:ss.SSS";
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n",
                                                    [formatter stringFromDate:[NSDate date]],
                                                    message];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *attributes = [manager attributesOfItemAtPath:path error:NULL];
        unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
        if (size > 512 * 1024) { // 超过 512KB 直接重建，避免无限增长
            [manager removeItemAtPath:path error:NULL];
            attributes = nil;
        }
        if (![manager fileExistsAtPath:path]) {
            [data writeToFile:path atomically:YES];
        } else {
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
            [handle seekToEndOfFile];
            [handle writeData:data];
            [handle closeFile];
        }
    } @catch (NSException *exception) {
    }
    [logLock unlock];
}

static NSString *TweakFixAppStateDescription(void) {
    UIApplicationState state = [UIApplication sharedApplication].applicationState;
    switch (state) {
        case UIApplicationStateActive: return @"前台";
        case UIApplicationStateInactive: return @"非激活";
        case UIApplicationStateBackground: return @"后台";
        default: return @"未知";
    }
}

static BOOL TweakFixScreenIsLocked(void) {
    return [UIApplication sharedApplication].applicationState != UIApplicationStateActive;
}

static NSString *TweakFixKeepAliveStateDescription(void);

static UIBackgroundTaskIdentifier TweakFixBeginForwardBackgroundTask(NSString *reason) {
    UIApplication *app = [UIApplication sharedApplication];
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    task = [app beginBackgroundTaskWithExpirationHandler:^{
        TweakFixLog(@"[Forward] 后台任务过期：%@", reason ?: @"webhook");
        if (task != UIBackgroundTaskInvalid) {
            [app endBackgroundTask:task];
        }
    }];
    TweakFixLog(@"[Forward] 申请后台任务：%lu 原因=%@ 状态=%@ 保活=%@",
                (unsigned long)task,
                reason ?: @"webhook",
                TweakFixAppStateDescription(),
                TweakFixKeepAliveStateDescription());
    return task;
}

static void TweakFixEndForwardBackgroundTask(UIBackgroundTaskIdentifier task, NSString *reason) {
    if (task == UIBackgroundTaskInvalid) {
        return;
    }
    [[UIApplication sharedApplication] endBackgroundTask:task];
    TweakFixLog(@"[Forward] 结束后台任务：%lu 原因=%@", (unsigned long)task, reason ?: @"webhook");
}

// =====================================================================
// 消息转发（Webhook）与本地发送 API
// ---------------------------------------------------------------------
// 1) 收到微信消息后，按“私聊默认转发 / 群聊仅白名单”规则 POST 到外部 Webhook
// 2) 插件内监听一个本地 HTTP 端口，外部可在 Wi-Fi 下用本机 IP 调用 /send
//    让当前微信号把文字/图片/视频发给指定联系人或群
// =====================================================================

static void TweakFixShowToast(NSString *text); // 实现在文件后部

static NSString *const kForwardEnabledKey   = @"TweakFixForwardEnabled";
static NSString *const kForwardWebhookKey   = @"TweakFixForwardWebhook";
static NSString *const kForwardPrivateKey   = @"TweakFixForwardPrivate";
static NSString *const kForwardGroupsKey    = @"TweakFixForwardGroups";
static NSString *const kLocalAPIEnabledKey  = @"TweakFixLocalAPIEnabled";
static NSString *const kLocalAPIPortKey     = @"TweakFixLocalAPIPort";
static NSString *const kLocalAPITokenKey    = @"TweakFixLocalAPIToken";
static NSString *const kLocalAPIIPKey       = @"TweakFixLocalAPIIP";
static NSString *const kForwardMaxMinutesKey = @"TweakFixForwardMaxMinutes";
static NSString *const kKeepAliveKey         = @"TweakFixKeepAliveEnabled";
static const NSInteger kDefaultLocalAPIPort = 8787;

#pragma mark - 配置读取

static BOOL ForwardEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kForwardEnabledKey] == nil) {
        return YES;
    }
    return [d boolForKey:kForwardEnabledKey];
}

static NSString *ForwardWebhook(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kForwardWebhookKey];
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

// 私聊消息默认转发
static BOOL ForwardPrivateEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kForwardPrivateKey] == nil) {
        return YES;
    }
    return [d boolForKey:kForwardPrivateKey];
}

// 只转发多少分钟以内的消息；0 = 不限制
static NSInteger ForwardMaxMinutes(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kForwardMaxMinutesKey] == nil) {
        return 10;
    }
    NSInteger minutes = [d integerForKey:kForwardMaxMinutesKey];
    if (minutes < 0) minutes = 0;
    return minutes;
}

// 微信后台常驻
static BOOL KeepAliveEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kKeepAliveKey] == nil) {
        return NO;
    }
    return [d boolForKey:kKeepAliveKey];
}

static NSArray<NSString *> *ForwardGroupWhitelist(void) {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:kForwardGroupsKey];
    if ([value isKindOfClass:[NSArray class]]) {
        return value;
    }
    return @[];
}

static void SetForwardGroupWhitelist(NSArray<NSString *> *groups) {
    [[NSUserDefaults standardUserDefaults] setObject:(groups ?: @[]) forKey:kForwardGroupsKey];
}

static BOOL LocalAPIEnabled(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kLocalAPIEnabledKey] == nil) {
        return YES;
    }
    return [d boolForKey:kLocalAPIEnabledKey];
}

static NSInteger LocalAPIPort(void) {
    NSInteger port = [[NSUserDefaults standardUserDefaults] integerForKey:kLocalAPIPortKey];
    if (port < 1024 || port > 65535) {
        return kDefaultLocalAPIPort;
    }
    return port;
}

static NSString *LocalAPIToken(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kLocalAPITokenKey];
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

static id TweakFixGetObject(id object, NSString *selectorName) {
    if (!object) {
        return nil;
    }
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}

// 手动指定的对外 IP（留空=自动探测 Wi-Fi 地址）
static BOOL TweakFixBoolFromObject(id object, NSString *selectorName) {
    if (!object) return NO;
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) return NO;
    Method method = class_getInstanceMethod([object class], sel);
    if (!method) return NO;
    const char *type = method_getTypeEncoding(method);
    if (!type) return NO;
    char rt = type[0];
    while (rt == 'r' || rt == 'n' || rt == 'N' || rt == 'o' || rt == 'O' || rt == 'R' || rt == 'V') {
        type++;
        rt = type[0];
    }
    if (rt == 'c' || rt == 'C' || rt == 'B') {
        return ((BOOL (*)(id, SEL))objc_msgSend)(object, sel) ? YES : NO;
    }
    id value = ((id (*)(id, SEL))objc_msgSend)(object, sel);
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value boolValue];
    return NO;
}

static NSInteger TweakFixIntegerFromObject(id object, NSString *selectorName) {
    if (!object) return 0;
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) return 0;
    Method method = class_getInstanceMethod([object class], sel);
    if (!method) return 0;
    const char *type = method_getTypeEncoding(method);
    if (!type) return 0;
    char rt = type[0];
    while (rt == 'r' || rt == 'n' || rt == 'N' || rt == 'o' || rt == 'O' || rt == 'R' || rt == 'V') {
        type++;
        rt = type[0];
    }
    switch (rt) {
        case 'c': return ((char (*)(id, SEL))objc_msgSend)(object, sel);
        case 'C': return ((unsigned char (*)(id, SEL))objc_msgSend)(object, sel);
        case 's': return ((short (*)(id, SEL))objc_msgSend)(object, sel);
        case 'S': return ((unsigned short (*)(id, SEL))objc_msgSend)(object, sel);
        case 'i': return ((int (*)(id, SEL))objc_msgSend)(object, sel);
        case 'I': return ((unsigned int (*)(id, SEL))objc_msgSend)(object, sel);
        case 'l': return ((long (*)(id, SEL))objc_msgSend)(object, sel);
        case 'L': return ((unsigned long (*)(id, SEL))objc_msgSend)(object, sel);
        case 'q': return ((long long (*)(id, SEL))objc_msgSend)(object, sel);
        case 'Q': return ((unsigned long long (*)(id, SEL))objc_msgSend)(object, sel);
        case 'B': return ((bool (*)(id, SEL))objc_msgSend)(object, sel) ? 1 : 0;
        default: break;
    }
    id value = ((id (*)(id, SEL))objc_msgSend)(object, sel);
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value integerValue];
    return 0;
}

static NSString *TweakFixStringFromObject(id object, NSString *selectorName) {
    id value = TweakFixGetObject(object, selectorName);
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : nil;
}

static NSString *TweakFixIdStringFromObject(id object, NSString *selectorName) {
    id value = TweakFixGetObject(object, selectorName);
    if ([value isKindOfClass:[NSString class]]) return (NSString *)value;
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value stringValue];
    return nil;
}

static NSString *TweakFixSafeDescription(id object) {
    if (!object) return nil;
    @try {
        NSString *description = [object description];
        if (![description isKindOfClass:[NSString class]]) return nil;
        // 删除回调的 usr 可能是自定义会话对象，description 正是 wxid/会话名；
        // 过长或带换行/空格的 description 多半是调试输出，不拿来做保护 key。
        if (description.length == 0 || description.length > 128) return nil;
        NSCharacterSet *invalid = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        if ([description rangeOfCharacterFromSet:invalid].location != NSNotFound) return nil;
        if ([description containsString:@"<"] || [description containsString:@":"]) return nil;
        if ([description isEqualToString:@"(null)"]) return nil;
        return description;
    } @catch (NSException *exception) {
        return nil;
    }
}

static NSString *LocalAPIIPManual(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kLocalAPIIPKey];
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

#pragma mark - 运行时工具

static void TweakFixSetObject(id object, NSString *selectorName, id value) {
    if (!object) {
        return;
    }
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) {
        return;
    }
    ((void (*)(id, SEL, id))objc_msgSend)(object, sel, value);
}

#pragma mark - 拦截撤回

static NSString *TweakFixRevokeSafeCDATA(NSString *text) {
    if (text.length == 0) return text;
    // 内容写在 CDATA 里，普通 & < > 不需要转义；只需要拆开 CDATA 结束标记。
    return [text stringByReplacingOccurrencesOfString:@"]]>"
                                           withString:@"]]]]><![CDATA[>"];
}

// 撤回恢复逻辑需要提前拿到服务单例；实现在本文件后段。
static id TweakFixSchemeService(NSString *className);

static NSString *TweakFixRevokeTagValue(NSString *content, NSString *tag) {
    if (content.length == 0 || tag.length == 0) return nil;
    NSString *openTag = [NSString stringWithFormat:@"<%@>", tag];
    NSRange openRange = [content rangeOfString:openTag options:NSLiteralSearch];
    if (openRange.location == NSNotFound) return nil;
    NSUInteger bodyStart = NSMaxRange(openRange);
    if (bodyStart >= content.length) return nil;
    NSString *closeTag = [NSString stringWithFormat:@"</%@>", tag];
    NSRange closeRange = [content rangeOfString:closeTag
                                        options:NSLiteralSearch
                                          range:NSMakeRange(bodyStart, content.length - bodyStart)];
    if (closeRange.location == NSNotFound) return nil;
    NSString *value = [content substringWithRange:NSMakeRange(bodyStart, closeRange.location - bodyStart)];
    return value.length > 0 ? value : nil;
}

// 参考微信小布丁：撤回原始流程会从本地删除原消息。原始流程前先用 XML 里的 session/msgid
// 把原消息对象取出来，原始流程后再 AddLocalMsg 写回；不伪造、不改动任何消息 ID。
// 新版本微信里 CMessageMgr 可能已弃用/改名，这里按 selector 能力动态定位消息管理器。
// 新版实现不再写回/伪造消息，只在收到撤回系统消息后的短时间内保护对应原消息，
// 让 MessageRevokeMgr 自己插入提示，但拦截 CMessageMgr 的本地删除动作。
static NSLock *gTweakFixRevokeDeleteLock = nil;
static NSMutableDictionary<NSString *, NSDate *> *gTweakFixRevokeProtectedKeys = nil;
static NSMutableSet<NSValue *> *gTweakFixRevokeProtectedPointers = nil;

// 点击撤回提示时用于定位原消息：记录 XML 里的 session/msgid/newmsgid。
static NSLock *gTweakFixRevokeJumpLock = nil;
static NSMutableArray<NSDictionary *> *gTweakFixRevokeJumpEntries = nil;

static void TweakFixRegisterRevokeDeleteProtection(id msgWrap) {
    if (!BlockRevokeEnabled() || !msgWrap) return;

    NSString *content = TweakFixStringFromObject(msgWrap, @"m_nsContent");
    NSString *session = TweakFixRevokeTagValue(content, @"session");
    NSString *msgid = TweakFixRevokeTagValue(content, @"msgid");
    NSString *newmsgid = TweakFixRevokeTagValue(content, @"newmsgid");

    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    if (session.length > 0 && msgid.length > 0) {
        [keys addObject:[NSString stringWithFormat:@"msg:%@:%@", session, msgid]];
    }
    if (newmsgid.length > 0) [keys addObject:[@"new:" stringByAppendingString:newmsgid]];

    // 删除 hook 实际从 wrap 上读到的是 svr:<server id> / session:<usr>。
    // XML 里的 msgid/newmsgid 就是撤回目标消息的 server id，必须同时注册成这两种 key。
    if (msgid.length > 0) [keys addObject:[NSString stringWithFormat:@"svr:%@", msgid]];
    if (newmsgid.length > 0) [keys addObject:[NSString stringWithFormat:@"svr:%@", newmsgid]];
    if (session.length > 0) [keys addObject:[NSString stringWithFormat:@"session:%@", session]];

    NSArray<NSString *> *idFields = @[@"m_nsMsgSvrId", @"m_nsMsgSvrID"];
    for (NSString *field in idFields) {
        NSString *value = TweakFixStringFromObject(msgWrap, field);
        if (value.length > 0) [keys addObject:[NSString stringWithFormat:@"svr:%@", value]];
    }
    NSArray<NSString *> *uintFields = @[@"m_ui64MesSvrID", @"m_ui64MesSvrId"];
    for (NSString *field in uintFields) {
        NSInteger value = TweakFixIntegerFromObject(msgWrap, field);
        if (value > 0) [keys addObject:[NSString stringWithFormat:@"svr:%ld", (long)value]];
    }

    if (!gTweakFixRevokeDeleteLock) gTweakFixRevokeDeleteLock = [NSLock new];
    if (!gTweakFixRevokeProtectedKeys) gTweakFixRevokeProtectedKeys = [NSMutableDictionary dictionary];
    if (!gTweakFixRevokeProtectedPointers) gTweakFixRevokeProtectedPointers = [NSMutableSet set];

    NSDate *now = [NSDate date];
    [gTweakFixRevokeDeleteLock lock];
    for (NSString *key in keys) {
        gTweakFixRevokeProtectedKeys[key] = now;
    }
    [gTweakFixRevokeProtectedPointers addObject:[NSValue valueWithPointer:(__bridge const void *)msgWrap]];
    [gTweakFixRevokeDeleteLock unlock];

    TweakFixLog(@"[Revoke] 已注册删除保护：keys=%@ session=%@ msgid=%@ newmsgid=%@",
                keys, session ?: @"(empty)", msgid ?: @"(empty)", newmsgid ?: @"(empty)");
}

static void TweakFixRegisterRevokeJumpEntry(id msgWrap) {
    if (!BlockRevokeEnabled() || !msgWrap) return;

    NSString *content = TweakFixStringFromObject(msgWrap, @"m_nsContent");
    NSString *session = TweakFixRevokeTagValue(content, @"session");
    NSString *msgid = TweakFixRevokeTagValue(content, @"msgid");
    NSString *newmsgid = TweakFixRevokeTagValue(content, @"newmsgid");
    if (msgid.length == 0 && newmsgid.length == 0) {
        TweakFixLog(@"[Revoke][Jump] 跳过记录：msgid/newmsgid 都为空");
        return;
    }

    if (!gTweakFixRevokeJumpLock) gTweakFixRevokeJumpLock = [NSLock new];
    if (!gTweakFixRevokeJumpEntries) gTweakFixRevokeJumpEntries = [NSMutableArray array];

    NSDictionary *entry = @{
        @"session": session ?: @"",
        @"msgid": msgid ?: @"",
        @"newmsgid": newmsgid ?: @"",
        @"tip": BlockRevokeTipText() ?: @"",
        @"time": [NSDate date],
    };
    [gTweakFixRevokeJumpLock lock];
    [gTweakFixRevokeJumpEntries insertObject:entry atIndex:0];
    while (gTweakFixRevokeJumpEntries.count > 200) {
        [gTweakFixRevokeJumpEntries removeLastObject];
    }
    [gTweakFixRevokeJumpLock unlock];

    TweakFixLog(@"[Revoke][Jump] 已记录跳转信息 session=%@ msgid=%@ newmsgid=%@ tip=%@",
                session ?: @"(empty)", msgid ?: @"(empty)", newmsgid ?: @"(empty)", BlockRevokeTipText() ?: @"(default)");
}

static BOOL TweakFixRevokeShouldProtectDelete(id wrap, id usr, NSString *selector) {
    if (!BlockRevokeEnabled() || !wrap) return NO;
    if (!gTweakFixRevokeDeleteLock || !gTweakFixRevokeProtectedKeys) return NO;

    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    NSString *session = TweakFixStringFromObject(usr, @"m_nsUsrName");
    if (session.length == 0) session = TweakFixStringFromObject(usr, @"userName");
    NSString *usrDirect = nil;
    if ([usr isKindOfClass:[NSString class]]) {
        usrDirect = (NSString *)usr;
    }
    if (session.length == 0 && [usr isKindOfClass:[NSString class]]) session = (NSString *)usr;
    if (session.length == 0) session = TweakFixSafeDescription(usr);
    if (session.length == 0) session = usrDirect;

    NSString *target = TweakFixStringFromObject(wrap, @"m_nsToUsr");
    NSString *from = TweakFixStringFromObject(wrap, @"m_nsFromUsr");
    NSString *room = TweakFixStringFromObject(wrap, @"m_nsChatRoomUserName");
    NSString *real = TweakFixStringFromObject(wrap, @"m_nsRealChatUsr");
    for (NSString *value in @[session, target, from, room, real]) {
        if (value.length > 0) [keys addObject:[NSString stringWithFormat:@"session:%@", value]];
    }
    // usr 本身是 NSString 时直接按会话名生成保护 key；上一次真机日志出现
    // usr=cuiyanchao18/__NSCFString 但 keys=()，这里显式兜底并打印来源。
    if (usrDirect.length > 0) {
        NSString *directKey = [NSString stringWithFormat:@"session:%@", usrDirect];
        if (![keys containsObject:directKey]) [keys addObject:directKey];
    }

    NSArray<NSString *> *idFields = @[@"m_nsMsgSvrId", @"m_nsMsgSvrID"];
    for (NSString *field in idFields) {
        NSString *value = TweakFixStringFromObject(wrap, field);
        if (value.length > 0) [keys addObject:[NSString stringWithFormat:@"svr:%@", value]];
    }
    NSArray<NSString *> *uintFields = @[@"m_ui64MesSvrID", @"m_ui64MesSvrId"];
    for (NSString *field in uintFields) {
        NSInteger value = TweakFixIntegerFromObject(wrap, field);
        if (value > 0) [keys addObject:[NSString stringWithFormat:@"svr:%ld", (long)value]];
    }

    BOOL matched = NO;
    NSDate *now = [NSDate date];
    NSValue *pointer = [NSValue valueWithPointer:(__bridge const void *)wrap];
    [gTweakFixRevokeDeleteLock lock];
    for (NSString *key in [gTweakFixRevokeProtectedKeys copy]) {
        NSDate *created = gTweakFixRevokeProtectedKeys[key];
        if (!created || [now timeIntervalSinceDate:created] > 10.0) {
            [gTweakFixRevokeProtectedKeys removeObjectForKey:key];
        }
    }
    if ([gTweakFixRevokeProtectedPointers containsObject:pointer]) matched = YES;
    if (!matched) {
        for (NSString *key in keys) {
            if (gTweakFixRevokeProtectedKeys[key]) {
                matched = YES;
                break;
            }
        }
    }
    [gTweakFixRevokeDeleteLock unlock];

    TweakFixLog(@"[Revoke][Del] build=97 selector=%@ usr=%@ usrClass=%@ usrDirect=%@ wrap=%@ keys=%@ protectedCount=%lu matched=%@",
                selector ?: @"(unknown)",
                usr ?: @"(nil)",
                usr ? NSStringFromClass([usr class]) ?: @"?" : @"(nil)",
                usrDirect ?: @"(nil)",
                NSStringFromClass([wrap class]) ?: @"?",
                keys,
                (unsigned long)gTweakFixRevokeProtectedKeys.count,
                matched ? @"YES" : @"NO");

    if (matched) {
        TweakFixLog(@"[Revoke] 已阻止本地删除：%@ wrap=%@ selector=%@", usr ?: @"(nil)", NSStringFromClass([wrap class]) ?: @"?", selector ?: @"(unknown)");
    }
    return matched;
}

// 拦截撤回只改写系统提示内容，不修改消息 ID、不干预微信的消息删除/替换流程。
// 修改 msgWrap 的身份字段会让微信后续按错误 ID 查库，是上一版闪退的直接原因。
static void TweakFixHandleRevokeMessage(id msgWrap) {
    if (!BlockRevokeEnabled()) return;

    NSString *content = TweakFixStringFromObject(msgWrap, @"m_nsContent");
    if (content.length == 0) {
        TweakFixLog(@"[Revoke] m_nsContent 为空，跳过");
        return;
    }

    NSString *newContent = content;

    NSString *customTip = BlockRevokeTipText();
    if (customTip.length > 0) {
        NSString *safeTip = TweakFixRevokeSafeCDATA(customTip);
        NSString *replacement = [NSString stringWithFormat:@"<![CDATA[%@]]>", safeTip];
        NSString *openTag = @"<replacemsg>";
        NSString *closeTag = @"</replacemsg>";
        NSRange openRange = [newContent rangeOfString:openTag];
        if (openRange.location != NSNotFound) {
            NSUInteger bodyStart = NSMaxRange(openRange);
            NSRange closeRange = [newContent rangeOfString:closeTag options:0 range:NSMakeRange(bodyStart, newContent.length - bodyStart)];
            if (closeRange.location != NSNotFound) {
                NSMutableString *mutableContent = [newContent mutableCopy];
                [mutableContent replaceCharactersInRange:NSMakeRange(bodyStart, closeRange.location - bodyStart) withString:replacement];
                newContent = mutableContent;
                TweakFixLog(@"[Revoke] 自定义提示已写入：%@", customTip);
            } else {
                TweakFixLog(@"[Revoke] 未找到 replacemsg 结束标签，保留默认提示");
            }
        } else {
            // 某些版本把提示放在 sysmsg 的属性里，兜底直接整体替换提示节点。
            NSString *withTag = [NSString stringWithFormat:@"<replacemsg><![CDATA[%@]]></replacemsg>", safeTip];
            newContent = [newContent stringByAppendingString:withTag];
            TweakFixLog(@"[Revoke] 未找到 replacemsg，已追加自定义提示节点");
        }
    } else {
        TweakFixLog(@"[Revoke] 自定义提示为空，保留微信默认提示");
    }

    if (![newContent isEqualToString:content]) {
        if ([msgWrap respondsToSelector:NSSelectorFromString(@"setM_nsContent:")]) {
            TweakFixSetObject(msgWrap, @"setM_nsContent:", newContent);
        } else {
            @try {
                [msgWrap setValue:newContent forKey:@"m_nsContent"];
            } @catch (NSException *exception) {
                TweakFixLog(@"[Revoke] 写入内容失败：%@", exception.reason);
                return;
            }
        }
        TweakFixLog(@"[Revoke] 改写后内容=%.240@", newContent);
    } else {
        TweakFixLog(@"[Revoke] 内容未发生变化：%.240@", content);
    }
}

static void TweakFixSetUInt(id object, NSString *selectorName, unsigned int value) {
    if (!object) {
        return;
    }
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) {
        return;
    }
    ((void (*)(id, SEL, unsigned int))objc_msgSend)(object, sel, value);
}

static unsigned int TweakFixGetUInt(id object, NSString *selectorName) {
    if (!object) {
        return 0;
    }
    SEL sel = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:sel]) {
        return 0;
    }
    return ((unsigned int (*)(id, SEL))objc_msgSend)(object, sel);
}

static id TweakFixService(NSString *className) {
    Class cls = NSClassFromString(className);
    if (!cls) {
        return nil;
    }
    Class centerCls = NSClassFromString(@"MMServiceCenter");
    if (centerCls) {
        SEL centerSel = NSSelectorFromString(@"defaultCenter");
        if ([centerCls respondsToSelector:centerSel]) {
            id center = ((id (*)(id, SEL))objc_msgSend)(centerCls, centerSel);
            SEL getSel = NSSelectorFromString(@"getService:");
            if (center && [center respondsToSelector:getSel]) {
                return ((id (*)(id, SEL, Class))objc_msgSend)(center, getSel, cls);
            }
        }
    }
    SEL sharedSel = NSSelectorFromString(@"sharedInstance");
    if ([cls respondsToSelector:sharedSel]) {
        return ((id (*)(id, SEL))objc_msgSend)(cls, sharedSel);
    }
    return nil;
}

// 当前登录账号 wxid
static NSString *TweakFixCurrentWxid(void) {
    Class settingCls = NSClassFromString(@"SettingUtil");
    if (settingCls) {
        SEL curSel = NSSelectorFromString(@"getCurUsrName");
        if ([settingCls respondsToSelector:curSel]) {
            id value = ((id (*)(id, SEL))objc_msgSend)(settingCls, curSel);
            if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
                return value;
            }
        }
        SEL localSel = NSSelectorFromString(@"getLocalUsrName:");
        if ([settingCls respondsToSelector:localSel]) {
            id value = ((id (*)(id, SEL, int))objc_msgSend)(settingCls, localSel, 0);
            if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
                return value;
            }
        }
    }
    return @"";
}

static NSString *TweakFixMsgTypeName(NSInteger code) {
    switch (code) {
        case 1: return @"text";
        case 3: return @"image";
        case 34: return @"voice";
        case 37: return @"friend_request";
        case 42: return @"card";
        case 43: return @"video";
        case 47: return @"sticker";
        case 48: return @"location";
        case 49: return @"app";
        case 50: return @"voip";
        case 10000: return @"system";
        case 10002: return @"sys_notice";
        default: return [NSString stringWithFormat:@"type_%ld", (long)code];
    }
}

#pragma mark - 主动发送消息

// 统一的 CMessageWrap 构造（文字/图片等基础字段）
static id TweakFixMakeMessageWrap(NSInteger msgType, NSString *toUser, NSString *content) {
    Class wrapCls = NSClassFromString(@"CMessageWrap");
    if (!wrapCls) {
        return nil;
    }
    SEL initSel = NSSelectorFromString(@"initWithMsgType:");
    id wrap = nil;
    if ([wrapCls instancesRespondToSelector:initSel]) {
        wrap = ((id (*)(id, SEL, long long))objc_msgSend)([wrapCls alloc], initSel, (long long)msgType);
    } else {
        wrap = [[wrapCls alloc] init];
        TweakFixSetUInt(wrap, @"setM_uiMessageType:", (unsigned int)msgType);
    }
    if (!wrap) {
        return nil;
    }
    NSString *selfId = TweakFixCurrentWxid();
    if (selfId.length > 0) {
        TweakFixSetObject(wrap, @"setM_nsFromUsr:", selfId);
    }
    TweakFixSetObject(wrap, @"setM_nsToUsr:", toUser ?: @"");
    TweakFixSetObject(wrap, @"setM_nsContent:", content ?: @"");
    TweakFixSetUInt(wrap, @"setM_uiCreateTime:", (unsigned int)[[NSDate date] timeIntervalSince1970]);
    // 1 = 发送中/本地已创建，微信会走正常发送队列
    TweakFixSetUInt(wrap, @"setM_uiStatus:", 1);
    return wrap;
}

static BOOL TweakFixAddMessageWrapToSend(id wrap, NSString *toUser) {
    if (!wrap || toUser.length == 0) {
        return NO;
    }
    id mgr = TweakFixService(@"CMessageMgr");
    SEL sel = NSSelectorFromString(@"AddMsg:MsgWrap:");
    if (!mgr || ![mgr respondsToSelector:sel]) {
        TweakFixLog(@"[Forward] CMessageMgr AddMsg:MsgWrap: 不可用");
        return NO;
    }
    ((void (*)(id, SEL, id, id))objc_msgSend)(mgr, sel, toUser, wrap);
    return YES;
}

// 记录最近一次发送过程，供 /status 远程排查
static NSString *gTweakFixLastSendDetail = @"(none)";
static NSMutableArray<NSString *> *gTweakFixSendTrace = nil;
// 最近一次出现在聊天界面的逻辑控制器（自带会话上下文），用于发送图片时复用
static __weak id gTweakFixLastLogicController = nil;
// 表情发送专用：只在真实点击自定义表情时捕获，避免裸构造控制器触发闪退
static __weak id gTweakFixLastEmoticonLogicController = nil;
static void TweakFixNoteSend(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *message = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    gTweakFixLastSendDetail = message ?: @"";
    TweakFixLog(@"[Forward] %@", gTweakFixLastSendDetail);
    if (!gTweakFixSendTrace) {
        gTweakFixSendTrace = [NSMutableArray array];
    }
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:[NSDate date]], gTweakFixLastSendDetail];
    [gTweakFixSendTrace addObject:line];
    while (gTweakFixSendTrace.count > 8) {
        [gTweakFixSendTrace removeObjectAtIndex:0];
    }
}

// 语音诊断：落盘保存，微信重启/崩溃也不会丢
static void TweakFixVoiceDiag(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *message = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [formatter stringFromDate:[NSDate date]], message];
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *file = [dir stringByAppendingPathComponent:@"TweakFix_voice.log"];
    NSData *existing = [NSData dataWithContentsOfFile:file] ?: [NSData data];
    NSMutableData *buf = [existing mutableCopy];
    if (buf.length > 16 * 1024) {
        [buf setData:[buf subdataWithRange:NSMakeRange(buf.length - 8 * 1024, 8 * 1024)]];
    }
    [buf appendData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [buf writeToFile:file atomically:YES];
    TweakFixNoteSend(@"%@", message);
}

// 图片：FormImageMsg 生成消息 → AddMsg + StartUploadImageMsg 走微信上传
// 文字消息：CMessageWrap + AddMsg（微信自身发送队列）
static BOOL TweakFixSendTextMessage(NSString *toUser, NSString *text) {
    if (toUser.length == 0 || text.length == 0) {
        return NO;
    }
    id wrap = TweakFixMakeMessageWrap(1, toUser, text);
    BOOL ok = TweakFixAddMessageWrapToSend(wrap, toUser);
    TweakFixLog(@"[Forward] 发送文字 -> %@ : %@ (%@)", toUser, text, ok ? @"已提交" : @"失败");
    TweakFixNoteSend(@"文字消息%@：%@", ok ? @"已提交" : @"提交失败", text);
    return ok;
}

static BOOL TweakFixSendFileAtPath(NSString *toUser, NSString *path);

static id TweakFixFetchLastImageMsg(NSString *toUser) {
    id m = TweakFixService(@"CMessageMgr");
    SEL sel = NSSelectorFromString(@"GetLastImageMsg:");
    if (!m || ![m respondsToSelector:sel]) {
        return nil;
    }
    @try {
        return ((id (*)(id, SEL, id))objc_msgSend)(m, sel, toUser);
    } @catch (NSException *e) {
        return nil;
    }
}

static BOOL TweakFixTriggerImageUpload(id wrap) {
    id m = TweakFixService(@"CMessageMgr");
    SEL sel = NSSelectorFromString(@"StartUploadImageMsg:MsgWrap:");
    if (!m || !wrap) {
        return NO;
    }
    @try {
        ((void (*)(id, SEL, id, id))objc_msgSend)(m, sel, nil, wrap);
        return YES;
    } @catch (NSException *e) {
        TweakFixLog(@"[Send] StartUploadImageMsg 异常：%@", e.reason);
        return NO;
    }
}

static BOOL TweakFixSendImageAtPath(NSString *toUser, NSString *path, NSData *data) {
    if (toUser.length == 0 || path.length == 0) {
        TweakFixNoteSend(@"图片发送中止：toUser 或 path 为空");
        return NO;
    }
    UIImage *image = [UIImage imageWithContentsOfFile:path];
    if (!image) {
        image = [UIImage imageWithData:data];
    }
    if (!image || data.length == 0) {
        TweakFixNoteSend(@"图片解码失败：%@", path.lastPathComponent);
        return TweakFixSendFileAtPath(toUser, path);
    }

    // 参考 wechat-ai-chat-analysis：WeixinContentLogicController 表单 + AddMsg:(收件人, wrap)
    Class wxLogicCls = NSClassFromString(@"WeixinContentLogicController");
    id wxMgr = TweakFixService(@"CMessageMgr");
    if (wxLogicCls && wxMgr) {
        @try {
            id wl = [[wxLogicCls alloc] init];
            SEL fSel = NSSelectorFromString(@"FormImageMsg:withImage:withData:");
            id wWrap = nil;
            if ([wl respondsToSelector:fSel]) {
                wWrap = ((id (*)(id, SEL, id, id, id))objc_msgSend)(wl, fSel, toUser, image, data);
            }
            if (wWrap) {
                id ext = ((id (*)(id, SEL))objc_msgSend)(wWrap, NSSelectorFromString(@"m_extendInfoWithMsgType"));
                SEL imgSel = NSSelectorFromString(@"setImage:withData:isOriginImage:");
                if (ext && [ext respondsToSelector:imgSel]) {
                    ((void (*)(id, SEL, id, id, BOOL))objc_msgSend)(ext, imgSel, image, data, YES);
                }
                SEL aSel = NSSelectorFromString(@"AddMsg:MsgWrap:");
                if ([wxMgr respondsToSelector:aSel]) {
                    ((void (*)(id, SEL, id, id))objc_msgSend)(wxMgr, aSel, toUser, wWrap);
                    TweakFixNoteSend(@"参考实现：FormImageMsg + AddMsg(to,wrap)：to=%@", [wWrap valueForKey:@"m_nsToUsr"] ?: @"?");
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        id last = TweakFixFetchLastImageMsg(toUser);
                        unsigned lid = last ? (unsigned)TweakFixGetUInt(last, @"m_uiMesLocalID") : 0;
                        NSString *lto = last ? ([last valueForKey:@"m_nsToUsr"] ?: @"") : @"";
                        TweakFixNoteSend(@"参考实现复核：localID=%u to=%@", lid, lto.length ? lto : @"无");
                        if (last && lid != 0 && [lto isEqualToString:toUser]) {
                            if (TweakFixTriggerImageUpload(last)) {
                                TweakFixNoteSend(@"图片已入库并触发上传：localID=%u", lid);
                            }
                        }
                    });
                    return YES;
                }
            } else {
                TweakFixNoteSend(@"参考实现：FormImageMsg 返回 nil，转入原有链路");
            }
        } @catch (NSException *e) {
            TweakFixNoteSend(@"参考实现异常：%@，转入原有链路", e.reason);
        }
    }
    Class logicCls = NSClassFromString(@"BaseMsgContentLogicController");
    if (!logicCls) {
        TweakFixNoteSend(@"BaseMsgContentLogicController 不存在，回退文件消息");
        return TweakFixSendFileAtPath(toUser, path);
    }

    @try {
        // 优先用最近打开过的聊天控制器（自带会话上下文），其次查管理器缓存，最后 alloc/init
        id logic = gTweakFixLastLogicController;
        BOOL realLogic __attribute__((unused)) = (logic != nil);
        id contactMgr = TweakFixService(@"CContactMgr");
        SEL contactSel = NSSelectorFromString(@"getContactByName:");
        id contact = (contactMgr && [contactMgr respondsToSelector:contactSel])
            ? ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, contactSel, toUser) : nil;
        if (!contact && contactMgr) {
            SEL fbSel = NSSelectorFromString(@"getContactByNameFromDB:");
            if ([contactMgr respondsToSelector:fbSel]) {
                @try { contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, fbSel, toUser); } @catch (NSException *e) { contact = nil; }
            }
            if (!contact && [contactMgr respondsToSelector:NSSelectorFromString(@"getContactByNameFromCache:")]) {
                @try { contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, NSSelectorFromString(@"getContactByNameFromCache:"), toUser); } @catch (NSException *e) { contact = nil; }
            }
        }
        id logicMgr = TweakFixService(@"MMMsgLogicManager");
        TweakFixNoteSend(@"联系人=%@ 逻辑管理器=%@", contact ? NSStringFromClass([contact class]) : @"无", logicMgr ? @"有" : @"无");
        if (logicMgr && contact) {
            SEL cacheSel = NSSelectorFromString(@"GetLogicControllerFromCacheWithContact:");
            if ([logicMgr respondsToSelector:cacheSel]) {
                logic = ((id (*)(id, SEL, id))objc_msgSend)(logicMgr, cacheSel, contact);
            }
            if (!logic) {
                SEL getSel = NSSelectorFromString(@"GetLogicController:");
                if ([logicMgr respondsToSelector:getSel]) {
                    @try {
                        logic = ((id (*)(id, SEL, id))objc_msgSend)(logicMgr, getSel, contact);
                    } @catch (NSException *e) {
                        logic = nil;
                    }
                }
            }
        }
        if (logic) {
            TweakFixNoteSend(@"复用聊天控制器（%@）", toUser);
        }
        if (!logic && logicMgr && contact) {
            SEL genSel = NSSelectorFromString(@"GenOtherBaseMsgControllerByContact:searchScene:extraInfo:");
            if ([logicMgr respondsToSelector:genSel]) {
                @try {
                    id gen = ((id (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(logicMgr, genSel, contact, (NSUInteger)0, nil);
                    if (gen) {
                        logic = gen;
                        TweakFixNoteSend(@"用 GenOtherBaseMsgController 生成会话控制器（%@）", NSStringFromClass([gen class]));
                    }
                } @catch (NSException *e) {
                    TweakFixNoteSend(@"GenOtherBaseMsgController 异常：%@", e.reason);
                }
            }
        }
        if (!logic) {
            Class useCls = logicCls;
            if (logicMgr && contact) {
                SEL clsSel = NSSelectorFromString(@"GetLogicClassByContact:");
                if ([logicMgr respondsToSelector:clsSel]) {
                    @try {
                        Class c = ((Class (*)(id, SEL, id))objc_msgSend)(logicMgr, clsSel, contact);
                        if (c) {
                            useCls = c;
                        }
                    } @catch (NSException *e) {}
                }
            }
            logic = [[useCls alloc] init];
            TweakFixNoteSend(@"未捕获聊天控制器，改用新建实例（%@）", NSStringFromClass(useCls));
        }
        // 脱离聊天上下文时控制器没有会话名，FormImageMsg 会直接返回 nil
        TweakFixSetObject(logic, @"setM_nsChatName:", toUser);
        TweakFixSetObject(logic, @"setM_nsToUsr:", toUser);
        SEL chatSel = NSSelectorFromString(@"getChatName");
        if ([logic respondsToSelector:chatSel]) {
            id cn = nil;
            @try { cn = ((id (*)(id, SEL))objc_msgSend)(logic, chatSel); } @catch (NSException *e) { cn = nil; }
            TweakFixNoteSend(@"控制器上下文：chatName=%@ toUsr=%@", cn ?: @"nil", [logic valueForKey:@"m_nsToUsr"] ?: @"nil");
        }
        SEL canSel = NSSelectorFromString(@"CanSendImageMsg:");
        if ([logic respondsToSelector:canSel]) {
            BOOL can = NO;
            @try { can = ((BOOL (*)(id, SEL, id))objc_msgSend)(logic, canSel, toUser); } @catch (NSException *e) { can = NO; }
            TweakFixNoteSend(@"CanSendImageMsg(%@)=%d", toUser, can ? 1 : 0);
        }
        SEL formSel = NSSelectorFromString(@"FormImageMsg:withImage:withData:");
        id wrap = nil;
        if ([logic respondsToSelector:formSel]) {
            wrap = ((id (*)(id, SEL, id, id, id))objc_msgSend)(logic, formSel, toUser, image, data);
        }
        if (!wrap) {
            SEL formSel2 = NSSelectorFromString(@"FormImageMsg:withImage:");
            if ([logic respondsToSelector:formSel2]) {
                wrap = ((id (*)(id, SEL, id, id))objc_msgSend)(logic, formSel2, toUser, image);
            }
        }
        if (wrap) {
            SEL adjSel = NSSelectorFromString(@"AdjustMsgFromToUserWithChatName:MsgWrap:");
            if ([logic respondsToSelector:adjSel]) {
                ((void (*)(id, SEL, id, id))objc_msgSend)(logic, adjSel, toUser, wrap);
                TweakFixNoteSend(@"wrap 已按会话名修正：to=%@", [wrap valueForKey:@"m_nsToUsr"] ?: @"?");
            }
            SEL simSel = NSSelectorFromString(@"SendImageMessage:withData:ImageInfo:");
            if ([logic respondsToSelector:simSel]) {
                @try {
                    ((void (*)(id, SEL, id, id, id))objc_msgSend)(logic, simSel, image, data, nil);
                    TweakFixNoteSend(@"尝试 SendImageMessage(image,data,nil)：chatName=%@", [logic valueForKey:@"m_nsChatName"] ?: @"?");
                } @catch (NSException *e) {
                    TweakFixNoteSend(@"SendImageMessage 异常：%@", e.reason);
                }
            }
            SEL sendWrapSel = NSSelectorFromString(@"SendMessageWrap:");
            if ([logic respondsToSelector:sendWrapSel]) {
                @try {
                    ((void (*)(id, SEL, id))objc_msgSend)(logic, sendWrapSel, wrap);
                    TweakFixNoteSend(@"已用会话控制器发送 wrap：to=%@", [wrap valueForKey:@"m_nsToUsr"] ?: @"?");
                } @catch (NSException *e) {
                    TweakFixNoteSend(@"SendMessageWrap 异常：%@", e.reason);
                }
            } else {
                TweakFixNoteSend(@"控制器缺 SendMessageWrap:，稍后走 AddMsg 兜底");
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                id last = TweakFixFetchLastImageMsg(toUser);
                unsigned lidWrap = (unsigned)TweakFixGetUInt(wrap, @"m_uiMesLocalID");
                unsigned lidLast = last ? (unsigned)TweakFixGetUInt(last, @"m_uiMesLocalID") : 0;
                TweakFixNoteSend(@"图片复核：wrap.localID=%u 会话末条.localID=%u to=%@",
                           lidWrap, lidLast, last ? ([last valueForKey:@"m_nsToUsr"] ?: @"?") : @"无");
                NSString *lastTo = last ? ([last valueForKey:@"m_nsToUsr"] ?: @"") : @"";
                if (last && lidLast != 0 && [lastTo isEqualToString:toUser]) {
                    TweakFixNoteSend(@"图片已入库且收件人正确：localID=%u", lidLast);
                    return;
                }
                if (last && lidLast != 0) {
                    if (TweakFixTriggerImageUpload(last)) {
                        TweakFixNoteSend(@"已触发图片上传（localID=%u）", lidLast);
                    }
                    return;
                }
                id mgr = TweakFixService(@"CMessageMgr");
                SEL addSel = NSSelectorFromString(@"AddMsg:MsgWrap:");
                if (mgr && [mgr respondsToSelector:addSel]) {
                    ((void (*)(id, SEL, id, id))objc_msgSend)(mgr, addSel, wrap, nil);
                    TweakFixNoteSend(@"入库尝试A（AddMsg:wrap,nil）");
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (TweakFixGetUInt(wrap, @"m_uiMesLocalID") == 0) {
                            ((void (*)(id, SEL, id, id))objc_msgSend)(mgr, addSel, nil, wrap);
                            TweakFixNoteSend(@"入库尝试B（AddMsg:nil,wrap）");
                        }
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            unsigned l2 = (unsigned)TweakFixGetUInt(wrap, @"m_uiMesLocalID");
                            TweakFixNoteSend(@"入库结果：localID=%u to=%@", l2, [wrap valueForKey:@"m_nsToUsr"] ?: @"?");
                            if (TweakFixTriggerImageUpload(wrap)) {
                                TweakFixNoteSend(@"已触发图片上传（wrap）");
                            }
                        });
                    });
                } else {
                    TweakFixNoteSend(@"AddMsg 不可用，图片无法入库");
                }
            });
            return YES;
        }
        if (!wrap) {
            SEL sendSel = NSSelectorFromString(@"SendImageMessage:withData:ImageInfo:");
            if ([logic respondsToSelector:sendSel]) {
                ((void (*)(id, SEL, id, id, id))objc_msgSend)(logic, sendSel, toUser, data, nil);
                TweakFixNoteSend(@"图片改走 SendImageMessage（%@×%@，%lu bytes）",
                           @(image.size.width), @(image.size.height), (unsigned long)data.length);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    id m = TweakFixService(@"CMessageMgr");
                    SEL lastSel = NSSelectorFromString(@"GetLastImageMsg:");
                    if (m && [m respondsToSelector:lastSel]) {
                        id last = ((id (*)(id, SEL, id))objc_msgSend)(m, lastSel, toUser);
                        if (last) {
                            TweakFixNoteSend(@"图片已建档：localID=%u to=%@",
                                       (unsigned)TweakFixGetUInt(last, @"m_uiMesLocalID"),
                                       [last valueForKey:@"m_nsToUsr"] ?: @"?");
                        } else {
                            TweakFixNoteSend(@"图片未建档：GetLastImageMsg 返回 nil");
                        }
                    }
                });
                return YES;
            }
        }
        if (!wrap) {
            TweakFixNoteSend(@"FormImageMsg 返回 nil（%@×%@），回退文件消息", @(image.size.width), @(image.size.height));
            return TweakFixSendFileAtPath(toUser, path);
        }
        TweakFixSetObject(wrap, @"setM_nsToUsr:", toUser);
        SEL adjustSel = NSSelectorFromString(@"AdjustMsgBeforeSendWithChatName:MsgWrap:");
        if ([logic respondsToSelector:adjustSel]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(logic, adjustSel, toUser, wrap);
        }
        BOOL added = TweakFixAddMessageWrapToSend(wrap, toUser);
        id mgr = TweakFixService(@"CMessageMgr");
        SEL uploadSel = NSSelectorFromString(@"StartUploadImageMsg:MsgWrap:");
        if (added && mgr && [mgr respondsToSelector:uploadSel]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(mgr, uploadSel, toUser, wrap);
            TweakFixNoteSend(@"图片已提交上传：%@（%lu bytes）", path.lastPathComponent, (unsigned long)data.length);
            return YES;
        }
        TweakFixNoteSend(@"图片链路不可用（added=%@ upload=%@），回退文件消息", added ? @"1" : @"0",
                   (mgr && [mgr respondsToSelector:uploadSel]) ? @"1" : @"0");
    } @catch (NSException *exception) {
        TweakFixNoteSend(@"图片发送异常：%@，回退文件消息", exception.reason);
    }
    return TweakFixSendFileAtPath(toUser, path);
}

// 任意音频 → 16k 单声道 PCM16
static NSData *TweakFixPCM16ForVoice(NSString *path) {
    @try {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
        NSError *error = nil;
        AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&error];
        if (!reader) return nil;
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
        if (!track) return nil;
        NSDictionary *settings = @{ AVFormatIDKey: @(kAudioFormatLinearPCM),
                                    AVLinearPCMBitDepthKey: @(16),
                                    AVLinearPCMIsFloatKey: @NO,
                                    AVLinearPCMIsBigEndianKey: @NO,
                                    AVNumberOfChannelsKey: @(1),
                                    AVSampleRateKey: @(16000) };
        AVAssetReaderTrackOutput *output = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:settings];
        output.alwaysCopiesSampleData = NO;
        if (![reader canAddOutput:output]) return nil;
        [reader addOutput:output];
        [reader startReading];
        NSMutableData *pcm = [NSMutableData data];
        while (reader.status == AVAssetReaderStatusReading) {
            CMSampleBufferRef sample = [output copyNextSampleBuffer];
            if (!sample) break;
            CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
            if (block) {
                size_t len = CMBlockBufferGetDataLength(block);
                unsigned char *bytes = (unsigned char *)malloc(len);
                if (bytes) {
                    CMBlockBufferCopyDataBytes(block, 0, len, bytes);
                    [pcm appendBytes:bytes length:len];
                    free(bytes);
                }
            }
            CFRelease(sample);
        }
        return (reader.status == AVAssetReaderStatusCompleted) ? pcm : nil;
    } @catch (NSException *exception) {
        return nil;
    }
}

// 用微信自带的 MJSilkCodec 把 PCM 编成 SILK（微信语音的原生格式）
static NSData *TweakFixSilkForVoice(NSString *path) {
    NSData *pcm = TweakFixPCM16ForVoice(path);
    if (pcm.length == 0) return nil;
    Class codec = NSClassFromString(@"MJSilkCodec");
    SEL encodeSel = NSSelectorFromString(@"encodeToSilkFromPCMData:");
    if (!codec || ![codec respondsToSelector:encodeSel]) return nil;
    @try {
        id silk = ((id (*)(id, SEL, id))objc_msgSend)(codec, encodeSel, pcm);
        return [silk isKindOfClass:[NSData class]] ? silk : nil;
    } @catch (NSException *exception) {
        return nil;
    }
}

// 语音：先转 SILK（微信原生语音格式），再 CMessageWrap(type 34) + RecordUploadCDNMgr 上传
static BOOL TweakFixSendVoiceAtPath(NSString *toUser, NSString *path, NSData *data) {
    if (toUser.length == 0 || data.length == 0) {
        TweakFixNoteSend(@"语音发送中止：数据为空");
        return NO;
    }
    double seconds = 0;
    @try {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
        seconds = CMTimeGetSeconds(asset.duration);
    } @catch (NSException *exception) {
        seconds = 0;
    }
    if (!isfinite(seconds) || seconds <= 0) {
        seconds = 1.0;
    }
    NSData *silk = TweakFixSilkForVoice(path);
    if (silk.length > 0) {
        data = silk;
        TweakFixNoteSend(@"语音已转 SILK：%@（%lu bytes）", path.lastPathComponent, (unsigned long)silk.length);
    } else {
        TweakFixNoteSend(@"语音 SILK 转码失败，按原始数据发送：%@", path.lastPathComponent);
    }
    id wrap = TweakFixMakeMessageWrap(34, toUser, @"");
    if (!wrap) {
        TweakFixNoteSend(@"语音消息包装创建失败，回退文件消息");
        return TweakFixSendFileAtPath(toUser, path);
    }
    // 校准自原生语音：voiceformat=4，且 content 必须是 <voicemsg .../> XML
    unsigned int voiceSeconds = (unsigned int)ceil(seconds);
    unsigned int voiceMS = voiceSeconds * 1000;
    Class appUtilCls = NSClassFromString(@"CAppUtil");
    SEL calcTimeSel = NSSelectorFromString(@"calcVoiceTime:VoiceFormat:");
    if (appUtilCls && [appUtilCls respondsToSelector:calcTimeSel] && data.length > 0) {
        @try {
            unsigned int calc = ((unsigned int (*)(id, SEL, id, unsigned int))objc_msgSend)(appUtilCls, calcTimeSel, data, 4);
            if (calc > 0) voiceMS = calc;
        } @catch (NSException *exception) {}
    }
    NSString *voiceXML = [NSString stringWithFormat:@"<msg><voicemsg voicelength=\"%u\" voiceformat=\"4\" forwardflag=\"0\" /></msg>", voiceMS];
    // 语音真实字段存在 CMessageWrap.m_extendInfoWithMsgType（CExtendInfoOfVoiceMsg）
    Class voiceExtCls = NSClassFromString(@"CExtendInfoOfVoiceMsg");
    if (voiceExtCls) {
        @try {
            id ext = [[voiceExtCls alloc] init];
            TweakFixSetUInt(ext, @"setM_uiVoiceFormat:", 4);
            TweakFixSetUInt(ext, @"setM_uiVoiceTime:", voiceSeconds);
            TweakFixSetUInt(ext, @"setM_uiVoiceEndFlag:", 1);
            TweakFixSetUInt(ext, @"setM_uiVoiceCancelFlag:", 0);
            TweakFixSetObject(ext, @"setM_dtVoice:", data);
            [wrap setValue:ext forKey:@"m_extendInfoWithMsgType"];
            TweakFixNoteSend(@"语音 extendInfo 已写入（fmt=%u，time=%u）", TweakFixGetUInt(ext, @"m_uiVoiceFormat"), TweakFixGetUInt(ext, @"m_uiVoiceTime"));
        } @catch (NSException *exception) {
            TweakFixNoteSend(@"语音 extendInfo 写入异常：%@", exception.reason);
        }
    }
    TweakFixSetObject(wrap, @"setM_dtVoice:", data);
    TweakFixSetUInt(wrap, @"setM_uiVoiceTime:", voiceSeconds);
    TweakFixSetUInt(wrap, @"setM_uiVoiceFormat:", 4);
    TweakFixSetUInt(wrap, @"setM_uiVoiceEndFlag:", 1);
    TweakFixSetUInt(wrap, @"setM_uiVoiceCancelFlag:", 0);
    TweakFixSetObject(wrap, @"setM_nsContent:", voiceXML);
    TweakFixNoteSend(@"语音消息已按原生格式构造（fmt=4，voicelength=%u）", voiceMS);
    id msgMgr = TweakFixService(@"CMessageMgr");
    // 原生发送顺序：AudioSender prepareSend → addMessageToDB → AddMsg
    id audioSender = TweakFixService(@"AudioSender");
    if (audioSender) {
        SEL prepSel2 = NSSelectorFromString(@"prepareSend:");
        if ([audioSender respondsToSelector:prepSel2]) {
            @try {
                BOOL prep = ((BOOL (*)(id, SEL, id))objc_msgSend)(audioSender, prepSel2, wrap);
                TweakFixNoteSend(@"语音 prepareSend 返回 %d", (int)prep);
            } @catch (NSException *exception) {
                TweakFixNoteSend(@"语音 prepareSend 异常：%@", exception.reason);
            }
        }
        SEL dbSel2 = NSSelectorFromString(@"addMessageToDB:");
        if ([audioSender respondsToSelector:dbSel2]) {
            @try {
                BOOL dbOK = ((BOOL (*)(id, SEL, id))objc_msgSend)(audioSender, dbSel2, wrap);
                TweakFixNoteSend(@"语音 addMessageToDB 返回 %d", (int)dbOK);
            } @catch (NSException *exception) {
                TweakFixNoteSend(@"语音 addMessageToDB 异常：%@", exception.reason);
            }
        }
    }
    BOOL added = NO;
    // 语音消息优先走微信原生的 AddRecordMsg:MsgWrap:（同时入库并挂上语音上传队列）
    SEL addRecordSel = NSSelectorFromString(@"AddRecordMsg:MsgWrap:");
    if (msgMgr && [msgMgr respondsToSelector:addRecordSel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(msgMgr, addRecordSel, toUser, wrap);
        added = TweakFixGetUInt(wrap, @"m_uiMesLocalID") > 0;
        TweakFixNoteSend(@"语音已由 AddRecordMsg 创建（localID=%u）", TweakFixGetUInt(wrap, @"m_uiMesLocalID"));
    }
    if (!added) {
        added = TweakFixAddMessageWrapToSend(wrap, toUser);
        TweakFixNoteSend(@"语音已由 AddMsg 创建（localID=%u）", TweakFixGetUInt(wrap, @"m_uiMesLocalID"));
    }
    // 上传管理器按 localID 去微信私有目录取语音文件，把所有候选路径都写一遍
    unsigned int localID = TweakFixGetUInt(wrap, @"m_uiMesLocalID");
    NSString *voiceSelfId = TweakFixCurrentWxid() ?: @"";
    NSString *docPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    Class utilCls = NSClassFromString(@"CUtility");
    NSMutableArray<NSString *> *voicePaths = [NSMutableArray array];
    if (utilCls && localID > 0 && docPath.length > 0) {
        NSArray<NSString *> *pathSels = @[ @"GetPathOfOriAudioMesForSend:LocalID:DocPath:",
                                           @"GetPathOfMesAudio:LocalID:DocPath:" ];
        for (NSString *name in pathSels) {
            SEL sel = NSSelectorFromString(name);
            if (![utilCls respondsToSelector:sel]) continue;
            @try {
                NSString *p = ((id (*)(id, SEL, id, unsigned int, id))objc_msgSend)(utilCls, sel, voiceSelfId, localID, docPath);
                if (p.length > 0) [voicePaths addObject:p];
            } @catch (NSException *exception) {}
        }
        SEL dirSel = NSSelectorFromString(@"GetPathOfMesAudioDir:");
        if ([utilCls respondsToSelector:dirSel]) {
            @try {
                NSString *dir = ((id (*)(id, SEL, id))objc_msgSend)(utilCls, dirSel, docPath);
                if (dir.length > 0) {
                    [voicePaths addObject:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%u.silk", localID]]];
                }
            } @catch (NSException *exception) {}
        }
    }
    NSMutableArray<NSString *> *written = [NSMutableArray array];
    for (NSString *p in voicePaths) {
        [[NSFileManager defaultManager] createDirectoryAtPath:[p stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
        if ([data writeToFile:p atomically:YES]) [written addObject:p.lastPathComponent];
    }
    if (written.count > 0) {
        TweakFixNoteSend(@"语音已落位：%@（localID=%u）", [written componentsJoinedByString:@" / "], localID);
    } else {
        TweakFixNoteSend(@"语音落位失败（localID=%u）", localID);
    }
    id mgr = nil;
    // m_oRecordUploadCDNMgr 是成员变量，没有 getter，只能走 KVC / ivar 直取
    if (msgMgr) {
        @try {
            mgr = [msgMgr valueForKey:@"m_oRecordUploadCDNMgr"];
        } @catch (NSException *exception) {
            mgr = nil;
        }
        if (!mgr) {
            mgr = TweakFixGetObject(msgMgr, @"recordUploadCDNMgr");
        }
        if (!mgr) {
            mgr = TweakFixGetObject(msgMgr, @"getRecordUploadCDNMgr");
        }
    }
    if (!mgr) {
        mgr = TweakFixService(@"RecordUploadCDNMgr");
    }
    // AudioSender 才是原生发送路径：先按它自己的文件名落盘，再按分片登记上传任务
    BOOL nativePartAdded = NO;
    id audioSnd = TweakFixService(@"AudioSender");
    if (audioSnd && localID > 0) {
        SEL realNameSel = NSSelectorFromString(@"getAudioFileName:");
        if ([audioSnd respondsToSelector:realNameSel]) {
            @try {
                NSString *realPath = ((id (*)(id, SEL, unsigned int))objc_msgSend)(audioSnd, realNameSel, localID);
                if (realPath.length > 0 && [realPath isKindOfClass:[NSString class]]) {
                    [[NSFileManager defaultManager] createDirectoryAtPath:[realPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
                    [data writeToFile:realPath atomically:YES];
                    TweakFixNoteSend(@"语音已写入原生文件名：%@", realPath.lastPathComponent);
                }
            } @catch (NSException *exception) {
                TweakFixNoteSend(@"getAudioFileName 异常：%@", exception.reason);
            }
        }
        id uploader = TweakFixService(@"UploadVoiceCDNMgr");
        if (!uploader) {
            @try {
                uploader = [audioSnd valueForKey:@"m_upload"];
            } @catch (NSException *exception) {
                uploader = nil;
            }
        }
        Class uploaderCls = object_getClass(uploader);
        BOOL uploaderIsClass = class_isMetaClass(uploaderCls);
        SEL addPartSel = NSSelectorFromString(@"AddNewPart:LocalID:n64SvrID:Offset:Len:VoiceTime:CreateTime:EndFlag:CancelFlag:VoiceFormat:ForwardFlag:msgSource:");
        BOOL canAddPart = (uploader && !uploaderIsClass && [uploader respondsToSelector:addPartSel]);
        TweakFixNoteSend(@"语音上传器=%@（类对象=%d，可AddNewPart=%d）",
                   uploader ? NSStringFromClass([uploader class]) : @"nil", (int)uploaderIsClass, (int)canAddPart);
        if (uploader && !uploaderIsClass && !canAddPart) {
            NSMutableArray<NSString *> *hits = [NSMutableArray array];
            Class c = [uploader class];
            for (int depth = 0; c && depth < 4; depth++) {
                unsigned int count = 0;
                Method *methods = class_copyMethodList(c, &count);
                for (unsigned int i = 0; i < count && hits.count < 12; i++) {
                    NSString *name = NSStringFromSelector(method_getName(methods[i]));
                    if ([name rangeOfString:@"Part"].location != NSNotFound ||
                        [name rangeOfString:@"Send"].location != NSNotFound ||
                        [name rangeOfString:@"Voice"].location != NSNotFound) {
                        [hits addObject:name];
                    }
                }
                if (methods) free(methods);
                c = class_getSuperclass(c);
            }
            TweakFixNoteSend(@"上传器方法：%@", [hits componentsJoinedByString:@" | "]);
        }
        if (canAddPart) {
            @try {
                unsigned int now = (unsigned int)[[NSDate date] timeIntervalSince1970];
                ((void (*)(id, SEL, id, unsigned int, long long, unsigned int, unsigned int, unsigned int, unsigned int, unsigned int, unsigned int, unsigned int, unsigned int, id))objc_msgSend)(
                    uploader, addPartSel, wrap, localID, 0LL, 0, (unsigned int)data.length,
                    voiceSeconds * 1000, now, 1, 0, 4, 0, @"");
                nativePartAdded = YES;
                TweakFixNoteSend(@"语音已登记上传分片（AddNewPart：%lu bytes）", (unsigned long)data.length);
                SEL startSendSel = NSSelectorFromString(@"startSend");
                if ([uploader respondsToSelector:startSendSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(uploader, startSendSel);
                    TweakFixNoteSend(@"语音已触发 startSend");
                }
            } @catch (NSException *exception) {
                TweakFixNoteSend(@"AddNewPart/startSend 异常：%@", exception.reason);
            }
        }
    }
    SEL uploadSel = NSSelectorFromString(@"StartUploadRecordMsg:");
    if (!nativePartAdded && added && mgr && [mgr respondsToSelector:uploadSel]) {
        // 让微信把语音消息与本地文件/数据库记录对齐后再上传
        SEL saveSel = NSSelectorFromString(@"SaveMesVoice:MsgWrap:");
        if ([msgMgr respondsToSelector:saveSel]) {
            @try {
                ((BOOL (*)(id, SEL, id, id))objc_msgSend)(msgMgr, saveSel, toUser, wrap);
            } @catch (NSException *exception) {}
        }
        ((void (*)(id, SEL, id))objc_msgSend)(mgr, uploadSel, wrap);
        TweakFixNoteSend(@"语音已提交上传：%@（%.1fs，%lu bytes）", path.lastPathComponent, seconds, (unsigned long)data.length);
        // 显式驱动队列（StartUploadRecordMsg 只是入队/标记）
        SEL checkSel = NSSelectorFromString(@"CheckCDNUploadMsgQueue");
        if ([mgr respondsToSelector:checkSel]) {
            ((void (*)(id, SEL))objc_msgSend)(mgr, checkSel);
            TweakFixNoteSend(@"语音已推动上传队列（CheckCDNUploadMsgQueue）");
        }
        SEL uploadDataSel = NSSelectorFromString(@"UploadRecordData");
        if ([mgr respondsToSelector:uploadDataSel]) {
            ((void (*)(id, SEL))objc_msgSend)(mgr, uploadDataSel);
            TweakFixNoteSend(@"语音已推动上传数据（UploadRecordData）");
        }
        return YES;
    }
    TweakFixNoteSend(@"语音上传链路不可用（added=%@，mgr=%@）", added ? @"1" : @"0", mgr ? @"1" : @"0");
    return TweakFixSendFileAtPath(toUser, path);
}

// 表情（GIF/动图）：CEmoticonMgr 生成表情消息 → CEmoticonUploadMgr 上传
static BOOL TweakFixSendStickerAtPath(NSString *toUser, NSString *path, NSData *data) {
    if (toUser.length == 0 || data.length == 0) {
        TweakFixNoteSend(@"表情发送中止：数据为空");
        return NO;
    }
    Class emoticonCls = NSClassFromString(@"CEmoticonMgr");
    SEL msgSel = NSSelectorFromString(@"emoticonMsgForImageData:errorMsg:");
    if (!emoticonCls || ![emoticonCls respondsToSelector:msgSel]) {
        TweakFixNoteSend(@"CEmoticonMgr 表情入口不可用，GIF 不回退静态图片");
        return NO;
    }
    // 先把 GIF 作为自定义表情入库，拿到带 MD5 的表情对象，再生成短 XML 的表情消息
    id emoticonOwner = TweakFixService(@"CEmoticonMgr");
    @try {
        if (!emoticonOwner) { emoticonOwner = [[emoticonCls alloc] init]; }
    } @catch (NSException *e) { emoticonOwner = nil; }
    id addWrap = nil;
    // 本地微信 arm64 二进制里实际存在的是 5 参版本；2 参 addEmoticonWrap 很可能是 id * 出参。
    SEL addSel = NSSelectorFromString(@"AddEmoticonWithData:addEmoticonWrap:extFlag:index:isSilently:");
    if (emoticonOwner && [emoticonOwner respondsToSelector:addSel]) {
        @try {
            Method addMethod = class_getInstanceMethod([emoticonOwner class], addSel);
            const char *enc = addMethod ? method_getTypeEncoding(addMethod) : NULL;
            BOOL outParam = NO;
            if (enc) {
                // 跳过返回类型与 id/SEL 后，第二个显式参数是第 3 段类型编码。
                const char *p = enc;
                int argc = 0;
                while (*p && argc < 4) {
                    if (*p == '@' || *p == ':') {
                        argc++;
                        p++;
                    } else if (*p == '^') {
                        if (argc == 2) outParam = YES;
                        p++;
                    } else if ((*p >= '0' && *p <= '9')) {
                        while (*p >= '0' && *p <= '9') p++;
                    } else if (*p == 'r' || *p == 'n' || *p == 'N' || *p == 'o' || *p == 'O' || *p == 'R' || *p == 'V') {
                        p++;
                    } else {
                        p++;
                    }
                }
            }
            TweakFixNoteSend(@"自定义表情入库 typeEncoding=%s outParam=%@", enc ?: "?", outParam ? @"是" : @"否");
            if (outParam) {
                id outWrap = nil;
                id ret = ((id (*)(id, SEL, id, id *, int, int, BOOL))objc_msgSend)(
                    emoticonOwner, addSel, data, &outWrap, 0, 0, YES
                );
                addWrap = outWrap ?: ret;
            } else {
                addWrap = ((id (*)(id, SEL, id, id, int, int, BOOL))objc_msgSend)(
                    emoticonOwner, addSel, data, nil, 0, 0, YES
                );
            }
            TweakFixNoteSend(@"自定义表情入库 wrap=%@", addWrap ? @"有" : @"无");
        } @catch (NSException *e) {
            TweakFixNoteSend(@"自定义表情入库异常：%@", e.reason);
        }
    } else {
        SEL addCustomSel = NSSelectorFromString(@"AddCustomEmoticonWithData:addEmoticonWrap:isSilently:");
        if (emoticonOwner && [emoticonOwner respondsToSelector:addCustomSel]) {
            @try {
                addWrap = ((id (*)(id, SEL, id, id, BOOL))objc_msgSend)(emoticonOwner, addCustomSel, data, nil, YES);
                TweakFixNoteSend(@"自定义表情入库 fallback：%@", addWrap ? @"有" : @"无");
            } @catch (NSException *e) {
                TweakFixNoteSend(@"自定义表情入库 fallback 异常：%@", e.reason);
            }
        }
    }
    NSString *errMsg = nil;
    id wrap = nil;
    SEL genSel = NSSelectorFromString(@"emoticonMsgForEmoticonWrap:imageData:errorMsg:");
    TweakFixNoteSend(@"webhook 表情分支：typeCode=47 ext=%@ url=%@", path.pathExtension.lowercaseString, path.lastPathComponent);
    TweakFixNoteSend(@"生成表情消息 selector=%@", NSStringFromSelector(genSel));
    if (addWrap && [emoticonCls respondsToSelector:genSel]) {
        @try {
            NSString *genErr = nil;
            wrap = ((id (*)(id, SEL, id, id, NSString **))objc_msgSend)(
                emoticonCls, genSel, addWrap, data, &genErr
            );
            if (!wrap && genErr.length > 0) {
                errMsg = genErr;
            }
        } @catch (NSException *e) { wrap = nil; }
    }
    if (!wrap) {
        wrap = ((id (*)(id, SEL, id, NSString **))objc_msgSend)(emoticonCls, msgSel, data, &errMsg);
    }
    if (!wrap) {
        TweakFixNoteSend(@"表情消息生成失败：%@，GIF 不回退静态图片", errMsg ?: @"未知原因");
        return NO;
    }
    NSString *selfId = TweakFixCurrentWxid();
    if (selfId.length > 0) {
        TweakFixSetObject(wrap, @"setM_nsFromUsr:", selfId);
    }
    TweakFixSetObject(wrap, @"setM_nsToUsr:", toUser);
    TweakFixSetUInt(wrap, @"setM_uiCreateTime:", (unsigned int)[[NSDate date] timeIntervalSince1970]);
    TweakFixSetUInt(wrap, @"setM_uiStatus:", 1);

    // 优先走实测入口：-[BaseMsgContentLogicController SendEmoticonMessage:]
    // 只有这个入口会完整触发微信自定义表情（含动图）发送链路。
    NSString *contentForLog = [wrap valueForKey:@"m_nsContent"] ?: @"";
    TweakFixNoteSend(@"表情 wrap 诊断：contentLen=%lu addWrap=%@ content=%.160@", (unsigned long)contentForLog.length, addWrap ? @"1" : @"0", contentForLog);
    NSString *srcForLog = [wrap valueForKey:@"m_nsMsgSource"] ?: @"";
    TweakFixNoteSend(@"表情 wrap 副诊断：srcLen=%lu src=%.120@ type=%u",
                     (unsigned long)srcForLog.length,
                     srcForLog,
                     (unsigned)TweakFixGetUInt(wrap, @"m_uiMessageType"));
    @try {
        // 只使用真实表情发送链路捕获的控制器。
        // 裸 alloc/init 出来的控制器缺少微信内部状态，曾经导致闪退，禁止使用。
        id logic = gTweakFixLastEmoticonLogicController;
        id contactMgr = TweakFixService(@"CContactMgr");
        SEL contactSel = NSSelectorFromString(@"getContactByName:");
        id contact = (contactMgr && [contactMgr respondsToSelector:contactSel])
            ? ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, contactSel, toUser) : nil;
        if (!contact && contactMgr) {
            SEL fbSel = NSSelectorFromString(@"getContactByNameFromDB:");
            if ([contactMgr respondsToSelector:fbSel]) {
                @try { contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, fbSel, toUser); } @catch (NSException *e) { contact = nil; }
            }
            if (!contact && [contactMgr respondsToSelector:NSSelectorFromString(@"getContactByNameFromCache:")]) {
                @try { contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, NSSelectorFromString(@"getContactByNameFromCache:"), toUser); } @catch (NSException *e) { contact = nil; }
            }
        }
        // 只允许使用缓存命中的现成控制器；GetLogicController: 和
        // GenOtherBaseMsgControllerByContact:... 会构造缺少内部状态的控制器，历史上导致闪退。
        id logicMgr = TweakFixService(@"MMMsgLogicManager");
        if (!logic && logicMgr && contact) {
            SEL cacheSel = NSSelectorFromString(@"GetLogicControllerFromCacheWithContact:");
            if ([logicMgr respondsToSelector:cacheSel]) {
                @try { logic = ((id (*)(id, SEL, id))objc_msgSend)(logicMgr, cacheSel, contact); } @catch (NSException *e) { logic = nil; }
            }
        }
        // 只有当前控制器上下文确实是目标会话才复用，避免把表情发错聊天
        SEL chatSel = NSSelectorFromString(@"getChatName");
        NSString *logicChat = nil;
        if (logic && [logic respondsToSelector:chatSel]) {
            @try { logicChat = ((id (*)(id, SEL))objc_msgSend)(logic, chatSel); } @catch (NSException *e) { logicChat = nil; }
        }
        if (logicChat.length == 0) {
            logicChat = [logic valueForKey:@"m_nsChatName"] ?: [logic valueForKey:@"m_nsToUsr"];
        }
        if (logic && logicChat.length > 0 && ![logicChat isEqualToString:toUser]) {
            logic = nil;
        }
        if (logic) {
            SEL sendSel = NSSelectorFromString(@"SendEmoticonMessage:");
            TweakFixNoteSend(@"表情控制器：class=%@ sendSel=%@", NSStringFromClass([logic class]), [logic respondsToSelector:sendSel] ? @"有" : @"无");
            if ([logic respondsToSelector:sendSel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(logic, sendSel, wrap);
                TweakFixNoteSend(@"已走真实表情入口 SendEmoticonMessage：%@（%lu bytes）", path.lastPathComponent, (unsigned long)data.length);
                return YES;
            }
        } else {
            TweakFixNoteSend(@"未取得表情发送控制器，GIF 不回退旧链路");
        }
    } @catch (NSException *e) {
        TweakFixNoteSend(@"SendEmoticonMessage 异常：%@，GIF 不回退旧链路", e.reason);
    }
    TweakFixNoteSend(@"GIF 表情链路不可用，未发送静态图片");
    return NO;
}

static UIImage *TweakFixVideoThumbnail(NSString *path, double *outDuration) {
    UIImage *thumb = nil;
    @try {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
        double seconds = CMTimeGetSeconds(asset.duration);
        if (outDuration) {
            *outDuration = isfinite(seconds) ? seconds : 0;
        }
        AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        gen.appliesPreferredTrackTransform = YES;
        gen.maximumSize = CGSizeMake(640, 640);
        CGImageRef imageRef = [gen copyCGImageAtTime:CMTimeMakeWithSeconds(0.1, 600) actualTime:NULL error:NULL];
        if (imageRef) {
            thumb = [UIImage imageWithCGImage:imageRef];
            CGImageRelease(imageRef);
        }
    } @catch (NSException *exception) {
        if (outDuration) {
            *outDuration = 0;
        }
    }
    return thumb;
}

// 视频：CaptureVideoInfo + CExtendInfoOfVideo 生成原生视频消息 → AddMsg → StartUploadVideo
static NSString *TweakFixPlaceVideoForWrap(id wrap, NSString *selfId, NSString *videoPath, NSData *thumbData) {
    Class wrapCls = NSClassFromString(@"CMessageWrap");
    SEL rawPathSel = NSSelectorFromString(@"GetPathOfRawVideoV2:LocalID:DocPath:");
    unsigned int localID = TweakFixGetUInt(wrap, @"m_uiMesLocalID");
    NSString *docPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (!wrapCls || ![wrapCls respondsToSelector:rawPathSel] || localID == 0 || docPath.length == 0) {
        return nil;
    }
    NSString *videoDst = nil;
    @try {
        videoDst = ((id (*)(id, SEL, id, unsigned int, id))objc_msgSend)(wrapCls, rawPathSel, selfId ?: @"", localID, docPath);
    } @catch (NSException *exception) {
        return nil;
    }
    if (videoDst.length == 0) {
        return nil;
    }
    if (![videoDst isEqualToString:videoPath]) {
        NSString *dir = [videoDst stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:videoDst error:NULL];
        [[NSFileManager defaultManager] copyItemAtPath:videoPath toPath:videoDst error:NULL];
    }
    SEL thumbPathSel = NSSelectorFromString(@"getPathOfVideoMsgImgThumb:");
    NSString *thumbDst = nil;
    if ([wrapCls respondsToSelector:thumbPathSel]) {
        @try {
            thumbDst = ((id (*)(id, SEL, id))objc_msgSend)(wrapCls, thumbPathSel, wrap);
        } @catch (NSException *exception) {
            thumbDst = nil;
        }
    }
    if (thumbDst.length == 0) {
        thumbDst = [[videoDst stringByDeletingPathExtension] stringByAppendingString:@".jpg"];
    }
    if (thumbData.length > 0 && thumbDst.length > 0) {
        [[NSFileManager defaultManager] createDirectoryAtPath:[thumbDst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
        [thumbData writeToFile:thumbDst atomically:YES];
    }
    return videoDst;
}

static BOOL TweakFixSendVideoAtPath(NSString *toUser, NSString *path, NSData *data) {
    if (toUser.length == 0 || path.length == 0) {
        TweakFixNoteSend(@"视频发送中止：文件为空");
        return NO;
    }
    double duration = 0;
    UIImage *thumb = TweakFixVideoThumbnail(path, &duration);
    if (!thumb) {
        TweakFixNoteSend(@"视频缩略图生成失败，回退文件消息");
        return TweakFixSendFileAtPath(toUser, path);
    }
    NSData *thumbData = UIImageJPEGRepresentation(thumb, 0.84);
    NSMutableString *thumbPath = [path mutableCopy];
    [thumbPath appendString:@"_thumb.jpg"];
    if (thumbData.length > 0) {
        [thumbData writeToFile:thumbPath atomically:YES];
    }

    Class infoCls = NSClassFromString(@"CaptureVideoInfo");
    SEL infoSel = NSSelectorFromString(@"genVideoInfoWithVideoUrl:thumb:");
    id info = nil;
    @try {
        if (infoCls && [infoCls respondsToSelector:infoSel]) {
            info = ((id (*)(id, SEL, id, id))objc_msgSend)(infoCls, infoSel, [NSURL fileURLWithPath:path], thumb);
        }
    } @catch (NSException *exception) {
        info = nil;
    }
    if (!info) {
        TweakFixNoteSend(@"CaptureVideoInfo 生成失败，回退文件消息");
        return TweakFixSendFileAtPath(toUser, path);
    }
    TweakFixSetUInt(info, @"setVideo_time:", (unsigned int)(duration > 0 ? duration : 1));
    TweakFixSetUInt(info, @"setVideo_size:", (unsigned int)data.length);
    if (thumbData.length > 0) {
        TweakFixSetUInt(info, @"setThumb_size:", (unsigned int)thumbData.length);
    }
    TweakFixSetUInt(info, @"setVideo_width:", (unsigned int)thumb.size.width);
    TweakFixSetUInt(info, @"setVideo_height:", (unsigned int)thumb.size.height);

    NSString *selfId = TweakFixCurrentWxid() ?: @"";
    id msgMgr = TweakFixService(@"CMessageMgr");

    // 路线一：微信自身的建视频消息入口（内部负责建 wrap、入库与上传）
    SEL addVideoSel = NSSelectorFromString(@"AddVideoMsg:ToUsr:VideoInfo:");
    id wrap = nil;
    if (msgMgr && [msgMgr respondsToSelector:addVideoSel]) {
        @try {
            wrap = ((id (*)(id, SEL, id, id, id))objc_msgSend)(msgMgr, addVideoSel, selfId, toUser, info);
        } @catch (NSException *exception) {
            wrap = nil;
        }
    }
    if (wrap) {
        NSString *dst = TweakFixPlaceVideoForWrap(wrap, selfId, path, thumbData);
        TweakFixNoteSend(@"视频已由微信创建并落位：%@（localID=%u，%.1fs）", dst.lastPathComponent ?: @"?", TweakFixGetUInt(wrap, @"m_uiMesLocalID"), duration);
        return YES;
    }

    // 路线二：手工建 wrap + AddMsg + StartUploadVideo
    Class videoCls = NSClassFromString(@"CExtendInfoOfVideo");
    SEL genSel = NSSelectorFromString(@"GenVideoMsg:ToUsr:MsgType:VideoInfo:");
    @try {
        if (videoCls && [videoCls respondsToSelector:genSel]) {
            wrap = ((id (*)(id, SEL, id, id, unsigned int, id))objc_msgSend)(videoCls, genSel, selfId, toUser, (unsigned int)43, info);
        }
    } @catch (NSException *exception) {
        wrap = nil;
    }
    if (!wrap) {
        TweakFixNoteSend(@"原生视频消息生成失败，回退文件消息");
        return TweakFixSendFileAtPath(toUser, path);
    }
    if (selfId.length > 0) {
        TweakFixSetObject(wrap, @"setM_nsFromUsr:", selfId);
    }
    TweakFixSetObject(wrap, @"setM_nsToUsr:", toUser);
    BOOL added = TweakFixAddMessageWrapToSend(wrap, toUser);
    NSString *videoDst = TweakFixPlaceVideoForWrap(wrap, selfId, path, thumbData);
    if (videoDst.length > 0) {
        TweakFixNoteSend(@"视频已落位微信私有路径：%@（localID=%u）", videoDst.lastPathComponent, TweakFixGetUInt(wrap, @"m_uiMesLocalID"));
    } else {
        TweakFixNoteSend(@"未能推导视频私有路径（localID=%u）", TweakFixGetUInt(wrap, @"m_uiMesLocalID"));
    }
    SEL uploadSel = NSSelectorFromString(@"StartUploadVideo:MsgWrap:");
    if (added && msgMgr && [msgMgr respondsToSelector:uploadSel]) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(msgMgr, uploadSel, toUser, wrap);
        TweakFixNoteSend(@"视频已提交上传：%@（%.1fs，%lu bytes）", path.lastPathComponent, duration, (unsigned long)data.length);
        return YES;
    }
    TweakFixNoteSend(@"视频上传入口不可用，回退文件消息");
    return TweakFixSendFileAtPath(toUser, path);
}

// 文件/视频兜底：genFileAppMsgWithFileName（微信文件消息）
static BOOL TweakFixSendFileAtPath(NSString *toUser, NSString *path) {
    if (toUser.length == 0 || path.length == 0) {
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfFile:path];
    Class wrapCls = NSClassFromString(@"CMessageWrap");
    SEL genSel = NSSelectorFromString(@"genFileAppMsgWithFileName:filePath:fileData:");
    if (!wrapCls || ![wrapCls respondsToSelector:genSel]) {
        return NO;
    }
    id wrap = ((id (*)(id, SEL, id, id, id))objc_msgSend)(wrapCls, genSel, path.lastPathComponent, path, data ?: [NSData data]);
    if (!wrap) {
        return NO;
    }
    NSString *selfId = TweakFixCurrentWxid();
    if (selfId.length > 0) {
        TweakFixSetObject(wrap, @"setM_nsFromUsr:", selfId);
    }
    TweakFixSetObject(wrap, @"setM_nsToUsr:", toUser);
    BOOL ok = TweakFixAddMessageWrapToSend(wrap, toUser);
    if (ok) {
        id msgMgr = TweakFixService(@"CMessageMgr");
        SEL uploadSel = NSSelectorFromString(@"StartUploadAppMsg:MsgWrap:Scene:");
        if (msgMgr && [msgMgr respondsToSelector:uploadSel]) {
            ((void (*)(id, SEL, id, id, NSInteger))objc_msgSend)(msgMgr, uploadSel, toUser, wrap, 0);
        } else {
            TweakFixNoteSend(@"App 消息上传入口不可用");
        }
    }
    TweakFixLog(@"[Forward] 发送文件 -> %@ : %@ (%@)", toUser, path.lastPathComponent, ok ? @"已提交" : @"失败");
    TweakFixNoteSend(@"文件消息%@：%@", ok ? @"已提交" : @"提交失败", path.lastPathComponent);
    return ok;
}

// 下载远端媒体到本地缓存后再发送
static void TweakFixDownloadAndSendMedia(NSString *toUser, NSInteger initialMsgType, NSString *urlString) {
    __block NSInteger msgType = initialMsgType;
    // 中文/空格路径必须先转义，否则 NSURL 解析失败会导致请求被静默丢弃
    NSString *encoded = [urlString stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:encoded ?: urlString];
    if (!url) {
        TweakFixLog(@"[Forward] 非法媒体地址：%@", urlString);
        TweakFixNoteSend(@"媒体地址无法解析：%@", urlString);
        return;
    }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url
                                                             completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (data.length == 0 || error) {
            TweakFixLog(@"[Forward] 媒体下载失败：%@ (%@)", urlString, error.localizedDescription);
            TweakFixNoteSend(@"媒体下载失败：%@ (%@)", urlString, error.localizedDescription ?: @"未知错误");
            return;
        }
        NSString *ext = url.pathExtension.lowercaseString;
        if (ext.length == 0) {
            ext = (msgType == 43) ? @"mp4" : @"jpg";
        }
        // GIF 必须走表情链路，避免以图片消息发送后被微信当普通图片压缩成静态图
        if ([ext isEqualToString:@"gif"]) {
            msgType = 47;
        }
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/TweakFixMedia"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *name = [NSString stringWithFormat:@"%lld_%ld.%@",
                                                    (long long)[[NSDate date] timeIntervalSince1970],
                                                    (long)msgType,
                                                    ext];
        NSString *path = [dir stringByAppendingPathComponent:name];
        BOOL written = [data writeToFile:path atomically:YES];
        if (!written) {
            TweakFixLog(@"[Forward] 媒体写入失败：%@", path);
            TweakFixNoteSend(@"媒体写入失败：%@", path);
            return;
        }
        TweakFixLog(@"[Forward] 媒体已缓存：%@ (%lu bytes)", path, (unsigned long)data.length);
        TweakFixNoteSend(@"媒体已缓存：%@（%lu bytes），准备发送", name, (unsigned long)data.length);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (msgType == 47) {
                // 只有表情类型走自定义表情链路；显式 type=image 的 GIF 仍按图片发送
                TweakFixSendStickerAtPath(toUser, path, data);
            } else if (msgType == 3) {
                TweakFixSendImageAtPath(toUser, path, data);
            } else if (msgType == 34) {
                TweakFixSendVoiceAtPath(toUser, path, data);
            } else if (msgType == 43) {
                TweakFixSendVideoAtPath(toUser, path, data);
            } else {
                TweakFixSendFileAtPath(toUser, path);
            }
        });
    }];
    [task resume];
}

#pragma mark - 收到消息后转发

// 群消息里取真实发送人（尝试解析 msgSource 中的 fromusername）
static NSString *TweakFixExtractGroupSender(id wrap, NSString *fallback) {
    // WeChatFerry / wxid 协议里群里真正发送人是 msgsource 的 fromusername。
    // 新版微信字段可能叫 m_nsMsgSource，也可能直接放在内容中的 <msgsource> 节点。
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    NSString *source = TweakFixGetObject(wrap, @"m_nsMsgSource");
    if ([source isKindOfClass:[NSString class]] && source.length > 0) [sources addObject:source];

    NSString *content = TweakFixGetObject(wrap, @"m_nsContent");
    if ([content isKindOfClass:[NSString class]] && content.length > 0 &&
        [content rangeOfString:@"<msgsource"].location != NSNotFound) {
        [sources addObject:content];
    }

    // 兼容纯文本 / CDATA / XML 节点 / 属性写法，避免把 <![CDATA[...]]> 整段当成用户名。
    NSArray<NSString *> *patterns = @[
        @"<fromusername>\\s*(?:<!\\[CDATA\\[)?\\s*([^<\\]\\s]+)\\s*(?:\\]\\]>)?\\s*</fromusername>",
        @"<fromusername[^>]*fromusername=\"([^\"]+)\"",
        @"fromusername\\s*=\\s*[\"'](?:<!\\[CDATA\\[)?([^\"'\\]\\s<]+)(?:\\]\\]>)?[\"']",
        @"<fromusr>\\s*(?:<!\\[CDATA\\[)?\\s*([^<\\]\\s]+)\\s*(?:\\]\\]>)?\\s*</fromusr>"
    ];
    for (NSString *text in sources) {
        for (NSString *pattern in patterns) {
            NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
            NSTextCheckingResult *result = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
            if (result && result.numberOfRanges > 1) {
                NSString *value = [text substringWithRange:[result rangeAtIndex:1]];
                value = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (value.length > 0 && !IsGroupChatName(value)) return value;
            }
        }
    }

    // 再由微信消息 wrap 上常见的真实发送人字段兜底；任何 @chatroom 都不是发送人。
    for (NSString *key in @[ @"m_nsRealChatUsr", @"m_nsRealSenderUsr", @"m_nsSendUsr", @"m_nsFromUsername", @"m_nsFromUsr" ]) {
        NSString *value = TweakFixGetObject(wrap, key);
        if ([value isKindOfClass:[NSString class]] && value.length > 0 && !IsGroupChatName(value)) {
            return value;
        }
    }

    // 最后才接受 fallback；如果连 fallback 都是群 ID，返回空，绝不把群 ID 当 user_id。
    if ([fallback isKindOfClass:[NSString class]] && fallback.length > 0 && !IsGroupChatName(fallback)) {
        return fallback;
    }
    return @"";
}

// 联系人 / 群聊显示名（备注 > 昵称 > 原始 ID）
static NSString *TweakFixDisplayNameForUsr(NSString *usr) {
    if (![usr isKindOfClass:[NSString class]] || usr.length == 0) {
        return @"";
    }
    @try {
        id mgr = TweakFixService(@"CContactMgr");
        SEL sel = NSSelectorFromString(@"getContactByName:");
        if (mgr && [mgr respondsToSelector:sel]) {
            id contact = ((id (*)(id, SEL, id))objc_msgSend)(mgr, sel, usr);
            if (contact) {
                for (NSString *key in @[ @"m_nsRemark", @"m_nsNickName", @"m_nsBrandName" ]) {
                    NSString *name = TweakFixGetObject(contact, key);
                    if ([name isKindOfClass:[NSString class]] && name.length > 0) {
                        return name;
                    }
                }
            }
        }
    } @catch (NSException *exception) {}
    return usr;
}

#pragma mark - Spotlight 联系人索引

static NSString *const kTFSpotlightIdentifierPrefix = @"com.oaife.tweakfix.contact.";
static NSString *const kTFSpotlightIdentifierDomain = @"com.oaife.tweakfix.contacts";
static NSString *const kTFSpotlightPrefsSuite = @"com.oaife.tweakfix.spotlight";
static NSString *const kTFSpotlightPrefIDs = @"indexedWxids";
static NSString *const kTFSpotlightPrefFingerprints = @"fingerprints";
static NSString *const kTFSpotlightPrefLastTime = @"lastIndexTime";
static NSString *const kTFSpotlightActionVoiceCall = @"com.oaife.tweakfix.spotlight.action.voice";
static NSString *const kTFSpotlightInfoActionKey = @"CSSearchableItemActionKey";
static NSString *const kTFSpotlightTestIdentifierA = @"com.oaife.tweakfix.test.a";
static NSString *const kTFSpotlightTestIdentifierB = @"com.oaife.tweakfix.test.b";
static NSString *const kTFSpotlightTestIdentifierC = @"com.oaife.tweakfix.test.c";
static const NSInteger kTFSpotlightIndexSchemaVersion = 7;
static const NSUInteger kTFSpotlightBatchSize = 1;
static const CGFloat kTFSpotlightThumbSide = 60.0;
static const NSUInteger kTFSpotlightThumbLimit = 48 * 1024;
static const uint64_t kTFSpotlightBatchTimeoutSec = 30;
static NSUInteger kTFSpotlightThumbFailureLogged = 0;

// Spotlight 自定义 action 需要在宿主 Info.plist 中声明显示名，否则系统不会渲染按钮。
static NSDictionary *TFSpotlightInfoActionNames(void) {
    static NSDictionary *actions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        actions = @{
            kTFSpotlightActionVoiceCall: @"语音",
        };
    });
    return actions;
}

static BOOL TweakFixSpotlightIsIOS27OrLater(void) {
    NSOperatingSystemVersion version = [NSProcessInfo processInfo].operatingSystemVersion;
    return version.majorVersion >= 27;
}

static NSString *TweakFixSpotlightContentType(void) {
    if (TweakFixSpotlightIsIOS27OrLater()) {
        // iOS27 诊断分支：先用最通用的 content 类型排除 contact UTI 兼容问题。
        return @"public.content";
    }
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 140000
    if (@available(iOS 14.0, *)) {
        if (UTTypeContact.identifier.length > 0) return UTTypeContact.identifier;
    }
#endif
    return @"public.contact";
}

// Core Spotlight 的动作按钮显示名由系统从宿主 App 的磁盘 Info.plist 读取。
// 只 hook NSBundle 的内存返回值不够，这里在微信启动时把动作声明补进 Info.plist。
static void TweakFixEnsureSpotlightInfoPlistActions(void) {
    @try {
        NSBundle *bundle = [NSBundle mainBundle];
        NSString *path = [bundle pathForResource:@"Info" ofType:@"plist"];
        if (path.length == 0) {
            TweakFixLog(@"[Spotlight] 未找到微信 Info.plist 路径");
            return;
        }
        NSMutableDictionary *info = [[NSDictionary dictionaryWithContentsOfFile:path] mutableCopy] ?: [NSMutableDictionary dictionary];
        NSDictionary *actions = TFSpotlightInfoActionNames();
        NSDictionary *existing = info[kTFSpotlightInfoActionKey];
        NSMutableDictionary *merged = [existing isKindOfClass:[NSDictionary class]] ? [existing mutableCopy] : [NSMutableDictionary dictionary];
        BOOL changed = NO;
        for (NSString *key in actions) {
            if (![merged[key] isEqual:actions[key]]) {
                merged[key] = actions[key];
                changed = YES;
            }
        }
        if (!changed && [existing isKindOfClass:[NSDictionary class]] && existing.count == merged.count) {
            TweakFixLog(@"[Spotlight] Info.plist 已声明语音 action：%@", path);
            return;
        }
        info[kTFSpotlightInfoActionKey] = [merged copy];
        NSError *error = nil;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:info
                                                                 format:NSPropertyListBinaryFormat_v1_0
                                                                options:0
                                                                  error:&error];
        if (!data) {
            TweakFixLog(@"[Spotlight] Info.plist 序列化失败：%@", error.localizedDescription);
            return;
        }
        BOOL wrote = [data writeToFile:path options:NSDataWritingAtomic error:&error];
        TweakFixLog(@"[Spotlight] Info.plist 写入语音 action：%@ error=%@", wrote ? @"成功" : @"失败",
                    error ? error.localizedDescription : @"无");
    } @catch (NSException *exception) {
        TweakFixLog(@"[Spotlight] Info.plist 写入异常：name=%@ reason=%@", exception.name, exception.reason);
    }
}

static id TweakFixSchemeService(NSString *className);

static BOOL TweakFixSpotlightSelectorReturnsObject(id object, NSString *selectorName) {
    if (!object || selectorName.length == 0) return NO;
    SEL sel = NSSelectorFromString(selectorName);
    if (!sel || ![object respondsToSelector:sel]) return NO;
    Method method = class_getInstanceMethod([object class], sel);
    if (!method) return NO;
    const char *type = method_getTypeEncoding(method);
    if (!type || type[0] != '@') return NO;
    return YES;
}

static id TweakFixSpotlightObjectValue(id object, NSString *selectorName) {
    if (!TweakFixSpotlightSelectorReturnsObject(object, selectorName)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selectorName));
}

static UIImage *TweakFixSpotlightImageFromValue(id value) {
    if ([value isKindOfClass:[UIImage class]]) return (UIImage *)value;
    if (![value isKindOfClass:[NSString class]] || ((NSString *)value).length == 0) return nil;
    NSString *text = (NSString *)value;
    if ([text hasPrefix:@"file://"]) {
        NSURL *url = [NSURL URLWithString:text];
        text = url.isFileURL ? url.path : @"";
    }
    if (text.length == 0 || [text hasPrefix:@"http://"] || [text hasPrefix:@"https://"]) return nil;
    if (![[NSFileManager defaultManager] fileExistsAtPath:text]) return nil;
    return [UIImage imageWithContentsOfFile:text];
}

static NSData *TweakFixSpotlightThumbnailData(UIImage *image) {
    if (![image isKindOfClass:[UIImage class]]) return nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kTFSpotlightThumbSide, kTFSpotlightThumbSide), NO, 1.0);
    [image drawInRect:CGRectMake(0, 0, kTFSpotlightThumbSide, kTFSpotlightThumbSide)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    NSData *png = scaled ? UIImagePNGRepresentation(scaled) : nil;
    if (!png || png.length == 0 || png.length > kTFSpotlightThumbLimit) return nil;
    return png;
}

static NSString *TweakFixSpotlightAvatarValueName(id object, NSArray<NSString *> *candidates) {
    for (NSString *name in candidates) {
        if (TweakFixSpotlightSelectorReturnsObject(object, name)) return name;
    }
    return nil;
}

static void TweakFixSpotlightLogAvatarMethods(id object, NSString *label) {
    if (!object) return;
    Class cls = [object class];
    if (!cls) return;

    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (Class c = cls; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(c, &count);
        for (unsigned int i = 0; i < count; i++) {
            NSString *name = NSStringFromSelector(method_getName(methods[i]));
            NSString *lower = name.lowercaseString;
            if ([lower containsString:@"head"] || [lower containsString:@"avatar"] ||
                [lower containsString:@"image"] || [lower containsString:@"icon"] ||
                [lower containsString:@"portrait"] || [lower containsString:@"thumb"] ||
                [lower containsString:@"img"]) {
                if (![names containsObject:name]) [names addObject:name];
            }
        }
        free(methods);
    }
    TweakFixLog(@"[Spotlight] 头像方法候选 %@(%@)：%@", label, NSStringFromClass(cls),
                names.count ? [names componentsJoinedByString:@", "] : @"无");
}

@interface TweakFixSpotlightIndexer : NSObject
+ (instancetype)sharedIndexer;
- (BOOL)isEnabled;
- (void)applyEnabledState:(BOOL)enabled;
- (void)applyEnabledState:(BOOL)enabled rebuildIfNeeded:(BOOL)rebuildIfNeeded;
- (void)refreshIfNeeded;
- (void)rebuildWithCompletion:(void (^)(NSError *error, NSUInteger indexedCount))completion;
- (void)syncWithCompletion:(void (^)(NSError *error))completion;
- (void)removeWxids:(NSArray<NSString *> *)wxids completion:(void (^)(NSError *error))completion;
- (void)purgeAllWithCompletion:(void (^)(NSError *error))completion;
- (NSError *)tfPurgeAllOnCurrentQueue;
- (NSString *)wxidFromUniqueIdentifier:(NSString *)identifier;
@end

@implementation TweakFixSpotlightIndexer {
    dispatch_queue_t _queue;
    NSInteger _generation;
    NSUserDefaults *_prefs;
}

+ (instancetype)sharedIndexer {
    static TweakFixSpotlightIndexer *indexer;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        indexer = [[TweakFixSpotlightIndexer alloc] init];
    });
    return indexer;
}

- (instancetype)init {
    if (self = [super init]) {
        _queue = dispatch_queue_create("com.oaife.tweakfix.spotlight.index", DISPATCH_QUEUE_SERIAL);
        _prefs = [[NSUserDefaults alloc] initWithSuiteName:kTFSpotlightPrefsSuite] ?: [NSUserDefaults standardUserDefaults];
    }
    return self;
}

- (BOOL)isEnabled {
    return SpotlightContactsEnabled();
}

- (NSInteger)nextGeneration {
    @synchronized (self) {
        return ++_generation;
    }
}

- (void)applyEnabledState:(BOOL)enabled {
    [self applyEnabledState:enabled rebuildIfNeeded:SpotlightSelfHealEnabled()];
}

- (void)applyEnabledState:(BOOL)enabled rebuildIfNeeded:(BOOL)rebuildIfNeeded {
    TweakFixLog(@"[Spotlight] 状态触发 applyEnabledState：%@，重建=%@（generation 递增前=%ld）",
                enabled ? @"开启" : @"关闭", rebuildIfNeeded ? @"是" : @"否", (long)_generation);
    NSInteger generation = [self nextGeneration];
    dispatch_async(_queue, ^{
        if (generation != self->_generation) {
            TweakFixLog(@"[Spotlight] 任务已过期，忽略开关操作：gen=%ld current=%ld",
                        (long)generation, (long)self->_generation);
            return;
        }
        if (enabled) {
            if (rebuildIfNeeded) {
                [self rebuildWithCompletion:^(NSError *error, NSUInteger indexedCount) {
                    TweakFixLog(@"[Spotlight] 重建索引完成：%lu 个联系人%@", (unsigned long)indexedCount,
                                error ? [NSString stringWithFormat:@"（%@）", error.localizedDescription] : @"");
                }];
            } else {
                TweakFixLog(@"[Spotlight] 自愈关闭，重新开启 Spotlight 时不重建索引（保留现有数据）");
            }
        } else {
            [self purgeAllWithCompletion:^(NSError *error) {
                TweakFixLog(@"[Spotlight] 关闭并清理索引%@%@", error ? @"失败：" : @"完成", error ? error.localizedDescription : @"");
            }];
        }
    });
}

- (void)refreshIfNeeded {
    if (!self.isEnabled) {
        TweakFixLog(@"[Spotlight] refreshIfNeeded 跳过：开关关闭");
        return;
    }
    if (!SpotlightSelfHealEnabled()) {
        TweakFixLog(@"[Spotlight] 自愈关闭，跳过自动刷新/重建");
        return;
    }
    NSInteger generation = [self nextGeneration];
    TweakFixLog(@"[Spotlight] refreshIfNeeded 开始：gen=%ld", (long)generation);

    dispatch_async(_queue, ^{
        if (generation != self->_generation) {
            TweakFixLog(@"[Spotlight] refreshIfNeeded 任务过期：gen=%ld current=%ld",
                        (long)generation, (long)self->_generation);
            return;
        }
        [[CSSearchableIndex defaultSearchableIndex] fetchLastClientStateWithCompletionHandler:^(NSData *state, NSError *error) {
            BOOL needFullRebuild = YES;
            TweakFixLog(@"[Spotlight] 读取 clientState：长度=%lu error=%@",
                        (unsigned long)state.length, error ? error.localizedDescription : @"无");
            if (!error && state.length) {
                NSDictionary *meta = [NSJSONSerialization JSONObjectWithData:state options:0 error:NULL];
                NSInteger schema = [meta[@"v"] integerValue];
                NSUInteger countAtWrite = [meta[@"n"] unsignedIntegerValue];
                NSUInteger countNow = [[self->_prefs arrayForKey:kTFSpotlightPrefIDs] count];
                TweakFixLog(@"[Spotlight] clientState 解析：v=%ld 写入数=%lu 本地快照=%lu",
                            (long)schema, (unsigned long)countAtWrite, (unsigned long)countNow);
                if (schema == kTFSpotlightIndexSchemaVersion && countAtWrite == countNow && countNow > 0) {
                    needFullRebuild = NO;
                }
            }
            dispatch_async(self->_queue, ^{
                if (generation != self->_generation) {
                    TweakFixLog(@"[Spotlight] clientState 回包后任务过期：gen=%ld current=%ld",
                                (long)generation, (long)self->_generation);
                    return;
                }
                if (!self.isEnabled) {
                    TweakFixLog(@"[Spotlight] clientState 回包后开关已关闭，跳过");
                    return;
                }
                TweakFixLog(@"[Spotlight] 自愈判定：%@", needFullRebuild ? @"全量重建" : @"增量同步");
                if (needFullRebuild) {
                    [self rebuildWithCompletion:^(NSError *indexError, NSUInteger indexedCount) {
                        TweakFixLog(@"[Spotlight] 自愈重建完成：%lu 个联系人%@", (unsigned long)indexedCount,
                                    indexError ? [NSString stringWithFormat:@"（%@）", indexError.localizedDescription] : @"");
                    }];
                } else {
                    [self syncWithCompletion:^(NSError *indexError) {
                        if (indexError) TweakFixLog(@"[Spotlight] 增量同步失败：%@", indexError.localizedDescription);
                    }];
                }
            });
        }];
    });
}

- (void)rebuildWithCompletion:(void (^)(NSError *, NSUInteger))completion {
    kTFSpotlightThumbFailureLogged = 0;
    dispatch_async(_queue, ^{
        TweakFixLog(@"[Spotlight] rebuild 开始");
        NSOperatingSystemVersion osv = [NSProcessInfo processInfo].operatingSystemVersion;
        TweakFixLog(@"[Spotlight] 系统版本：%ld.%ld.%ld（%@）", (long)osv.majorVersion, (long)osv.minorVersion,
                    (long)osv.patchVersion, [NSProcessInfo processInfo].operatingSystemVersionString);
        BOOL ios27Diagnostic = TweakFixSpotlightIsIOS27OrLater();
        if (ios27Diagnostic) {
            TweakFixLog(@"[Spotlight] iOS27 降级索引分支：contentType=public.content action=关闭 thumbnail=关闭 domain=无");
        }
        NSMutableArray<NSString *> *oldIndexedWxids = [[_prefs arrayForKey:kTFSpotlightPrefIDs] mutableCopy] ?: [NSMutableArray array];
        if (oldIndexedWxids.count) {
            TweakFixLog(@"[Spotlight] rebuild 前清理旧索引快照：%lu 个", (unsigned long)oldIndexedWxids.count);
            [self tfPurgeAllOnCurrentQueue];
        }
        NSArray<NSDictionary *> *rows = [self contactRows];
        TweakFixLog(@"[Spotlight] 联系人读取结果：原始过滤后=%lu", (unsigned long)rows.count);
        TweakFixLog(@"[Spotlight] 准备获取 defaultSearchableIndex");
        CSSearchableIndex *index = [CSSearchableIndex defaultSearchableIndex];
        TweakFixLog(@"[Spotlight] defaultSearchableIndex=%@", index ? @"有" : @"空");
        if (index) {
            TweakFixLog(@"[Spotlight] defaultSearchableIndex class=%@ desc=%@ name=%@",
                        NSStringFromClass([index class]), index.description,
                        [index respondsToSelector:NSSelectorFromString(@"name")] ? [index performSelector:NSSelectorFromString(@"name")] : @"未知");
            BOOL canFetch = [index respondsToSelector:@selector(fetchLastClientStateWithCompletionHandler:)];
            TweakFixLog(@"[Spotlight] fetchLastClientState 支持=%@", canFetch ? @"是" : @"否");
        }
        if (rows.count == 0) {
            if (ios27Diagnostic && index) {
                [self tfWriteIOS27DiagnosticTestItemsWithIndex:index];
            }
            TweakFixLog(@"[Spotlight] 没有可索引联系人，清理本域索引");
            NSError *purgeError = [self tfPurgeAllOnCurrentQueue];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(purgeError, 0); });
            return;
        }

        if (ios27Diagnostic && index) {
            [self tfWriteIOS27DiagnosticTestItemsWithIndex:index];
        }

        __block NSError *indexError = nil;
        __block NSUInteger submitted = 0;
        NSUInteger total = rows.count;
        @try {
            TweakFixLog(@"[Spotlight] 跳过 beginIndexBatch：CSSearchableIndexShared 不支持批量");

            for (NSUInteger offset = 0; offset < total; offset += kTFSpotlightBatchSize) {
                if (indexError) break;
                NSUInteger length = MIN(kTFSpotlightBatchSize, total - offset);
                NSMutableArray<CSSearchableItem *> *items = [NSMutableArray arrayWithCapacity:length];
                for (NSUInteger i = offset; i < offset + length; i++) {
                    NSDictionary *row = rows[i];
                    NSString *rowWxid = [row isKindOfClass:[NSDictionary class]] ? row[@"wxid"] : nil;
                    TweakFixLog(@"[Spotlight] itemForRow 开始 idx=%lu wxid=%@", (unsigned long)i,
                                [rowWxid isKindOfClass:[NSString class]] ? rowWxid : @"非法");
                    CSSearchableItem *item = [self itemForRow:row];
                    TweakFixLog(@"[Spotlight] itemForRow 完成 idx=%lu result=%@", (unsigned long)i, item ? @"有" : @"空");
                    if (item) [items addObject:item];
                }
                if (items.count == 0) continue;

                TweakFixLog(@"[Spotlight] indexSearchableItems 调用前 offset=%lu count=%lu",
                            (unsigned long)offset, (unsigned long)items.count);
                dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
                [index indexSearchableItems:items completionHandler:^(NSError *error) {
                    if (error) indexError = error;
                    submitted += items.count;
                    TweakFixLog(@"[Spotlight] 批次完成：count=%lu 累计=%lu error=%@",
                                (unsigned long)items.count, (unsigned long)submitted,
                                error ? error.localizedDescription : @"无");
                    dispatch_semaphore_signal(semaphore);
                }];
                TweakFixLog(@"[Spotlight] indexSearchableItems 调用后 offset=%lu", (unsigned long)offset);
                dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTFSpotlightBatchTimeoutSec * NSEC_PER_SEC)));
            }
        } @catch (NSException *exception) {
            TweakFixLog(@"[Spotlight] 索引异常：name=%@ reason=%@ userInfo=%@",
                        exception.name, exception.reason, exception.userInfo);
            if (!indexError) {
                indexError = [NSError errorWithDomain:@"TweakFixSpotlight" code:-1
                                            userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: @"索引异常"}];
            }
        }

        NSData *state = [NSJSONSerialization dataWithJSONObject:@{@"v": @(kTFSpotlightIndexSchemaVersion), @"n": @(submitted)}
                                                        options:0 error:NULL];
        TweakFixLog(@"[Spotlight] 索引完成：提交数=%lu state=%@", (unsigned long)submitted,
                    state ? [[NSString alloc] initWithData:state encoding:NSUTF8StringEncoding] ?: @"无效" : @"无效");
        NSError *finalError = indexError;
        SEL storeStateSel = NSSelectorFromString(@"storeClientState:completionHandler:");
        if (!finalError && state && [index respondsToSelector:storeStateSel]) {
            dispatch_semaphore_t stateSem = dispatch_semaphore_create(0);
            __block NSError *stateError = nil;
            void (^stateCompletion)(NSError *) = ^(NSError *error) {
                stateError = error;
                TweakFixLog(@"[Spotlight] clientState 写入完成：error=%@",
                            error ? error.localizedDescription : @"无");
                dispatch_semaphore_signal(stateSem);
            };
            ((void (*)(id, SEL, id, void (^)(NSError *)))objc_msgSend)(index, storeStateSel, state, stateCompletion);
            dispatch_semaphore_wait(stateSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
            if (stateError) finalError = stateError;
        } else if (!finalError && state) {
            TweakFixLog(@"[Spotlight] 当前系统不支持 storeClientState，跳过写入");
        }
        if (!finalError) [self persistSnapshot:rows];
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(finalError, submitted); });
    });
}

- (void)tfWriteIOS27DiagnosticTestItemsWithIndex:(CSSearchableIndex *)index {
    TweakFixLog(@"[Spotlight] iOS27 A/B/C 测试项写入开始");
    NSMutableArray<CSSearchableItem *> *testItems = [NSMutableArray arrayWithCapacity:3];
    NSArray<NSString *> *testIDs = @[kTFSpotlightTestIdentifierA,
                                     kTFSpotlightTestIdentifierB,
                                     kTFSpotlightTestIdentifierC];
    NSArray<NSString *> *testTitles = @[@"TweakFix搜索测试A",
                                        @"TweakFix搜索测试B",
                                        @"TweakFix搜索测试C"];
    for (NSUInteger i = 0; i < testIDs.count; i++) {
        NSString *itemContentType = (i == 0) ? @"public.content" : @"public.contact";
        CSSearchableItemAttributeSet *testAttributes =
            [[CSSearchableItemAttributeSet alloc] initWithItemContentType:itemContentType];
        testAttributes.title = testTitles[i];
        testAttributes.keywords = @[@"TweakFix", @"TweakFix搜索测试", testTitles[i]];
        testAttributes.contentDescription = @"TweakFix iOS27 Spotlight 诊断项";

        // C 项保持和旧版本联系人 item 一样的完整配置：domain + 语音 action + 缩略图。
        NSString *testActionState = @"无";
        if (i == 2) {
            if (@available(iOS 15.0, *)) {
                testAttributes.actionIdentifiers = @[kTFSpotlightActionVoiceCall];
                testActionState = @"有";
            }
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(kTFSpotlightThumbSide, kTFSpotlightThumbSide), NO, 1.0);
            [[UIColor colorWithRed:0.10 green:0.45 blue:0.95 alpha:1.0] setFill];
            UIRectFill(CGRectMake(0, 0, kTFSpotlightThumbSide, kTFSpotlightThumbSide));
            [[UIColor whiteColor] setFill];
            UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(14, 14, 32, 32)];
            [path fill];
            UIImage *testImage = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            NSData *testThumb = TweakFixSpotlightThumbnailData(testImage);
            if (testThumb) testAttributes.thumbnailData = testThumb;
            TweakFixLog(@"[Spotlight] iOS27 A/B/C 测试项 C：domain=%@ action=%@ thumbnail=%lu",
                        kTFSpotlightIdentifierDomain,
                        testActionState,
                        (unsigned long)testThumb.length);
        }

        NSString *testDomain = (i == 2) ? kTFSpotlightIdentifierDomain : nil;
        CSSearchableItem *testItem = [[CSSearchableItem alloc] initWithUniqueIdentifier:testIDs[i]
                                                                       domainIdentifier:testDomain
                                                                           attributeSet:testAttributes];
        if (testItem) [testItems addObject:testItem];
    }
    if (testItems.count) {
        dispatch_semaphore_t testSem = dispatch_semaphore_create(0);
        [index indexSearchableItems:testItems completionHandler:^(NSError *error) {
            TweakFixLog(@"[Spotlight] iOS27 A/B/C 测试项提交 error=%@",
                        error ? error.localizedDescription : @"无");
            dispatch_semaphore_signal(testSem);
        }];
        dispatch_semaphore_wait(testSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTFSpotlightBatchTimeoutSec * NSEC_PER_SEC)));
    }
}

- (void)syncWithCompletion:(void (^)(NSError *))completion {
    dispatch_async(_queue, ^{
        if (!self.isEnabled) {
            TweakFixLog(@"[Spotlight] sync 跳过：开关关闭");
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }

        NSArray<NSDictionary *> *rows = [self contactRows];
        TweakFixLog(@"[Spotlight] 增量同步联系人=%lu", (unsigned long)rows.count);
        NSDictionary *oldFingerprints = [_prefs dictionaryForKey:kTFSpotlightPrefFingerprints] ?: @{};
        NSSet *oldIDs = [NSSet setWithArray:[_prefs arrayForKey:kTFSpotlightPrefIDs] ?: @[]];
        NSMutableArray<CSSearchableItem *> *changedItems = [NSMutableArray array];
        NSMutableArray<NSString *> *currentIDs = [NSMutableArray arrayWithCapacity:rows.count];

        for (NSDictionary *row in rows) {
            NSString *wxid = row[@"wxid"];
            if (![wxid isKindOfClass:[NSString class]] || wxid.length == 0) continue;
            [currentIDs addObject:wxid];
            if (![oldFingerprints[wxid] isEqual:row[@"fp"]]) {
                CSSearchableItem *item = [self itemForRow:row];
                if (item) [changedItems addObject:item];
            }
        }

        NSMutableSet *currentSet = [NSMutableSet setWithArray:currentIDs];
        NSMutableArray<NSString *> *removedWxids = [NSMutableArray array];
        for (NSString *wxid in oldIDs) {
            if (![currentSet containsObject:wxid]) [removedWxids addObject:wxid];
        }

        CSSearchableIndex *index = [CSSearchableIndex defaultSearchableIndex];
        dispatch_group_t group = dispatch_group_create();
        __block NSError *firstError = nil;

        if (changedItems.count) {
            TweakFixLog(@"[Spotlight] 增量提交新增/变更=%lu", (unsigned long)changedItems.count);
            dispatch_group_enter(group);
            [index indexSearchableItems:changedItems completionHandler:^(NSError *error) {
                if (error && !firstError) firstError = error;
                dispatch_group_leave(group);
            }];
        }
        if (removedWxids.count) {
            TweakFixLog(@"[Spotlight] 增量删除=%lu", (unsigned long)removedWxids.count);
            dispatch_group_enter(group);
            [index deleteSearchableItemsWithIdentifiers:[self prefixedIdentifiersForWxids:removedWxids]
                                     completionHandler:^(NSError *error) {
                if (error && !firstError) firstError = error;
                dispatch_group_leave(group);
            }];
        }

        dispatch_group_notify(group, _queue, ^{
            TweakFixLog(@"[Spotlight] 增量同步完成：error=%@", firstError ? firstError.localizedDescription : @"无");
            if (!firstError) {
                NSMutableDictionary *fingerprints = [NSMutableDictionary dictionary];
                for (NSDictionary *row in rows) {
                    NSString *wxid = row[@"wxid"];
                    if ([wxid isKindOfClass:[NSString class]] && wxid.length) fingerprints[wxid] = row[@"fp"];
                }
                [_prefs setObject:currentIDs forKey:kTFSpotlightPrefIDs];
                [_prefs setObject:fingerprints forKey:kTFSpotlightPrefFingerprints];
                [_prefs setObject:[NSDate date] forKey:kTFSpotlightPrefLastTime];
                [_prefs synchronize];
            }
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(firstError); });
        });
    });
}

- (void)removeWxids:(NSArray<NSString *> *)wxids completion:(void (^)(NSError *))completion {
    if (wxids.count == 0) {
        if (completion) completion(nil);
        return;
    }
    dispatch_async(_queue, ^{
        [[CSSearchableIndex defaultSearchableIndex]
            deleteSearchableItemsWithIdentifiers:[self prefixedIdentifiersForWxids:wxids]
                               completionHandler:^(NSError *error) {
            if (!error) {
                NSMutableArray *left = [[_prefs arrayForKey:kTFSpotlightPrefIDs] mutableCopy] ?: [NSMutableArray array];
                [left removeObjectsInArray:wxids];
                NSMutableDictionary *fingerprints = [[_prefs dictionaryForKey:kTFSpotlightPrefFingerprints] mutableCopy] ?: [NSMutableDictionary dictionary];
                for (NSString *wxid in wxids) [fingerprints removeObjectForKey:wxid];
                [_prefs setObject:left forKey:kTFSpotlightPrefIDs];
                [_prefs setObject:fingerprints forKey:kTFSpotlightPrefFingerprints];
                [_prefs synchronize];
            }
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
        }];
    });
}

static NSArray<NSString *> *TFSpotlightAllKnownIdentifiers(NSUserDefaults *prefs) {
    NSMutableArray<NSString *> *identifiers = [NSMutableArray arrayWithArray:@[
        kTFSpotlightTestIdentifierA,
        kTFSpotlightTestIdentifierB,
        kTFSpotlightTestIdentifierC,
    ]];
    NSArray<NSString *> *wxids = [prefs arrayForKey:kTFSpotlightPrefIDs] ?: @[];
    for (NSString *wxid in wxids) {
        if ([wxid isKindOfClass:[NSString class]] && wxid.length) {
            [identifiers addObject:[kTFSpotlightIdentifierPrefix stringByAppendingString:wxid]];
        }
    }
    return identifiers;
}

- (NSError *)tfPurgeAllOnCurrentQueue {
    __block NSError *purgeError = nil;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    CSSearchableIndex *index = [CSSearchableIndex defaultSearchableIndex];
    NSArray<NSString *> *knownIdentifiers = TFSpotlightAllKnownIdentifiers(_prefs);
    TweakFixLog(@"[Spotlight] tfPurgeAllOnCurrentQueue 开始：domain=%@ identifiers=%lu",
                kTFSpotlightIdentifierDomain, (unsigned long)knownIdentifiers.count);
    [index deleteSearchableItemsWithDomainIdentifiers:@[kTFSpotlightIdentifierDomain]
                                    completionHandler:^(NSError *error) {
        if (error) purgeError = error;
        if (knownIdentifiers.count) {
            [index deleteSearchableItemsWithIdentifiers:knownIdentifiers
                                      completionHandler:^(NSError *identifierError) {
                if (identifierError && !purgeError) purgeError = identifierError;
                TweakFixLog(@"[Spotlight] tfPurgeAllOnCurrentQueue 完成：domainError=%@ identifierError=%@",
                            error ? error.localizedDescription : @"无",
                            identifierError ? identifierError.localizedDescription : @"无");
                dispatch_semaphore_signal(semaphore);
            }];
        } else {
            TweakFixLog(@"[Spotlight] tfPurgeAllOnCurrentQueue 完成：domainError=%@ identifierError=无",
                        error ? error.localizedDescription : @"无");
            dispatch_semaphore_signal(semaphore);
        }
    }];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    if (!purgeError) {
        [_prefs removeObjectForKey:kTFSpotlightPrefIDs];
        [_prefs removeObjectForKey:kTFSpotlightPrefFingerprints];
        [_prefs removeObjectForKey:kTFSpotlightPrefLastTime];
        [_prefs synchronize];
    }
    return purgeError;
}

- (void)purgeAllWithCompletion:(void (^)(NSError *))completion {
    TweakFixLog(@"[Spotlight] purgeAll 开始：domain=%@", kTFSpotlightIdentifierDomain);
    void (^work)(void) = ^{
        CSSearchableIndex *index = [CSSearchableIndex defaultSearchableIndex];
        NSArray<NSString *> *knownIdentifiers = TFSpotlightAllKnownIdentifiers(_prefs);
        [index deleteSearchableItemsWithDomainIdentifiers:@[kTFSpotlightIdentifierDomain]
                                        completionHandler:^(NSError *domainError) {
            if (knownIdentifiers.count) {
                [index deleteSearchableItemsWithIdentifiers:knownIdentifiers
                                          completionHandler:^(NSError *identifierError) {
                    if (!domainError) {
                        [_prefs removeObjectForKey:kTFSpotlightPrefIDs];
                        [_prefs removeObjectForKey:kTFSpotlightPrefFingerprints];
                        [_prefs removeObjectForKey:kTFSpotlightPrefLastTime];
                        [_prefs synchronize];
                    }
                    NSError *finalError = domainError ?: identifierError;
                    TweakFixLog(@"[Spotlight] purgeAll 完成：domainError=%@ identifierError=%@",
                                domainError ? domainError.localizedDescription : @"无",
                                identifierError ? identifierError.localizedDescription : @"无");
                    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(finalError); });
                }];
            } else {
                if (!domainError) {
                    [_prefs removeObjectForKey:kTFSpotlightPrefIDs];
                    [_prefs removeObjectForKey:kTFSpotlightPrefFingerprints];
                    [_prefs removeObjectForKey:kTFSpotlightPrefLastTime];
                    [_prefs synchronize];
                }
                TweakFixLog(@"[Spotlight] purgeAll 完成：domainError=%@ identifierError=无",
                            domainError ? domainError.localizedDescription : @"无");
                if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(domainError); });
            }
        }];
    };
    dispatch_async(_queue, work);
}

- (NSArray<NSDictionary *> *)contactRows {
    id contactManager = TweakFixService(@"CContactMgr");
    if (!contactManager) {
        contactManager = TweakFixSchemeService(@"CContactMgr");
    }
    TweakFixLog(@"[Spotlight] contactRows CContactMgr：%@（%@）",
                contactManager ? @"有" : @"空",
                contactManager ? NSStringFromClass([contactManager class]) : @"nil");
    if (!contactManager) {
        TweakFixLog(@"[Spotlight] 联系人读取失败：TweakFixService/TweakFixSchemeService 都拿不到 CContactMgr");
        return @[];
    }

    NSMutableArray *list = [NSMutableArray array];
    NSString *listSource = @"";
    SEL listSel = NSSelectorFromString(@"getContactList:contactType:");
    if ([contactManager respondsToSelector:listSel]) {
        // 和独立实现一致：微信真实调用是 [[CContactMgr contactMgr] getContactList:1 contactType:0]。
        id result = ((id (*)(id, SEL, int, int))objc_msgSend)(contactManager, listSel, 1, 0);
        if ([result isKindOfClass:[NSArray class]]) {
            list = [(NSArray *)result mutableCopy];
            listSource = @"getContactList:1 contactType:0";
        } else {
            TweakFixLog(@"[Spotlight] getContactList 返回不是 NSArray：%@", result ? NSStringFromClass([result class]) : @"nil");
        }
    } else {
        TweakFixLog(@"[Spotlight] CContactMgr 无 getContactList:contactType:，使用通讯录兜底");
    }

    // 和白名单页一致：getAllContactUserName / FromCache + getContactByName:
    SEL byNameSel = NSSelectorFromString(@"getContactByName:");
    if (list.count == 0 && [contactManager respondsToSelector:byNameSel]) {
        NSMutableSet<NSString *> *userNames = [NSMutableSet set];
        for (NSString *selName in @[ @"getAllContactUserName", @"getAllContactUserNameFromCache" ]) {
            SEL sel = NSSelectorFromString(selName);
            if (![contactManager respondsToSelector:sel]) continue;
            id result = ((id (*)(id, SEL))objc_msgSend)(contactManager, sel);
            if (![result isKindOfClass:[NSArray class]]) continue;

            NSUInteger before = userNames.count;
            for (id item in (NSArray *)result) {
                if (![item isKindOfClass:[NSString class]]) continue;
                NSString *userName = (NSString *)item;
                if (userName.length == 0 || [userName hasSuffix:@"@chatroom"]) continue;
                [userNames addObject:userName];
            }
            TweakFixLog(@"[Spotlight] %@ 返回 %lu 个，新增 %lu 个", selName,
                        (unsigned long)((NSArray *)result).count,
                        (unsigned long)(userNames.count - before));
        }

        for (NSString *userName in userNames) {
            id contact = ((id (*)(id, SEL, id))objc_msgSend)(contactManager, byNameSel, userName);
            if (contact) [list addObject:contact];
        }
        if (list.count > 0) {
            listSource = @"getAllContactUserName + getContactByName:";
        }
    }

    TweakFixLog(@"[Spotlight] 联系人来源=%@，原始数量=%lu",
                listSource.length ? listSource : @"无",
                (unsigned long)list.count);
    if (list.count == 0) {
        TweakFixLog(@"[Spotlight] 联系人读取结果为空，停止索引");
        return @[];
    }

    NSMutableArray<NSDictionary *> *rows = [NSMutableArray arrayWithCapacity:list.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:list.count];
    TweakFixSpotlightLogAvatarMethods(contactManager, @"CContactMgr");
    NSUInteger skippedNoWxid = 0;
    NSUInteger skippedDuplicate = 0;
    NSUInteger skippedChatroom = 0;
    NSUInteger skippedQQ = 0;
    NSUInteger skippedConType = 0;
    NSUInteger skippedPublicAccount = 0;
    for (id contact in list) {
        @autoreleasepool {
            if (![contact isKindOfClass:[NSObject class]]) {
                skippedNoWxid++;
                continue;
            }
            NSString *wxid = TweakFixStringFromObject(contact, @"m_nsUsrName");
            if (wxid.length == 0) {
                skippedNoWxid++;
                continue;
            }
            if ([wxid hasPrefix:@"gh_"]) {
                skippedPublicAccount++;
                continue;
            }
            if ([seen containsObject:wxid]) {
                skippedDuplicate++;
                continue;
            }

            if (TweakFixBoolFromObject(contact, @"isChatroom")) {
                skippedChatroom++;
                continue;
            }
            if (TweakFixBoolFromObject(contact, @"m_bIsQQContact")) {
                skippedQQ++;
                continue;
            }
            NSInteger conType = TweakFixIntegerFromObject(contact, @"m_uiConType");
            if (conType > 0 && conType != 1) {
                skippedConType++;
                continue;
            }

            NSString *remark = TweakFixStringFromObject(contact, @"m_nsRemark") ?: @"";
            NSString *nick = TweakFixStringFromObject(contact, @"m_nsNickName") ?: @"";
            NSString *fullPY = TweakFixStringFromObject(contact, @"m_nsFullPY") ?: @"";
            NSString *shortPY = TweakFixStringFromObject(contact, @"m_nsShortPY") ?: @"";
            NSString *displayPY = TweakFixStringFromObject(contact, @"m_nsDisplayNamePY") ?: @"";
    TweakFixSpotlightLogAvatarMethods(contactManager, @"CContactMgr");
            NSString *imageValueName = TweakFixSpotlightAvatarValueName(contact, @[
                @"m_nsHeadImage", @"m_headImage", @"headImage", @"avatarImage", @"m_nsAvatar"
            ]);
            NSString *pathValueName = TweakFixSpotlightAvatarValueName(contact, @[
                @"m_nsHeadImgUrl", @"m_nsHeadUrl", @"m_nsBigHeadUrl", @"m_nsSmallHeadUrl", @"m_nsPortrait"
            ]);
            id imageValue = imageValueName ? TweakFixSpotlightObjectValue(contact, imageValueName) : nil;
            id pathValue = pathValueName ? TweakFixSpotlightObjectValue(contact, pathValueName) : nil;
            UIImage *avatarImage = TweakFixSpotlightImageFromValue(imageValue) ?: TweakFixSpotlightImageFromValue(pathValue);
            if (remark.length == 0 && nick.length == 0 &&
                [contactManager respondsToSelector:byNameSel]) {
                id fresh = ((id (*)(id, SEL, id))objc_msgSend)(contactManager, byNameSel, wxid);
                if (fresh && fresh != contact) {
                    NSString *freshRemark = TweakFixStringFromObject(fresh, @"m_nsRemark") ?: @"";
                    NSString *freshNick = TweakFixStringFromObject(fresh, @"m_nsNickName") ?: @"";
                    NSString *freshFullPY = TweakFixStringFromObject(fresh, @"m_nsFullPY") ?: @"";
                    NSString *freshShortPY = TweakFixStringFromObject(fresh, @"m_nsShortPY") ?: @"";
                    NSString *freshDisplayPY = TweakFixStringFromObject(fresh, @"m_nsDisplayNamePY") ?: @"";
                    if (freshRemark.length) remark = freshRemark;
                    if (freshNick.length) nick = freshNick;
                    if (freshFullPY.length) fullPY = freshFullPY;
                    if (freshShortPY.length) shortPY = freshShortPY;
                    if (freshDisplayPY.length) displayPY = freshDisplayPY;
                }
            }

            [seen addObject:wxid];
            NSString *fingerprint = [NSString stringWithFormat:@"%@|%@|%@", wxid, remark, nick];
            [rows addObject:@{@"wxid": wxid,
                              @"remark": remark,
                              @"nick": nick,
                              @"fullPY": fullPY,
                              @"shortPY": shortPY,
                              @"displayPY": displayPY,
                              @"avatarImage": avatarImage ?: [NSNull null],
                              @"avatarPath": [pathValue isKindOfClass:[NSString class]] ? pathValue : @"",
                              @"fp": fingerprint}];
        }
    }
    TweakFixLog(@"[Spotlight] 联系人过滤统计：保留=%lu 无wxid=%lu 重复=%lu 群=%lu QQ=%lu 类型不符=%lu 公众号=%lu",
                (unsigned long)rows.count, (unsigned long)skippedNoWxid, (unsigned long)skippedDuplicate,
                (unsigned long)skippedChatroom, (unsigned long)skippedQQ, (unsigned long)skippedConType,
                (unsigned long)skippedPublicAccount);
    TweakFixLog(@"[Spotlight] 读取联系人 %lu 个，可索引 %lu 个", (unsigned long)list.count, (unsigned long)rows.count);
    return rows;
}

- (CSSearchableItem *)itemForRow:(NSDictionary *)row {
    @try {
        if (![row isKindOfClass:[NSDictionary class]]) {
            TweakFixLog(@"[Spotlight] itemForRow 跳过：row 类型非法 %@", NSStringFromClass([row class]));
            return nil;
        }
        NSString *wxid = row[@"wxid"];
        if (![wxid isKindOfClass:[NSString class]] || wxid.length == 0) {
            TweakFixLog(@"[Spotlight] itemForRow 跳过：wxid 非法");
            return nil;
        }
        BOOL ios27Diagnostic = TweakFixSpotlightIsIOS27OrLater();
        NSString *contentType = TweakFixSpotlightContentType();
        CSSearchableItemAttributeSet *attributes =
            [[CSSearchableItemAttributeSet alloc] initWithItemContentType:contentType];
        NSString *title = row[@"remark"];
        if (![title isKindOfClass:[NSString class]] || title.length == 0) title = row[@"nick"];
        if (![title isKindOfClass:[NSString class]] || title.length == 0) title = wxid;
        attributes.title = title;

        NSMutableArray<NSString *> *keywords = [NSMutableArray array];
        for (NSString *value in @[row[@"nick"], row[@"fullPY"], row[@"shortPY"], row[@"displayPY"], wxid]) {
            if ([value isKindOfClass:[NSString class]] && value.length > 0 && ![keywords containsObject:value]) {
                [keywords addObject:value];
            }
            if (keywords.count >= 20) break;
        }
        attributes.keywords = keywords;
        attributes.contentDescription = @"微信好友";
        if (!ios27Diagnostic) {
            if (@available(iOS 15.0, *)) {
                attributes.actionIdentifiers = @[kTFSpotlightActionVoiceCall];
            }
        }

        NSData *thumbnail = ios27Diagnostic ? nil : [self thumbnailForWxid:wxid row:row];
        if (thumbnail) {
            attributes.thumbnailData = thumbnail;
            TweakFixLog(@"[Spotlight] 头像读取成功：wxid=%@ contentType=%@ pngLength=%lu",
                        wxid, contentType, (unsigned long)thumbnail.length);
        } else {
            TweakFixLog(@"[Spotlight] 头像未写入：wxid=%@ contentType=%@", wxid, contentType);
        }

        NSString *domainIdentifier = ios27Diagnostic ? nil : kTFSpotlightIdentifierDomain;
        return [[CSSearchableItem alloc] initWithUniqueIdentifier:[kTFSpotlightIdentifierPrefix stringByAppendingString:wxid]
                                                  domainIdentifier:domainIdentifier
                                                      attributeSet:attributes];
    } @catch (NSException *exception) {
        TweakFixLog(@"[Spotlight] itemForRow 异常：name=%@ reason=%@", exception.name, exception.reason);
        return nil;
    }
}

- (NSData *)thumbnailForWxid:(NSString *)wxid row:(NSDictionary *)row {
    if (![wxid isKindOfClass:[NSString class]] || wxid.length == 0) return nil;
    @try {
        id rowAvatarImage = row[@"avatarImage"];
        if ([rowAvatarImage isKindOfClass:[UIImage class]]) {
            NSData *rowData = TweakFixSpotlightThumbnailData((UIImage *)rowAvatarImage);
            if (rowData) return rowData;
        }
        NSString *rowAvatarPath = row[@"avatarPath"];
        UIImage *rowPathImage = TweakFixSpotlightImageFromValue(rowAvatarPath);
        if (rowPathImage) {
            NSData *rowPathData = TweakFixSpotlightThumbnailData(rowPathImage);
            if (rowPathData) return rowPathData;
        }

        Class contactManagerClass = objc_getClass("CContactMgr");
        if (!contactManagerClass) {
            if (kTFSpotlightThumbFailureLogged++ < 3) {
                TweakFixLog(@"[Spotlight] 头像读取失败：CContactMgr 类不存在");
            }
            return nil;
        }
        id contactManager = TweakFixService(@"CContactMgr");
        if (!contactManager) contactManager = TweakFixSchemeService(@"CContactMgr");
        if (!contactManager) {
            if (kTFSpotlightThumbFailureLogged++ < 3) {
                TweakFixLog(@"[Spotlight] 头像读取失败：CContactMgr 实例为空");
            }
            return nil;
        }
        SEL imageSel = NSSelectorFromString(@"getHeadImage:withCategory:");
        if (![contactManager respondsToSelector:imageSel]) {
            if (kTFSpotlightThumbFailureLogged++ < 3) {
                TweakFixSpotlightLogAvatarMethods(contactManager, @"CContactMgr失败点");
                NSMutableArray<NSString *> *candidates = [NSMutableArray array];
                for (NSString *name in @[
                    @"getHeadImage:", @"getHeadImage:withCategory:", @"getHeadImg:", @"getHeadImg:withCategory:",
                    @"headImageForUsrName:", @"headImageForUserName:", @"getContactHeadImage:",
                    @"getAvatarImage:", @"getAvatarImage:withCategory:", @"getImageForUsrName:",
                    @"getImage:withCategory:", @"getHeadImagePath:", @"headImagePathForUsrName:",
                    @"getHeadImagePath:withCategory:"
                ]) {
                    if ([contactManager respondsToSelector:NSSelectorFromString(name)]) [candidates addObject:name];
                }
                TweakFixLog(@"[Spotlight] 头像读取失败：CContactMgr(%@) 不响应 getHeadImage:withCategory:，contactMgrClass=%@，可用候选=%@",
                            NSStringFromClass([contactManager class]),
                            NSStringFromClass(contactManagerClass),
                            candidates.count ? [candidates componentsJoinedByString:@", "] : @"无");
                id firstContact = nil;
                SEL contactSel = NSSelectorFromString(@"getContactByName:");
                if ([contactManager respondsToSelector:contactSel]) {
                    firstContact = ((id (*)(id, SEL, id))objc_msgSend)(contactManager, contactSel, wxid);
                }
                TweakFixSpotlightLogAvatarMethods(firstContact, @"Contact失败点");
            }
            return nil;
        }
        UIImage *image = ((UIImage * (*)(id, SEL, id, NSInteger))objc_msgSend)(contactManager, imageSel, wxid, 0);
        if (![image isKindOfClass:[UIImage class]]) {
            if (kTFSpotlightThumbFailureLogged++ < 3) {
                TweakFixLog(@"[Spotlight] 头像读取失败：wxid=%@ 返回空", wxid);
            }
            return nil;
        }
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(kTFSpotlightThumbSide, kTFSpotlightThumbSide), NO, 1.0);
        [image drawInRect:CGRectMake(0, 0, kTFSpotlightThumbSide, kTFSpotlightThumbSide)];
        UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        NSData *png = scaled ? UIImagePNGRepresentation(scaled) : nil;
        if (!png || png.length == 0 || png.length > kTFSpotlightThumbLimit) {
            if (kTFSpotlightThumbFailureLogged++ < 5) {
                TweakFixLog(@"[Spotlight] 头像读取失败：PNG 无效或过大 wxid=%@ length=%lu",
                            wxid, (unsigned long)png.length);
            }
            return nil;
        }
        return png;
    } @catch (NSException *exception) {
        if (kTFSpotlightThumbFailureLogged++ < 5) {
            TweakFixLog(@"[Spotlight] 头像读取异常：wxid=%@ name=%@ reason=%@", wxid, exception.name, exception.reason);
        }
        return nil;
    }
}

- (void)persistSnapshot:(NSArray<NSDictionary *> *)rows {
    NSMutableArray<NSString *> *ids = [NSMutableArray arrayWithCapacity:rows.count];
    NSMutableDictionary *fingerprints = [NSMutableDictionary dictionaryWithCapacity:rows.count];
    for (NSDictionary *row in rows) {
        NSString *wxid = row[@"wxid"];
        if (![wxid isKindOfClass:[NSString class]] || wxid.length == 0) continue;
        [ids addObject:wxid];
        fingerprints[wxid] = row[@"fp"];
    }
    [_prefs setObject:ids forKey:kTFSpotlightPrefIDs];
    [_prefs setObject:fingerprints forKey:kTFSpotlightPrefFingerprints];
    [_prefs setObject:[NSDate date] forKey:kTFSpotlightPrefLastTime];
    [_prefs synchronize];
}

- (NSArray<NSString *> *)prefixedIdentifiersForWxids:(NSArray<NSString *> *)wxids {
    NSMutableArray<NSString *> *identifiers = [NSMutableArray arrayWithCapacity:wxids.count];
    for (NSString *wxid in wxids) {
        if ([wxid isKindOfClass:[NSString class]] && wxid.length) {
            [identifiers addObject:[kTFSpotlightIdentifierPrefix stringByAppendingString:wxid]];
        }
    }
    return identifiers;
}

- (NSString *)wxidFromUniqueIdentifier:(NSString *)identifier {
    if (![identifier isKindOfClass:[NSString class]]) return nil;
    if (![identifier hasPrefix:kTFSpotlightIdentifierPrefix]) return nil;
    NSString *wxid = [identifier substringFromIndex:kTFSpotlightIdentifierPrefix.length];
    return wxid.length ? wxid : nil;
}

@end

#pragma mark - Spotlight 结果点击 / 生命周期自愈

static BOOL (*orig_TFSpotlightContinueUserActivity)(id, SEL, id, id, id) = NULL;
static BOOL (*orig_TFSpotlightDidFinishLaunching)(id, SEL, id, id) = NULL;
static void (*orig_TFSpotlightDidBecomeActive)(id, SEL, id) = NULL;
static UIViewController *TweakFixTopViewController(void);

static UINavigationController *TFSpotlightTopNavigationController(void) {
    UIViewController *top = TweakFixTopViewController();
    if ([top isKindOfClass:[UINavigationController class]]) return (UINavigationController *)top;
    if (top.navigationController) return top.navigationController;

    UIApplication *app = [UIApplication sharedApplication];
    UIWindow *keyWindow = nil;
    for (UIWindow *window in app.windows) {
        if (window.isKeyWindow) {
            keyWindow = window;
            break;
        }
    }
    if (!keyWindow && app.windows.count) keyWindow = app.windows.firstObject;
    if (!keyWindow) return nil;

    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) return (UINavigationController *)vc;
    return vc.navigationController;
}

static void TFSpotlightStartCallWithWxid(NSString *wxid, BOOL video) {
    if (wxid.length == 0) return;
    @try {
        UIViewController *top = TweakFixTopViewController();
        UINavigationController *nav = nil;
        if ([top isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)top;
        if (!nav) nav = top.navigationController;
        if (!nav) nav = TFSpotlightTopNavigationController();
        NSArray<UIViewController *> *stack = nav.viewControllers ?: @[];
        NSMutableArray<UIViewController *> *candidates = [NSMutableArray array];
        if (top) [candidates addObject:top];
        if ([top isKindOfClass:[UINavigationController class]]) {
            [candidates addObjectsFromArray:((UINavigationController *)top).viewControllers];
        }
        for (UIViewController *vc in stack) [candidates addObject:vc];
        if (nav.visibleViewController) [candidates addObject:nav.visibleViewController];
        if (nav.topViewController) [candidates addObject:nav.topViewController];

        Class msgClass = NSClassFromString(@"BaseMsgContentViewController");
        SEL voiceSel = NSSelectorFromString(@"openVoiceCall");
        SEL videoSel = NSSelectorFromString(@"openVideoCall");
        SEL targetSel = video ? videoSel : voiceSel;
        BOOL didCall = NO;
        for (UIViewController *vc in candidates) {
            if (!vc || !msgClass || ![vc isKindOfClass:msgClass]) continue;
            if (![vc respondsToSelector:targetSel]) {
                TweakFixLog(@"[Spotlight] %@ 不响应 %@", NSStringFromClass([vc class]),
                            video ? @"openVideoCall" : @"openVoiceCall");
                continue;
            }
            ((void (*)(id, SEL))objc_msgSend)(vc, targetSel);
            didCall = YES;
            TweakFixLog(@"[Spotlight] %@触发成功：wxid=%@ vc=%@", video ? @"视频通话" : @"语音通话",
                        wxid, NSStringFromClass([vc class]));
            break;
        }
        if (!didCall) {
            TweakFixLog(@"[Spotlight] %@触发失败：未找到 BaseMsgContentViewController%@",
                        video ? @"视频通话" : @"语音通话", msgClass ? @"" : @"（类不存在）");
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[Spotlight] 通话触发异常：name=%@ reason=%@", exception.name, exception.reason);
    }
}

static void TFSpotlightOpenChatWithWxid(NSString *wxid) {
    if (wxid.length == 0) return;
    @try {
        id contactMgr = TweakFixService(@"CContactMgr");
        if (!contactMgr) contactMgr = TweakFixSchemeService(@"CContactMgr");
        id logicMgr = TweakFixService(@"MMMsgLogicManager");
        if (!logicMgr) logicMgr = TweakFixSchemeService(@"MMMsgLogicManager");
        SEL contactSel = NSSelectorFromString(@"getContactByName:");
        SEL pushSel = NSSelectorFromString(@"PushOtherBaseMsgControllerByContact:navigationController:animated:");
        if (!contactMgr || !logicMgr || ![contactMgr respondsToSelector:contactSel] ||
            ![logicMgr respondsToSelector:pushSel]) {
            TweakFixLog(@"[Spotlight] 打开聊天失败：微信接口不可用 contact=%@ logic=%@",
                        contactMgr ? @"有" : @"空", logicMgr ? @"有" : @"空");
            return;
        }

        id contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, contactSel, wxid);
        if (!contact) {
            TweakFixLog(@"[Spotlight] 打开聊天失败：找不到联系人 %@", wxid);
            return;
        }
        UINavigationController *nav = TFSpotlightTopNavigationController();
        if (!nav) {
            TweakFixLog(@"[Spotlight] 打开聊天失败：拿不到 navigationController");
            return;
        }

        ((void (*)(id, SEL, id, UINavigationController *, BOOL))objc_msgSend)(
            logicMgr, pushSel, contact, nav, YES);
        TweakFixLog(@"[Spotlight] 打开聊天成功：%@ nav=%@", wxid, NSStringFromClass([nav class]));
    } @catch (NSException *exception) {
        TweakFixLog(@"[Spotlight] 打开聊天异常：name=%@ reason=%@", exception.name, exception.reason);
    }
}

static BOOL TweakFixSpotlightContinueUserActivity(id self, SEL _cmd, id application, id activity, id restorationHandler) {
    if ([activity isKindOfClass:[NSUserActivity class]]) {
        NSUserActivity *userActivity = (NSUserActivity *)activity;
        TweakFixLog(@"[Spotlight] continueUserActivity type=%@ userInfo=%@",
                    userActivity.activityType, userActivity.userInfo);
        BOOL isCoreSpotlightActivity =
            [userActivity.activityType isEqualToString:CSSearchableItemActionType] ||
            [userActivity.activityType isEqualToString:CSSearchableItemActivityIdentifier];
        if (isCoreSpotlightActivity) {
            NSString *uid = userActivity.userInfo[CSSearchableItemActivityIdentifier];
            if (![uid isKindOfClass:[NSString class]]) {
                uid = userActivity.userInfo[@"kMDItemIdentifier"];
            }
            NSString *wxid = [[TweakFixSpotlightIndexer sharedIndexer] wxidFromUniqueIdentifier:uid];
            NSString *action = nil;
            if (@available(iOS 15.0, *)) {
                action = userActivity.userInfo[CSActionIdentifier];
            }
            TweakFixLog(@"[Spotlight] 解析索引 uid=%@ wxid=%@ action=%@", uid, wxid, action ?: @"无");
            if (wxid.length) {
                BOOL voiceAction = [action isEqualToString:kTFSpotlightActionVoiceCall];
                TweakFixLog(@"[Spotlight] 点击索引结果：%@%@", wxid,
                            voiceAction ? @"（语音按钮）" : @"（打开聊天）");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    TFSpotlightOpenChatWithWxid(wxid);
                    if (voiceAction) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                                       dispatch_get_main_queue(), ^{
                            TFSpotlightStartCallWithWxid(wxid, NO);
                        });
                    }
                });
                return YES;
            }
        }
    }
    if (orig_TFSpotlightContinueUserActivity) {
        return orig_TFSpotlightContinueUserActivity(self, _cmd, application, activity, restorationHandler);
    }
    return NO;
}

static BOOL TweakFixSpotlightDidFinishLaunching(id self, SEL _cmd, id application, id launchOptions) {
    BOOL result = orig_TFSpotlightDidFinishLaunching
        ? orig_TFSpotlightDidFinishLaunching(self, _cmd, application, launchOptions)
        : YES;
    if (SpotlightContactsEnabled()) {
        TweakFixEnsureSpotlightInfoPlistActions();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [[TweakFixSpotlightIndexer sharedIndexer] refreshIfNeeded];
        });
    }
    return result;
}

static void TweakFixSpotlightDidBecomeActive(id self, SEL _cmd, id application) {
    if (orig_TFSpotlightDidBecomeActive) orig_TFSpotlightDidBecomeActive(self, _cmd, application);
    if (SpotlightContactsEnabled()) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [[TweakFixSpotlightIndexer sharedIndexer] refreshIfNeeded];
        });
    }
}

static void TweakFixForwardPostJSON(NSDictionary *payload) {
    NSString *webhook = ForwardWebhook();
    if (webhook.length == 0) {
        return;
    }
    NSURL *url = [NSURL URLWithString:webhook];
    if (!url) {
        TweakFixLog(@"[Forward] Webhook 地址非法：%@", webhook);
        return;
    }
    NSError *jsonError = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonError];
    if (!body) {
        TweakFixLog(@"[Forward] 组装 JSON 失败：%@", jsonError.localizedDescription);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 15.0;
    [request setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"TweakFix/1.0" forHTTPHeaderField:@"User-Agent"];
    request.HTTPBody = body;

    UIBackgroundTaskIdentifier bgTask = TweakFixBeginForwardBackgroundTask(@"webhook POST");
    TweakFixLog(@"[Forward] Webhook 请求开始 状态=%@ 锁屏=%@ 保活=%@",
                TweakFixAppStateDescription(),
                TweakFixScreenIsLocked() ? @"是" : @"否",
                TweakFixKeepAliveStateDescription());

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
                                                             completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error) {
            TweakFixLog(@"[Forward] Webhook 推送失败(%ld)：%@ 状态=%@", (long)status, error.localizedDescription, TweakFixAppStateDescription());
        } else {
            TweakFixLog(@"[Forward] Webhook 推送成功(%ld)：%@ 状态=%@", (long)status, payload[@"chat_id"] ?: @"", TweakFixAppStateDescription());
        }
        TweakFixEndForwardBackgroundTask(bgTask, @"webhook completion");
    }];
    [task resume];
}

// 收到一条消息：判定私聊/群聊、白名单、组装字段并 POST
static void TweakFixForwardHandleIncomingMessage(id wrap) {
    if (!wrap || !ForwardEnabled() || ForwardWebhook().length == 0) {
        return;
    }

    TweakFixLog(@"[Forward] 收到消息入口 状态=%@ 锁屏=%@ 保活=%@",
                TweakFixAppStateDescription(),
                TweakFixScreenIsLocked() ? @"是" : @"否",
                TweakFixKeepAliveStateDescription());

    NSString *from = TweakFixGetObject(wrap, @"m_nsFromUsr") ?: @"";
    NSString *to = TweakFixGetObject(wrap, @"m_nsToUsr") ?: @"";
    NSString *realChat = TweakFixGetObject(wrap, @"m_nsRealChatUsr") ?: @"";
    if (![from isKindOfClass:[NSString class]]) from = @"";
    if (![to isKindOfClass:[NSString class]]) to = @"";
    if (![realChat isKindOfClass:[NSString class]]) realChat = @"";

    NSString *selfId = TweakFixCurrentWxid();
    if (from.length > 0 && selfId.length > 0 && [from isEqualToString:selfId]) {
        return; // 自己发出的消息不转发，避免回环
    }

    BOOL isGroup = NO;
    NSString *chat = nil;
    NSString *sender = from;

    if (IsGroupChatName(realChat)) {
        isGroup = YES;
        chat = realChat;
        sender = TweakFixExtractGroupSender(wrap, from);
    } else if (IsGroupChatName(from)) {
        isGroup = YES;
        chat = from;
        sender = TweakFixExtractGroupSender(wrap, from);
    } else if (IsGroupChatName(to)) {
        isGroup = YES;
        chat = to;
        sender = from;
    } else {
        isGroup = NO;
        chat = from.length > 0 ? from : to;
        sender = from;
    }

    if (chat.length == 0) {
        return;
    }

    if (isGroup) {
        if (![ForwardGroupWhitelist() containsObject:chat]) {
            return; // 未勾选的群不转发
        }
    } else if (!ForwardPrivateEnabled()) {
        return;
    }

    NSInteger typeCode = (NSInteger)TweakFixGetUInt(wrap, @"m_uiMessageType");
    NSString *content = TweakFixGetObject(wrap, @"m_nsContent") ?: @"";
    if (![content isKindOfClass:[NSString class]]) {
        content = [content description] ?: @"";
    }
    // 系统提示类消息不转发，避免刷屏
    if (typeCode == 10000 || typeCode == 10002) {
        return;
    }

    // 超出时间限制的消息直接丢弃（本地补发/离线堆积的老消息）
    NSInteger maxMinutes = ForwardMaxMinutes();
    if (maxMinutes > 0) {
        unsigned int createTime = TweakFixGetUInt(wrap, @"m_uiCreateTime");
        if (createTime > 0) {
            NSTimeInterval age = [[NSDate date] timeIntervalSince1970] - (NSTimeInterval)createTime;
            if (age > (NSTimeInterval)maxMinutes * 60) {
                TweakFixLog(@"[Forward] 丢弃超时消息：%@（%ld 秒前）", chat, (long)age);
                return;
            }
        }
    }
    // 对齐 WeChatFerry 的 WxMsg 回调字段
    unsigned int msgId = TweakFixGetUInt(wrap, @"m_uiMesLocalID");
    if (msgId == 0) {
        msgId = (unsigned int)TweakFixGetUInt(wrap, @"m_uiMesSvrID");
    }
    BOOL isAt = NO;
    if (isGroup && selfId.length > 0) {
        NSString *src = TweakFixGetObject(wrap, @"m_nsMsgSource");
        if ([src isKindOfClass:[NSString class]]) {
            NSString *atPattern = [NSString stringWithFormat:@"<atusername><!\\[CDATA\\[%@\\]\\]></atusername>", selfId];
            if ([src rangeOfString:atPattern].location != NSNotFound ||
                [src rangeOfString:[NSString stringWithFormat:@"<atusername>%@</atusername>", selfId]].location != NSNotFound) {
                isAt = YES;
            }
        }
    }
    NSString *userName = TweakFixDisplayNameForUsr(sender);
    NSString *chatName = TweakFixDisplayNameForUsr(chat);
    if (isGroup) {
        NSString *rawSource = TweakFixGetObject(wrap, @"m_nsMsgSource") ?: @"";
        NSString *rawContent = TweakFixGetObject(wrap, @"m_nsContent") ?: @"";
        TweakFixLog(@"[Forward][Diag] group=%@ from=%@ realChat=%@ sender=%@ source=%.200@ content=%.200@",
                    chat, from, realChat, sender, rawSource, rawContent);
    }
    NSDictionary *payload = @{
        @"id"        : @(msgId),
        @"type"      : @(typeCode),
        @"ts"        : @((long long)[[NSDate date] timeIntervalSince1970]),
        @"chat_id"   : (isGroup ? chat : chat),
        @"chat_name" : chatName ?: @"",
        @"user_id"   : sender ?: @"",
        @"user_name" : userName ?: @"",
        @"content"   : content ?: @"",
        @"is_group"  : @(isGroup),
        @"is_self"   : @(NO),
        @"is_at"     : @(isAt)
    };
    TweakFixLog(@"[Forward] 转发 %@ %@ -> %@", isGroup ? @"群聊" : @"私聊", chat, TweakFixMsgTypeName(typeCode));
    TweakFixForwardPostJSON(payload);
}

#pragma mark - 本地 HTTP 服务

static int gTweakFixListenFD = -1;
static NSInteger gTweakFixListenPort = 0;

// 枚举当前所有 IPv4 接口：name -> ip（同名接口取第一个）
static NSDictionary *TweakFixCurrentIPv4Map(void) {
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    struct ifaddrs *addrs = NULL;
    if (getifaddrs(&addrs) != 0) {
        return map;
    }
    for (struct ifaddrs *item = addrs; item != NULL; item = item->ifa_next) {
        if (!item->ifa_addr || item->ifa_addr->sa_family != AF_INET) {
            continue;
        }
        NSString *name = [NSString stringWithUTF8String:item->ifa_name] ?: @"";
        if (name.length == 0 || [name hasPrefix:@"lo"]) {
            continue;
        }
        struct sockaddr_in *addr = (struct sockaddr_in *)item->ifa_addr;
        NSString *ip = [NSString stringWithUTF8String:inet_ntoa(addr->sin_addr)] ?: @"";
        if (ip.length == 0 || [ip hasPrefix:@"127."] || [ip isEqualToString:@"0.0.0.0"]) {
            continue;
        }
        if (!map[name]) {
            map[name] = ip;
        }
    }
    freeifaddrs(addrs);
    return map;
}

static BOOL TweakFixIsPrivateIPv4(NSString *ip) {
    NSArray<NSString *> *parts = [ip componentsSeparatedByString:@"."];
    if (parts.count != 4) {
        return NO;
    }
    NSInteger a = [parts[0] integerValue];
    NSInteger b = [parts[1] integerValue];
    if (a == 10) {
        return YES;
    }
    if (a == 192 && b == 168) {
        return YES;
    }
    if (a == 172 && b >= 16 && b <= 31) {
        return YES;
    }
    return NO;
}

static NSString *TweakFixDetectWiFiIPAddress(void) {
    NSDictionary *map = TweakFixCurrentIPv4Map();
    TweakFixLog(@"[LocalAPI] 接口地址：%@", map);
    // iOS 的 Wi-Fi 通常是 en0；个人热点共享给其他设备时是 bridge100
    for (NSString *name in @[ @"en0", @"en1", @"bridge100" ]) {
        NSString *ip = map[name];
        if (ip.length > 0) {
            return ip;
        }
    }
    // 兜底：只接受私网地址，跳过蜂窝（pdp_ip）与隧道（utun），避免显示成蜂窝地址
    for (NSString *name in map) {
        if ([name hasPrefix:@"pdp_ip"] || [name hasPrefix:@"utun"] || [name hasPrefix:@"ipsec"]) {
            continue;
        }
        NSString *ip = map[name];
        if (TweakFixIsPrivateIPv4(ip)) {
            return ip;
        }
    }
    return nil;
}

static NSString *TweakFixWiFiIPAddress(void) {
    NSString *manual = LocalAPIIPManual();
    if (manual.length > 0) {
        return manual;
    }
    return TweakFixDetectWiFiIPAddress();
}

static NSString *TweakFixLocalAPIAddress(void) {
    NSString *ip = TweakFixWiFiIPAddress();
    if (ip.length == 0) {
        return [NSString stringWithFormat:@"http://未连接Wi-Fi:%ld", (long)LocalAPIPort()];
    }
    return [NSString stringWithFormat:@"http://%@:%ld", ip, (long)LocalAPIPort()];
}

static void TweakFixHTTPWriteJSON(int fd, int statusCode, NSDictionary *json) {
    NSData *body = [NSJSONSerialization dataWithJSONObject:(json ?: @{}) options:0 error:NULL];
    NSString *head = [NSString stringWithFormat:
                      @"HTTP/1.1 %d %@\r\n"
                      @"Content-Type: application/json; charset=utf-8\r\n"
                      @"Content-Length: %lu\r\n"
                      @"Connection: close\r\n"
                      @"Access-Control-Allow-Origin: *\r\n"
                      @"Access-Control-Allow-Headers: *\r\n\r\n",
                      statusCode,
                      statusCode == 200 ? @"OK" : @"Bad Request",
                      (unsigned long)body.length];
    NSData *headData = [head dataUsingEncoding:NSUTF8StringEncoding];
    if (headData.length > 0) {
        write(fd, headData.bytes, headData.length);
    }
    if (body.length > 0) {
        write(fd, body.bytes, body.length);
    }
}

static NSInteger TweakFixTypeCodeFromValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value integerValue];
    }
    NSString *text = [[value description] lowercaseString] ?: @"";
    if ([text isEqualToString:@"text"] || [text isEqualToString:@"1"]) return 1;
    if ([text isEqualToString:@"image"] || [text isEqualToString:@"photo"] || [text isEqualToString:@"3"]) return 3;
    if ([text isEqualToString:@"voice"] || [text isEqualToString:@"audio"] || [text isEqualToString:@"34"]) return 34;
    if ([text isEqualToString:@"video"] || [text isEqualToString:@"43"]) return 43;
    if ([text isEqualToString:@"gif"]) return 47;
    if ([text isEqualToString:@"sticker"] || [text isEqualToString:@"emoticon"] || [text isEqualToString:@"47"]) return 47;
    if ([text isEqualToString:@"link"] || [text isEqualToString:@"app"] || [text isEqualToString:@"49"]) return 49;
    return 1;
}

static NSString *TweakFixFirstString(NSDictionary *body, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id value = body[key];
        if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
            return value;
        }
        if ([value isKindOfClass:[NSNumber class]]) {
            return [value stringValue];
        }
    }
    return @"";
}

// 处理 /send：解析 to / type / content / url，线程安全地投递到主线程发送
static NSDictionary *TweakFixHandleSendPayload(NSDictionary *body) {
    NSString *toUser = TweakFixFirstString(body, @[ @"to", @"wxid", @"chatId", @"chat", @"toUser", @"userName" ]);
    NSString *content = TweakFixFirstString(body, @[ @"content", @"text", @"message" ]);
    NSString *mediaURL = TweakFixFirstString(body, @[ @"url", @"mediaUrl", @"media", @"imageUrl", @"videoUrl" ]);
    id rawType = body[@"type"] ?: body[@"msgType"];
    NSInteger typeCode = TweakFixTypeCodeFromValue(rawType ?: @1);

    // 统一约定：图片/表情/视频/语音的地址也放在 content 里；未单独提供 url 时取 content
    if (mediaURL.length == 0 && ([content hasPrefix:@"http://"] || [content hasPrefix:@"https://"])) {
        mediaURL = content;
    }
    // GIF 默认按自定义表情/动图发送；即便显式传了图片类型也纠正为表情类型
    if ([[[mediaURL pathExtension] lowercaseString] isEqualToString:@"gif"]) {
        typeCode = 47;
    }

    if (toUser.length == 0) {
        return @{ @"ok": @NO, @"error": @"missing to/wxid/chatId" };
    }

    // 图片/表情/视频/语音：先下载缓存再发送（异步）
    if ((typeCode == 3 || typeCode == 43 || typeCode == 34 || typeCode == 47) && mediaURL.length > 0) {
        if (![mediaURL hasPrefix:@"http://"] && ![mediaURL hasPrefix:@"https://"]) {
            return @{ @"ok": @NO, @"error": @"media url must start with http(s)" };
        }
        TweakFixDownloadAndSendMedia(toUser, typeCode, mediaURL);
        return @{ @"ok": @YES, @"queued": @YES, @"to": toUser, @"type": TweakFixMsgTypeName(typeCode) };
    }

    if (content.length == 0 && mediaURL.length == 0) {
        return @{ @"ok": @NO, @"error": @"missing content" };
    }

    NSString *text = content.length > 0 ? content : mediaURL;
    dispatch_async(dispatch_get_main_queue(), ^{
        TweakFixSendTextMessage(toUser, text);
    });
    return @{ @"ok": @YES, @"to": toUser, @"type": @"text" };
}

static NSArray *TweakFixVoiceLogTail(void) {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *file = [dir stringByAppendingPathComponent:@"TweakFix_voice.log"];
    NSString *text = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL];
    if (text.length == 0) return @[];
    NSArray *lines = [text componentsSeparatedByString:@"\n"];
    NSMutableArray *tail = [NSMutableArray array];
    NSInteger start = MAX(0, (NSInteger)lines.count - 12);
    for (NSInteger i = start; i < (NSInteger)lines.count; i++) {
        NSString *l = lines[(NSUInteger)i];
        if (l.length > 0) [tail addObject:l];
    }
    return tail;
}

static void TweakFixHTTPHandleClient(int clientFD) {
    struct timeval timeout = { 10, 0 };
    setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));

    NSMutableData *buffer = [NSMutableData data];
    NSData *headerSeparator = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSInteger headerEnd = -1;
    char chunk[2048];

    while (buffer.length < 256 * 1024) {
        ssize_t got = recv(clientFD, chunk, sizeof(chunk), 0);
        if (got <= 0) {
            break;
        }
        [buffer appendBytes:chunk length:(NSUInteger)got];
        NSRange searchRange = NSMakeRange(0, buffer.length);
        NSRange found = [buffer rangeOfData:headerSeparator options:0 range:searchRange];
        if (found.location != NSNotFound) {
            headerEnd = (NSInteger)NSMaxRange(found);
            break;
        }
    }

    if (headerEnd <= 0) {
        TweakFixHTTPWriteJSON(clientFD, 400, @{ @"ok": @NO, @"error": @"bad request" });
        close(clientFD);
        return;
    }

    NSString *headerText = [[NSString alloc] initWithData:[buffer subdataWithRange:NSMakeRange(0, (NSUInteger)headerEnd)]
                                                  encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *lines = [headerText componentsSeparatedByString:@"\r\n"];
    NSString *requestLine = lines.count > 0 ? lines[0] : @"";
    NSArray<NSString *> *parts = [requestLine componentsSeparatedByString:@" "];
    NSString *method = parts.count > 0 ? parts[0] : @"";
    NSString *rawPath = parts.count > 1 ? parts[1] : @"/";

    NSMutableDictionary<NSString *, NSString *> *headers = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        NSString *name = [[line substringToIndex:colon.location] lowercaseString];
        NSString *value = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (name.length > 0) headers[name] = value;
    }

    NSInteger contentLength = [headers[@"content-length"] integerValue];
    NSMutableData *bodyData = [[buffer subdataWithRange:NSMakeRange((NSUInteger)headerEnd, buffer.length - (NSUInteger)headerEnd)] mutableCopy];
    while ((NSInteger)bodyData.length < contentLength) {
        ssize_t got = recv(clientFD, chunk, sizeof(chunk), 0);
        if (got <= 0) break;
        [bodyData appendBytes:chunk length:(NSUInteger)got];
    }

    NSString *path = rawPath;
    NSString *query = @"";
    NSRange question = [rawPath rangeOfString:@"?"];
    if (question.location != NSNotFound) {
        path = [rawPath substringToIndex:question.location];
        query = [rawPath substringFromIndex:NSMaxRange(question)];
    }

    // 可选 Token 校验：设置后请求需带 ?token=xxx 或 X-Auth-Token / X-Token 头
    NSString *token = LocalAPIToken();
    if (token.length > 0) {
        NSString *provided = headers[@"x-auth-token"] ?: headers[@"x-token"] ?: @"";
        if (provided.length == 0) {
            for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
                if ([pair hasPrefix:@"token="]) {
                    provided = [pair substringFromIndex:6];
                }
            }
        }
        if (![provided isEqualToString:token]) {
            TweakFixHTTPWriteJSON(clientFD, 403, @{ @"ok": @NO, @"error": @"invalid token" });
            close(clientFD);
            return;
        }
    }

    if ([path isEqualToString:@"/status"]) {
        TweakFixHTTPWriteJSON(clientFD, 200, @{
            @"ok": @YES,
            @"version": kPluginVersion ?: @"",
            @"wxid": TweakFixCurrentWxid() ?: @"",
            @"port": @(LocalAPIPort()),
            @"forward": @(ForwardEnabled() && ForwardWebhook().length > 0),
            @"privateForward": @(ForwardPrivateEnabled()),
            @"groups": @(ForwardGroupWhitelist().count),
            @"lastSend": gTweakFixLastSendDetail ?: @"",
            @"trace": gTweakFixSendTrace ?: @[],
            @"voiceLog": TweakFixVoiceLogTail() ?: @[]
        });
        close(clientFD);
        return;
    }

    if (![path isEqualToString:@"/send"] && ![path isEqualToString:@"/api/send"]) {
        TweakFixHTTPWriteJSON(clientFD, 404, @{ @"ok": @NO, @"error": @"not found" });
        close(clientFD);
        return;
    }

    if (![method isEqualToString:@"POST"]) {
        TweakFixHTTPWriteJSON(clientFD, 405, @{ @"ok": @NO, @"error": @"use POST" });
        close(clientFD);
        return;
    }

    id json = nil;
    if (bodyData.length > 0) {
        json = [NSJSONSerialization JSONObjectWithData:bodyData options:0 error:NULL];
    }
    if (![json isKindOfClass:[NSDictionary class]]) {
        TweakFixHTTPWriteJSON(clientFD, 400, @{ @"ok": @NO, @"error": @"body must be JSON object" });
        close(clientFD);
        return;
    }

    NSDictionary *result = TweakFixHandleSendPayload((NSDictionary *)json);
    TweakFixHTTPWriteJSON(clientFD, [result[@"ok"] boolValue] ? 200 : 400, result);
    close(clientFD);
}

static void TweakFixHTTPStopServer(void) {
    if (gTweakFixListenFD >= 0) {
        close(gTweakFixListenFD);
        gTweakFixListenFD = -1;
        gTweakFixListenPort = 0;
        TweakFixLog(@"[LocalAPI] 已停止");
    }
}

static BOOL TweakFixHTTPStartServer(NSInteger port) {
    if (gTweakFixListenFD >= 0 && gTweakFixListenPort == port) {
        return YES;
    }
    TweakFixHTTPStopServer();

    int listenFD = socket(AF_INET, SOCK_STREAM, 0);
    if (listenFD < 0) {
        TweakFixLog(@"[LocalAPI] socket 创建失败：%s", strerror(errno));
        return NO;
    }
    int reuse = 1;
    setsockopt(listenFD, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((unsigned short)port);

    if (bind(listenFD, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        TweakFixLog(@"[LocalAPI] 端口 %ld 绑定失败：%s", (long)port, strerror(errno));
        close(listenFD);
        return NO;
    }
    if (listen(listenFD, 16) != 0) {
        TweakFixLog(@"[LocalAPI] listen 失败：%s", strerror(errno));
        close(listenFD);
        return NO;
    }

    gTweakFixListenFD = listenFD;
    gTweakFixListenPort = port;
    TweakFixLog(@"[LocalAPI] 已启动 %@", TweakFixLocalAPIAddress());

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        while (gTweakFixListenFD >= 0) {
            int clientFD = accept(gTweakFixListenFD, NULL, NULL);
            if (clientFD < 0) {
                if (errno == EINTR) continue;
                break;
            }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                @try {
                    TweakFixHTTPHandleClient(clientFD);
                } @catch (NSException *exception) {
                    TweakFixLog(@"[LocalAPI] 处理请求异常：%@", exception.reason);
                    close(clientFD);
                }
            });
        }
    });
    return YES;
}

static void TweakFixHTTPRestartServerIfNeeded(void) {
    if (LocalAPIEnabled()) {
        TweakFixHTTPStartServer(LocalAPIPort());
    } else {
        TweakFixHTTPStopServer();
    }
}

static NSHashTable *g_hiddenURLLabels;

// 判断文本是否像网址/域名
static BOOL IsURLText(NSString *text) {
    if (text.length == 0 || [text containsString:@" "]) {
        return NO;
    }
    if ([text containsString:@"://"]) {
        return YES;
    }
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^[a-zA-Z0-9][a-zA-Z0-9-]*(\\.[a-zA-Z0-9-]+)+([/:][^ ]*)?$"
                                                                           options:0
                                                                             error:NULL];
    return [regex numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)] > 0;
}

// 递归扫描视图，隐藏/恢复形似网址的 UILabel
static void ScanAndApply(UIView *view, BOOL hide) {
    if (!view) {
        return;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        if (label.text.length && IsURLText(label.text)) {
            if (hide) {
                if (!label.hidden) {
                    label.hidden = YES;
                    if (![g_hiddenURLLabels containsObject:label]) {
                        [g_hiddenURLLabels addObject:label];
                        TweakFixLog(@"[TweakFix] hide browser URL label: %@", label.text);
                    }
                }
            } else {
                label.hidden = NO;
                [g_hiddenURLLabels removeObject:label];
            }
        }
        return;
    }
    for (UIView *sub in view.subviews) {
        ScanAndApply(sub, hide);
    }
}

// 只扫描导航栏子树，避免误伤页面内容
static void ScanNavBarsInView(UIView *view, BOOL hide) {
    if (!view) {
        return;
    }
    if ([view isKindOfClass:[UINavigationBar class]]) {
        ScanAndApply(view, hide);
        return;
    }
    for (UIView *sub in view.subviews) {
        ScanNavBarsInView(sub, hide);
    }
}

static void (*orig_UINavigationBarLayoutSubviews)(id, SEL);

static void TweakFixUINavigationBarLayoutSubviews(id self, SEL _cmd) {
    orig_UINavigationBarLayoutSubviews(self, _cmd);
    if (BrowserURLHideEnabled()) {
        ScanAndApply(self, YES);
    } else {
        for (UILabel *label in g_hiddenURLLabels) {
            label.hidden = NO;
        }
        [g_hiddenURLLabels removeAllObjects];
    }
}

static void RegisterTweakFixPlugin(void) {
    Class managerClass = NSClassFromString(@"WCPluginsMgr");
    if (!managerClass) {
        TweakFixLog(@"[TweakFix] WCPluginsMgr 不存在，跳过插件页注册");
        return;
    }

    @try {
        WCPluginsMgr *manager = [managerClass sharedInstance];
        if (!manager) {
            TweakFixLog(@"[TweakFix] WCPluginsMgr sharedInstance 为空，跳过插件页注册");
            return;
        }
        [manager registerControllerWithTitle:@"请求拦截"
                                     version:kPluginVersion
                                  controller:@"TweakFixSettingsViewController"];
        TweakFixLog(@"[TweakFix] 已通过 WCPluginsMgr 注册插件页");
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] WCPluginsMgr 注册失败：%@", exception);
    }
}

// 默认拦截 URL 列表
static NSArray *DefaultURLs(void) {
    return @[ @"https://wcrefine.iosrxwy.com/api.php" ];
}

// v0.0.8 的旧默认列表（4 条），用于迁移
static BOOL IsLegacyDefaultList(NSArray *list) {
    NSArray *legacy = @[
        @"https://wcrefine.iosrxwy.com/api.php",
        @"https://wcrefine.iosrxwy.com/api",
        @"https://wcrefine.iosxwy.com/api.php",
        @"https://wcrefine.uiosxwy.com/api.php",
    ];
    return [list isEqualToArray:legacy];
}

// 读取配置的拦截 URL 列表（从未设置过时返回默认列表）
static NSArray *ConfiguredURLStrings(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id stored = [defaults objectForKey:kURLsKey];
    if (stored == nil) {
        return DefaultURLs();
    }
    if ([stored isKindOfClass:[NSArray class]]) {
        if (IsLegacyDefaultList(stored)) {
            return DefaultURLs();
        }
        return stored;
    }
    return @[];
}

// 被禁用的规则：仍然保留在配置里，但不参与匹配
static NSArray<NSString *> *DisabledURLStrings(void) {
    id stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kDisabledURLsKey];
    return [stored isKindOfClass:[NSArray class]] ? stored : @[];
}

static BOOL IsURLDisabled(NSString *pattern) {
    return pattern.length > 0 && [DisabledURLStrings() containsObject:pattern];
}

static void SetURLDisabled(NSString *pattern, BOOL disabled) {
    if (pattern.length == 0) {
        return;
    }
    NSMutableArray *list = [NSMutableArray arrayWithArray:DisabledURLStrings()];
    if (disabled) {
        if (![list containsObject:pattern]) {
            [list addObject:pattern];
        }
    } else {
        [list removeObject:pattern];
    }
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:kDisabledURLsKey];
}

// ============ 自定义响应配置 ============

// 可选的响应格式（同时决定 Content-Type）
static NSArray<NSString *> *ResponseTypeKeys(void) {
    return @[
        @"text/plain",
        @"text/html",
        @"application/json",
        @"application/xml",
        @"application/javascript",
        kResponseTypeEmpty,
    ];
}

static NSString *ResponseTypeLabel(NSString *key) {
    if ([key isEqualToString:@"text/plain"]) {
        return @"纯文本 text/plain";
    }
    if ([key isEqualToString:@"text/html"]) {
        return @"HTML text/html";
    }
    if ([key isEqualToString:@"application/json"]) {
        return @"JSON application/json";
    }
    if ([key isEqualToString:@"application/xml"]) {
        return @"XML application/xml";
    }
    if ([key isEqualToString:@"application/javascript"]) {
        return @"JS application/javascript";
    }
    if ([key isEqualToString:kResponseTypeEmpty]) {
        return @"空响应（200 无内容）";
    }
    return key;
}

// 当前配置的响应格式 key（默认 text/plain）
static NSString *ConfiguredResponseType(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kResponseTypeKey];
    if (value.length > 0 && [ResponseTypeKeys() containsObject:value]) {
        return value;
    }
    return @"text/plain";
}

// 当前配置的响应内容（默认“请求已被拦截”）
static NSString *ConfiguredResponseBody(void) {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:kResponseBodyKey];
    return value ?: kBlockedText;
}

// 空响应：返回 200 但不带任何内容
static BOOL ResponseIsEmpty(void) {
    return [ConfiguredResponseType() isEqualToString:kResponseTypeEmpty];
}

// 实际写入 HTTP 头的 Content-Type（空响应返回 nil）
static NSString *ResponseContentTypeHeader(void) {
    if (ResponseIsEmpty()) {
        return nil;
    }
    return [ConfiguredResponseType() stringByAppendingString:@"; charset=utf-8"];
}

// 实际要吐出的 body
static NSData *ResponseBodyData(void) {
    if (ResponseIsEmpty()) {
        return [NSData data];
    }
    NSString *body = ConfiguredResponseBody();
    return [body dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
}

// ============ URL 匹配：前缀匹配 + * 泛匹配 ============

static NSMutableDictionary *g_wildcardRegexCache;
static NSObject *g_wildcardRegexLock;

// 把 https://*.tweak.com 这类模式编译成正则（* 匹配任意字符）
static NSRegularExpression *WildcardRegexForPattern(NSString *pattern) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        g_wildcardRegexCache = [[NSMutableDictionary alloc] init];
        g_wildcardRegexLock = [[NSObject alloc] init];
    });
    @synchronized (g_wildcardRegexLock) {
        NSRegularExpression *cached = g_wildcardRegexCache[pattern];
        if (cached) {
            return cached;
        }
        static NSString *const regexMetaCharacters = @"\\^$.|?+()[]{}";
        NSMutableString *escaped = [NSMutableString string];
        for (NSUInteger i = 0; i < pattern.length; i++) {
            unichar c = [pattern characterAtIndex:i];
            if (c == '*') {
                [escaped appendString:@".*"];
                continue;
            }
            if ([regexMetaCharacters rangeOfString:[NSString stringWithCharacters:&c length:1]].location != NSNotFound) {
                [escaped appendString:@"\\"];
            }
            [escaped appendFormat:@"%C", c];
        }
        // 以 * 结尾表示后续任意；否则只允许继续拼路径/查询，避免 *.tweak.com 误命中 tweak.com.evil.com
        NSString *suffix = [pattern hasSuffix:@"*"] ? @"" : @"(?:[/?#].*)?$";
        NSString *expression = [NSString stringWithFormat:@"^%@%@", escaped, suffix];
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:expression
                                                                              options:NSRegularExpressionCaseInsensitive
                                                                                error:NULL];
        if (regex) {
            g_wildcardRegexCache[pattern] = regex;
        }
        return regex;
    }
}

// 命中规则：不含 * 时按前缀匹配（兼容旧配置）；含 * 时按泛匹配，如 https://*.tweak.com、https://a.baidu.com/api=*
static BOOL URLMatches(NSURL *url) {
    if (!url) {
        return NO;
    }
    NSString *absolute = url.absoluteString.lowercaseString;
    if (absolute.length == 0) {
        return NO;
    }
    for (id entry in ConfiguredURLStrings()) {
        if (![entry isKindOfClass:[NSString class]]) {
            continue;
        }
        NSString *pattern = [(NSString *)entry lowercaseString];
        if (pattern.length == 0) {
            continue;
        }
        if (IsURLDisabled((NSString *)entry)) {
            continue; // 该条规则已被禁用
        }
        if ([pattern containsString:@"*"]) {
            NSRegularExpression *regex = WildcardRegexForPattern(pattern);
            if (regex && [regex numberOfMatchesInString:absolute options:0 range:NSMakeRange(0, absolute.length)] > 0) {
                return YES;
            }
        } else if ([absolute hasPrefix:pattern]) {
            return YES;
        }
    }
    return NO;
}

// ============ 恢复旧版卡包页面 ============
//
// 微信把“我 → 卡包”入口热更新成了复杂的商家卡片流（V2 / 服务端驱动），
// 微信自带也没有可复用的简洁四入口页面。现改为自建一个标题为“卡包”的
// 列表页（LegacyCardHomeViewController，见下文），固定优惠券 / 会员卡 /
// 交通卡 / 票证四个入口。旧的“切回 V1 / WCCardPackageViewController”方案
// 因观感差异大已移除。

// 设置里显示的旧卡包实现（兼容历史配置，设置页仍引用）
static NSString *ConfiguredOldCardPageClass(void) {
    NSString *configured = [[NSUserDefaults standardUserDefaults] stringForKey:kOldCardPageClassKey];
    return configured.length > 0 ? configured : @"自动";
}

// ============ 补齐首页缺失的入口（会员卡 / 卡券）============
//
// 首页顶部入口来自服务端下发的 GetMktCardHomePageResponse.cardHomePageTopCellList，
// 热更新后可能少项。这里只在“卡包页自己”的数据里补两条入口：
//   会员卡 -> WCMktMemberCardHomeViewController
//   卡券   -> WCMktCouponHomeViewController（券和礼品卡列表）
// 不 hook 任何全局类（UINavigationController 之类），避免影响面扩大。

static NSString *const kMemberCardJumpMarker = @"apiblocker://membercard";
static NSString *const kCouponJumpMarker = @"apiblocker://coupon";
static BOOL g_legacyInjectionDisabled = NO; // 补位失败过就停用，避免反复踩坑

// 只 hook “类自己实现”的方法：如果方法是从父类继承的，
// MSHookMessageEx 取到的 orig 可能已经是别人装上的 hook，会形成递归。
static BOOL ClassImplementsMethod(Class cls, SEL sel) {
    if (!cls) {
        return NO;
    }
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) {
        return NO;
    }
    Class super = class_getSuperclass(cls);
    if (!super) {
        return YES;
    }
    Method superMethod = class_getInstanceMethod(super, sel);
    return (superMethod == NULL) || (method != superMethod);
}

#pragma mark - 打开 Url Scheme

static id TweakFixCurrentServiceCenter(void) {
    Class ctx = NSClassFromString(@"MMContext");
    if (ctx && [ctx respondsToSelector:@selector(currentContext)]) {
        id context = [ctx currentContext];
        if (context) return context;
    }
    Class center = NSClassFromString(@"MMServiceCenter");
    if (center && [center respondsToSelector:@selector(defaultCenter)]) {
        return [center defaultCenter];
    }
    return nil;
}

static id TweakFixSchemeService(NSString *className) {
    Class cls = NSClassFromString(className);
    if (!cls) {
        return nil;
    }
    id center = TweakFixCurrentServiceCenter();
    if (!center) {
        return nil;
    }
    SEL getSel = NSSelectorFromString(@"getService:");
    if (![center respondsToSelector:getSel]) {
        return nil;
    }
    return ((id (*)(id, SEL, Class))objc_msgSend)(center, getSel, cls);
}

static UIViewController *TweakFixTopViewController(void) {
    Class managerClass = NSClassFromString(@"CAppViewControllerManager");
    SEL managerSel = NSSelectorFromString(@"getAppViewControllerManager");
    if (!managerClass || ![managerClass respondsToSelector:managerSel]) {
        return nil;
    }
    id manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, managerSel);
    if (!manager) {
        return nil;
    }
    SEL windowSel = NSSelectorFromString(@"getMainWindow");
    if (![manager respondsToSelector:windowSel]) {
        return nil;
    }
    UIWindow *window = ((UIWindow * (*)(id, SEL))objc_msgSend)(manager, windowSel);
    if (!window) return nil;
    SEL topSel = NSSelectorFromString(@"topViewControllerOfWindow:");
    if ([managerClass respondsToSelector:topSel]) {
        return ((UIViewController * (*)(id, SEL, UIWindow *))objc_msgSend)(managerClass, topSel, window);
    }
    UIViewController *top = window.rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    return top;
}

static void TweakFixPushSchemeViewController(UIViewController *viewController) {
    if (!viewController) return;
    UIViewController *top = TweakFixTopViewController();
    UINavigationController *nav = top.navigationController;
    if (!nav && [top isKindOfClass:[UINavigationController class]]) {
        nav = (UINavigationController *)top;
    }
    SEL pushLower = NSSelectorFromString(@"pushViewController:animated:");
    SEL pushUpper = NSSelectorFromString(@"PushViewController:animated:");
    if ([nav respondsToSelector:pushLower]) {
        ((void (*)(id, SEL, UIViewController *, BOOL))objc_msgSend)(nav, pushLower, viewController, YES);
    } else if ([nav respondsToSelector:pushUpper]) {
        ((void (*)(id, SEL, UIViewController *, BOOL))objc_msgSend)(nav, pushUpper, viewController, YES);
    }
}

static NSString *TweakFixPercentDecodedString(NSString *raw) {
    NSString *decoded = [raw stringByRemovingPercentEncoding];
    return decoded ?: raw;
}

// attach 按扩展名判断图片/视频，默认按图片处理
static NSInteger TweakFixSchemeMediaTypeForAttach(NSString *attach) {
    if (attach.length == 0) return 3;
    NSString *path = attach;
    NSURL *u = [NSURL URLWithString:attach];
    if (u.path.length > 0) path = u.path;
    NSString *ext = path.pathExtension.lowercaseString;
    NSArray *videoExts = @[@"mp4", @"mov", @"m4v", @"avi", @"mkv", @"webm", @"mpg", @"mpeg"];
    if ([videoExts containsObject:ext]) return 43;
    if ([ext isEqualToString:@"gif"]) return 47;
    return 3;
}

static void TweakFixHandleUrlSchemeAction(NSURL *url) {
    NSString *urlString = url.absoluteString;
    if (urlString.length == 0) return;

    static NSString *const prefix = @"weixin://send/";
    if (![urlString hasPrefix:prefix]) return;
    NSString *payload = [urlString substringFromIndex:prefix.length];

    if ([payload hasPrefix:@"url="]) {
        NSString *target = TweakFixPercentDecodedString([payload substringFromIndex:4]);
        NSURL *targetURL = [NSURL URLWithString:target];
        Class webClass = NSClassFromString(@"MMWebViewController");
        if (!targetURL || !webClass) return;
        SEL webInitSel = NSSelectorFromString(@"initWithURL:presentModal:extraInfo:");
        if (![webClass instancesRespondToSelector:webInitSel]) return;
        id webVC = ((id (*)(id, SEL, NSURL *, BOOL, id))objc_msgSend)([webClass alloc], webInitSel, targetURL, NO, nil);
        TweakFixPushSchemeViewController(webVC);
        TweakFixLog(@"[UrlScheme] 打开网页：%@", target);
        return;
    }

    if ([payload hasPrefix:@"weapp="]) {
        NSString *appName = [NSString stringWithFormat:@"%@@app", [payload substringFromIndex:6]];
        Class parameterClass = NSClassFromString(@"WAAppOpenParameter");
        Class preloadClass = NSClassFromString(@"WAAppContactPreLoader");
        id preloader = TweakFixSchemeService(@"WAAppContactPreLoader");
        if (!parameterClass || !preloader || !preloadClass) return;
        SEL parameterSel = NSSelectorFromString(@"initWithWeAppUsername:");
        SEL openSel = NSSelectorFromString(@"openApp:taskExtInfo:onSuccess:onFailed:");
        if (![parameterClass instancesRespondToSelector:parameterSel] || ![preloader respondsToSelector:openSel]) return;
        id parameter = ((id (*)(id, SEL, NSString *))objc_msgSend)([parameterClass alloc], parameterSel, appName);
        ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(preloader, openSel, parameter, nil, nil, nil);
        TweakFixLog(@"[UrlScheme] 打开小程序：%@", appName);
        return;
    }

    if ([payload hasPrefix:@"chat="]) {
        NSString *chatName = TweakFixPercentDecodedString([payload substringFromIndex:5]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id contactMgr = TweakFixSchemeService(@"CContactMgr");
            SEL contactSel = NSSelectorFromString(@"getContactByName:");
            id contact = (contactMgr && [contactMgr respondsToSelector:contactSel])
                ? ((id (*)(id, SEL, NSString *))objc_msgSend)(contactMgr, contactSel, chatName)
                : nil;
            id msgLogic = TweakFixSchemeService(@"MMMsgLogicManager");
            UIViewController *top = TweakFixTopViewController();
            if (!contact || !msgLogic || !top.navigationController) return;
            SEL pushChatSel = NSSelectorFromString(@"PushOtherBaseMsgControllerByContact:navigationController:animated:");
            if (![msgLogic respondsToSelector:pushChatSel]) return;
            ((void (*)(id, SEL, id, UINavigationController *, BOOL))objc_msgSend)(
                msgLogic, pushChatSel, contact, top.navigationController, YES);
            TweakFixLog(@"[UrlScheme] 打开聊天：%@", chatName);
        });
        return;
    }

        if ([payload hasPrefix:@"user="]) {
            // 参数按原始 payload 拆分：URL 中的 & 必须 percent-escape，解码放在 value 上，避免 attach URL 被截断
            NSArray *pairs = [payload componentsSeparatedByString:@"&"];
            NSString *usersRaw = nil;
            NSString *message = nil;
            NSString *attach = nil;
            for (NSString *pair in pairs) {
                NSRange eq = [pair rangeOfString:@"="];
                if (eq.location == NSNotFound) continue;
                NSString *key = [pair substringToIndex:eq.location];
                NSString *value = TweakFixPercentDecodedString([pair substringFromIndex:eq.location + 1]);
                if ([key isEqualToString:@"user"]) {
                    usersRaw = value;
                } else if ([key isEqualToString:@"msg"]) {
                    message = value;
                } else if ([key isEqualToString:@"attach"]) {
                    attach = value;
                }
            }
            NSArray *users = [usersRaw componentsSeparatedByString:@"#"];
            if (users.count == 0 || (message.length == 0 && attach.length == 0)) return;
            NSInteger mediaType = TweakFixSchemeMediaTypeForAttach(attach);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [users enumerateObjectsUsingBlock:^(NSString *user, NSUInteger idx, BOOL *stop) {
                    if (user.length == 0) return;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * idx * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        id contactMgr = TweakFixSchemeService(@"CContactMgr");
                        SEL contactSel = NSSelectorFromString(@"getContactByName:");
                        id contact = (contactMgr && [contactMgr respondsToSelector:contactSel])
                            ? ((id (*)(id, SEL, NSString *))objc_msgSend)(contactMgr, contactSel, user)
                            : nil;
                        if (!contact) return;

                        // 有 msg 先发文本
                        if (message.length > 0) {
                            TweakFixSendTextMessage(user, message);
                        }
                        // 有 attach 再走原有 webhook 的媒体发送链路
                        if (attach.length > 0) {
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                TweakFixDownloadAndSendMedia(user, mediaType, attach);
                                TweakFixLog(@"[UrlScheme] 发送媒体 -> %@ (%@%@)", user,
                                            mediaType == 43 ? @"video" : @"image",
                                            message.length > 0 ? @"，文本已先行发送" : @"");
                            });
                        } else {
                            TweakFixLog(@"[UrlScheme] 发送消息 -> %@", user);
                        }
                    });
                }];
            });
        }
}

static BOOL (*orig_MicroMessengerHandleOpenURL)(id, SEL, id, NSURL *, NSString *, id) = NULL;

static BOOL TweakFixMicroMessengerHandleOpenURL(id self, SEL _cmd, id application, NSURL *url, NSString *bundleID, id annotation) {
    BOOL result = orig_MicroMessengerHandleOpenURL
        ? orig_MicroMessengerHandleOpenURL(self, _cmd, application, url, bundleID, annotation)
        : YES;
    if (OpenUrlSchemeEnabled()) {
        @try {
            TweakFixHandleUrlSchemeAction(url);
        } @catch (NSException *exception) {
            TweakFixLog(@"[UrlScheme] 处理异常：%@", exception.reason);
        }
    }
    return result;
}

// 类方法版本（hook 类方法要传元类，同样只挂自己实现的）
static BOOL ClassImplementsClassMethod(Class cls, SEL sel) {
    if (!cls) {
        return NO;
    }
    Method method = class_getClassMethod(cls, sel);
    if (!method) {
        return NO;
    }
    Class super = class_getSuperclass(cls);
    if (!super) {
        return YES;
    }
    Method superMethod = class_getClassMethod(super, sel);
    return (superMethod == NULL) || (method != superMethod);
}

// ===== 本次 PluginsInject 兼容调整已禁用（保留代码，#if 0 不参与编译）=====
#if 0
// ============ PluginsInject 兼容实现（默认启用，无开关）============
//
// 参考 PluginsInject.dylib 的功能：
//  1. 探测当前进程可用的 Keychain access group，注入到 SecItem* 查询
//  2. 通过 LSBundleProxy 私有 API 取 App Group 容器路径
//  3. hook NSFileManager / NSUserDefaults，使 group 容器访问落到同一路径
//  4. 保守补齐 CloudKit entitlement key
// 不含任何偏好开关；每个 wrapper 都保留失败回退（orig 不存在时安全退出）。
static NSString *const kTFSharedKeychainAccount = @"zxPluginsInjectGenericEntry";
static NSString *gTFSharedAccessGroup = nil;
static NSString *gTFSharedAppGroupPath = nil;
static BOOL gTFSharedBridgeInstalled = NO;

static OSStatus (*orig_TFSecItemAdd)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_TFSecItemCopyMatching)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_TFSecItemUpdate)(CFDictionaryRef, CFDictionaryRef) = NULL;
static OSStatus (*orig_TFSecItemDelete)(CFDictionaryRef) = NULL;

static NSString *TweakFixSharedAccessGroup(void) {
    if (gTFSharedAccessGroup.length > 0) {
        return gTFSharedAccessGroup;
    }
    if (gTFSharedBridgeInstalled) {
        return nil; // 安装 hook 后不再探测，避免递归
    }
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    query[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
    query[(__bridge id)kSecAttrAccount] = kTFSharedKeychainAccount;
    query[(__bridge id)kSecAttrService] = @"";
    query[(__bridge id)kSecReturnAttributes] = @YES;

    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status == errSecItemNotFound) {
        NSMutableDictionary *add = [NSMutableDictionary dictionary];
        add[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
        add[(__bridge id)kSecAttrAccount] = kTFSharedKeychainAccount;
        add[(__bridge id)kSecAttrService] = @"";
        add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
        add[(__bridge id)kSecValueData] = [@"1" dataUsingEncoding:NSUTF8StringEncoding];
        status = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
        if (status == errSecSuccess || status == errSecDuplicateItem) {
            status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
        }
    }
    if (status == errSecSuccess && result) {
        NSDictionary *attrs = (__bridge NSDictionary *)result;
        NSString *group = attrs[(__bridge id)kSecAttrAccessGroup];
        if ([group isKindOfClass:NSString.class] && group.length > 0) {
            gTFSharedAccessGroup = [group copy];
        }
        CFRelease(result);
    }
    return gTFSharedAccessGroup;
}

static CFDictionaryRef TweakFixCopyQueryWithSharedAccessGroup(CFDictionaryRef query) {
    NSString *group = TweakFixSharedAccessGroup();
    if (!query || group.length == 0) {
        return query;
    }
    NSDictionary *origin = (__bridge NSDictionary *)query;
    NSMutableDictionary *merged = [origin mutableCopy] ?: [NSMutableDictionary dictionary];
    [merged removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
    merged[(__bridge id)kSecAttrAccessGroup] = group;
    return (CFDictionaryRef)CFRetain((__bridge CFTypeRef)merged);
}

static OSStatus TweakFixSharedSecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    if (!orig_TFSecItemAdd) return errSecParam;
    CFDictionaryRef patched = TweakFixCopyQueryWithSharedAccessGroup(attributes);
    OSStatus status = orig_TFSecItemAdd(patched, result);
    if (patched != attributes) CFRelease(patched);
    return status;
}

static OSStatus TweakFixSharedSecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    if (!orig_TFSecItemCopyMatching) return errSecParam;
    CFDictionaryRef patched = TweakFixCopyQueryWithSharedAccessGroup(query);
    OSStatus status = orig_TFSecItemCopyMatching(patched, result);
    if (patched != query) CFRelease(patched);
    return status;
}

static OSStatus TweakFixSharedSecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    if (!orig_TFSecItemUpdate) return errSecParam;
    CFDictionaryRef patched = TweakFixCopyQueryWithSharedAccessGroup(query);
    OSStatus status = orig_TFSecItemUpdate(patched, attributesToUpdate);
    if (patched != query) CFRelease(patched);
    return status;
}

static OSStatus TweakFixSharedSecItemDelete(CFDictionaryRef query) {
    if (!orig_TFSecItemDelete) return errSecParam;
    CFDictionaryRef patched = TweakFixCopyQueryWithSharedAccessGroup(query);
    OSStatus status = orig_TFSecItemDelete(patched);
    if (patched != query) CFRelease(patched);
    return status;
}

static NSString *TweakFixSharedAppGroupPath(void) {
    if (gTFSharedAppGroupPath.length > 0) {
        return gTFSharedAppGroupPath;
    }
    Class proxyClass = objc_getClass("LSBundleProxy");
    if (!proxyClass || !ClassImplementsClassMethod(proxyClass, NSSelectorFromString(@"bundleProxyForCurrentProcess"))) {
        return nil;
    }
    id proxy = [proxyClass performSelector:@selector(bundleProxyForCurrentProcess)];
    if (!proxy || ![proxy respondsToSelector:NSSelectorFromString(@"entitlements")]) {
        return nil;
    }
    NSDictionary *entitlements = [proxy performSelector:@selector(entitlements)];
    NSArray *groups = entitlements[@"com.apple.security.application-groups"];
    if (![groups isKindOfClass:NSArray.class] || groups.count == 0) {
        return nil;
    }
    SEL containerURLsSel = NSSelectorFromString(@"groupContainerURLs");
    if (![proxy respondsToSelector:containerURLsSel]) {
        return nil;
    }
    NSDictionary *urls = [proxy performSelector:containerURLsSel];
    for (NSString *groupName in groups) {
        NSURL *url = [urls isKindOfClass:NSDictionary.class] ? urls[groupName] : nil;
        if ([url isKindOfClass:NSURL.class] && url.path.length > 0) {
            gTFSharedAppGroupPath = [url.path copy];
            break;
        }
    }
    return gTFSharedAppGroupPath;
}

static BOOL TweakFixEnsureDirectoryAtPath(NSString *path) {
    if (path.length == 0) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([fm fileExistsAtPath:path isDirectory:&isDir]) {
        return isDir;
    }
    NSError *error = nil;
    return [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&error];
}

static NSURL *(*orig_TFContainerURLForGroup)(id, SEL, NSString *) = NULL;
static NSURL *TweakFixSharedContainerURLForGroup(id self, SEL _cmd, NSString *identifier) {
    if (!orig_TFContainerURLForGroup) return nil;
    NSString *path = TweakFixSharedAppGroupPath();
    if (path.length > 0 && TweakFixEnsureDirectoryAtPath(path)) {
        return [NSURL fileURLWithPath:path isDirectory:YES];
    }
    return orig_TFContainerURLForGroup(self, _cmd, identifier);
}

static id (*orig_TFUserDefaultsInitWithSuite)(id, SEL, NSString *, NSURL *) = NULL;
static id TweakFixSharedUserDefaultsInitWithSuite(id self, SEL _cmd, NSString *suiteName, NSURL *container) {
    if (!orig_TFUserDefaultsInitWithSuite) return nil;
    NSString *path = TweakFixSharedAppGroupPath();
    if ([suiteName hasPrefix:@"group"] && path.length > 0 && TweakFixEnsureDirectoryAtPath(path)) {
        NSURL *sharedURL = [NSURL fileURLWithPath:path isDirectory:YES];
        return orig_TFUserDefaultsInitWithSuite(self, _cmd, suiteName, sharedURL);
    }
    return orig_TFUserDefaultsInitWithSuite(self, _cmd, suiteName, container);
}

static id (*orig_TFCKEntitlementsInit)(id, SEL, NSDictionary *) = NULL;
static id TweakFixSharedCKEntitlementsInit(id self, SEL _cmd, NSDictionary *entitlementsDict) {
    if (!orig_TFCKEntitlementsInit) return nil;
    NSMutableDictionary *merged = [entitlementsDict mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!merged[@"com.apple.developer.icloud-container-environment"]) {
        merged[@"com.apple.developer.icloud-container-environment"] = @"Production";
    }
    if (!merged[@"com.apple.developer.icloud-services"]) {
        merged[@"com.apple.developer.icloud-services"] = @"CloudKit";
    }
    return orig_TFCKEntitlementsInit(self, _cmd, merged);
}

static void TweakFixInstallPluginsInjectCompatHooks(void) {
    if (gTFSharedBridgeInstalled) return;
    // 探测必须在 hook 之前完成，否则 wrapper 内调用会被自己拦住形成递归
    TweakFixSharedAccessGroup();
    TweakFixSharedAppGroupPath();
    gTFSharedBridgeInstalled = YES;

    void *secAdd = MSFindSymbol(NULL, "_SecItemAdd");
    void *secCopy = MSFindSymbol(NULL, "_SecItemCopyMatching");
    void *secUpdate = MSFindSymbol(NULL, "_SecItemUpdate");
    void *secDelete = MSFindSymbol(NULL, "_SecItemDelete");
    if (secAdd)  MSHookFunction(secAdd,  (void *)TweakFixSharedSecItemAdd,         (void **)&orig_TFSecItemAdd);
    if (secCopy) MSHookFunction(secCopy, (void *)TweakFixSharedSecItemCopyMatching,(void **)&orig_TFSecItemCopyMatching);
    if (secUpdate) MSHookFunction(secUpdate, (void *)TweakFixSharedSecItemUpdate,  (void **)&orig_TFSecItemUpdate);
    if (secDelete) MSHookFunction(secDelete, (void *)TweakFixSharedSecItemDelete,  (void **)&orig_TFSecItemDelete);

    SEL containerSel = NSSelectorFromString(@"containerURLForSecurityApplicationGroupIdentifier:");
    if (ClassImplementsMethod([NSFileManager class], containerSel)) {
        MSHookMessageEx([NSFileManager class], containerSel,
                        (IMP)&TweakFixSharedContainerURLForGroup, (IMP *)&orig_TFContainerURLForGroup);
    }
    SEL suiteSel = NSSelectorFromString(@"_initWithSuiteName:container:");
    if (ClassImplementsMethod([NSUserDefaults class], suiteSel)) {
        MSHookMessageEx([NSUserDefaults class], suiteSel,
                        (IMP)&TweakFixSharedUserDefaultsInitWithSuite, (IMP *)&orig_TFUserDefaultsInitWithSuite);
    }
    Class ckEntitlements = objc_getClass("CKEntitlements");
    SEL ckEntSel = NSSelectorFromString(@"initWithEntitlementsDict:");
    if (ckEntitlements && ClassImplementsMethod(ckEntitlements, ckEntSel)) {
        MSHookMessageEx(ckEntitlements, ckEntSel,
                        (IMP)&TweakFixSharedCKEntitlementsInit, (IMP *)&orig_TFCKEntitlementsInit);
    }
}
#endif

// WCMkt 系列二级页面都用 initWithTitle: 构造
static UIViewController *MakeCardSubPage(NSString *className, NSString *title) {
    Class cls = NSClassFromString(className);
    if (!cls) {
        return nil;
    }
    UIViewController *vc = nil;
    SEL initSel = NSSelectorFromString(@"initWithTitle:");
    if ([cls instancesRespondToSelector:initSel]) {
        vc = [[cls alloc] performSelector:initSel withObject:title];
    }
    if (!vc) {
        vc = [[cls alloc] init];
    }
    if (vc) {
        vc.hidesBottomBarWhenPushed = YES;
    }
    return vc;
}

static UIViewController *MemberCardPage(void) {
    return MakeCardSubPage(@"WCMktMemberCardHomeViewController", @"会员卡");
}

static UIViewController *CouponPage(void) {
    UIViewController *vc = MakeCardSubPage(@"WCMktCouponHomeViewController", @"券和礼品卡");
    if (!vc) {
        vc = MakeCardSubPage(@"WCMktCouponHomeViewControllerV2", @"券和礼品卡");
    }
    return vc;
}


static void ApplyPlainBackButton(UIViewController *vc);

static void PresentSubPage(UIViewController *host, UIViewController *page) {
    if (!host || !page) {
        TweakFixLog(@"[TweakFix] 二级页面创建失败（host=%@）", host ? @"ok" : @"nil");
        return;
    }
    ApplyPlainBackButton(host);
    TweakFixLog(@"[TweakFix] 打开二级页面：%@（from %@）",
          NSStringFromClass(page.class),
          NSStringFromClass(host.class));
    if (host.navigationController) {
        [host.navigationController pushViewController:page animated:YES];
        ApplyPlainBackButton(page);
    } else {
        [host presentViewController:page animated:YES completion:nil];
    }
}

// 返回按钮只保留箭头（不显示文字），配色用 labelColor（不是蓝色）
static void ApplyPlainBackButton(UIViewController *vc) {
    if (!vc) {
        return;
    }
    @try {
        UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithTitle:@""
                                                                style:UIBarButtonItemStylePlain
                                                               target:nil
                                                               action:nil];
        vc.navigationItem.backBarButtonItem = back;
        UINavigationController *nav = vc.navigationController;
        if (nav) {
            nav.navigationBar.tintColor = UIColor.labelColor;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 设置返回按钮失败：%@", exception.reason);
    }
}

// 构造合成入口：优先克隆已有项（对象结构最完整），失败再新建
static id MakeTopCell(NSMutableArray *cells, NSString *title, NSString *jumpMarker) {
    Class cellClass = NSClassFromString(@"CardHomePageTopCell");
    if (!cellClass) {
        return nil;
    }
    id sample = cells.count > 0 ? cells.firstObject : nil;
    id cell = nil;
    if (sample && [sample respondsToSelector:NSSelectorFromString(@"copy")]) {
        @try {
            cell = [sample performSelector:NSSelectorFromString(@"copy")];
        } @catch (NSException *exception) {
            cell = nil;
        }
    }
    if (!cell || ![cell isKindOfClass:cellClass]) {
        cell = [[cellClass alloc] init];
    }
    [cell setValue:title forKey:@"cardTopCellTitle"];
    [cell setValue:@"" forKey:@"cardTopCellWording"];
    [cell setValue:jumpMarker forKey:@"cardTopCellJumpUrl"];
    [cell setValue:@0 forKey:@"cardTopCellOpType"];
    [cell setValue:@0 forKey:@"isShowRedDot"];
    [cell setValue:@0 forKey:@"isShowNew"];
    if (sample) {
        NSString *icon = [sample valueForKey:@"cardTopCellIcon"];
        if ([icon isKindOfClass:[NSString class]] && icon.length > 0) {
            [cell setValue:icon forKey:@"cardTopCellIcon"];
        }
    }
    return cell;
}

// 补入口 + 让内嵌的“卡券”区块默认折叠
static void InjectLegacyTopCells(id response) {
    if (!OldCardPageEnabled() || !response || g_legacyInjectionDisabled) {
        return;
    }
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            InjectLegacyTopCells(response);
        });
        return;
    }
    @try {
        id topCellList = [response valueForKey:@"cardHomePageTopCellList"];
        NSMutableArray *cells = topCellList ? [topCellList valueForKey:@"cardHomePageTopCell"] : nil;
        if (![cells isKindOfClass:[NSMutableArray class]]) {
            Class listClass = NSClassFromString(@"CardHomePageTopCellList");
            if (!listClass) {
                g_legacyInjectionDisabled = YES;
                return;
            }
            topCellList = [[listClass alloc] init];
            cells = [NSMutableArray array];
            [topCellList setValue:cells forKey:@"cardHomePageTopCell"];
            [response setValue:topCellList forKey:@"cardHomePageTopCellList"];
        }

        NSArray<NSArray<NSString *> *> *wanted = @[
            @[ @"会员卡", kMemberCardJumpMarker ],
            @[ @"卡券", kCouponJumpMarker ],
        ];
        for (NSArray<NSString *> *item in wanted) {
            NSString *title = item[0];
            NSString *marker = item[1];
            BOOL exists = NO;
            for (id existing in cells) {
                NSString *cellTitle = [existing valueForKey:@"cardTopCellTitle"];
                NSString *cellWording = [existing valueForKey:@"cardTopCellWording"];
                NSString *cellJump = [existing valueForKey:@"cardTopCellJumpUrl"];
                if ([cellJump isEqualToString:marker] ||
                    (cellTitle.length > 0 && [cellTitle containsString:title]) ||
                    (cellWording.length > 0 && [cellWording containsString:title])) {
                    exists = YES;
                    break;
                }
            }
            if (exists) {
                TweakFixLog(@"[TweakFix] 服务端已下发“%@”入口，无需补", title);
                continue;
            }
            id cell = MakeTopCell(cells, title, marker);
            if (cell) {
                [cells addObject:cell];
                TweakFixLog(@"[TweakFix] 已补回入口：%@（首页入口共 %lu 项）", title, (unsigned long)cells.count);
            }
        }

        // 首页底部那块内嵌的“卡券（暂无卡券）”是 cardHomePageStoreList 渲染出来的，
        // 现在卡券已经是独立入口了，这里把数据清掉，让那一块不再出现。
        @try {
            id storeList = [response valueForKey:@"cardHomePageStoreList"];
            if (storeList) {
                [response setValue:nil forKey:@"cardHomePageStoreList"];
                TweakFixLog(@"[TweakFix] 已移除首页多余的卡券区块");
            }
        } @catch (NSException *exception) {
            TweakFixLog(@"[TweakFix] 移除卡券区块失败：%@", exception.reason);
        }
    } @catch (NSException *exception) {
        g_legacyInjectionDisabled = YES;
        TweakFixLog(@"[TweakFix] 补入口失败，已停用自动补位：%@", exception.reason);
    }
}

// ============ 文件管理：浏览当前 App 数据目录 ============

static NSString *FileSizeString(unsigned long long size) {
    if (size >= 1024ULL * 1024 * 1024) {
        return [NSString stringWithFormat:@"%.1f GB", size / 1024.0 / 1024 / 1024];
    }
    if (size >= 1024ULL * 1024) {
        return [NSString stringWithFormat:@"%.1f MB", size / 1024.0 / 1024];
    }
    if (size >= 1024ULL) {
        return [NSString stringWithFormat:@"%.1f KB", size / 1024.0];
    }
    return [NSString stringWithFormat:@"%llu B", size];
}

@interface TweakFixPlistEditorViewController : UIViewController
- (instancetype)initWithPath:(NSString *)path;
- (instancetype)initWithPath:(NSString *)path plainText:(BOOL)plainText;
@end

@interface TweakFixFileBrowserViewController : UITableViewController
- (instancetype)initWithPath:(NSString *)path;
@end

@implementation TweakFixFileBrowserViewController {
    NSString *_path;
    NSMutableArray<NSString *> *_entries; // 目录在前，文件在后
}

- (instancetype)initWithPath:(NSString *)path {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _path = [path copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _path.lastPathComponent.length > 0 ? _path.lastPathComponent : @"文件管理";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(reloadFiles)];
    [self reloadFiles];
}

- (void)reloadFiles {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:_path error:NULL];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    for (NSString *name in names) {
        BOOL isDir = NO;
        [fm fileExistsAtPath:[_path stringByAppendingPathComponent:name] isDirectory:&isDir];
        if (isDir) {
            [dirs addObject:name];
        } else {
            [files addObject:name];
        }
    }
    [dirs sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [files sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    _entries = [[dirs arrayByAddingObjectsFromArray:files] mutableCopy];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _entries.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"当前目录：%@", _path];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"filecell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"filecell"];
    }
    NSString *name = _entries[indexPath.row];
    NSString *full = [_path stringByAppendingPathComponent:name];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    [fm fileExistsAtPath:full isDirectory:&isDir];
    cell.textLabel.text = name;
    if (isDir) {
        cell.detailTextLabel.text = @"文件夹";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
        NSDate *date = attrs[NSFileModificationDate];
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yyyy-MM-dd HH:mm";
        NSString *dateStr = date ? [fmt stringFromDate:date] : @"";
        unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
        BOOL isPlist = [name.pathExtension.lowercaseString isEqualToString:@"plist"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@%@",
                                                              FileSizeString(size),
                                                              dateStr,
                                                              isPlist ? @" · plist" : @""];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.navigationController.topViewController != self) {
        return; // 防止快速连点导致重复 push
    }
    NSString *name = _entries[indexPath.row];
    NSString *full = [_path stringByAppendingPathComponent:name];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    [fm fileExistsAtPath:full isDirectory:&isDir];
    if (isDir) {
        TweakFixFileBrowserViewController *sub = [[TweakFixFileBrowserViewController alloc] initWithPath:full];
        [self.navigationController pushViewController:sub animated:YES];
        return;
    }
    if ([name.pathExtension.lowercaseString isEqualToString:@"plist"]) {
        TweakFixPlistEditorViewController *editor = [[TweakFixPlistEditorViewController alloc] initWithPath:full];
        [self.navigationController pushViewController:editor animated:YES];
        return;
    }
    // 文本类文件直接用文本编辑器打开（日志、json、txt 等）
    NSString *ext = name.pathExtension.lowercaseString;
    NSArray<NSString *> *textExtensions = @[ @"log", @"txt", @"json", @"xml", @"strings", @"md", @"conf", @"cfg", @"ini", @"html", @"js", @"css" ];
    if ([textExtensions containsObject:ext]) {
        TweakFixPlistEditorViewController *editor = [[TweakFixPlistEditorViewController alloc] initWithPath:full plainText:YES];
        [self.navigationController pushViewController:editor animated:YES];
        return;
    }
    // 非 plist 文件：显示基本信息
    NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    NSString *msg = [NSString stringWithFormat:@"名称：%@\n大小：%@\n修改时间：%@",
                                                name,
                                                FileSizeString([attrs[NSFileSize] unsignedLongLongValue]),
                                                attrs[NSFileModificationDate] ? [fmt stringFromDate:attrs[NSFileModificationDate]] : @"未知"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"文件信息"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

// ============ plist 编辑器：文本模式（支持搜索/替换/保存） ============

@implementation TweakFixPlistEditorViewController {
    NSString *_path;
    UITextView *_textView;
    UITextField *_searchField;
    UITextField *_replaceField;
    NSRange _lastFoundRange;
    BOOL _exactMatchEnabled;
    UIBarButtonItem *_counterItem;
    BOOL _plainText;
}

- (instancetype)initWithPath:(NSString *)path {
    return [self initWithPath:path plainText:NO];
}

- (instancetype)initWithPath:(NSString *)path plainText:(BOOL)plainText {
    self = [super init];
    if (self) {
        _path = [path copy];
        _plainText = plainText;
        _lastFoundRange = NSMakeRange(NSNotFound, 0);
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _plainText ? [NSString stringWithFormat:@"%@ · 文本", _path.lastPathComponent]
                            : _path.lastPathComponent;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.edgesForExtendedLayout = UIRectEdgeNone;

    _textView = [[UITextView alloc] initWithFrame:CGRectZero];
    _textView.translatesAutoresizingMaskIntoConstraints = NO;
    _textView.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _textView.editable = YES;
    _textView.alwaysBounceVertical = YES;
    _textView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _textView.text = [self plistTextForFile];
    [self.view addSubview:_textView];

    UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:CGRectZero];
    toolbar.translatesAutoresizingMaskIntoConstraints = NO;
    [self setupToolbarItems:toolbar];
    [self.view addSubview:toolbar];

    [NSLayoutConstraint activateConstraints:@[
        [toolbar.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [toolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [toolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [toolbar.heightAnchor constraintEqualToConstant:44],
        [_textView.topAnchor constraintEqualToAnchor:toolbar.bottomAnchor],
        [_textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_textView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    UIBarButtonItem *saveItem = [[UIBarButtonItem alloc] initWithTitle:@"保存"
                                                                 style:UIBarButtonItemStyleDone
                                                                target:self
                                                                action:@selector(savePressed)];

    UISwitch *exactSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
    exactSwitch.on = NO;
    [exactSwitch addTarget:self action:@selector(exactMatchToggled:) forControlEvents:UIControlEventValueChanged];
    UILabel *exactLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    exactLabel.text = @"精确匹配";
    exactLabel.font = [UIFont systemFontOfSize:14];
    exactLabel.textColor = UIColor.labelColor;
    [exactLabel sizeToFit];
    CGFloat switchW = exactSwitch.frame.size.width;
    CGFloat labelW = exactLabel.frame.size.width;
    UIView *exactContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, labelW + 8 + switchW, 32)];
    exactLabel.frame = CGRectMake(0, (32 - exactLabel.frame.size.height) / 2.0, labelW, exactLabel.frame.size.height);
    exactSwitch.frame = CGRectMake(labelW + 8, (32 - exactSwitch.frame.size.height) / 2.0, switchW, exactSwitch.frame.size.height);
    [exactContainer addSubview:exactLabel];
    [exactContainer addSubview:exactSwitch];
    UIBarButtonItem *exactItem = [[UIBarButtonItem alloc] initWithCustomView:exactContainer];

    _counterItem = [[UIBarButtonItem alloc] initWithTitle:@"0 / 0"
                                                    style:UIBarButtonItemStylePlain
                                                   target:nil
                                                   action:nil];

    self.navigationItem.rightBarButtonItems = @[saveItem, _counterItem, exactItem];
}

- (NSString *)plistTextForFile {
    NSData *data = [NSData dataWithContentsOfFile:_path];
    if (!data) {
        return @"";
    }
    if (_plainText) {
        NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        return raw ?: @"";
    }
    NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:0
                                                          format:&format
                                                           error:NULL];
    if (plist && format == NSPropertyListBinaryFormat_v1_0) {
        NSData *xml = [NSPropertyListSerialization dataWithPropertyList:plist
                                                                 format:NSPropertyListXMLFormat_v1_0
                                                                options:0
                                                                  error:NULL];
        if (xml) {
            return [[NSString alloc] initWithData:xml encoding:NSUTF8StringEncoding];
        }
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return text ?: @"";
}

- (void)setupToolbarItems:(UIToolbar *)toolbar {
    _searchField = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 110, 32)];
    _searchField.borderStyle = UITextBorderStyleRoundedRect;
    _searchField.font = [UIFont systemFontOfSize:13];
    _searchField.placeholder = @"搜索";
    _searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    [_searchField addTarget:self action:@selector(searchFieldChanged) forControlEvents:UIControlEventEditingChanged];

    _replaceField = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 110, 32)];
    _replaceField.borderStyle = UITextBorderStyleRoundedRect;
    _replaceField.font = [UIFont systemFontOfSize:13];
    _replaceField.placeholder = @"替换为";
    _replaceField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _replaceField.autocorrectionType = UITextAutocorrectionTypeNo;

    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                          target:nil
                                                                          action:nil];
    toolbar.items = @[
        [[UIBarButtonItem alloc] initWithCustomView:_searchField],
        flex,
        [[UIBarButtonItem alloc] initWithCustomView:_replaceField],
        flex,
        [[UIBarButtonItem alloc] initWithTitle:@"查找" style:UIBarButtonItemStylePlain target:self action:@selector(findNext)],
        [[UIBarButtonItem alloc] initWithTitle:@"替换" style:UIBarButtonItemStylePlain target:self action:@selector(replaceCurrent)],
    ];
}

// 高亮所有匹配项（黄色半透明背景，深浅色模式均可见）。
// 必须显式设置前景色为 labelColor，否则设置 attributedText 后夜间模式文字会变成黑色。
- (void)applyHighlights {
    NSString *needle = _searchField.text;
    UIFont *font = _textView.font ?: [UIFont systemFontOfSize:13];
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] initWithString:_textView.text
                                                                                   attributes:@{
                                                                                       NSFontAttributeName: font,
                                                                                       NSForegroundColorAttributeName: UIColor.labelColor,
                                                                                   }];
    if (needle.length > 0) {
        UIColor *highlight = [UIColor.systemYellowColor colorWithAlphaComponent:0.35];
        for (NSValue *value in [self allMatchRangesForNeedle:needle inString:attributed.string]) {
            [attributed addAttribute:NSBackgroundColorAttributeName value:highlight range:value.rangeValue];
        }
    }
    _textView.attributedText = attributed;
    [self updateMatchCounter];
}

// 按当前模式（模糊 / 精确）收集所有匹配区间。
- (NSArray<NSValue *> *)allMatchRangesForNeedle:(NSString *)needle inString:(NSString *)text {
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    if (needle.length == 0 || text.length == 0) {
        return ranges;
    }
    NSRange searchRange = NSMakeRange(0, text.length);
    while (searchRange.length > 0) {
        NSRange found = [self rangeOfNeedle:needle inString:text range:searchRange];
        if (found.location == NSNotFound) {
            break;
        }
        [ranges addObject:[NSValue valueWithRange:found]];
        NSUInteger next = NSMaxRange(found);
        if (next >= text.length) {
            break;
        }
        searchRange = NSMakeRange(next, text.length - next);
    }
    return ranges;
}

// 导航栏统计：当前选中的是第几个 / 总匹配数。
- (void)updateMatchCounter {
    NSArray<NSValue *> *ranges = [self allMatchRangesForNeedle:_searchField.text inString:_textView.text];
    NSUInteger total = ranges.count;
    NSUInteger current = 0;
    if (total > 0) {
        NSRange sel = _textView.selectedRange;
        if (sel.length > 0) {
            for (NSUInteger i = 0; i < ranges.count; i++) {
                if (NSEqualRanges([ranges[i] rangeValue], sel)) {
                    current = i + 1;
                    break;
                }
            }
        }
        if (current == 0 && _lastFoundRange.location != NSNotFound) {
            for (NSUInteger i = 0; i < ranges.count; i++) {
                if (NSEqualRanges([ranges[i] rangeValue], _lastFoundRange)) {
                    current = i + 1;
                    break;
                }
            }
        }
    }
    _counterItem.title = [NSString stringWithFormat:@"%lu / %lu", (unsigned long)current, (unsigned long)total];
}

- (void)searchFieldChanged {
    _lastFoundRange = NSMakeRange(NSNotFound, 0);
    [self applyHighlights];
}

- (void)exactMatchToggled:(UISwitch *)sender {
    _exactMatchEnabled = sender.isOn;
    _lastFoundRange = NSMakeRange(NSNotFound, 0);
    [self applyHighlights];
}

// 按当前模式查找：默认模糊（子串）匹配；开启“精确匹配”后只匹配完整关键字（整词）。
- (NSRange)rangeOfNeedle:(NSString *)needle inString:(NSString *)haystack range:(NSRange)searchRange {
    if (!_exactMatchEnabled) {
        return [haystack rangeOfString:needle options:NSCaseInsensitiveSearch range:searchRange];
    }
    while (searchRange.length > 0) {
        NSRange found = [haystack rangeOfString:needle options:NSCaseInsensitiveSearch range:searchRange];
        if (found.location == NSNotFound) {
            break;
        }
        if ([self isWholeWordMatch:found inString:haystack]) {
            return found;
        }
        NSUInteger next = NSMaxRange(found);
        if (next >= haystack.length) {
            break;
        }
        searchRange = NSMakeRange(next, haystack.length - next);
    }
    return NSMakeRange(NSNotFound, 0);
}

- (BOOL)isWholeWordMatch:(NSRange)range inString:(NSString *)string {
    NSMutableCharacterSet *wordChars = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
    [wordChars addCharactersInString:@"_"];
    if (range.location > 0) {
        unichar c = [string characterAtIndex:range.location - 1];
        if ([wordChars characterIsMember:c]) {
            return NO;
        }
    }
    if (NSMaxRange(range) < string.length) {
        unichar c = [string characterAtIndex:NSMaxRange(range)];
        if ([wordChars characterIsMember:c]) {
            return NO;
        }
    }
    return YES;
}

- (void)findNext {
    NSString *needle = _searchField.text;
    NSString *haystack = _textView.text;
    NSArray<NSValue *> *ranges = [self allMatchRangesForNeedle:needle inString:haystack];
    if (ranges.count == 0) {
        _lastFoundRange = NSMakeRange(NSNotFound, 0);
        [self applyHighlights];
        return;
    }
    NSUInteger currentIndex = 0;
    if (_lastFoundRange.location != NSNotFound) {
        for (NSUInteger i = 0; i < ranges.count; i++) {
            if (NSEqualRanges([ranges[i] rangeValue], _lastFoundRange)) {
                currentIndex = i;
                break;
            }
        }
    }
    NSUInteger nextIndex = (currentIndex + 1) % ranges.count;
    NSRange found = [ranges[nextIndex] rangeValue];
    _lastFoundRange = found;
    [self applyHighlights];
    _textView.selectedRange = found;
    [_textView scrollRangeToVisible:found];
    [self updateMatchCounter];
}

- (void)replaceCurrent {
    NSString *replacement = _replaceField.text ?: @"";
    NSRange sel = _lastFoundRange;
    if (sel.location == NSNotFound || sel.length == 0) {
        sel = _textView.selectedRange;
    }
    if (sel.location == NSNotFound || sel.length == 0) {
        [self findNext];
        sel = _lastFoundRange;
        if (sel.location == NSNotFound || sel.length == 0) {
            return;
        }
    }
    NSString *newText = [_textView.text stringByReplacingCharactersInRange:sel withString:replacement];
    _textView.text = newText;
    _lastFoundRange = NSMakeRange(NSNotFound, 0);
    // 替换后必须重建 attributed 文本，否则旧的高亮背景会残留（严重时整片发黄）。
    [self applyHighlights];
}

- (void)savePressed {
    NSString *text = _textView.text;
    if (_plainText) {
        [self writeText:text];
        return;
    }
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    NSError *parseError = nil;
    id parsed = [NSPropertyListSerialization propertyListWithData:data
                                                          options:0
                                                           format:NULL
                                                            error:&parseError];
    if (!parsed) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"内容不是合法 plist"
                                                                       message:[NSString stringWithFormat:@"%@\n仍然写入文件吗？", parseError.localizedDescription]
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"仍要保存" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [self writeText:text];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self writeText:text];
}

- (void)writeText:(NSString *)text {
    NSError *error = nil;
    BOOL ok = [text writeToFile:_path atomically:YES encoding:NSUTF8StringEncoding error:&error];
    NSString *msg = ok ? @"保存成功" : [NSString stringWithFormat:@"写入失败：%@", error.localizedDescription];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"保存结果"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

// ============ 响应内容编辑页 ============

@interface TweakFixResponseBodyViewController : UIViewController
@end

@implementation TweakFixResponseBodyViewController {
    UITextView *_textView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"响应内容";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.edgesForExtendedLayout = UIRectEdgeNone;

    _textView = [[UITextView alloc] initWithFrame:CGRectZero];
    _textView.translatesAutoresizingMaskIntoConstraints = NO;
    _textView.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _textView.textColor = UIColor.labelColor;
    _textView.backgroundColor = UIColor.systemBackgroundColor;
    _textView.alwaysBounceVertical = YES;
    _textView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _textView.autocorrectionType = UITextAutocorrectionTypeNo;
    _textView.text = ConfiguredResponseBody();
    [self.view addSubview:_textView];

    [NSLayoutConstraint activateConstraints:@[
        [_textView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_textView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(savePressed)];
}

- (void)savePressed {
    [[NSUserDefaults standardUserDefaults] setObject:_textView.text ?: @"" forKey:kResponseBodyKey];
    [self.navigationController popViewControllerAnimated:YES];
}

@end

// 群聊白名单选择器：列出当前账号所有群聊（会话 + 通讯录），勾选后只转发这些群
@interface TweakFixGroupPickerViewController : UITableViewController <UISearchBarDelegate>
@end

static NSString *TweakFixPickerGroupIdFromObject(id info) {
    if ([info isKindOfClass:[NSString class]]) {
        NSString *value = (NSString *)info;
        return IsGroupChatName(value) ? value : nil;
    }
    if (![info isKindOfClass:[NSObject class]]) {
        return nil;
    }
    // MMSessionInfo 的真实字段是 m_nsUserName（sessionId 是旧版本猜的名字）
    NSString *value = TweakFixGetObject(info, @"m_nsUserName");
    if (![value isKindOfClass:[NSString class]] || value.length == 0) {
        value = TweakFixGetObject(info, @"sessionId");
    }
    if (![value isKindOfClass:[NSString class]] || value.length == 0) {
        value = TweakFixGetObject(info, @"userName");
    }
    if (![value isKindOfClass:[NSString class]] || value.length == 0) {
        id contact = TweakFixGetObject(info, @"m_contact");
        value = TweakFixGetObject(contact, @"m_nsUsrName");
    }
    if (![value isKindOfClass:[NSString class]] || !IsGroupChatName(value)) {
        return nil;
    }
    return value;
}

@implementation TweakFixGroupPickerViewController {
    NSMutableArray<NSDictionary *> *_groups;
    NSMutableArray<NSDictionary *> *_filtered;
    NSMutableSet<NSString *> *_selected;
    UISearchBar *_searchBar;
}

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"群聊白名单";
    _groups = [NSMutableArray array];
    _filtered = [NSMutableArray array];
    _selected = [NSMutableSet setWithArray:ForwardGroupWhitelist()];

    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 44)];
    _searchBar.placeholder = @"搜索群名称或群号";
    _searchBar.delegate = self;
    _searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.tableView.tableHeaderView = _searchBar;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                          target:self
                                                                                          action:@selector(donePressed)];
    [self loadGroups];
    [self.tableView reloadData];
}

- (void)donePressed {
    SetForwardGroupWhitelist(_selected.allObjects);
    TweakFixLog(@"[Forward] 群白名单已保存：%lu 个", (unsigned long)_selected.count);
    [self.navigationController popViewControllerAnimated:YES];
}

// 会话列表 + 通讯录群聊，两路取并集，避免只显示最近打开过的群
- (void)loadGroups {
    NSMutableSet<NSString *> *chatIds = [NSMutableSet set];

    id sessionMgr = TweakFixService(@"MMNewSessionMgr");
    if (sessionMgr) {
        SEL listSel = NSSelectorFromString(@"GetSessionInfoList");
        if ([sessionMgr respondsToSelector:listSel]) {
            id list = ((id (*)(id, SEL))objc_msgSend)(sessionMgr, listSel);
            if ([list isKindOfClass:[NSArray class]]) {
                for (id info in (NSArray *)list) {
                    NSString *chatId = TweakFixPickerGroupIdFromObject(info);
                    if (chatId) {
                        [chatIds addObject:chatId];
                    }
                }
            }
        }
        SEL countSel = NSSelectorFromString(@"GetSessionCount");
        if ([sessionMgr respondsToSelector:countSel]) {
            unsigned int count = ((unsigned int (*)(id, SEL))objc_msgSend)(sessionMgr, countSel);
            SEL indexSel = NSSelectorFromString(@"GetSessionAtIndex:");
            SEL nameSel = NSSelectorFromString(@"GetSessionUserNameAtIndex:");
            if (count > 5000) {
                count = 5000;
            }
            for (unsigned int i = 0; i < count; i++) {
                NSString *chatId = nil;
                if ([sessionMgr respondsToSelector:indexSel]) {
                    id info = ((id (*)(id, SEL, unsigned int))objc_msgSend)(sessionMgr, indexSel, i);
                    chatId = TweakFixPickerGroupIdFromObject(info);
                }
                if (!chatId && [sessionMgr respondsToSelector:nameSel]) {
                    id name = ((id (*)(id, SEL, unsigned int))objc_msgSend)(sessionMgr, nameSel, i);
                    chatId = TweakFixPickerGroupIdFromObject(name);
                }
                if (chatId) {
                    [chatIds addObject:chatId];
                }
            }
        }
    }

    // 通讯录里的全部群（含从没打开过会话的群）
    id contactMgr = TweakFixService(@"CContactMgr");
    if (contactMgr) {
        for (NSString *selName in @[ @"getAllContactUserName", @"getAllContactUserNameFromCache" ]) {
            SEL sel = NSSelectorFromString(selName);
            if ([contactMgr respondsToSelector:sel]) {
                id list = ((id (*)(id, SEL))objc_msgSend)(contactMgr, sel);
                if ([list isKindOfClass:[NSArray class]]) {
                    for (id item in (NSArray *)list) {
                        NSString *chatId = TweakFixPickerGroupIdFromObject(item);
                        if (chatId) {
                            [chatIds addObject:chatId];
                        }
                    }
                }
            }
        }
    }

    SEL contactSel = NSSelectorFromString(@"getContactByName:");
    for (NSString *chatId in chatIds) {
        NSString *name = nil;
        if (contactMgr && [contactMgr respondsToSelector:contactSel]) {
            id contact = ((id (*)(id, SEL, id))objc_msgSend)(contactMgr, contactSel, chatId);
            name = TweakFixGetObject(contact, @"m_nsRemark");
            if (![name isKindOfClass:[NSString class]] || name.length == 0) {
                name = TweakFixGetObject(contact, @"m_nsNickName");
            }
            if ((![name isKindOfClass:[NSString class]] || name.length == 0)) {
                name = TweakFixGetObject(contact, @"chatRoomTopic");
            }
        }
        if (![name isKindOfClass:[NSString class]] || name.length == 0) {
            name = chatId;
        }
        [_groups addObject:@{ @"id": chatId, @"name": name }];
    }

    [_groups sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCompare:b[@"name"]];
    }];
    _filtered = [_groups mutableCopy];
    TweakFixLog(@"[Forward] 群列表：%lu 个（会话+通讯录）", (unsigned long)_groups.count);
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *keyword = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (keyword.length == 0) {
        _filtered = [_groups mutableCopy];
    } else {
        _filtered = [NSMutableArray array];
        for (NSDictionary *group in _groups) {
            if ([group[@"name"] rangeOfString:keyword options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [group[@"id"] rangeOfString:keyword options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [_filtered addObject:group];
            }
        }
    }
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _filtered.count > 0 ? _filtered.count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (_groups.count == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"勾选需要转发的群（共 %lu 个，已选 %lu 个）",
            (unsigned long)_groups.count, (unsigned long)_selected.count];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return _groups.count > 0 ? @"私聊消息不受此列表影响，可在上一页单独开关。" : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"groupCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"groupCell"];
    }
    if (_filtered.count == 0) {
        cell.textLabel.text = _groups.count == 0 ? @"暂无群聊" : @"没有匹配的群";
        cell.detailTextLabel.text = _groups.count == 0 ? @"请先在微信中登录并同步群聊" : @"换一个关键词试试";
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSDictionary *group = _filtered[indexPath.row];
    cell.textLabel.text = group[@"name"];
    cell.detailTextLabel.text = group[@"id"];
    cell.textLabel.textColor = UIColor.labelColor;
    cell.accessoryType = [_selected containsObject:group[@"id"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_filtered.count == 0) {
        return;
    }
    NSString *chatId = _filtered[indexPath.row][@"id"];
    if ([_selected containsObject:chatId]) {
        [_selected removeObject:chatId];
    } else {
        [_selected addObject:chatId];
    }
    [self.tableView reloadData];
}

@end

// 设置页分区
typedef NS_ENUM(NSInteger, TweakFixSection) {
    TweakFixSectionMaster      = 0, // 总开关
    TweakFixSectionInterface   = 1, // 界面（恢复旧版卡包）
    TweakFixSectionCallKit     = 2, // 语音来电（强制 CallKit）
    TweakFixSectionChat        = 3, // 聊天显示（屏蔽拍一拍 / 群待办）
    TweakFixSectionResponse    = 4, // 拦截响应
    TweakFixSectionBrowser     = 5, // 浏览器
    TweakFixSectionFileManager = 6, // 文件管理
    TweakFixSectionForward     = 7, // 消息转发 / 本地发送 API
    TweakFixSectionURLs        = 8, // 拦截 URL
    TweakFixSectionCount       = 9,
};

// 二级菜单标题（一级菜单的分类名）
%group TweakFixLogicCapture
%hook BaseMsgContentLogicController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gTweakFixLastLogicController = self;
}

// 自定义表情包的真实底层入口，HOOK_GUIDE.md 已实测确认。
// 只有用户实际发送过表情时才会走到这里，因此这里捕获到的 self 具备完整微信内部状态。
- (void)SendEmoticonMessage:(id)msgWrap {
    %orig;
    gTweakFixLastEmoticonLogicController = self;
    TweakFixNoteSend(@"已捕获真实表情发送控制器：%@", NSStringFromClass(object_getClass(self)));
}
%end

%hook BypMsgContentLogicController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gTweakFixLastLogicController = self;
}
%end
%end

// 卡片背景只放在 backgroundView，不插入 contentView。
// 这样 textLabel/detailTextLabel、系统箭头、UISwitch 仍使用系统原生布局，
// 不会被自定义容器裁剪或遮挡。
@interface TweakFixInsetCardBackgroundView : UIView
@property (nonatomic, assign) UIEdgeInsets cardInsets;
@property (nonatomic, strong) UIView *separatorView;
@end

@implementation TweakFixInsetCardBackgroundView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _cardInsets = UIEdgeInsetsMake(0, 16, 0, 16);
        self.backgroundColor = [UIColor clearColor];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.userInteractionEnabled = NO;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect cardFrame = UIEdgeInsetsInsetRect(self.bounds, _cardInsets);
    for (UIView *view in self.subviews) {
        if (view == _separatorView) continue;
        view.frame = cardFrame;
    }
    if (_separatorView) {
        CGFloat h = 1.0 / MAX([UIScreen mainScreen].scale, 1.0);
        _separatorView.frame = CGRectMake(CGRectGetMinX(cardFrame) + 16,
                                          CGRectGetMaxY(cardFrame) - h,
                                          CGRectGetWidth(cardFrame) - 32,
                                          h);
    }
}
@end

// 设置页：微信->我->插件->请求拦截
@interface TweakFixSettingsViewController : UITableViewController
- (instancetype)initWithDisplaySection:(NSInteger)section;
@end

@implementation TweakFixSettingsViewController {
    NSMutableArray *_urls;
    NSInteger _displaySection; // <0 表示一级菜单；>=0 只显示该分区
}
static char kTweakFixNavAppearanceCapturedKey;
static char kTweakFixNavStandardAppearanceKey;
static char kTweakFixNavScrollEdgeAppearanceKey;
static char kTweakFixNavCompactAppearanceKey;
static char kTweakFixNavTranslucentKey;
static char kTweakFixNavTintColorKey;
static char kTweakFixNavBarTintColorKey;
static char kTweakFixNavStyleAppliedKey;
static const NSInteger kTweakFixNavigationBackButtonTag = 0x54574642;

static void TweakFixCaptureNavigationBarAppearance(UINavigationBar *bar) {
    if (!bar || [objc_getAssociatedObject(bar, &kTweakFixNavAppearanceCapturedKey) boolValue]) {
        return;
    }
    objc_setAssociatedObject(bar, &kTweakFixNavAppearanceCapturedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (@available(iOS 13.0, *)) {
        objc_setAssociatedObject(bar, &kTweakFixNavStandardAppearanceKey,
                                 bar.standardAppearance ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kTweakFixNavScrollEdgeAppearanceKey,
                                 bar.scrollEdgeAppearance ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kTweakFixNavCompactAppearanceKey,
                                 bar.compactAppearance ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(bar, &kTweakFixNavTranslucentKey, @(bar.translucent), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavTintColorKey,
                             bar.tintColor ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavBarTintColorKey,
                             bar.barTintColor ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void TweakFixRestoreNavigationBarAppearance(UINavigationBar *bar) {
    if (!bar || ![objc_getAssociatedObject(bar, &kTweakFixNavAppearanceCapturedKey) boolValue]) {
        return;
    }
    if (@available(iOS 13.0, *)) {
        id standard = objc_getAssociatedObject(bar, &kTweakFixNavStandardAppearanceKey);
        id scrollEdge = objc_getAssociatedObject(bar, &kTweakFixNavScrollEdgeAppearanceKey);
        id compact = objc_getAssociatedObject(bar, &kTweakFixNavCompactAppearanceKey);
        if (standard && standard != [NSNull null]) bar.standardAppearance = standard;
        if (scrollEdge && scrollEdge != [NSNull null]) bar.scrollEdgeAppearance = scrollEdge;
        bar.compactAppearance = compact == [NSNull null] ? nil : compact;
    }
    NSNumber *translucent = objc_getAssociatedObject(bar, &kTweakFixNavTranslucentKey);
    if (translucent) bar.translucent = translucent.boolValue;
    id tintColor = objc_getAssociatedObject(bar, &kTweakFixNavTintColorKey);
    id barTintColor = objc_getAssociatedObject(bar, &kTweakFixNavBarTintColorKey);
    bar.tintColor = tintColor == [NSNull null] ? nil : tintColor;
    bar.barTintColor = barTintColor == [NSNull null] ? nil : barTintColor;

    objc_setAssociatedObject(bar, &kTweakFixNavAppearanceCapturedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavStandardAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavScrollEdgeAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavCompactAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavTranslucentKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavTintColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavBarTintColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(bar, &kTweakFixNavStyleAppliedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIColor *TweakFixCardColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:28.0/255.0 alpha:1.0];
        }
        return [UIColor whiteColor];
    }];
}

static void TweakFixApplyCardStyle(UITableView *tableView, UITableViewCell *cell, NSIndexPath *indexPath) {
    if (!cell || !indexPath) return;

    NSInteger rowCount = [tableView numberOfRowsInSection:indexPath.section];
    BOOL isFirst = (indexPath.row == 0);
    BOOL isLast = (indexPath.row == rowCount - 1);
    CGFloat radius = 12.0;

    CACornerMask mask = 0;
    if (isFirst) mask |= kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if (isLast)  mask |= kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;

    cell.backgroundColor = [UIColor clearColor];
    cell.contentView.backgroundColor = [UIColor clearColor];
    cell.contentView.layer.cornerRadius = 0;
    cell.contentView.layer.masksToBounds = NO;

    TweakFixInsetCardBackgroundView *background = [[TweakFixInsetCardBackgroundView alloc] initWithFrame:cell.bounds];
    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    card.backgroundColor = TweakFixCardColor();
    card.layer.cornerRadius = radius;
    if (@available(iOS 11.0, *)) {
        card.layer.maskedCorners = mask;
        card.layer.cornerCurve = kCACornerCurveContinuous;
    }
    card.layer.masksToBounds = YES;
    [background addSubview:card];

    if (!isLast) {
        UIView *separator = [[UIView alloc] initWithFrame:CGRectZero];
        if (@available(iOS 13.0, *)) {
            separator.backgroundColor = [UIColor separatorColor];
        } else {
            separator.backgroundColor = [UIColor colorWithWhite:0.9 alpha:1.0];
        }
        [card addSubview:separator];
        background.separatorView = separator;
    }
    cell.backgroundView = background;

    TweakFixInsetCardBackgroundView *selected = [[TweakFixInsetCardBackgroundView alloc] initWithFrame:cell.bounds];
    UIView *selectedCard = [[UIView alloc] initWithFrame:CGRectZero];
    selectedCard.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.12];
    selectedCard.layer.cornerRadius = radius;
    if (@available(iOS 11.0, *)) {
        selectedCard.layer.maskedCorners = mask;
        selectedCard.layer.cornerCurve = kCACornerCurveContinuous;
    }
    selectedCard.layer.masksToBounds = YES;
    [selected addSubview:selectedCard];
    cell.selectedBackgroundView = selected;

    // 系统分隔线已在 tableView 层关闭；这里保持正常 inset，
    // CGFLOAT_MAX 会让 contentView 宽度变成 0，导致文字全部消失。
    cell.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    cell.preservesSuperviewLayoutMargins = NO;
    cell.layoutMargins = UIEdgeInsetsMake(0, 28, 0, 28);
}

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _displaySection = -1;
    }
    return self;
}

- (instancetype)initWithDisplaySection:(NSInteger)section {
    self = [self init];
    if (self) {
        _displaySection = section;
    }
    return self;
}

- (void)TweakFixInstallNavigationBackButton {
    if (!self.navigationController || self.navigationController.viewControllers.count <= 1) {
        return;
    }

    UIButton *button = [self.navigationItem.leftBarButtonItem.customView isKindOfClass:[UIButton class]]
        ? (UIButton *)self.navigationItem.leftBarButtonItem.customView
        : nil;
    if (button && button.tag == kTweakFixNavigationBackButtonTag) {
        button.tintColor = UIColor.labelColor;
        self.navigationItem.hidesBackButton = YES;
        return;
    }

    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:14
                                                        weight:UIImageSymbolWeightRegular];
    UIImage *arrow = [[UIImage systemImageNamed:@"chevron.backward"
                              withConfiguration:configuration]
                      imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = kTweakFixNavigationBackButtonTag;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    button.tintColor = UIColor.labelColor;
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [button setImage:arrow forState:UIControlStateNormal];
    [button addTarget:self
               action:@selector(TweakFixNavigationBackTapped:)
     forControlEvents:UIControlEventTouchUpInside];
    button.accessibilityLabel = @"返回";

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithCustomView:button];
    self.navigationItem.hidesBackButton = YES;
}

- (void)TweakFixNavigationBackTapped:(id)sender {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    BOOL isSubmenu = _displaySection >= 0;
    // 一级菜单保留标题；二级菜单不显示标题，也不让返回按钮带出插件名称。
    self.title = isSubmenu ? @"" : @"请求拦截";
    self.navigationItem.backButtonTitle = @"";
    if (@available(iOS 14.0, *)) {
        self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    }
    // 一级和二级菜单共用同一个自定义返回项，保证图标尺寸、基线和点击区域完全一致。
    [self TweakFixInstallNavigationBackButton];
    // 右上角“圆圈感叹号”：点击弹出全部设置说明
    UIImage *infoIcon = [UIImage systemImageNamed:@"info.circle"];
    UIBarButtonItem *infoItem = [[UIBarButtonItem alloc] initWithImage:infoIcon style:UIBarButtonItemStylePlain target:self action:@selector(TweakFixShowHelp)];
    // 使用系统前景色（日间黑、夜间白），避免导航栏 tintColor 把它染成蓝色。
    infoItem.tintColor = UIColor.labelColor;
    self.navigationItem.rightBarButtonItem = infoItem;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id stored = [defaults objectForKey:kURLsKey];
    if (stored == nil) {
        _urls = [DefaultURLs() mutableCopy];
        [defaults setObject:_urls forKey:kURLsKey];
    } else if ([stored isKindOfClass:[NSArray class]]) {
        _urls = [stored mutableCopy];
        if (IsLegacyDefaultList(_urls)) {
            _urls = [DefaultURLs() mutableCopy];
            [defaults setObject:_urls forKey:kURLsKey];
        }
    } else {
        _urls = [NSMutableArray array];
    }
    [self.tableView reloadData];

    // 使用卡片内部分隔线，关闭系统分隔线
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;

    // 顶部内容跟随系统安全区：滚动时列表内容被导航栏遮挡、不穿透状态栏，
    // 首屏也从导航栏下方开始（总开关不会跑到最上面）
    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;

    // 尽早应用导航栏与页面配色（push 动画一开始就生效，避免进入时顶部先闪默认色再变）
    [self TweakFixApplyNavStyle];
    // 页面背景动态色（日间 238,238,238 / 夜间 24,24,24，参照参考图），顶部区域先铺好
    self.tableView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:24.0/255.0 green:24.0/255.0 blue:24.0/255.0 alpha:1.0];
        }
        return [UIColor colorWithRed:238.0/255.0 green:238.0/255.0 blue:238.0/255.0 alpha:1.0];
    }];
    self.view.backgroundColor = self.tableView.backgroundColor;
}

// 应用导航栏配色（不透明遮挡滚动内容；日间 238 / 夜间 17，参照参考图），push 动画与 appear 都调用
// 用 UINavigationBarAppearance 而非改 translucent，避免在 push 转场动画中触发导航栏大幅重绘（顶部错位黑条）
- (void)TweakFixApplyNavStyle {
    UINavigationBar *bar = self.navigationController.navigationBar;
    if (!bar) return;
    TweakFixCaptureNavigationBarAppearance(bar);
    if ([objc_getAssociatedObject(bar, &kTweakFixNavStyleAppliedKey) boolValue]) {
        bar.tintColor = UIColor.labelColor;
        return;
    }
    UIColor *navBg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:17.0/255.0 green:17.0/255.0 blue:17.0/255.0 alpha:1.0]; // (17,17,17)
        }
        return [UIColor colorWithRed:238.0/255.0 green:238.0/255.0 blue:238.0/255.0 alpha:1.0]; // (238,238,238)
    }];
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
        [app configureWithOpaqueBackground];
        app.backgroundColor = navBg;
        app.shadowColor = [UIColor clearColor];
        UIColor *buttonColor = UIColor.labelColor;
        NSDictionary *buttonAttributes = @{ NSForegroundColorAttributeName: buttonColor };
        app.buttonAppearance.normal.titleTextAttributes = buttonAttributes;
        app.buttonAppearance.highlighted.titleTextAttributes = buttonAttributes;
        app.backButtonAppearance.normal.titleTextAttributes = buttonAttributes;
        app.backButtonAppearance.highlighted.titleTextAttributes = buttonAttributes;
        app.doneButtonAppearance.normal.titleTextAttributes = buttonAttributes;
        app.doneButtonAppearance.highlighted.titleTextAttributes = buttonAttributes;
        bar.standardAppearance = app;
        bar.scrollEdgeAppearance = app;
        if (bar.compactAppearance) bar.compactAppearance = app;
        bar.tintColor = buttonColor;
        // 兼容低版本设置 barTintColor（部分微信容器仍读取 barTintColor）
        bar.barTintColor = navBg;
    } else {
        bar.translucent = NO;
        bar.tintColor = UIColor.labelColor;
        bar.barTintColor = navBg;
    }
    objc_setAssociatedObject(bar, &kTweakFixNavStyleAppliedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self TweakFixInstallNavigationBackButton];
    [self TweakFixApplyNavStyle];
    [self.tableView reloadData];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];

    UINavigationController *navigationController = self.navigationController;
    if (!navigationController) {
        return;
    }

    // 一级和二级菜单共用同一套导航栏外观。只在真正离开插件页面时恢复，
    // 避免 push/pop 动画开始瞬间先恢复默认样式而造成颜色和布局闪动。
    void (^restoreIfLeavingPlugin)(void) = ^{
        for (UIViewController *controller in navigationController.viewControllers) {
            if ([controller isKindOfClass:[TweakFixSettingsViewController class]]) {
                return;
            }
        }
        TweakFixRestoreNavigationBarAppearance(navigationController.navigationBar);
    };

    if (navigationController.transitionCoordinator) {
        [navigationController.transitionCoordinator
            animateAlongsideTransition:nil
                            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            restoreIfLeavingPlugin();
        }];
    } else {
        dispatch_async(dispatch_get_main_queue(), restoreIfLeavingPlugin);
    }
}

- (NSArray<NSArray<NSNumber *> *> *)ab_groups {
    NSMutableArray *groups = [NSMutableArray array];
    if (_displaySection < 0) {
        // 一级菜单：仿 WCPulse 的分组组织方式，只做 UI 分组，逻辑行号保持不变
        [groups addObject:@[@0]];                 // 总开关
        [groups addObject:@[@1, @2, @3, @4]];      // 功能
        [groups addObject:@[@5, @6]];              // 工具
        [groups addObject:@[@7, @8]];              // 数据与规则
        return groups;
    }
    switch (_displaySection) {
        case TweakFixSectionMaster:
            return @[@[@0]];
        case TweakFixSectionInterface:
            return @[
                @[@0, @1],               // 卡包
                @[@25, @26, @27, @28],   // 入口显示（WxOpt 移植）
                @[@2, @3],               // 支付与订阅号
                @[@4, @5, @6, @7, @8, @9], // 已读
                @[@10, @11, @12, @13, @14, @15, @16, @17, @18, @19, @20, @21, @22], // 底栏与界面
                @[@23, @24],              // 消息自动已读
            ];
        case TweakFixSectionCallKit:
            return @[@[@0, @1, @2, @3, @4, @5], @[@6, @7, @8]];  // 系统来电 / 勿扰模式
        case TweakFixSectionChat:
            return @[@[@0, @1], @[@2, @3], @[@4], @[@5, @6]]; // 群聊显示 / 通讯录 / 其他 / 拦截撤回
        case TweakFixSectionResponse:
            return @[@[@0, @1]];          // 拦截响应
        case TweakFixSectionBrowser:
            return @[@[@0]];              // 浏览器
        case TweakFixSectionFileManager:
            return @[@[@0, @1, @2]];      // 文件与日志
        case TweakFixSectionForward:
            return @[
                @[@0, @1, @2, @3],        // 消息转发
                @[@4, @5, @6, @7, @8, @9], // 本地 API
                @[@10],                   // 后台
            ];
        case TweakFixSectionURLs: {
            NSMutableArray *rows = [NSMutableArray array];
            for (NSInteger i = 0; i <= _urls.count; i++) {
                [rows addObject:@(i)];
            }
            return @[rows];
        }
        default:
            return @[@[]];
    }
}

- (NSArray<NSString *> *)ab_groupTitles {
    if (_displaySection < 0) {
        return @[@"总开关", @"功能", @"工具", @"数据与规则"];
    }
    switch (_displaySection) {
        case TweakFixSectionMaster:      return @[@"总开关"];
        case TweakFixSectionInterface:   return @[@"卡包", @"入口显示", @"支付与订阅号", @"已读", @"底栏与界面", @"消息自动已读"];
        case TweakFixSectionCallKit:     return @[@"系统来电", @"勿扰模式"];
        case TweakFixSectionChat:        return @[@"群聊显示", @"通讯录", @"其他", @"拦截撤回"];
        case TweakFixSectionResponse:    return @[@"拦截响应"];
        case TweakFixSectionBrowser:     return @[@"浏览器"];
        case TweakFixSectionFileManager: return @[@"文件与日志"];
        case TweakFixSectionForward:     return @[@"消息转发", @"本地 API", @"后台"];
        case TweakFixSectionURLs:        return @[@"规则列表"];
        default:                           return @[@""];
    }
}

- (NSInteger)ab_logicalRowForIndexPath:(NSIndexPath *)indexPath {
    NSArray<NSArray<NSNumber *> *> *groups = [self ab_groups];
    if (indexPath.section < 0 || indexPath.section >= (NSInteger)groups.count) {
        return 0;
    }
    NSArray<NSNumber *> *rows = groups[indexPath.section];
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)rows.count) {
        return 0;
    }
    return rows[indexPath.row].integerValue;
}

- (NSIndexPath *)ab_visibleIndexPathForLogicalRow:(NSInteger)logicalRow {
    NSArray<NSArray<NSNumber *> *> *groups = [self ab_groups];
    for (NSInteger section = 0; section < (NSInteger)groups.count; section++) {
        NSArray<NSNumber *> *rows = groups[section];
        for (NSInteger row = 0; row < (NSInteger)rows.count; row++) {
            if (rows[row].integerValue == logicalRow) {
                return [NSIndexPath indexPathForRow:row inSection:section];
            }
        }
    }
    return nil;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return [self ab_groups].count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSArray<NSArray<NSNumber *> *> *groups = [self ab_groups];
    if (section < 0 || section >= (NSInteger)groups.count) {
        return 0;
    }
    return groups[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSArray<NSString *> *titles = [self ab_groupTitles];
    if (section < 0 || section >= (NSInteger)titles.count) {
        return nil;
    }
    return titles[section];
}

// 全部设置说明（原来显示在各分区 footer，现集中到右上角感叹号弹出）
static NSString *TweakFixPluginHelpText(void) {
    return @"【总开关】\n关闭后插件不再拦截任何请求\n\n"
    @"【界面】\n"
    @"· 旧版卡包：微信把“卡包”热更新成了“小店与卡包”，开启后点击卡包回到旧版卡包首页（优惠券/会员卡/交通卡/票证）。\n"
    @"· 卡包页面实现：旧版卡包首页各入口实际跳转的页面类。\n"
    @"· 独立卡包：在“我”页“服务”下显示卡包入口（开着“旧版卡包”时点它进旧版首页，否则走微信原生卡包路由）。\n"
    @"· 屏蔽小薇：隐藏小薇入口（加号面板、主界面左上角眼睛、聊天浮窗）并拦截小薇页面；匹配规则也可能命中客服或公众号对话，正常对话打不开时请关闭。\n"
    @"· 屏蔽作品 / 屏蔽小店：隐藏“我”页的“作品”行 / “小店与卡包”行。以上四项改动后重进“我”页生效。\n"
    @"· 付款页余额：收付款码页在“零钱”后显示真实剩余金额。\n"
    @"· 屏蔽服务号文章：订阅号消息流下方资讯文章（该页为 Flutter 渲染，原生屏蔽可能不生效）。\n"
    @"· 长按标题已读：公众号列表页长按/双击标题，一键把全部公众号未读标记为已读。\n"
    @"· 已读提示：一键已读完成后弹出提示并轻微震动（公众号与主页共用）。\n"
    @"· 提示文本：自定义已读完成提示的文字。\n"
    @"· 进入自动已读：进入公众号列表页自动一键已读；2 小时内重复进入不再自动已读，手动长按/双击不受限。\n"
    @"· 主页一键已读：消息列表页底部“微信”tab 向上拖动，已读全部会话并清除所有数字（底部气泡与各消息行气泡同步爆炸）。\n"
    @"· 上滑灵敏度：触发主页一键已读所需的上滑速度阈值，50~800，越小越灵敏。\n"
    @"· 开启 Spotlight：把微信联系人索引到系统桌面 Spotlight，可在桌面搜索中直接搜到联系人。首次开启需等待系统 Spotlight 建索引；支持备注、昵称、拼音搜索，点击搜索结果进入聊天。\n\n"
    @"【语音来电】\n"
    @"微信在部分设备上用 LiveCommunicationKit（App 内顶部浮窗）接来电。开启“强制系统来电”后，语音/视频来电在系统电话界面显示。“微信音频/微信视频”那行来自 CXProviderConfiguration.localizedName，图标来自 iconTemplateImageData。开启“忽略二次确认”后，从系统来电回拨微信时不再显示“语音通话”确认弹窗，直接继续拨号。开启“通话镜像”后，视频通话对方看到的画面与本地预览一致。\n\n"
    @"【勿扰模式】\n"
    @"开启后自动拒接微信语音/视频来电，可配置自动回复文本。拒接方式中的“用户占线/用户忙”为尽力模式，底层使用系统 CallKit 拒接兜底，不改动微信私有信令。\n\n"
    @"【聊天显示】\n"
    @"全局屏蔽只对群聊生效：群里的拍一拍/群待办不再显示，私聊不受影响。单群可用“聊天信息 → 插件”里的“显示拍一拍/显示群待办”单独放开，单群设置优先于全局。\n\n"
    @"【拦截撤回】\n"
    @"开启后拦截微信撤回：对方撤回后你的原消息仍保留，只显示一条撤回提示。自定义提示留空时使用微信默认提示。\n\n"
    @"【拦截响应】\n"
    @"对所有命中的请求生效：选择响应格式即决定 Content-Type；“空响应”返回 200 且不发送任何内容。\n\n"
    @"【浏览器】\n"
    @"开启后内置浏览器标题下不再显示网址（恢复旧版样式）。\n\n"
    @"【文件管理】\n"
    @"浏览当前 App 数据目录，支持编辑 plist 文件。\n\n"
    @"【消息转发】\n"
    @"· Webhook 地址：收到的消息会以 JSON POST 到该地址；未填写时不转发。\n"
    @"· 转发私聊消息：默认开启。群聊消息只在“群聊白名单”勾选的群里转发。\n"
    @"· 群聊白名单：从当前账号已有群聊（会话 + 通讯录）中勾选，未勾选的群不转发；列表太长可用搜索。\n"
    @"· 本地 API：在 Wi-Fi 下监听本机 IP，外部 POST /send 即可用当前微信号发消息；支持可选密钥校验。\n"
    @"· 本机 IP：默认自动取 Wi-Fi 地址（en0）；若显示不对或关闭 Wi-Fi 后想改地址，可在“本机 IP”一行手动指定。\n"
    @"· 请求体：{\"to\":\"wxid_xxx 或 123@chatroom\",\"type\":\"text/image/video/voice/sticker\",\"content\":\"文字\",\"url\":\"媒体地址\"}。\n"
    @"  媒体会先下载缓存到 Documents/TweakFixMedia；.gif 强制走微信自定义表情/动图链路，保留动图；其余静态图走图片消息；sticker/emoticon 走自定义表情；语音走语音消息；视频以 mp4 文件消息发送（可在微信内点开播放）。\n\n"
    @"【拦截 URL】\n"
    @"不含 * 时按前缀匹配（请求地址以该 URL 开头）；含 * 时按泛匹配，例如 https://*.tweak.com 或 https://a.baidu.com/api=*。左滑单条规则可禁用/启用/删除，禁用的规则保留但不参与拦截。\n\n"
    @"";
}

- (void)TweakFixShowHelp {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"设置说明"
                                                                message:TweakFixPluginHelpText()
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return nil; // 详细说明已移动到右上角“感叹号”按钮
}

// 响应内容预览（换行压平 + 截断）
- (NSString *)previewForResponseBody:(NSString *)body {
    NSString *flat = [body stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    flat = [flat stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
    if (flat.length > 60) {
        flat = [[flat substringToIndex:60] stringByAppendingString:@"…"];
    }
    return flat.length > 0 ? flat : @"（空）";
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    TweakFixApplyCardStyle(tableView, cell, indexPath);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger row = [self ab_logicalRowForIndexPath:indexPath];
    if (_displaySection < 0 && row >= 1) {
        // 一级菜单：分类入口（与总开关同级）
        UITableViewCell *nav = [tableView dequeueReusableCellWithIdentifier:@"abMenuCell"];
        if (!nav) {
            nav = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"abMenuCell"];
        }
        nav.preservesSuperviewLayoutMargins = NO;
        nav.layoutMargins = UIEdgeInsetsMake(0, 28, 0, 28);
        static NSString *const names[8] = { @"布局与显示", @"语音来电", @"聊天显示", @"拦截响应",
                                            @"浏览器", @"文件管理", @"消息转发", @"拦截 URL" };
        static NSString *const subs[8]  = { @"卡包 / 小薇 / 已读 / 底栏", @"强制系统来电", @"拍一拍 / 群待办 / 拦截撤回", @"响应格式与内容",
                                            @"隐藏内置浏览器网址", @"目录浏览与日志", @"Webhook、白名单、/send", @"前缀 / 泛匹配规则" };
        NSInteger idx = MIN(MAX(row - 1, 0), 7);
        nav.textLabel.text = names[idx];
        nav.detailTextLabel.text = subs[idx];
        nav.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        nav.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        nav.selectionStyle = UITableViewCellSelectionStyleDefault;
        nav.accessoryView = nil;
        return nav;
    }
    NSInteger sec = _displaySection >= 0 ? _displaySection : (_displaySection < 0 ? row : indexPath.section);
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
    }
    // 内容左右向中间缩进（参照参考图：cell 内容左起点约 30pt）
    cell.preservesSuperviewLayoutMargins = NO;
    cell.layoutMargins = UIEdgeInsetsMake(0, 28, 0, 28);
    if (sec == TweakFixSectionMaster) {
        cell.textLabel.text = @"总开关";
        cell.detailTextLabel.text = nil;
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = TweakFixEnabled();
        [sw addTarget:self action:@selector(masterSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (sec == TweakFixSectionInterface) {
        cell.accessoryView = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        BOOL glassOn = WCTabBarGlassEnabled();
        if (row == 0) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"旧版卡包";
            cell.detailTextLabel.text = @"恢复 优惠券/会员卡/交通卡/票证 首页";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = OldCardPageEnabled();
            [sw addTarget:self action:@selector(oldCardPageSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 1) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"卡包页面实现";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.text = ConfiguredOldCardPageClass();
        } else if (row == 2) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"付款页余额";
            cell.detailTextLabel.text = @"收付款码页显示 剩余X元（零钱）";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = ShowPayBalanceEnabled();
            [sw addTarget:self action:@selector(payBalanceSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 3) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"屏蔽服务号文章";
            cell.detailTextLabel.text = @"服务号收纳页只留通知";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = BlockServiceArticleEnabled();
            [sw addTarget:self action:@selector(blockServiceArticleSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 4) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"长按标题已读";
            cell.detailTextLabel.text = @"公众号列表页长按/双击标题，一键标记全部未读";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = MarkBrandReadEnabled();
            [sw addTarget:self action:@selector(markBrandReadSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 5) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"已读提示";
            cell.detailTextLabel.text = @"一键已读后提示+轻微震动";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = MarkBrandReadTipEnabled();
            [sw addTarget:self action:@selector(markBrandReadTipSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 6) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"提示文本";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.text = MarkBrandReadTipText();
        } else if (row == 7) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"进入自动已读";
            cell.detailTextLabel.text = @"进入公众号列表页自动标记全部未读（2小时内不重复）";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = AutoMarkBrandReadEnabled();
            [sw addTarget:self action:@selector(autoMarkBrandReadSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 8) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"主页一键已读";
            cell.detailTextLabel.text = @"“微信”tab 上滑，已读全部并清除数字";
            cell.textLabel.textColor = UIColor.labelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = MainReadEnabled();
            [sw addTarget:self action:@selector(mainReadSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 9) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"上滑灵敏度";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f（50~800，越小越灵敏）", MainReadSpeedThreshold()];
        } else if (row == 10) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"启用底栏玻璃";
            cell.detailTextLabel.text = @"启用 WCTabBarGlass 原生液态底栏";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = WCTabBarGlassEnabled();
            [sw addTarget:self action:@selector(wcGlassEnabledSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 11) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"底栏边框高光";
            cell.detailTextLabel.text = @"显示玻璃底栏周围边框/高光";
            cell.textLabel.textColor = glassOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = glassOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = glassOn && WCTabBarGlassRimEnabled();
            sw.enabled = glassOn;
            [sw addTarget:self action:@selector(wcGlassRimSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.alpha = glassOn ? 1.0 : 0.5;
        } else if (row == 12) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"隐藏底栏文字标签";
            cell.detailTextLabel.text = @"隐藏底部 Tab 的文字";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = WCTabBarGlassHideLargeText();
            [sw addTarget:self action:@selector(wcGlassHideLargeTextSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 13) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"胶囊收纳";
            cell.detailTextLabel.text = @"滚动时收纳底栏为胶囊";
            cell.textLabel.textColor = glassOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = glassOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = glassOn && WCTabBarGlassCapsuleEnabled();
            sw.enabled = glassOn;
            [sw addTarget:self action:@selector(wcGlassCapsuleSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.alpha = glassOn ? 1.0 : 0.5;
        } else if (row >= 14 && row <= 16) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            NSInteger parameter = row - 14;
            UISlider *slider = [[UISlider alloc] init];
            slider.tag = parameter;
            [slider addTarget:self action:@selector(wcGlassParameterSliderChanged:) forControlEvents:UIControlEventValueChanged];
            float value = WCTabBarGlassParameterValue(parameter);
            if (parameter == 0) {
                slider.minimumValue = 0;
                slider.maximumValue = 0.6;
                cell.textLabel.text = @"换页动画时长";
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f ms", value * 1000];
            } else {
                slider.minimumValue = 0;
                slider.maximumValue = 1;
                cell.textLabel.text = parameter == 1 ? @"玻璃透明度" : @"模糊程度";
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%%", value * 100];
            }
            slider.value = value;
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            cell.accessoryView = slider;
        } else if (row == 17) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            BOOL capsuleOn = glassOn && WCTabBarGlassCapsuleEnabled();
            UISlider *slider = [[UISlider alloc] init];
            slider.minimumValue = 8;
            slider.maximumValue = 80;
            slider.tag = 0;
            slider.value = WCTabBarGlassCapsuleParameterValue(0);
            slider.enabled = capsuleOn;
            [slider addTarget:self action:@selector(wcCapsuleParameterSliderChanged:) forControlEvents:UIControlEventValueChanged];
            cell.textLabel.text = @"收纳灵敏度";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f pt（越小越灵敏）", slider.value];
            cell.textLabel.textColor = capsuleOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = capsuleOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            cell.accessoryView = slider;
            cell.alpha = capsuleOn ? 1.0 : 0.5;
        } else if (row == 18) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            BOOL capsuleOn = glassOn && WCTabBarGlassCapsuleEnabled();
            UISlider *slider = [[UISlider alloc] init];
            slider.minimumValue = 0.05;
            slider.maximumValue = 0.8;
            slider.tag = 1;
            slider.value = WCTabBarGlassCapsuleParameterValue(1);
            slider.enabled = capsuleOn;
            [slider addTarget:self action:@selector(wcCapsuleParameterSliderChanged:) forControlEvents:UIControlEventValueChanged];
            cell.textLabel.text = @"过渡动画时长";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f ms", slider.value * 1000];
            cell.textLabel.textColor = capsuleOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = capsuleOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            cell.accessoryView = slider;
            cell.alpha = capsuleOn ? 1.0 : 0.5;
        } else if (row == 19) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            BOOL capsuleOn = glassOn && WCTabBarGlassCapsuleEnabled();
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = WCTabBarGlassCapsuleHapticEnabled();
            sw.enabled = capsuleOn;
            [sw addTarget:self action:@selector(wcCapsuleHapticSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.textLabel.text = @"点击 Tab 触感";
            cell.detailTextLabel.text = @"点击底部 Tab 时触发触感反馈";
            cell.textLabel.textColor = capsuleOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = capsuleOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            cell.accessoryView = sw;
            cell.alpha = capsuleOn ? 1.0 : 0.5;
        } else if (row == 20) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            BOOL capsuleOn = glassOn && WCTabBarGlassCapsuleEnabled() && WCTabBarGlassCapsuleHapticEnabled();
            UISlider *slider = [[UISlider alloc] init];
            slider.minimumValue = 0;
            slider.maximumValue = 1;
            slider.tag = 2;
            slider.value = WCTabBarGlassCapsuleParameterValue(2);
            slider.enabled = capsuleOn;
            [slider addTarget:self action:@selector(wcCapsuleParameterSliderChanged:) forControlEvents:UIControlEventValueChanged];
            cell.textLabel.text = @"触感强度";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%%", slider.value * 100];
            cell.textLabel.textColor = capsuleOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = capsuleOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            cell.accessoryView = slider;
            cell.alpha = capsuleOn ? 1.0 : 0.5;
        } else if (row == 21) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            BOOL capsuleOn = glassOn && WCTabBarGlassCapsuleEnabled();
            UISlider *slider = [[UISlider alloc] init];
            slider.minimumValue = 0;
            slider.maximumValue = 30;
            slider.tag = 3;
            slider.value = WCTabBarGlassCapsuleParameterValue(3);
            slider.enabled = capsuleOn;
            [slider addTarget:self action:@selector(wcCapsuleParameterSliderChanged:) forControlEvents:UIControlEventValueChanged];
            cell.textLabel.text = @"自动收纳";
            cell.detailTextLabel.text = slider.value <= 0 ? @"关闭" : [NSString stringWithFormat:@"%.0f 秒", slider.value];
            cell.textLabel.textColor = capsuleOn ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.textColor = capsuleOn ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
            cell.accessoryView = slider;
            cell.alpha = capsuleOn ? 1.0 : 0.5;
        } else if (row == 22) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"恢复默认参数";
            cell.detailTextLabel.text = @"恢复底栏玻璃与胶囊默认参数";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            cell.accessoryView = nil;
        } else if (row == 23) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"消息自动已读";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"每隔 %ld 分钟自动标记所有会话已读", (long)AutoReadMessagesMinutes()];
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = AutoReadMessagesEnabled();
            [sw addTarget:self action:@selector(autoReadMessagesSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 24) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"自动已读范围";
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 分钟", (long)AutoReadMessagesMinutes()];
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            cell.accessoryView = nil;
        } else if (row >= 25 && row <= 28) {
            // WxOpt 移植四开关，样式沿用本页其它开关行
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            UISwitch *sw = [[UISwitch alloc] init];
            if (row == 25) {
                cell.textLabel.text = @"独立卡包";
                cell.detailTextLabel.text = @"“我”页“服务”下显示卡包入口（改动后重进“我”页生效）";
                sw.on = IndependentCardEnabled();
                [sw addTarget:self action:@selector(independentCardSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            } else if (row == 26) {
                cell.textLabel.text = @"屏蔽小薇";
                cell.detailTextLabel.text = @"隐藏小薇入口并拦截小薇页面";
                sw.on = BlockXiaoWeiEnabled();
                [sw addTarget:self action:@selector(blockXiaoWeiSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            } else if (row == 27) {
                cell.textLabel.text = @"屏蔽作品";
                cell.detailTextLabel.text = @"隐藏“我”页“作品”行（改动后重进“我”页生效）";
                sw.on = BlockWorksEnabled();
                [sw addTarget:self action:@selector(blockWorksSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            } else {
                cell.textLabel.text = @"屏蔽小店";
                cell.detailTextLabel.text = @"隐藏“我”页“小店与卡包”行（改动后重进“我”页生效）";
                sw.on = BlockShopEnabled();
                [sw addTarget:self action:@selector(blockShopSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            }
            cell.accessoryView = sw;
        }
    } else if (sec == TweakFixSectionCallKit) {
        cell.textLabel.textColor = UIColor.labelColor;
        cell.accessoryView = nil;
        if (row == 0) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"强制系统来电（CallKit）";
            cell.detailTextLabel.text = @"来电显示在系统电话界面";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = ForceCallKitEnabled();
            [sw addTarget:self action:@selector(forceCallKitSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 1) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"隐藏来电名称";
            cell.detailTextLabel.text = @"隐藏“微信音频 / 微信视频”那行";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = CallKitHideNameEnabled();
            [sw addTarget:self action:@selector(callKitHideNameSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 2) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"自定义来电名称";
            cell.detailTextLabel.text = CallKitCustomName() ?: @"未设置（点击修改，留空即取消）";
        } else if (row == 3) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"隐藏来电图标";
            cell.detailTextLabel.text = @"隐藏锁屏来电上的微信图标";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = CallKitHideIconEnabled();
            [sw addTarget:self action:@selector(callKitHideIconSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 4) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"忽略二次确认";
            cell.detailTextLabel.text = @"系统来电回拨微信时，不再弹语音通话确认";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = IgnoreCallKitReconfirmEnabled();
            [sw addTarget:self action:@selector(ignoreCallKitReconfirmSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 5) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"通话镜像";
            cell.detailTextLabel.text = @"对方看到的画面与本地预览一致";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = VideoCallMirrorEnabled();
            [sw addTarget:self action:@selector(videoCallMirrorSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 6) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"勿扰模式";
            cell.detailTextLabel.text = @"开启后自动拒接语音/视频来电";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = CallDNDEnabled();
            [sw addTarget:self action:@selector(callDNDSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 7) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"自动拒接方式";
            cell.detailTextLabel.text = CallDNDRejectModeLabel();
        } else if (row == 8) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"自动回复内容";
            cell.detailTextLabel.text = CallDNDAutoReplyText();
        }
    } else if (sec == TweakFixSectionChat) {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.textLabel.textColor = UIColor.labelColor;
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        BOOL isRevokeTipRow = (row == 6);
        UISwitch *sw = isRevokeTipRow ? nil : [[UISwitch alloc] init];
        if (row == 0) {
            cell.textLabel.text = @"全局屏蔽拍一拍";
            cell.detailTextLabel.text = @"只对所有群聊生效，私聊不受影响";
            sw.on = GlobalBlockPat();
            [sw addTarget:self action:@selector(blockPatSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (row == 1) {
            cell.textLabel.text = @"全局屏蔽群待办";
            cell.detailTextLabel.text = @"所有群聊都不显示群待办";
            sw.on = GlobalBlockGroupUndone();
            [sw addTarget:self action:@selector(blockGroupUndoneSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (row == 2) {
            cell.textLabel.text = @"开启 Spotlight";
            cell.detailTextLabel.text = @"索引微信联系人到桌面搜索";
            sw.on = SpotlightContactsEnabled();
            [sw addTarget:self action:@selector(spotlightContactsSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (row == 3) {
            cell.textLabel.text = @"Spotlight 自愈重建";
            cell.detailTextLabel.text = @"默认关闭，开启后允许自动刷新；关闭时仅在重新开启 Spotlight 时重建";
            sw.on = SpotlightSelfHealEnabled();
            [sw addTarget:self action:@selector(spotlightSelfHealSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (row == 4) {
            cell.textLabel.text = @"打开Url Scheme";
            cell.detailTextLabel.text = @"支持 weixin://send/... 打开网页 / 小程序 / 聊天 / 发文本/图片/视频";
            sw.on = OpenUrlSchemeEnabled();
            [sw addTarget:self action:@selector(openUrlSchemeSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (row == 5) {
            cell.textLabel.text = @"拦截撤回";
            cell.detailTextLabel.text = @"开启后拦截微信撤回提示";
            sw.on = BlockRevokeEnabled();
            [sw addTarget:self action:@selector(blockRevokeSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        } else if (isRevokeTipRow) {
            cell.textLabel.text = @"自定义提示";
            NSString *tip = BlockRevokeTipText();
            cell.detailTextLabel.text = tip.length > 0 ? tip : @"留空使用微信默认提示";
        }
        if (isRevokeTipRow) {
            cell.accessoryView = nil;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.accessoryView = sw;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
    } else if (sec == TweakFixSectionResponse) {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.textColor = UIColor.labelColor;
        if (row == 0) {
            cell.textLabel.text = @"响应格式";
            cell.detailTextLabel.text = ResponseTypeLabel(ConfiguredResponseType());
        } else {
            cell.textLabel.text = @"响应内容";
            cell.detailTextLabel.text = ResponseIsEmpty() ? @"空响应：不发送任何内容"
                                                          : [self previewForResponseBody:ConfiguredResponseBody()];
        }
    } else if (sec == TweakFixSectionBrowser) {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.textLabel.text = @"隐藏网址";
        cell.detailTextLabel.text = @"标题下不显示网址（恢复旧版）";
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = BrowserURLHideEnabled();
        [sw addTarget:self action:@selector(browserURLSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (sec == TweakFixSectionFileManager) {
        if (row == 0) {
            cell.accessoryView = nil;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.textColor = UIColor.labelColor;
            cell.textLabel.text = @"文件管理";
            cell.detailTextLabel.text = @"浏览数据目录 / 编辑 plist / 查看文本";
        } else if (row == 1) {
            cell.accessoryView = nil;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.textColor = UIColor.labelColor;
            cell.textLabel.text = @"记录日志";
            cell.detailTextLabel.text = @"排查问题用，默认关闭";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = LogEnabled();
            [sw addTarget:self action:@selector(logSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else {
            cell.accessoryView = nil;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.textColor = UIColor.labelColor;
            cell.textLabel.text = @"查看日志";
            cell.detailTextLabel.text = @"Documents/TweakFix.log";
        }
    } else if (sec == TweakFixSectionForward) {
        cell.accessoryView = nil;
        cell.textLabel.textColor = UIColor.labelColor;
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (row == 0) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"消息转发";
            cell.detailTextLabel.text = @"收到消息后 POST 到外部 Webhook";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = ForwardEnabled();
            [sw addTarget:self action:@selector(forwardSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 1) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"Webhook 地址";
            NSString *url = ForwardWebhook();
            cell.detailTextLabel.text = url.length > 0 ? url : @"未设置（点击填写）";
        } else if (row == 2) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"转发私聊消息";
            cell.detailTextLabel.text = @"默认开启；群聊仅转发白名单";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = ForwardPrivateEnabled();
            [sw addTarget:self action:@selector(forwardPrivateSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 3) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"群聊白名单";
            NSUInteger count = ForwardGroupWhitelist().count;
            cell.detailTextLabel.text = count > 0 ? [NSString stringWithFormat:@"已选 %lu 个群", (unsigned long)count] : @"未选择（点击勾选）";
        } else if (row == 4) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"本地 API 服务";
            cell.detailTextLabel.text = @"Wi-Fi 下用本机 IP 访问（POST /send）";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = LocalAPIEnabled();
            [sw addTarget:self action:@selector(localAPISwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (row == 5) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"API 端口";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld", (long)LocalAPIPort()];
        } else if (row == 6) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"API 密钥";
            cell.detailTextLabel.text = LocalAPIToken().length > 0 ? @"已设置（请求需带 token）" : @"未设置（局域网均可访问）";
        } else if (row == 7) {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"API 地址";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@/send（点击复制）", TweakFixLocalAPIAddress()];
        } else if (row == 8) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"本机 IP";
            NSString *manualIP = LocalAPIIPManual();
            NSString *autoIP = TweakFixDetectWiFiIPAddress();
            if (manualIP.length > 0) {
                cell.detailTextLabel.text = [NSString stringWithFormat:@"手动：%@", manualIP];
            } else if (autoIP.length > 0) {
                cell.detailTextLabel.text = [NSString stringWithFormat:@"自动：%@", autoIP];
            } else {
                cell.detailTextLabel.text = @"未检测到 Wi-Fi，点击手动指定";
            }
        } else if (row == 9) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.textLabel.text = @"消息时间限制";
            NSInteger minutes = ForwardMaxMinutes();
            cell.detailTextLabel.text = minutes > 0 ? [NSString stringWithFormat:@"只转发 %ld 分钟内的消息", (long)minutes] : @"不限制时间";
        } else {
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"微信后台常驻";
            cell.detailTextLabel.text = @"开启后尽量保持后台不被系统挂起";
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = KeepAliveEnabled();
            [sw addTarget:self action:@selector(keepAliveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        if (row < _urls.count) {
            NSString *pattern = _urls[row];
            BOOL disabled = IsURLDisabled(pattern);
            cell.textLabel.text = pattern;
            cell.textLabel.textColor = disabled ? UIColor.secondaryLabelColor : UIColor.labelColor;
            cell.detailTextLabel.text = disabled ? @"已禁用（左滑可启用）" : @"点击修改（左滑可禁用/删除）";
        } else {
            cell.textLabel.text = @"＋ 添加 URL";
            cell.detailTextLabel.text = nil;
            cell.textLabel.textColor = UIColor.systemBlueColor;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.navigationController.topViewController != self) {
        return; // 防止快速连点导致重复 push
    }
    NSInteger row = [self ab_logicalRowForIndexPath:indexPath];
    if (_displaySection < 0 && row >= 1) {
        TweakFixSettingsViewController *subVC = [[TweakFixSettingsViewController alloc] initWithDisplaySection:row];
        [self.navigationController pushViewController:subVC animated:YES];
        return;
    }
    NSInteger sec = _displaySection >= 0 ? _displaySection : (_displaySection < 0 ? row : indexPath.section);
    if (sec == TweakFixSectionResponse) {
        if (row == 0) {
            [self chooseResponseType];
        } else {
            TweakFixResponseBodyViewController *editor = [[TweakFixResponseBodyViewController alloc] init];
            [self.navigationController pushViewController:editor animated:YES];
        }
        return;
    }
    if (sec == TweakFixSectionInterface && row == 1) {
        [self chooseOldCardPageClass];
        return;
    }
    if (sec == TweakFixSectionInterface && row == 6) {
        [self editMarkBrandReadTipText];
        return;
    }
    if (sec == TweakFixSectionInterface && row == 9) {
        [self editMainReadSpeed];
        return;
    }
    if (sec == TweakFixSectionInterface && row == 22) {
        WCTabBarGlassResetParameters();
        [self.tableView reloadData];
        return;
    }
    if (sec == TweakFixSectionInterface && row == 24) {
        [self editAutoReadMessagesMinutes];
        return;
    }
    if (sec == TweakFixSectionCallKit && row == 2) {
        [self editCallKitCustomName];
        return;
    }
    if (sec == TweakFixSectionCallKit && row == 7) {
        [self chooseCallDNDRejectMode];
        return;
    }
    if (sec == TweakFixSectionCallKit && row == 8) {
        [self editCallDNDAutoReply];
        return;
    }
    if (sec == TweakFixSectionChat && row == 6) {
        [self editBlockRevokeTip];
        return;
    }
    if (sec == TweakFixSectionFileManager) {
        if (row == 0) {
            TweakFixFileBrowserViewController *browser = [[TweakFixFileBrowserViewController alloc] initWithPath:NSHomeDirectory()];
            [self.navigationController pushViewController:browser animated:YES];
        } else if (row == 2) {
            NSString *logPath = TweakFixLogFilePath();
            if (![[NSFileManager defaultManager] fileExistsAtPath:logPath]) {
                [[NSString stringWithFormat:@"[启动] 日志文件尚未生成，运行一次相关功能后就有了\n"] writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
            }
            TweakFixPlistEditorViewController *viewer = [[TweakFixPlistEditorViewController alloc] initWithPath:logPath plainText:YES];
            [self.navigationController pushViewController:viewer animated:YES];
        }
        return;
    }
    if (sec == TweakFixSectionForward) {
        if (row == 1) {
            [self editForwardWebhook];
        } else if (row == 3) {
            TweakFixGroupPickerViewController *picker = [[TweakFixGroupPickerViewController alloc] init];
            [self.navigationController pushViewController:picker animated:YES];
        } else if (row == 5) {
            [self editLocalAPIPort];
        } else if (row == 6) {
            [self editLocalAPIToken];
        } else if (row == 7) {
            UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
            NSString *address = TweakFixLocalAPIAddress();
            if ([address containsString:@"未连接Wi-Fi"]) {
                [self editLocalAPIIP];
            } else {
                pasteboard.string = address;
                TweakFixShowToast(@"API 地址已复制");
            }
        } else if (row == 8) {
            [self editLocalAPIIP];
        } else if (row == 9) {
            [self editForwardMaxMinutes];
        }
        return;
    }
    if (sec != TweakFixSectionURLs) {
        return;
    }
    BOOL isAdd = (row >= _urls.count);
    NSString *current = isAdd ? @"" : _urls[row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:isAdd ? @"添加拦截 URL" : @"修改拦截 URL"
                                                                  message:@"不含 * 时按前缀匹配；用 * 可泛匹配，例如 https://*.tweak.com 或 https://a.baidu.com/api=*"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = current;
        textField.keyboardType = UIKeyboardTypeURL;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length == 0) {
            return;
        }
        if (isAdd) {
            [_urls addObject:text];
        } else {
            NSString *oldPattern = _urls[row];
            BOOL wasDisabled = IsURLDisabled(oldPattern);
            _urls[row] = text;
            if (![oldPattern isEqualToString:text]) {
                SetURLDisabled(oldPattern, NO);
                if (wasDisabled) {
                    SetURLDisabled(text, YES);
                }
            }
        }
        [[NSUserDefaults standardUserDefaults] setObject:_urls forKey:kURLsKey];
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger row = [self ab_logicalRowForIndexPath:indexPath];
    NSInteger sec = _displaySection >= 0 ? _displaySection : (_displaySection < 0 ? row : indexPath.section);
    return sec == TweakFixSectionURLs && row < _urls.count;
}

// 左滑：禁用/启用 + 删除
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger row = [self ab_logicalRowForIndexPath:indexPath];
    NSInteger sec = _displaySection >= 0 ? _displaySection : (_displaySection < 0 ? row : indexPath.section);
    if (sec != TweakFixSectionURLs || row >= _urls.count) {
        return nil;
    }
    NSString *pattern = _urls[row];
    BOOL disabled = IsURLDisabled(pattern);

    UIContextualAction *toggle = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                        title:(disabled ? @"启用" : @"禁用")
                                                                      handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        SetURLDisabled(pattern, !disabled);
        TweakFixLog(@"[TweakFix] 规则“%@”%@", pattern, disabled ? @"已启用" : @"已禁用");
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
        completionHandler(YES);
    }];
    toggle.backgroundColor = disabled ? UIColor.systemGreenColor : UIColor.systemGrayColor;

    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                        title:@"删除"
                                                                      handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        SetURLDisabled(pattern, NO);
        if (row < _urls.count) {
            [_urls removeObjectAtIndex:row];
        }
        [[NSUserDefaults standardUserDefaults] setObject:_urls forKey:kURLsKey];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
        completionHandler(YES);
    }];

    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[remove, toggle]];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger row = [self ab_logicalRowForIndexPath:indexPath];
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        if (row < _urls.count) {
            SetURLDisabled(_urls[row], NO);
        }
        [_urls removeObjectAtIndex:row];
        [[NSUserDefaults standardUserDefaults] setObject:_urls forKey:kURLsKey];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

- (void)chooseOldCardPageClass {
    NSString *current = ConfiguredOldCardPageClass();
    NSArray<NSArray<NSString *> *> *options = @[
        @[ @"自动", @"自动（卡包首页 → 兼容页）" ],
        @[ @"WCMktCardHomeViewController", @"卡包首页 WCMktCardHome" ],
        @[ @"WCCardPackageViewController", @"兼容页 WCCardPackage" ],
    ];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"旧版页面实现"
                                                                   message:@"自动模式进的不是“优惠券/会员卡/交通卡/票证”首页时，换另一个试试"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSArray<NSString *> *option in options) {
        NSString *value = option[0];
        NSString *label = option[1];
        if ([value isEqualToString:current]) {
            label = [label stringByAppendingString:@"   ✓"];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
            if ([value isEqualToString:@"自动"]) {
                [defaults removeObjectForKey:kOldCardPageClassKey];
            } else {
                [defaults setObject:value forKey:kOldCardPageClassKey];
            }
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    NSIndexPath *anchorPath = [self ab_visibleIndexPathForLogicalRow:1] ?: [NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *anchor = [self.tableView cellForRowAtIndexPath:anchorPath];
    sheet.popoverPresentationController.sourceView = anchor ?: self.view;
    sheet.popoverPresentationController.sourceRect = anchor ? anchor.bounds : self.view.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)chooseResponseType {
    NSString *current = ConfiguredResponseType();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"响应格式"
                                                                   message:@"该格式同时作为 Content-Type 返回"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *key in ResponseTypeKeys()) {
        NSString *label = ResponseTypeLabel(key);
        if ([key isEqualToString:current]) {
            label = [label stringByAppendingString:@"   ✓"];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [[NSUserDefaults standardUserDefaults] setObject:key forKey:kResponseTypeKey];
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    NSIndexPath *anchorPath = [self ab_visibleIndexPathForLogicalRow:0] ?: [NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *anchor = [self.tableView cellForRowAtIndexPath:anchorPath];
    sheet.popoverPresentationController.sourceView = anchor ?: self.view;
    sheet.popoverPresentationController.sourceRect = anchor ? anchor.bounds : self.view.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)masterSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kSwitchKey];
}

- (void)browserURLSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kHideBrowserURLKey];
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        ScanNavBarsInView(window, sender.on);
    }
}

- (void)oldCardPageSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kOldCardPageKey];
    TweakFixLog(@"[TweakFix] 恢复旧版卡包：%@", sender.on ? @"开启" : @"关闭");
}

- (void)independentCardSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kIndependentCardKey];
    TweakFixLog(@"[TweakFix] 独立卡包：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockXiaoWeiSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockXiaoWeiKey];
    TweakFixLog(@"[TweakFix] 屏蔽小薇：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockWorksSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockWorksKey];
    TweakFixLog(@"[TweakFix] 屏蔽作品：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockShopSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockShopKey];
    TweakFixLog(@"[TweakFix] 屏蔽小店：%@", sender.on ? @"开启" : @"关闭");
}

- (void)payBalanceSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kShowPayBalanceKey];
    TweakFixLog(@"[TweakFix] 付款页显示余额：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockServiceArticleSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockServiceArticleKey];
    TweakFixLog(@"[TweakFix] 屏蔽服务号文章：%@", sender.on ? @"开启" : @"关闭");
}

- (void)markBrandReadSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kMarkBrandReadKey];
    TweakFixLog(@"[TweakFix] 长按公众号标题已读：%@", sender.on ? @"开启" : @"关闭");
}

- (void)markBrandReadTipSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kMarkBrandReadTipKey];
    TweakFixLog(@"[TweakFix] 已读完成提示：%@", sender.on ? @"开启" : @"关闭");
}

- (void)autoMarkBrandReadSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kAutoMarkBrandReadKey];
    TweakFixLog(@"[TweakFix] 进入页面自动已读：%@", sender.on ? @"开启" : @"关闭");
}

- (void)mainReadSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kMainReadKey];
    TweakFixLog(@"[TweakFix] 主页消息一键已读：%@", sender.on ? @"开启" : @"关闭");
}

- (void)autoReadMessagesSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kAutoReadMessagesKey];
    TweakFixLog(@"[TweakFix] 消息自动已读：%@", sender.on ? @"开启" : @"关闭");
}

- (void)editMarkBrandReadTipText {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义提示文本"
                                                                   message:@"一键已读完成后弹出的提示内容（留空恢复默认）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = MarkBrandReadTipText();
        textField.placeholder = @"已全部标记为已读";
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kMarkBrandReadTipTextKey];
        } else {
            [defaults removeObjectForKey:kMarkBrandReadTipTextKey];
        }
        TweakFixLog(@"[TweakFix] 自定义提示文本：%@", text.length > 0 ? text : @"（已清空）");
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editMainReadSpeed {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"上滑触发阈值"
        message:@"向上滑动的速度达到该值即触发已读（50~800，越小越灵敏，默认 120）"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [NSString stringWithFormat:@"%.0f", MainReadSpeedThreshold()];
        textField.placeholder = @"默认 120";
        textField.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        float v = [alert.textFields.firstObject.text floatValue];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (v >= 50 && v <= 800) {
            [defaults setFloat:v forKey:kMainReadSpeedKey];
        } else {
            [defaults removeObjectForKey:kMainReadSpeedKey];
        }
        TweakFixLog(@"[TweakFix] 上滑触发阈值：%.0f", MainReadSpeedThreshold());
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editAutoReadMessagesMinutes {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自动已读范围"
                                                                  message:@"单位分钟，范围 1~1440，默认 5"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [NSString stringWithFormat:@"%ld", (long)AutoReadMessagesMinutes()];
        textField.placeholder = @"默认 5";
        textField.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSInteger v = [alert.textFields.firstObject.text integerValue];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (v >= 1 && v <= 1440) {
            [defaults setInteger:v forKey:kAutoReadMessagesMinutesKey];
        } else {
            [defaults removeObjectForKey:kAutoReadMessagesMinutesKey];
        }
        TweakFixLog(@"[TweakFix] 自动已读范围：%ld 分钟", (long)AutoReadMessagesMinutes());
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)topLiquidSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kTopLiquidKey];
    TweakFixLog(@"[TweakFix] 顶部去液态：%@", sender.on ? @"开启" : @"关闭");
}

- (void)tabBarOffsetSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kTabBarOffsetKey];
    TweakFixLog(@"[TweakFix] 底栏下沉：%@", sender.on ? @"开启" : @"关闭");
}

- (void)wcGlassEnabledSwitchChanged:(UISwitch *)sender {
    if (!sender.on) WCTabBarGlassSetCapsuleEnabled(NO);
    WCTabBarGlassSetEnabled(sender.on);
    TweakFixLog(@"[TweakFix] 底栏玻璃：%@", sender.on ? @"开启" : @"关闭");
    [self.tableView reloadData];
}

- (void)wcGlassRimSwitchChanged:(UISwitch *)sender {
    if (!WCTabBarGlassEnabled()) {
        sender.on = NO;
        return;
    }
    WCTabBarGlassSetRimEnabled(sender.on);
    TweakFixLog(@"[TweakFix] 底栏边框高光：%@", sender.on ? @"开启" : @"关闭");
    [self.tableView reloadData];
}

- (void)wcGlassCapsuleSwitchChanged:(UISwitch *)sender {
    if (!WCTabBarGlassEnabled()) {
        sender.on = NO;
        return;
    }
    WCTabBarGlassSetCapsuleEnabled(sender.on);
    TweakFixLog(@"[TweakFix] 胶囊收纳：%@", sender.on ? @"开启" : @"关闭");
    [self.tableView reloadData];
}

- (void)wcCapsuleHapticSwitchChanged:(UISwitch *)sender {
    WCTabBarGlassSetCapsuleHapticEnabled(sender.on);
    TweakFixLog(@"[TweakFix] 点击 Tab 触感：%@", sender.on ? @"开启" : @"关闭");
    [self.tableView reloadData];
}

- (void)wcCapsuleParameterSliderChanged:(UISlider *)sender {
    NSArray *rows = @[@17, @18, @20, @21];
    NSArray *params = @[@0, @1, @2, @3];
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= 4) return;
    NSInteger logicalRow = [rows[idx] integerValue];
    NSInteger parameter = [params[idx] integerValue];

    WCTabBarGlassSetCapsuleParameterValue(parameter, sender.value);

    NSString *detail = nil;
    if (parameter == 0) {
        detail = [NSString stringWithFormat:@"%.0f pt（越小越灵敏）", sender.value];
    } else if (parameter == 1) {
        detail = [NSString stringWithFormat:@"%.0f ms", sender.value * 1000];
    } else if (parameter == 2) {
        detail = [NSString stringWithFormat:@"%.0f%%", sender.value * 100];
    } else {
        detail = sender.value <= 0 ? @"关闭" : [NSString stringWithFormat:@"%.0f 秒", sender.value];
    }

    NSIndexPath *path = [self ab_visibleIndexPathForLogicalRow:logicalRow];
    UITableViewCell *cell = path ? [self.tableView cellForRowAtIndexPath:path] : nil;
    if (cell) {
        cell.detailTextLabel.text = detail;
    } else {
        [self.tableView reloadData];
    }
}

- (void)wcGlassHideLargeTextSwitchChanged:(UISwitch *)sender {
    WCTabBarGlassSetHideLargeText(sender.on);
    TweakFixLog(@"[TweakFix] 隐藏底栏文字标签：%@", sender.on ? @"开启" : @"关闭");
}

- (void)wcGlassParameterSliderChanged:(UISlider *)sender {
    NSInteger parameter = sender.tag;
    WCTabBarGlassSetParameterValue(parameter, sender.value);
    NSIndexPath *path = [self ab_visibleIndexPathForLogicalRow:14 + parameter];
    UITableViewCell *cell = path ? [self.tableView cellForRowAtIndexPath:path] : nil;
    if (cell) {
        if (parameter == 0) {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f ms", sender.value * 1000];
        } else {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%%", sender.value * 100];
        }
    } else {
        [self.tableView reloadData];
    }
}

- (void)editTabBarOffset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"下沉距离"
                                                                   message:@"输入底栏下移的 pt 数（0~80）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.placeholder = [NSString stringWithFormat:@"当前 %ld", (long)TabBarOffsetValue()];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        float v = [alert.textFields.firstObject.text floatValue];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (v >= 0 && v <= 80) {
            [defaults setInteger:(NSInteger)lround(v) forKey:kTabBarOffsetValueKey];
            TweakFixLog(@"[TweakFix] 下沉距离：%ld pt", (long)TabBarOffsetValue());
        }
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)forceCallKitSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kForceCallKitKey];
    TweakFixLog(@"[TweakFix] 强制系统来电（CallKit）：%@", sender.on ? @"开启" : @"关闭");
}

- (void)ignoreCallKitReconfirmSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kIgnoreCallKitReconfirmKey];
    TweakFixLog(@"[TweakFix] 忽略二次确认：%@", sender.on ? @"开启" : @"关闭");
}

- (void)videoCallMirrorSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kVideoCallMirrorKey];
    TweakFixLog(@"[TweakFix] 通话镜像：%@", sender.on ? @"开启" : @"关闭");
}

- (void)callDNDSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kCallDNDEnabledKey];
    TweakFixLog(@"[DND] 勿扰模式：%@", sender.on ? @"开启" : @"关闭");
    [self.tableView reloadData];
}

- (void)chooseCallDNDRejectMode {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"自动拒接方式"
                                                                  message:@"用户占线/用户忙为尽力模式，底层仍使用系统 CallKit 拒接兜底"
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSString *> *titles = @[ @"直接拒接", @"用户占线（尽力）", @"用户忙（尽力）" ];
    for (NSInteger i = 0; i < titles.count; i++) {
        NSInteger mode = i;
        UIAlertActionStyle style = (mode == CallDNDRejectMode()) ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault;
        [sheet addAction:[UIAlertAction actionWithTitle:titles[i] style:style handler:^(UIAlertAction *action) {
            [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:kCallDNDRejectModeKey];
            TweakFixLog(@"[DND] 自动拒接方式：%@", titles[mode]);
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)editCallDNDAutoReply {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自动回复内容"
                                                                   message:@"拒接后尝试发给来电联系人；留空则使用默认文案"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [[NSUserDefaults standardUserDefaults] stringForKey:kCallDNDAutoReplyKey] ?: @"当前用户忙碌，暂无法接听，请稍后再拨。";
        textField.placeholder = @"输入自动回复文本";
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kCallDNDAutoReplyKey];
        } else {
            [defaults removeObjectForKey:kCallDNDAutoReplyKey];
        }
        TweakFixLog(@"[DND] 自动回复内容：%@", text.length > 0 ? text : @"（默认）");
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)blockPatSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockPatKey];
    TweakFixLog(@"[TweakFix] 全局屏蔽拍一拍：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockGroupUndoneSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockGroupUndoneKey];
    TweakFixLog(@"[TweakFix] 全局屏蔽群待办：%@", sender.on ? @"开启" : @"关闭");
}

- (void)spotlightContactsSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kSpotlightContactsKey];
    // 用户重新开启 Spotlight 时，无论自愈开关状态，都重建数据。
    [[TweakFixSpotlightIndexer sharedIndexer] applyEnabledState:sender.on rebuildIfNeeded:YES];
    TweakFixLog(@"[TweakFix] Spotlight 联系人索引：%@", sender.on ? @"开启" : @"关闭");
}

- (void)spotlightSelfHealSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kSpotlightSelfHealKey];
    TweakFixLog(@"[TweakFix] Spotlight 自愈重建：%@", sender.on ? @"开启" : @"关闭");
}

- (void)openUrlSchemeSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kOpenUrlSchemeKey];
    TweakFixLog(@"[TweakFix] 打开Url Scheme：%@", sender.on ? @"开启" : @"关闭");
}

- (void)blockRevokeSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kBlockRevokeKey];
    TweakFixLog(@"[Revoke] 拦截撤回：%@", sender.on ? @"开启" : @"关闭");
}

- (void)editBlockRevokeTip {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义撤回提示"
                                                                   message:@"留空时使用微信默认提示"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = BlockRevokeTipText() ?: @"";
        textField.placeholder = @"例如：xxx撤回了一条消息";
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kBlockRevokeTipKey];
        } else {
            [defaults removeObjectForKey:kBlockRevokeTipKey];
        }
        TweakFixLog(@"[Revoke] 自定义撤回提示：%@", text.length > 0 ? text : @"（已清空）");
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)logSwitchChanged:(UISwitch *)sender {
    if (sender.on) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kLogEnabledKey];
        TweakFixLog(@"[TweakFix] 日志记录已开启，文件：%@", TweakFixLogFilePath());
    } else {
        TweakFixLog(@"[TweakFix] 日志记录已关闭");
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kLogEnabledKey];
        NSString *logPath = TweakFixLogFilePath();
        if ([[NSFileManager defaultManager] fileExistsAtPath:logPath]) {
            [@"" writeToFile:logPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
}

- (void)callKitHideNameSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kCallKitHideNameKey];
    TweakFixLog(@"[TweakFix] 隐藏来电名称：%@", sender.on ? @"开启" : @"关闭");
}

- (void)callKitHideIconSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kCallKitHideIconKey];
    TweakFixLog(@"[TweakFix] 隐藏来电图标：%@", sender.on ? @"开启" : @"关闭");
}

- (void)editCallKitCustomName {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义来电名称"
                                                                   message:@"显示在锁屏来电界面上（留空表示不修改，用“隐藏来电名称”可整行隐藏）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [[NSUserDefaults standardUserDefaults] stringForKey:kCallKitCustomNameKey];
        textField.placeholder = @"例如：语音通话";
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kCallKitCustomNameKey];
        } else {
            [defaults removeObjectForKey:kCallKitCustomNameKey];
        }
        TweakFixLog(@"[TweakFix] 自定义来电名称：%@", text.length > 0 ? text : @"（已清空）");
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 消息转发设置

- (void)forwardSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kForwardEnabledKey];
    TweakFixLog(@"[Forward] 消息转发：%@", sender.on ? @"开启" : @"关闭");
}

- (void)forwardPrivateSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kForwardPrivateKey];
    TweakFixLog(@"[Forward] 私聊转发：%@", sender.on ? @"开启" : @"关闭");
}

- (void)keepAliveSwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kKeepAliveKey];
    TweakFixLog(@"[KeepAlive] 微信后台常驻：%@", sender.on ? @"开启" : @"关闭");
    extern void TweakFixKeepAliveTick(void);
    extern void TweakFixKeepAliveAudioStart(void);
    extern void TweakFixKeepAliveDisable(void);
    if (sender.on) {
        TweakFixKeepAliveTick();
        TweakFixKeepAliveAudioStart();
    } else {
        TweakFixKeepAliveDisable();
    }
}

- (void)editForwardMaxMinutes {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"消息时间限制"
                                                                   message:@"只转发该分钟数以内的消息，更早的丢弃；填 0 表示不限制"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [NSString stringWithFormat:@"%ld", (long)ForwardMaxMinutes()];
        textField.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSInteger minutes = text.integerValue;
        if (minutes < 0) minutes = 0;
        [[NSUserDefaults standardUserDefaults] setInteger:minutes forKey:kForwardMaxMinutesKey];
        TweakFixLog(@"[Forward] 时间限制：%ld 分钟", (long)minutes);
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)localAPISwitchChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kLocalAPIEnabledKey];
    TweakFixHTTPRestartServerIfNeeded();
    [self.tableView reloadData];
    TweakFixShowToast(sender.on ? @"本地 API 已启动" : @"本地 API 已关闭");
}

- (void)editForwardWebhook {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Webhook 地址"
                                                                   message:@"收到的消息会以 JSON POST 到这里，例如 http://192.168.1.10:8080/wechat"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = ForwardWebhook();
        textField.placeholder = @"https://example.com/webhook";
        textField.keyboardType = UIKeyboardTypeURL;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kForwardWebhookKey];
        } else {
            [defaults removeObjectForKey:kForwardWebhookKey];
        }
        TweakFixLog(@"[Forward] Webhook：%@", text.length > 0 ? text : @"（已清空）");
        [self.tableView reloadData];
        if (text.length > 0 && ![text hasPrefix:@"http://"] && ![text hasPrefix:@"https://"]) {
            TweakFixShowToast(@"Webhook 需以 http:// 或 https:// 开头");
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editLocalAPIPort {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"API 端口"
                                                                   message:@"1024~65535，修改后立即重启本地服务"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [NSString stringWithFormat:@"%ld", (long)LocalAPIPort()];
        textField.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSInteger port = [alert.textFields.firstObject.text integerValue];
        if (port < 1024 || port > 65535) {
            TweakFixShowToast(@"端口需在 1024~65535 之间");
            return;
        }
        [[NSUserDefaults standardUserDefaults] setInteger:port forKey:kLocalAPIPortKey];
        TweakFixHTTPRestartServerIfNeeded();
        [self.tableView reloadData];
        TweakFixShowToast([NSString stringWithFormat:@"端口已改为 %ld", (long)port]);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editLocalAPIToken {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"API 密钥"
                                                                   message:@"可选。设置后请求需带 X-Auth-Token 头或 ?token=；留空表示不校验（同一局域网内均可调用）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = LocalAPIToken();
        textField.placeholder = @"留空表示不校验";
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kLocalAPITokenKey];
        } else {
            [defaults removeObjectForKey:kLocalAPITokenKey];
        }
        [self.tableView reloadData];
        TweakFixShowToast(text.length > 0 ? @"已设置 API 密钥" : @"已关闭密钥校验");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editLocalAPIIP {
    NSString *detected = TweakFixDetectWiFiIPAddress();
    NSString *message = detected.length > 0
        ? [NSString stringWithFormat:@"留空=自动使用 Wi-Fi 地址（当前 %@）", detected]
        : @"留空=自动探测；当前未检测到 Wi-Fi，可手动填写手机在 Wi-Fi 中的 IP";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"本机 IP"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = LocalAPIIPManual();
        textField.placeholder = detected.length > 0 ? detected : @"例如 192.168.1.8";
        textField.keyboardType = UIKeyboardTypeDecimalPad;
        textField.textAlignment = NSTextAlignmentCenter;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (text.length > 0) {
            [defaults setObject:text forKey:kLocalAPIIPKey];
        } else {
            [defaults removeObjectForKey:kLocalAPIIPKey];
        }
        [self.tableView reloadData];
        TweakFixShowToast(text.length > 0 ? [NSString stringWithFormat:@"已使用 %@", text] : @"已恢复自动探测");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
// 数据源：微信“零钱”余额（单位：分）由 WCPayLogicMgr -getLocalBalanceInfo 返回的
// WCPayBalanceInfo.m_uiAvailableBalance 提供。微信在“切换付款方式”弹层里已对
// 零钱 / 经营账户 / 零钱通 展示余额，这里在付款码页主界面当前付款方式文字右侧直接补一行“剩余 X 元”。

// ============ 付款页面（收付款码页）显示真实余额 ============
// 微信服务 / 余额类接口（仅本功能使用）
@interface MMServiceCenter : NSObject
+ (instancetype)defaultCenter;
- (id)getService:(Class)cls;
@end

@interface WCPayLogicMgr : NSObject
- (id)getLocalBalanceInfo;
@end

@interface WCPayBalanceInfo : NSObject
- (unsigned long long)m_uiAvailableBalance;
@end

// 取零钱可用余额（单位：分）
static uint64_t TweakFixZeroBalanceFen(void) {
    Class centerClass = NSClassFromString(@"MMServiceCenter");
    Class mgrClass = NSClassFromString(@"WCPayLogicMgr");
    if (!centerClass || !mgrClass) return 0;
    id center = [centerClass defaultCenter];
    if (!center) return 0;
    id mgr = [center getService:mgrClass];
    if (!mgr) return 0;
    id bal = [mgr getLocalBalanceInfo];
    if (!bal) return 0;
    return (uint64_t)[bal m_uiAvailableBalance];
}

// 递归查找指定文本的 UILabel（在付款码页视图树里找“零钱”付款方式）
static UILabel *TweakFixFindLabelWithText(UIView *view, NSString *text) {
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        if (label.text && [label.text isEqualToString:text]) {
            return label;
        }
    }
    for (UIView *sub in view.subviews) {
        UILabel *found = TweakFixFindLabelWithText(sub, text);
        if (found) return found;
    }
    return nil;
}

// 在付款方式 label 右侧注入“剩余 X 元”
static void TweakFixInjectPayBalance(id vc) {
    UIView *root = [vc view];
    if (!root) return;
    // 每个付款页实例只注入一次
    static char kKey;
    if (objc_getAssociatedObject(vc, &kKey) != nil) return;

    UILabel *target = TweakFixFindLabelWithText(root, @"零钱");
    if (!target) return;
    UIView *superView = target.superview;
    if (!superView) return;

    uint64_t fen = TweakFixZeroBalanceFen();
    NSString *text = [NSString stringWithFormat:@"剩余 %.2f 元", fen / 100.0];

    CGRect tf = target.frame;
    CGFloat baseFont = target.font ? target.font.pointSize : 13.0;
    UILabel *bal = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMaxX(tf) + 6, tf.origin.y, 160, tf.size.height)];
    bal.text = text;
    bal.font = [UIFont systemFontOfSize:baseFont];
    bal.textColor = [UIColor colorWithRed:0.55 green:0.55 blue:0.55 alpha:1.0];
    [superView addSubview:bal];
    objc_setAssociatedObject(vc, &kKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// hook 收付款码页 viewDidAppear:，布局完成后注入余额
static void (*orig_PayOfflineViewDidAppear)(id, SEL, BOOL);
static void TweakFixPayOfflineViewDidAppear(id self, SEL _cmd, BOOL animated) {
    orig_PayOfflineViewDidAppear(self, _cmd, animated);
    if (!ShowPayBalanceEnabled()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        TweakFixInjectPayBalance(self);
    });
}

// ============ 屏蔽服务号收纳页的下方文章 ============
// 目标页（老原生版）：BrandFansMsgSessionViewController。该页上方是通知，下方是文章列表。
// 注意：新版订阅号消息流是 Flutter（BSTimelineFlutterViewController），UIKit 屏蔽对其无效；
// 曾尝试拦截 FlutterMethodChannel/SafeMethodChannel 数据通道（探针），实测会崩溃，已废弃，
// 不再 hook。保留下方老原生版屏蔽，仅在微信回退原生版时生效。

// 老原生服务号收纳页的屏蔽（保留，若微信回退原生版仍生效）
static id (*orig_FansVcCellForRow)(id, SEL, id, id);
static id TweakFixFansVcCellForRow(id self, SEL _cmd, id tableView, id indexPath) {
    UITableViewCell *cell = orig_FansVcCellForRow(self, _cmd, tableView, indexPath);
    if (!BlockServiceArticleEnabled()) return cell;
    Class articleClass = NSClassFromString(@"BrandFansMsgSessionCell");
    if (!articleClass) return cell;
    if (![cell isKindOfClass:articleClass]) return cell;
    // 文章 cell → 空白 cell（隐藏内容，行高由微信保留）
    static NSString *const rid = @"TweakFixEmptyServiceCell";
    UITableViewCell *empty = [(UITableView *)tableView dequeueReusableCellWithIdentifier:rid];
    if (!empty) {
        empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
        empty.backgroundColor = [UIColor clearColor];
        empty.contentView.backgroundColor = [UIColor clearColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return empty;
}

// ============ 长按公众号列表页标题，一键把所有公众号未读标记为已读 ============
// 目标页：BrandSessionViewController（“公众号”列表页，每个条目一个公众号 + 未读角标）。
// 机制：BrandSessionMgr / BrandNewSessionMgr 拿全部公众号 username，
//       批量 clearReadCountForBrandSet: 清除未读，触发 onBrandSessionsChanged 刷新列表，
//       完成后按开关弹提示 + 震动。
// 手势 action 用动态添加的方法（class_addMethod），避开编译期无微信类 interface 的问题。

// 轻量 toast 提示（黑底圆角胶囊，自动淡出）
static void TweakFixShowToast(NSString *text) {
    @try {
        UIWindow *window = [UIApplication sharedApplication].windows.firstObject;
        if (!window) return;
        UIFont *font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        NSDictionary *attr = @{NSFontAttributeName: font};
        CGFloat maxW = window.bounds.size.width - 80;
        CGSize size = [text boundingRectWithSize:CGSizeMake(maxW, 120)
                                         options:NSStringDrawingUsesLineFragmentOrigin
                                      attributes:attr context:nil].size;
        CGFloat padH = 28, padV = 14;
        CGFloat tw = ceil(size.width) + padH;
        CGFloat th = ceil(size.height) + padV;
        UIView *toast = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tw, th)];
        toast.center = CGPointMake(window.bounds.size.width / 2.0, window.bounds.size.height * 0.72);
        toast.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.88];
        toast.layer.cornerRadius = th / 2.0;
        toast.clipsToBounds = YES;
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(padH / 2.0, padV / 2.0, ceil(size.width), ceil(size.height))];
        label.text = text;
        label.font = font;
        label.textColor = [UIColor whiteColor];
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        [toast addSubview:label];
        toast.alpha = 0;
        [window addSubview:toast];
        [UIView animateWithDuration:0.25 animations:^{
            toast.alpha = 1.0;
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{
                toast.alpha = 0;
            } completion:^(BOOL finished) {
                [toast removeFromSuperview];
            }];
        });
    } @catch (NSException *e) {}
}

// 一键已读核心逻辑（长按 / 进入页面自动已读共用）
static void TweakFixMarkAllBrandReadDo(id vc) {
    @try {
        Class centerClass = NSClassFromString(@"MMServiceCenter");
        if (!centerClass) {
            TweakFixLog(@"[TweakFix] 一键已读：未找到服务类");
            return;
        }
        id center = [centerClass defaultCenter];
        if (!center) {
            TweakFixLog(@"[TweakFix] 一键已读：MMServiceCenter 为空");
            return;
        }
        // 收集所有公众号 username —— 这是能否真正清零的关键。
        // 旧实现只依赖 BrandSessionMgr.getAllUserNamesOnSessionStorgae（微信源码错拼的方法名），
        // 这版微信若该方法名不匹配/返回空，一个用户都拿不到 → 清理只刷了 UI、DB 未清，
        // 新文章进来微信从 DB 读到历史累计未读，就显示成几十上百条。
        // 公众号会话 username 以 "gh_" 开头，直接用主会话层遍历筛选，最稳。
        NSMutableArray *usersAll = [NSMutableArray array];
        @try {
            id sessionMgr0 = [center getService:NSClassFromString(@"MMNewSessionMgr")];
            if (sessionMgr0 && [sessionMgr0 respondsToSelector:@selector(GetSessionCount)]) {
                unsigned cnt = ((unsigned(*)(id, SEL))objc_msgSend)(sessionMgr0, @selector(GetSessionCount));
                for (unsigned i = 0; i < cnt; i++) {
                    id uname = nil;
                    if ([sessionMgr0 respondsToSelector:@selector(GetSessionUserNameAtIndex:)]) {
                        uname = ((id(*)(id, SEL, unsigned))objc_msgSend)(sessionMgr0, @selector(GetSessionUserNameAtIndex:), i);
                    }
                    if ([uname isKindOfClass:[NSString class]] && [uname hasPrefix:@"gh_"]) {
                        [usersAll addObject:uname];
                    }
                }
            }
        } @catch (NSException *e) {
            TweakFixLog(@"[TweakFix] 公众号枚举失败：%@", e.reason);
        }
        // 兜底：品牌 mgr 的名称枚举补漏
        for (NSString *mgName in @[@"BrandSessionMgr", @"BrandNewSessionMgr"]) {
            id mgr = [center getService:NSClassFromString(mgName)];
            if (!mgr || ![mgr respondsToSelector:@selector(getAllUserNamesOnSessionStorgae)]) continue;
            @try {
                NSArray *u = [mgr performSelector:@selector(getAllUserNamesOnSessionStorgae)];
                if ([u isKindOfClass:[NSArray class]]) {
                    for (id x in u) {
                        if ([x isKindOfClass:[NSString class]] && ![usersAll containsObject:x]) {
                            [usersAll addObject:x];
                        }
                    }
                }
            } @catch (NSException *e) {}
        }
        // 关键：对每个公众号 username 从主会话层「写库」清零（主页一键已读就用这套，持久生效）
        @try {
            id sessionMgr = [center getService:NSClassFromString(@"MMNewSessionMgr")];
            if (sessionMgr && [sessionMgr respondsToSelector:@selector(ChangeSessionUnReadCount:to:)]) {
                for (id u in usersAll) {
                    if (![u isKindOfClass:[NSString class]]) continue;
                    ((void(*)(id, SEL, id, unsigned))objc_msgSend)(sessionMgr, @selector(ChangeSessionUnReadCount:to:), u, 0);
                }
            }
            if (sessionMgr && [sessionMgr respondsToSelector:@selector(recountUnReadCountAndFireExtension)]) {
                ((void(*)(id, SEL))objc_msgSend)(sessionMgr, @selector(recountUnReadCountAndFireExtension));
            }
        } @catch (NSException *e) {
            TweakFixLog(@"[TweakFix] 公众号已读写库失败：%@", e.reason);
        }
        // 补充：品牌 mgr 清品牌内存计数
        for (NSString *mgName in @[@"BrandSessionMgr", @"BrandNewSessionMgr"]) {
            id mgr = [center getService:NSClassFromString(mgName)];
            if (!mgr) continue;
            SEL clearSetSel = @selector(clearReadCountForBrandSet:);
            SEL clearSel = @selector(clearReadCountForBrand:);
            if ([mgr respondsToSelector:clearSetSel]) {
                @try { [mgr performSelector:clearSetSel withObject:usersAll]; } @catch (NSException *e) {}
            } else if ([mgr respondsToSelector:clearSel]) {
                for (id u in usersAll) {
                    if (![u isKindOfClass:[NSString class]]) continue;
                    @try { [mgr performSelector:clearSel withObject:u]; } @catch (NSException *e) {}
                }
            }
        }
        // 刷新当前列表，让角标消失：触发微信自己的刷新回调 + reloadData
        @try {
            SEL changedSel = @selector(onBrandSessionsChanged);
            if ([(id)vc respondsToSelector:changedSel]) {
                [(id)vc performSelector:changedSel];
            }
        } @catch (NSException *e) {}
        id table = [(id)vc valueForKey:@"m_tableView"];
        if (table && [table respondsToSelector:@selector(reloadData)]) {
            [table reloadData];
        }
        NSUInteger total = usersAll ? usersAll.count : 0;
        TweakFixLog(@"[TweakFix] 一键已读：共 %lu 个公众号，处理完毕", (unsigned long)total);
        // 完成提示 + 短暂震动
        if (MarkBrandReadTipEnabled()) {
            TweakFixShowToast(MarkBrandReadTipText());
            TweakFixDoVibrate();
        }
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 一键已读异常：%@", e.reason);
    }
}

// 长按手势 action（动态方法），位置过滤后执行核心逻辑
static void TweakFixMarkAllBrandReadIMP(id self, SEL _cmd, UILongPressGestureRecognizer *g) {
    if (g.state != UIGestureRecognizerStateBegan) return;
    // 位置过滤放宽：只排除导航栏最左/最右的按钮区，标题区（中央大范围）都可触发
    UINavigationBar *bar = (id)[(id)self navigationController].navigationBar;
    if (bar) {
        CGPoint p = [g locationInView:bar];
        CGFloat w = bar.bounds.size.width;
        if (w > 0 && (p.x < w * 0.12 || p.x > w * 0.88)) return;
    }
    TweakFixMarkAllBrandReadDo(self);
}

// 双击标题 action（动态方法），双击成功（Recognized）后执行核心逻辑
static void TweakFixMarkAllBrandReadDblIMP(id self, SEL _cmd, UITapGestureRecognizer *g) {
    if (g.state != UIGestureRecognizerStateRecognized) return;
    UINavigationBar *bar = (id)[(id)self navigationController].navigationBar;
    if (bar) {
        CGPoint p = [g locationInView:bar];
        CGFloat w = bar.bounds.size.width;
        if (w > 0 && (p.x < w * 0.12 || p.x > w * 0.88)) return;
    }
    TweakFixMarkAllBrandReadDo(self);
}

// 给公众号列表页挂手势（统一挂到 navigationBar）：长按 + 双击，关联对象去重
static char kBrandLPKey;
static void TweakFixInstallBrandLongPress(id vc) {
    if (objc_getAssociatedObject(vc, &kBrandLPKey)) return;
    UINavigationBar *bar = [(id)vc navigationController].navigationBar;
    if (!bar) return;
    Class cls = object_getClass(vc);
    // 长按
    SEL actSel = @selector(TweakFixMarkAllBrandRead:);
    if (cls && !class_getInstanceMethod(cls, actSel)) {
        class_addMethod(cls, actSel, (IMP)TweakFixMarkAllBrandReadIMP, "v@:@");
    }
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:vc action:actSel];
    lp.minimumPressDuration = 0.5;
    [bar addGestureRecognizer:lp];
    // 双击
    SEL dblSel = @selector(TweakFixMarkAllBrandReadDouble:);
    if (cls && !class_getInstanceMethod(cls, dblSel)) {
        class_addMethod(cls, dblSel, (IMP)TweakFixMarkAllBrandReadDblIMP, "v@:@");
    }
    UITapGestureRecognizer *dbl = [[UITapGestureRecognizer alloc] initWithTarget:vc action:dblSel];
    dbl.numberOfTapsRequired = 2;
    [bar addGestureRecognizer:dbl];
    objc_setAssociatedObject(vc, &kBrandLPKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    TweakFixLog(@"[TweakFix] 公众号列表页已挂 长按/双击 已读手势到 navigationBar");
}

// hook 公众号列表页 viewDidLoad / viewDidAppear：挂长按手势 + 进入自动已读（2 小时内重复进入不再自动已读）
static void (*orig_BrandSessionViewDidLoad)(id, SEL);
static void TweakFixBrandSessionViewDidLoad(id self, SEL _cmd) {
    orig_BrandSessionViewDidLoad(self, _cmd);
    if (!MarkBrandReadEnabled()) return;
    @try {
        TweakFixInstallBrandLongPress(self);
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 长按手势挂载失败(viewDidLoad)：%@", e.reason);
    }
}

static void (*orig_BrandSessionViewDidAppear)(id, SEL, BOOL);
static void TweakFixBrandSessionViewDidAppear(id self, SEL _cmd, BOOL animated) {
    orig_BrandSessionViewDidAppear(self, _cmd, animated);
    @try {
        if (AutoMarkBrandReadEnabled()) {
            NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
            NSTimeInterval last = [[NSUserDefaults standardUserDefaults] doubleForKey:kAutoMarkBrandReadLastKey];
            if (last <= 0 || now - last >= 7200) {
                // 首次进入，或距上次自动已读已满 2 小时 → 自动一键已读并记录时间
                [[NSUserDefaults standardUserDefaults] setDouble:now forKey:kAutoMarkBrandReadLastKey];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    TweakFixMarkAllBrandReadDo(self);
                });
            }
            // 2 小时内重复进入：不再自动已读（双击/长按手动已读不受此限制）
        }
        if (MarkBrandReadEnabled()) {
            TweakFixInstallBrandLongPress(self);
        }
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 公众号页 viewDidAppear 处理失败：%@", e.reason);
    }
}

// ============ 主页消息一键已读（消息列表页底部“微信”tab 向上拖动）===========
// 目标页：NewMainFrameViewController（主消息列表）。机制：MMNewSessionMgr 遍历全部会话
// 把 unreadCount 清零 → recountUnReadCountAndFireExtension 重算总未读并触发 UI 刷新 →
// MainSessionMgr.updateMainSessionListNotify: 刷新列表。底部 tab 上加向上拖手势，
// 拖动时红色气泡跟随“拉扯”，松手向上快拖 → 气泡破碎消失 + 执行一键已读。

// 一键已读核心：清空所有主会话未读
// 前向声明：遍历消息行未读气泡并爆炸（定义在本文件后方）
static void TweakFixBreakRowBubblesInView(UIView *view, UIWindow *win);
static void TweakFixMarkMainUnreadDoWithOptions(id vc, BOOL quiet);

static void TweakFixMarkMainUnreadDo(id vc) {
    TweakFixMarkMainUnreadDoWithOptions(vc, NO);
}

static void TweakFixMarkMainUnreadDoWithOptions(id vc, BOOL quiet) {
    @try {
        Class centerClass = NSClassFromString(@"MMServiceCenter");
        if (!centerClass) {
            TweakFixLog(@"[TweakFix] 主页一键已读：未找到服务类");
            return;
        }
        id center = [centerClass defaultCenter];
        if (!center) return;
        id mgr = [center getService:NSClassFromString(@"MMNewSessionMgr")];
        if (!mgr) {
            TweakFixLog(@"[TweakFix] 主页一键已读：MMNewSessionMgr 为空");
            return;
        }
        NSInteger total = 0;
        // 用已加载的会话数组遍历（mainSessionEnumerator 可能是空枚举器）
        if ([mgr respondsToSelector:@selector(GetSessionCount)]) {
            unsigned count = ((unsigned(*)(id, SEL))objc_msgSend)(mgr, @selector(GetSessionCount));
            for (unsigned i = 0; i < count; i++) {
                id session = nil;
                if ([mgr respondsToSelector:@selector(GetSessionAtIndex:)]) {
                    session = ((id(*)(id, SEL, unsigned))objc_msgSend)(mgr, @selector(GetSessionAtIndex:), i);
                }
                // 内存置 0
                if (session && [session respondsToSelector:@selector(setUnreadCount:)]) {
                    ((void(*)(id, SEL, unsigned))objc_msgSend)(session, @selector(setUnreadCount:), 0);
                }
                // 用 username 走正规清零（含 DB + 通知）
                id uname = nil;
                if ([mgr respondsToSelector:@selector(GetSessionUserNameAtIndex:)]) {
                    uname = ((id(*)(id, SEL, unsigned))objc_msgSend)(mgr, @selector(GetSessionUserNameAtIndex:), i);
                }
                if (uname && [uname isKindOfClass:[NSString class]] && [mgr respondsToSelector:@selector(ChangeSessionUnReadCount:to:)]) {
                    ((void(*)(id, SEL, id, unsigned))objc_msgSend)(mgr, @selector(ChangeSessionUnReadCount:to:), uname, 0);
                }
                total++;
            }
        }
        // 重算总未读 + 触发未读变化广播（更新底部气泡 / 顶部标题数字 / 列表条目）
        // 同步：先让消息行上各会话的红色未读气泡爆炸消失（赶在刷新移除前）
        // 从整个 window 扫描所有表格，覆盖消息列表（可能位于子控制器视图树中）
        UIWindow *win = [(id)vc view].window ?: [UIApplication sharedApplication].windows.firstObject;
        if (!quiet && win) {
            TweakFixBreakRowBubblesInView(win, win);
        }
        if ([mgr respondsToSelector:@selector(recountUnReadCountAndFireExtension)]) {
            ((void(*)(id, SEL))objc_msgSend)(mgr, @selector(recountUnReadCountAndFireExtension));
        }
        id mainMgr = [center getService:NSClassFromString(@"MainSessionMgr")];
        if (mainMgr && [mainMgr respondsToSelector:@selector(updateMainSessionListNotify:)]) {
            ((void(*)(id, SEL, BOOL))objc_msgSend)(mainMgr, @selector(updateMainSessionListNotify:), YES);
        }
        @try {
            id table = [(id)vc valueForKey:@"m_tableView"];
            if (table && [table respondsToSelector:@selector(reloadData)]) {
                [table reloadData];
            }
        } @catch (NSException *e) {}
        TweakFixLog(@"[TweakFix] 主页一键已读：处理 %ld 个会话", (long)total);
        // 完成轻微震动（受“已读完成提示”开关控制）
        if (!quiet && MarkBrandReadTipEnabled()) {
            TweakFixDoVibrate();
        }
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 主页一键已读异常：%@", e.reason);
    }
}

// 找底部 tab 栏（微信自定义 MMTabBar 或系统 UITabBar）
static UIView *TweakFixFindMainTabBar(id vc) {
    id tabVC = [(id)vc tabBarController];
    UIView *tb = tabVC ? [tabVC tabBar] : nil;
    if (tb) return tb;
    UIView *scan = [(id)vc view];
    while (scan.superview) {
        scan = scan.superview;
        if ([scan isKindOfClass:NSClassFromString(@"MMTabBar")]) return scan;
        if ([scan isKindOfClass:[UITabBar class]]) return scan;
    }
    return nil;
}

// “微信”tab 判定区域：tab 栏左 1/4 全高（微信是第一个 tab，固定在此范围）
static CGRect TweakFixFindWeChatTabRect(UIView *tabbar) {
    return CGRectMake(0, 0, tabbar.bounds.size.width / 4.0, tabbar.bounds.size.height);
}

// 判断是否为红色
static BOOL TweakFixIsRedColor(UIColor *c) {
    if (!c) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        return (r > 0.7 && g < 0.45 && b < 0.45);
    }
    return NO;
}

// 递归找微信“微信”tab 上的红色气泡（红底带数字的 UILabel）位置，换算到 window 坐标
static CGPoint TweakFixFindWeChatBubbleCenter(id vc, UIView *tabbar, UIWindow *win) {
    __block UIView *found = nil;
    __block void (^scan)(UIView *) = nil;
    scan = ^(UIView *v) {
        if (found) return;
        for (UIView *sv in v.subviews) {
            if (found) return;
            if ([sv isKindOfClass:[UILabel class]]) {
                UILabel *l = (UILabel *)sv;
                if (l.text.length > 0 && TweakFixIsRedColor(l.backgroundColor)) {
                    found = sv;
                    return;
                }
            }
            scan(sv);
        }
    };
    scan(tabbar);
    if (found) {
        return [found convertPoint:CGPointMake(found.bounds.size.width / 2.0, found.bounds.size.height / 2.0) toView:win];
    }
    // 兜底估算：微信 tab 在 tabbar 左 1/4，气泡在其图标右上
    CGRect tb = tabbar.bounds;
    return [tabbar convertPoint:CGPointMake(tb.size.width * 0.125 + 16, 12) toView:win];
}

// 红色气泡（白色未读数字）
static UIView *TweakFixMakeMainBubble(NSInteger count, CGPoint center, UIWindow *win) {
    CGFloat d = 24.0;
    UIView *b = [[UIView alloc] initWithFrame:CGRectMake(0, 0, d, d)];
    b.center = center;
    b.backgroundColor = [UIColor colorWithRed:0.94 green:0.21 blue:0.17 alpha:1.0];
    b.layer.cornerRadius = d / 2.0;
    b.clipsToBounds = YES;
    UILabel *l = [[UILabel alloc] initWithFrame:b.bounds];
    l.text = count > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)count];
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    l.textColor = [UIColor whiteColor];
    l.textAlignment = NSTextAlignmentCenter;
    [b addSubview:l];
    [win addSubview:b];
    return b;
}

// 气泡破碎消失：从气泡中心拆成多个小红点四散 + 淡出 + 缩小
static void TweakFixBreakMainBubble(UIView *bubble, UIWindow *win) {
    CGPoint c = bubble.center;
    UIColor *col = bubble.backgroundColor;
    [bubble removeFromSuperview];
    for (int i = 0; i < 10; i++) {
        UIView *f = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 5, 5)];
        f.backgroundColor = col;
        f.layer.cornerRadius = 2.5;
        f.center = c;
        [win addSubview:f];
        double ang = (double)(i % 10) / 10.0 * 2.0 * M_PI + ((double)rand() / RAND_MAX) * 0.6;
        double dist = 26 + ((double)rand() / RAND_MAX) * 48;
        CGPoint end = CGPointMake(c.x + cos(ang) * dist, c.y + sin(ang) * dist);
        [UIView animateWithDuration:0.5 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            f.center = end;
            f.alpha = 0;
            f.transform = CGAffineTransformMakeScale(0.2, 0.2);
        } completion:^(BOOL done) {
            [f removeFromSuperview];
        }];
    }
}

// 在一个 cell 里找红色未读气泡：优先红底 UILabel，也兼容“红底小容器 + 内部数字”的结构
static UIView *TweakFixFindRowBubbleInCell(UIView *cell) {
    __block UIView *bub = nil;
    __block void (^find)(UIView *) = nil;
    find = ^(UIView *v) {
        if (bub) return;
        for (UIView *sv in v.subviews) {
            if (bub) return;
            if (TweakFixIsRedColor(sv.backgroundColor) && sv.frame.size.width < 30 && sv.frame.size.height < 30) {
                NSString *txt = nil;
                if ([sv isKindOfClass:[UILabel class]]) {
                    txt = [(UILabel *)sv text];
                } else {
                    for (UIView *c in sv.subviews) {
                        if ([c isKindOfClass:[UILabel class]]) { txt = [(UILabel *)c text]; break; }
                    }
                }
                if (txt.length > 0) { bub = sv; return; }
            }
            find(sv);
        }
    };
    find(cell);
    return bub;
}

// 递归遍历视图树：找出所有 UITableView 可见 cell 上的红色未读气泡，逐个爆炸消失
static void TweakFixBreakRowBubblesInView(UIView *view, UIWindow *win) {
    if (!view) return;
    if ([view isKindOfClass:[UITableView class]]) {
        UITableView *tv = (UITableView *)view;
        for (UITableViewCell *c in [tv visibleCells]) {
            UIView *bub = TweakFixFindRowBubbleInCell(c);
            if (bub) TweakFixBreakMainBubble(bub, win);
        }
        return;
    }
    for (UIView *sv in view.subviews) TweakFixBreakRowBubblesInView(sv, win);
}

// pan 手势 action（动态方法）：气泡从 tab 原气泡处跟随手指并稍放大，松手向上快拖 → 破碎 + 一键已读
static void TweakFixMainTabPanIMP(id self, SEL _cmd, UIPanGestureRecognizer *p) {
    static UIView *sBubble = nil;
    static UIWindow *sWin = nil;
    switch (p.state) {
        case UIGestureRecognizerStateBegan: {
            sWin = [(id)self view].window ?: [UIApplication sharedApplication].windows.firstObject;
            if (!sWin) return;
            // 只在“微信”tab 按钮区域生效，其余 tab（通讯录/发现/我）不响应
            UIView *tabbar = TweakFixFindMainTabBar(self);
            if (tabbar) {
                CGPoint loc = [p locationInView:tabbar];
                if (!CGRectContainsPoint(TweakFixFindWeChatTabRect(tabbar), loc)) {
                    sBubble = nil;
                    return;
                }
            }
            NSInteger total = 0;
            Class centerClass = NSClassFromString(@"MMServiceCenter");
            if (centerClass) {
                id center = [centerClass defaultCenter];
                id mgr = center ? [center getService:NSClassFromString(@"MMNewSessionMgr")] : nil;
                if (mgr && [mgr respondsToSelector:@selector(GetTotalUnreadCount)]) {
                    total = ((NSInteger(*)(id, SEL))objc_msgSend)(mgr, @selector(GetTotalUnreadCount));
                }
            }
            // 气泡从微信 tab 上原有气泡位置开始（不是手指位置），像被“拉扯”起来
            CGPoint start = CGPointMake(sWin.bounds.size.width * 0.5, sWin.bounds.size.height * 0.9);
            if (tabbar) start = TweakFixFindWeChatBubbleCenter(self, tabbar, sWin);
            sBubble = TweakFixMakeMainBubble(total, start, sWin);
            break;
        }
        case UIGestureRecognizerStateChanged: {
            if (sBubble && sWin) {
                sBubble.center = [p locationInView:sWin];
                // 向上拖动越多，气泡拉扯得越大
                CGPoint tr = [p translationInView:p.view];
                CGFloat frac = MIN(0.8, MAX(0.0, -tr.y / 120.0));
                CGFloat scale = 1.0 + frac * 0.6;
                sBubble.transform = CGAffineTransformMakeScale(scale, scale);
            }
            break;
        }
        case UIGestureRecognizerStateEnded: {
            if (sBubble && sWin) {
                CGPoint vel = [p velocityInView:p.view];
                if (vel.y < -MainReadSpeedThreshold()) {
                    TweakFixBreakMainBubble(sBubble, sWin);
                    TweakFixMarkMainUnreadDo(self);
                } else {
                    [sBubble removeFromSuperview];
                }
            }
            sBubble = nil;
            break;
        }
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            [sBubble removeFromSuperview];
            sBubble = nil;
            break;
        default:
            break;
    }
}

static char kMainTabPanKey;
static void TweakFixInstallMainTabPan(id vc) {
    if (objc_getAssociatedObject(vc, &kMainTabPanKey)) return;
    UIView *tabbar = TweakFixFindMainTabBar(vc);
    if (!tabbar) return;
    Class cls = object_getClass(vc);
    SEL panSel = @selector(TweakFixMainTabPan:);
    if (cls && !class_getInstanceMethod(cls, panSel)) {
        class_addMethod(cls, panSel, (IMP)TweakFixMainTabPanIMP, "v@:@");
    }
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:vc action:panSel];
    [tabbar addGestureRecognizer:pan];
    objc_setAssociatedObject(vc, &kMainTabPanKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    TweakFixLog(@"[TweakFix] 主页消息一键已读：已挂 tab 上拖手势");
}

// hook 主消息列表页 viewDidAppear，开启时挂底部 tab 上拖手势

static void (*orig_NewMainFrameViewDidAppear)(id, SEL, BOOL);
static void TweakFixNewMainFrameViewDidAppear(id self, SEL _cmd, BOOL animated) {
    orig_NewMainFrameViewDidAppear(self, _cmd, animated);

    @try {
        if (AutoReadMessagesEnabled()) {
            NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
            NSTimeInterval last = [[NSUserDefaults standardUserDefaults] doubleForKey:kAutoReadMessagesLastKey];
            NSTimeInterval interval = AutoReadMessagesMinutes() * 60.0;
            if (last <= 0 || now - last >= interval) {
                [[NSUserDefaults standardUserDefaults] setDouble:now forKey:kAutoReadMessagesLastKey];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    TweakFixMarkMainUnreadDoWithOptions(self, YES);
                });
            }
        }
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 消息自动已读失败：%@", e.reason);
    }

    if (!MainReadEnabled()) return;
    @try {
        TweakFixInstallMainTabPan(self);
    } @catch (NSException *e) {
        TweakFixLog(@"[TweakFix] 主页消息上拖挂载失败：%@", e.reason);
    }
}

@interface TweakFixURLProtocol : NSURLProtocol
@end

@implementation TweakFixURLProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSURL *url = request.URL;
    TweakFixLog(@"[TweakFix] canInitWithRequest: %@", url.absoluteString);
    if (!TweakFixEnabled()) {
        return NO;
    }
    if (![url.scheme.lowercaseString isEqualToString:@"http"] &&
        ![url.scheme.lowercaseString isEqualToString:@"https"]) {
        return NO;
    }
    return URLMatches(url);
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSData *body = ResponseBodyData();
    NSString *contentType = ResponseContentTypeHeader();
    TweakFixLog(@"[TweakFix] BLOCKED %@ -> %@ (%lu bytes)",
          self.request.URL.absoluteString,
          contentType ?: @"空响应",
          (unsigned long)body.length);
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)body.length];
    headers[@"Connection"] = @"close";
    if (contentType.length > 0) {
        headers[@"Content-Type"] = contentType;
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                             statusCode:200
                                                            HTTPVersion:@"HTTP/1.1"
                                                           headerFields:headers];
    id<NSURLProtocolClient> client = self.client;
    [client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (body.length > 0) {
        [client URLProtocol:self didLoadData:body];
    }
    [client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {
    // 无实际网络连接，无需处理
}

@end

// ============ 自建旧版卡包首页（四入口） ============
//
// 微信把“我 → 卡包”热更新成了复杂的商家卡片流（V2 / 服务端驱动），
// 且本地没有可供直接复用的简洁四入口页面。这里自建一个标题为“卡包”的
// 列表页，固定四个入口：优惠券 / 会员卡 / 交通卡 / 票证，
// 各自跳到微信对应的原生二级页面，观感与微信列表一致。

@interface LegacyCardHomeViewController : UITableViewController <UITableViewDataSource, UITableViewDelegate>
@end

@implementation LegacyCardHomeViewController

// 背景色：跟随系统深浅色，暗色用微信暗色 #111111，亮色用微信亮色 #EDEDED
static UIColor *CardPageBackgroundColor(void) {
    if (@available(iOS 13.0, *)) {
        if (UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0x11/255.0 green:0x11/255.0 blue:0x11/255.0 alpha:1.0];
        }
    }
    return [UIColor colorWithRed:0xED/255.0 green:0xED/255.0 blue:0xED/255.0 alpha:1.0];
}

// 通栏卡片背景：深色 #191919 / 亮色 #FFFFFF（与微信卡包一致）
static UIColor *CardCellBackgroundColor(void) {
    if (@available(iOS 13.0, *)) {
        if (UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0x19/255.0 green:0x19/255.0 blue:0x19/255.0 alpha:1.0];
        }
    }
    return [UIColor whiteColor];
}

// 卡片按下高亮色：深色略亮 / 亮色浅灰（只作用于卡片区域，不超出条目宽度）
static UIColor *CardCellSelectedColor(void) {
    if (@available(iOS 13.0, *)) {
        if (UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0x27/255.0 green:0x27/255.0 blue:0x27/255.0 alpha:1.0];
        }
    }
    return [UIColor colorWithWhite:0.91 alpha:1.0];
}

// 图标描边加粗：把原图在周围小偏移反复绘制，使线条/轮廓变粗（轻微）
static UIImage *TweakFixThickenImage(UIImage *img, CGFloat px) {
    if (!img) return nil;
    CGSize size = img.size;
    CGFloat scale = img.scale;
    if (size.width <= 0 || size.height <= 0) return img;
    UIGraphicsBeginImageContextWithOptions(size, NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetShouldAntialias(ctx, true);
    CGFloat step = px > 0 ? px / 2.0 : 1.0;
    for (CGFloat dx = -px; dx <= px; dx += step) {
        for (CGFloat dy = -px; dy <= px; dy += step) {
            if (sqrt(dx * dx + dy * dy) > px + 0.01) continue;
            [img drawAtPoint:CGPointMake(dx, dy)];
        }
    }
    [img drawAtPoint:CGPointZero];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return result ?: img;
}

// 四个入口的彩色小图标（PNG 内嵌，深色/亮色背景均适用），显示时轻微描边加粗
static UIImage *CardPageIcon(NSString *b64) {
    if (b64.length == 0) {
        return nil;
    }
    NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    UIImage *img = data ? [UIImage imageWithData:data] : nil;
    if (!img) return nil;
    return TweakFixThickenImage(img, 0.5);
}

// 入口配置：标题 + 内嵌彩色图标(PNG base64) + 跳转类（带兜底类）
static NSArray *LegacyCardHomeEntries(void) {
    // 优惠券：橙色票券；会员卡：黄色VIP；交通卡：绿色公交；票证：蓝色框
    static NSString *const kIconCoupon  = @"iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAFMklEQVR4nO3bXYhVVRTA8bXvufOBlkoPjTNzHWccAzMGCnuwmkqhjJA+RQqSIIeEfLEvKMcse5BAIsvorY+HQEgmIsgegh4EE59ECcHQUjPTRJIyzI+5Z8XeZ587Zwavog+yjv1/OHfmnrPvcd+917lnn3X3FgEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAANeaE6PWDHbqC7e2yNRqRcRVsqqq3xMe4lNffRe2+MfwZlx8S079v1A8e5mGbVo8jnPi4k+2JSvsVEV9+Ubz+DLxZX5TOG5Wj8bxQlH/Oifi0nAM71Rd5KO9F2TDjqMm29pkpZYOdOiWh1vl9OmKbD+edWqhjSX1fxVqnu9zvoPVxUDIi2SdmsZteSCFDq7khZz4EPPb/Kuzzo8BFP+fuCeLL83q4/vaP/hjhy2NoImRJyr3djiZOiURt+EXk21t0vqFnVpfPVOfGuiIp3u5pa/36vqF3Sbfiw98c0ZTX7FEvvjxj+virHGpSD2/dBljMgDCdTW/ll8PXBxfGGQyAPA/D4BssGfzjLk6LhtQGmQyAPzoetToR+bV8O/F6rsxGQBtSSLVFieHn5+hL87vstp2lzU82KXHVvRotS2RtorJpraZB/DW3lfTp2clMrdWla/31eXxkUOXrOuHD3XrDZXsDsKbGDX583CXfrGQchP/iIViIilPFlUrTk6cr8jq7w9fsj7fLO3RxXNaZdehuowcPCfvbP/dZFubrFTR+gU1HR5sk6/2pfLkyMGm9dXXblG54O+3suzgWBKv2NuFLGBjs4tZwfGJonjUeKz8t4gkTk6dq8hNm/Y1rcvIEzVdMtAub287J+u2HTHfxuZtfKCm+tZsHbrT/uXg2dtvVl3bqxsfrJmva6kcXdmre5+bab5Rdy3r1mMre8zXM2dzZHIRXx44L3M77Ff3jo6qjBwYlbKw36LRnpOpaBlq2+Jk18m6lEUZmjSo+6F7HOFbps5/O1iecV9pAuC2aU5c3f6l1dWdzJmWSFmUJgCWzG6V/X+KeftP1mXJrFYpi6qUwPBgp/Z1VeWl7842LaPD/RpyyOEnZnsm3vP7ZE5xlocbP4MoG2QU8gDhGPFJ2KWhxepnE6m++9NFP+f97J/3F02SVfO79YOdNmcBFZmv4NC86frxonbZ8ZvIPZ83zwaumNep7YkfK/gOHLtUZBPFxs/uKX7T7PJyYdZRPv3HzywqlskSRX5OUDVROfGvyuY9x5vW5YdlvXp3T1We+faMbN5tMwNYClseq6mu6dc9y/vtX/wn2L28L9R986MkhK7Ymwu6VId7VV/u088WlyepMtEni2eovtKn+ka/rrvf5pQwk2OAFqfhji95r3nuvwyGth5xQ1tF6qt7tS0x2f827wJGUyeVpDy3UpdTERWrqSGTATD2zdx1Qv1UczHJZABkiy1MVu0qxbUKBpls5aaTNkpKCYArE5ZrVepideR8JV69a7q6xM8JNHmumf1kkr9XzdIbJzs5/49KmsbkTliLFWVrtMK5lS3NksKSrFAgWw7o8o+5LFE4tsCvUSxL/OSJwuJ0spBEdOMnCxXqkCWUsqRRGo/bSBrFfW2TRM6cdTJ5088m29pkpXKfPtKjUxIRTWPfF78NLPRUcRln/nzsie9CjWPx8a+TfLFozBSGpYKFtZ6NbHJeJj6GwIqb80OlcV1hVjwLhKQi8teovx381XQ7AwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJBr5D927LjaTI0GRwAAAABJRU5ErkJggg==";
    static NSString *const kIconMember = @"iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAJiElEQVR4nO2cC4xVRxnH/3PO2Xv3ybIFRaTYdQGttQZaTNoiagklLQQXLIVU4jvWhtiWhBgEjSWaWmPSBzU21RRJsEJ51DYIiAFpoaA1ErChvKS8CjbY8NoFdpe9957zmZlzzn3t3b27lMpk/f/ay717Zs7MOfN9830z38w5ACGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQggh5NqgYBmPfKtJhjQoSABA8i9Riq7WJJp0/V+YLoA44U/zlcsTZgn/NsWoXGHZo1F67qg+prKl6GMqLy3+KyxK162Phd/Zepwwr3IUTrcKnl7ytlVtbtXFbF9+s4yfkgRatPR040etayQQaURWcLqh9Uf/dsI70VLX+cx5kcJI0Tlhxiivio7rsiMlyko7+iFupBj6E0Rl5ZUTK5cpQ3/p63VyZZifOr8DNABvbuvELdP/aVW7W8HUicNF3hsjj81tyu+G/YoFD4wQOX2bzJ5mzz16sIS6agU4Ye+ZcXej1FQpBEHYTrFljoxptndnTX/kKrT5DTu7Cju+SZXsOfGx0FXEtjvuzbHpzisnymNKMMmh0ZdSriIuo+B4ZAQcoP2ywNf3I4K6GliDNQrQehHY+48Mvt5cje96HgLRYotMr/k/bDylJeNGJjbrAkIzHIvCEClI1k/HLgN+LpeKfbl2OaGqZP28FrYZVjjhEa2cseLovJEyFFQYIYFOi1yR9gqi4CiFTt/H3l2XceZc5C5IIZPvHG6NafygmDR+WL+/xyti5hQ9Bvis3De5sd820F2fu17k32Pl2zPtGQPEw9Vrju8HQMaH56LforT7CrRrsEb+9iiAmAGYE333TyQas9gjfosUIH+m3q9RsAprZgG95f7mRvnUyArAD9DeqfCLXx8u26Q/nDNCEp6O6bj4yeJD2fwP3v9xGTpEIVAufrq4a4Ru7jeapKFeIfDDUbwxTqJDPgqtlwLsO5zGlh3v9FmkeUHIa449ChDOucp2kK81D8CUGS5wJgCuS+DChZHy3IrulWDBg03ys8fqgfMBUFuJff9qkpc2HjX5n11YC7fOAQZWYPigT8sDP96XLefOOz4mixfV6zldFI3UHz1A0dPBaBqXAv6+f6A8+nQLNvdaEeyycda4gLhdyvWOZ5a1Iv0u0HFO4J9OY+ak6h7z3zshCf8/aWTagb1/60AsfM2FCz7SZzPInPbhZ3R8IMfWN04ov8VH5myA9NkAaNcTeg/w9UBOAZkAQXsat49WWLfkQ5g6sZezl3i9wBKssQBm8BdF/npi0/Z31O49A+S2sQ78SwHGjanoMf+tN1VA2gN4gzy8svVCQZrjCDxXQblxBLEQ19WeRuDVelixLoV1W8+jrtqF4zqY/PkqTJvoInXOR3Kgj8XzB2H9luPl79GyYYA9FkBjonHllWDZ+nYTDcykBcl6wePzbix50hPzR4lbE0YPO88HePSXOf8f1qfChZtuzY4OHwuQcLB7fworNxxXz685on6z8m01/Xt71LK1nUhc5yB1PsCIJhfT7y43v88PG9uBXQpQHE7vhudWHFGnjgsSVQroCDBjQlXJfM1fSADtArfWweu7OktWqOI6S9YbCSpQqK7s2lQvbrgEZFwTJhZXoXFobwxqpFSWYI0CxIs4ve0da169DFXrItUW4BOjHEybdENBqzZPHC6jRrjItOu1Aw8rN2kn3hWJl5hKVWsEpQd9qqR3yq4vROcWDSNK3KNdvd8qBejrHGnu4wdV+pIYPw7Px32TCpfY7p1YZUY4btLBeycDLH3pWImCJdv1S3fK3CnpTNfUqV+sAir8cJtCWuHwiVJWpri+wKppoD0KULwRoxds25mGV6cQXPRxzx3JgrR7xlVA2gKoGgfrd1wu43Iku2rYJYvWjCCDoYML059ceKPMmVVt/H+i3sVbB9L487aep4K53UT2YI8CRPSleV7Y0GH8byYlGPxRhYe+OsKc/p1ZjTJkmIKfFkha4Q9b2rotQ2WXi0v6ADMTkIsZPDwrgc5do6Vz1xiRPbfIvG9WIuj0kahzkc5U4PtPnen9vdEClJREt2Lojt+9clQdPwJU6FBAxsfMu8KYwJcnJMwOLa/Kw76DPjZuO9FNsU7kcnoaferpKeBWKjPiTzS4QI0DOB68hhocOpnAjIdOYdPrvQgExbEOi4yAPXGALj96x+q/dGL+nEoELT7G3uRh6oQb5PabXUibgqp38fKrl8rUqnL7C7ugdxYJkPTw5n5g37E0EhV6pxJwvg3Y+VYLlq4uH4rOKy6slQrQkzz61jo/eOKgeuQrt0pS+ahJ+Hhm/gAMrPFNY19uESz6VdHcv6A+iVSg+1iAHygTCPr9n1rx5NIeyuoDFsnftjFAwaauXvPazhRUrUI65aNpWGAWb/Tgb8fuVM8nqty2sx60xKzhV+uYw9XAsuVuuxTACKTvLN/YZhrWbArv1Pv7tI9OYNWmjjJnOkVbu4uJtqKbMLW6el3fIhNgjQJke+IVtPPytcfU8aMCVDpI695v5v4+lqzJLfyUQiDI+A78wIGjN30WoTdz6jTfbEaV/92K1/+jAoQLJVceKVu1OQ33wzVI1nlwh1Th5dfKBWWARLIKXkMF3HrPKE4xTl0Vkg0e3AFJMxZ43xjBOzbJ355ZQMiVL5UueOqAOnRypLgqQKAUfrvqSNlmnr3wLD4yWId5Bc+v7GotZs87jbpqvfLbiqWre7YmvSEXCLLHB3j9YRAYs3RNH6ZkANZu7lmoL/6xVPj4fWAMnF2bAq1xATEWWccPhviZRUuwSAHKReT6EWLPPVqjAPET1vox6v6K0k8km48992iNAuhpmCgHqbQ9veNqs2n7CRU4LpR+WtQSrLmS9pR+iYLgS+MLl3X7Ez+fN1KcpIP2DnssgD1XAuCvL4yWcVM8BKcCZFI6she/HCL/MW4UPOFrAkix/zC+1YE4bt4OnHw996PtWPFOH4R5skUHkOjlDuGDw/rvuP6ovmgHUBg8jkPJeW8jiUO9ceDIPEcQzv0rrnew940MPtO8y5p2t+ZCYhY9/ElpHKbg+PGmzWijqBFU9gH/6Ge+MPOe+Q/fD5OL8GcDcEHuse5St65yr3fJHsr+m/9+gfiVMwXF584vXtTSSuUqvHs2wI+eOGBdmxNCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQnAN+C+fhn0Gn7QGBAAAAABJRU5ErkJggg==";
    static NSString *const kIconTraffic = @"iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAIn0lEQVR4nO3ce2wcxR0H8O/s7j18MSaPNgK1jTHY50vi14VEcexARJVW/aMSUQOoalHVCKqCSosQpKpQeYhSiCD1H1WTpkJENEkToohIIJRWStWqlNLSkoY864S83KgRUuI6sc+58+3t/KqZ3buz3QB9xPaM+X0Sn897e7uzu7+dmZ2dWYAxxhhjjDHGGGOMMcYYY4wxxhhjjDHGGGOMMcYYY4wxxhhjjDHGGGOMMcYYY4wxxphBBKaZhq/NJ2+WB1HnQtR6cFMxOAkBxByImAO4AtIDSIQbL4QAgSBIQBDBkQBKAAIB8gOgSJD5AJQLEAyWUPqnj1J/EWdePTYt9p21G3HT3RlKdc+Gqw52ghBIQI4EkHkJORwgyAWgQQmZK+kDGBTUwQTO7jr+kdtcf0eakBBwkx5EyoOnAqnWg1PrwtFB5cJJuoAHyCBAcN7H8BsDOLn1iHX707oEK9kXu0nMiePS3vM4ueHwlG9D43faaOYX54L+4WPfmt9NeXqmteymZdSxcRnBQIt33ErtPWambdpYuuc2o3fw0l+vNDp94zmwSObbrZT/2zBMVjhbQMOdGWuCwKoAQK2D0qAPk9FQCe5MD7YwPqWNaxZQqnMmigM+EnM9XH53CCYLLvpIZa9B87NZ8uriOPKtt7lS+P/I/qxaqVrwVActeCKr/66/Mz3h2exn7mi64jrmfSlN81aPXb++dFRpfP5manqkpfJZ26j0m8joHCD9zRYa/P1AdYIr4MRcNH+vg8Q1DtKtYTBAv1L5fzhJqJYeglD/SP0mqDYeRU1TryTUF6L5aPQn4WQIgUzbzdHSy/OEBaeaszmbJZAEqUYkV6Dphjb1FvCqJ30pV4TJjA4Atz4BRySqf9e5yL+Tw4mf9xqbrTY91ELOJ6q71f1UNf0mMrYSOP/xRZTomomapbORXtsRnnsJV59tRpNh87Ky+Jefpdi1NVjy2ueMLQaMzQFoloMgH8CREqiJ4tRzIfPG7kuNCgThhukNVPGQJ7gxF6YyNwAk6TKaHIBUQ78qkmMCp3eZm/0rVJCgmH4b1hzcQNclTGVsAKhsVO23cv1OM/dEqpAjVKkEqldXVz/NzbWMrQM4EHCkgJBRjVzt0FG1a1NRUUI4YTodIlUOwGTmBgAJxGbGEJut7rlGV3sW5ABndh8XIh7uVpFy4c2Jwa0xN+HGFgGHH/6zyDyaJSklTqw7oE8pg4vSMZxUGAD9m84hnk5h5GgOpjI2AJTeZ/aPPeQqS7WBEyb71E7zew0ZWwRciZB2JNeFPezYoxHT24DKbCmqrAuA6vWgHUWADawKAH1ZZQFy7EindQHAPu4BYEklQNiRTBsDYKoTMP3YFQBRi6DxhD1ZgNENQeNd7Zsqjfe1EJICFFA0REy1NVW7FalePrhEOPnSfzv4xJ4AsEr7y8uvehZQv7rxQ5fZcP9CaunppPTX2/7jdXfsvvrpZCoAXpm6Hdvy0y7K7l5Bjfd9eCA0rE6TTQFgVREgagWa1y8i3VdApTxQPbAIUnfgpEqnTv1OhNWbMFuXYaYcHRY9rZzFI8yuCYH+tjN6KarzpyoRCoT8+UGM5OKIZWvQtncFwQeKh4dB5ZHGqvGnEOg0ioQ9jcF2BUDShTxXwns9B6e8kG1+ejH5fSM49cKhMWmZ/2yWuCVwgpR6i3A8gZb1U9/X/tj33xHjD37rTzrJP1uE/77ZXcGtzQFUE+ux58K+AZnHlpA7QxUFns7FpSoMgvKVQlirD28fh/0JSXUt0tPKx0x1OasWGfqsjcYP6Pkrvx0QBXpRItCjDPT6hBpLUAo7qQifIHMBDj3wJ73w9h3dUx6g0zQAykM7gN4f/GXKi4EPYsktC/sagsLzdazr19xI193bMCW7/Lp7Guj6e/593cZGpvU5wLi/Wzd0UleiFUkvgTc636X99745afu+fdMyuiW2CIEr8WbnATr0jbeElRFgk4WbOysx0PBkC/1w8+NEuYtEpWHaumsjZX4UjuObaE3PtdOGLeuJ/DxRoUA929bRjevaqwNCd3RZUwjYVQSMOrOkEFiZ7gZmxCDdy/h8+y2oCSojMiZUPEjgC9nbIL0ikAiwsrlb9/+3kVUBoMYKlLnk4RdH96Dw/iCcXAxb334Vw7H8pKRjxA2wY9/rEJeA4oUCth99TY9ALlOPnLOFVXUAxKtvTz25X7z+lKS+nX1IukkcLPTi+NrwEnGinfjuPrFtHdGBl46gKHz0Dp/C8Uer6xZxewLAKq2/WU7Nz4wt5294KEPz1k78wyKuZN7DGap/pLmy7vovZyj94yXU/qsV1tQBrArVti1dNLSnH6mWOjgzXPiq+aco9Sgip0b9uPoJn2o8WfW2rhpkWn5bbQTSjfwinCSp3Hik2v9F2Oijv64uPMPGIfWqFhLOIsIxgPnofkHS1Y1KwQUfl98bwqxVn8TBu/5gxb61qghQLXGnXzZ/sMWcVXOtyQE8W6usd93eTRuf/wqCIR8yALy6JLbvfAsPPrFlwgNkc8/9dPuqJfAvFuCoNMUEvvrAC9j7279GtxaNj1E7A8C9tnqZN1zwcfrMAOTlEZ3dx4eS6B+YnCeIXRjI4UxfP/yhAhz1DAOXkB+p3gDyUpNzOfqxk912K2Uem5zGnv9V24vLaeHTS41O42j25FWR7K4VpPLd0rlCJfVB9DQwBw4kqbt+4ZapziK6rkdRJS6q/IUdRkhX9srdSNS1e3VAR2VqeFeQyncOo891r5Hwc718SZCBRPzTCfh/L+LQg3+0Zr9ak9DxGu7OkHoYgzpAqhavD4bamph6zn/0SJny5qkACAeYV76vD6aIavrlnkKjuw3pu77RIY9q/+rJH3qeQIdWGFLRdDVP3/aPfhQ9Y4wxxhhjjDHGGGOMMcYYY4wxxhhjjDHGGGOMMcYYY4wxxhhjjDHGGGOMMcYYY4wxxhg+wL8AHjEX6s4PERcAAAAASUVORK5CYII=";
    static NSString *const kIconTicket  = @"iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAF8ElEQVR4nO3cW2gcVRgH8P+Znbgmbmob0ku8YBRfFGxVUB8UrPgmKIIXBKHFt760fbP6YAUf+qB4qVTUpyIF2xd9EUEpQaEWq75oQeiL19hGba1pQ2g3ZuaTc5mZjbuZdYem+yX8f73sZjIzO3vON2fO+c7sAkRERERERERERERERERERERERERERERERERERERERERERERERERERERERERERNQfBoqNPrhDTDwIQCB2gRj3bMFBG7vMs48mfyL+MVvbCIzYrSO7Sctys3BjsdsJxJjwo7hVRIzfZxvT8n9+BGHdCJE08eenr6ktZ7UHtu7Z45KM3wZcBCTyZevqKtRBy1Nf7GGBD5TF351dz/3z8eRk22T1m1dz2N/CgCtevDUcIvOf+g/bp3UgOnMKp1+4Vm1ZqzN67zMyuk9kZPPOTqfcsrLmrqdk9ZsiIw/tVvle7LmljtQGgTnB2c/3Lvuz5u9vDhkzexESD0EjlQEASUKbujKk9oIgKTRSGQDGGJ0HVpHtSNp/GiktZ52FVVnW21RIZQDYk0Vng1mN3uoHYmiUjc1XCHEtms5WTWcAuEF5+RrvPTcmV9ddDysffxc5nWzjtEjRGOD8PxG27jnZh+gy7o9GSgOg3Fvb18uWxwWYApDYq1jIwriRQwSYUPHZtdclb1JgfYI19TF55MUpc7k7tQY6qQwAm5ErK7Cheor56RgDD/dWkTMfbJBVV3buXVzz5C0SDUSQ+dQP29xf49LHNqbyrKH70f5G8mX258n3vy85liJdrY3KALB5+LI0QCr2wHs/p2zldtrsum0bZfjte5DMXEBqK1YEqTsAg1roKaeR/Y1vYWyA1IxBbNdLBbVGA+ObRuTnXUc6HlTb/IUiKgOg+xlTrTiNmyBq3/a3d46bG28YlnmTInUJG19lfs6omOzJlmWPUTYfcEWEyV1fLHpQYSpLJaUBYM/C0l9XiwE3G9jZT88fXbKTNLIzitBJZR7AKT1pWqbuet1nP05GyaYQ9dEZAH5KvoTt4Vfd9eWvCOOGqAyAHnS5anYbJiy21y6V8Ojt62SpGgCtcwEq+wBLV1Sdz/+dD4zJG08PArMpIOM+uvIbP8Lz/Miy4LPjwcjnmhoD2PfRBWz/cLIkwhgAl7Ieu10jOjM2SdS+eO9nU+bODdeLSyy6UUCRQCpSOD548ld1eabEPw4k5ZWvtPlX2wK4QWDZueTa1Cr7DUPBDrYeLDt7LwWdQaCzE/h/SNXOZZ8qwkAlpQFgurSa1YZVOq/C/RWrHQWU3BDgm/EqAWADS+mp2CdKA6BLJRlxOftK++1wCXhs0xOy5/5XMdOc9T1718G0j0XH33/EIEwt29/nfQlBoz6MV756Cfu/frfjgetNAykNAFf+JSVWi2qIGgmOvjwmZ2eBOAqp47xzmH/Kw62fiOCqOrBqbYrol4G2/U03p/HDuR/RnJ9zE03Z9K0fuxcfHvAvkc1T2A+a2BZFMDTXwLnm+UWP193hyDxAb8pa6kNHBPfdOoA7xhMXwcWHQfJpGhjXRhSfArFBcPL3CPsnkrb9TZw4bCZOHF6698I7gnossNbcSwefHPvD3HwMy4a4vofO/rbOo1J8zazCX56gks4AsNfbFXRbsBggVRrROgOg+mSfSsbdQ6TzHakMAJ1FVR2Hgb0WmI2AFXQJiCVRe1uYzhagFkNqOgusClOLgKg9/6CB0q4JMPq6iPz1K6JT3wKxnagtkjJ+tB+SP9mXPYSGdsEXP4RckE3suG1CMiZLB4ubdEzyzF/2CvaZ30cYwYdvDLE7a/kUQniRcPtK6zdThHGsJE3I6nHUbtoIHNiC018eUFfe6g4os3bzDpG7t0HiRki9tn6dh/H3aWQ1nN1DllV0ftEtul6+/vJ7fYt7/8UutzeCZK/ss3vZldtWbn4biUnzIPJrFKlld8UyPnjs9u72crfiHOLvDuLMx7vVljURERERERERERERERERERERERERERERERERERERERERERERERERERERERERERGhD/4FUgH4N1a+GtwAAAAASUVORK5CYII=";
    return @[
        @{ @"title": @"优惠券", @"iconData": kIconCoupon,  @"class": @"WCMktCouponHomeViewControllerV2",  @"fallback": @"WCMktCouponHomeViewController" },
        @{ @"title": @"会员卡", @"iconData": kIconMember,  @"class": @"WCMktMemberCardHomeViewController", @"fallback": @"" },
        @{ @"title": @"交通卡", @"iconData": kIconTraffic, @"placeholder": @YES },
        @{ @"title": @"票证",   @"iconData": kIconTicket,  @"class": @"WCMktTicketListViewControler",     @"fallback": @"" },
    ];
}

- (instancetype)init {
    // 用 Plain 样式，避免 Grouped 顶部/分区自带的留白，列表紧贴标题栏
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        self.title = @"卡包";
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // 页面背景：深色 #111111 / 亮色 #EDEDED
    self.tableView.backgroundColor = CardPageBackgroundColor();
    // 通栏卡片列表：无分隔线、无左右边距、无圆角
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.estimatedRowHeight = 0;
    self.tableView.rowHeight = 64.0; // 56pt 卡片 + 上下各 4pt 间距
    self.tableView.contentInset = UIEdgeInsetsZero;
    // 细返回箭头：替代微信导航栏默认的粗箭头
    @try {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightLight];
        UIImage *arrow = [[UIImage systemImageNamed:@"chevron.backward" withConfiguration:cfg]
                          imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:arrow
                                                                                 style:UIBarButtonItemStylePlain
                                                                                target:self
                                                                                action:@selector(TweakFixBackTapped:)];
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 卡包细返回箭头设置失败：%@", exception.reason);
    }
}

- (void)TweakFixBackTapped:(id)sender {
    [self.navigationController popViewControllerAnimated:YES];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)LegacyCardHomeEntries().count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 64.0; // 56pt 卡片 + 上下各 4pt 间距
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const kCellID = @"LegacyCardHomeCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:kCellID];
        cell.backgroundColor = [UIColor clearColor];   // 透出页面背景
        cell.contentView.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.separatorInset = UIEdgeInsetsZero;
        // 通栏卡片条（56pt 高，上下各留 4pt 形成 8pt 行间距）
        CGFloat W = tableView.bounds.size.width;
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 4, W, 56)];
        card.backgroundColor = CardCellBackgroundColor();
        card.tag = 9001;
        // 按下高亮背景：与卡片同尺寸（0,4,W,56），不超出条目宽度
        UIView *selBg = [[UIView alloc] initWithFrame:CGRectMake(0, 4, W, 56)];
        selBg.backgroundColor = CardCellSelectedColor();
        selBg.tag = 9010;
        cell.selectedBackgroundView = selBg;
        // 彩色图标（45pt 居中）
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(16, (56 - 45) / 2.0, 45, 45)];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.tag = 9002;
        [card addSubview:iv];
        // 标题（浅灰白文字）
        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(58, 0, W - 58 - 40, 56)];
        lab.font = [UIFont systemFontOfSize:16];
        // 文字颜色：亮色=黑，暗色=浅灰（与截图一致）
        lab.textColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            return (t.userInterfaceStyle == UIUserInterfaceStyleDark) ? [UIColor colorWithWhite:0.85 alpha:1.0] : [UIColor blackColor];
        }];
        lab.tag = 9003;
        [card addSubview:lab];
        // 右侧灰色箭头
        UIImage *chev = [[UIImage systemImageNamed:@"chevron.right"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIImageView *arrow = [[UIImageView alloc] initWithImage:chev];
        arrow.tintColor = [UIColor colorWithWhite:94/255.0 alpha:1.0];
        arrow.frame = CGRectMake(W - 22, (56 - 14) / 2.0, 9, 14);
        arrow.tag = 9004;
        [card addSubview:arrow];
        [cell.contentView addSubview:card];
    }
    NSDictionary *entry = LegacyCardHomeEntries()[(NSUInteger)indexPath.row];
    UIView *cardV = [cell.contentView viewWithTag:9001];
    UIImageView *iv = (UIImageView *)[cardV viewWithTag:9002];
    iv.image = CardPageIcon(entry[@"iconData"]);
    UILabel *lab = (UILabel *)[cardV viewWithTag:9003];
    lab.text = entry[@"title"];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *entry = LegacyCardHomeEntries()[(NSUInteger)indexPath.row];
    // 交通卡：微信里是服务端下发的 H5 入口，本地无法复现，点击仅提示
    if ([entry[@"placeholder"] boolValue]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"交通卡"
                                                                       message:@"请在微信「我 - 钱包 - 交通卡」中管理"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    UIViewController *page = MakeCardSubPage(entry[@"class"], entry[@"title"]);
    if (!page && [entry[@"fallback"] length] > 0) {
        page = MakeCardSubPage(entry[@"fallback"], entry[@"title"]);
    }
    if (!page) {
        TweakFixLog(@"[TweakFix] 卡包二级页创建失败：%@", entry[@"title"]);
        return;
    }
    ApplyPlainBackButton(self);
    ApplyPlainBackButton(page);
    if (self.navigationController) {
        TweakFixLog(@"[TweakFix] 卡包入口 -> push %@", entry[@"title"]);
        [self.navigationController pushViewController:page animated:YES];
    } else {
        TweakFixLog(@"[TweakFix] 卡包入口 -> present %@", entry[@"title"]);
        [self presentViewController:page animated:YES completion:nil];
    }
}

@end

// 恢复旧版卡包：拦截“我 → 卡包”点击，直接进自建的四入口卡包页
static void (*orig_MoreViewControllerOnCardsEntryClicked)(id, SEL);

static void TweakFixOnCardsEntryClicked(id self, SEL _cmd) {
    @try {
        if (OldCardPageEnabled()) {
            UIViewController *host = (UIViewController *)self;
            LegacyCardHomeViewController *home = [[LegacyCardHomeViewController alloc] init];
            UINavigationController *nav = host.navigationController;
            if (nav) {
                ApplyPlainBackButton(host);
                ApplyPlainBackButton(home);
                TweakFixLog(@"[TweakFix] 卡包入口 -> push 自建旧版卡包页");
                [nav pushViewController:home animated:YES];
            } else {
                TweakFixLog(@"[TweakFix] 卡包入口 -> present 自建旧版卡包页");
                [host presentViewController:home animated:YES completion:nil];
            }
            return;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 卡包入口处理异常，回退原生行为：%@", exception.reason);
    }
    if (orig_MoreViewControllerOnCardsEntryClicked) {
        orig_MoreViewControllerOnCardsEntryClicked(self, _cmd);
    }
}

// ============ WxOpt 功能移植（J5100/WxOpt，只抄功能不抄样式）============
// 独立卡包 / 屏蔽小薇 / 屏蔽作品 / 屏蔽小店，开关在「布局与显示 → 入口显示」。
// 与原版一致：小薇立即生效，其余三项改动后重进「我」页（表格重建）生效。

// 只 hook 目标类自身：自己实现则直接替换；仅继承则在目标类上补覆盖方法，
// 不误改公共父类（原版 v1.1.1 修过的坑）。
static IMP TweakFixHookOwnMethod(Class cls, SEL sel, IMP replacement) {
    if (!cls || !sel || !replacement) return NULL;
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == sel) {
            IMP old = method_setImplementation(list[i], replacement);
            free(list);
            return old;
        }
    }
    free(list);
    Method inherited = class_getInstanceMethod(cls, sel);
    if (!inherited) return NULL;
    const char *types = method_getTypeEncoding(inherited);
    IMP old = method_getImplementation(inherited);
    return class_addMethod(cls, sel, replacement, types) ? old : NULL;
}

static id TweakFixIvarValue(id obj, const char *name) {
    if (!obj || !name) return nil;
    Class cls = [obj class];
    while (cls) {
        Ivar iv = class_getInstanceVariable(cls, name);
        if (iv) return object_getIvar(obj, iv);
        cls = class_getSuperclass(cls);
    }
    return nil;
}

// ---- 独立卡包：「我」页第一个非空分组第一行（服务）之后插入「卡包」行 ----

static NSString *const kTweakFixIndependentCardMark = @"tweakfix_independent_card_row";

static NSArray *TweakFixSectionCells(id section) {
    SEL sel = NSSelectorFromString(@"getAllCells");
    if (![section respondsToSelector:sel]) return nil;
    id cells = ((id (*)(id, SEL))objc_msgSend)(section, sel);
    return [cells isKindOfClass:[NSArray class]] ? cells : nil;
}

static BOOL TweakFixMoreHasIndependentCard(id mgr) {
    SEL allSec = NSSelectorFromString(@"getAllSections");
    if (![mgr respondsToSelector:allSec]) return NO;
    SEL getU = NSSelectorFromString(@"getUserInfoValueForKey:");
    for (id sec in ((id (*)(id, SEL))objc_msgSend)(mgr, allSec)) {
        for (id cell in TweakFixSectionCells(sec)) {
            if ([cell respondsToSelector:getU]) {
                id v = ((id (*)(id, SEL, id))objc_msgSend)(cell, getU, kTweakFixIndependentCardMark);
                if ([v boolValue]) return YES;
            }
        }
    }
    return NO;
}

static void TweakFixModifyMoreVC(id vc) {
    @try {
        if (!IndependentCardEnabled()) return;
        id mgr = TweakFixIvarValue(vc, "m_tableViewMgr");
        SEL allSec = NSSelectorFromString(@"getAllSections");
        if (!mgr || ![mgr respondsToSelector:allSec]) return;
        if (TweakFixMoreHasIndependentCard(mgr)) return;
        NSArray *secs = ((id (*)(id, SEL))objc_msgSend)(mgr, allSec);
        if (![secs isKindOfClass:[NSArray class]] || secs.count == 0) return;

        Class cellCls = objc_getClass("WCTableViewNormalCellManager");
        SEL make = NSSelectorFromString(@"normalCellForSel:target:title:detail:image:accessoryType:");
        if (!cellCls || ![cellCls respondsToSelector:make]) return;
        UIImage *icon = [UIImage systemImageNamed:@"creditcard.fill"];
        if (icon) {
            icon = [icon imageWithTintColor:[UIColor systemGreenColor]
                              renderingMode:UIImageRenderingModeAlwaysOriginal];
        }
        id cell = ((id (*)(id, SEL, SEL, id, id, id, id, long long))objc_msgSend)(
            cellCls, make, NSSelectorFromString(@"tweakfix_openIndependentCard:"),
            vc, @"卡包", (id)nil, icon, (long long)1);
        if (!cell) return;
        SEL addU = NSSelectorFromString(@"addUserInfoValue:forKey:");
        if ([cell respondsToSelector:addU]) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(cell, addU, @YES, kTweakFixIndependentCardMark);
        }
        for (id sec in secs) {
            NSArray *cells = TweakFixSectionCells(sec);
            if (cells.count > 0) {
                NSInteger idx = (cells.count > 1) ? 1 : (NSInteger)cells.count;
                SEL insert = NSSelectorFromString(@"insertCell:atIndex:");
                SEL add = NSSelectorFromString(@"addCell:");
                if ([sec respondsToSelector:insert]) {
                    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(sec, insert, cell, idx);
                } else if ([sec respondsToSelector:add]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(sec, add, cell);
                } else {
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    SEL reload = NSSelectorFromString(@"reloadTableView");
                    if ([mgr respondsToSelector:reload]) ((void (*)(id, SEL))objc_msgSend)(mgr, reload);
                });
                TweakFixLog(@"[TweakFix] 独立卡包入口已插入「我」页");
                break;
            }
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 独立卡包插入异常：%@", exception.reason);
    }
}

// 点击独立卡包：开着旧版卡包走自建首页，否则走微信原生卡包路由
static void TweakFixOpenIndependentCard(id self, SEL _cmd, id sender) {
    @try {
        if (OldCardPageEnabled()) {
            TweakFixOnCardsEntryClicked(self, _cmd);
            return;
        }
        UINavigationController *nav = [self isKindOfClass:[UIViewController class]]
            ? ((UIViewController *)self).navigationController : nil;
        if (!nav) {
            UIViewController *root = [UIApplication sharedApplication].keyWindow.rootViewController;
            if ([root isKindOfClass:[UITabBarController class]]) {
                UIViewController *sel = ((UITabBarController *)root).selectedViewController;
                nav = sel.navigationController ?: (UINavigationController *)sel;
            } else if ([root isKindOfClass:[UINavigationController class]]) {
                nav = (UINavigationController *)root;
            }
        }
        Class reg = objc_getClass("MMUIRouteRegistry");
        SEL route = NSSelectorFromString(@"openCardHolderWeAppWithNavigationController:");
        if (nav && reg && [reg respondsToSelector:route]) {
            ((void (*)(id, SEL, id))objc_msgSend)(reg, route, nav);
            return;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 独立卡包打开异常，回退原生入口：%@", exception.reason);
    }
    if (orig_MoreViewControllerOnCardsEntryClicked) {
        orig_MoreViewControllerOnCardsEntryClicked(self, _cmd);
    }
}

static void (*orig_MoreAddWCMallSection)(id, SEL);
static void TweakFixMoreAddWCMallSection(id self, SEL _cmd) {
    if (orig_MoreAddWCMallSection) orig_MoreAddWCMallSection(self, _cmd);
    TweakFixModifyMoreVC(self);
}

static void (*orig_MoreViewWillAppear)(id, SEL, BOOL);
static void TweakFixMoreViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_MoreViewWillAppear) orig_MoreViewWillAppear(self, _cmd, animated);
    TweakFixModifyMoreVC(self);
}

// ---- 屏蔽作品 / 小店：按 cell 的 _dr_viewId 过滤 ----

static BOOL TweakFixIsBlockedProfileViewId(NSString *viewId) {
    if (viewId.length == 0) return NO;
    if ([viewId isEqualToString:@"wx_profile_ecs_shop_entrance"]) return BlockShopEnabled();
    if ([viewId isEqualToString:@"wx_profile_finder_entrance"]) return BlockWorksEnabled();
    return NO;
}

static NSString *TweakFixProfileCellViewId(id cell) {
    id v = TweakFixIvarValue(cell, "_dr_viewId");
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

static void (*orig_SectionAddCell)(id, SEL, id);
static void TweakFixSectionAddCell(id self, SEL _cmd, id cell) {
    if (TweakFixIsBlockedProfileViewId(TweakFixProfileCellViewId(cell))) return;
    if (orig_SectionAddCell) orig_SectionAddCell(self, _cmd, cell);
}

static void (*orig_SectionInsertCell)(id, SEL, id, NSInteger);
static void TweakFixSectionInsertCell(id self, SEL _cmd, id cell, NSInteger idx) {
    if (TweakFixIsBlockedProfileViewId(TweakFixProfileCellViewId(cell))) return;
    if (orig_SectionInsertCell) orig_SectionInsertCell(self, _cmd, cell, idx);
}

// ---- 屏蔽小薇 ----

static BOOL TweakFixIsXiaoWeiName(NSString *name) {
    if (name.length == 0) return NO;
    NSString *low = name.lowercaseString;
    return [low containsString:@"xiaowei"] || [low containsString:@"chatbot"];
}

// 加号面板数据源：构建条目时直接跳过「问小微」
static BOOL (*orig_MsgSendOpEntryXiaoWei)(id, SEL);
static BOOL TweakFixMsgSendOpEntryXiaoWei(id self, SEL _cmd) {
    if (BlockXiaoWeiEnabled()) return NO;
    return orig_MsgSendOpEntryXiaoWei ? orig_MsgSendOpEntryXiaoWei(self, _cmd) : NO;
}

static void (*orig_OnXiaoWeiButtonClicked)(id, SEL, id);
static void TweakFixOnXiaoWeiButtonClicked(id self, SEL _cmd, id sender) {
    if (BlockXiaoWeiEnabled()) {
        TweakFixLog(@"[TweakFix] 拦截加号面板小薇点击");
        return;
    }
    if (orig_OnXiaoWeiButtonClicked) orig_OnXiaoWeiButtonClicked(self, _cmd, sender);
}

// 聊天页小薇浮动入口：场景判断直接返回不允许
static BOOL (*orig_IsAskXiaoweiFloatAllowed)(id, SEL);
static BOOL TweakFixIsAskXiaoweiFloatAllowed(id self, SEL _cmd) {
    if (BlockXiaoWeiEnabled()) return NO;
    return orig_IsAskXiaoweiFloatAllowed ? orig_IsAskXiaoweiFloatAllowed(self, _cmd) : NO;
}

// 主界面左上角小薇眼睛（MainFrameLeftBarView）：不生成图标并禁用交互
static void TweakFixClearXiaoWeiLeftBar(id bar) {
    if (!bar || !BlockXiaoWeiEnabled() || ![bar isKindOfClass:[UIView class]]) return;
    id icon = TweakFixIvarValue(bar, "_iconView");
    if ([icon isKindOfClass:[UIImageView class]]) ((UIImageView *)icon).image = nil;
    for (NSString *name in @[@"_cbtAsstHomeReddotView", @"_educationLabel", @"_newbieAnimationView"]) {
        id sub = TweakFixIvarValue(bar, name.UTF8String);
        if ([sub isKindOfClass:[UIView class]]) ((UIView *)sub).hidden = YES;
    }
    ((UIView *)bar).userInteractionEnabled = NO;
    ((UIView *)bar).accessibilityElementsHidden = YES;
}

static void (*orig_RefreshLeftBarIcon)(id, SEL);
static void TweakFixRefreshLeftBarIcon(id self, SEL _cmd) {
    if (BlockXiaoWeiEnabled()) {
        TweakFixClearXiaoWeiLeftBar(self);
        return;
    }
    if (orig_RefreshLeftBarIcon) orig_RefreshLeftBarIcon(self, _cmd);
    id icon = TweakFixIvarValue(self, "_iconView");
    if ([icon isKindOfClass:[UIImageView class]]) ((UIImageView *)icon).hidden = NO;
    if ([self isKindOfClass:[UIView class]]) {
        ((UIView *)self).userInteractionEnabled = YES;
        ((UIView *)self).accessibilityElementsHidden = NO;
    }
}

// 拦截小薇页面 push（类名含 xiaowei / chatbot）
static void (*orig_NavPushViewController)(id, SEL, UIViewController *, BOOL);
static void TweakFixNavPushViewController(id self, SEL _cmd, UIViewController *vc, BOOL animated) {
    @try {
        if (BlockXiaoWeiEnabled() && vc && TweakFixIsXiaoWeiName(NSStringFromClass([vc class]))) {
            TweakFixLog(@"[TweakFix] 拦截小薇 push：%@", NSStringFromClass([vc class]));
            return;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 小薇 push 拦截异常：%@", exception.reason);
    }
    if (orig_NavPushViewController) orig_NavPushViewController(self, _cmd, vc, animated);
}

// 小薇页面已打开时自动关闭（兜底）
static void (*orig_XiaoWeiPageWillAppear)(id, SEL, BOOL);
static void TweakFixXiaoWeiPageWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_XiaoWeiPageWillAppear) orig_XiaoWeiPageWillAppear(self, _cmd, animated);
    @try {
        if (!BlockXiaoWeiEnabled() || !TweakFixIsXiaoWeiName(NSStringFromClass([self class]))) return;
        UIViewController *vc = (UIViewController *)self;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (vc.navigationController && vc.navigationController.topViewController == vc) {
                [vc.navigationController popViewControllerAnimated:NO];
            } else if (vc.presentingViewController) {
                [vc dismissViewControllerAnimated:NO completion:nil];
            }
        });
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 小薇页面自动关闭异常：%@", exception.reason);
    }
}

// 兜底扫一遍：把仍冒出来的小薇相关视图藏掉
static void TweakFixHideXiaoWeiViews(UIView *view, int depth) {
    if (!view || depth > 48 || !BlockXiaoWeiEnabled()) return;
    @try {
        NSString *cls = NSStringFromClass([view class]);
        if ([cls isEqualToString:@"MainFrameLeftBarView"]) {
            TweakFixClearXiaoWeiLeftBar(view);
        } else if (TweakFixIsXiaoWeiName(cls) && !view.hidden) {
            view.hidden = YES;
        }
    } @catch (NSException *exception) {}
    for (UIView *sub in view.subviews) TweakFixHideXiaoWeiViews(sub, depth + 1);
}

static void TweakFixSweepXiaoWei(void) {
    if (!BlockXiaoWeiEnabled()) return;
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        if (!window.isHidden) TweakFixHideXiaoWeiViews(window, 0);
    }
}

static void TweakFixInstallWxOptHooks(void) {
    static BOOL moreInstalled = NO, sectionInstalled = NO, pushInstalled = NO;
    static BOOL pageInstalled = NO, entryInstalled = NO, clickInstalled = NO;
    static BOOL floatInstalled = NO, leftBarInstalled = NO, timerStarted = NO;
    IMP old = NULL;

    // 「我」页：独立卡包插行
    Class more = objc_getClass("MoreViewController");
    if (more && !moreInstalled) {
        class_addMethod(more, NSSelectorFromString(@"tweakfix_openIndependentCard:"),
                        (IMP)TweakFixOpenIndependentCard, "v@:@");
        old = TweakFixHookOwnMethod(more, NSSelectorFromString(@"addWCMallSection"),
                                    (IMP)TweakFixMoreAddWCMallSection);
        if (old) orig_MoreAddWCMallSection = (void (*)(id, SEL))old;
        old = TweakFixHookOwnMethod(more, @selector(viewWillAppear:),
                                    (IMP)TweakFixMoreViewWillAppear);
        if (old) orig_MoreViewWillAppear = (void (*)(id, SEL, BOOL))old;
        moreInstalled = (orig_MoreAddWCMallSection != NULL || orig_MoreViewWillAppear != NULL);
    }

    // 作品 / 小店行过滤
    Class section = objc_getClass("WCTableViewSectionManager");
    if (section && !sectionInstalled) {
        old = TweakFixHookOwnMethod(section, NSSelectorFromString(@"addCell:"),
                                    (IMP)TweakFixSectionAddCell);
        if (old) orig_SectionAddCell = (void (*)(id, SEL, id))old;
        old = TweakFixHookOwnMethod(section, NSSelectorFromString(@"insertCell:atIndex:"),
                                    (IMP)TweakFixSectionInsertCell);
        if (old) orig_SectionInsertCell = (void (*)(id, SEL, id, NSInteger))old;
        sectionInstalled = (orig_SectionAddCell != NULL && orig_SectionInsertCell != NULL);
    }

    // 小薇页面 push 拦截
    if (!pushInstalled) {
        old = TweakFixHookOwnMethod([UINavigationController class],
                                    @selector(pushViewController:animated:),
                                    (IMP)TweakFixNavPushViewController);
        if (old) orig_NavPushViewController = (void (*)(id, SEL, UIViewController *, BOOL))old;
        pushInstalled = (orig_NavPushViewController != NULL);
    }
    Class page = objc_getClass("ChatBotFlutterVoIPViewController");
    if (page && !pageInstalled) {
        old = TweakFixHookOwnMethod(page, @selector(viewWillAppear:),
                                    (IMP)TweakFixXiaoWeiPageWillAppear);
        if (old) orig_XiaoWeiPageWillAppear = (void (*)(id, SEL, BOOL))old;
        pageInstalled = (orig_XiaoWeiPageWillAppear != NULL);
    }

    // 加号面板「问小微」：数据源跳过 + 点击兜底
    Class entry = objc_getClass("MsgSendOpEntry");
    if (entry && !entryInstalled) {
        Method getter = class_getInstanceMethod(entry, NSSelectorFromString(@"xiaowei"));
        const char *types = getter ? method_getTypeEncoding(getter) : NULL;
        if (types && types[0] == 'B') {
            old = TweakFixHookOwnMethod(entry, NSSelectorFromString(@"xiaowei"),
                                        (IMP)TweakFixMsgSendOpEntryXiaoWei);
            if (old) orig_MsgSendOpEntryXiaoWei = (BOOL (*)(id, SEL))old;
        }
        entryInstalled = (orig_MsgSendOpEntryXiaoWei != NULL);
    }
    Class input = objc_getClass("MMInputToolView");
    if (input && !clickInstalled) {
        old = TweakFixHookOwnMethod(input, NSSelectorFromString(@"onXiaoWeiButtonClicked:"),
                                    (IMP)TweakFixOnXiaoWeiButtonClicked);
        if (old) orig_OnXiaoWeiButtonClicked = (void (*)(id, SEL, id))old;
        clickInstalled = (orig_OnXiaoWeiButtonClicked != NULL);
    }

    // 聊天页小薇浮窗 + 主界面左上角眼睛
    Class base = objc_getClass("BaseMsgContentViewController");
    if (base && !floatInstalled) {
        old = TweakFixHookOwnMethod(base, NSSelectorFromString(@"isAskXiaoweiFloatButtonSceneAllowed"),
                                    (IMP)TweakFixIsAskXiaoweiFloatAllowed);
        if (old) orig_IsAskXiaoweiFloatAllowed = (BOOL (*)(id, SEL))old;
        floatInstalled = (orig_IsAskXiaoweiFloatAllowed != NULL);
    }
    Class leftBar = objc_getClass("MainFrameLeftBarView");
    if (leftBar && !leftBarInstalled) {
        old = TweakFixHookOwnMethod(leftBar, NSSelectorFromString(@"refreshIconImage"),
                                    (IMP)TweakFixRefreshLeftBarIcon);
        if (old) orig_RefreshLeftBarIcon = (void (*)(id, SEL))old;
        leftBarInstalled = (orig_RefreshLeftBarIcon != NULL);
    }

    if (!timerStarted) {
        timerStarted = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            TweakFixSweepXiaoWei();
            [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
                TweakFixSweepXiaoWei();
            }];
        });
    }
    TweakFixLog(@"[TweakFix] WxOpt 移植安装：我页=%d 行过滤=%d push=%d 小薇页=%d 加号=%d 点击=%d 浮窗=%d 左栏=%d",
                moreInstalled, sectionInstalled, pushInstalled, pageInstalled,
                entryInstalled, clickInstalled, floatInstalled, leftBarInstalled);
}

// 卡包首页数据落地前补齐入口（只 hook 目标类自己实现的方法）
static void (*orig_SetMktCardHomePageResponse)(id, SEL, id);

static void TweakFixSetMktCardHomePageResponse(id self, SEL _cmd, id response) {
    @try {
        InjectLegacyTopCells(response);
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 补入口异常：%@", exception.reason);
    }
    orig_SetMktCardHomePageResponse(self, _cmd, response);
}

// 点击合成入口时，打开对应二级页面
static void (*orig_HandleHomePageTopCellClick)(id, SEL, id);

static void TweakFixHandleHomePageTopCellClick(id self, SEL _cmd, id indexPath) {
    @try {
        if (OldCardPageEnabled()) {
            SEL elemSel = NSSelectorFromString(@"getHomePageTopCellElemWithIndexPath:");
            if ([self respondsToSelector:elemSel]) {
                id elem = [self performSelector:elemSel withObject:indexPath];
                NSString *jump = [elem valueForKey:@"cardTopCellJumpUrl"];
                if ([jump isEqualToString:kMemberCardJumpMarker]) {
                    PresentSubPage([self valueForKey:@"delegate"], MemberCardPage());
                    return;
                }
                if ([jump isEqualToString:kCouponJumpMarker]) {
                    PresentSubPage([self valueForKey:@"delegate"], CouponPage());
                    return;
                }
            }
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 入口跳转异常：%@", exception.reason);
    }
    orig_HandleHomePageTopCellClick(self, _cmd, indexPath);
}


// 首页底部那块内嵌“卡券（暂无卡券）”的数据源，开关打开时返回空
static id (*orig_GetHomePageStoreListData)(id, SEL);

static id TweakFixGetHomePageStoreListData(id self, SEL _cmd) {
    if (OldCardPageEnabled()) {
        return nil;
    }
    return orig_GetHomePageStoreListData(self, _cmd);
}

// ============ 强制 CallKit 系统来电 ============
//
// 微信内部有两条来电通道：
//   1) CallKit（CXProvider / CXCallController）—— 系统级来电，可在系统电话界面接听；
//   2) LCK（LiveCommunicationKit）—— App 内顶部浮窗样式。
// 分流判断集中在 VoIPPushKitNotifyService：LCK 侧是 +isVoIPLCKAvailable / -useVoIPLCK /
// -setUseVoIPLCK:，CallKit 侧是 +isCallkitAvailable / +isDeviceCallkitAvailable /
// +getCallkitSwitchFromService / +getIfCanUseCX:isMultiTalk:。
// 开关打开时：LCK 一律不可用，CallKit 一律可用。开关关闭时完全走原生逻辑。

static BOOL (*orig_isVoIPLCKAvailable)(id, SEL);
static BOOL (*orig_useVoIPLCK)(id, SEL);
static void (*orig_setUseVoIPLCK)(id, SEL, BOOL);
static BOOL (*orig_isCallkitAvailable)(id, SEL);
static BOOL (*orig_isDeviceCallkitAvailable)(id, SEL);
static BOOL (*orig_getCallkitSwitchFromService)(id, SEL);
static BOOL (*orig_getIfCanUseCX)(id, SEL, BOOL, BOOL);

static BOOL TweakFixIsVoIPLCKAvailable(id self, SEL _cmd) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] LCK 可用性查询 -> NO（强制 CallKit）");
        return NO;
    }
    return orig_isVoIPLCKAvailable ? orig_isVoIPLCKAvailable(self, _cmd) : YES;
}

static BOOL TweakFixUseVoIPLCK(id self, SEL _cmd) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] useVoIPLCK -> NO（强制 CallKit）");
        return NO;
    }
    return orig_useVoIPLCK ? orig_useVoIPLCK(self, _cmd) : NO;
}

static void TweakFixSetUseVoIPLCK(id self, SEL _cmd, BOOL value) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] setUseVoIPLCK:%d -> 忽略，保持关闭", value);
        return;
    }
    if (orig_setUseVoIPLCK) {
        orig_setUseVoIPLCK(self, _cmd, value);
    }
}

static BOOL TweakFixIsCallkitAvailable(id self, SEL _cmd) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] isCallkitAvailable -> YES（强制 CallKit）");
        return YES;
    }
    return orig_isCallkitAvailable ? orig_isCallkitAvailable(self, _cmd) : NO;
}

static BOOL TweakFixIsDeviceCallkitAvailable(id self, SEL _cmd) {
    if (ForceCallKitEnabled()) {
        return YES;
    }
    return orig_isDeviceCallkitAvailable ? orig_isDeviceCallkitAvailable(self, _cmd) : NO;
}

static BOOL TweakFixGetCallkitSwitchFromService(id self, SEL _cmd) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] getCallkitSwitchFromService -> YES（强制 CallKit）");
        return YES;
    }
    return orig_getCallkitSwitchFromService ? orig_getCallkitSwitchFromService(self, _cmd) : NO;
}

static BOOL TweakFixGetIfCanUseCX(id self, SEL _cmd, BOOL isMultiTalk, BOOL arg2) {
    if (ForceCallKitEnabled()) {
        TweakFixLog(@"[TweakFix] getIfCanUseCX:isMultiTalk: -> YES（强制 CallKit）");
        return YES;
    }
    return orig_getIfCanUseCX ? orig_getIfCanUseCX(self, _cmd, isMultiTalk, arg2) : NO;
}

// ============ 拍一拍 / 群待办 过滤 ============

// ============ 锁屏来电界面的名称 / 图标 ============
//
// CallKit 锁屏来电界面上那行“微信视频 / 微信音频”来自
// CXProviderConfiguration.localizedName，图标来自 iconTemplateImageData。
// 这两个 setter 只有使用 CallKit 的 App（这里就是微信）会调用，所以只影响来电界面本身。

static void (*orig_SetProviderLocalizedName)(id, SEL, id);
static void (*orig_SetProviderIconTemplate)(id, SEL, id);

// 全透明的 1x1 PNG：返回 nil 时 CallKit 会回退去画 App 图标，
// 给一张空图才能让来电界面上的图标真的“没有内容”。
// 直接写死字节，避免用 UIKit 画图（配置对象可能在子线程创建）。
static NSData *TransparentIconData(void) {
    static NSData *data;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        static const unsigned char bytes[] = {
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG 头
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
            0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
            0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
            0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
            0x42, 0x60, 0x82
        };
        data = [NSData dataWithBytes:bytes length:sizeof(bytes)];
    });
    return data;
}

static void TweakFixSetProviderLocalizedName(id self, SEL _cmd, id name) {
    @try {
        NSString *custom = CallKitCustomName();
        if (custom.length > 0) {
            TweakFixLog(@"[TweakFix] 来电名称改为自定义：%@", custom);
            orig_SetProviderLocalizedName(self, _cmd, custom);
            return;
        }
        if (CallKitHideNameEnabled()) {
            TweakFixLog(@"[TweakFix] 来电名称已隐藏（原值：%@）", name);
            orig_SetProviderLocalizedName(self, _cmd, @"");
            return;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 来电名称处理异常：%@", exception.reason);
    }
    orig_SetProviderLocalizedName(self, _cmd, name);
}

static void TweakFixSetProviderIconTemplate(id self, SEL _cmd, id data) {
    if (CallKitHideIconEnabled()) {
        TweakFixLog(@"[TweakFix] 来电图标已替换为透明图");
        orig_SetProviderIconTemplate(self, _cmd, TransparentIconData());
        return;
    }
    TweakFixLog(@"[TweakFix] 来电图标设置（%lu 字节）", (unsigned long)[data length]);
    orig_SetProviderIconTemplate(self, _cmd, data);
}

// 直接改 getter：不管谁在什么时候读配置，都返回我们的值（provider 已创建也有效）
static id (*orig_GetProviderLocalizedName)(id, SEL);
static id (*orig_GetProviderIconTemplate)(id, SEL);

// 把当前设置应用到配置对象上（名称 + 图标）
static void ApplyCallKitConfigToProviderConfiguration(id configuration) {
    if (!configuration) {
        return;
    }
    @try {
        NSString *custom = CallKitCustomName();
        NSString *targetName = nil;
        if (custom.length > 0) {
            targetName = custom;
        } else if (CallKitHideNameEnabled()) {
            targetName = @"";
        }
        if (targetName && orig_SetProviderLocalizedName) {
            orig_SetProviderLocalizedName(configuration, NSSelectorFromString(@"setLocalizedName:"), targetName);
        }
        if (CallKitHideIconEnabled() && orig_SetProviderIconTemplate) {
            orig_SetProviderIconTemplate(configuration, NSSelectorFromString(@"setIconTemplateImageData:"), TransparentIconData());
        }
        NSString *currentName = nil;
        @try {
            currentName = [configuration valueForKey:@"localizedName"];
        } @catch (NSException *exception) {
        }
        TweakFixLog(@"[TweakFix] 新建 CallKit 配置：localizedName=%@，custom=%@，hideName=%@，hideIcon=%@",
              currentName.length > 0 ? currentName : @"（空）",
              custom ?: @"无",
              CallKitHideNameEnabled() ? @"开" : @"关",
              CallKitHideIconEnabled() ? @"开" : @"关");
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 应用 CallKit 配置失败：%@", exception.reason);
    }
}

static id TweakFixGetProviderLocalizedName(id self, SEL _cmd) {
    NSString *custom = CallKitCustomName();
    if (custom.length > 0) {
        TweakFixLog(@"[TweakFix] 读取来电名称 -> 自定义：%@", custom);
        return custom;
    }
    if (CallKitHideNameEnabled()) {
        TweakFixLog(@"[TweakFix] 读取来电名称 -> 空");
        return @"";
    }
    id value = orig_GetProviderLocalizedName ? orig_GetProviderLocalizedName(self, _cmd) : nil;
    TweakFixLog(@"[TweakFix] 读取来电名称 -> 原值：%@", value);
    return value;
}

static id TweakFixGetProviderIconTemplate(id self, SEL _cmd) {
    if (CallKitHideIconEnabled()) {
        TweakFixLog(@"[TweakFix] 读取来电图标 -> 透明图");
        return TransparentIconData();
    }
    return orig_GetProviderIconTemplate ? orig_GetProviderIconTemplate(self, _cmd) : nil;
}

// 记录 CallKit 的来电人名，方便对照锁屏上显示的内容
static void (*orig_SetLocalizedCallerName)(id, SEL, id);

static void TweakFixSetLocalizedCallerName(id self, SEL _cmd, id name) {
    TweakFixLog(@"[TweakFix] CallKit 来电人名：%@", name);
    if ([name isKindOfClass:[NSString class]]) {
        gTweakFixDNDIncomingCallerName = [(NSString *)name copy];
    }
    orig_SetLocalizedCallerName(self, _cmd, name);
}

// 勿扰模式：hook 系统 CallKit 上报来电，延迟走 CXCallController 自动拒接。
static void (*orig_TweakFixReportIncomingCall)(id, SEL, id, id, void (^)(NSError *));

static void TweakFixReportIncomingCall(id self, SEL _cmd, id uuid, id update, void (^completion)(NSError *)) {
    orig_TweakFixReportIncomingCall(self, _cmd, uuid, update, completion);

    if (!CallDNDEnabled()) return;

    if (!gTweakFixDNDIncomingCallerName && [update respondsToSelector:NSSelectorFromString(@"localizedCallerName")]) {
        id name = ((id (*)(id, SEL))objc_msgSend)(update, NSSelectorFromString(@"localizedCallerName"));
        if ([name isKindOfClass:[NSString class]] && [(NSString *)name length] > 0) {
            gTweakFixDNDIncomingCallerName = [(NSString *)name copy];
            TweakFixLog(@"[DND] 从来电 update 补取来电人名：%@", gTweakFixDNDIncomingCallerName);
        }
    }

    TweakFixDNDHandleIncomingUUID(uuid, @"CXProvider");
}

// 微信不会调用 setLocalizedName:，那行“微信音频 / 微信视频”是按空值由系统渲染的，
// 所以这里在创建 CXProvider 时直接改配置对象（在调用原始 init 之前）。
static id (*orig_ProviderInitWithConfiguration)(id, SEL, id);

static id TweakFixProviderInitWithConfiguration(id self, SEL _cmd, id configuration) {
    @try {
        ApplyCallKitConfigToProviderConfiguration(configuration);
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] provider 配置处理异常：%@", exception.reason);
    }
    return orig_ProviderInitWithConfiguration(self, _cmd, configuration);
}

// ============ 忽略 CallKit 回拨微信时的二次确认弹窗 ============
// 微信使用的是 MMTipsViewController，不是 UIAlertController；文案 key 已通过日志确认。
// 这里只在开关打开时，命中 VoiceVoip_Outgoing_Call_Tips_* 后，定位当前弹窗并自动点“继续”。
// 不做全局 UI 弹窗 hook，也不改其它确认框；开关关闭时只是 %orig。
static BOOL TweakFixIsCallKitReconfirmLocalizedKey(NSString *key) {
    if (![key isKindOfClass:[NSString class]]) return NO;
    return [key isEqualToString:@"VoiceVoip_Outgoing_Call_Tips_Content"] ||
           [key isEqualToString:@"VoiceVoip_Outgoing_Call_Tips_Title"] ||
           [key isEqualToString:@"VoiceVoip_Outgoing_Call_Tips_CancelText"] ||
           [key isEqualToString:@"VoiceVoip_Outgoing_Call_Tips_ConfirmText"];
}

static BOOL TweakFixIsMMTipsViewController(id object) {
    if (![object isKindOfClass:[UIViewController class]]) return NO;
    NSString *name = NSStringFromClass([object class]);
    return [name rangeOfString:@"MMTipsViewController"].location != NSNotFound;
}

static NSString *TweakFixConfirmButtonTitle(UIButton *button) {
    NSString *title = button.currentTitle;
    if (title.length == 0) {
        NSAttributedString *attributed = [button attributedTitleForState:UIControlStateNormal];
        title = attributed.string;
    }
    return title;
}

static UIViewController *TweakFixTipsViewControllerForView(UIView *view) {
    UIResponder *responder = view.nextResponder;
    while (responder) {
        if (TweakFixIsMMTipsViewController(responder)) {
            return (UIViewController *)responder;
        }
        responder = responder.nextResponder;
    }
    return nil;
}

static BOOL TweakFixTapConfirmButtonInView(UIView *view, NSMutableSet *visited, UIViewController **outTipsVC) {
    if (!view || [visited containsObject:view]) return NO;
    [visited addObject:view];

    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        if ([[TweakFixConfirmButtonTitle(button) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:@"继续"]) {
            UIViewController *tipsVC = TweakFixTipsViewControllerForView(view);
            if (tipsVC) {
                if (outTipsVC) *outTipsVC = tipsVC;
                [button sendActionsForControlEvents:UIControlEventTouchUpInside];
                return YES;
            }
        }
    }

    for (UIView *subview in view.subviews) {
        if (TweakFixTapConfirmButtonInView(subview, visited, outTipsVC)) return YES;
    }
    return NO;
}

static UIViewController *TweakFixFindTipsViewControllerInVC(UIViewController *vc, NSMutableSet *visited) {
    if (!vc || [visited containsObject:vc]) return nil;
    [visited addObject:vc];

    if (TweakFixIsMMTipsViewController(vc)) return vc;

    UIViewController *found = TweakFixFindTipsViewControllerInVC(vc.presentedViewController, visited);
    if (found) return found;

    if ([vc isKindOfClass:[UINavigationController class]]) {
        found = TweakFixFindTipsViewControllerInVC(((UINavigationController *)vc).visibleViewController, visited);
        if (found) return found;
    }
    if ([vc isKindOfClass:[UITabBarController class]]) {
        found = TweakFixFindTipsViewControllerInVC(((UITabBarController *)vc).selectedViewController, visited);
        if (found) return found;
    }
    for (UIViewController *child in vc.childViewControllers) {
        found = TweakFixFindTipsViewControllerInVC(child, visited);
        if (found) return found;
    }
    return nil;
}

static BOOL TweakFixInvokeConfirmSelector(id target, UIViewController *tipsVC) {
    if (!target || !tipsVC) return NO;
    SEL sel = NSSelectorFromString(@"tipsViewControllerClickConfirmButton:");
    if (![target respondsToSelector:sel]) return NO;

    NSMethodSignature *signature = [target methodSignatureForSelector:sel];
    if (!signature || signature.numberOfArguments < 3) return NO;
    const char *argType = [signature getArgumentTypeAtIndex:2];
    if (!argType || argType[0] != '@') return NO;

    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    [invocation setSelector:sel];
    id argument = tipsVC;
    [invocation setArgument:&argument atIndex:2];
    [invocation invoke];
    return YES;
}

static BOOL TweakFixInvokeConfirmFallback(UIViewController *tipsVC) {
    NSMutableArray *targets = [NSMutableArray array];
    if (tipsVC) [targets addObject:tipsVC];

    id delegate = nil;
    @try {
        delegate = [tipsVC valueForKey:@"delegate"];
    } @catch (NSException *exception) {
        delegate = nil;
    }
    if (delegate) [targets addObject:delegate];

    Class voipClass = NSClassFromString(@"VoipUIManager");
    SEL sharedSel = NSSelectorFromString(@"sharedInstance");
    if ([voipClass respondsToSelector:sharedSel]) {
        id shared = ((id (*)(id, SEL))objc_msgSend)(voipClass, sharedSel);
        if (shared) [targets addObject:shared];
    }

    for (id target in targets) {
        if (TweakFixInvokeConfirmSelector(target, tipsVC)) return YES;
    }
    return NO;
}

static BOOL gCallKitReconfirmDone = NO;
// WeChat localizes all four keys while constructing this one confirmation sheet.
// Once we have seen a key we treat the next MMTipsViewController as the target.
static NSDate *gCallKitReconfirmArmedUntil = nil;

static BOOL TweakFixCallKitReconfirmArmed(void) {
    if (!IgnoreCallKitReconfirmEnabled()) return NO;
    if (!gCallKitReconfirmArmedUntil) return NO;
    return [gCallKitReconfirmArmedUntil timeIntervalSinceNow] > 0;
}

static void TweakFixArmCallKitReconfirm(void) {
    gCallKitReconfirmArmedUntil = [NSDate dateWithTimeIntervalSinceNow:2.0];
}

static void TweakFixDisarmCallKitReconfirm(void) {
    // Do not reset gCallKitReconfirmDone here: callers set it immediately before
    // disarming, and resetting it would allow the same sheet to be handled twice.
    gCallKitReconfirmArmedUntil = nil;
}

static void TweakFixTryAutoConfirmCallKitReconfirm(void) {
    if (!IgnoreCallKitReconfirmEnabled() || gCallKitReconfirmDone) return;

    @try {
        UIApplication *application = [UIApplication sharedApplication];
        NSMutableArray *windows = [NSMutableArray array];
        for (UIWindow *window in application.windows) {
            if (window) [windows addObject:window];
        }

        for (UIWindow *window in windows) {
            UIViewController *tipsVC = nil;
            if (TweakFixTapConfirmButtonInView(window, [NSMutableSet set], &tipsVC)) {
                gCallKitReconfirmDone = YES;
                TweakFixDisarmCallKitReconfirm();
                if (LogEnabled()) TweakFixLog(@"[TweakFix] 二次确认已自动点击“继续”");
                return;
            }
        }

        for (UIWindow *window in windows) {
            UIViewController *tipsVC = TweakFixFindTipsViewControllerInVC(window.rootViewController, [NSMutableSet set]);
            if (tipsVC && TweakFixInvokeConfirmFallback(tipsVC)) {
                gCallKitReconfirmDone = YES;
                TweakFixDisarmCallKitReconfirm();
                if (LogEnabled()) TweakFixLog(@"[TweakFix] 二次确认已调用确认回调");
                return;
            }
        }
    } @catch (NSException *exception) {
        if (LogEnabled()) TweakFixLog(@"[TweakFix] 二次确认自动处理异常：%@", exception.reason);
    }
}

static void TweakFixScheduleAutoConfirmCallKitReconfirm(NSString *key) {
    if (!IgnoreCallKitReconfirmEnabled()) return;
    gCallKitReconfirmDone = NO;

    if (LogEnabled()) TweakFixLog(@"[TweakFix] 二次确认文案命中：%@", key);
    TweakFixArmCallKitReconfirm();
}


// 拍一拍消息的 view model 是 AppPatMessageViewModel；不加入显示列表即等同于不显示
static void (*orig_AddChatViewModel)(id, SEL, id, BOOL);

static void TweakFixAddChatViewModel(id self, SEL _cmd, id viewModel, BOOL addMoreMsg) {
    @try {
        Class patViewModelClass = NSClassFromString(@"AppPatMessageViewModel");
        NSString *vmName = NSStringFromClass([viewModel class]);
        if ([vmName rangeOfString:@"Pat"].location != NSNotFound) {
            TweakFixLog(@"[TweakFix] 消息 view model：%@（addChatViewModel）", vmName);
        }
        if (patViewModelClass && [viewModel isKindOfClass:patViewModelClass]) {
            NSString *chat = nil;
            SEL chatSel = NSSelectorFromString(@"getCurrentChatName");
            if ([self respondsToSelector:chatSel]) {
                chat = [self performSelector:chatSel];
            }
            if (!ShouldShowPatInChat(chat)) {
                TweakFixLog(@"[TweakFix] 已隐藏拍一拍（%@）", chat.length > 0 ? chat : @"未知会话");
                return;
            }
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 拍一拍过滤异常：%@", exception.reason);
    }
    orig_AddChatViewModel(self, _cmd, viewModel, addMoreMsg);
}

// 从消息里取会话名（群聊优先用 @chatroom 那一侧）
static NSString *ChatNameFromMessageWrap(id wrap) {
    if (!wrap) {
        return nil;
    }
    @try {
        NSString *from = [wrap valueForKey:@"m_nsFromUsr"];
        NSString *to = [wrap valueForKey:@"m_nsToUsr"];
        if ([from rangeOfString:@"@chatroom"].location != NSNotFound) {
            return from;
        }
        if ([to rangeOfString:@"@chatroom"].location != NSNotFound) {
            return to;
        }
        return from.length > 0 ? from : to;
    } @catch (NSException *exception) {
    }
    return nil;
}

static BOOL ShouldHidePatForWrap(id wrap) {
    return !ShouldShowPatInChat(ChatNameFromMessageWrap(wrap));
}

// 拍一拍行高置 0：视觉上直接消失，不动消息数据，也不动列表结构
static double (*orig_ChatViewModelRowHeight)(id, SEL);

static double TweakFixChatViewModelRowHeight(id self, SEL _cmd) {
    @try {
        Class patViewModelClass = NSClassFromString(@"AppPatMessageViewModel");
        if (patViewModelClass && [self isKindOfClass:patViewModelClass]) {
            id wrap = [self valueForKey:@"messageWrap"];
            if (ShouldHidePatForWrap(wrap)) {
                TweakFixLog(@"[TweakFix] 拍一拍行高置 0（%@）", ChatNameFromMessageWrap(wrap) ?: @"未知会话");
                return 0.0;
            }
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 拍一拍行高处理异常：%@", exception.reason);
    }
    return orig_ChatViewModelRowHeight(self, _cmd);
}

// 双保险：拍一拍 cell 的内容全部隐藏
static void (*orig_PatCellLayoutContentView)(id, SEL);

static void TweakFixPatCellLayoutContentView(id self, SEL _cmd) {
    orig_PatCellLayoutContentView(self, _cmd);
    @try {
        id viewModel = [self valueForKey:@"viewModel"];
        id wrap = [viewModel valueForKey:@"messageWrap"];
        if (ShouldHidePatForWrap(wrap)) {
            for (UIView *subview in ((UIView *)self).subviews) {
                subview.hidden = YES;
            }
            ((UIView *)self).backgroundColor = [UIColor clearColor];
        }
    } @catch (NSException *exception) {
    }
}

// 群待办顶部列表由 WCGroupUndoneMgr 提供，返回空数组即不显示
static id (*orig_GetUndoneListOfGroup)(id, SEL, id);

static id TweakFixGetUndoneListOfGroup(id self, SEL _cmd, id group) {
    @try {
        NSString *chat = [group isKindOfClass:[NSString class]] ? group : nil;
        if (chat.length == 0 && group) {
            @try {
                chat = [group valueForKey:@"m_nsUsrName"];
            } @catch (NSException *exception) {
            }
        }
        if (!ShouldShowGroupUndoneInChat(chat)) {
            TweakFixLog(@"[TweakFix] 已隐藏群待办列表（%@）", chat.length > 0 ? chat : @"未知群");
            return @[];
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 群待办过滤异常：%@", exception.reason);
    }
    return orig_GetUndoneListOfGroup(self, _cmd, group);
}

// ============ 聊天详情页注入单聊开关 ============


static NSMutableArray *g_chatSwitchHandlers; // 保活 target，避免开关回调时 target 已释放

@interface TweakFixChatSwitchHandler : NSObject
@property (nonatomic, copy) NSString *chat;
@property (nonatomic, copy) NSString *kind; // pat / undone
- (void)switchChanged:(id)sender;
- (void)noopCellTap:(id)sender;
@end

@implementation TweakFixChatSwitchHandler

- (BOOL)switchStateFromSender:(id)sender {
    if ([sender isKindOfClass:[UISwitch class]]) {
        return [(UISwitch *)sender isOn];
    }
    for (NSString *key in @[@"accessoryView", @"switchView", @"m_switch", @"switchControl", @"m_switchView", @"valueView"]) {
        @try {
            id value = [sender valueForKey:key];
            if ([value isKindOfClass:[UISwitch class]]) {
                return [(UISwitch *)value isOn];
            }
        } @catch (NSException *exception) {
        }
    }
    BOOL current = [self.kind isEqualToString:@"pat"] ? ShouldShowPatInChat(self.chat) : ShouldShowGroupUndoneInChat(self.chat);
    return !current;
}

- (void)switchChanged:(id)sender {
    BOOL on = [self switchStateFromSender:sender];
    BOOL isPat = [self.kind isEqualToString:@"pat"];
    if (isPat) {
        SetPatShownInChat(self.chat, on);
    } else {
        SetGroupUndoneShownInChat(self.chat, on);
    }
    TweakFixLog(@"[TweakFix] %@：%@ -> %@", self.chat, isPat ? @"显示拍一拍" : @"显示群待办", on ? @"开" : @"关");
}

- (void)noopCellTap:(id)sender {
}

@end

static NSString *ChatNameFromInfoVC(UIViewController *vc) {
    for (NSString *key in @[@"m_chatRoomContact", @"m_contact", @"m_chatContact", @"m_oContactInfoAssist"]) {
        @try {
            id value = [vc valueForKey:key];
            if (!value) {
                continue;
            }
            NSString *name = [value valueForKey:@"m_nsUsrName"];
            if (name.length > 0) {
                return name;
            }
            id contact = [value valueForKey:@"m_contact"];
            name = [contact valueForKey:@"m_nsUsrName"];
            if (name.length > 0) {
                return name;
            }
        } @catch (NSException *exception) {
        }
    }
    return nil;
}

static id FindTableManager(UIViewController *vc) {
    Class managerClass = NSClassFromString(@"WCTableViewManager");
    if (!managerClass) {
        return nil;
    }
    for (NSString *key in @[@"m_tableViewInfo", @"m_tableViewManager", @"m_oContactInfoAssist", @"m_tableView"]) {
        @try {
            id value = [vc valueForKey:key];
            if (!value) {
                continue;
            }
            if ([value isKindOfClass:managerClass]) {
                return value;
            }
            for (NSString *subKey in @[@"m_tableViewInfo", @"m_tableViewManager"]) {
                @try {
                    id inner = [value valueForKey:subKey];
                    if ([inner isKindOfClass:managerClass]) {
                        return inner;
                    }
                } @catch (NSException *exception) {
                }
            }
        } @catch (NSException *exception) {
        }
    }
    return nil;
}

// ============ 群聊详情页：在“查找聊天内容”下面插入开关 ============
//
// 只在对应全局开关打开时才显示对应行：
//   全局屏蔽拍一拍 → “显示拍一拍”
//   全局屏蔽群待办 → “显示群待办”
// 不加分组标题，直接插到“查找聊天内容”这一行下面，
// 不新增分组，避免改变微信内部缓存的 section 索引。

static NSString *const kPatSwitchTitle = @"显示拍一拍";
static NSString *const kUndoneSwitchTitle = @"显示群待办";
static NSArray *SectionCells(id section) {
    @try {
        SEL sel = NSSelectorFromString(@"getAllCells");
        if ([section respondsToSelector:sel]) {
            id cells = [section performSelector:sel];
            if ([cells isKindOfClass:[NSArray class]]) {
                return cells;
            }
        }
    } @catch (NSException *exception) {
    }
    return @[];
}

static NSString *CellTitle(id cellManager) {
    @try {
        id config = [cellManager performSelector:NSSelectorFromString(@"cellConfig")];
        if (!config) {
            return nil;
        }
        for (NSString *key in @[@"title", @"titleAttributed", @"hintText"]) {
            @try {
                id value = [config valueForKey:key];
                if ([value isKindOfClass:[NSString class]]) {
                    return value;
                }
                if ([value isKindOfClass:[NSAttributedString class]]) {
                    return [(NSAttributedString *)value string];
                }
            } @catch (NSException *exception) {
            }
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

static id MakeChatSwitchCell(Class cellClass, NSString *chat, NSString *kind, NSString *title) {
    if (g_chatSwitchHandlers == nil) {
        g_chatSwitchHandlers = [NSMutableArray array];
    }
    TweakFixChatSwitchHandler *handler = [[TweakFixChatSwitchHandler alloc] init];
    handler.chat = chat;
    handler.kind = kind;
    [g_chatSwitchHandlers addObject:handler];
    BOOL on = [kind isEqualToString:@"pat"] ? ShouldShowPatInChat(chat) : ShouldShowGroupUndoneInChat(chat);
    return ((id (*)(id, SEL, SEL, id, id, BOOL))objc_msgSend)(cellClass,
                NSSelectorFromString(@"switchCellForSel:target:title:on:"),
                NSSelectorFromString(@"switchChanged:"), handler, title, on);
}

// 每次群聊详情页出现时同步一次：全局开关开了才显示对应行


// ============ 群聊详情页：末尾新增“插件”分组 ============
//
// 只做一件事：在群聊详情页的表格末尾追加一个“插件”分组，
// 里面按全局开关显示“显示拍一拍 / 显示群待办”。
// 绝不改动微信自己的分组和单元格——之前用 removeCellAt:/insertCell:At:
// 去改微信已有分组，会导致进聊天信息就闪退。

static NSString *const kChatSectionHeader = @"插件";

static NSArray *TableSections(id tableManager) {
    @try {
        SEL sectionsSel = NSSelectorFromString(@"getAllSections");
        if ([tableManager respondsToSelector:sectionsSel]) {
            id sections = [tableManager performSelector:sectionsSel];
            if ([sections isKindOfClass:[NSArray class]]) {
                return sections;
            }
        }
    } @catch (NSException *exception) {
    }
    return @[];
}

// 我们自己加的分组（表头是“插件”）
static NSInteger PluginSectionIndex(id tableManager) {
    NSArray *sections = TableSections(tableManager);
    for (NSInteger i = (NSInteger)sections.count - 1; i >= 0; i--) {
        @try {
            id header = [sections[(NSUInteger)i] performSelector:NSSelectorFromString(@"getHeaderView")];
            NSString *text = nil;
            if ([header isKindOfClass:[NSString class]]) {
                text = header;
            } else if (header) {
                text = [header valueForKey:@"text"];
            }
            if ([text isEqualToString:kChatSectionHeader]) {
                return i;
            }
        } @catch (NSException *exception) {
        }
    }
    return -1;
}

static void LogGroupInfoRowTitles(id tableManager, NSString *chat) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (id section in TableSections(tableManager)) {
        for (id cell in SectionCells(section)) {
            NSString *title = CellTitle(cell);
            if (title.length > 0) {
                [titles addObject:title];
            }
            if (titles.count >= 60) {
                break;
            }
        }
        if (titles.count >= 60) {
            break;
        }
    }
    TweakFixLog(@"[TweakFix] 群聊详情（%@）现有行：%@", chat, [titles componentsJoinedByString:@" | "]);
}

static NSArray<NSArray<NSString *> *> *WantedChatSwitchRows(void) {
    NSMutableArray<NSArray<NSString *> *> *wanted = [NSMutableArray array];
    if (GlobalBlockPat()) {
        [wanted addObject:@[ @"pat", kPatSwitchTitle ]];
    }
    if (GlobalBlockGroupUndone()) {
        [wanted addObject:@[ @"undone", kUndoneSwitchTitle ]];
    }
    return wanted;
}

// 每次进入群聊详情页同步一次：只操作我们自己那个“插件”分组
static void SyncGroupChatSwitchRows(UIViewController *vc) {
    @try {
        NSString *chat = ChatNameFromInfoVC(vc);
        if (chat.length == 0) {
            return;
        }
        id tableManager = FindTableManager(vc);
        if (!tableManager) {
            TweakFixLog(@"[TweakFix] 群聊详情（%@）：没找到表格管理器", chat);
            return;
        }
        Class sectionClass = NSClassFromString(@"WCTableViewSectionManager");
        Class cellClass = NSClassFromString(@"WCTableViewCellManager");
        if (!sectionClass || !cellClass) {
            return;
        }

        NSArray<NSArray<NSString *> *> *wanted = WantedChatSwitchRows();
        NSInteger existing = PluginSectionIndex(tableManager);

        // 已经是我们想要的状态就不要再动表格（减少改动次数，降低出问题概率）
        if (existing >= 0) {
            NSArray *cells = SectionCells(TableSections(tableManager)[(NSUInteger)existing]);
            BOOL same = (cells.count == wanted.count);
            for (NSUInteger i = 0; same && i < wanted.count; i++) {
                same = [CellTitle(cells[i]) isEqualToString:wanted[i][1]];
            }
            if (same) {
                return;
            }
            ((void (*)(id, SEL, unsigned int))objc_msgSend)(tableManager,
                NSSelectorFromString(@"removeSectionAt:"), (unsigned int)existing);
        }

        if (wanted.count == 0) {
            if (existing >= 0) {
                ((void (*)(id, SEL))objc_msgSend)(tableManager, NSSelectorFromString(@"reloadTableView"));
            }
            return;
        }

        id section = ((id (*)(id, SEL, id))objc_msgSend)(sectionClass,
                                                         NSSelectorFromString(@"sectionWithHeader:"),
                                                         kChatSectionHeader);
        if (!section) {
            return;
        }
        BOOL added = NO;
        for (NSArray<NSString *> *item in wanted) {
            id cell = MakeChatSwitchCell(cellClass, chat, item[0], item[1]);
            if (!cell) {
                continue;
            }
            ((void (*)(id, SEL, id))objc_msgSend)(section, NSSelectorFromString(@"addCell:"), cell);
            added = YES;
        }
        if (!added) {
            TweakFixLog(@"[TweakFix] 群聊详情（%@）：开关行创建失败", chat);
            LogGroupInfoRowTitles(tableManager, chat);
            return;
        }
        // 插在最后一个分组（“退出群聊”）之前，而不是加到最末尾
        NSArray *sections = TableSections(tableManager);
        NSInteger insertIndex = (NSInteger)sections.count - 1;
        if (insertIndex < 0) {
            insertIndex = 0;
        }
        ((void (*)(id, SEL, id, unsigned int))objc_msgSend)(tableManager,
            NSSelectorFromString(@"insertSection:At:"), section, (unsigned int)insertIndex);
        ((void (*)(id, SEL))objc_msgSend)(tableManager, NSSelectorFromString(@"reloadTableView"));
        TweakFixLog(@"[TweakFix] 群聊详情（%@）已在“退出群聊”前插入“%@”分组（第 %ld 组），共 %lu 行",
              chat, kChatSectionHeader, (long)insertIndex, (unsigned long)wanted.count);
    } @catch (NSException *exception) {
        TweakFixLog(@"[TweakFix] 群聊详情页同步开关失败：%@", exception.reason);
    }
}

static void (*orig_ChatRoomInfoViewDidAppear)(id, SEL, BOOL);

static void TweakFixChatRoomInfoViewDidAppear(id self, SEL _cmd, BOOL animated) {
    orig_ChatRoomInfoViewDidAppear(self, _cmd, animated);
    UIViewController *vc = (UIViewController *)self;
    // 等这次出现转场跑完再改表格，避免在动画/刷新过程中动分组
    dispatch_async(dispatch_get_main_queue(), ^{
        if (vc.viewIfLoaded.window) {
            SyncGroupChatSwitchRows(vc);
        }
    });
}

// 语音上传失败诊断：把微信内部错误码写进 trace
static void TweakFixVoiceUploadTaskFail(id self, SEL _cmd, id task) {
    TweakFixNoteSend(@"语音上传任务失败：%@", task);
}

static void TweakFixVoiceSendError(id self, SEL _cmd, id wrap, unsigned int errNo) {
    TweakFixNoteSend(@"语音发送错误码：%u", errNo);
}

static void TweakFixVoiceSendFail(id self, SEL _cmd) {
    NSArray *stack = [NSThread callStackSymbols];
    NSUInteger limit = MIN(stack.count, (NSUInteger)10);
    NSMutableString *frames = [NSMutableString string];
    for (NSUInteger i = 1; i < limit; i++) {
        [frames appendFormat:@" | %@", stack[i]];
    }
    TweakFixVoiceDiag(@"语音消息被标记发送失败，调用栈：%@", frames);
}

static void TweakFixVoiceProgress(id self, SEL _cmd, id wrap, id progress, id total) {
    TweakFixVoiceDiag(@"语音上传进度 progress=%@ total=%@", progress, total);
}

static void TweakFixVoiceTaskFinish(id self, SEL _cmd, id task, id uploadTask) {
    TweakFixVoiceDiag(@"语音上传完成：%@ / %@", task, uploadTask);
}

static IMP orig_VoiceProgress = NULL;
static IMP orig_VoiceTaskFinish = NULL;

static IMP orig_VoiceUploadTaskFail = NULL;
static IMP orig_VoiceSendError = NULL;
static IMP orig_VoiceSendFail = NULL;

// 原生语音校准：用户手动发一条语音时，把 wrap 的真实字段打出来
static void TweakFixLogVoiceWrap(NSString *tag, id wrap) {
    if (!wrap) return;
    @try {
        unsigned int msgType = TweakFixGetUInt(wrap, @"m_uiMessageType");
        unsigned int localID = TweakFixGetUInt(wrap, @"m_uiMesLocalID");
        unsigned int voiceTime = TweakFixGetUInt(wrap, @"m_uiVoiceTime");
        unsigned int voiceFormat = TweakFixGetUInt(wrap, @"m_uiVoiceFormat");
        unsigned int endFlag = TweakFixGetUInt(wrap, @"m_uiVoiceEndFlag");
        unsigned int cancelFlag = TweakFixGetUInt(wrap, @"m_uiVoiceCancelFlag");
        NSData *voiceData = TweakFixGetObject(wrap, @"m_dtVoice");
        NSString *content = TweakFixGetObject(wrap, @"m_nsContent");
        TweakFixVoiceDiag(@"%@ type=%u localID=%u time=%u fmt=%u end=%u cancel=%u dt=%lu content=%@",
                    tag, msgType, localID, voiceTime, voiceFormat, endFlag, cancelFlag,
                    (unsigned long)voiceData.length,
                    content.length > 80 ? [content substringToIndex:80] : (content ?: @""));
    } @catch (NSException *exception) {
        TweakFixVoiceDiag(@"%@ 读取 wrap 字段异常", tag);
    }
}

static BOOL (*orig_SaveMesVoice)(id, SEL, id, id) = NULL;
static BOOL TweakFixSaveMesVoice(id self, SEL _cmd, id usr, id wrap) {
    TweakFixLogVoiceWrap(@"原生语音保存", wrap);
    return orig_SaveMesVoice ? orig_SaveMesVoice(self, _cmd, usr, wrap) : YES;
}

static void (*orig_AddMsgVoice)(id, SEL, id, id) = NULL;
static void TweakFixAddMsgVoice(id self, SEL _cmd, id usr, id wrap) {
    @try {
        if (TweakFixGetUInt(wrap, @"m_uiMessageType") == 34) {
            TweakFixLogVoiceWrap(@"AddMsg语音", wrap);
        }
    } @catch (NSException *exception) {}
    if (orig_AddMsgVoice) orig_AddMsgVoice(self, _cmd, usr, wrap);
}

static BOOL (*orig_PrepareSend)(id, SEL, id) = NULL;
static BOOL TweakFixPrepareSend(id self, SEL _cmd, id wrap) {
    @try { TweakFixLogVoiceWrap(@"prepareSend", wrap); } @catch (NSException *exception) {}
    return orig_PrepareSend ? orig_PrepareSend(self, _cmd, wrap) : YES;
}

static BOOL (*orig_AudioAddMessageToDB)(id, SEL, id) = NULL;
static BOOL TweakFixAudioAddMessageToDB(id self, SEL _cmd, id wrap) {
    @try { TweakFixLogVoiceWrap(@"音频入库", wrap); } @catch (NSException *exception) {}
    return orig_AudioAddMessageToDB ? orig_AudioAddMessageToDB(self, _cmd, wrap) : YES;
}

static void (*orig_AddRecordMsg)(id, SEL, id, id) = NULL;
static void TweakFixAddRecordMsg(id self, SEL _cmd, id usr, id wrap) {
    TweakFixLogVoiceWrap(@"原生语音创建", wrap);
    if (orig_AddRecordMsg) orig_AddRecordMsg(self, _cmd, usr, wrap);
}

static void (*orig_TweakFixOnRevokeMsg)(id, SEL, id) = NULL;
static void TweakFixRevokeDumpTarget(id msgWrap);
static void TweakFixRevokeDumpRuntimeContext(id self);
static void (*orig_TweakFixClickEditRevokeContent)(id, SEL, id) = NULL;
static void (*orig_TweakFixClickEditRevokeContentSysMsg)(id, SEL, id) = NULL;

static BOOL TweakFixRevokeWrapMatchesIDs(id wrap, NSString *msgid, NSString *newmsgid) {
    if (!wrap) return NO;
    NSArray<NSString *> *fields = @[@"m_nsMsgSvrId", @"m_nsMsgSvrID", @"m_ui64MesSvrID", @"m_ui64MesSvrId"];
    for (NSString *field in fields) {
        NSString *value = TweakFixIdStringFromObject(wrap, field);
        if (value.length == 0) continue;
        if (msgid.length > 0 && [value isEqualToString:msgid]) return YES;
        if (newmsgid.length > 0 && [value isEqualToString:newmsgid]) return YES;
    }
    return NO;
}

static BOOL TweakFixHandleRevokeTipClick(id vc, SEL cmd, id sender) {
    if (!BlockRevokeEnabled()) return NO;
    if (!vc || ![vc respondsToSelector:NSSelectorFromString(@"reloadNodeWithMessageWrap:WithTryScroll:ReloadAll:")]) return NO;

    @try {
        id logic = gTweakFixLastLogicController;
        if (!logic) {
            TweakFixLog(@"[Revoke][Jump] 点击提示但无最近聊天逻辑控制器");
            return NO;
        }
        if (![logic respondsToSelector:NSSelectorFromString(@"GetMessageArray")]) {
            TweakFixLog(@"[Revoke][Jump] 逻辑控制器不响应 GetMessageArray：%@", NSStringFromClass([logic class]) ?: @"?");
            return NO;
        }

        NSArray *messages = ((id (*)(id, SEL))objc_msgSend)(logic, NSSelectorFromString(@"GetMessageArray"));
        if (![messages isKindOfClass:[NSArray class]] || messages.count == 0) {
            TweakFixLog(@"[Revoke][Jump] GetMessageArray 为空");
            return NO;
        }

        [gTweakFixRevokeJumpLock lock];
        NSArray<NSDictionary *> *entries = [gTweakFixRevokeJumpEntries copy];
        [gTweakFixRevokeJumpLock unlock];
        if (entries.count == 0) {
            TweakFixLog(@"[Revoke][Jump] 没有可跳转的撤回记录");
            return NO;
        }

        for (NSDictionary *entry in entries) {
            NSString *msgid = entry[@"msgid"] ?: @"";
            NSString *newmsgid = entry[@"newmsgid"] ?: @"";
            NSString *session = entry[@"session"] ?: @"";

            id targetWrap = nil;
            for (id wrap in [messages reverseObjectEnumerator]) {
                NSInteger msgType = TweakFixIntegerFromObject(wrap, @"m_uiMessageType");
                if (msgType == 10002) continue;
                if (TweakFixRevokeWrapMatchesIDs(wrap, msgid, newmsgid)) {
                    targetWrap = wrap;
                    break;
                }
            }
            if (!targetWrap) {
                TweakFixLog(@"[Revoke][Jump] 未找到原消息行 session=%@ msgid=%@ newmsgid=%@", session ?: @"(empty)", msgid ?: @"(empty)", newmsgid ?: @"(empty)");
                continue;
            }

            id jumpWrap = targetWrap;
            dispatch_async(dispatch_get_main_queue(), ^{
                @try {
                    ((void (*)(id, SEL, id, int, int))objc_msgSend)(
                        vc,
                        NSSelectorFromString(@"reloadNodeWithMessageWrap:WithTryScroll:ReloadAll:"),
                        jumpWrap,
                        2,
                        0
                    );
                    TweakFixLog(@"[Revoke][Jump] 点击撤回提示，定位到原消息 session=%@ msgid=%@ newmsgid=%@ wrap=%@",
                                session ?: @"(empty)", msgid ?: @"(empty)", newmsgid ?: @"(empty)", NSStringFromClass([jumpWrap class]) ?: @"?");
                } @catch (NSException *exception) {
                    TweakFixLog(@"[Revoke][Jump] 定位调用异常：%@", exception.reason);
                }
            });
            return YES;
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[Revoke][Jump] 点击处理异常：%@", exception.reason);
    }
    return NO;
}

static void TweakFixClickEditRevokeContent(id self, SEL _cmd, id sender) {
    if (TweakFixHandleRevokeTipClick(self, _cmd, sender)) return;
    if (orig_TweakFixClickEditRevokeContent) {
        orig_TweakFixClickEditRevokeContent(self, _cmd, sender);
    }
}

static void TweakFixClickEditRevokeContentSysMsg(id self, SEL _cmd, id sender) {
    if (TweakFixHandleRevokeTipClick(self, _cmd, sender)) return;
    if (orig_TweakFixClickEditRevokeContentSysMsg) {
        orig_TweakFixClickEditRevokeContentSysMsg(self, _cmd, sender);
    }
}

static void TweakFixOnRevokeMsg(id self, SEL _cmd, id msgWrap) {
    TweakFixLog(@"[Revoke] 命中 MessageRevokeMgr onRevokeMsg:");
    @try {
        TweakFixRevokeDumpTarget(msgWrap);
    } @catch (NSException *exception) {
        TweakFixLog(@"[Revoke][Diag] 字段读取异常：%@", exception.reason);
    }
    @try {
        TweakFixRevokeDumpRuntimeContext(self);
    } @catch (NSException *exception) {
        TweakFixLog(@"[Revoke][Diag] 方法列表读取异常：%@", exception.reason);
    }
    @try {
        TweakFixHandleRevokeMessage(msgWrap);
        TweakFixRegisterRevokeDeleteProtection(msgWrap);
        TweakFixRegisterRevokeJumpEntry(msgWrap);
    } @catch (NSException *exception) {
        TweakFixLog(@"[Revoke] hook 异常：%@", exception.reason);
    }

    if (orig_TweakFixOnRevokeMsg) {
        TweakFixLog(@"[Revoke] 调用原始 onRevokeMsg:");
        orig_TweakFixOnRevokeMsg(self, _cmd, msgWrap);
    } else {
        TweakFixLog(@"[Revoke] 原始 onRevokeMsg 为空，未调用");
    }
}

static void (*orig_TweakFixAsyncOnDelMsg)(id, SEL, id, id) = NULL;
static void TweakFixAsyncOnDelMsg(id self, SEL _cmd, id usr, id wrap) {
    if (TweakFixRevokeShouldProtectDelete(wrap, usr, @"AsyncOnDelMsg:MsgWrap:")) return;
    if (orig_TweakFixAsyncOnDelMsg) orig_TweakFixAsyncOnDelMsg(self, _cmd, usr, wrap);
}

static void (*orig_TweakFixDelMsg)(id, SEL, id, id) = NULL;
static void TweakFixDelMsg(id self, SEL _cmd, id usr, id wrap) {
    if (TweakFixRevokeShouldProtectDelete(wrap, usr, @"DelMsg:MsgWrap:")) return;
    if (orig_TweakFixDelMsg) orig_TweakFixDelMsg(self, _cmd, usr, wrap);
}

static void (*orig_TweakFixDelMsgMsgListDelAll)(id, SEL, id, id, BOOL) = NULL;
static void TweakFixDelMsgMsgListDelAll(id self, SEL _cmd, id usr, id list, BOOL delAll) {
    if (!BlockRevokeEnabled() || ![list isKindOfClass:[NSArray class]]) {
        if (orig_TweakFixDelMsgMsgListDelAll) orig_TweakFixDelMsgMsgListDelAll(self, _cmd, usr, list, delAll);
        return;
    }
    NSMutableArray *remaining = [NSMutableArray array];
    for (id wrap in (NSArray *)list) {
        if (TweakFixRevokeShouldProtectDelete(wrap, usr, @"DelMsg:MsgList:DelAll:")) continue;
        [remaining addObject:wrap];
    }
    if (remaining.count == ((NSArray *)list).count) {
        if (orig_TweakFixDelMsgMsgListDelAll) orig_TweakFixDelMsgMsgListDelAll(self, _cmd, usr, list, delAll);
        return;
    }
    if (remaining.count == 0) {
        TweakFixLog(@"[Revoke] 已阻止列表全量删除：DelMsg:MsgList:DelAll:");
        return;
    }
    TweakFixLog(@"[Revoke] 过滤受保护消息后继续删除：selector=DelMsg:MsgList:DelAll: remaining=%lu/%lu",
                (unsigned long)remaining.count, (unsigned long)((NSArray *)list).count);
    if (orig_TweakFixDelMsgMsgListDelAll) orig_TweakFixDelMsgMsgListDelAll(self, _cmd, usr, remaining, delAll);
}

static void (*orig_TweakFixDelMsgMsgList)(id, SEL, id, id) = NULL;
static void TweakFixDelMsgMsgList(id self, SEL _cmd, id usr, id list) {
    if (!BlockRevokeEnabled() || ![list isKindOfClass:[NSArray class]]) {
        if (orig_TweakFixDelMsgMsgList) orig_TweakFixDelMsgMsgList(self, _cmd, usr, list);
        return;
    }
    NSMutableArray *remaining = [NSMutableArray array];
    for (id wrap in (NSArray *)list) {
        if (TweakFixRevokeShouldProtectDelete(wrap, usr, @"DelMsg:MsgList:")) continue;
        [remaining addObject:wrap];
    }
    if (remaining.count == ((NSArray *)list).count) {
        if (orig_TweakFixDelMsgMsgList) orig_TweakFixDelMsgMsgList(self, _cmd, usr, list);
        return;
    }
    if (remaining.count == 0) {
        TweakFixLog(@"[Revoke] 已阻止列表删除：DelMsg:MsgList:");
        return;
    }
    TweakFixLog(@"[Revoke] 过滤受保护消息后继续删除：selector=DelMsg:MsgList: remaining=%lu/%lu",
                (unsigned long)remaining.count, (unsigned long)((NSArray *)list).count);
    if (orig_TweakFixDelMsgMsgList) orig_TweakFixDelMsgMsgList(self, _cmd, usr, remaining);
}

static NSString *TweakFixRevokeReadableObject(id object) {
    if (!object) return @"(nil)";
    if ([object isKindOfClass:[NSString class]]) return object;
    if ([object isKindOfClass:[NSNumber class]]) return [(NSNumber *)object stringValue];
    return NSStringFromClass([object class]) ?: @"(object)";
}

// 只读诊断：确认当前微信版本撤回走到的真实 selector 与 msgWrap 身份字段。
// 不修改任何字段、不新增 hook，避免影响现有撤回提示逻辑。
static void TweakFixRevokeDumpTarget(id msgWrap) {
    if (!msgWrap) {
        TweakFixLog(@"[Revoke][Diag] msgWrap=nil");
        return;
    }

    NSArray<NSString *> *objectFields = @[
        @"m_nsToUsr", @"m_nsFromUsr", @"m_nsRealChatUsr", @"m_nsChatRoomUserName",
        @"m_nsMsgSvrId", @"m_nsMsgSvrID", @"m_nsContent"
    ];
    for (NSString *field in objectFields) {
        id value = TweakFixGetObject(msgWrap, field);
        if ([value isKindOfClass:[NSString class]]) {
            NSString *text = (NSString *)value;
            if (text.length > 160) text = [[text substringToIndex:160] stringByAppendingString:@"...(truncated)"];
            TweakFixLog(@"[Revoke][Diag] %@=%@", field, text.length > 0 ? text : @"(empty)");
        } else if (value) {
            TweakFixLog(@"[Revoke][Diag] %@<%@>=%@", field, NSStringFromClass([value class]) ?: @"?", TweakFixRevokeReadableObject(value));
        } else {
            TweakFixLog(@"[Revoke][Diag] %@=(nil/none)", field);
        }
    }

    NSArray<NSString *> *uintFields = @[
        @"m_uiMesLocalID", @"m_ui64MesSvrID", @"m_ui64MesSvrId", @"m_uiMessageType"
    ];
    for (NSString *field in uintFields) {
        NSInteger number = TweakFixIntegerFromObject(msgWrap, field);
        TweakFixLog(@"[Revoke][Diag] %@=%ld", field, (long)number);
    }
}

static BOOL TweakFixRevokeIsInterestingSelector(NSString *name) {
    if (name.length == 0) return NO;
    NSArray<NSString *> *keywords = @[
        @"evoke", @"Revoke", @"revoke",
        @"DelMsg", @"delMsg", @"DeleteMsg", @"deleteMsg",
        @"RemoveMsg", @"removeMsg", @"Delete", @"delete",
        @"Remove", @"remove", @"Clear", @"clear",
        @"replace", @"Replace", @"Batch", @"batch",
        @"Del", @"del"
    ];
    for (NSString *keyword in keywords) {
        if ([name rangeOfString:keyword].location != NSNotFound) return YES;
    }
    return NO;
}

static void TweakFixRevokeDumpMethodList(Class cls, NSString *label) {
    if (!cls) {
        TweakFixLog(@"[Revoke][Diag] %@ class 不存在", label ?: @"(unknown)");
        return;
    }

    NSMutableArray<NSString *> *interesting = [NSMutableArray array];
    Class current = cls;
    while (current) {
        NSString *currentName = NSStringFromClass(current) ?: @"?";
        unsigned int count = 0;
        Method *methods = class_copyMethodList(current, &count);
        NSMutableArray<NSString *> *own = [NSMutableArray array];
        if (methods) {
            for (unsigned int i = 0; i < count; i++) {
                SEL sel = method_getName(methods[i]);
                NSString *name = NSStringFromSelector(sel) ?: @"";
                if (!TweakFixRevokeIsInterestingSelector(name)) continue;
                const char *encoding = method_getTypeEncoding(methods[i]) ?: "?";
                [own addObject:[NSString stringWithFormat:@"%@ %s", name, encoding]];
            }
            free(methods);
        }
        [interesting addObject:[NSString stringWithFormat:@"--- %@ (%lu)", currentName, (unsigned long)own.count]];
        [interesting addObjectsFromArray:own];
        current = class_getSuperclass(current);
        if (current == [NSObject class]) {
            [interesting addObject:@"--- NSObject (skip)"];
            break;
        }
    }
    TweakFixLog(@"[Revoke][Diag] %@(%@) 继承链候选方法：", label ?: @"(unknown)", NSStringFromClass(cls) ?: @"?");
    for (NSString *line in interesting) {
        TweakFixLog(@"[Revoke][Diag]   %@", line);
    }
}

static void TweakFixRevokeDumpRuntimeContext(id self) {
    NSMutableArray<Class> *classes = [NSMutableArray array];
    if (self) [classes addObject:object_getClass(self)];
    [classes addObject:NSClassFromString(@"MessageRevokeMgr")];
    [classes addObject:NSClassFromString(@"CMessageMgr")];
    [classes addObject:NSClassFromString(@"MessageMgr")];
    [classes addObject:NSClassFromString(@"MsgMgr")];

    id msgMgr = TweakFixService(@"CMessageMgr");
    if (msgMgr) [classes addObject:object_getClass(msgMgr)];

    NSMutableArray<Class> *unique = [NSMutableArray array];
    for (Class cls in classes) {
        if (!cls || [unique containsObject:cls]) continue;
        [unique addObject:cls];
    }

    TweakFixLog(@"[Revoke][Diag] === 命中时方法列表开始 ===");
    NSUInteger index = 0;
    for (Class cls in unique) {
        TweakFixRevokeDumpMethodList(cls, [NSString stringWithFormat:@"class#%lu", (unsigned long)index++]);
    }
    TweakFixLog(@"[Revoke][Diag] === 命中时方法列表结束 ===");
}

static void TweakFixInstallRevokeHooks(void) {
    Class revokeCls = objc_getClass("MessageRevokeMgr");
    if (revokeCls) {
        SEL revokeSel = NSSelectorFromString(@"onRevokeMsg:");
        if (ClassImplementsMethod(revokeCls, revokeSel)) {
            MSHookMessageEx(revokeCls, revokeSel, (IMP)&TweakFixOnRevokeMsg, (IMP *)&orig_TweakFixOnRevokeMsg);
            TweakFixLog(@"[Revoke] 已 hook MessageRevokeMgr onRevokeMsg:");
        } else {
            TweakFixLog(@"[Revoke] MessageRevokeMgr 不实现 onRevokeMsg:，跳过安装");
        }
    } else {
        TweakFixLog(@"[Revoke] MessageRevokeMgr 不存在，跳过安装");
    }

    Class msgCls = objc_getClass("CMessageMgr");
    if (msgCls) {
        SEL asyncDelSel = NSSelectorFromString(@"AsyncOnDelMsg:MsgWrap:");
        if (ClassImplementsMethod(msgCls, asyncDelSel)) {
            MSHookMessageEx(msgCls, asyncDelSel, (IMP)&TweakFixAsyncOnDelMsg, (IMP *)&orig_TweakFixAsyncOnDelMsg);
            TweakFixLog(@"[Revoke] 已 hook CMessageMgr AsyncOnDelMsg:MsgWrap:");
        }
        SEL delSel = NSSelectorFromString(@"DelMsg:MsgWrap:");
        if (ClassImplementsMethod(msgCls, delSel)) {
            MSHookMessageEx(msgCls, delSel, (IMP)&TweakFixDelMsg, (IMP *)&orig_TweakFixDelMsg);
            TweakFixLog(@"[Revoke] 已 hook CMessageMgr DelMsg:MsgWrap:");
        }
        SEL delListDelAllSel = NSSelectorFromString(@"DelMsg:MsgList:DelAll:");
        if (ClassImplementsMethod(msgCls, delListDelAllSel)) {
            MSHookMessageEx(msgCls, delListDelAllSel, (IMP)&TweakFixDelMsgMsgListDelAll, (IMP *)&orig_TweakFixDelMsgMsgListDelAll);
            TweakFixLog(@"[Revoke] 已 hook CMessageMgr DelMsg:MsgList:DelAll:");
        }
        SEL delListSel = NSSelectorFromString(@"DelMsg:MsgList:");
        if (ClassImplementsMethod(msgCls, delListSel)) {
            MSHookMessageEx(msgCls, delListSel, (IMP)&TweakFixDelMsgMsgList, (IMP *)&orig_TweakFixDelMsgMsgList);
            TweakFixLog(@"[Revoke] 已 hook CMessageMgr DelMsg:MsgList:");
        }
    } else {
        TweakFixLog(@"[Revoke] CMessageMgr 不存在，跳过删除保护 hook");
    }

    Class vcCls = objc_getClass("BaseMsgContentViewController");
    if (!vcCls) {
        TweakFixLog(@"[Revoke][Jump] BaseMsgContentViewController 不存在，跳过提示点击 hook");
        return;
    }

    SEL clickSel = NSSelectorFromString(@"clickEditRevokeContent:");
    if (ClassImplementsMethod(vcCls, clickSel)) {
        MSHookMessageEx(vcCls, clickSel, (IMP)&TweakFixClickEditRevokeContent, (IMP *)&orig_TweakFixClickEditRevokeContent);
        TweakFixLog(@"[Revoke][Jump] 已 hook clickEditRevokeContent:");
    } else {
        TweakFixLog(@"[Revoke][Jump] BaseMsgContentViewController 不实现 clickEditRevokeContent:");
    }

    SEL sysClickSel = NSSelectorFromString(@"clickEditRevokeContentSysMsg:");
    if (ClassImplementsMethod(vcCls, sysClickSel)) {
        MSHookMessageEx(vcCls, sysClickSel, (IMP)&TweakFixClickEditRevokeContentSysMsg, (IMP *)&orig_TweakFixClickEditRevokeContentSysMsg);
        TweakFixLog(@"[Revoke][Jump] 已 hook clickEditRevokeContentSysMsg:");
    } else {
        TweakFixLog(@"[Revoke][Jump] BaseMsgContentViewController 不实现 clickEditRevokeContentSysMsg:");
    }
}

%ctor {
    TweakFixMigrateLegacyDefaults();
    TweakFixLog(@"[TweakFix] loaded into %@", NSProcessInfo.processInfo.processName);
    TweakFixLog(@"[TweakFix] 日志文件：%@", TweakFixLogFilePath());
    RegisterTweakFixPlugin();
    // 语音来电勿扰模式：系统级兜底，避免微信不走 CXProvider 上报时完全不触发。
    dispatch_async(dispatch_get_main_queue(), ^{
        TweakFixInstallDNDCallObserver();
    });
    // 撤回拦截需要在类可用时独立安装，不依赖 CMessageMgr。
    TweakFixInstallRevokeHooks();
    // WxOpt 移植四功能：和原版一样延迟 2 秒再装 Hook，避开微信启动期
    // （原版 v1.1.1 专门修过启动期钩子导致卡住/闪退的问题，不要提前装）。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TweakFixInstallWxOptHooks();
    });

    // 全局注册：覆盖 NSURLConnection 与默认 NSURLSession
    [NSURLProtocol registerClass:[TweakFixURLProtocol class]];

    // 语音上传/发送失败诊断
    Class recUploadCls = NSClassFromString(@"RecordUploadCDNMgr");
    if (recUploadCls) {
        SEL failTaskSel = NSSelectorFromString(@"OnRecordUploadTaskFail:");
        if (ClassImplementsMethod(recUploadCls, failTaskSel)) {
            MSHookMessageEx(recUploadCls, failTaskSel, (IMP)&TweakFixVoiceUploadTaskFail, (IMP *)&orig_VoiceUploadTaskFail);
        }
        SEL sendFailSel = NSSelectorFromString(@"SendMsgFail");
        if (ClassImplementsMethod(recUploadCls, sendFailSel)) {
            MSHookMessageEx(recUploadCls, sendFailSel, (IMP)&TweakFixVoiceSendFail, (IMP *)&orig_VoiceSendFail);
        }
        SEL progressSel = NSSelectorFromString(@"OnRecordUploadTask:progressChange:total:");
        if (ClassImplementsMethod(recUploadCls, progressSel)) {
            MSHookMessageEx(recUploadCls, progressSel, (IMP)&TweakFixVoiceProgress, (IMP *)&orig_VoiceProgress);
        }
        SEL finishSel = NSSelectorFromString(@"OnRecordUploadTaskFinish:uploadTask:");
        if (ClassImplementsMethod(recUploadCls, finishSel)) {
            MSHookMessageEx(recUploadCls, finishSel, (IMP)&TweakFixVoiceTaskFinish, (IMP *)&orig_VoiceTaskFinish);
        }
    }
    Class chatMgrCls = NSClassFromString(@"CMessageMgr");
    if (chatMgrCls) {
        SEL voiceErrSel = NSSelectorFromString(@"AsyncOnSendVoiceError:MsgWrap:ErroNO:");
        if (ClassImplementsMethod(chatMgrCls, voiceErrSel)) {
            MSHookMessageEx(chatMgrCls, voiceErrSel, (IMP)&TweakFixVoiceSendError, (IMP *)&orig_VoiceSendError);
        }
        SEL saveVoiceSel = NSSelectorFromString(@"SaveMesVoice:MsgWrap:");
        if (ClassImplementsMethod(chatMgrCls, saveVoiceSel)) {
            MSHookMessageEx(chatMgrCls, saveVoiceSel, (IMP)&TweakFixSaveMesVoice, (IMP *)&orig_SaveMesVoice);
        }
        SEL addRecordSel2 = NSSelectorFromString(@"AddRecordMsg:MsgWrap:");
        if (ClassImplementsMethod(chatMgrCls, addRecordSel2)) {
            MSHookMessageEx(chatMgrCls, addRecordSel2, (IMP)&TweakFixAddRecordMsg, (IMP *)&orig_AddRecordMsg);
        }
        SEL addMsgSel = NSSelectorFromString(@"AddMsg:MsgWrap:");
        if (ClassImplementsMethod(chatMgrCls, addMsgSel)) {
            MSHookMessageEx(chatMgrCls, addMsgSel, (IMP)&TweakFixAddMsgVoice, (IMP *)&orig_AddMsgVoice);
        }
    }
    Class audioSenderCls = NSClassFromString(@"AudioSender");
    if (audioSenderCls) {
        SEL prepSel = NSSelectorFromString(@"prepareSend:");
        if (ClassImplementsMethod(audioSenderCls, prepSel)) {
            MSHookMessageEx(audioSenderCls, prepSel, (IMP)&TweakFixPrepareSend, (IMP *)&orig_PrepareSend);
        }
        SEL dbSel = NSSelectorFromString(@"addMessageToDB:");
        if (ClassImplementsMethod(audioSenderCls, dbSel)) {
            MSHookMessageEx(audioSenderCls, dbSel, (IMP)&TweakFixAudioAddMessageToDB, (IMP *)&orig_AudioAddMessageToDB);
        }
    }
    TweakFixVoiceDiag(@"插件加载 v%@", kPluginVersion);

    // 微信内置浏览器标题栏：隐藏网址（恢复旧版样式）
    g_hiddenURLLabels = [NSHashTable weakObjectsHashTable];
    Class navBarClass = NSClassFromString(@"UINavigationBar");
    if (navBarClass) {
        MSHookMessageEx(navBarClass, @selector(layoutSubviews), (IMP)&TweakFixUINavigationBarLayoutSubviews, (IMP *)&orig_UINavigationBarLayoutSubviews);
    }

    // 拍一拍 / 群待办 过滤
    Class msgVCClass = NSClassFromString(@"BaseMsgContentViewController");
    SEL addViewModelSel = NSSelectorFromString(@"addChatViewModel:addMoreMsg:");
    if (msgVCClass && ClassImplementsMethod(msgVCClass, addViewModelSel)) {
        MSHookMessageEx(msgVCClass, addViewModelSel, (IMP)&TweakFixAddChatViewModel, (IMP *)&orig_AddChatViewModel);
    } else {
        TweakFixLog(@"[TweakFix] 未找到 addChatViewModel:addMoreMsg:，拍一拍过滤未启用");
    }
    Class undoneMgrClass = NSClassFromString(@"WCGroupUndoneMgr");
    SEL undoneListSel = NSSelectorFromString(@"getUndoneListOfGroup:");
    if (undoneMgrClass && ClassImplementsMethod(undoneMgrClass, undoneListSel)) {
        MSHookMessageEx(undoneMgrClass, undoneListSel, (IMP)&TweakFixGetUndoneListOfGroup, (IMP *)&orig_GetUndoneListOfGroup);
    } else {
        TweakFixLog(@"[TweakFix] 未找到 getUndoneListOfGroup:，群待办过滤未启用");
    }

    // 拍一拍隐藏：行高置 0 + cell 内容隐藏（不动消息数据，也不动列表结构）
    // 锁屏来电界面：名称 / 图标
    dlopen("/System/Library/Frameworks/CallKit.framework/CallKit", RTLD_LAZY);
    Class providerConfigClass = NSClassFromString(@"CXProviderConfiguration");
    if (providerConfigClass) {
        SEL providerNameSel = NSSelectorFromString(@"setLocalizedName:");
        if (ClassImplementsMethod(providerConfigClass, providerNameSel)) {
            MSHookMessageEx(providerConfigClass, providerNameSel, (IMP)&TweakFixSetProviderLocalizedName, (IMP *)&orig_SetProviderLocalizedName);
        }
        SEL providerIconSel = NSSelectorFromString(@"setIconTemplateImageData:");
        if (ClassImplementsMethod(providerConfigClass, providerIconSel)) {
            MSHookMessageEx(providerConfigClass, providerIconSel, (IMP)&TweakFixSetProviderIconTemplate, (IMP *)&orig_SetProviderIconTemplate);
        }
        SEL providerNameGetSel = NSSelectorFromString(@"localizedName");
        if (ClassImplementsMethod(providerConfigClass, providerNameGetSel)) {
            MSHookMessageEx(providerConfigClass, providerNameGetSel, (IMP)&TweakFixGetProviderLocalizedName, (IMP *)&orig_GetProviderLocalizedName);
        }
        SEL providerIconGetSel = NSSelectorFromString(@"iconTemplateImageData");
        if (ClassImplementsMethod(providerConfigClass, providerIconGetSel)) {
            MSHookMessageEx(providerConfigClass, providerIconGetSel, (IMP)&TweakFixGetProviderIconTemplate, (IMP *)&orig_GetProviderIconTemplate);
        }
    } else {
        TweakFixLog(@"[TweakFix] 未找到 CXProviderConfiguration");
    }

    Class providerClass = NSClassFromString(@"CXProvider");
    SEL providerInitSel = NSSelectorFromString(@"initWithConfiguration:");
    Method providerInitMethod = providerClass ? class_getInstanceMethod(providerClass, providerInitSel) : NULL;
    if (providerInitMethod) {
        MSHookMessageEx(providerClass, providerInitSel, (IMP)&TweakFixProviderInitWithConfiguration, (IMP *)&orig_ProviderInitWithConfiguration);
        TweakFixLog(@"[TweakFix] 已挂 CXProvider initWithConfiguration:");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 CXProvider initWithConfiguration:");
    }
    Class callUpdateClass = NSClassFromString(@"CXCallUpdate");
    SEL callerNameSel = NSSelectorFromString(@"setLocalizedCallerName:");
    Method callerNameMethod = callUpdateClass ? class_getInstanceMethod(callUpdateClass, callerNameSel) : NULL;
    if (callerNameMethod) {
        MSHookMessageEx(callUpdateClass, callerNameSel, (IMP)&TweakFixSetLocalizedCallerName, (IMP *)&orig_SetLocalizedCallerName);
    }

    SEL dndReportSel = NSSelectorFromString(@"reportNewIncomingCallWithUUID:update:completion:");
    Method dndReportMethod = providerClass ? class_getInstanceMethod(providerClass, dndReportSel) : NULL;
    if (dndReportMethod) {
        MSHookMessageEx(providerClass, dndReportSel,
                        (IMP)&TweakFixReportIncomingCall,
                        (IMP *)&orig_TweakFixReportIncomingCall);
        TweakFixLog(@"[DND] 已挂 CXProvider reportNewIncomingCallWithUUID:update:completion:");
    } else {
        TweakFixLog(@"[DND] 未找到 CXProvider reportNewIncomingCallWithUUID:update:completion:");
    }

    Class chatViewModelClass = NSClassFromString(@"BaseChatViewModel");
    SEL rowHeightSel = NSSelectorFromString(@"rowHeight");
    if (chatViewModelClass && ClassImplementsMethod(chatViewModelClass, rowHeightSel)) {
        MSHookMessageEx(chatViewModelClass, rowHeightSel, (IMP)&TweakFixChatViewModelRowHeight, (IMP *)&orig_ChatViewModelRowHeight);
        TweakFixLog(@"[TweakFix] 拍一拍隐藏：已挂 rowHeight");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 rowHeight，拍一拍行高处理未启用");
    }
    Class patCellClass = NSClassFromString(@"AppPatMessageCellView");
    SEL layoutContentSel = NSSelectorFromString(@"layoutContentView");
    if (patCellClass && ClassImplementsMethod(patCellClass, layoutContentSel)) {
        MSHookMessageEx(patCellClass, layoutContentSel, (IMP)&TweakFixPatCellLayoutContentView, (IMP *)&orig_PatCellLayoutContentView);
        TweakFixLog(@"[TweakFix] 拍一拍隐藏：已挂 AppPatMessageCellView.layoutContentView");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 AppPatMessageCellView.layoutContentView");
    }

    // 聊天详情页（群 / 私聊）注入“显示拍一拍 / 显示群待办”开关
    Class roomInfoClass = NSClassFromString(@"ChatRoomInfoViewController");
    if (roomInfoClass && ClassImplementsMethod(roomInfoClass, @selector(viewDidAppear:))) {
        MSHookMessageEx(roomInfoClass, @selector(viewDidAppear:), (IMP)&TweakFixChatRoomInfoViewDidAppear, (IMP *)&orig_ChatRoomInfoViewDidAppear);
    }

    // 恢复旧版卡包：只替换“我 → 卡包”入口的跳转目标
    Class moreVCClass = NSClassFromString(@"MoreViewController");
    if (moreVCClass) {
        MSHookMessageEx(moreVCClass, @selector(onCardsEntryClicked), (IMP)&TweakFixOnCardsEntryClicked, (IMP *)&orig_MoreViewControllerOnCardsEntryClicked);
    } else {
        TweakFixLog(@"[TweakFix] 未找到 MoreViewController，卡包入口 hook 未安装");
    }

    // 付款页面显示余额：收付款码页 viewDidAppear: 后注入“剩余 X 元”
    Class payVcClass = NSClassFromString(@"WCPayOfflinePayViewController");
    if (payVcClass && ClassImplementsMethod(payVcClass, @selector(viewDidAppear:))) {
        MSHookMessageEx(payVcClass, @selector(viewDidAppear:), (IMP)&TweakFixPayOfflineViewDidAppear, (IMP *)&orig_PayOfflineViewDidAppear);
        TweakFixLog(@"[TweakFix] 付款页余额显示：已挂 WCPayOfflinePayViewController");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 WCPayOfflinePayViewController，付款页余额显示未启用");
    }

    // 屏蔽服务号收纳页的下方文章（BrandFansMsgSessionViewController）
    Class fansVcClass = NSClassFromString(@"BrandFansMsgSessionViewController");
    if (fansVcClass && ClassImplementsMethod(fansVcClass, @selector(tableView:cellForRowAtIndexPath:))) {
        MSHookMessageEx(fansVcClass, @selector(tableView:cellForRowAtIndexPath:), (IMP)&TweakFixFansVcCellForRow, (IMP *)&orig_FansVcCellForRow);
        TweakFixLog(@"[TweakFix] 屏蔽服务号文章：已挂 BrandFansMsgSessionViewController");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 BrandFansMsgSessionViewController，屏蔽服务号文章未启用");
    }

    // 长按公众号列表页标题，一键把所有公众号未读标记为已读
    Class brandSessionClass = NSClassFromString(@"BrandSessionViewController");
    if (brandSessionClass && ClassImplementsMethod(brandSessionClass, @selector(viewDidLoad))) {
        MSHookMessageEx(brandSessionClass, @selector(viewDidLoad), (IMP)&TweakFixBrandSessionViewDidLoad, (IMP *)&orig_BrandSessionViewDidLoad);
        MSHookMessageEx(brandSessionClass, @selector(viewDidAppear:), (IMP)&TweakFixBrandSessionViewDidAppear, (IMP *)&orig_BrandSessionViewDidAppear);
        TweakFixLog(@"[TweakFix] 一键已读：已挂 BrandSessionViewController");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 BrandSessionViewController，一键已读未启用");
    }

    // 主页消息一键已读：主消息列表页（NewMainFrameViewController）底部“微信”tab 向上拖动
    Class newMainClass = NSClassFromString(@"NewMainFrameViewController");
    if (newMainClass && ClassImplementsMethod(newMainClass, @selector(viewDidAppear:))) {
        MSHookMessageEx(newMainClass, @selector(viewDidAppear:), (IMP)&TweakFixNewMainFrameViewDidAppear, (IMP *)&orig_NewMainFrameViewDidAppear);
        TweakFixLog(@"[TweakFix] 主页消息一键已读：已挂 NewMainFrameViewController");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 NewMainFrameViewController，主页消息一键已读未启用");
    }

    // 屏蔽服务号下方文章：订阅号消息流页是 Flutter（BSTimelineFlutterViewController），
    // UIKit 屏蔽对其无效；曾尝试 hook FlutterMethodChannel/SafeMethodChannel 数据通道
    // （探针），实测会导致点击服务号崩溃，已废弃，此处不再 hook，仅保留老原生版屏蔽。

    // 强制 CallKit：LCK 关掉 + CallKit 门槛打开（只在开关打开时改变行为）
    Class voipPushClass = NSClassFromString(@"VoIPPushKitNotifyService");
    if (voipPushClass) {
        Class voipPushMeta = object_getClass(voipPushClass);
        struct { const char *name; IMP hook; void *orig; } classHooks[] = {
            { "isVoIPLCKAvailable",          (IMP)&TweakFixIsVoIPLCKAvailable,          &orig_isVoIPLCKAvailable },
            { "isCallkitAvailable",          (IMP)&TweakFixIsCallkitAvailable,          &orig_isCallkitAvailable },
            { "isDeviceCallkitAvailable",    (IMP)&TweakFixIsDeviceCallkitAvailable,    &orig_isDeviceCallkitAvailable },
            { "getCallkitSwitchFromService", (IMP)&TweakFixGetCallkitSwitchFromService, &orig_getCallkitSwitchFromService },
            { "getIfCanUseCX:isMultiTalk:",  (IMP)&TweakFixGetIfCanUseCX,               &orig_getIfCanUseCX },
        };
        for (size_t i = 0; i < sizeof(classHooks) / sizeof(classHooks[0]); i++) {
            SEL sel = sel_registerName(classHooks[i].name);
            if (!ClassImplementsClassMethod(voipPushClass, sel)) {
                continue;
            }
            MSHookMessageEx(voipPushMeta, sel, classHooks[i].hook, (IMP *)classHooks[i].orig);
        }

        SEL useLCKSel = NSSelectorFromString(@"useVoIPLCK");
        if (ClassImplementsMethod(voipPushClass, useLCKSel)) {
            MSHookMessageEx(voipPushClass, useLCKSel, (IMP)&TweakFixUseVoIPLCK, (IMP *)&orig_useVoIPLCK);
        }
        SEL setUseLCKSel = NSSelectorFromString(@"setUseVoIPLCK:");
        if (ClassImplementsMethod(voipPushClass, setUseLCKSel)) {
            MSHookMessageEx(voipPushClass, setUseLCKSel, (IMP)&TweakFixSetUseVoIPLCK, (IMP *)&orig_setUseVoIPLCK);
        }
        TweakFixLog(@"[TweakFix] CallKit 强制开关已安装（VoIPPushKitNotifyService）");
    } else {
        TweakFixLog(@"[TweakFix] 未找到 VoIPPushKitNotifyService，CallKit 开关未安装");
    }

    // 首页入口补位：只 hook WCMktCardHomeLogicController 自己实现的方法
    Class cardHomeLogicClass = NSClassFromString(@"WCMktCardHomeLogicController");
    if (cardHomeLogicClass) {
        SEL setterSel = NSSelectorFromString(@"setMktCardHomePageResponse:");
        if (ClassImplementsMethod(cardHomeLogicClass, setterSel)) {
            MSHookMessageEx(cardHomeLogicClass,
                            setterSel,
                            (IMP)&TweakFixSetMktCardHomePageResponse,
                            (IMP *)&orig_SetMktCardHomePageResponse);
        }
        SEL clickSel = NSSelectorFromString(@"handleHomePageTopCellClickWithIndexPath:");
        if (ClassImplementsMethod(cardHomeLogicClass, clickSel)) {
            MSHookMessageEx(cardHomeLogicClass,
                            clickSel,
                            (IMP)&TweakFixHandleHomePageTopCellClick,
                            (IMP *)&orig_HandleHomePageTopCellClick);
        }
        SEL storeSel = NSSelectorFromString(@"getHomePageStoreListData");
        if (ClassImplementsMethod(cardHomeLogicClass, storeSel)) {
            MSHookMessageEx(cardHomeLogicClass,
                            storeSel,
                            (IMP)&TweakFixGetHomePageStoreListData,
                            (IMP *)&orig_GetHomePageStoreListData);
        }
    } else {
        TweakFixLog(@"[TweakFix] 未找到 WCMktCardHomeLogicController，入口补位未启用");
    }


    // 打开 Url Scheme：只 hook 微信自己实现的 handleOpenURL 入口，保留原生处理
    Class appDelegateCls = NSClassFromString(@"MicroMessengerAppDelegate");
    SEL handleOpenURLSel = NSSelectorFromString(@"application:handleOpenURL:bundleID:annotation:");
    if (appDelegateCls && ClassImplementsMethod(appDelegateCls, handleOpenURLSel)) {
        MSHookMessageEx(appDelegateCls,
                        handleOpenURLSel,
                        (IMP)&TweakFixMicroMessengerHandleOpenURL,
                        (IMP *)&orig_MicroMessengerHandleOpenURL);
    } else {
        TweakFixLog(@"[TweakFix] 未找到 MicroMessengerAppDelegate 的 handleOpenURL 实现，Url Scheme 未安装");
    }

    // Spotlight：点击索引结果直达聊天 + 启动/回前台自愈
    if (appDelegateCls) {
        SEL continueSel = @selector(application:continueUserActivity:restorationHandler:);
        if (ClassImplementsMethod(appDelegateCls, continueSel)) {
            MSHookMessageEx(appDelegateCls,
                            continueSel,
                            (IMP)&TweakFixSpotlightContinueUserActivity,
                            (IMP *)&orig_TFSpotlightContinueUserActivity);
        }
        SEL didFinishSel = @selector(application:didFinishLaunchingWithOptions:);
        if (ClassImplementsMethod(appDelegateCls, didFinishSel)) {
            MSHookMessageEx(appDelegateCls,
                            didFinishSel,
                            (IMP)&TweakFixSpotlightDidFinishLaunching,
                            (IMP *)&orig_TFSpotlightDidFinishLaunching);
        }
        SEL didBecomeActiveSel = @selector(applicationDidBecomeActive:);
        if (ClassImplementsMethod(appDelegateCls, didBecomeActiveSel)) {
            MSHookMessageEx(appDelegateCls,
                            didBecomeActiveSel,
                            (IMP)&TweakFixSpotlightDidBecomeActive,
                            (IMP *)&orig_TFSpotlightDidBecomeActive);
        }
    }

    // PluginsInject 兼容能力：本次调整已禁用
#if 0
    TweakFixInstallPluginsInjectCompatHooks();
#endif

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (SpotlightContactsEnabled()) {
            [[TweakFixSpotlightIndexer sharedIndexer] refreshIfNeeded];
        }
    });

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (SpotlightContactsEnabled()) {
            [[TweakFixSpotlightIndexer sharedIndexer] refreshIfNeeded];
        }
    });
}

// 部分 App 使用自定义 NSURLSessionConfiguration，这里确保协议类也注入进去
%group TweakFixBase

%hook NSURLSessionConfiguration

- (NSArray *)protocolClasses {
    NSArray *classes = %orig;
    for (Class cls in classes) {
        if (cls == [TweakFixURLProtocol class]) {
            return classes;
        }
    }
    NSMutableArray *mutableClasses = [classes mutableCopy];
    [mutableClasses insertObject:[TweakFixURLProtocol class] atIndex:0];
    return [mutableClasses copy];
}

%end

// 微信/支付宝等 App 的内置浏览器是 WKWebView，
// 其网络请求在独立进程发出，NSURLProtocol 拦不到，必须在这里拦截
%hook WKWebView

- (id)loadRequest:(NSURLRequest *)request {
    NSURL *url = request.URL;
    if (URLMatches(url) && TweakFixEnabled()) {
        NSData *body = ResponseBodyData();
        TweakFixLog(@"[TweakFix] WKWebView loadRequest BLOCKED %@ -> %@ (%lu bytes)",
              url.absoluteString,
              ConfiguredResponseType(),
              (unsigned long)body.length);
        if (body.length == 0) {
            return [self loadHTMLString:@"" baseURL:url];
        }
        return [self loadData:body
                     MIMEType:ConfiguredResponseType()
         characterEncodingName:@"utf-8"
                      baseURL:url];
    }
    return %orig;
}

%end

// 忽略 CallKit 回拨微信时的二次确认：命中 VoiceVoip_Outgoing_Call_Tips_* 后，
// 隐藏 MMTipsViewController 内容并调用微信原生确认回调，保持原生 present/dismiss 生命周期。
%hook NSBundle
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName {
    if (IgnoreCallKitReconfirmEnabled() && TweakFixIsCallKitReconfirmLocalizedKey(key)) {
        @try {
            TweakFixScheduleAutoConfirmCallKitReconfirm(key);
        } @catch (NSException *exception) {
            // 自动确认失败不能影响原弹窗与微信流程
        }
    }
    return %orig;
}
%end

%hook MMTipsViewController
- (void)viewWillAppear:(BOOL)animated {
    UIViewController *tipsVC = (UIViewController *)self;
    if (TweakFixCallKitReconfirmArmed() && !gCallKitReconfirmDone) {
        tipsVC.view.hidden = YES;
        tipsVC.view.alpha = 0.0;
        tipsVC.view.userInteractionEnabled = NO;
    }
    %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    UIViewController *tipsVC = (UIViewController *)self;
    %orig;
    if (!IgnoreCallKitReconfirmEnabled() || gCallKitReconfirmDone) return;
    if (TweakFixCallKitReconfirmArmed()) {
        tipsVC.view.hidden = YES;
        tipsVC.view.alpha = 0.0;
        tipsVC.view.userInteractionEnabled = NO;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            TweakFixTryAutoConfirmCallKitReconfirm();
        });
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    UIViewController *tipsVC = (UIViewController *)self;
    if (gCallKitReconfirmDone) {
        tipsVC.view.hidden = YES;
        tipsVC.view.alpha = 0.0;
        tipsVC.view.userInteractionEnabled = NO;
    }
}
%end

%end // TweakFixBase


// ============================================================
//  底栏下沉（iOS27 隐藏 home bar 后，把底栏整体下移填补底部留白）
//
//  独立于其它界面开关，始终生效：hook UITabBar setFrame: 拿到系统每次
//  摆底的原始 y，再整体下移 offset pt。sABOffsetting 防止在 setter 内改 self.frame
//  递归累加；关闭开关时 offset=0，回到系统原始位置。
// ============================================================
static BOOL sABOffsetting = NO;

// 识别微信主底栏：全宽 + 位于屏幕底部（适配 8.0.64 等任意 tabbar 类名，不依赖 MMTabBar）
static BOOL TweakFixIsMainTabBar(UITabBar *bar) {
	if (!bar) return NO;
	CGRect swb = [UIScreen mainScreen].bounds;
	CGRect f = bar.frame;
	if (f.size.width < swb.size.width * 0.85) return NO;
	if (f.origin.y < swb.size.height * 0.35) return NO;
	if (f.size.height < 1) return NO;
	return YES;
}

%group TweakFixTabBarOffset
%hook UITabBar
- (void)setFrame:(CGRect)rect {
	if (sABOffsetting) {
		%orig(rect);
		return;
	}
	%orig(rect);
	if (!TweakFixIsMainTabBar(self)) return;
	sABOffsetting = YES;
	CGFloat offset = TabBarOffsetEnabled() ? (CGFloat)TabBarOffsetValue() : 0.0;
	if (offset > 0.5) {
		CGRect f = self.frame;
		CGFloat target = rect.origin.y + offset;
		if (fabs(f.origin.y - target) > 0.5) {
			f.origin.y = target;
			self.frame = f;
		}
	}
	sABOffsetting = NO;
}
%end
%end // TweakFixTabBarOffset

%group TweakFixSpotlightBundle

%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (self == [NSBundle mainBundle] &&
        [key isEqualToString:kTFSpotlightInfoActionKey]) {
        return TFSpotlightInfoActionNames();
    }
    return %orig;
}

- (NSDictionary *)infoDictionary {
    NSDictionary *d = %orig;
    if (self == [NSBundle mainBundle] && d[kTFSpotlightInfoActionKey] == nil) {
        NSMutableDictionary *m = [d mutableCopy] ?: [NSMutableDictionary dictionary];
        m[kTFSpotlightInfoActionKey] = TFSpotlightInfoActionNames();
        return [m copy];
    }
    return d;
}

%end

%end // TweakFixSpotlightBundle

%group TweakFixTop

// 禁用顶部导航栏按钮的液态玻璃包裹（屏蔽 UIDesignRequiresCompatibility 的副作用）。
// 只隐藏「液态玻璃层」（类名含 Liquid/Glass/Platter/BackgroundEffect 且非按钮宿主），
// 保留按钮本身与点击；全程防御性，找不到就不动。附带探针日志定位真实类名。
static char kTweakFixTopPrintedSetKey;

static void TweakFixTopClassify(UIView *v, NSMutableSet *printed) {
    if (!v) return;
    NSString *name = NSStringFromClass([v class]);
    if (name.length == 0) return;
    if (![printed containsObject:name]) {
        [printed addObject:name];
        TweakFixLog(@"[TweakFix] nav subview: %@", name);
    }
    // 液态玻璃层特征名
    BOOL glass = [name rangeOfString:@"Liquid"].location != NSNotFound ||
                 [name rangeOfString:@"Glass"].location != NSNotFound ||
                 [name rangeOfString:@"Platter"].location != NSNotFound ||
                 [name rangeOfString:@"LiquidLens"].location != NSNotFound;
    // 宿主/背景容器绝不能碰（隐藏会破坏点击或让导航栏背景消失）
    BOOL host = [name rangeOfString:@"BarButton"].location != NSNotFound ||
                [name rangeOfString:@"Button"].location != NSNotFound ||
                [name rangeOfString:@"ItemView"].location != NSNotFound ||
                [name rangeOfString:@"ContentView"].location != NSNotFound ||
                [name rangeOfString:@"BackgroundView"].location != NSNotFound ||
                [name rangeOfString:@"UIBarBackground"].location != NSNotFound ||
                [name rangeOfString:@"BarBackground"].location != NSNotFound;
    // 图标/文字内容层绝不动（上一版把官方图标一起剥没了，就是误命中了图标层）
    BOOL content = [name rangeOfString:@"Image"].location != NSNotFound ||
                   [name rangeOfString:@"Icon"].location != NSNotFound ||
                   [name rangeOfString:@"Symbol"].location != NSNotFound ||
                   [name rangeOfString:@"Label"].location != NSNotFound ||
                   [name rangeOfString:@"Title"].location != NSNotFound;
    if (glass && !host && !content) {
        // 若该视图直接承载可见图标（含 UIImageView 子视图），视为内容层，不隐藏
        BOOL carriesIcon = NO;
        for (UIView *g in v.subviews) {
            if ([g isKindOfClass:[UIImageView class]]) { carriesIcon = YES; break; }
        }
        if (!carriesIcon) {
            if (!v.hidden) v.hidden = YES;
        }
    }
    // 递归：液态玻璃可能包在按钮内部的更深层（不止前两层）
    for (UIView *g in [v.subviews copy]) {
        TweakFixTopClassify(g, printed);
    }
}

static void TweakFixTopDeGlaze(UINavigationBar *bar) {
    if (!bar || !TopLiquidEnabled()) return;
    NSMutableSet *printed = objc_getAssociatedObject(bar, &kTweakFixTopPrintedSetKey);
    if (!printed) {
        printed = [NSMutableSet set];
        objc_setAssociatedObject(bar, &kTweakFixTopPrintedSetKey, printed, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *sv in [bar.subviews copy]) {
        TweakFixTopClassify(sv, printed); // classify 内部递归整棵子树
    }
}

%hook UINavigationBar

- (void)layoutSubviews {
    %orig;
    @try { TweakFixTopDeGlaze(self); }
    @catch (NSException *e) { TweakFixLog(@"[TweakFix] nav deglaze err: %@", e.reason); }
}

%end

%end // TweakFixTop


// 收消息 hook：微信收到新消息时转发到外部 Webhook
%group TweakFixForwardHook
%hook CMessageMgr

- (void)AsyncOnAddMsg:(id)msg MsgWrap:(id)wrap {
    %orig;
    @try {
        TweakFixForwardHandleIncomingMessage(wrap);
    } @catch (NSException *exception) {
        TweakFixLog(@"[Forward] 转发异常：%@", exception.reason);
    }
}

// 诊断：抓真实表情消息（type 47）的原始 wrap 字段，用于对齐发送格式
- (void)AddMsg:(id)usr MsgWrap:(id)wrap {
    %orig;
    @try {
        unsigned t = (unsigned)TweakFixGetUInt(wrap, @"m_uiMessageType");
        if (t == 47) {
            NSString *c = [wrap valueForKey:@"m_nsContent"];
            NSString *src = [wrap valueForKey:@"m_nsMsgSource"];
            TweakFixNoteSend(@"原生表情消息：to=%@ len=%lu content=%.200@", [wrap valueForKey:@"m_nsToUsr"] ?: @"?", (unsigned long)c.length, c ?: @"");
            TweakFixNoteSend(@"原生表情副：srcLen=%lu src=%.160@", (unsigned long)src.length, src ?: @"");
        }
    } @catch (NSException *exception) {
        TweakFixLog(@"[Probe] AddMsg 诊断异常：%@", exception.reason);
    }
}

%end
%end // TweakFixForwardHook


// 安装基础 hook 组（NSURLSessionConfiguration / WKWebView + 顶部去液态）——group 定义在文件中部，故在此末尾 ctor 统一 init
#pragma mark - 微信后台常驻

%group TweakFixVideoMirror
%hook TRTCVideoConfig
- (BOOL)isRemoteMirrorEnabled {
    if (VideoCallMirrorEnabled()) {
        return YES;
    }
    return %orig;
}
%end
%end

static NSUInteger gTweakFixBackgroundTask = UIBackgroundTaskInvalid;

static AVAudioPlayer *gTweakFixSilencePlayer = nil;
static NSTimer *gTweakFixKeepAliveTimer = nil;

static NSString *TweakFixKeepAliveStateDescription(void) {
    return [NSString stringWithFormat:@"开关=%@ 音频=%@",
            KeepAliveEnabled() ? @"开" : @"关",
            (gTweakFixSilencePlayer && gTweakFixSilencePlayer.isPlaying) ? @"播放中" : @"未播放"];
}

// 生成 2 秒静音 WAV（22050Hz / 单声道 / 16bit），用于后台保活
static NSURL *TweakFixSilentAudioURL(void) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/TweakFixMedia"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [dir stringByAppendingPathComponent:@"silence_keepalive.wav"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return [NSURL fileURLWithPath:path];
    }
    int rate = 22050, channels = 1, bits = 16;
    int frames = rate * 2;
    int dataBytes = frames * channels * bits / 8;
    NSMutableData *d = [NSMutableData dataWithCapacity:44 + dataBytes];
    uint32_t u32; uint16_t u16;
    [d appendBytes:"RIFF" length:4];
    u32 = 36 + dataBytes; [d appendBytes:&u32 length:4];
    [d appendBytes:"WAVEfmt " length:8];
    u32 = 16; [d appendBytes:&u32 length:4];
    u16 = 1; [d appendBytes:&u16 length:2];
    u16 = channels; [d appendBytes:&u16 length:2];
    u32 = rate; [d appendBytes:&u32 length:4];
    u32 = rate * channels * bits / 8; [d appendBytes:&u32 length:4];
    u16 = channels * bits / 8; [d appendBytes:&u16 length:2];
    u16 = bits; [d appendBytes:&u16 length:2];
    [d appendBytes:"data" length:4];
    u32 = dataBytes; [d appendBytes:&u32 length:4];
    [d appendData:[NSMutableData dataWithLength:dataBytes]];
    [d writeToFile:path atomically:YES];
    return [NSURL fileURLWithPath:path];
}

void TweakFixKeepAliveAudioStart(void) {
    if (!KeepAliveEnabled()) {
        return;
    }
    @try {
        if (gTweakFixSilencePlayer && gTweakFixSilencePlayer.isPlaying) {
            return;
        }
        if (gTweakFixSilencePlayer && !gTweakFixSilencePlayer.isPlaying) {
            gTweakFixSilencePlayer.currentTime = 0;
        }
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayback
                  withOptions:AVAudioSessionCategoryOptionMixWithOthers
                        error:nil];
        [session setActive:YES error:nil];
        if (!gTweakFixSilencePlayer) {
            NSError *err = nil;
            gTweakFixSilencePlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:TweakFixSilentAudioURL() error:&err];
            if (err) {
                TweakFixLog(@"[KeepAlive] 静音音频加载失败：%@", err.localizedDescription);
            }
            gTweakFixSilencePlayer.numberOfLoops = -1;
            gTweakFixSilencePlayer.volume = 0.0;
            [gTweakFixSilencePlayer prepareToPlay];
        }
        BOOL ok = [gTweakFixSilencePlayer play];
        TweakFixLog(@"[KeepAlive] 静音音频启动 play=%d playing=%d", ok ? 1 : 0, gTweakFixSilencePlayer.isPlaying ? 1 : 0);
    } @catch (NSException *e) {
        TweakFixLog(@"[KeepAlive] 静音音频异常：%@", e.reason);
    }
}

void TweakFixKeepAliveAudioStop(void) {
    @try {
        if (gTweakFixSilencePlayer) {
            [gTweakFixSilencePlayer stop];
        }
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    } @catch (NSException *e) {
        TweakFixLog(@"[KeepAlive] 停止静音音频异常：%@", e.reason);
    }
    TweakFixLog(@"[KeepAlive] 静音音频已停止");
}

void TweakFixKeepAliveDisable(void) {
    if (gTweakFixBackgroundTask != UIBackgroundTaskInvalid) {
        [[UIApplication sharedApplication] endBackgroundTask:gTweakFixBackgroundTask];
        gTweakFixBackgroundTask = UIBackgroundTaskInvalid;
    }
    TweakFixKeepAliveAudioStop();
}

static void TweakFixKeepAliveAudioEnsure(void) {
    if (!KeepAliveEnabled()) {
        return;
    }
    if (!gTweakFixSilencePlayer || !gTweakFixSilencePlayer.isPlaying) {
        TweakFixKeepAliveAudioStart();
    }
}

void TweakFixKeepAliveTick(void) {
    if (!KeepAliveEnabled()) {
        return;
    }
    UIApplication *app = [UIApplication sharedApplication];
    if (!app) {
        return;
    }
    if (gTweakFixBackgroundTask != UIBackgroundTaskInvalid) {
        [app endBackgroundTask:gTweakFixBackgroundTask];
        gTweakFixBackgroundTask = UIBackgroundTaskInvalid;
    }
    TweakFixKeepAliveAudioEnsure();
    __block BOOL handlerRan = NO;
    gTweakFixBackgroundTask = [app beginBackgroundTaskWithExpirationHandler:^{
        handlerRan = YES;
        if (gTweakFixBackgroundTask != UIBackgroundTaskInvalid) {
            [[UIApplication sharedApplication] endBackgroundTask:gTweakFixBackgroundTask];
            gTweakFixBackgroundTask = UIBackgroundTaskInvalid;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            TweakFixKeepAliveTick();
        });
    }];
    TweakFixLog(@"[KeepAlive] 申请后台任务：%lu", (unsigned long)gTweakFixBackgroundTask);
    // 后台任务通常约 180 秒到期，提前续一次
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(120 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!handlerRan && KeepAliveEnabled()) {
            dispatch_async(dispatch_get_main_queue(), ^{
                TweakFixKeepAliveTick();
            });
        }
    });
}

static void TweakFixSetupKeepAlive(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (KeepAliveEnabled()) {
            TweakFixKeepAliveTick();
            TweakFixKeepAliveAudioStart();
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (KeepAliveEnabled()) {
            TweakFixKeepAliveTick();
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:AVAudioSessionInterruptionNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (type.integerValue == AVAudioSessionInterruptionTypeEnded) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                AVAudioSession *session = [AVAudioSession sharedInstance];
                [session setActive:YES error:nil];
                TweakFixKeepAliveAudioEnsure();
            });
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:AVAudioSessionMediaServicesWereResetNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        gTweakFixSilencePlayer = nil;
        TweakFixKeepAliveAudioEnsure();
    }];
    if (!gTweakFixKeepAliveTimer) {
        gTweakFixKeepAliveTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 repeats:YES block:^(NSTimer *t) {
            if (KeepAliveEnabled() && [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
                TweakFixKeepAliveAudioEnsure();
            }
        }];
    }
    if (KeepAliveEnabled()) {
        TweakFixKeepAliveAudioStart();
    }
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillEnterForegroundNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (gTweakFixBackgroundTask != UIBackgroundTaskInvalid) {
            [[UIApplication sharedApplication] endBackgroundTask:gTweakFixBackgroundTask];
            gTweakFixBackgroundTask = UIBackgroundTaskInvalid;
        }
    }];
}

%ctor {
    %init(TweakFixBase);
    %init(TweakFixSpotlightBundle);
    %init(TweakFixTop);
    %init(TweakFixTabBarOffset); // 底栏下沉：独立于液态开关，始终生效
    %init(TweakFixForwardHook);
    %init(TweakFixLogicCapture); // 捕获最近打开的聊天控制器，用于图片按会话名定位
    %init(TweakFixVideoMirror);

    // 本地发送 API：跟随配置启停（默认开启，端口 8787）
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TweakFixHTTPRestartServerIfNeeded();
        TweakFixSetupKeepAlive();
    });
}
