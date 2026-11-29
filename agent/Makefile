include ../AxsDeskCatBuild.mk
include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = DeskCatAgent

DeskCatAgent_FILES = main.m AxsDeskCatAgentDelegate.m
DeskCatAgent_CFLAGS = -fobjc-arc -I../Headers -I../Sources
DeskCatAgent_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore WebKit
DeskCatAgent_CODESIGN_FLAGS = -Sentitlements.plist
DeskCatAgent_RESOURCE_DIRS = Resources

include $(THEOS_MAKE_PATH)/application.mk
