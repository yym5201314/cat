#pragma once

#import <UIKit/UIKit.h>
#import <SceneKit/SceneKit.h>

// 原生版桌面小猫：SpringBoard 里跑不了 WKWebView（WebContent 会被系统直接终止），
// 所以网页那套 three.js 场景在这里用 SceneKit 重画一遍，效果对得上，且没有任何进程限制。
@interface AxsDeskCatScene : NSObject

+ (instancetype)axs_deskcat_scene;

/// 透明背景的 3D 视图，直接塞进浮层容器里用。
@property (nonatomic, readonly) SCNView *axs_deskcat_view;

/// 窗口不可见（锁屏 / 收起）时暂停渲染，避免空转耗电。
@property (nonatomic, assign) BOOL axs_deskcat_paused;

/// 是否已经出过至少一帧：用来判断 SceneKit 在 SpringBoard 里到底有没有画出来。
@property (nonatomic, readonly) BOOL axs_deskcat_hasRenderedFrame;

- (void)axs_deskcat_setCoat:(NSString *)coatID;
- (void)axs_deskcat_setSleepMinutes:(CGFloat)minutes;
- (void)axs_deskcat_setShowsDesk:(BOOL)shows;
- (void)axs_deskcat_setPressedKeys:(NSSet<NSString *> *)keys;

/// 触摸点在视图坐标系里；用来自转头、判定摸头。
- (void)axs_deskcat_pointerDownAtPoint:(CGPoint)point;
- (void)axs_deskcat_pointerMoveToPoint:(CGPoint)point;
- (void)axs_deskcat_pointerUpAtPoint:(CGPoint)point;

- (void)axs_deskcat_spin;
- (void)axs_deskcat_sleepNow;
/// stretch / groom / roll
- (void)axs_deskcat_performAct:(NSString *)name;

@end
