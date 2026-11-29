#import "AxsDeskCatAgentDelegate.h"

#import "AxsDeskCatPaths.h"
#import "AxsDeskCatPrivate.h"

#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#include <stdarg.h>

// 和 SpringBoard 里的诊断日志共用一个文件，两边的时序才能对到一起。
// 注意不能用 axs_deskcat_statePath()：App 的 home 是自己的容器，日志会写进沙盒里看不到。
static NSString *axs_agent_logPath(void) {
    return @"/var/mobile/Library/Application Support/AxsDeskCat/AxsDeskCat.log";
}

static void axs_agent_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void axs_agent_log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[DeskCatAgent] %@", message);

    NSString *path = axs_agent_logPath();
    NSString *dir = [path stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:NULL error:NULL];
    if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:NULL];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) return;
    @try {
        [handle seekToEndOfFile];
        NSString *line = [NSString stringWithFormat:@"%.3f [agent] %@\n", CACurrentMediaTime(), message];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (NSException *e) {
        (void)e;
    } @finally {
        [handle closeFile];
    }
}

@interface AxsDeskCatAgentDelegate () <WKNavigationDelegate>
@property (nonatomic, strong) UIView *desk;
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, assign) BOOL pageReady;
@property (nonatomic, assign) NSInteger reloadAttempts;

- (void)axs_layout;
- (void)axs_load;
- (void)axs_diagnose;
@end

@implementation AxsDeskCatAgentDelegate

- (BOOL)application:(UIApplication *)application
        didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    axs_agent_log(@"启动 %@ bundle=%@ home=%@",
                  [NSProcessInfo processInfo].processName,
                  [[NSBundle mainBundle] bundleIdentifier],
                  NSHomeDirectory());

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UIViewController *root = [[UIViewController alloc] init];
    // 深灰蓝的底色：猫是透明底，看不出透明效果就没法判断渲染对不对。
    root.view.backgroundColor = [UIColor colorWithRed:0.12 green:0.13 blue:0.17 alpha:1.0];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    self.desk = [[UIView alloc] initWithFrame:CGRectZero];
    self.desk.backgroundColor = [UIColor clearColor];
    self.desk.opaque = NO;
    [root.view addSubview:self.desk];

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.allowsInlineMediaPlayback = YES;
    // iOS 16.x 上 SharedWorker 会让 WebContent 被终止，Apple 官方给的绕法。
    [configuration.userContentController addUserScript:
        [[WKUserScript alloc] initWithSource:@"delete window.SharedWorker;"
                              injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                           forMainFrameOnly:NO]];
    // 前端脚本一旦抛错，页面会一直空着；把错误攒起来，加载后一次性写进日志。
    [configuration.userContentController addUserScript:
        [[WKUserScript alloc] initWithSource:
            @"window.__axsErrors=[];"
             "window.addEventListener('error',function(e){"
             "window.__axsErrors.push(String((e&&e.message)||(e&&e.type)||'error'))});"
                              injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                           forMainFrameOnly:NO]];

    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
    self.web.navigationDelegate = self;
    self.web.opaque = NO;
    self.web.backgroundColor = [UIColor clearColor];
    self.web.scrollView.backgroundColor = [UIColor clearColor];
    self.web.scrollView.scrollEnabled = NO;
    self.web.scrollView.bounces = NO;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    if ([self.web respondsToSelector:@selector(_setDrawsTransparentBackground:)]) {
        [self.web _setDrawsTransparentBackground:YES];
    }
    if ([self.web respondsToSelector:@selector(_setDrawsBackground:)]) {
        [self.web _setDrawsBackground:NO];
    }
    [self.desk addSubview:self.web];

    [self axs_layout];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(axs_layout)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];
    [self axs_load];
    return YES;
}

#pragma mark - 布局

// 和 SpringBoard 那边的取景一致：网页按 400x340 设计，整体等比缩放。
- (void)axs_layout {
    CGRect bounds = self.window.bounds;
    if (CGRectIsEmpty(bounds)) return;
    CGFloat width = bounds.size.width - 24.0;
    CGFloat scale = MIN(width / 400.0, (bounds.size.height * 0.66) / 340.0);
    if (scale <= 0.0) scale = 1.0;
    CGSize size = CGSizeMake(round(400.0 * scale), round(340.0 * scale));
    self.desk.bounds = CGRectMake(0, 0, size.width, size.height);
    self.desk.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    self.web.frame = self.desk.bounds;
    axs_agent_log(@"布局 window=%@ desk=%@", NSStringFromCGRect(bounds),
                  NSStringFromCGRect(self.desk.frame));
}

#pragma mark - 加载

- (void)axs_load {
    NSURL *rootURL = [NSURL fileURLWithPath:axs_deskcat_assetRoot() isDirectory:YES];
    NSURL *indexURL = [rootURL URLByAppendingPathComponent:@"web/index.html"];
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:indexURL.path];
    axs_agent_log(@"加载 index=%@ 存在=%d", indexURL.path, exists);
    if (!exists) return;
    [self.web loadFileURL:indexURL allowingReadAccessToURL:rootURL];
}

- (void)axs_diagnose {
    NSString *script =
        @"(function(){var c=document.querySelector('canvas');var r={"
         "three:(window.THREE&&THREE.REVISION)||null,ios:!!window.__ios,"
         "stage:!!document.getElementById('stage'),"
         "canvas:!!c,w:c?Math.round(c.width):0,h:c?Math.round(c.height):0,"
         "errors:(window.__axsErrors||[]).slice(0,4)};"
         "try{var g=document.createElement('canvas').getContext('webgl');"
         "r.webgl=g?String(g.getParameter(g.VERSION)):'null';}catch(e){r.webgl='err:'+e.message}"
         "return JSON.stringify(r)})()";
    [self.web evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        axs_agent_log(@"自检：%@ 错误=%@", result, error.localizedDescription);
    }];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    axs_agent_log(@"开始加载");
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.pageReady = YES;
    axs_agent_log(@"加载完成 URL=%@", webView.URL.path);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [weakSelf axs_diagnose]; });
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation
        withError:(NSError *)error {
    axs_agent_log(@"加载失败 domain=%@ code=%ld %@",
                  error.domain, (long)error.code, error.localizedDescription);
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    self.pageReady = NO;
    axs_agent_log(@"WebContent 被终止（第 %ld 次）", (long)self.reloadAttempts);
    // App 里最多重载一次，别把手机也打热。
    if (self.reloadAttempts >= 1) return;
    self.reloadAttempts += 1;
    [self axs_load];
}

@end
