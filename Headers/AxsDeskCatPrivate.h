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

// 锁屏状态查询：只用来判断现在该不该隐藏窗口，拿不到就按「不隐藏」处理。
@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end
