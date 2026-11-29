#import "AxsDeskCatGestureView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const NSTimeInterval kAxsDeskCatDoubleTapWindow = 0.34;
static const CGFloat kAxsDeskCatDoubleTapSlop = 14.0;
static const CGFloat kAxsDeskCatDragSlop = 8.0;
static const NSTimeInterval kAxsDeskCatLongPressDelay = 0.65;

@implementation AxsDeskCatGestureView {
    UITouch *_axs_deskcatActiveTouch;
    NSTimer *_axs_deskcatLongPressTimer;
    NSTimeInterval _axs_deskcatLastTapAt;
    CGPoint _axs_deskcatLastTapScreen;
    CGPoint _axs_deskcatDownScreen;
    CGPoint _axs_deskcatGrabOffset;
    BOOL _axs_deskcatHeadTouch;
    BOOL _axs_deskcatDragging;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.multipleTouchEnabled = NO;
        self.exclusiveTouch = YES;
    }
    return self;
}

- (void)axs_deskcat_cancelLongPress {
    [_axs_deskcatLongPressTimer invalidate];
    _axs_deskcatLongPressTimer = nil;
}

- (void)axs_deskcat_longPressFired {
    _axs_deskcatLongPressTimer = nil;
    if (!_axs_deskcatActiveTouch || _axs_deskcatDragging) return;
    CGPoint local = [_axs_deskcatActiveTouch locationInView:self];
    [self.axs_deskcat_handler axs_deskcat_inputLongPressAtPoint:local];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // 只认第一根手指：两根手指同时揉猫没有意义，反而会打断拖动判定。
    if (_axs_deskcatActiveTouch) return;
    UITouch *touch = touches.anyObject;
    if (!touch) return;

    _axs_deskcatActiveTouch = touch;
    CGPoint screen = [touch locationInView:self.window];
    CGPoint local = [touch locationInView:self];
    NSTimeInterval now = CACurrentMediaTime();

    BOOL doubleTap = (now - _axs_deskcatLastTapAt < kAxsDeskCatDoubleTapWindow) &&
        hypot(screen.x - _axs_deskcatLastTapScreen.x, screen.y - _axs_deskcatLastTapScreen.y) < kAxsDeskCatDoubleTapSlop;
    if (doubleTap) {
        _axs_deskcatLastTapAt = 0;
        _axs_deskcatActiveTouch = nil;
        [self.axs_deskcat_handler axs_deskcat_inputDownAtPoint:local];
        [self.axs_deskcat_handler axs_deskcat_inputUpAtPoint:local];
        [self.axs_deskcat_handler axs_deskcat_inputDoubleTap];
        return;
    }

    _axs_deskcatLastTapAt = now;
    _axs_deskcatLastTapScreen = screen;
    _axs_deskcatDownScreen = screen;
    _axs_deskcatDragging = NO;
    _axs_deskcatHeadTouch = [self.axs_deskcat_handler axs_deskcat_inputPointIsHead:local];

    [self.axs_deskcat_handler axs_deskcat_inputDownAtPoint:local];

    // 按在猫头上就是摸猫（cat.js 自己处理长按），按在身上按住才出菜单。
    if (!_axs_deskcatHeadTouch) {
        [self axs_deskcat_cancelLongPress];
        _axs_deskcatLongPressTimer = [NSTimer timerWithTimeInterval:kAxsDeskCatLongPressDelay
                                                            target:self
                                                          selector:@selector(axs_deskcat_longPressFired)
                                                          userInfo:nil
                                                           repeats:NO];
        // 触摸跟踪期间主 run loop 跑在 UITrackingRunLoopMode，默认模式的定时器不会走。
        [[NSRunLoop mainRunLoop] addTimer:_axs_deskcatLongPressTimer forMode:NSRunLoopCommonModes];
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = _axs_deskcatActiveTouch;
    if (!touch || ![touches containsObject:touch]) return;

    CGPoint screen = [touch locationInView:self.window];

    if (!_axs_deskcatDragging && !_axs_deskcatHeadTouch) {
        if (fabs(screen.x - _axs_deskcatDownScreen.x) + fabs(screen.y - _axs_deskcatDownScreen.y) > kAxsDeskCatDragSlop) {
            [self axs_deskcat_cancelLongPress];
            _axs_deskcatDragging = YES;
            // 基准必须是猫窗自己的原点（本视图铺满猫窗，转成窗口坐标即猫窗原点）。
            // 用 self.window.frame.origin 的话它恒为 (0,0)，算出来的是位移量，
            // 猫会先跳到左上角、松手后把左上角当位置存下来。
            CGPoint origin = [self convertPoint:CGPointZero toView:self.window];
            _axs_deskcatGrabOffset = CGPointMake(screen.x - origin.x, screen.y - origin.y);
        }
    }

    if (_axs_deskcatDragging) {
        CGPoint origin = CGPointMake(screen.x - _axs_deskcatGrabOffset.x,
                                     screen.y - _axs_deskcatGrabOffset.y);
        [self.axs_deskcat_handler axs_deskcat_inputDragToOrigin:origin];
    }

    // 窗口动过之后 local 会变，必须重新取，否则爪子会漂。
    [self.axs_deskcat_handler axs_deskcat_inputMoveToPoint:[touch locationInView:self]];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = _axs_deskcatActiveTouch;
    if (!touch || ![touches containsObject:touch]) return;
    [self axs_deskcat_finishWithPoint:[touch locationInView:self]];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = _axs_deskcatActiveTouch;
    if (!touch || ![touches containsObject:touch]) return;
    [self axs_deskcat_finishWithPoint:[touch locationInView:self]];
}

- (void)axs_deskcat_finishWithPoint:(CGPoint)point {
    [self axs_deskcat_cancelLongPress];
    BOOL wasDragging = _axs_deskcatDragging;
    _axs_deskcatDragging = NO;
    _axs_deskcatActiveTouch = nil;
    [self.axs_deskcat_handler axs_deskcat_inputUpAtPoint:point];
    if (wasDragging) {
        [self.axs_deskcat_handler axs_deskcat_inputDragDidEnd];
    }
}

@end
