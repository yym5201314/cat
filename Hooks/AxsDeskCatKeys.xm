#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>

#import "AxsDeskCatPrivate.h"
#import "AxsDeskCatKeyCodes.h"

/**
 * 键盘发送端（挂到 App 进程，见 AxsDeskCatKeys.plist）。
 *
 * mac 版靠 CGEventTap 在宿主进程里旁听全局键盘；iOS 的软键盘输入发生在
 * 「正在打字的那个 App 进程」内部，宿主看不到，所以这里只做一件事：
 * 被 hook 到 insertText / deleteBackward 时，把键名通过 CFMessagePort 发给 SpringBoard。
 *
 * 这条 dylib 的约束：不建视图、不读配置、端口连不上就静默失败 —— 它会挂进很多 App，
 * 任何一次异常都是「某个 App 打字就闪退」。
 */
static CFMessagePortRef gAxsDeskCatKeyPort = NULL;
static CFTimeInterval gAxsDeskCatKeyPortFailedAt = 0;

static CFMessagePortRef axs_deskcat_keys_port(void) {
    if (gAxsDeskCatKeyPort) return gAxsDeskCatKeyPort;
    CFTimeInterval now = CACurrentMediaTime();
    if (gAxsDeskCatKeyPortFailedAt > 0 && now - gAxsDeskCatKeyPortFailedAt < 5.0) return NULL;
    gAxsDeskCatKeyPort = CFMessagePortCreateRemote(kCFAllocatorDefault, CFSTR("com.axs.deskcat.keys"));
    if (!gAxsDeskCatKeyPort) gAxsDeskCatKeyPortFailedAt = now;
    return gAxsDeskCatKeyPort;
}

static void axs_deskcat_keys_send(NSString *code, BOOL down) {
    if (code.length == 0) return;

    // 通道一：Darwin 通知，方向和 code 都编在名字里。App 沙盒不拦 notify_post，
    // 微信这类第三方 App 也能送到 SpringBoard。
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)axs_deskcat_key_notification_name(code, down),
                                         NULL, NULL, true);

    // 通道二：CFMessagePort，能连上时延迟更低；连不上就算了。
    CFMessagePortRef port = axs_deskcat_keys_port();
    if (!port) return;
    NSString *message = [NSString stringWithFormat:@"%@%@", down ? @"d:" : @"u:", code];
    NSData *payload = [message dataUsingEncoding:NSUTF8StringEncoding];
    if (!payload) return;
    // 超时给得很短：SpringBoard 卡住时宁可丢一次按键，也不能拖慢用户打字。
    CFMessagePortSendRequest(port, down ? 1 : 0, (__bridge CFDataRef)payload, 0.02, 0.02, NULL, NULL);
}

static void axs_deskcat_keys_tap(NSString *code) {
    axs_deskcat_keys_send(code, YES);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.09 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        axs_deskcat_keys_send(code, NO);
    });
}

/// 字符 → DOM KeyboardEvent.code。返回 nil 表示这个字符不在画出来的那块键盘上（例如中文候选词）。
static NSString *axs_deskcat_keys_codeForText(NSString *text, BOOL *needsShift) {
    if (needsShift) *needsShift = NO;
    if (text.length != 1) return nil;
    unichar c = [text characterAtIndex:0];

    if (c >= 'a' && c <= 'z') return [NSString stringWithFormat:@"Key%c", (char)(c - 'a' + 'A')];
    if (c >= 'A' && c <= 'Z') {
        if (needsShift) *needsShift = YES;
        return [NSString stringWithFormat:@"Key%c", (char)c];
    }
    if (c >= '0' && c <= '9') return [NSString stringWithFormat:@"Digit%c", (char)c];

    static NSDictionary<NSNumber *, NSArray<NSString *> *> *plain;
    static NSDictionary<NSNumber *, NSArray<NSString *> *> *shifted;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        plain = @{
            @(' ') : @[@"Space"], @('\n') : @[@"Enter"], @('\t') : @[@"Tab"],
            @('-') : @[@"Minus"], @('=') : @[@"Equal"],
            @('[') : @[@"BracketLeft"], @(']') : @[@"BracketRight"], @('\\') : @[@"Backslash"],
            @(';') : @[@"Semicolon"], @('\'') : @[@"Quote"],
            @(',') : @[@"Comma"], @('.') : @[@"Period"], @('/') : @[@"Slash"],
            @('`') : @[@"Backquote"],
        };
        shifted = @{
            @('!') : @[@"Digit1"], @('@') : @[@"Digit2"], @('#') : @[@"Digit3"], @('$') : @[@"Digit4"],
            @('%') : @[@"Digit5"], @('^') : @[@"Digit6"], @('&') : @[@"Digit7"], @('*') : @[@"Digit8"],
            @('(') : @[@"Digit9"], @(')') : @[@"Digit0"],
            @('_') : @[@"Minus"], @('+') : @[@"Equal"],
            @('{') : @[@"BracketLeft"], @('}') : @[@"BracketRight"], @('|') : @[@"Backslash"],
            @(':') : @[@"Semicolon"], @('"') : @[@"Quote"],
            @('<') : @[@"Comma"], @('>') : @[@"Period"], @('?') : @[@"Slash"], @('~') : @[@"Backquote"],
        };
    });

    NSArray<NSString *> *plainHit = plain[@(c)];
    if (plainHit) return plainHit.firstObject;
    NSArray<NSString *> *shiftHit = shifted[@(c)];
    if (shiftHit) {
        if (needsShift) *needsShift = YES;
        return shiftHit.firstObject;
    }
    return nil;
}

// 同一个字符可能先后经过 insertText:withAlternativePredictions: 和 insertText:，
// 用时间戳去重，避免一次按键在猫身上压两下。
static CFTimeInterval gAxsDeskCatLastEmit = 0;
static NSString *gAxsDeskCatLastCode = nil;

static void axs_deskcat_keys_emit_text(NSString *text) {
    if (![text isKindOfClass:[NSString class]]) return;
    BOOL needsShift = NO;
    NSString *code = axs_deskcat_keys_codeForText(text, &needsShift);
    if (!code) return;
    CFTimeInterval now = CACurrentMediaTime();
    if ([code isEqualToString:gAxsDeskCatLastCode] && now - gAxsDeskCatLastEmit < 0.03) return;
    gAxsDeskCatLastCode = code;
    gAxsDeskCatLastEmit = now;

    if (needsShift) axs_deskcat_keys_send(@"ShiftLeft", YES);
    axs_deskcat_keys_tap(code);
    if (needsShift) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            axs_deskcat_keys_send(@"ShiftLeft", NO);
        });
    }
}

%hook UIKeyboardImpl

// iOS 16.5 上真实存在的是带预测参数的版本（16.5-api/UIKeyboardImpl.h:1035），
// 无参的 insertText: 只在更老的系统里有，所以两个都挂。
- (void)insertText:(id)text withAlternativePredictions:(id)predictions {
    %orig;
    axs_deskcat_keys_emit_text(text);
}

- (void)insertText:(NSString *)text {
    %orig;
    axs_deskcat_keys_emit_text(text);
}

- (void)deleteBackward {
    %orig;
    axs_deskcat_keys_tap(@"Backspace");
}

%end
