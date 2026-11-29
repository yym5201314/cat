#pragma once

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>

// 桌面小猫用到的私有声明。只写实际调用到的；没在目标系统上验证过的不往里加。

@interface WKWebView (AxsDeskCatPrivate)
// 透明背景没有公开 API，只能走私有 setter；按 respondsToSelector 择一调用。
- (void)_setDrawsTransparentBackground:(BOOL)value;
- (void)_setDrawsBackground:(BOOL)value;
@end

// 软键盘输入只发生在「正在打字那个 App 的进程」里，所以键盘联动是一条极轻的
// dylib（AxsDeskCatKeys）挂在这些进程上，再用 CFMessagePort 把按键送回 SpringBoard。
@interface UIKeyboardImpl : NSObject
- (void)insertText:(NSString *)text;
- (void)deleteBackward;
@end

// 锁屏状态查询用的 SBLockScreenManager 是 SpringBoard 私有类，实现编在 SpringBoard
// 主程序里，SDK 没有可链接的 framework，直接按类名调用会在链接阶段报
// _OBJC_CLASS_$_SBLockScreenManager 未定义。签名参照 16.5-api/SBLockScreenManager.h，
// 只在 .m 里用 NSClassFromString(@"SBLockScreenManager") 运行时取实例，拿不到就按「不隐藏」处理。
@protocol AxsDeskCatLockScreenManager <NSObject>
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end
