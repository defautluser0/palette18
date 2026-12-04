#import "P18SettingsStorageCells.h"
#import "../private/P18IconConsumers.h"

#import <objc/runtime.h>
#import <string.h>

static Class P18StorageCellClass;
static void (*P18SetNativeStorageIcon)(id, SEL, UIImage *);

%group P18StorageCells
%hook STStorageAppCell
- (void)setIcon:(UIImage *)image {
    if (!P18HandleSettingsIcon((PSTableCell *)self, image)) %orig;
}
%end
%end

void P18ObserveStorageCell(PSTableCell *cell) {
    // StorageSettings loads on demand. A cell can receive its first native
    // image before attachment; didMoveToWindow reads it through icon below.
    if (P18StorageCellClass) return;
    Class cls = objc_lookUpClass("STStorageAppCell");
    if (!cls || ![cell isKindOfClass:cls]) return;
    Method getter = class_getInstanceMethod(cls, @selector(icon));
    Method setter = class_getInstanceMethod(cls, @selector(setIcon:));
    if (!getter || !setter || strcmp(method_getTypeEncoding(getter), "@16@0:8") ||
        strcmp(method_getTypeEncoding(setter), "v24@0:8@16")) return;
    P18SetNativeStorageIcon = (void (*)(id, SEL, UIImage *))method_getImplementation(setter);
    %init(P18StorageCells, STStorageAppCell = cls);
    P18StorageCellClass = cls;
}

UIImage *P18StorageCellArtwork(PSTableCell *cell) {
    return P18StorageCellClass && [cell isKindOfClass:P18StorageCellClass] ?
        [(STStorageAppCell *)cell icon] : nil;
}

BOOL P18SetStorageCellArtwork(PSTableCell *cell, UIImage *image) {
    if (!P18StorageCellClass || ![cell isKindOfClass:P18StorageCellClass]) return NO;
    // The inherited PSTableCell imageView is separate from the storage icon
    // view. Its native setter leaves the cloud accessory and constraints alone.
    if ([(STStorageAppCell *)cell icon] != image)
        P18SetNativeStorageIcon(cell, @selector(setIcon:), image);
    return YES;
}
