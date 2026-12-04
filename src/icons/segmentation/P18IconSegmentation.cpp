#include "P18IconSegmentation.hpp"
#include "P18Segmentation.hpp"
#include "P18ColorConversion.hpp"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <limits>
#include <vector>

namespace palette18 {
namespace {

using Color = SegmentationVector;

Color pixelColor(const std::uint8_t *source, std::size_t index) {
    const std::uint8_t *pixel = source + index * 4;
    return {pixel[0] / 255.0f, pixel[1] / 255.0f, pixel[2] / 255.0f, 0.0f};
}

float colorDistance(const Color &a, const Color &b) {
    float red = a[0] - b[0], green = a[1] - b[1], blue = a[2] - b[2];
    return std::sqrt((red * red + green * green) + blue * blue);
}

Color hsvToRGB(const Color &hsv) {
    Color result{};
    constexpr float offsets[] = {1.0f, 0.6666666865348816f, 0.3333333432674408f};
    for (std::size_t channel = 0; channel < 3; ++channel) {
        float hue = hsv[0] + offsets[channel];
        hue = std::fmin(hue - std::floor(hue), 0.9999999403953552f);
        float triangular = std::fabs(std::fma(6.0f, hue, -3.0f)) - 1.0f;
        triangular = std::fmin(std::fmax(triangular, 0.0f), 1.0f);
        result[channel] = std::fma(triangular - 1.0f, hsv[1], 1.0f) * hsv[2];
    }
    result[3] = std::fma(-1.0f, hsv[1], 1.0f) * hsv[2];
    return result;
}

const Color darkBackground = {0.0784f, 0.0784f, 0.0784f, 0.0784f};

bool lightenDarkColor(const Color &color, Color &output) {
    output = color;
    if (segmentationContrastRatio(color, darkBackground) >= 4.5f)
        return true;
    Color hsv = segmentationRGBToHSV(color);
    for (;;) {
        hsv[2] = static_cast<float>(static_cast<double>(hsv[2]) + 0.05);
        if (hsv[2] > 1.0f)
            break;
        Color candidate = hsvToRGB(hsv);
        if (segmentationContrastRatio(candidate, darkBackground) >= 4.5f) {
            output = candidate;
            return true;
        }
    }
    hsv[2] = 1.0f;
    for (;;) {
        hsv[1] = static_cast<float>(static_cast<double>(hsv[1]) - 0.05);
        if (hsv[1] < 0.0f)
            return false;
        Color candidate = hsvToRGB(hsv);
        if (segmentationContrastRatio(candidate, darkBackground) >= 3.0f) {
            output = candidate;
            return true;
        }
    }
}

bool shouldGenerateDark(const Color &foreground, const Color &background, bool enhance,
                        Color &output) {
    const Color black{}, white = {1, 1, 1, 1};
    bool foregroundNeutral =
        static_cast<double>(colorDistance(foreground, black)) <= 60.0 / 255.0 ||
        static_cast<double>(colorDistance(foreground, white)) <= 60.0 / 255.0;
    bool backgroundColored = static_cast<double>(colorDistance(background, black)) > 60.0 / 255.0 &&
                             static_cast<double>(colorDistance(background, white)) > 60.0 / 255.0;
    bool replaceForeground =
        segmentationContrastRatio(foreground, darkBackground) < 3.0f || backgroundColored;
    if (!enhance) {
        if (!replaceForeground) {
            output = foreground;
            return true;
        }
        if (!foregroundNeutral || segmentationContrastRatio(background, darkBackground) < 3.0f)
            return false;
        output = background;
        return true;
    }
    if (!replaceForeground) {
        lightenDarkColor(foreground, output);
        return true;
    }
    if (!foregroundNeutral)
        return lightenDarkColor(foreground, output) && !backgroundColored;
    if (segmentationContrastRatio(background, darkBackground) >= 3.0f) {
        lightenDarkColor(background, output);
        return true;
    }
    if (lightenDarkColor(foreground, output) && !backgroundColored)
        return true;
    return lightenDarkColor(background, output);
}

std::vector<std::uint8_t> iconFlags(int width, int height, const std::uint8_t *samples,
                                    bool strict) {
    std::vector<std::uint8_t> flags(static_cast<std::size_t>(width) * height);
    const int threshold = strict ? 2 : 150;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const int index = y * width + x;
            if (samples[index * 4 + 3] > threshold) {
                flags[index] = 1;
                continue;
            }
            int count = 0, foreground = 0;
            for (int dy = std::max(0, y - 1); dy <= std::min(height - 1, y + 1); ++dy) {
                for (int dx = std::max(0, x - 1); dx <= std::min(width - 1, x + 1); ++dx) {
                    ++count;
                    foreground += samples[(dy * width + dx) * 4 + 3] > threshold;
                }
            }
            flags[index] = foreground >= count - 1;
        }
    }
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const int index = y * width + x;
            bool same = true;
            for (int dy = std::max(0, y - 1); dy <= std::min(height - 1, y + 1); ++dy) {
                for (int dx = std::max(0, x - 1); dx <= std::min(width - 1, x + 1); ++dx) {
                    same &= (flags[dy * width + dx] & 1) == (flags[index] & 1);
                }
            }
            if (same)
                flags[index] |= 2;
        }
    }
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const int index = y * width + x;
            if (!(flags[index] & 1)) {
                flags[index] |= 0x10;
                continue;
            }
            const Color color = pixelColor(samples, index);
            int similar = 0;
            for (int dy = std::max(0, y - 1); dy <= std::min(height - 1, y + 1); ++dy) {
                for (int dx = std::max(0, x - 1); dx <= std::min(width - 1, x + 1); ++dx) {
                    similar += static_cast<double>(colorDistance(
                                   color, pixelColor(samples, dy * width + dx))) <= 10.0 / 255.0;
                }
            }
            if (similar > 5)
                flags[index] |= 0x10;
        }
    }
    return flags;
}

std::vector<std::uint8_t> additionalGradientFlags(int width, int height, bool refine,
                                                  const std::uint8_t *samples,
                                                  const std::vector<std::uint8_t> &flags) {
    std::vector<std::uint8_t> result(flags.size());
    double threshold = refine ? 17.0 / 255.0 : 50.0 / 255.0;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const int index = y * width + x;
            if (!(flags[index] & 1))
                continue;
            Color color = pixelColor(samples, index);
            bool different = false;
            for (int dy = std::max(0, y - 1); dy <= std::min(height - 1, y + 1); ++dy) {
                for (int dx = std::max(0, x - 1); dx <= std::min(width - 1, x + 1); ++dx) {
                    different |= static_cast<double>(colorDistance(
                                     color, pixelColor(samples, dy * width + dx))) > threshold;
                }
            }
            result[index] = different;
        }
    }
    if (!refine)
        return result;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            bool uniform = true;
            for (int dy = std::max(0, y - 1); dy <= std::min(height - 1, y + 1); ++dy) {
                for (int dx = std::max(0, x - 1); dx <= std::min(width - 1, x + 1); ++dx) {
                    uniform &= (flags[dy * width + dx] & 0x21) == 1;
                }
            }
            if (uniform)
                result[y * width + x] |= 2;
        }
    }
    segmentationMarkMoreConfidence(width, height, result.data());
    segmentationMarkExtraConfidence(width, height, result.data());
    return result;
}

bool hasAlternatingStripes(int width, const std::vector<std::uint8_t> &flags) {
    for (int count = 11; count < 18; ++count) {
        int horizontalScore = 0, horizontalPositive = 0, horizontalNegative = 0;
        int verticalScore = 0, verticalPositive = 0, verticalNegative = 0;
        for (int outer = 0; outer < count; ++outer) {
            int horizontal = 0, vertical = 0;
            int outerPosition =
                static_cast<int>((static_cast<double>(outer) + 0.5) * width / count);
            int sign = outer % 2 ? 1 : -1;
            for (int inner = 0; inner < count; ++inner) {
                int innerPosition =
                    static_cast<int>((static_cast<double>(inner) + 0.5) * width / count);
                horizontal += (flags[outerPosition * width + innerPosition] & 1) ? sign : -sign;
                vertical += (flags[innerPosition * width + outerPosition] & 1) ? sign : -sign;
            }
            horizontalScore += horizontal;
            horizontalPositive += horizontal == count;
            horizontalNegative += horizontal == -count;
            verticalScore += vertical;
            verticalPositive += vertical == count;
            verticalNegative += vertical == -count;
        }
        int half = count / 2, areaHalf = count * count / 2;
        if ((horizontalScore >= areaHalf && horizontalPositive >= half &&
             horizontalNegative == 0) ||
            (horizontalScore <= -areaHalf && horizontalNegative >= half &&
             horizontalPositive == 0) ||
            (verticalScore >= areaHalf && verticalPositive >= half && verticalNegative == 0) ||
            (verticalScore <= -areaHalf && horizontalNegative >= half && verticalPositive == 0)) {
            return true;
        }
    }
    return false;
}

struct RepresentativeColors {
    std::vector<Color> foreground;
    std::vector<Color> background;
};

RepresentativeColors representativeColors(int width, int height, const std::uint8_t *samples,
                                          const std::vector<std::uint8_t> &flags) {
    RepresentativeColors result;
    result.foreground.reserve(1100);
    result.background.reserve(1100);
    unsigned int seed = 10;
    for (int iteration = 0; iteration < 8000; ++iteration) {
        int x = static_cast<int>((static_cast<float>(width) * static_cast<float>(rand_r(&seed))) *
                                 0x1p-31f);
        int y = static_cast<int>((static_cast<float>(height) * static_cast<float>(rand_r(&seed))) *
                                 0x1p-31f);
        const int index = y * width + x;
        if ((flags[index] & 0x12) == 0x12) {
            if (flags[index] & 1)
                result.foreground.push_back(pixelColor(samples, index));
            else
                result.background.push_back(pixelColor(samples, index));
        }
        if (result.foreground.size() >= 1100 && result.background.size() >= 1100)
            break;
    }
    // Native background samples occupy the temporary allocation in reverse order.
    std::reverse(result.background.begin(), result.background.end());
    return result;
}

float colorVariance(const std::vector<Color> &samples, const Color &mean) {
    auto covariance = segmentationCovariance(samples.data(), samples.size(), mean);
    return (covariance[0][0] + covariance[1][1]) + covariance[2][2];
}

float dotRGB(const Color &a, const Color &b) {
    return (a[0] * b[0] + a[1] * b[1]) + a[2] * b[2];
}

float projectionOntoBackground(const Color &color, const Color &background) {
    return std::fmin(std::fmax(dotRGB(color, background) / dotRGB(background, background), 0.0f),
                     1.0f);
}

Color multiplyColor(const Color &color, float factor) {
    return {color[0] * factor, color[1] * factor, color[2] * factor, color[3] * factor};
}

struct BackgroundRayCoverage {
    int near = 0;
    int gradient = 0;
    float minimumProjection = 1.0f;
};

BackgroundRayCoverage markBackgroundRay(int width, int height, const std::uint8_t *samples,
                                        std::vector<std::uint8_t> &flags, const Color &background) {
    BackgroundRayCoverage result;
    const int total = width * height;
    for (int index = 0; index < total; ++index) {
        if (!(flags[index] & 1))
            continue;
        Color color = pixelColor(samples, index);
        float fraction = projectionOntoBackground(color, background);
        Color projected = multiplyColor(background, fraction);
        if (static_cast<double>(fraction) >= 0.77 &&
            static_cast<double>(colorDistance(color, projected)) < 3.0 / 255.0)
            flags[index] |= 0x20;
    }
    for (int y = 1; y < height - 1; ++y) {
        for (int x = 1; x < width - 1; ++x) {
            int index = y * width + x;
            if (!(flags[index] & 0x20))
                continue;
            if ((flags[index - 1] & 0x21) == 1 || (flags[index + 1] & 0x21) == 1 ||
                (flags[index - width] & 0x21) == 1 || (flags[index + width] & 0x21) == 1)
                continue;
            Color center = pixelColor(samples, index), left = pixelColor(samples, index - 1);
            Color right = pixelColor(samples, index + 1),
                  above = pixelColor(samples, index - width);
            Color below = pixelColor(samples, index + width);
            float horizontal = std::numeric_limits<float>::max(), vertical = horizontal;
            for (int channel = 0; channel < 3; ++channel) {
                horizontal = std::fmin(horizontal, (center[channel] - left[channel]) *
                                                       (right[channel] - center[channel]));
                vertical = std::fmin(vertical, (center[channel] - above[channel]) *
                                                   (below[channel] - center[channel]));
            }
            if (std::fmax(horizontal, vertical) > 0.0f)
                flags[index] |= 0x40;
        }
    }
    for (std::uint8_t flag : flags) {
        result.near += (flag >> 5) & 1;
        result.gradient += (flag >> 6) & 1;
    }
    if (result.gradient > total / 1000) {
        double gradientFraction =
            static_cast<float>(result.gradient) / static_cast<float>(result.near);
        double nearFraction = static_cast<float>(result.near) / static_cast<float>(total);
        if (gradientFraction > 0.525 || (gradientFraction > 0.32 && nearFraction < 0.038)) {
            for (int index = 0; index < total; ++index) {
                if (flags[index] & 0x20)
                    result.minimumProjection =
                        std::fmin(result.minimumProjection,
                                  projectionOntoBackground(pixelColor(samples, index), background));
            }
        }
    }
    return result;
}

float foregroundSeparationThreshold(const Color &backgroundHSV) {
    if (backgroundHSV[2] < 0.5f)
        return 0.10588235408067703f;
    return backgroundHSV[1] < 0.5f ? 0.09803921729326248f : 0.14509804546833038f;
}

Color grayscaleWeights(const std::vector<Color> &samples) {
    std::vector<RGBSample> rgb;
    rgb.reserve(samples.size());
    for (const Color &color : samples)
        rgb.push_back({color[0], color[1], color[2]});
    auto weights = chooseBiasedGrayscaleWeights(rgb);
    return {weights.red, weights.green, weights.blue, 0.0f};
}

enum class DiscreteForegroundResult { useGradient, accepted, rejected };

DiscreteForegroundResult discreteForeground(int width, int height, const std::uint8_t *samples,
                                            std::vector<std::uint8_t> &flags,
                                            const RepresentativeColors &representatives,
                                            const Color &foreground, const Color &background,
                                            std::uint8_t *tintable, std::uint8_t *dark,
                                            const IconSegmentationOptions &options) {
    const auto &colors = representatives.foreground;
    std::vector<int> labels;
    std::size_t count =
        segmentationDBSCAN(colors.data(), colors.size(), 10, 0.04313725605607033f, labels);
    if (count < 1)
        return DiscreteForegroundResult::useGradient;
    std::vector<Color> means(count);
    std::vector<std::size_t> sizes(count);
    std::size_t noise = 0;
    for (std::size_t index = 0; index < colors.size(); ++index) {
        int label = labels[index];
        if (label < 0) {
            ++noise;
            continue;
        }
        for (int channel = 0; channel < 4; ++channel)
            means[label][channel] += colors[index][channel];
        ++sizes[label];
    }
    for (std::size_t cluster = 0; cluster < count; ++cluster) {
        for (float &value : means[cluster])
            value /= static_cast<float>(sizes[cluster]);
    }
    if (noise >= colors.size() / 10)
        return DiscreteForegroundResult::useGradient;
    float separation = std::numeric_limits<float>::max();
    for (const Color &mean : means)
        separation = std::min(separation, colorDistance(mean, background));
    if (separation < foregroundSeparationThreshold(segmentationRGBToHSV(background)))
        return DiscreteForegroundResult::useGradient;
    std::vector<Color> variances(count);
    for (std::size_t index = 0; index < colors.size(); ++index) {
        int label = labels[index];
        if (label < 0)
            continue;
        for (int channel = 0; channel < 3; ++channel) {
            float delta = colors[index][channel] - means[label][channel];
            variances[label][channel] += delta * delta;
        }
    }
    for (std::size_t cluster = 0; cluster < count; ++cluster) {
        float inverseCount = static_cast<float>(1.0 / static_cast<double>(sizes[cluster]));
        const auto &variance = variances[cluster];
        float trace =
            (variance[0] * inverseCount + variance[1] * inverseCount) + variance[2] * inverseCount;
        if (static_cast<double>(trace) > 0.0004)
            return DiscreteForegroundResult::useGradient;
    }
    Color outputForeground = foreground;
    if (dark) {
        if (count == 1) {
            if (!shouldGenerateDark(foreground, background, options.enhanceDarkColors,
                                    outputForeground))
                return DiscreteForegroundResult::rejected;
        } else {
            const Color black{}, white = {1, 1, 1, 1};
            if (static_cast<double>(colorDistance(background, black)) > 60.0 / 255.0 &&
                static_cast<double>(colorDistance(background, white)) > 60.0 / 255.0)
                return DiscreteForegroundResult::rejected;
            for (const Color &mean : means) {
                if (segmentationContrastRatio(mean, darkBackground) < 3.0f)
                    return DiscreteForegroundResult::rejected;
            }
        }
    }
    if (count >= 2)
        segmentationMarkExtraConfidence(width, height, flags.data());
    bool success = segmentationMaskMultipleForegroundColorsSingleBackground(
        width, height, grayscaleWeights(colors), background, means.data(), count, samples,
        flags.data(), tintable, count == 1 ? &outputForeground : nullptr, dark);
    return success ? DiscreteForegroundResult::accepted : DiscreteForegroundResult::rejected;
}

float curvatureError(const std::uint8_t *samples, int index, int width) {
    Color center = pixelColor(samples, index), left = pixelColor(samples, index - 1);
    Color right = pixelColor(samples, index + 1), above = pixelColor(samples, index - width);
    Color below = pixelColor(samples, index + width);
    float horizontal[3], vertical[3];
    for (int channel = 0; channel < 3; ++channel) {
        float h = std::fma(-2.0f, center[channel], left[channel] + right[channel]);
        float v = std::fma(-2.0f, center[channel], above[channel] + below[channel]);
        horizontal[channel] = h * h;
        vertical[channel] = v * v;
    }
    return (((horizontal[0] + horizontal[1]) + horizontal[2]) +
            ((vertical[0] + vertical[1]) + vertical[2])) *
           0.25f;
}

bool gradientForeground(int width, int height, const std::uint8_t *samples,
                        std::vector<std::uint8_t> &flags,
                        const RepresentativeColors &representatives, const Color &background,
                        float minimumProjection, std::uint8_t *tintable, std::uint8_t *dark) {
    bool dualMask = static_cast<double>(minimumProjection) < 0.92;
    Color endpoint = multiplyColor(background, minimumProjection);
    auto additional = additionalGradientFlags(width, height, dualMask, samples, flags);
    float nearest = std::numeric_limits<float>::max();
    for (int index = 0; index < width * height; ++index) {
        std::uint8_t selected = dualMask ? additional[index] : flags[index];
        if (!(flags[index] & 1) || !(selected & 4))
            continue;
        Color color = pixelColor(samples, index);
        Color target =
            dualMask ? segmentationClampedProject(color, background, endpoint) : background;
        nearest = std::min(nearest, colorDistance(color, target));
    }
    if (nearest < foregroundSeparationThreshold(segmentationRGBToHSV(background)))
        return false;
    int errors = 0;
    for (int y = 1; y < height - 1; ++y) {
        for (int x = 1; x < width - 1; ++x) {
            int index = y * width + x;
            int neighbors[] = {index, index - 1, index + 1, index - width, index + width};
            bool eligible = true;
            for (int neighbor : neighbors)
                eligible &= (flags[neighbor] & 3) == 3 && !(additional[neighbor] & 1);
            if (eligible)
                errors += curvatureError(samples, index, width) > 0.0027450979687273502f;
        }
    }
    if (errors > width * height / 2000)
        return false;
    if (dark) {
        const Color black{}, white = {1, 1, 1, 1};
        if (static_cast<double>(colorDistance(background, black)) > 60.0 / 255.0 &&
            static_cast<double>(colorDistance(background, white)) > 60.0 / 255.0)
            return false;
        int count = 0, good = 0, weak = 0, veryWeak = 0;
        for (int index = 0; index < width * height; ++index) {
            std::uint8_t selected = dualMask ? additional[index] : flags[index];
            if (!(flags[index] & 1) || !(selected & 4) || (selected & 8))
                continue;
            ++count;
            float contrast = segmentationContrastRatio(pixelColor(samples, index), darkBackground);
            good += contrast >= 3.0f;
            weak += static_cast<double>(contrast) < 1.8;
            veryWeak += static_cast<double>(contrast) < 1.2;
        }
        if (static_cast<double>(static_cast<float>(good) / static_cast<float>(count)) < 0.4 ||
            static_cast<double>(static_cast<float>(weak) / static_cast<float>(count)) > 0.08 ||
            static_cast<double>(static_cast<float>(veryWeak) / static_cast<float>(count)) > 0.02)
            return false;
    }
    return segmentationComputeContinuousGradientBackgroundMask(
        width, height, dualMask, samples, flags.data(), additional.data(),
        grayscaleWeights(representatives.foreground), background, endpoint, tintable, dark);
}

bool multipleForegroundSingleBackground(int width, int height, bool strict,
                                        const std::uint8_t *samples,
                                        std::vector<std::uint8_t> &flags,
                                        const RepresentativeColors &representatives,
                                        const Color &foreground, const Color &background,
                                        std::uint8_t *tintable, std::uint8_t *dark,
                                        const IconSegmentationOptions &options) {
    if (!strict)
        return false;
    BackgroundRayCoverage coverage = markBackgroundRay(width, height, samples, flags, background);
    if (static_cast<double>(static_cast<float>(coverage.gradient) /
                            static_cast<float>(width * height)) > 0.14)
        return false;
    if (static_cast<double>(coverage.minimumProjection) >= 0.92) {
        auto result = discreteForeground(width, height, samples, flags, representatives, foreground,
                                         background, tintable, dark, options);
        if (result == DiscreteForegroundResult::accepted)
            return true;
        if (result == DiscreteForegroundResult::rejected)
            return false;
        segmentationMarkMoreConfidence(width, height, flags.data());
        segmentationMarkExtraConfidence(width, height, flags.data());
    }
    return gradientForeground(width, height, samples, flags, representatives, background,
                              coverage.minimumProjection, tintable, dark);
}

bool singleForegroundGradientBackground(int width, int height, const std::uint8_t *samples,
                                        std::vector<std::uint8_t> &flags, const Color &foreground,
                                        const std::vector<Color> &backgroundSamples,
                                        std::uint8_t *tintable, std::uint8_t *dark,
                                        const IconSegmentationOptions &options) {
    segmentationMarkExtraConfidence(width, height, flags.data());
    if (dark) {
        if (!options.recolorSingleForegroundOnGradient)
            return false;
        const int corners[] = {0, width - 1, (height - 1) * width, width * height - 1};
        Color colors[4];
        for (int corner = 0; corner < 4; ++corner) {
            if ((flags[corners[corner]] & 3) != 2)
                return false;
            colors[corner] = pixelColor(samples, corners[corner]);
            if (segmentationContrastRatio(colors[corner], darkBackground) < 3.0f)
                return false;
        }
        int errors = 0;
        for (int y = 0; y < height; ++y) {
            float fy = static_cast<float>(y) / (height - 1);
            for (int x = 0; x < width; ++x) {
                int index = y * width + x;
                if ((flags[index] & 9) != 8)
                    continue;
                float fx = static_cast<float>(x) / (width - 1);
                Color estimate{};
                for (int channel = 0; channel < 3; ++channel) {
                    float top =
                        std::fma(colors[1][channel] - colors[0][channel], fx, colors[0][channel]);
                    float bottom =
                        std::fma(colors[3][channel] - colors[2][channel], fx, colors[2][channel]);
                    estimate[channel] = std::fma(bottom - top, fy, top);
                }
                errors +=
                    colorDistance(pixelColor(samples, index), estimate) > 0.20392157137393951f;
            }
            if (errors > 60)
                return false;
        }
    }
    Color hsv = segmentationRGBToHSV(foreground);
    if (hsv[1] >= 0.5f && hsv[2] >= 0.5f)
        return false;
    float nearest = std::numeric_limits<float>::max();
    for (const Color &background : backgroundSamples)
        nearest = std::min(nearest, colorDistance(foreground, background));
    if (nearest < 0.14509804546833038f)
        return false;
    int errors = 0;
    for (int y = 2; y < height - 2; ++y) {
        for (int x = 2; x < width - 2; ++x) {
            int index = y * width + x;
            int neighbors[] = {index, index - 1, index + 1, index - width, index + width};
            bool background = true;
            for (int neighbor : neighbors)
                background &= (flags[neighbor] & 9) == 8;
            if (!background)
                continue;
            Color center = pixelColor(samples, index);
            Color left = pixelColor(samples, index - 1), right = pixelColor(samples, index + 1);
            Color above = pixelColor(samples, index - width),
                  below = pixelColor(samples, index + width);
            float horizontal[3], vertical[3];
            for (int channel = 0; channel < 3; ++channel) {
                float h = std::fma(-2.0f, center[channel], left[channel] + right[channel]);
                float v = std::fma(-2.0f, center[channel], above[channel] + below[channel]);
                horizontal[channel] = h * h;
                vertical[channel] = v * v;
            }
            float horizontalSum = (horizontal[0] + horizontal[1]) + horizontal[2];
            float verticalSum = (vertical[0] + vertical[1]) + vertical[2];
            errors += (horizontalSum + verticalSum) * 0.25f > 0.0027450979687273502f;
        }
    }
    if (errors > width * height / 2000)
        return false;
    return segmentationMaskSingleForegroundContinuousBackground(width, height, samples, foreground,
                                                                nearest, tintable, dark);
}

bool segmentPass(int width, int height, const std::uint8_t *source, bool strict,
                 std::uint8_t *tintable, std::uint8_t *dark,
                 const IconSegmentationOptions &options) {
    std::vector<std::uint8_t> samples(static_cast<std::size_t>(width) * height * 4);
    if (!segmentationComputeForegroundMask(width, height, source, strict, samples.data()))
        return false;
    auto flags = iconFlags(width, height, samples.data(), strict);
    if (hasAlternatingStripes(width, flags))
        return false;
    auto representatives = representativeColors(width, height, samples.data(), flags);
    if (representatives.foreground.size() < 10 || representatives.background.size() < 10)
        return false;
    Color foreground =
        segmentationMean(representatives.foreground.data(), representatives.foreground.size());
    Color background =
        segmentationMean(representatives.background.data(), representatives.background.size());
    float foregroundVariance = colorVariance(representatives.foreground, foreground);
    float backgroundVariance = colorVariance(representatives.background, background);
    bool foregroundSingle = static_cast<double>(foregroundVariance) <= 0.0004;
    bool backgroundSingle = static_cast<double>(backgroundVariance) <= 0.0004;
    if (foregroundSingle && backgroundSingle) {
        Color output = foreground;
        if (dark && !shouldGenerateDark(foreground, background, options.enhanceDarkColors, output))
            return false;
        return segmentationMaskMultipleForegroundColorsSingleBackground(
            width, height, {}, background, &foreground, 1, samples.data(), flags.data(), tintable,
            &output, dark);
    }
    if (!foregroundSingle && backgroundSingle) {
        return multipleForegroundSingleBackground(width, height, strict, samples.data(), flags,
                                                  representatives, foreground, background, tintable,
                                                  dark, options);
    }
    if (foregroundSingle && !backgroundSingle) {
        return singleForegroundGradientBackground(width, height, samples.data(), flags, foreground,
                                                  representatives.background, tintable, dark,
                                                  options);
    }
    return false;
}

} // namespace

bool segmentIcon(std::size_t width, std::size_t height, const std::uint8_t *source,
                 std::uint8_t *tintable, std::uint8_t *dark,
                 const IconSegmentationOptions &options) {
    if (!source || (!tintable && !dark) || width < 3 || width != height || width > 4096)
        return false;
    int side = static_cast<int>(width);
    return segmentPass(side, side, source, true, tintable, dark, options) ||
           segmentPass(side, side, source, false, tintable, dark, options);
}

} // namespace palette18
