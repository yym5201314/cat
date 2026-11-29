#import <UIKit/UIKit.h>

#import "AxsDeskCatConfig.h"
#import "AxsDeskCatController.h"

// 猫是全局浮层，只有 SpringBoard 能压在所有 App 之上。
// 渲染用 SceneKit 在本进程内完成：SpringBoard 里跑 WKWebView 时，WebContent 会被系统直接终止。
%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[AxsDeskCatController axs_deskcat_shared] axs_deskcat_start];
    });
}

%end

%ctor {
    @autoreleasepool {
        // 读取方只拿快照，不写默认值；面板与长按菜单才是写入方。
        [AxsDeskCatConfig axs_deskcat_shared];
    }
}
