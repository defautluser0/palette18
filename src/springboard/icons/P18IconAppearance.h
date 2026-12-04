#import <UIKit/UIKit.h>
#import "../../icons/P18IconRenderer.h"

@class SBHIconManager, SBFolderController, SBRootFolderController, SBHLibraryViewController;
@class SBIconView, SBIconImageView, SBHIconImageCache, SBIcon, SBFolderIconImageCache;
@class P18HomeScreenConfiguration;

FOUNDATION_EXPORT void P18ApplyIconAppearance(SBHIconManager *manager,
                                              P18HomeScreenConfiguration *configuration,
                                              SBRootFolderController *root, BOOL animated);
FOUNDATION_EXPORT void P18ApplyIconAppearanceWithLayoutUpdate(
    SBHIconManager *manager, P18HomeScreenConfiguration *configuration,
    SBRootFolderController *root, BOOL animated, dispatch_block_t updateLayout);
FOUNDATION_EXPORT void P18PrepareIconAppearances(SBHIconManager *manager);
FOUNDATION_EXPORT void P18ApplyIconTint(SBHIconManager *manager,
                                        P18HomeScreenConfiguration *configuration,
                                        SBRootFolderController *root, BOOL interactionFinished);
FOUNDATION_EXPORT void P18RefreshIconAppearanceCaches(SBHIconManager *manager);
FOUNDATION_EXPORT void P18RegisterLibraryIconAppearance(SBHLibraryViewController *library);
FOUNDATION_EXPORT BOOL P18IsUpdatingFolderPreviewSize(SBIconView *view);
FOUNDATION_EXPORT void P18BindReplacementIconCache(SBIconView *view, SBHIconImageCache *previous,
                                                   SBHIconImageCache *replacement);
FOUNDATION_EXPORT void P18UpdateIconViewAppearance(SBIconView *view);
FOUNDATION_EXPORT void P18ResetIconViewAppearance(SBIconView *view);
FOUNDATION_EXPORT void P18RootIconAppearanceTraitsDidChange(SBRootFolderController *root);
FOUNDATION_EXPORT void P18UpdateOpenFolderAppearance(SBFolderController *folder);

// Returns NO outside registered Home Screen/App Library cache contexts.
FOUNDATION_EXPORT BOOL P18GetIconAppearanceForImageView(SBIconImageView *view,
                                                        P18IconImageStyle *styleOut,
                                                        UIColor *__autoreleasing *tintOut);

FOUNDATION_EXPORT UIImage *P18AppearanceImageForCache(SBHIconImageCache *cache, SBIcon *icon,
                                                      UIImage *source, BOOL unmasked);
FOUNDATION_EXPORT void P18NativeIconSourceDidChange(SBHIconImageCache *cache, SBIcon *icon);
FOUNDATION_EXPORT void P18NativeIconCacheDidPurge(SBHIconImageCache *cache);
FOUNDATION_EXPORT NSArray<SBFolderIconImageCache *> *
P18RegisteredFolderCaches(SBHIconImageCache *cache);
FOUNDATION_EXPORT BOOL P18UpdateFolderPreviewsForIcon(SBFolderIconImageCache *folderCache,
                                                      SBHIconImageCache *cache, SBIcon *icon);

// Native access is kept behind the Logos adapter so nested cache reads do not
// recursively process an image or store a processed variant as its source.
FOUNDATION_EXPORT UIImage *P18OriginalIconImage(SBHIconImageCache *cache, SBIcon *icon,
                                                BOOL unmasked, BOOL cachedOnly);
FOUNDATION_EXPORT void P18PrepareNativeIconSources(SBHIconImageCache *cache, SBIcon *icon,
                                                   BOOL needsArtwork, BOOL needsMask,
                                                   dispatch_block_t completion);
FOUNDATION_EXPORT void P18NotifyIconAppearanceChanged(SBHIconImageCache *cache, SBIcon *icon);
