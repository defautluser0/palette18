#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, P18IconImageStyle) {
    P18IconImageStyleLight,
    P18IconImageStyleDark,
    P18IconImageStyleTinted,
};

typedef NS_ENUM(NSInteger, P18IconArtworkKind) {
    /// Full-color artwork. A tinted rendition needs foreground segmentation.
    P18IconArtworkKindOriginal,
    /// An ISAppearanceTintable rendition consumed as a Core Image mask. Some
    /// native assets are opaque RGB; do not reinterpret them as alpha masks.
    P18IconArtworkKindTintableLuminanceMask,
    /// A segmentation result with foreground coverage encoded in alpha.
    P18IconArtworkKindForegroundAlphaMask,
    /// A complete, already-composited UIAppearanceDark image.
    P18IconArtworkKindNativeDarkComplete,
    /// A UIAppearanceDark foreground rendition whose alpha reveals the background.
    P18IconArtworkKindNativeDarkForegroundAlpha,
    /// The adaptive grayscale mask prepared from original full-color artwork.
    P18IconArtworkKindAdaptiveGrayscaleMask,
    /// The intelligent-dimming fallback prepared from complete source artwork.
    P18IconArtworkKindIntelligentDimmedOriginal,
    /// Colored foreground produced by the native icon segmentation algorithm.
    P18IconArtworkKindSegmentedDarkForeground,
};

typedef NS_ENUM(NSInteger, P18IconRenderFidelity) {
    P18IconRenderFidelityNativeArtwork,
    P18IconRenderFidelityTintableMask,
    P18IconRenderFidelityForegroundMask,
    P18IconRenderFidelityAdaptiveGrayscale,
    P18IconRenderFidelityIntelligentDimmingFallback,
    P18IconRenderFidelityNativeDarkForeground,
    /// Native complete Dark artwork with the system's dedicated-asset dimming path applied.
    P18IconRenderFidelityNativeDarkDedicatedDimming,
    P18IconRenderFidelityGrayscaleFallback,
    P18IconRenderFidelityNeedsSegmentation,
    P18IconRenderFidelityNeedsDimming,
};

@interface P18PreparedIconArtwork : NSObject
@property (nonatomic, readonly) P18IconArtworkKind kind;
@property (nonatomic, readonly) CGSize pointSize;
@property (nonatomic, readonly) CGFloat scale;
@end

@interface P18IconRenderResult : NSObject
@property (nonatomic, strong, readonly) UIImage *image;
@property (nonatomic, readonly) P18IconRenderFidelity fidelity;
@end

/// Stateless icon composition. Sources are unmasked artwork with a valid source
/// color space; untagged CGImages are treated as standard sRGB and untagged
/// CIImages are rejected. Pixels must match size * scale. RGB source profiles
/// are preserved for output; grayscale sources render to sRGB. High-bit-depth
/// inputs use a 16-bit-float output format.
/// Preparation records artwork semantics; tinting consumes an already prepared
/// mask and does not rerun segmentation.
@interface P18IconRenderer : NSObject

+ (instancetype)sharedRenderer;

/// Generates the native Dark gradient with the reference image's geometry/profile.
- (nullable UIImage *)darkBackgroundForReferenceImage:(UIImage *)reference
                                                error:(NSError *_Nullable *_Nullable)error;

- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                            error:(NSError *_Nullable *_Nullable)error;

/// Prepares style-specific, expensive derived artwork once. In particular,
/// original artwork prepared for Tinted stores its adaptive grayscale mask so
/// preview tint changes only execute the composition path.
- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                         forStyle:(P18IconImageStyle)style
                                            error:(NSError *_Nullable *_Nullable)error;

/// The system may optionally run intelligent dimming over dedicated Dark assets.
/// Pass the resolved ISDefaults value; it is intentionally not inferred here.
- (nullable P18PreparedIconArtwork *)prepareImage:(UIImage *)image
                                             kind:(P18IconArtworkKind)kind
                                         forStyle:(P18IconImageStyle)style
                           dimDedicatedDarkAssets:(BOOL)dimDedicatedDarkAssets
                                            error:(NSError *_Nullable *_Nullable)error;

- (nullable P18IconRenderResult *)renderArtwork:(P18PreparedIconArtwork *)artwork
                                          style:(P18IconImageStyle)style
                                      tintColor:(nullable UIColor *)tintColor
                                          error:(NSError *_Nullable *_Nullable)error;

/// Applies a new tint to a previously prepared tintable/foreground mask.
- (nullable P18IconRenderResult *)renderPreparedTint:(P18PreparedIconArtwork *)artwork
                                           tintColor:(UIColor *)tintColor
                                               error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
