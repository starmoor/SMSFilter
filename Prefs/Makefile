THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NXSMSFilterPrefs

NXSMSFilterPrefs_FILES = \
	NXSMSFPrefsUI.m \
	NXSMSFRootListController.m \
	NXSMSFKeywordsController.m \
	NXSMSFLogsController.m \
	../Common/NXSMSFConfig.m

NXSMSFilterPrefs_FRAMEWORKS = Foundation UIKit
NXSMSFilterPrefs_PRIVATE_FRAMEWORKS = Preferences
NXSMSFilterPrefs_INSTALL_PATH = /Library/PreferenceBundles
NXSMSFilterPrefs_CFLAGS = -fobjc-arc -Wall

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/NXSMSFilterPrefs.plist$(ECHO_END)
