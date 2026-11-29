#import "AxsDeskCatKeyBridge.h"

#import "AxsDeskCatKeyCodes.h"

static NSString * const kAxsDeskCatKeyPortName = @"com.axs.deskcat.keys";
static NSString * const kAxsDeskCatKeyDownPrefix = @"com.axs.deskcat.kd.";
static NSString * const kAxsDeskCatKeyUpPrefix = @"com.axs.deskcat.ku.";

static AxsDeskCatKeyBridge *gAxsDeskCatKeyBridge = nil;

@interface AxsDeskCatKeyBridge ()
@property (nonatomic, copy) void (^axs_deskcat_handler)(NSString *code, BOOL down);
@property (nonatomic, assign) CFMessagePortRef axs_deskcat_port;
@property (nonatomic, assign) BOOL axs_deskcat_observing;
@end

static void axs_deskcat_key_dispatch(AxsDeskCatKeyBridge *bridge, NSString *code, BOOL down) {
    if (code.length == 0) return;
    void (^handler)(NSString *, BOOL) = bridge.axs_deskcat_handler;
    if (!handler) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ handler(code, down); });
        return;
    }
    handler(code, down);
}

// 通道一：CFMessagePort，能连上时延迟最低。
static CFDataRef axs_deskcat_key_callout(CFMessagePortRef port, SInt32 msgid, CFDataRef data, void *info) {
    if (!data) return NULL;
    NSString *message = [[NSString alloc] initWithData:(__bridge NSData *)data encoding:NSUTF8StringEncoding];
    if (message.length < 3) return NULL;

    NSString *prefix = [message substringToIndex:2];
    NSString *code = [message substringFromIndex:2];
    BOOL down = [prefix isEqualToString:@"d:"];
    if (!down && ![prefix isEqualToString:@"u:"]) return NULL;

    axs_deskcat_key_dispatch((__bridge AxsDeskCatKeyBridge *)info, code, down);
    return NULL;
}

// 通道二：Darwin 通知。App 进程的沙盒不拦 notify_post，微信这类第三方 App 也能送到。
static void axs_deskcat_key_notify(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                   const void *object, CFDictionaryRef info) {
    if (!name || !observer) return;
    NSString *full = (__bridge NSString *)name;
    NSString *prefix = nil;
    BOOL down = NO;
    if ([full hasPrefix:kAxsDeskCatKeyDownPrefix]) {
        prefix = kAxsDeskCatKeyDownPrefix;
        down = YES;
    } else if ([full hasPrefix:kAxsDeskCatKeyUpPrefix]) {
        prefix = kAxsDeskCatKeyUpPrefix;
    } else {
        return;
    }
    axs_deskcat_key_dispatch((__bridge AxsDeskCatKeyBridge *)observer,
                             [full substringFromIndex:prefix.length], down);
}

@implementation AxsDeskCatKeyBridge

+ (instancetype)axs_deskcat_shared {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gAxsDeskCatKeyBridge = [[self alloc] init];
    });
    return gAxsDeskCatKeyBridge;
}

- (void)dealloc {
    if (_axs_deskcat_port) {
        CFMessagePortInvalidate(_axs_deskcat_port);
        CFRelease(_axs_deskcat_port);
        _axs_deskcat_port = NULL;
    }
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

- (void)axs_deskcat_startWithHandler:(void (^)(NSString *, BOOL))handler {
    self.axs_deskcat_handler = handler;
    [self axs_deskcat_startPort];
    [self axs_deskcat_startNotifications];
}

- (void)axs_deskcat_startPort {
    if (self.axs_deskcat_port) return;
    CFMessagePortContext context = {0, (__bridge void *)self, NULL, NULL, NULL};
    Boolean shouldFreeInfo = false;
    CFMessagePortRef port = CFMessagePortCreateLocal(kCFAllocatorDefault,
                                                     (__bridge CFStringRef)kAxsDeskCatKeyPortName,
                                                     axs_deskcat_key_callout,
                                                     &context,
                                                     &shouldFreeInfo);
    if (!port) return;      // 端口已被占用（重复 start）就放弃，绝不在 SpringBoard 里抛异常
    self.axs_deskcat_port = port;
    CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(kCFAllocatorDefault, port, 0);
    if (source) {
        // 收报回到主 run loop，后面可以直接改场景。
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
    }
}

- (void)axs_deskcat_startNotifications {
    if (self.axs_deskcat_observing) return;
    self.axs_deskcat_observing = YES;
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSString *code in axs_deskcat_key_codes()) {
        for (NSNumber *down in @[@YES, @NO]) {
            NSString *name = axs_deskcat_key_notification_name(code, down.boolValue);
            CFNotificationCenterAddObserver(center, (__bridge const void *)self,
                                            axs_deskcat_key_notify,
                                            (__bridge CFStringRef)name, NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
        }
    }
}

@end
