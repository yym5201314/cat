#pragma once

#import <UIKit/UIKit.h>

/**
 * 浮动猫窗。
 *
 * 对应 macOS 版的 NSWindow + setIgnoresMouseEvents:YES：
 * 窗口本身永远不吃触摸，只有落在猫身上的触摸才是我们的，
 * 其余位置一律在 hitTest 里返回 nil，事件直接落到下面那个 App。
 *
 * 另一个重点是 canBecomeKeyWindow 返回 NO：猫窗可以收触摸，但永远不会变成
 * key window，所以不会把用户正在打字的输入框顶掉、也不会收起键盘。
 */
@interface AxsDeskCatWindow : UIWindow

/// 全屏拦截（弹 action sheet 时临时打开，否则弹窗自己也点不到）。
@property (nonatomic, assign) BOOL axs_deskcat_allowsFullInteraction;

@end
