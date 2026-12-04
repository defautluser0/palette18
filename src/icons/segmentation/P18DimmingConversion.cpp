#include "P18DimmingConversion.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <stdlib.h>

namespace palette18 {
namespace {

constexpr std::size_t kSampleCount = 2000;
constexpr std::size_t kHistogramBucketCount = 100;
constexpr std::size_t kHighlightSampleCount = 300;
constexpr float kRec709Red = 0.2126F;
constexpr float kRec709Green = 0.7152F;
constexpr float kRec709Blue = 0.0722F;
constexpr float kTargetHighlight = 0.925F;
constexpr float kTargetMean = 0.45F;
constexpr float kMinimumMeanFactor = 0.65F;
constexpr float kRandomRangeScale = 0x1.0p-31F;

struct RGBColor {
    float red;
    float green;
    float blue;
};

struct XYZColor {
    float x;
    float y;
    float z;
};

struct LabColor {
    float lightness;
    float a;
    float b;
};

bool validImage(const RGBA8ImageView &image) {
    if (image.bytes == nullptr || image.width == 0 || image.height == 0 ||
        image.width > std::numeric_limits<std::size_t>::max() / 4 ||
        image.bytesPerRow < image.width * 4 ||
        image.height > std::numeric_limits<std::size_t>::max() / image.bytesPerRow ||
        image.width > std::numeric_limits<std::uint32_t>::max() / image.height) {
        return false;
    }

    const std::size_t offsets[] = {image.redOffset, image.greenOffset, image.blueOffset};
    for (std::size_t offset : offsets) {
        if (offset >= 4) {
            return false;
        }
    }
    if (offsets[0] == offsets[1] || offsets[0] == offsets[2] || offsets[1] == offsets[2]) {
        return false;
    }
    if (image.alphaMode == AlphaMode::Opaque) {
        return true;
    }
    if (image.alphaMode != AlphaMode::Straight && image.alphaMode != AlphaMode::Premultiplied) {
        return false;
    }
    return image.alphaOffset < 4 && image.alphaOffset != offsets[0] &&
           image.alphaOffset != offsets[1] && image.alphaOffset != offsets[2];
}

bool validParameters(const DimmingParameters &parameters) {
    const float values[] = {
        parameters.highlightBrightnessAdjustmentFactor,
        parameters.meanBrightnessAfterHighlightAdjustment,
        parameters.targetHighlightBrightnessLevel,
        parameters.targetMeanBrightnessLevel,
        parameters.minimumMeanBrightnessAdjustmentFactor,
    };
    for (float value : values) {
        if (!std::isfinite(value) || value < 0.0F || value > 1.0F) {
            return false;
        }
    }
    return true;
}

float channelAt(const std::uint8_t *pixel, std::size_t offset) {
    return static_cast<float>(pixel[offset]) / 255.0F;
}

RGBColor straightRGB(const std::uint8_t *pixel, const RGBA8ImageView &image, float &alpha) {
    alpha = image.alphaMode == AlphaMode::Opaque ? 1.0F : channelAt(pixel, image.alphaOffset);
    RGBColor color = {channelAt(pixel, image.redOffset), channelAt(pixel, image.greenOffset),
                      channelAt(pixel, image.blueOffset)};
    if (image.alphaMode == AlphaMode::Premultiplied && alpha > 0.0F) {
        color.red /= alpha;
        color.green /= alpha;
        color.blue /= alpha;
    }
    return color;
}

float luminance(const RGBColor &color) {
    return color.red * kRec709Red + color.green * kRec709Green + color.blue * kRec709Blue;
}

float sampleLuminance(const RGBA8ImageView &image, std::uint32_t pixelIndex) {
    const std::size_t x = pixelIndex % image.width;
    const std::size_t y = pixelIndex / image.width;
    const std::uint8_t *pixel = image.bytes + y * image.bytesPerRow + x * 4;
    float alpha = 1.0F;
    return luminance(straightRGB(pixel, image, alpha));
}

float highlightAdjustedLuminance(float luminanceValue, float highlightFactor) {
    if (highlightFactor >= 1.0F) {
        return luminanceValue;
    }
    const float exponent = 1.0F / (1.0F - highlightFactor) - 1.0F;
    return luminanceValue * (1.0F - (1.0F - highlightFactor) * std::pow(luminanceValue, exponent));
}

float labCurve(float value) {
    if (value > 0.008856F) {
        return std::pow(value, 1.0F / 3.0F);
    }
    return value * 7.787F + 0.13793103448275862F;
}

float inverseLabCurve(float value) {
    if (value > 0.206897F) {
        return value * value * value;
    }
    return (value - 0.13793103448275862F) / 7.787F;
}

float sRGBToLinear(float value) {
    if (value > 0.04045F) {
        return std::pow((value + 0.055F) / 1.055F, 2.4F);
    }
    return value / 12.92F;
}

float linearToSRGB(float value) {
    if (value > 0.0031308F) {
        return 1.055F * std::pow(value, 1.0F / 2.4F) - 0.055F;
    }
    return 12.92F * value;
}

XYZColor rgbToXYZ(const RGBColor &color) {
    const float red = sRGBToLinear(color.red);
    const float green = sRGBToLinear(color.green);
    const float blue = sRGBToLinear(color.blue);
    return {
        red * 0.412452996F + green * 0.357580006F + blue * 0.180423006F,
        red * 0.212670997F + green * 0.715160012F + blue * 0.072168998F,
        red * 0.019334000F + green * 0.119193003F + blue * 0.950227022F,
    };
}

LabColor xyzToLab(const XYZColor &color) {
    const float x = labCurve(color.x * 1.052126527F);
    const float y = labCurve(color.y);
    const float z = labCurve(color.z * 0.918481052F);
    return {116.0F * y - 16.0F, 500.0F * (x - y), 200.0F * (y - z)};
}

LabColor rgbToLab(const RGBColor &color) {
    return xyzToLab(rgbToXYZ(color));
}

XYZColor labToXYZ(const LabColor &color) {
    const float y = (color.lightness + 16.0F) / 116.0F;
    const float x = y + color.a / 500.0F;
    const float z = y - color.b / 200.0F;
    return {inverseLabCurve(x) * 0.9504560232F, inverseLabCurve(y),
            inverseLabCurve(z) * 1.0887540579F};
}

RGBColor xyzToRGB(const XYZColor &color) {
    const float red = color.x * 3.240478992F - color.y * 1.537150025F - color.z * 0.498535007F;
    const float green = color.x * -0.969255984F + color.y * 1.875991940F + color.z * 0.041556001F;
    const float blue = color.x * 0.055647999F - color.y * 0.204043001F + color.z * 1.057311058F;
    return {linearToSRGB(red), linearToSRGB(green), linearToSRGB(blue)};
}

RGBColor labToRGB(const LabColor &color) {
    return xyzToRGB(labToXYZ(color));
}

std::uint8_t quantize(float value) {
    if (!std::isfinite(value) || value <= 0.0F) {
        return 0;
    }
    if (value >= 1.0F) {
        return 255;
    }
    return static_cast<std::uint8_t>(value * 255.0F);
}

} // namespace

DimmingParameters computeDimmingParameters(const RGBA8ImageView &image) {
    DimmingParameters parameters = {
        false, false, false, 1.0F, 0.0F, kTargetHighlight, kTargetMean, kMinimumMeanFactor};
    if (!validImage(image)) {
        return parameters;
    }

    const std::uint32_t pixelCount = static_cast<std::uint32_t>(image.width * image.height);
    std::uint32_t seed = 10;
    std::vector<float> sampleLuminances;
    sampleLuminances.reserve(kSampleCount);
    std::size_t histogram[kHistogramBucketCount] = {};
    float sum = 0.0F;
    for (std::size_t index = 0; index < kSampleCount; ++index) {
        const float random = static_cast<float>(::rand_r(&seed));
        const float scaledIndex = (random * static_cast<float>(pixelCount)) * kRandomRangeScale;
        const std::uint32_t pixelIndex =
            std::min(static_cast<std::uint32_t>(scaledIndex), pixelCount - 1);
        const float sample = sampleLuminance(image, pixelIndex);
        sampleLuminances.push_back(sample);
        sum += sample;
        const int bucket = std::min(static_cast<int>(sample * 100.0F), 99);
        ++histogram[bucket];
    }

    int percentileBucket = 99;
    std::size_t brightSampleCount = 0;
    for (; percentileBucket >= 0; --percentileBucket) {
        brightSampleCount += histogram[percentileBucket];
        if (brightSampleCount >= kHighlightSampleCount) {
            break;
        }
    }
    const float highlightBrightness =
        percentileBucket < 0 ? 1.0F : static_cast<float>(percentileBucket) / 99.0F;
    const float meanBrightness = sum / static_cast<float>(kSampleCount);
    parameters.adjustsHighlights = highlightBrightness > kTargetHighlight;
    parameters.highlightBrightnessAdjustmentFactor =
        parameters.adjustsHighlights ? kTargetHighlight / highlightBrightness : 1.0F;
    parameters.adjustsMeanBrightness = meanBrightness > kTargetMean;
    parameters.meanBrightnessAfterHighlightAdjustment = meanBrightness;

    if (parameters.adjustsHighlights) {
        float adjustedSum = 0.0F;
        for (float sample : sampleLuminances) {
            adjustedSum +=
                highlightAdjustedLuminance(sample, parameters.highlightBrightnessAdjustmentFactor);
        }
        parameters.meanBrightnessAfterHighlightAdjustment =
            adjustedSum / static_cast<float>(kSampleCount);
    }
    parameters.isDimmable = parameters.adjustsHighlights || parameters.adjustsMeanBrightness;
    return parameters;
}

std::vector<std::uint8_t> applyIntelligentDimming(const RGBA8ImageView &image,
                                                  const DimmingParameters &parameters) {
    if (!validImage(image) || !validParameters(parameters)) {
        return {};
    }

    const std::size_t byteCount = image.bytesPerRow * image.height;
    std::vector<std::uint8_t> output(image.bytes, image.bytes + byteCount);
    if (!parameters.isDimmable) {
        return output;
    }

    const float sampleMean = parameters.meanBrightnessAfterHighlightAdjustment;
    const float meanDenominator = sampleMean + sampleMean * sampleMean * sampleMean;
    float meanFactor = 1.0F;
    if (parameters.adjustsMeanBrightness && meanDenominator > 0.0F) {
        meanFactor = (parameters.targetMeanBrightnessLevel + sampleMean * sampleMean * sampleMean) /
                     meanDenominator;
        meanFactor =
            std::max(parameters.minimumMeanBrightnessAdjustmentFactor, std::min(meanFactor, 1.0F));
    }

    for (std::size_t y = 0; y < image.height; ++y) {
        const std::uint8_t *sourceRow = image.bytes + y * image.bytesPerRow;
        std::uint8_t *destinationRow = output.data() + y * image.bytesPerRow;
        for (std::size_t x = 0; x < image.width; ++x) {
            const std::uint8_t *source = sourceRow + x * 4;
            std::uint8_t *destination = destinationRow + x * 4;
            float alpha = 1.0F;
            RGBColor color = straightRGB(source, image, alpha);
            if (alpha <= 0.0F) {
                destination[image.redOffset] = 0;
                destination[image.greenOffset] = 0;
                destination[image.blueOffset] = 0;
                if (image.alphaMode != AlphaMode::Opaque) {
                    destination[image.alphaOffset] = 0;
                }
                continue;
            }

            const float pixelLuminance = luminance(color);
            if (parameters.adjustsHighlights &&
                parameters.highlightBrightnessAdjustmentFactor < 1.0F) {
                const float exponent =
                    1.0F / (1.0F - parameters.highlightBrightnessAdjustmentFactor) - 1.0F;
                const float factor =
                    1.0F - (1.0F - parameters.highlightBrightnessAdjustmentFactor) *
                               std::pow(pixelLuminance, exponent);
                color.red *= factor;
                color.green *= factor;
                color.blue *= factor;
            }

            if (parameters.adjustsMeanBrightness) {
                if (pixelLuminance == 0.0F) {
                    // ISDimmingConversion bypasses the Lab transform for black;
                    // otherwise adjustedLuminance / pixelLuminance becomes 0/0.
                    color = {0.0F, 0.0F, 0.0F};
                } else {
                    const float pixelCubic = pixelLuminance * pixelLuminance * pixelLuminance;
                    const float adjustedLuminance =
                        meanFactor * pixelLuminance + (1.0F - meanFactor) * pixelCubic;
                    const float lightnessFactor = adjustedLuminance / pixelLuminance;
                    LabColor lab = rgbToLab(color);
                    lab.lightness *= lightnessFactor;
                    color = labToRGB(lab);
                }
            }

            const float premultiplier = image.alphaMode == AlphaMode::Opaque ? 1.0F : alpha;
            destination[image.redOffset] =
                quantize(std::max(0.0F, std::min(1.0F, color.red)) * premultiplier);
            destination[image.greenOffset] =
                quantize(std::max(0.0F, std::min(1.0F, color.green)) * premultiplier);
            destination[image.blueOffset] =
                quantize(std::max(0.0F, std::min(1.0F, color.blue)) * premultiplier);
            if (image.alphaMode != AlphaMode::Opaque) {
                destination[image.alphaOffset] = quantize(alpha);
            }
        }
    }
    return output;
}

} // namespace palette18
