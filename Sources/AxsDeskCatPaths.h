#pragma once

#import <Foundation/Foundation.h>

#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
#import <roothide.h>
#else
#import <rootless.h>
#endif

static inline NSString *axs_deskcat_resourcePath(NSString *rootfsPath) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    return jbroot(rootfsPath);
#else
    return ROOT_PATH_NS_VAR(rootfsPath);
#endif
}

static inline NSString *axs_deskcat_preferencesPath(void) {
    NSString *path = @"/var/mobile/Library/Preferences/com.axs.deskcat.plist";
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    return jbroot(path);
#else
    // Mobile user preferences do not use the rootless installation prefix.
    return path;
#endif
}

// 只读资源：网页与 3D 模型都放在 deb 的固定安装目录里。
static inline NSString *axs_deskcat_assetRoot(void) {
    return axs_deskcat_resourcePath(@"/Library/Application Support/AxsDeskCat");
}

// 猫的位置这类高频写入走独立文件，不污染面板独占的偏好域。
static inline NSString *axs_deskcat_statePath(void) {
    NSArray<NSString *> *dirs =
        NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: @"/var/mobile/Library/Application Support";
    return [base stringByAppendingPathComponent:@"AxsDeskCat/state.plist"];
}
