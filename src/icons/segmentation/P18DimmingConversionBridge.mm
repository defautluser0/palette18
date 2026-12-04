#import "P18DimmingConversionBridge.h"

#include "P18DimmingConversion.hpp"

#include <algorithm>
#include <cstring>
#include <limits>

static palette18::RGBA8ImageView P18MakeImageView(const uint8_t *bytes, size_t width, size_t height,
                                                  size_t bytesPerRow, size_t redOffset,
                                                  size_t greenOffset, size_t blueOffset,
                                                  size_t alphaOffset,
                                                  P18DimmingAlphaMode alphaMode) {
    palette18::AlphaMode cppAlphaMode;
    switch (alphaMode) {
    case P18DimmingAlphaModeOpaque:
        cppAlphaMode = palette18::AlphaMode::Opaque;
        break;
    case P18DimmingAlphaModeStraight:
        cppAlphaMode = palette18::AlphaMode::Straight;
        break;
    default:
        cppAlphaMode = palette18::AlphaMode::Premultiplied;
        break;
    }
    return {bytes,       width,      height,      bytesPerRow, redOffset,
            greenOffset, blueOffset, alphaOffset, cppAlphaMode};
}

static bool P18IsValidInput(const uint8_t *bytes, size_t width, size_t height, size_t bytesPerRow,
                            size_t redOffset, size_t greenOffset, size_t blueOffset,
                            size_t alphaOffset, P18DimmingAlphaMode alphaMode) {
    if (bytes == nullptr || width == 0 || height == 0 || width > SIZE_MAX / 4 ||
        bytesPerRow < width * 4 || height > SIZE_MAX / bytesPerRow || width > UINT32_MAX / height ||
        redOffset >= 4 || greenOffset >= 4 || blueOffset >= 4 || redOffset == greenOffset ||
        redOffset == blueOffset || greenOffset == blueOffset ||
        alphaMode > P18DimmingAlphaModePremultiplied) {
        return false;
    }
    return alphaMode == P18DimmingAlphaModeOpaque ||
           (alphaOffset < 4 && alphaOffset != redOffset && alphaOffset != greenOffset &&
            alphaOffset != blueOffset);
}

static void P18CopyParameters(const palette18::DimmingParameters &source,
                              P18DimmingParameters *destination) {
    destination->isDimmable = source.isDimmable;
    destination->adjustsHighlights = source.adjustsHighlights;
    destination->adjustsMeanBrightness = source.adjustsMeanBrightness;
    destination->highlightBrightnessAdjustmentFactor = source.highlightBrightnessAdjustmentFactor;
    destination->meanBrightnessAfterHighlightAdjustment =
        source.meanBrightnessAfterHighlightAdjustment;
    destination->targetHighlightBrightnessLevel = source.targetHighlightBrightnessLevel;
    destination->targetMeanBrightnessLevel = source.targetMeanBrightnessLevel;
    destination->minimumMeanBrightnessAdjustmentFactor =
        source.minimumMeanBrightnessAdjustmentFactor;
}

static palette18::DimmingParameters P18CopyParameters(const P18DimmingParameters *source) {
    return {source->isDimmable,
            source->adjustsHighlights,
            source->adjustsMeanBrightness,
            source->highlightBrightnessAdjustmentFactor,
            source->meanBrightnessAfterHighlightAdjustment,
            source->targetHighlightBrightnessLevel,
            source->targetMeanBrightnessLevel,
            source->minimumMeanBrightnessAdjustmentFactor};
}

bool P18ComputeDimmingParameters(const uint8_t *bytes, size_t width, size_t height,
                                 size_t bytesPerRow, size_t redOffset, size_t greenOffset,
                                 size_t blueOffset, size_t alphaOffset,
                                 P18DimmingAlphaMode alphaMode, P18DimmingParameters *parameters) {
    if (parameters == nullptr ||
        !P18IsValidInput(bytes, width, height, bytesPerRow, redOffset, greenOffset, blueOffset,
                         alphaOffset, alphaMode)) {
        return false;
    }
    const palette18::RGBA8ImageView image =
        P18MakeImageView(bytes, width, height, bytesPerRow, redOffset, greenOffset, blueOffset,
                         alphaOffset, alphaMode);
    P18CopyParameters(palette18::computeDimmingParameters(image), parameters);
    return true;
}

bool P18ApplyIntelligentDimming(const uint8_t *sourceBytes, uint8_t *destinationBytes,
                                size_t destinationCapacity, size_t width, size_t height,
                                size_t bytesPerRow, size_t redOffset, size_t greenOffset,
                                size_t blueOffset, size_t alphaOffset,
                                P18DimmingAlphaMode alphaMode,
                                const P18DimmingParameters *parameters) {
    if (destinationBytes == nullptr || parameters == nullptr ||
        !P18IsValidInput(sourceBytes, width, height, bytesPerRow, redOffset, greenOffset,
                         blueOffset, alphaOffset, alphaMode) ||
        height > std::numeric_limits<size_t>::max() / bytesPerRow ||
        destinationCapacity < bytesPerRow * height) {
        return false;
    }
    const palette18::RGBA8ImageView image =
        P18MakeImageView(sourceBytes, width, height, bytesPerRow, redOffset, greenOffset,
                         blueOffset, alphaOffset, alphaMode);
    const std::vector<uint8_t> output =
        palette18::applyIntelligentDimming(image, P18CopyParameters(parameters));
    if (output.empty()) {
        return false;
    }
    std::memcpy(destinationBytes, output.data(), output.size());
    return true;
}
