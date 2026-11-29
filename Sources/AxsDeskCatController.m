#import "AxsDeskCatController.h"

#import "AxsDeskCatConfig.h"
#import "AxsDeskCatGestureView.h"
#import "AxsDeskCatKeyBridge.h"
#import "AxsDeskCatPaths.h"
#import "AxsDeskCatPreferences.h"
#import "AxsDeskCatPrivate.h"
#import "AxsDeskCatScene.h"
#import "AxsDeskCatWindow.h"

#import <math.h>
#include <stdarg.h>

// 和 cat.js 的取景基准一致：网页按 400x340 设计，iOS 上整体乘一个缩放系数。
static const CGFloat kAxsDeskCatBaseWidth = 400.0;
static const CGFloat kAxsDeskCatBaseHeight = 340.0;

static NSArray<NSString *> *axs_deskcat_coatIDs(void) {
    return @[@"tuxedo", @"orange", @"tabby", @"calico", @"white", @"blue"];
}

static NSArray<NSString *> *axs_deskcat_coatNames(void) {
    return @[@"奶牛猫", @"橘猫", @"狸花猫", @"三花猫", @"白猫", @"蓝灰猫"];
}

static NSArray<NSNumber *> *axs_deskcat_scales(void) {
    return @[@0.45, @0.62, @0.85, @1.0];
}

static NSArray<NSString *> *axs_deskcat_scaleNames(void) {
    return @[@"小", @"中", @"大", @"超大"];
}

static NSArray<NSNumber *> *axs_deskcat_sleeps(void) {
    return @[@1, @2, @5, @15, @120];
}

static NSArray<NSString *> *axs_deskcat_sleepNames(void) {
    return @[@"1 分钟", @"2 分钟", @"5 分钟", @"15 分钟", @"几乎不睡"];
}

/// 只有身体椭圆和桌上键盘那一条吃触摸，其余位置继续穿透给下面的 App。
@interface AxsDeskCatContainerView : UIView
/// 「锁定位置」时整块让开触摸，点猫等于点下面的 App。
@property (nonatomic, assign) BOOL axs_deskcat_ignoresTouches;
@end

@implementation AxsDeskCatContainerView

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.axs_deskcat_ignoresTouches) return NO;
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return NO;
    CGFloat nx = point.x / size.width;
    CGFloat ny = point.y / size.height;
    // 身体（含头、尾巴）取一个偏上的椭圆，和 deskcat.py 的 hit() 同一个模型。
    CGFloat dx = (nx - 0.5) / 0.30;
    CGFloat dy = (ny - 0.44) / 0.36;
    if (dx * dx + dy * dy <= 1.0) return YES;
    // 桌上那套小键盘 + 小老鼠。
    return nx > 0.06 && nx < 0.94 && ny > 0.55 && ny < 0.88;
}

@end

@interface AxsDeskCatController ()
@property (nonatomic, strong) AxsDeskCatWindow *axs_deskcat_window;
@property (nonatomic, strong) UIViewController *axs_deskcat_rootController;
@property (nonatomic, strong) AxsDeskCatContainerView *axs_deskcat_container;
@property (nonatomic, strong) AxsDeskCatScene *axs_deskcat_cat;
@property (nonatomic, strong) AxsDeskCatGestureView *axs_deskcat_touchView;
@property (nonatomic, strong) NSMutableSet<NSString *> *axs_deskcat_heldKeys;
@property (nonatomic, assign) BOOL axs_deskcat_started;
@property (nonatomic, assign) CGFloat axs_deskcat_lastSleep;
@property (nonatomic, copy) NSString *axs_deskcat_lastCoat;

// 私有方法先声明：锁屏通知的 C 回调在 @implementation 之前，需要看到这些签名。
- (void)axs_deskcat_updateVisibilityForLockState;
- (void)axs_deskcat_applyPreferences;
- (void)axs_deskcat_layoutDidChange;
- (void)axs_deskcat_preferencesChanged:(NSNotification *)note;
- (void)axs_deskcat_orientationChanged:(NSNotification *)note;
@end

static void axs_deskcat_lock_state_changed(CFNotificationCenterRef center, void *observer,
                                            CFStringRef name, const void *object, CFDictionaryRef info) {
    AxsDeskCatController *controller = (__bridge AxsDeskCatController *)observer;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [controller axs_deskcat_updateVisibilityForLockState];
    });
}

// 同时写 NSLog 和文件，方便在手机上看看到底卡在哪一步（SpringBoard 的 NSLog 不一定抓得到）。
static void axs_deskcat_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void axs_deskcat_log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[AxsDeskCat] %@", message);

    NSString *dir = [axs_deskcat_statePath() stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [dir stringByAppendingPathComponent:@"AxsDeskCat.log"];
    if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:nil];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) return;
    @try {
        [handle seekToEndOfFile];
        NSString *line = [NSString stringWithFormat:@"%.3f %@\n", CACurrentMediaTime(), message];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (NSException *e) {
        (void)e;
    } @finally {
        [handle closeFile];
    }
}

@implementation AxsDeskCatController

+ (instancetype)axs_deskcat_shared {
    static AxsDeskCatController *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _axs_deskcat_heldKeys = [NSMutableSet set];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(axs_deskcat_preferencesChanged:)
                                                     name:AxsDeskCatPreferencesChanged
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(axs_deskcat_orientationChanged:)
                                                     name:UIDeviceOrientationDidChangeNotification
                                                   object:nil];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self,
                                        axs_deskcat_lock_state_changed,
                                        CFSTR("com.apple.springboard.lockcomplete"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self,
                                        axs_deskcat_lock_state_changed,
                                        CFSTR("com.apple.springboard.lockstate"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

#pragma mark - 生命周期

- (void)axs_deskcat_start {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self axs_deskcat_start]; });
        return;
    }
    if (self.axs_deskcat_started) return;

    UIWindowScene *scene = [self axs_deskcat_activeScene];
    if (!scene) {
        // SpringBoard 刚起来时 scene 还没就绪，最多等 10 秒再放弃。
        static NSInteger attempts = 0;
        if (attempts++ < 20) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self axs_deskcat_start]; });
        }
        return;
    }
    self.axs_deskcat_started = YES;
    [self axs_deskcat_buildWithScene:scene];

    __weak typeof(self) weakSelf = self;
    [[AxsDeskCatKeyBridge axs_deskcat_shared] axs_deskcat_startWithHandler:^(NSString *code, BOOL down) {
        [weakSelf axs_deskcat_handleKey:code down:down];
    }];

    [self axs_deskcat_applyPreferences];
    [self axs_deskcat_updateVisibilityForLockState];
}

- (UIWindowScene *)axs_deskcat_activeScene {
    UIWindowScene *fallback = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) return windowScene;
        if (!fallback) fallback = windowScene;
    }
    return fallback;
}

- (void)axs_deskcat_buildWithScene:(UIWindowScene *)scene {
    self.axs_deskcat_window = [[AxsDeskCatWindow alloc] initWithWindowScene:scene];
    // 高于系统弹窗层级，才能压在所有 App 之上；猫只占屏幕一角，穿透也还在。
    self.axs_deskcat_window.windowLevel = UIWindowLevelAlert + 10.0;
    self.axs_deskcat_window.backgroundColor = [UIColor clearColor];
    self.axs_deskcat_window.opaque = NO;
    self.axs_deskcat_window.frame = scene.coordinateSpace.bounds;

    self.axs_deskcat_rootController = [[UIViewController alloc] init];
    self.axs_deskcat_rootController.view.backgroundColor = [UIColor clearColor];
    // 根视图不参与命中，否则整屏都会吃掉触摸。
    self.axs_deskcat_rootController.view.userInteractionEnabled = NO;
    self.axs_deskcat_window.rootViewController = self.axs_deskcat_rootController;

    self.axs_deskcat_container = [[AxsDeskCatContainerView alloc] initWithFrame:CGRectZero];
    self.axs_deskcat_container.backgroundColor = [UIColor clearColor];
    self.axs_deskcat_container.opaque = NO;
    [self.axs_deskcat_window addSubview:self.axs_deskcat_container];

    // 原生 SceneKit 场景：SpringBoard 里跑不了 WKWebView（WebContent 会被系统直接终止），
    // 所以猫直接用 SceneKit 画，视图透明、不参与命中。
    self.axs_deskcat_cat = [AxsDeskCatScene axs_deskcat_scene];
    self.axs_deskcat_cat.axs_deskcat_view.frame = CGRectZero;
    [self.axs_deskcat_container addSubview:self.axs_deskcat_cat.axs_deskcat_view];

    self.axs_deskcat_touchView = [[AxsDeskCatGestureView alloc] initWithFrame:CGRectZero];
    self.axs_deskcat_touchView.axs_deskcat_handler = self;
    [self.axs_deskcat_container addSubview:self.axs_deskcat_touchView];

    [self axs_deskcat_layoutCat];

    axs_deskcat_log(@"启动：scene=%@ window=%@ container=%@",
                    NSStringFromCGRect(scene.coordinateSpace.bounds),
                    NSStringFromCGRect(self.axs_deskcat_window.bounds),
                    NSStringFromCGRect(self.axs_deskcat_container.frame));
    self.axs_deskcat_window.hidden = NO;
    axs_deskcat_log(@"窗口已显示：hidden=%d level=%.0f", self.axs_deskcat_window.hidden,
                    self.axs_deskcat_window.windowLevel);

    // 不调用 makeKeyAndVisible：那会把猫窗变成 key window，抢走正在打字的焦点。
    [self.axs_deskcat_window setNeedsLayout];
    [self.axs_deskcat_window layoutIfNeeded];

    // 2 秒后回报一次：SceneKit 在 SpringBoard 里到底有没有真的画出帧。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AxsDeskCatController *controller = weakSelf;
        if (!controller) return;
        axs_deskcat_log(@"场景首帧=%d paused=%d",
                        [controller.axs_deskcat_cat axs_deskcat_hasRenderedFrame],
                        controller.axs_deskcat_cat.axs_deskcat_paused);
    });
}

#pragma mark - 布局

- (void)axs_deskcat_preferencesChanged:(NSNotification *)note {
    [self axs_deskcat_applyPreferences];
}

- (void)axs_deskcat_orientationChanged:(NSNotification *)note {
    [self axs_deskcat_layoutDidChange];
}

- (void)axs_deskcat_layoutDidChange {
    if (!self.axs_deskcat_window) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!self.axs_deskcat_window.windowScene) return;
        self.axs_deskcat_window.frame = self.axs_deskcat_window.windowScene.coordinateSpace.bounds;
        [self axs_deskcat_layoutCat];
    });
}

- (void)axs_deskcat_layoutCat {
    if (!self.axs_deskcat_window) return;
    CGRect bounds = self.axs_deskcat_window.bounds;
    if (CGRectIsEmpty(bounds)) return;

    CGFloat scale = [[AxsDeskCatConfig axs_deskcat_shared] axs_deskcat_scale];
    CGFloat width = round(kAxsDeskCatBaseWidth * scale);
    CGFloat height = round(kAxsDeskCatBaseHeight * scale);

    NSDictionary *state = [self axs_deskcat_savedState];
    CGFloat x, y;
    if (state[@"x"] && state[@"y"]) {
        x = [state[@"x"] doubleValue];
        y = [state[@"y"] doubleValue];
    } else {
        // 默认贴右侧、约屏幕高度 55% 处收脚：既避开 Dock，也避开多数 App 弹出键盘的区域
        // （键盘在别的进程里，SpringBoard 收不到键盘通知，只能靠位置预先让开）。
        x = CGRectGetWidth(bounds) - width - 12.0;
        y = MAX(CGRectGetHeight(bounds) * 0.55 - height, 60.0);
    }
    // 换过机型 / 转过屏之后别让猫跑到屏幕外。
    x = MIN(MAX(x, -width * 0.3), CGRectGetWidth(bounds) - width * 0.6);
    y = MIN(MAX(y, 0.0), CGRectGetHeight(bounds) - height * 0.45);

    CGRect rect = CGRectMake(round(x), round(y), width, height);
    if (CGRectEqualToRect(self.axs_deskcat_container.frame, rect) &&
        CGRectEqualToRect(self.axs_deskcat_cat.axs_deskcat_view.frame,
                          self.axs_deskcat_container.bounds)) {
        return;
    }
    self.axs_deskcat_container.frame = rect;
    self.axs_deskcat_cat.axs_deskcat_view.frame = self.axs_deskcat_container.bounds;
    self.axs_deskcat_touchView.frame = self.axs_deskcat_container.bounds;
}

#pragma mark - 位置持久化

- (NSDictionary *)axs_deskcat_savedState {
    NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:axs_deskcat_statePath()];
    return [state isKindOfClass:[NSDictionary class]] ? state : @{};
}

- (void)axs_deskcat_saveState {
    if (!self.axs_deskcat_container) return;
    NSString *path = axs_deskcat_statePath();
    NSMutableDictionary *state = [[self axs_deskcat_savedState] mutableCopy];
    state[@"x"] = @((NSInteger)lround(CGRectGetMinX(self.axs_deskcat_container.frame)));
    state[@"y"] = @((NSInteger)lround(CGRectGetMinY(self.axs_deskcat_container.frame)));
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [state writeToFile:path atomically:YES];
}

#pragma mark - 配置

- (void)axs_deskcat_applyPreferences {
    if (!self.axs_deskcat_window) return;
    AxsDeskCatConfig *config = [AxsDeskCatConfig axs_deskcat_shared];
    [self axs_deskcat_layoutCat];

    if (![config axs_deskcat_isEnabled]) {
        self.axs_deskcat_window.hidden = YES;
        return;
    }
    [self axs_deskcat_updateVisibilityForLockState];

    if (!self.axs_deskcat_cat) return;

    // 毛色 / 睡眠时间只在真的变了时才下发，避免每改一个开关就把猫重建一遍。
    NSString *coat = [config axs_deskcat_coat];
    CGFloat sleep = [config axs_deskcat_sleepMinutes];
    BOOL coatChanged = !(self.axs_deskcat_lastCoat && [coat isEqualToString:self.axs_deskcat_lastCoat]);
    BOOL sleepChanged = fabs(self.axs_deskcat_lastSleep - sleep) > 0.01;
    if (coatChanged || sleepChanged) {
        self.axs_deskcat_lastCoat = coat;
        self.axs_deskcat_lastSleep = sleep;
        [self.axs_deskcat_cat axs_deskcat_setCoat:coat];
        [self.axs_deskcat_cat axs_deskcat_setSleepMinutes:sleep];
    }
    [self.axs_deskcat_cat axs_deskcat_setShowsDesk:[config axs_deskcat_showsDesk]];
    // 「锁定位置」= 触摸穿透，点猫等于点下面的 App。
    self.axs_deskcat_container.axs_deskcat_ignoresTouches = [config axs_deskcat_isLocked];
    if (![config axs_deskcat_followKeys]) {
        [self.axs_deskcat_heldKeys removeAllObjects];
        [self.axs_deskcat_cat axs_deskcat_setPressedKeys:[NSSet set]];
    }
}

- (void)axs_deskcat_updateVisibilityForLockState {
    if (!self.axs_deskcat_window) return;
    AxsDeskCatConfig *config = [AxsDeskCatConfig axs_deskcat_shared];
    // 原生场景不需要区分「诊断阶段」：没有页面要等，锁屏就暂停渲染。
    BOOL visible = [config axs_deskcat_isEnabled];
    if (!self.axs_deskcat_cat) visible = NO;

    BOOL locked = NO;
    if ([config axs_deskcat_pausesWhenLocked]) {
        // SBLockScreenManager 是 SpringBoard 私有类，SDK 不导出符号，只能用运行时查找。
        Class lockManagerClass = NSClassFromString(@"SBLockScreenManager");
        id<AxsDeskCatLockScreenManager> manager = [(id<AxsDeskCatLockScreenManager>)lockManagerClass sharedInstance];
        if ([manager respondsToSelector:@selector(isUILocked)]) locked = [manager isUILocked];
    }
    if (locked) visible = NO;

    // 不可见时停掉渲染：SceneKit 不停会一直按 30fps 白耗电。
    self.axs_deskcat_cat.axs_deskcat_paused = !visible;

    BOOL wasHidden = self.axs_deskcat_window.hidden;
    self.axs_deskcat_window.hidden = !visible;
    if (wasHidden != self.axs_deskcat_window.hidden) {
        axs_deskcat_log(@"窗口可见性：hidden=%d locked=%d enabled=%d",
                        self.axs_deskcat_window.hidden, locked,
                        [config axs_deskcat_isEnabled]);
    }
}

#pragma mark - 输入

- (void)axs_deskcat_inputDownAtPoint:(CGPoint)point {
    [self.axs_deskcat_cat axs_deskcat_pointerDownAtPoint:point];
}

- (void)axs_deskcat_inputMoveToPoint:(CGPoint)point {
    [self.axs_deskcat_cat axs_deskcat_pointerMoveToPoint:point];
}

- (void)axs_deskcat_inputUpAtPoint:(CGPoint)point {
    [self.axs_deskcat_cat axs_deskcat_pointerUpAtPoint:point];
}

- (BOOL)axs_deskcat_inputPointIsHead:(CGPoint)point {
    CGSize size = self.axs_deskcat_container.bounds.size;
    if (size.width <= 0 || size.height <= 0) return NO;
    CGFloat nx = point.x / size.width;
    CGFloat ny = point.y / size.height;
    return nx > 0.30 && nx < 0.70 && ny > 0.02 && ny < 0.42;
}

- (void)axs_deskcat_inputDoubleTap {
    [self.axs_deskcat_cat axs_deskcat_spin];
}

- (void)axs_deskcat_inputDragToOrigin:(CGPoint)origin {
    if (!self.axs_deskcat_container) return;
    CGRect bounds = self.axs_deskcat_window.bounds;
    CGFloat width = CGRectGetWidth(self.axs_deskcat_container.frame);
    CGFloat height = CGRectGetHeight(self.axs_deskcat_container.frame);
    origin.x = MIN(MAX(origin.x, -width * 0.3), CGRectGetWidth(bounds) - width * 0.6);
    origin.y = MIN(MAX(origin.y, 0.0), CGRectGetHeight(bounds) - height * 0.45);
    CGRect frame = self.axs_deskcat_container.frame;
    frame.origin = origin;
    self.axs_deskcat_container.frame = frame;
}

- (void)axs_deskcat_inputDragDidEnd {
    [self axs_deskcat_saveState];
}

- (void)axs_deskcat_handleKey:(NSString *)code down:(BOOL)down {
    if (code.length == 0) return;
    if (![[AxsDeskCatConfig axs_deskcat_shared] axs_deskcat_followKeys]) return;
    if (down) [self.axs_deskcat_heldKeys addObject:code];
    else [self.axs_deskcat_heldKeys removeObject:code];
    [self.axs_deskcat_cat axs_deskcat_setPressedKeys:self.axs_deskcat_heldKeys];
}

#pragma mark - 长按菜单

- (void)axs_deskcat_inputLongPressAtPoint:(CGPoint)point {
    UIViewController *presenter = self.axs_deskcat_rootController;
    if (!presenter || presenter.presentedViewController) return;

    AxsDeskCatConfig *config = [AxsDeskCatConfig axs_deskcat_shared];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"桌面小猫"
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;

    [sheet addAction:[UIAlertAction actionWithTitle:@"转一圈" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf.axs_deskcat_cat axs_deskcat_spin];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"去睡觉" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf.axs_deskcat_cat axs_deskcat_sleepNow];
    }]];

    NSString *coat = [config axs_deskcat_coat];
    NSUInteger coatIndex = [axs_deskcat_coatIDs() indexOfObject:coat];
    if (coatIndex == NSNotFound) coatIndex = 0;
    NSString *coatTitle = [NSString stringWithFormat:@"毛色：%@", axs_deskcat_coatNames()[coatIndex]];
    [sheet addAction:[UIAlertAction actionWithTitle:coatTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSUInteger next = (coatIndex + 1) % axs_deskcat_coatIDs().count;
        axs_deskcat_writePreference(@"coat", axs_deskcat_coatIDs()[next], NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    CGFloat scale = [config axs_deskcat_scale];
    NSUInteger scaleIndex = 1;
    for (NSUInteger i = 0; i < axs_deskcat_scales().count; i++) {
        if (fabs(axs_deskcat_scales()[i].doubleValue - scale) < 0.07) { scaleIndex = i; break; }
    }
    NSString *scaleTitle = [NSString stringWithFormat:@"大小：%@", axs_deskcat_scaleNames()[scaleIndex]];
    [sheet addAction:[UIAlertAction actionWithTitle:scaleTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSUInteger next = (scaleIndex + 1) % axs_deskcat_scales().count;
        axs_deskcat_writePreference(@"scale", axs_deskcat_scales()[next], NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    CGFloat sleep = [config axs_deskcat_sleepMinutes];
    NSUInteger sleepIndex = 3;
    for (NSUInteger i = 0; i < axs_deskcat_sleeps().count; i++) {
        if (fabs(axs_deskcat_sleeps()[i].doubleValue - sleep) < 0.5) { sleepIndex = i; break; }
    }
    NSString *sleepTitle = [NSString stringWithFormat:@"睡着时间：%@", axs_deskcat_sleepNames()[sleepIndex]];
    [sheet addAction:[UIAlertAction actionWithTitle:sleepTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSUInteger next = (sleepIndex + 1) % axs_deskcat_sleeps().count;
        axs_deskcat_writePreference(@"sleepMinutes", axs_deskcat_sleeps()[next], NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    NSArray<NSArray<NSString *> *> *acts = @[@[@"stretch", @"伸懒腰"], @[@"groom", @"洗脸"], @[@"roll", @"打个滚"]];
    for (NSArray<NSString *> *entry in acts) {
        [sheet addAction:[UIAlertAction actionWithTitle:entry[1] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf.axs_deskcat_cat axs_deskcat_performAct:entry[0]];
        }]];
    }

    NSString *lockTitle = [config axs_deskcat_isLocked] ? @"解锁位置（恢复触摸）" : @"锁定位置（触摸穿透）";
    [sheet addAction:[UIAlertAction actionWithTitle:lockTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        axs_deskcat_writePreference(@"locked", @(![config axs_deskcat_isLocked]), NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    NSString *deskTitle = [config axs_deskcat_showsDesk] ? @"隐藏小键盘与鼠标" : @"显示小键盘与鼠标";
    [sheet addAction:[UIAlertAction actionWithTitle:deskTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        axs_deskcat_writePreference(@"showDesk", @(![config axs_deskcat_showsDesk]), NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    NSString *keysTitle = [config axs_deskcat_followKeys] ? @"关闭输入跟随" : @"开启输入跟随";
    [sheet addAction:[UIAlertAction actionWithTitle:keysTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        axs_deskcat_writePreference(@"followKeys", @(![config axs_deskcat_followKeys]), NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"收起小猫（到设置里再打开）" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        axs_deskcat_writePreference(@"enabled", @NO, NULL);
        [weakSelf axs_deskcat_applyPreferences];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    // iPad / 横屏下 action sheet 必须有锚点，否则直接崩。
    sheet.popoverPresentationController.sourceView = self.axs_deskcat_container;
    sheet.popoverPresentationController.sourceRect = CGRectMake(point.x, point.y, 1, 1);
    sheet.popoverPresentationController.permittedArrowDirections = 0;

    [presenter presentViewController:sheet animated:YES completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
