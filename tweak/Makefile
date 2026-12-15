TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YumiFov
YumiFov_FILES = Tweak.xm
YumiFov_CFLAGS = -fobjc-arc
YumiFov_FRAMEWORKS = UIKit Security
include $(THEOS_MAKE_PATH)/tweak.mk
