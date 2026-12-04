#include "P18ColorConversion.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <stdlib.h>

namespace palette18 {
namespace {

constexpr float kRec709Red = 0.2126F;
constexpr float kRec709Green = 0.7152F;
constexpr float kRec709Blue = 0.0722F;
constexpr float kHueStep = 0.02F;
constexpr float kSaturation = 0.65F;
constexpr float kValue = 0.5F;
constexpr float kRandomRangeScale = 0x1.0p-31F;
constexpr double kMinimumPairDistance = 0.0784313725490196;
constexpr float kSampleLossWeight = 0.3F;
constexpr std::size_t kRandomPairCount = 300;

constexpr GrayscaleWeights kFallbackWeights = {kRec709Red, kRec709Green, kRec709Blue};

float rec709Luminance(const RGBSample &sample) {
    return sample.red * kRec709Red + sample.green * kRec709Green + sample.blue * kRec709Blue;
}

RGBSample colorForHue(float hue) {
    const float chroma = kValue * kSaturation;
    const float hueSector = hue * 6.0F;
    const float secondary = chroma * (1.0F - std::fabs(std::fmod(hueSector, 2.0F) - 1.0F));
    const float minimum = kValue - chroma;

    RGBSample color = {minimum, minimum, minimum};
    switch (static_cast<unsigned int>(hueSector)) {
    case 0:
        color.red += chroma;
        color.green += secondary;
        break;
    case 1:
        color.red += secondary;
        color.green += chroma;
        break;
    case 2:
        color.green += chroma;
        color.blue += secondary;
        break;
    case 3:
        color.green += secondary;
        color.blue += chroma;
        break;
    case 4:
        color.red += secondary;
        color.blue += chroma;
        break;
    default:
        color.red += chroma;
        color.blue += secondary;
        break;
    }
    return color;
}

bool validSamples(const std::vector<RGBSample> &samples) {
    if (samples.empty() || samples.size() > std::numeric_limits<std::uint32_t>::max()) {
        return false;
    }
    return std::all_of(samples.begin(), samples.end(), [](const RGBSample &sample) {
        return std::isfinite(sample.red) && std::isfinite(sample.green) &&
               std::isfinite(sample.blue) && sample.red >= 0.0F && sample.red <= 1.0F &&
               sample.green >= 0.0F && sample.green <= 1.0F && sample.blue >= 0.0F &&
               sample.blue <= 1.0F;
    });
}

std::uint32_t nativeRandomValue(std::uint32_t *seed, void *) {
    return static_cast<std::uint32_t>(::rand_r(seed));
}

std::uint32_t nativeRandomSampleIndex(std::uint32_t sampleCount, std::uint32_t *seed,
                                      RandomValueFunction randomValue, void *context) {
    const float random = static_cast<float>(randomValue(seed, context));
    const float scaled = (random * static_cast<float>(sampleCount)) * kRandomRangeScale;
    const auto index = static_cast<std::uint32_t>(scaled);
    return std::min(index, sampleCount - 1);
}

} // namespace

GrayscaleWeights chooseBiasedGrayscaleWeights(const std::vector<RGBSample> &samples,
                                              RandomValueFunction randomValue, void *context) {
    if (!validSamples(samples) || randomValue == nullptr) {
        return kFallbackWeights;
    }

    const std::uint32_t sampleCount = static_cast<std::uint32_t>(samples.size());
    float bestScore = -std::numeric_limits<float>::max();
    GrayscaleWeights bestWeights = kFallbackWeights;

    float hue = 0.0F;
    for (std::size_t hueIndex = 0; hueIndex < 50; ++hueIndex, hue += kHueStep) {
        const RGBSample color = colorForHue(hue);
        const float componentSum = color.red + color.green + color.blue;
        if (!std::isfinite(componentSum) || componentSum <= 0.0F) {
            continue;
        }

        const float normalization = 1.0F / componentSum;
        const GrayscaleWeights weights = {
            color.red * normalization,
            color.green * normalization,
            color.blue * normalization,
        };

        float sampleLoss = 0.0F;
        for (const RGBSample &sample : samples) {
            const float projected = sample.red * weights.red + sample.green * weights.green +
                                    sample.blue * weights.blue;
            sampleLoss += std::fabs(projected - rec709Luminance(sample));
        }
        sampleLoss /= static_cast<float>(sampleCount);

        float pairScore = 0.0F;
        std::size_t validPairCount = 0;
        std::uint32_t seed = 10;
        for (std::size_t pairIndex = 0; pairIndex < kRandomPairCount; ++pairIndex) {
            const std::uint32_t firstIndex =
                nativeRandomSampleIndex(sampleCount, &seed, randomValue, context);
            const std::uint32_t secondIndex =
                nativeRandomSampleIndex(sampleCount, &seed, randomValue, context);

            const RGBSample &first = samples[firstIndex];
            const RGBSample &second = samples[secondIndex];
            const float redDifference = first.red - second.red;
            const float greenDifference = first.green - second.green;
            const float blueDifference = first.blue - second.blue;
            const float sourceDistance =
                std::sqrt(redDifference * redDifference + greenDifference * greenDifference +
                          blueDifference * blueDifference);
            if (sourceDistance <= kMinimumPairDistance) {
                continue;
            }

            const float firstProjection =
                first.red * weights.red + first.green * weights.green + first.blue * weights.blue;
            const float secondProjection = second.red * weights.red + second.green * weights.green +
                                           second.blue * weights.blue;
            pairScore += std::log(std::fabs(firstProjection - secondProjection) + 1.0F);
            ++validPairCount;
        }

        if (validPairCount == 0) {
            continue;
        }
        pairScore /= static_cast<float>(validPairCount);
        const float score = pairScore * (1.0F - kSampleLossWeight) - sampleLoss * kSampleLossWeight;
        if (score > bestScore) {
            bestScore = score;
            bestWeights = weights;
        }
    }

    return bestWeights;
}

GrayscaleWeights chooseBiasedGrayscaleWeights(const std::vector<RGBSample> &samples) {
    return chooseBiasedGrayscaleWeights(samples, nativeRandomValue, nullptr);
}

} // namespace palette18
