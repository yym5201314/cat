#import <UIKit/UIKit.h>

#import "AxsDeskCatConfig.h"
#import "AxsDeskCatController.h"

// 猫是全局浮层，只有 SpringBoard 能压在所有 App 之上。
// 网页（three.js / WebGL）跑在独立 WebContent 进程里，它崩了不会带走 SpringBoard。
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
