#import "P18IconAppearance.h"
#import "../../icons/P18IconRenderingCache.h"

@class SBFolderIcon, SBIconListModel, P18PreparedIconImage;

@interface P18AppearanceState : NSObject
@property (nonatomic) P18IconImageStyle style;
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic, strong) P18HomeScreenConfiguration *configuration;
@property (nonatomic) BOOL animated;
@property (atomic, copy) NSDictionary<NSString *, P18PreparedIconImage *> *preparedIcons;
@property (nonatomic, strong)
    NSMapTable<SBFolderIconImageCache *, NSHashTable<SBFolderIcon *> *> *refreshedFolderPreviews;
@end

@interface P18AppearanceContext : NSObject
@property (nonatomic, weak) SBHIconManager *manager;
@property (nonatomic, weak) SBRootFolderController *root;
@property (atomic, strong) P18AppearanceState *state;
@property (nonatomic, strong) NSHashTable<SBHLibraryViewController *> *libraries;

// The preview is scheduled, cancelled, and applied on the main queue.
@property (nonatomic, strong) P18AppearanceState *preparingAppearance;
@property (nonatomic, strong) P18AppearanceState *queuedAppearance;
@property (nonatomic, weak) NSOperation *appearanceOperation;
@property (nonatomic) BOOL preparingAllPages;
@property (nonatomic) BOOL queuedAllPages;
@end

// Shared only by the SpringBoard appearance, source cache, and preview modules.
#pragma GCC visibility push(hidden)
P18AppearanceContext *P18ContextForManager(SBHIconManager *manager);
P18AppearanceContext *P18ContextForView(SBIconView *view);
NSArray<SBIconView *> *P18VisibleIconViews(P18AppearanceContext *context);
BOOL P18IconViewIntersectsWindow(SBIconView *view);
void P18UpdateVisibleAppearance(P18AppearanceContext *context, BOOL animated, BOOL currentPageOnly);
void P18PublishVisibleIconAppearance(P18AppearanceContext *context);
void P18CommitAppearance(P18AppearanceContext *context, P18AppearanceState *state);
void P18EnumerateHomeScreenLists(P18AppearanceContext *context,
                                 void (^block)(SBIconListModel *list));
void P18RegisterIconViewCaches(SBIconView *view, P18AppearanceContext *context);

P18AppearanceContext *P18ContextForCache(SBHIconImageCache *cache);
void P18RegisterCache(SBHIconImageCache *cache, P18AppearanceContext *context);
SBHIconImageCache *P18AppSwitcherIconCache(P18AppearanceContext *context);
NSArray<SBIcon *> *P18AppSwitcherHeaderIcons(SBHIconImageCache *cache);
void P18AppSwitcherIconDidChange(SBHIconImageCache *cache, SBIcon *icon);
void P18InstallAppSwitcherIconHooks(void);
void P18RegisterFolderPreview(SBFolderIconImageCache *folderCache, SBFolderIcon *folder,
                              P18AppearanceContext *context);
BOOL P18CanRenderIcon(SBIcon *icon);
P18AppearanceState *P18StateOfDisplayedIcon(SBHIconImageCache *cache, SBIcon *icon,
                                            UIImage *displayed);
BOOL P18MatchingIconAppearanceForImageView(SBIconImageView *imageView,
                                           P18AppearanceState **stateOut,
                                           UIImage **displayedImageOut);
UIImage *P18TransitionIconImage(SBHIconImageCache *cache, SBIcon *icon, UIImage *source,
                                P18AppearanceState *state, BOOL unmasked);
void P18PrepareFolderIconChildren(SBFolderIcon *folderIcon, SBFolderIconImageCache *folderCache,
                                  P18AppearanceContext *context,
                                  SBHIconImageCache *const *sourceCaches,
                                  NSUInteger sourceCacheCount, BOOL refresh);

NSArray<SBFolderIcon *> *P18RegisteredFoldersForPreviewCache(SBHIconImageCache *cache,
                                                             SBFolderIconImageCache *folderCache);
BOOL P18PreparedFolderIconIsCurrent(SBHIconImageCache *cache, SBIcon *icon,
                                    NSDictionary<NSString *, P18PreparedIconImage *> *prepared);
BOOL P18RefreshPreparedFolderPreview(SBFolderIconImageCache *cache, SBFolderIcon *folder,
                                     P18AppearanceState *state);
void P18RefreshPreparedFolderPreviews(NSEnumerator<SBHIconImageCache *> *caches,
                                      P18AppearanceState *state);
void P18PrepareAppearanceSources(P18AppearanceContext *context, P18AppearanceState *state,
                                 NSMapTable<SBHIconImageCache *, NSMutableSet<SBIcon *> *> *targets,
                                 NSMutableArray<P18IconImagePreparation> *work,
                                 NSMutableDictionary<NSString *, P18PreparedIconImage *> *prepared,
                                 dispatch_group_t sources);
BOOL P18PreparedIconsAreCurrent(NSDictionary<NSString *, P18PreparedIconImage *> *prepared);
void P18QueueAppearancePreview(P18AppearanceContext *context, P18AppearanceState *state,
                               BOOL allPages);
void P18CancelAppearancePreview(P18AppearanceContext *context);
#pragma GCC visibility pop
