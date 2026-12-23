THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = SMSFilterPrefs

SMSFilterPrefs_FILES = \
	STOPrefsUI.m \
	STORootListController.m \
	STORulesController.m \
	STOLogsController.m \
	../Common/STOConfig.m \
	../Common/STOMatchEngine.m \
	../Common/STOLogStore.m \
	../Common/STOClass0Filter.m

SMSFilterPrefs_FRAMEWORKS = Foundation UIKit
SMSFilterPrefs_PRIVATE_FRAMEWORKS = Preferences
SMSFilterPrefs_INSTALL_PATH = /Library/PreferenceBundles
SMSFilterPrefs_CFLAGS = -fobjc-arc -Wall

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/SMSFilterPrefs.plist$(ECHO_END)
