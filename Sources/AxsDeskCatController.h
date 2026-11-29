#pragma once

#import <UIKit/UIKit.h>
#import "AxsDeskCatGestureView.h"

/**
 * 猫的宿主控制器（跑在 SpringBoard）。
 *
 * 与 mac 版 deskcat.py 的对应关系：
 *   Pet(NSWindow + WKWebView + NSTimer + CGEventTap)  →  AxsDeskCatController(UIWindow + WKWebView)
 *   NSStatusBar 菜单栏                                 →  长按猫身弹出的 action sheet
 *   右键菜单 popUpMenu                                 →  同一个 action sheet
 *   CGEventTap 全局键鼠                                →  猫窗触摸 + AxsDeskCatKeys 跨进程按键
 */
@interface AxsDeskCatController : NSObject <AxsDeskCatInputHandler>

+ (instancetype)axs_deskcat_shared;

/// 幂等：重复调用只做一次。必须在主线程。
- (void)axs_deskcat_start;

/// 配置变化后重新取快照并下发到网页。
- (void)axs_deskcat_applyPreferences;

@end
