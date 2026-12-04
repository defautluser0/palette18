#import <UIKit/UIKit.h>

@interface CUINamedImage : NSObject
@property (nonatomic, readonly) NSString *appearance;
@property (nonatomic, readonly) CGImageRef image;
@property (nonatomic, readonly) CGSize size;
@property (nonatomic, readonly) CGFloat scale;
@property (nonatomic, readonly) NSInteger idiom;
@property (nonatomic, readonly) NSInteger displayGamut;
@property (nonatomic, readonly) NSInteger layoutDirection;
@end

@interface CUIStructuredThemeStore : NSObject
- (NSArray *)imagesWithName:(NSString *)name;
@end

@interface CUICatalog : NSObject
- (instancetype)initWithName:(NSString *)name fromBundle:(NSBundle *)bundle error:(NSError **)error;
- (CUIStructuredThemeStore *)_themeStore;
- (CUINamedImage *)iconImageWithName:(NSString *)name
                         scaleFactor:(CGFloat)scale
                         deviceIdiom:(NSInteger)idiom
                       deviceSubtype:(NSUInteger)subtype
                        displayGamut:(NSInteger)gamut
                     layoutDirection:(NSInteger)direction
                 sizeClassHorizontal:(NSInteger)horizontal
                   sizeClassVertical:(NSInteger)vertical
                         desiredSize:(CGSize)size
                      appearanceName:(NSString *)appearance;
@end
