THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TOOL_NAME = sottoctl
sottoctl_FILES = \
	main.m \
	../Common/STOConfig.m \
	../Common/STOMatchEngine.m \
	../Common/STOLogStore.m
sottoctl_FRAMEWORKS = Foundation
sottoctl_CFLAGS = -fobjc-arc -Wall
sottoctl_CODESIGN_FLAGS = -Sentitlements.plist
sottoctl_INSTALL_PATH = /usr/bin

include $(THEOS_MAKE_PATH)/tool.mk
