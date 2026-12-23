THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SMSFilter
SMSFilter_FILES = Tweak.x Common/STOConfig.m Common/STOMatchEngine.m Common/STOLogStore.m Common/STOClass0Filter.m
SMSFilter_CFLAGS = -fobjc-arc -Wall
SMSFilter_FRAMEWORKS = Foundation

SUBPROJECTS += Prefs Tool

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk

# control is written for roothide; rootless builds ship as a separate package ID.
ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
THEOS_PACKAGE_NAME := com.starmoor.smsfilter.rootless
before-package::
	$(ECHO_NOTHING)perl -pi -e 's/^Package: .*/Package: $(THEOS_PACKAGE_NAME)/; s/^Name: .*/Name: SMSFilter (rootless)/' "$(THEOS_STAGING_DIR)/DEBIAN/control"$(ECHO_END)
endif
