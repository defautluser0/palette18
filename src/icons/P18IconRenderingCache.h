#import "P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

typedef UIImage *_Nullable (^P18IconImagePreparation)(void);

@interface P18IconRenderingCache : NSObject
+ (instancetype)sharedCache;

// Artwork is the native unmasked original. A nonnil mask supplies the native
// output shape, encoded in alpha, and is applied once after rendering.
// Returns a displayable image while preparing the requested variant. If supplied,
// ready distinguishes an exact result from a temporary image. After a successful
// queued render, each distinct completion block runs once on main. A newer visible
// revision supersedes callbacks for the previous output under the same identifier.
- (UIImage *)imageForArtwork:(UIImage *)artwork
                        mask:(nullable UIImage *)mask
                  identifier:(NSString *)identifier
              sourceRevision:(NSUInteger)sourceRevision
            bundleIdentifier:(nullable NSString *)bundleIdentifier
                       style:(P18IconImageStyle)style
                   tintColor:(UIColor *)tintColor
                      traits:(UITraitCollection *)traits
                       ready:(nullable BOOL *)ready
                  completion:(nullable dispatch_block_t)completion;

// A provider may supply the square source for an already-masked native icon.
// The provider runs on the render queue only when dedicated artwork is unavailable.
- (UIImage *)imageForArtwork:(UIImage *)artwork
                        mask:(nullable UIImage *)mask
                  identifier:(NSString *)identifier
              sourceRevision:(NSUInteger)sourceRevision
            bundleIdentifier:(nullable NSString *)bundleIdentifier
                       style:(P18IconImageStyle)style
                   tintColor:(UIColor *)tintColor
                      traits:(UITraitCollection *)traits
             originalArtwork:(nullable P18IconImagePreparation)originalArtwork
             renderedArtwork:(nullable P18IconImagePreparation)renderedArtwork
                       ready:(nullable BOOL *)ready
                  completion:(nullable dispatch_block_t)completion;

- (P18IconImagePreparation)preparationForArtwork:(UIImage *)artwork
                                            mask:(nullable UIImage *)mask
                                  sourceRevision:(NSUInteger)sourceRevision
                                bundleIdentifier:(nullable NSString *)bundleIdentifier
                                           style:(P18IconImageStyle)style
                                       tintColor:(UIColor *)tintColor
                                          traits:(UITraitCollection *)traits;
- (P18IconImagePreparation)preparationForArtwork:(UIImage *)artwork
                                            mask:(nullable UIImage *)mask
                                  sourceRevision:(NSUInteger)sourceRevision
                                bundleIdentifier:(nullable NSString *)bundleIdentifier
                                           style:(P18IconImageStyle)style
                                       tintColor:(UIColor *)tintColor
                                          traits:(UITraitCollection *)traits
                                 originalArtwork:(nullable P18IconImagePreparation)originalArtwork
                                 renderedArtwork:(nullable P18IconImagePreparation)renderedArtwork;
// Results stay alive through the main-thread commit. Nil means preparation failed.
- (nullable NSOperation *)prepareImages:(NSArray<P18IconImagePreparation> *)preparations
                             completion:(void (^)(NSArray<UIImage *> *_Nullable images))completion;
@end

NS_ASSUME_NONNULL_END
