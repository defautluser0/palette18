include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = Palette18Preferences

Palette18Preferences_FILES = Sources/P18RootListController.m \
	../src/customization/P18TweakPreferences.m \
	../src/customization/P18AppearanceNotification.m \
	../src/icons/P18PreferencePaneArtwork.m \
	../src/icons/P18TintGraphicArtwork.m
Palette18Preferences_CFLAGS = -fobjc-arc -Wall -Wextra
Palette18Preferences_FRAMEWORKS = Foundation UIKit
Palette18Preferences_PRIVATE_FRAMEWORKS = Preferences SpringBoardServices FrontBoardServices
Palette18Preferences_INSTALL_PATH = /Library/PreferenceBundles
Palette18Preferences_RESOURCE_DIRS = Resources

include $(THEOS_MAKE_PATH)/bundle.mk
