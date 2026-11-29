include ../AxsDeskCatBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AxsDeskCatPrefs
AxsDeskCatPrefs_FILES = $(wildcard *.m)
AxsDeskCatPrefs_CFLAGS = -fobjc-arc -I../Sources
AxsDeskCatPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
AxsDeskCatPrefs_PRIVATE_FRAMEWORKS = Preferences
AxsDeskCatPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
