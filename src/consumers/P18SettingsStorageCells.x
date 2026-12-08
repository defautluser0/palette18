#import "P18SettingsStorageCells.h"
#import "../private/P18IconConsumers.h"

#import <objc/runtime.h>
#import <string.h>

typedef void (*P18StorageIconSetter)(id, SEL, UIImage *);

static Class P18StorageAppCellClass;
static Class P18StorageSystemCellClass;
static P18StorageIconSetter P18SetNativeStorageAppIcon;
static P18StorageIconSetter P18SetNativeStorageSystemIcon;

%group P18StorageAppCell
%hook STStorageAppCell
- (void)setIcon:(UIImage *)image {
    if (!P18HandleSettingsIcon((PSTableCell *)self, image)) %orig;
}
%end
%end

%group P18StorageSystemCell
%hook STStorageSystemCell
- (void)setIcon:(UIImage *)image {
    if (!P18HandleSettingsIcon((PSTableCell *)self, image)) %orig;
}
%end
%end

static P18StorageIconSetter P18NativeStorageIconSetter(Class cls) {
    Method getter = class_getInstanceMethod(cls, @selector(icon));
    Method setter = class_getInstanceMethod(cls, @selector(setIcon:));
    if (!getter || !setter || strcmp(method_getTypeEncoding(getter), "@16@0:8") ||
        strcmp(method_getTypeEncoding(setter), "v24@0:8@16")) return NULL;
    return (P18StorageIconSetter)method_getImplementation(setter);
}

void P18ObserveStorageCell(PSTableCell *cell) {
    // StorageSettings loads on demand. A cell can receive its first native
    // image before attachment; didMoveToWindow reads it through icon below.
    if (!P18StorageAppCellClass) {
        Class cls = objc_lookUpClass("STStorageAppCell");
        if (cls && [cell isKindOfClass:cls] &&
            (P18SetNativeStorageAppIcon = P18NativeStorageIconSetter(cls))) {
            %init(P18StorageAppCell, STStorageAppCell = cls);
            P18StorageAppCellClass = cls;
        }
    }
    if (!P18StorageSystemCellClass) {
        Class cls = objc_lookUpClass("STStorageSystemCell");
        if (cls && [cell isKindOfClass:cls] &&
            (P18SetNativeStorageSystemIcon = P18NativeStorageIconSetter(cls))) {
            %init(P18StorageSystemCell, STStorageSystemCell = cls);
            P18StorageSystemCellClass = cls;
        }
    }
}

static P18StorageIconSetter P18StorageIconSetterForCell(PSTableCell *cell) {
    if (P18StorageAppCellClass && [cell isKindOfClass:P18StorageAppCellClass])
        return P18SetNativeStorageAppIcon;
    if (P18StorageSystemCellClass && [cell isKindOfClass:P18StorageSystemCellClass])
        return P18SetNativeStorageSystemIcon;
    return NULL;
}

UIImage *P18StorageCellArtwork(PSTableCell *cell) {
    return P18StorageIconSetterForCell(cell) ? [(STStorageTableCell *)cell icon] : nil;
}

BOOL P18SetStorageCellArtwork(PSTableCell *cell, UIImage *image) {
    P18StorageIconSetter setter = P18StorageIconSetterForCell(cell);
    if (!setter) return NO;
    // The inherited PSTableCell imageView is separate from the storage icon
    // view. Its native setter leaves the cloud accessory and constraints alone.
    if ([(STStorageTableCell *)cell icon] != image)
        setter(cell, @selector(setIcon:), image);
    return YES;
}
