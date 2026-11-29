#import "AxsDeskCatController.h"

#import "AxsDeskCatConfig.h"
#import "AxsDeskCatGestureView.h"
#import "AxsDeskCatKeyBridge.h"
#import "AxsDeskCatPaths.h"
#import "AxsDeskCatPreferences.h"
#import "AxsDeskCatPrivate.h"
#import "AxsDeskCatWindow.h"

#import <WebKit/WebKit.h>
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

/// WebContent 在 SpringBoard 里被系统终止时要分清是哪一层：
/// 先用内联 HTML 证明进程本身能活，再加载 jbroot 里的真实页面证明资源读得到。
typedef NS_ENUM(NSInteger, AxsDeskCatProbeStage) {
    AxsDeskCatProbeStageInline = 1,
    AxsDeskCatProbeStagePage = 2,
};

/// 不含外部资源、不跑任何前端脚本的空白页，只用来验证 WebContent 进程。
static NSString *axs_deskcat_probeHTML(void) {
    return @"<!doctype html><html><head><meta charset='utf-8'>"
           "<meta name='viewport' content='width=device-width,initial-scale=1'>"
           "</head><body style='margin:0;background:transparent'></body></html>";
}

/// 内联页里的自检：WebGL / 2D canvas 在这一层能不能用，直接决定猫画不画得出来。
static NSString *axs_deskcat_probeScript(void) {
    return @"(function(){var r={url:location.href};"
            "try{var g=document.createElement('canvas').getContext('webgl');"
            "r.webgl=g?String(g.getParameter(g.VERSION)):'null';}catch(e){r.webgl='err:'+e.message}"
            "try{r.canvas2d=!!document.createElement('canvas').getContext('2d')}catch(e){r.canvas2d='err'}"
            "return JSON.stringify(r)})()";
}

/// 只有身体椭圆和桌上键盘那一条吃触摸，其余位置继续穿透给下面的 App。
@interface AxsDeskCatContainerView : UIView
@end

@implementation AxsDeskCatContainerView

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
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

@interface AxsDeskCatController () <WKNavigationDelegate>
@property (nonatomic, strong) AxsDeskCatWindow *axs_deskcat_window;
@property (nonatomic, strong) UIViewController *axs_deskcat_rootController;
@property (nonatomic, strong) AxsDeskCatContainerView *axs_deskcat_container;
@property (nonatomic, strong) WKWebView *axs_deskcat_web;
@property (nonatomic, strong) AxsDeskCatGestureView *axs_deskcat_touchView;
@property (nonatomic, strong) NSMutableSet<NSString *> *axs_deskcat_heldKeys;
@property (nonatomic, assign) BOOL axs_deskcat_pageReady;
@property (nonatomic, assign) BOOL axs_deskcat_started;
@property (nonatomic, assign) BOOL axs_deskcat_configSent;
@property (nonatomic, assign) CGFloat axs_deskcat_lastSleep;
@property (nonatomic, copy) NSString *axs_deskcat_lastCoat;
@property (nonatomic, assign) NSTimeInterval axs_deskcat_lastPointerAt;
// WebContent 被系统终止后的重载护栏：同一时间窗内最多重载几次，之后停手。
@property (nonatomic, assign) NSInteger axs_deskcat_reloadAttempts;
@property (nonatomic, assign) NSTimeInterval axs_deskcat_lastReloadAt;
// 当前加载到哪一层，以及这一层是否已经有结果（看门狗据此判断要不要动手）。
@property (nonatomic, assign) AxsDeskCatProbeStage axs_deskcat_stage;
@property (nonatomic, assign) BOOL axs_deskcat_stageFinished;
// 真实页面的 web 目录（可能是从安装目录复制出来的那份）。
@property (nonatomic, copy) NSString *axs_deskcat_webRoot;

// 私有方法先声明：锁屏通知的 C 回调在 @implementation 之前，需要看到这些签名。
- (void)axs_deskcat_updateVisibilityForLockState;
- (void)axs_deskcat_applyPreferences;
- (void)axs_deskcat_layoutDidChange;
- (void)axs_deskcat_preferencesChanged:(NSNotification *)note;
- (void)axs_deskcat_orientationChanged:(NSNotification *)note;
- (void)axs_deskcat_abandonWebView:(NSString *)reason;
- (void)axs_deskcat_startStage:(AxsDeskCatProbeStage)stage;
- (void)axs_deskcat_logPageDiagnostics;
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

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.allowsInlineMediaPlayback = YES;
    // iOS 16.x 上 SharedWorker 会触发 WebContent 被系统终止（RBS 断言失败），Apple 官方给的绕法。
    WKUserScript *dropSharedWorkers = [[WKUserScript alloc] initWithSource:@"delete window.SharedWorker;"
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];
    [configuration.userContentController addUserScript:dropSharedWorkers];
    self.axs_deskcat_web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
    self.axs_deskcat_web.opaque = NO;
    self.axs_deskcat_web.backgroundColor = [UIColor clearColor];
    self.axs_deskcat_web.navigationDelegate = self;
    self.axs_deskcat_web.userInteractionEnabled = NO;   // 触摸统一交给 gestureView
    self.axs_deskcat_web.scrollView.backgroundColor = [UIColor clearColor];
    self.axs_deskcat_web.scrollView.scrollEnabled = NO;
    self.axs_deskcat_web.scrollView.bounces = NO;
    self.axs_deskcat_web.scrollView.userInteractionEnabled = NO;
    self.axs_deskcat_web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    // 透明背景在 iOS 上同样只有私有开关，公开属性只能做到“不画底色”。
    if ([self.axs_deskcat_web respondsToSelector:@selector(_setDrawsTransparentBackground:)]) {
        [self.axs_deskcat_web _setDrawsTransparentBackground:YES];
    }
    if ([self.axs_deskcat_web respondsToSelector:@selector(_setDrawsBackground:)]) {
        [self.axs_deskcat_web _setDrawsBackground:NO];
    }
    [self.axs_deskcat_container addSubview:self.axs_deskcat_web];

    self.axs_deskcat_touchView = [[AxsDeskCatGestureView alloc] initWithFrame:CGRectZero];
    self.axs_deskcat_touchView.axs_deskcat_handler = self;
    [self.axs_deskcat_container addSubview:self.axs_deskcat_touchView];

    [self axs_deskcat_layoutCat];

    NSString *root = axs_deskcat_assetRoot();
    NSURL *indexURL = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"web/index.html"]];
    BOOL hasIndex = [[NSFileManager defaultManager] fileExistsAtPath:indexURL.path];
    // 真读一次首页：存在不等于读得到，SpringBoard 的沙盒和 WebContent 的沙盒是两套。
    NSData *sample = hasIndex ? [NSData dataWithContentsOfFile:indexURL.path] : nil;
    // WebKit 的数据目录落在进程 home 下，home 不对时 WebContent 根本起不来，先记下来。
    axs_deskcat_log(@"进程：%@ home=%@", [NSProcessInfo processInfo].processName, NSHomeDirectory());
    axs_deskcat_log(@"启动：scene=%@ window=%@ container=%@ index=%@ 存在=%d 可读=%d 字节=%lu",
                    NSStringFromCGRect(scene.coordinateSpace.bounds),
                    NSStringFromCGRect(self.axs_deskcat_window.bounds),
                    NSStringFromCGRect(self.axs_deskcat_container.frame),
                    indexURL.path, hasIndex, sample != nil, (unsigned long)sample.length);
    // 先让窗口可见再加载：WebKit 认为视图不在可见窗口里时，可能根本不保留 WebContent 进程。
    self.axs_deskcat_window.hidden = NO;
    axs_deskcat_log(@"窗口已显示：hidden=%d level=%.0f", self.axs_deskcat_window.hidden,
                    self.axs_deskcat_window.windowLevel);

    // 不直接上真实页面：先跑内联空白页，把「WebContent 进程活不下来」和「资源读不到」分开。
    [self axs_deskcat_startStage:AxsDeskCatProbeStageInline];

    // 不调用 makeKeyAndVisible：那会把猫窗变成 key window，抢走正在打字的焦点。
    [self.axs_deskcat_window setNeedsLayout];
    [self.axs_deskcat_window layoutIfNeeded];
}

#pragma mark - 加载阶段

// 资源装在 jbroot（/private/preboot/...）里，SpringBoard 自己和 WebContent 的沙盒不一定都放行。
// 先复制一份到 SpringBoard 写得动的目录（就放在 state.plist 旁边），复制失败再退回原始路径。
- (NSString *)axs_deskcat_prepareWebRoot {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *sourceRoot = [axs_deskcat_assetRoot() stringByAppendingPathComponent:@"web"];
    NSString *sourceIndex = [sourceRoot stringByAppendingPathComponent:@"index.html"];
    if (![fm fileExistsAtPath:sourceIndex]) return nil;

    NSString *destRoot = [[axs_deskcat_statePath() stringByDeletingLastPathComponent]
                          stringByAppendingPathComponent:@"web"];
    NSString *destIndex = [destRoot stringByAppendingPathComponent:@"index.html"];
    NSDate *sourceDate = [fm attributesOfItemAtPath:sourceIndex error:NULL].fileModificationDate;
    NSDate *destDate = [fm attributesOfItemAtPath:destIndex error:NULL].fileModificationDate;
    BOOL sameVersion = destDate && sourceDate &&
        [destDate compare:sourceDate] != NSOrderedAscending &&
        [fm fileExistsAtPath:[destRoot stringByAppendingPathComponent:@"src/three.min.js"]];
    if (sameVersion) return destRoot;

    // 先复制到临时目录再整体替换，避免中途被杀留下半个网页。
    NSString *tmpRoot = [destRoot stringByAppendingString:@".tmp"];
    [fm removeItemAtPath:tmpRoot error:NULL];
    [fm createDirectoryAtPath:[tmpRoot stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    NSError *error = nil;
    if (![fm copyItemAtPath:sourceRoot toPath:tmpRoot error:&error]) {
        axs_deskcat_log(@"复制网页资源失败：%@", error.localizedDescription);
        return nil;
    }
    [fm removeItemAtPath:destRoot error:NULL];
    if (![fm moveItemAtPath:tmpRoot toPath:destRoot error:&error]) {
        axs_deskcat_log(@"替换网页资源失败：%@", error.localizedDescription);
        return nil;
    }
    axs_deskcat_log(@"网页资源已复制到 %@", destRoot);
    return destRoot;
}

- (void)axs_deskcat_startStage:(AxsDeskCatProbeStage)stage {
    if (!self.axs_deskcat_web) return;
    self.axs_deskcat_stage = stage;
    self.axs_deskcat_stageFinished = NO;

    if (stage == AxsDeskCatProbeStageInline) {
        axs_deskcat_log(@"诊断 1/2：内联空页（不读文件、不跑前端脚本）");
        [self.axs_deskcat_web loadHTMLString:axs_deskcat_probeHTML() baseURL:nil];
    } else {
        if (!self.axs_deskcat_webRoot) {
            NSString *root = [self axs_deskcat_prepareWebRoot];
            if (!root) {
                root = [axs_deskcat_assetRoot() stringByAppendingPathComponent:@"web"];
                axs_deskcat_log(@"改用原始资源路径 %@", root);
            }
            self.axs_deskcat_webRoot = root;
        }
        NSURL *rootURL = [NSURL fileURLWithPath:self.axs_deskcat_webRoot isDirectory:YES];
        NSURL *indexURL = [rootURL URLByAppendingPathComponent:@"index.html"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:indexURL.path]) {
            axs_deskcat_log(@"诊断 2/2：缺少 %@，停止加载", indexURL.path);
            [self axs_deskcat_abandonWebView:@"缺少网页资源"];
            return;
        }
        axs_deskcat_log(@"诊断 2/2：加载真实页面 %@", indexURL.path);
        [self.axs_deskcat_web loadFileURL:indexURL allowingReadAccessToURL:rootURL];
    }

    // 每个阶段单独看门狗：阶段切走后旧定时器必须失效，否则会把正在加载的页面误判成卡死。
    AxsDeskCatProbeStage expected = stage;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AxsDeskCatController *controller = weakSelf;
        if (!controller) return;
        if (controller.axs_deskcat_stage != expected || controller.axs_deskcat_stageFinished) return;
        [controller axs_deskcat_abandonWebView:
            [NSString stringWithFormat:@"诊断 %ld 在 8 秒内没有加载完成", (long)expected]];
    });
}

- (void)axs_deskcat_logPageDiagnostics {
    if (!self.axs_deskcat_web || !self.axs_deskcat_pageReady) return;
    NSString *script =
        @"(function(){var c=document.querySelector('canvas');var r={"
         "canvas:!!c,w:c?Math.round(c.width):0,h:c?Math.round(c.height):0,"
         "stage:!!document.getElementById('stage'),ios:!!window.__ios,three:!!window.THREE};"
         "try{var g=document.createElement('canvas').getContext('webgl');"
         "r.webgl=g?String(g.getParameter(g.VERSION)):'null';}catch(e){r.webgl='err:'+e.message}"
         "return JSON.stringify(r)})()";
    [self.axs_deskcat_web evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        axs_deskcat_log(@"页面自检：%@ 错误=%@", result, error.localizedDescription);
    }];
}

// 页面起不来（SpringBoard 里 WebContent 被系统限制）时彻底拆掉 WebView，
// 而不是只隐藏窗口：只要 WebView 还在，WebKit 就可能继续重试、继续吃 CPU。
- (void)axs_deskcat_abandonWebView:(NSString *)reason {
    if (!self.axs_deskcat_web) return;
    axs_deskcat_log(@"放弃 WebView：%@", reason);
    [self.axs_deskcat_web stopLoading];
    [self.axs_deskcat_web removeFromSuperview];
    self.axs_deskcat_web = nil;
    self.axs_deskcat_pageReady = NO;
    self.axs_deskcat_window.hidden = YES;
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
        CGRectEqualToRect(self.axs_deskcat_web.frame, self.axs_deskcat_container.bounds)) {
        return;
    }
    self.axs_deskcat_container.frame = rect;
    self.axs_deskcat_web.frame = self.axs_deskcat_container.bounds;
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

    if (!self.axs_deskcat_pageReady) return;

    // glue.js 收到 config 会重建整只猫（destroy + createCat），所以只在
    // 毛色 / 睡眠时间真的变了时才发，改别的设置不该让猫闪一下。
    NSString *coat = [config axs_deskcat_coat];
    CGFloat sleep = [config axs_deskcat_sleepMinutes];
    BOOL coatChanged = !(self.axs_deskcat_lastCoat && [coat isEqualToString:self.axs_deskcat_lastCoat]);
    BOOL sleepChanged = fabs(self.axs_deskcat_lastSleep - sleep) > 0.01;
    if (coatChanged || sleepChanged || !self.axs_deskcat_configSent) {
        self.axs_deskcat_lastCoat = coat;
        self.axs_deskcat_lastSleep = sleep;
        self.axs_deskcat_configSent = YES;
        NSDictionary *payload = @{
            @"type" : @"config",
            @"cfg" : @{
                @"coat" : coat,
                @"sleepMinutes" : @(sleep),
                @"leftMouse" : @NO,
            },
        };
        [self axs_deskcat_sendJSON:payload];
    }
    [self axs_deskcat_sendCommand:@"desk" value:@([config axs_deskcat_showsDesk])];
    if (![config axs_deskcat_followKeys]) {
        [self axs_deskcat_sendKeysWithSet:[NSSet set]];
    }
}

- (void)axs_deskcat_updateVisibilityForLockState {
    if (!self.axs_deskcat_window) return;
    AxsDeskCatConfig *config = [AxsDeskCatConfig axs_deskcat_shared];
    BOOL visible = [config axs_deskcat_isEnabled];
    // WebView 已经被拆掉（页面起不来）时不要再把空窗口显示出来。
    if (!self.axs_deskcat_web) visible = NO;

    BOOL locked = NO;
    if ([config axs_deskcat_pausesWhenLocked]) {
        // SBLockScreenManager 是 SpringBoard 私有类，SDK 不导出符号，只能用运行时查找。
        Class lockManagerClass = NSClassFromString(@"SBLockScreenManager");
        id<AxsDeskCatLockScreenManager> manager = [(id<AxsDeskCatLockScreenManager>)lockManagerClass sharedInstance];
        if ([manager respondsToSelector:@selector(isUILocked)]) locked = [manager isUILocked];
    }
    // 页面还没起来（诊断阶段）时不按锁屏隐藏窗口：视图一藏，WebKit 可能干脆不起 WebContent，
    // 那样日志里就分不清「系统限制」还是「我们自己把窗口藏了」。
    BOOL probing = !self.axs_deskcat_pageReady;
    if (locked && !probing) visible = NO;

    // 隐藏窗口会让 WebKit 把页面标成不可见，rAF 随之停下，锁屏时不再白耗电。
    BOOL wasHidden = self.axs_deskcat_window.hidden;
    self.axs_deskcat_window.hidden = !visible;
    if (wasHidden != self.axs_deskcat_window.hidden) {
        axs_deskcat_log(@"窗口可见性：hidden=%d locked=%d probing=%d enabled=%d",
                        self.axs_deskcat_window.hidden, locked, probing,
                        [config axs_deskcat_isEnabled]);
    }
}

#pragma mark - 网页通信

- (void)axs_deskcat_sendJS:(NSString *)script {
    if (!self.axs_deskcat_web || script.length == 0) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self axs_deskcat_sendJS:script]; });
        return;
    }
    [self.axs_deskcat_web evaluateJavaScript:script completionHandler:nil];
}

- (void)axs_deskcat_sendJSON:(NSDictionary *)payload {
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
    if (!data) return;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [self axs_deskcat_sendJS:[NSString stringWithFormat:@"window.__ios && window.__ios.cmd(%@)", json]];
}

- (void)axs_deskcat_sendCommand:(NSString *)type value:(id)value {
    NSMutableDictionary *payload = [@{@"type" : type} mutableCopy];
    if (value) payload[@"value"] = value;
    [self axs_deskcat_sendJSON:payload];
}

- (void)axs_deskcat_dispatchPointer:(NSString *)type atPoint:(CGPoint)point buttons:(NSInteger)buttons {
    NSInteger x = (NSInteger)lround(point.x);
    NSInteger y = (NSInteger)lround(point.y);
    if ([type isEqualToString:@"pointermove"]) {
        // 30Hz 上限，和 mac 版的 33ms 定时器同一个量级，省 IPC。
        NSTimeInterval now = CACurrentMediaTime();
        if (now - self.axs_deskcat_lastPointerAt < (1.0 / 30.0)) return;
        self.axs_deskcat_lastPointerAt = now;
        [self axs_deskcat_sendJS:[NSString stringWithFormat:
            @"window.dispatchEvent(new PointerEvent('pointermove',{clientX:%ld,clientY:%ld,pointerType:'mouse',bubbles:true}))",
            (long)x, (long)y]];
        return;
    }
    [self axs_deskcat_sendJS:[NSString stringWithFormat:
        @"(()=>{const st=document.getElementById('stage');if(!st)return;"
         "st.dispatchEvent(new PointerEvent('%@',{clientX:%ld,clientY:%ld,button:0,buttons:%ld,"
         "pointerType:'mouse',bubbles:true,isPrimary:true}));})()",
        type, (long)x, (long)y, (long)buttons]];
}

- (void)axs_deskcat_sendKeysWithSet:(NSSet<NSString *> *)keys {
    NSData *data = [NSJSONSerialization dataWithJSONObject:keys.allObjects options:0 error:NULL];
    if (!data) return;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [self axs_deskcat_sendJS:[NSString stringWithFormat:@"window.__ios && window.__ios.keys(%@)", json]];
}

#pragma mark - WKNavigationDelegate

// 加载的每一步都留一条记录，日志里才能看出是「进程没起来」还是「起来了但没内容」。
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    axs_deskcat_log(@"开始加载：阶段=%ld", (long)self.axs_deskcat_stage);
}

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation {
    axs_deskcat_log(@"收到内容：阶段=%ld", (long)self.axs_deskcat_stage);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.axs_deskcat_stageFinished = YES;

    if (self.axs_deskcat_stage == AxsDeskCatProbeStageInline) {
        // 内联空页能走到这里，说明 WebContent 进程本身是活的，问题只可能在资源或前端。
        __weak typeof(self) weakSelf = self;
        [webView evaluateJavaScript:axs_deskcat_probeScript() completionHandler:^(id result, NSError *error) {
            axs_deskcat_log(@"诊断 1/2 通过：%@ 错误=%@", result, error.localizedDescription);
            [weakSelf axs_deskcat_startStage:AxsDeskCatProbeStagePage];
        }];
        return;
    }

    self.axs_deskcat_pageReady = YES;
    // 注意：这里不要清零重载计数。否则「加载成功→立刻被杀→重载」会每轮清零，护栏失效。
    axs_deskcat_log(@"页面加载完成 URL=%@", webView.URL.path);
    // 页面刚加载完，cat.js 还没起，config 是 boot 的触发点，必须重发一次。
    self.axs_deskcat_configSent = NO;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [weakSelf axs_deskcat_applyPreferences]; });
    // 前端自己没画出来时，靠这份自检区分「WebGL 不可用」和「脚本没跑起来」。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [weakSelf axs_deskcat_logPageDiagnostics]; });
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
        withError:(NSError *)error {
    axs_deskcat_log(@"首次加载失败：阶段=%ld domain=%@ code=%ld 详情=%@",
                    (long)self.axs_deskcat_stage, error.domain, (long)error.code,
                    error.localizedDescription);
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation
        withError:(NSError *)error {
    axs_deskcat_log(@"加载失败：阶段=%ld domain=%@ code=%ld 详情=%@",
                    (long)self.axs_deskcat_stage, error.domain, (long)error.code,
                    error.localizedDescription);
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    // iOS 16 的 Dopamine/ellekit 下，SpringBoard 里的 WebContent 常被系统直接终止
    // （缺 com.apple.runningboard.assertions.webkit 断言权限）。无脑 reload 会形成
    // 「拉起→被杀→重载」死循环，把 SpringBoard CPU 打满，所以这里必须限次并停手。
    self.axs_deskcat_pageReady = NO;
    self.axs_deskcat_stageFinished = YES;
    axs_deskcat_log(@"WebContent 被终止：阶段=%ld URL=%@ title=%@",
                    (long)self.axs_deskcat_stage, webView.URL.path, webView.title);
    NSTimeInterval now = CACurrentMediaTime();
    if (now - self.axs_deskcat_lastReloadAt > 10.0) self.axs_deskcat_reloadAttempts = 0;
    self.axs_deskcat_lastReloadAt = now;
    if (self.axs_deskcat_reloadAttempts >= 1) {
        // 重试一次仍被杀，就认定是系统限制，直接拆掉，不再和 WebKit 拉锯。
        [self axs_deskcat_abandonWebView:@"WebContent 连续被终止"];
        return;
    }
    self.axs_deskcat_reloadAttempts += 1;
    axs_deskcat_log(@"WebContent 被终止，第 %ld 次重载", (long)self.axs_deskcat_reloadAttempts);
    // 重跑当前这一层，而不是 reload：内联阶段 reload 会丢掉 loadHTMLString 的正文。
    [self axs_deskcat_startStage:self.axs_deskcat_stage];
}

#pragma mark - 输入

- (void)axs_deskcat_inputDownAtPoint:(CGPoint)point {
    [self axs_deskcat_dispatchPointer:@"pointerdown" atPoint:point buttons:1];
}

- (void)axs_deskcat_inputMoveToPoint:(CGPoint)point {
    [self axs_deskcat_dispatchPointer:@"pointermove" atPoint:point buttons:0];
}

- (void)axs_deskcat_inputUpAtPoint:(CGPoint)point {
    [self axs_deskcat_dispatchPointer:@"pointerup" atPoint:point buttons:0];
}

- (BOOL)axs_deskcat_inputPointIsHead:(CGPoint)point {
    CGSize size = self.axs_deskcat_container.bounds.size;
    if (size.width <= 0 || size.height <= 0) return NO;
    CGFloat nx = point.x / size.width;
    CGFloat ny = point.y / size.height;
    return nx > 0.30 && nx < 0.70 && ny > 0.02 && ny < 0.42;
}

- (void)axs_deskcat_inputDoubleTap {
    [self axs_deskcat_sendCommand:@"spin" value:nil];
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
    [self axs_deskcat_sendKeysWithSet:self.axs_deskcat_heldKeys];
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
        [weakSelf axs_deskcat_sendCommand:@"spin" value:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"去睡觉" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf axs_deskcat_sendCommand:@"sleepNow" value:nil];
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
            [weakSelf axs_deskcat_sendCommand:@"act" value:entry[0]];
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
