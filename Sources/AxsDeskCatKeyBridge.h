#pragma once

#import <Foundation/Foundation.h>

/**
 * 跨进程按键接收端（跑在 SpringBoard 里）。
 *
 * iOS 的软键盘输入是在「正在打字的那个 App」进程内完成的，SpringBoard 看不到，
 * 所以 mac 版那种「在宿主进程里挂一个 CGEventTap 就完事」在这里不成立。
 * 做法：AxsDeskCatKeys 那条小 dylib 挂到 App 进程，敲键时把 "d:KeyA" 这样的
 * 短字符串通过 CFMessagePort 送到这里，再由这里喂给网页里的猫。
 *
 * 端口：com.axs.deskcat.keys
 * 报文：单个 UTF-8 字符串，"d:" = 按下，"u:" = 抬起。
 */
@interface AxsDeskCatKeyBridge : NSObject
+ (instancetype)axs_deskcat_shared;
- (void)axs_deskcat_startWithHandler:(void (^)(NSString *code, BOOL down))handler;
@end
