#pragma once

#include <cstddef>
#include <cstdint>

namespace palette18 {

struct IconSegmentationOptions {
    bool enhanceDarkColors = true;
    bool recolorSingleForegroundOnGradient = true;
};

/// Segments square RGBA8 icon artwork using the native strict-then-loose passes.
/// `tintable` is an optional one-byte-per-pixel coverage output; `dark` is an
/// optional premultiplied RGBA8 output. A false result selects the corresponding
/// grayscale or intelligent-dimming fallback. Source RGB is sRGB encoded.
bool segmentIcon(std::size_t width, std::size_t height, const std::uint8_t *source,
                 std::uint8_t *tintable, std::uint8_t *dark,
                 const IconSegmentationOptions &options = {});

} // namespace palette18
