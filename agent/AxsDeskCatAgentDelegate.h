#pragma once

#import <UIKit/UIKit.h>

// 独立的宿主 App：SpringBoard 里 WKWebView 的 WebContent 会被系统直接掐掉，
// 所以先在一个正常 App 进程里跑同一套网页，确认引擎、资源、WebGL 都没问题。
@interface AxsDeskCatAgentDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

@end
