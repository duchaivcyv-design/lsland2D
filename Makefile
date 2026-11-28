THEOS_PACKAGE_SCHEME = rootless
TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = IslandFace2D

IslandFace2D_FILES = Tweak.x
IslandFace2D_CFLAGS = -fobjc-arc -miphoneos-version-min=15.0
IslandFace2D_LDFLAGS = -miphoneos-version-min=15.0
IslandFace2D_FRAMEWORKS = UIKit AVFoundation Vision CoreImage QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
