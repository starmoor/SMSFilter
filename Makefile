THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = nxsmsfilter
nxsmsfilter_FILES = Tweak.x Common/NXSMSFConfig.m
nxsmsfilter_CFLAGS = -fobjc-arc -Wall
nxsmsfilter_FRAMEWORKS = Foundation

SUBPROJECTS += Prefs

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
