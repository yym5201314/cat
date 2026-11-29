#pragma once

#import <UIKit/UIKit.h>

@protocol AxsDeskCatInputHandler <NSObject>
/// 以下点位都是「猫窗内部坐标」，和网页里的 clientX/clientY 同一套。
- (void)axs_deskcat_inputDownAtPoint:(CGPoint)point;
- (void)axs_deskcat_inputMoveToPoint:(CGPoint)point;
- (void)axs_deskcat_inputUpAtPoint:(CGPoint)point;
- (BOOL)axs_deskcat_inputPointIsHead:(CGPoint)point;
- (void)axs_deskcat_inputDoubleTap;
- (void)axs_deskcat_inputLongPressAtPoint:(CGPoint)point;
/// 拖动时给出窗口左上角该去的屏幕坐标。
- (void)axs_deskcat_inputDragToOrigin:(CGPoint)origin;
- (void)axs_deskcat_inputDragDidEnd;
@end

/**
 * 覆盖在猫窗上的透明触摸层。
 *
 * mac 版是靠 CGEventTap 旁听全局鼠标、再合成 DOM 事件喂给 cat.js；
 * iOS 上没有全局鼠标，触摸本身就在猫身上，所以这里只做同一件事：
 * 把一次触摸翻译成 cat.js 认识的 pointerdown / pointermove / pointerup。
 * 网页那一侧（cat.js、glue.js）完全不用改。
 */
@interface AxsDeskCatGestureView : UIView
@property (nonatomic, weak) id<AxsDeskCatInputHandler> axs_deskcat_handler;
@end
