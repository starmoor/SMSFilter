THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Sotto
Sotto_FILES = Tweak.x Common/STOConfig.m
Sotto_CFLAGS = -fobjc-arc -Wall
Sotto_FRAMEWORKS = Foundation

SUBPROJECTS += Prefs

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
