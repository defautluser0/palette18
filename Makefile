TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Palette18

Palette18_FILES = src/Tweak.x \
	src/springboard/LifecycleHooks.x \
	src/springboard/EditMenuHooks.x \
	src/springboard/WallpaperHooks.x \
	src/springboard/layout/IconSizeHooks.x \
	src/springboard/layout/IconSpacingHooks.x \
	src/springboard/widgets/WidgetSizeHooks.x \
	src/springboard/icons/IconAppearanceHooks.x \
	src/springboard/icons/AppSwitcherIconHooks.x \
	src/springboard/icons/NotificationIconHooks.x \
	src/springboard/icons/LiveIconAppearanceHooks.x \
	src/springboard/icons/P18IconAppearance.m \
	src/springboard/icons/P18IconAppearanceCache.m \
	src/springboard/icons/P18FolderIconPreview.m \
	src/springboard/icons/P18IconStylePreview.m \
	src/springboard/icons/P18LiveIconAppearance.m \
	src/springboard/icons/P18CalendarIconAppearance.m \
	src/springboard/widgets/P18WidgetAppearance.m \
	src/springboard/layout/P18IconSize.m \
	src/springboard/icons/P18ClockIconSizeTransition.m \
	src/springboard/icons/P18IconImageSizeTransition.m \
	src/springboard/widgets/P18WidgetSize.m \
	src/springboard/widgets/P18WidgetSizeTransition.m \
	src/springboard/layout/P18IconAccessoryUpdate.m \
	src/springboard/layout/P18IconListLayout.m \
	src/springboard/layout/P18LibraryIconSizeUpdate.m \
	src/springboard/P18WallpaperDimming.m \
	src/customization/P18HomeScreenConfiguration.m \
	src/customization/P18WallpaperProfile.m \
	src/customization/P18HomeScreenTint.m \
	src/customization/P18PublishedAppearance.m \
	src/customization/P18AppearanceNotification.m \
	src/customization/P18TweakPreferences.m \
	src/customization/P18ColorUtility.m \
	src/consumers/P18ConsumerIcons.m \
	src/consumers/P18SettingsIcons.x \
	src/consumers/P18SettingsArtwork.m \
	src/consumers/P18SettingsIconPreparation.m \
	src/consumers/P18SettingsIconSources.m \
	src/consumers/P18SettingsAccessibilitySources.m \
	src/consumers/P18SettingsUsageSources.m \
	src/consumers/P18SettingsStorageCells.x \
	src/consumers/P18SettingsPrivacySources.m \
	src/consumers/P18SettingsGeneralSources.m \
	src/consumers/P18SettingsDiskCache.m \
	src/consumers/P18ShareIcons.x \
	src/icons/P18ApplicationIconAssets.m \
	src/icons/P18SystemIconAssets.m \
	src/icons/P18PreferencePaneArtwork.m \
	src/icons/P18TintGraphicArtwork.m \
	src/icons/P18IconRenderingCache.m \
	src/icons/P18IconRenderer.m \
	src/icons/segmentation/P18ColorConversion.cpp \
	src/icons/segmentation/P18ColorConversionBridge.mm \
	src/icons/segmentation/P18DimmingConversion.cpp \
	src/icons/segmentation/P18DimmingConversionBridge.mm \
	src/icons/segmentation/P18Segmentation.cpp \
	src/icons/segmentation/P18IconSegmentation.cpp \
	src/icons/segmentation/P18IconSegmentationCache.m \
	src/icons/segmentation/P18IconSegmentationBridge.mm \
	src/customization/P18CustomizationController.m \
	src/ui/P18CustomizationViewController.m \
	src/ui/P18ColorSampler.m \
	src/ui/P18WallpaperDimButton.m \
	src/ui/P18IconSizeControl.m \
	src/ui/P18TintSlider.m \
	src/springboard/layout/P18IconLabelTransition.m \
	src/ui/P18Localization.m
Palette18_CFLAGS = -fobjc-arc -Wall -Wextra
Palette18_CCFLAGS = -std=c++17
# These pixel kernels also process 1024 px application masters in development
# builds. Keep their floating-point contract identical to the native fixtures.
src/icons/segmentation/P18Segmentation.cpp_CFLAGS = -O2 -ffp-contract=off
src/icons/segmentation/P18IconSegmentation.cpp_CFLAGS = -O2 -ffp-contract=off
src/icons/segmentation/P18ColorConversion.cpp_CFLAGS = -O2 -ffp-contract=off
Palette18_FRAMEWORKS = UIKit QuartzCore CoreImage CoreGraphics ImageIO Metal

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	@pane="$(THEOS_STAGING_DIR)/Library/PreferenceBundles/Palette18Preferences.bundle"; \
	printf '%s\n' '$(_THEOS_INTERNAL_PACKAGE_VERSION)' > "$$pane/PackageVersion.txt" && \
	base_version=$$(sed -nE 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' "$$pane/PackageVersion.txt") && \
	sed "s/@PACKAGE_BASE_VERSION@/$${base_version:-0.0.0}/" prefs/Resources/Info.plist > "$$pane/Info.plist"

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
before-package::
	@for script in postinst postrm; do \
		file="$(THEOS_STAGING_DIR)/DEBIAN/$$script"; \
		sed 's|/var/jb/|/|g' "$(THEOS_LAYOUT_DIR)/DEBIAN/$$script" > "$$file" || exit 1; \
	done
endif
