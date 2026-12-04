#pragma once

#include <cstddef>
#include <cstdint>
#include <vector>

namespace palette18 {

enum class AlphaMode : std::uint8_t {
    Opaque,
    Straight,
    Premultiplied,
};

struct RGBA8ImageView {
    const std::uint8_t *bytes;
    std::size_t width;
    std::size_t height;
    std::size_t bytesPerRow;
    std::size_t redOffset;
    std::size_t greenOffset;
    std::size_t blueOffset;
    std::size_t alphaOffset;
    AlphaMode alphaMode;
};

struct DimmingParameters {
    bool isDimmable;
    bool adjustsHighlights;
    bool adjustsMeanBrightness;
    float highlightBrightnessAdjustmentFactor;
    float meanBrightnessAfterHighlightAdjustment;
    float targetHighlightBrightnessLevel;
    float targetMeanBrightnessLevel;
    float minimumMeanBrightnessAdjustmentFactor;
};

/// Matches ISDimmingConversion's deterministic 2000-pixel sample pass. The
/// input buffer is sRGB-encoded RGBA8 with explicitly described channel layout.
DimmingParameters computeDimmingParameters(const RGBA8ImageView &image);

/// Applies the native highlight and Lab lightness adjustments. The returned
/// bytes preserve the input row stride and channel layout.
std::vector<std::uint8_t> applyIntelligentDimming(const RGBA8ImageView &image,
                                                  const DimmingParameters &parameters);

} // namespace palette18
