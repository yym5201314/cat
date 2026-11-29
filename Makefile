DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Share the SDK and deployment targets with the PreferenceBundle.
include AxsDeskCatBuild.mk
include $(THEOS)/makefiles/common.mk

# 主插件：只进 SpringBoard，负责浮动窗口、SceneKit 猫和全局输入。
TWEAK_NAME = AxsDeskCat AxsDeskCatKeys

AxsDeskCat_FILES = Hooks/AxsDeskCatMain.xm \
                   Sources/AxsDeskCatConfig.m \
                   Sources/AxsDeskCatController.m \
                   Sources/AxsDeskCatGestureView.m \
                   Sources/AxsDeskCatKeyBridge.m \
                   Sources/AxsDeskCatScene.m \
                   Sources/AxsDeskCatWindow.m
AxsDeskCat_CFLAGS = -fobjc-arc -I./Headers -I./Sources
AxsDeskCat_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore SceneKit
AxsDeskCat_LIBRARIES = substrate

# 键盘发送端：极轻，只挂到会打字的 App 进程（见 AxsDeskCatKeys.plist）。
AxsDeskCatKeys_FILES = Hooks/AxsDeskCatKeys.xm
AxsDeskCatKeys_CFLAGS = -fobjc-arc -I./Headers -I./Sources
AxsDeskCatKeys_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore
AxsDeskCatKeys_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AxsDeskCatPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
