export ARCHS = arm64 arm64e
export TARGET = iphone:clang:16.5:14.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Tweakfix
Tweakfix_FILES = Tweak.xm WCTabBarGlass.xm Artwork.S
Tweakfix_CFLAGS = -fobjc-arc -Wno-arc-performSelector-leaks -Wno-arc-retain-cycles -Wno-deprecated-declarations -Wno-missing-braces -Werror=unguarded-availability-new
Tweakfix_FRAMEWORKS = UIKit AVFoundation Security CoreSpotlight MobileCoreServices UniformTypeIdentifiers QuartzCore

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
Tweakfix_LDFLAGS += -Wl,-rpath,@loader_path/.jbroot/Library/Frameworks -Wl,-rpath,@loader_path/.jbroot/usr/lib
endif

include $(THEOS_MAKE_PATH)/tweak.mk
