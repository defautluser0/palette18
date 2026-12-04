#import "P18LibraryIconSizeUpdate.h"
#import "../../private/SpringBoardHome.h"

#import <objc/runtime.h>

@implementation P18LibraryIconSizeUpdate {
    __weak SBHLibraryViewController *_controller;
    _SBHLibraryCollectionOfModelThings *_previousModel;
    SBHDefaultIconListLayoutProvider *_previousProvider;
    SBHIconImageCache *_previousCache;
    SBFolderIconImageCache *_previousFolderCache;
    SBHIconLibraryTableViewController *_table;
    id _previousViewProvider;
    SBHIconModel *_previousIconModel;
    id _previousRootFolder;
    id _previousCategoryProvider;
}

- (instancetype)initWithLibraryViewController:(SBHLibraryViewController *)controller {
    self = [super init];
    if (self) {
        _controller = controller;
        Ivar modelIvar = class_getInstanceVariable(controller.class, "_model");
        if (modelIvar) {
            id model = object_getIvar(controller, modelIvar);
            if ([model isKindOfClass:NSClassFromString(@"_SBHLibraryCollectionOfModelThings")]) {
                _previousModel = model;
                // The native snapshot contains weak references. Hold its rendering
                // dependencies before the Library setters replace their owners.
                _previousProvider = _previousModel.listLayoutProvider;
                _previousCache = _previousModel.iconImageCache;
                _previousFolderCache = _previousModel.folderIconImageCache;
                _previousViewProvider = _previousModel.iconViewProvider;
                _previousIconModel = _previousModel.iconModel;
                _previousRootFolder = _previousModel.rootFolder;
                _previousCategoryProvider = _previousModel.categoryMapProvider;
                _table = controller.iconTableViewController;
            }
        }
    }
    return self;
}

- (BOOL)apply {
    SBHLibraryViewController *controller = _controller;
    if (!controller || !_previousModel || !_previousProvider || !_table ||
        controller.iconTableViewController != _table) {
        return NO;
    }
    Ivar modelIvar = class_getInstanceVariable(controller.class, "_model");
    if (!modelIvar || object_getIvar(controller, modelIvar) != _previousModel) {
        return NO;
    }
    if (_previousViewProvider != controller.iconViewProvider ||
        _previousIconModel != controller.iconModel ||
        _previousRootFolder != controller.iconModel.rootFolder ||
        _previousCategoryProvider != controller.categoryMapProvider) {
        return NO;
    }
    SBHDefaultIconListLayoutProvider *provider = controller.listLayoutProvider;
    SBIconListGridLayout *previousLayout =
        [_previousProvider layoutForIconLocation:@"SBIconLocationAppLibrary"];
    SBIconListGridLayout *layout = [provider layoutForIconLocation:@"SBIconLocationAppLibrary"];
    if (!previousLayout || ![previousLayout isEqual:layout]) {
        return NO;
    }
    Class modelClass = NSClassFromString(@"_SBHLibraryCollectionOfModelThings");
    _SBHLibraryCollectionOfModelThings *model =
        [[modelClass alloc] initWithIconViewProvider:controller.iconViewProvider
                                           iconModel:controller.iconModel
                                          rootFolder:controller.iconModel.rootFolder
                                  listLayoutProvider:provider
                                      iconImageCache:controller.iconImageCache
                                folderIconImageCache:controller.folderIconImageCache
                                 categoryMapProvider:controller.categoryMapProvider];
    NSError *error;
    if (![model examineModelValidityWithError:&error]) {
        return NO;
    }
    // The category folder's grid, search graph, observers, and data source are
    // unchanged under the full native layout equality check above. Native Library
    // setters have already updated the category controllers; retain the search
    // table and refresh its rendering dependencies and existing visible views.
    _table.listLayoutProvider = provider;
    _table.iconImageCache = controller.iconImageCache;
    [_table enumerateDisplayedIconViewsUsingBlock:^(SBIconView *view) {
        view.listLayoutProvider = provider;
        if (view.iconImageCache == self->_previousCache) {
            view.iconImageCache = controller.iconImageCache;
        }
        if (view.folderIconImageCache == self->_previousFolderCache) {
            view.folderIconImageCache = controller.folderIconImageCache;
        }
    }];
    object_setIvarWithStrongDefault(controller, modelIvar, model);
    return YES;
}

@end
