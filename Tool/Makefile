THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TOOL_NAME = smsfilterctl
smsfilterctl_FILES = \
	main.m \
	../Common/STOConfig.m \
	../Common/STOMatchEngine.m \
	../Common/STOLogStore.m \
	../Common/STOClass0Filter.m
smsfilterctl_FRAMEWORKS = Foundation
smsfilterctl_CFLAGS = -fobjc-arc -Wall
smsfilterctl_CODESIGN_FLAGS = -Sentitlements.plist
smsfilterctl_INSTALL_PATH = /usr/bin

include $(THEOS_MAKE_PATH)/tool.mk
