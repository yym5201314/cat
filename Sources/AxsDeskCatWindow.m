#import "AxsDeskCatWindow.h"

@implementation AxsDeskCatWindow

// 允许收触摸，但绝不成为 key window —— 这是「永不抢焦点」在 iOS 上的等价写法。
- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeFocused {
    return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01) return nil;

    if (self.axs_deskcat_allowsFullInteraction) {
        return [super hitTest:point withEvent:event];
    }

    // 弹窗被塞进本窗口时才放开整屏命中；系统多数情况下给弹窗单开一个窗口，
    // 那种情况继续穿透即可，弹窗自己能收到触摸。
    UIViewController *presented = self.rootViewController.presentedViewController;
    if (presented && presented.view.window == self) {
        return [super hitTest:point withEvent:event];
    }

    // 命中窗口本体说明这点不在猫身上（猫容器是唯一的可交互子视图），
    // 返回 nil 让触摸穿透到底下的 App / 系统弹窗。
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit;
}

@end
