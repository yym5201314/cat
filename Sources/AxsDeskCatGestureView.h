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
 * iOS 上没有全局鼠标，触摸本身就在猫身上，所以这里只做一件事：
 * 把一次触摸翻译成场景认识的按下 / 移动 / 抬起，再叠上双击、拖动、长按。
 */
@interface AxsDeskCatGestureView : UIView
@property (nonatomic, weak) id<AxsDeskCatInputHandler> axs_deskcat_handler;
@end
