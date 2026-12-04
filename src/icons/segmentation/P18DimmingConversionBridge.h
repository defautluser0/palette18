#import <Foundation/Foundation.h>

#import <stdbool.h>
#import <stddef.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(uint8_t, P18DimmingAlphaMode) {
    P18DimmingAlphaModeOpaque,
    P18DimmingAlphaModeStraight,
    P18DimmingAlphaModePremultiplied,
};

typedef struct {
    bool isDimmable;
    bool adjustsHighlights;
    bool adjustsMeanBrightness;
    float highlightBrightnessAdjustmentFactor;
    float meanBrightnessAfterHighlightAdjustment;
    float targetHighlightBrightnessLevel;
    float targetMeanBrightnessLevel;
    float minimumMeanBrightnessAdjustmentFactor;
} P18DimmingParameters;

FOUNDATION_EXPORT bool P18ComputeDimmingParameters(const uint8_t *bytes, size_t width,
                                                   size_t height, size_t bytesPerRow,
                                                   size_t redOffset, size_t greenOffset,
                                                   size_t blueOffset, size_t alphaOffset,
                                                   P18DimmingAlphaMode alphaMode,
                                                   P18DimmingParameters *parameters);

FOUNDATION_EXPORT bool P18ApplyIntelligentDimming(
    const uint8_t *sourceBytes, uint8_t *destinationBytes, size_t destinationCapacity, size_t width,
    size_t height, size_t bytesPerRow, size_t redOffset, size_t greenOffset, size_t blueOffset,
    size_t alphaOffset, P18DimmingAlphaMode alphaMode, const P18DimmingParameters *parameters);

NS_ASSUME_NONNULL_END
