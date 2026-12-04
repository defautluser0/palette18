#pragma once

#include <cstdint>
#include <vector>

namespace palette18 {

struct RGBSample {
    float red;
    float green;
    float blue;
};

struct GrayscaleWeights {
    float red;
    float green;
    float blue;
};

using RandomValueFunction = std::uint32_t (*)(std::uint32_t *seed, void *context);

/// Chooses the biased grayscale matrix used by ISBiasedGrayscaleConversion.
/// Samples are sRGB-encoded RGB values normalized to [0, 1], as provided by
/// the conversion's representative-sample API. Native pair sampling uses a
/// per-candidate rand_r stream seeded with 10; the callback overload exposes
/// that stream for deterministic fixtures.
GrayscaleWeights chooseBiasedGrayscaleWeights(const std::vector<RGBSample> &samples,
                                              RandomValueFunction randomValue, void *context);

/// Uses rand_r with the native seed and float scaling behavior.
GrayscaleWeights chooseBiasedGrayscaleWeights(const std::vector<RGBSample> &samples);

} // namespace palette18
