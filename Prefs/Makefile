THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:14.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = SottoPrefs

SottoPrefs_FILES = \
	STOPrefsUI.m \
	STORootListController.m \
	STORulesController.m \
	STOLogsController.m \
	../Common/STOConfig.m \
	../Common/STOMatchEngine.m \
	../Common/STOLogStore.m

SottoPrefs_FRAMEWORKS = Foundation UIKit
SottoPrefs_PRIVATE_FRAMEWORKS = Preferences
SottoPrefs_INSTALL_PATH = /Library/PreferenceBundles
SottoPrefs_CFLAGS = -fobjc-arc -Wall

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/SottoPrefs.plist$(ECHO_END)
