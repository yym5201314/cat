#import "AxsDeskCatKeyBridge.h"

static NSString * const kAxsDeskCatKeyPortName = @"com.axs.deskcat.keys";

static AxsDeskCatKeyBridge *gAxsDeskCatKeyBridge = nil;

@interface AxsDeskCatKeyBridge ()
@property (nonatomic, copy) void (^axs_deskcat_handler)(NSString *code, BOOL down);
@property (nonatomic, assign) CFMessagePortRef axs_deskcat_port;
@end

static CFDataRef axs_deskcat_key_callout(CFMessagePortRef port, SInt32 msgid, CFDataRef data, void *info) {
    if (!data) return NULL;
    NSString *message = [[NSString alloc] initWithData:(__bridge NSData *)data encoding:NSUTF8StringEncoding];
    if (message.length < 3) return NULL;

    NSString *prefix = [message substringToIndex:2];
    NSString *code = [message substringFromIndex:2];
    BOOL down = [prefix isEqualToString:@"d:"];
    if (!down && ![prefix isEqualToString:@"u:"]) return NULL;

    AxsDeskCatKeyBridge *bridge = (__bridge AxsDeskCatKeyBridge *)info;
    void (^handler)(NSString *, BOOL) = bridge.axs_deskcat_handler;
    if (handler) handler(code, down);
    return NULL;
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
}

- (void)axs_deskcat_startWithHandler:(void (^)(NSString *, BOOL))handler {
    self.axs_deskcat_handler = handler;
    if (self.axs_deskcat_port) return;

    CFMessagePortContext context = {0, (__bridge void *)self, NULL, NULL, NULL};
    Boolean shouldFreeInfo = false;
    CFMessagePortRef port = CFMessagePortCreateLocal(kCFAllocatorDefault,
                                                     (__bridge CFStringRef)kAxsDeskCatKeyPortName,
                                                     axs_deskcat_key_callout,
                                                     &context,
                                                     &shouldFreeInfo);
    if (!port) {
        // 端口已被占用（重复 start）就放弃，绝不在 SpringBoard 里抛异常。
        return;
    }
    self.axs_deskcat_port = port;
    CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(kCFAllocatorDefault, port, 0);
    if (source) {
        // 收报回到主 run loop，后面可以直接动 WebKit。
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
    }
}

@end
