#pragma once

#import <Foundation/Foundation.h>

/**
 * 跨进程按键接收端（跑在 SpringBoard 里）。
 *
 * iOS 的软键盘输入是在「正在打字的那个 App」进程内完成的，SpringBoard 看不到，
 * 所以 mac 版那种「在宿主进程里挂一个 CGEventTap 就完事」在这里不成立。
 * 做法：AxsDeskCatKeys 那条小 dylib 挂到 App 进程，敲键时把键名送过来，两条通道同时用：
 *   1. Darwin 通知 com.axs.deskcat.kd.<code> / .ku.<code>（App 沙盒不拦 notify_post，最稳）
 *   2. CFMessagePort 端口 com.axs.deskcat.keys，报文 "d:KeyA" / "u:KeyA"（能连上时更快）
 * 两条都收到也无所谓：同一次按下的重复消息不会产生第二次动作。
 */
@interface AxsDeskCatKeyBridge : NSObject
+ (instancetype)axs_deskcat_shared;
- (void)axs_deskcat_startWithHandler:(void (^)(NSString *code, BOOL down))handler;
@end
