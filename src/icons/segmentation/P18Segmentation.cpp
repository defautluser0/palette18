#include "P18Segmentation.hpp"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <limits>
#if defined(__ARM_NEON)
#include <arm_neon.h>
#endif

namespace palette18 {
namespace {

float dot3(const SegmentationVector &a, const SegmentationVector &b) {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

float refinedReciprocalSquareRoot(float value) {
#if defined(__ARM_NEON)
    float32x2_t estimate = vrsqrte_f32(vdup_n_f32(value));
    estimate = vmul_f32(estimate, vrsqrts_f32(vdup_n_f32(value), vmul_f32(estimate, estimate)));
    estimate = vmul_f32(estimate, vrsqrts_f32(vdup_n_f32(value), vmul_f32(estimate, estimate)));
    return vget_lane_f32(estimate, 0);
#else
    return 1.0f / std::sqrt(value);
#endif
}

float determinant3(const SegmentationMatrix &m) {
    return m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) -
           m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
           m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
}

bool inverse3(const SegmentationMatrix &m, SegmentationMatrix &out) {
    const float det = determinant3(m);
    // Regularized color covariances legitimately have determinants near 1e-18.
    if (!std::isfinite(det) || det == 0.0f) {
        return false;
    }
    const float r = 1.0f / det;
    out = {};
    out[0][0] = (m[1][1] * m[2][2] - m[1][2] * m[2][1]) * r;
    out[0][1] = (m[0][2] * m[2][1] - m[0][1] * m[2][2]) * r;
    out[0][2] = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) * r;
    out[1][0] = (m[1][2] * m[2][0] - m[1][0] * m[2][2]) * r;
    out[1][1] = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) * r;
    out[1][2] = (m[0][2] * m[1][0] - m[0][0] * m[1][2]) * r;
    out[2][0] = (m[1][0] * m[2][1] - m[1][1] * m[2][0]) * r;
    out[2][1] = (m[0][1] * m[2][0] - m[0][0] * m[2][1]) * r;
    out[2][2] = (m[0][0] * m[1][1] - m[0][1] * m[1][0]) * r;
    for (const auto &row : out) {
        for (float component : row) {
            if (!std::isfinite(component)) {
                out = {};
                return false;
            }
        }
    }
    return true;
}

std::uint8_t nativeByteFromFloat(float value) {
    if (!std::isfinite(value))
        return 0;
    return static_cast<std::uint8_t>(static_cast<std::int32_t>(value));
}

float squaredDistance(const SegmentationVector &a, const SegmentationVector &b) {
    const float dr = a[0] - b[0];
    const float dg = a[1] - b[1];
    const float db = a[2] - b[2];
    return dr * dr + dg * dg + db * db;
}

std::vector<std::size_t> neighbors(const SegmentationVector *samples, std::size_t count,
                                   std::size_t index, float epsilonSquared) {
    std::vector<std::size_t> result;
    result.reserve(count);
    for (std::size_t candidate = 0; candidate < count; ++candidate) {
        if (squaredDistance(samples[index], samples[candidate]) <= epsilonSquared) {
            result.push_back(candidate);
        }
    }
    return result;
}

} // namespace

SegmentationVector segmentationMean(const SegmentationVector *values, std::size_t count) {
    SegmentationVector result{};
    if (values == nullptr || count == 0)
        return result;
    for (std::size_t i = 0; i < count; ++i) {
        for (std::size_t channel = 0; channel < 4; ++channel)
            result[channel] += values[i][channel];
    }
    const float reciprocal = 1.0f / static_cast<float>(count);
    for (float &component : result)
        component *= reciprocal;
    return result;
}

bool segmentationComputeForegroundMask(std::size_t width, std::size_t height,
                                       const std::uint8_t *sourceRGBA, bool strict,
                                       std::uint8_t *rgbaMaskOutput) {
    if (width < 4 || height < 4 || sourceRGBA == nullptr || rgbaMaskOutput == nullptr ||
        width > std::numeric_limits<std::size_t>::max() / height ||
        width * height > std::numeric_limits<std::size_t>::max() / 4 ||
        width > static_cast<std::size_t>(std::numeric_limits<std::int32_t>::max()) ||
        height > static_cast<std::size_t>(std::numeric_limits<std::int32_t>::max())) {
        return false;
    }

    const std::size_t pixelCount = width * height;
    std::memcpy(rgbaMaskOutput, sourceRGBA, pixelCount * 4);
    constexpr float inverseByte = 1.0f / 255.0f;
    const auto colorAt = [sourceRGBA, width](std::size_t x, std::size_t y) {
        const std::size_t offset = (y * width + x) * 4;
        return SegmentationVector{sourceRGBA[offset] * inverseByte,
                                  sourceRGBA[offset + 1] * inverseByte,
                                  sourceRGBA[offset + 2] * inverseByte, 0.0f};
    };
    const auto rgbDistance = [](const SegmentationVector &first, const SegmentationVector &second) {
        const float blue = first[2] - second[2];
        const float red = first[0] - second[0];
        const float green = first[1] - second[1];
        return std::sqrt(blue * blue + red * red + green * green);
    };
    const auto samplePoint = [&colorAt](std::size_t x, std::size_t y) { return colorAt(x, y); };
    const auto truncatedThird = [](std::size_t value) { return value / 3; };
    const auto roundedHalf = [](std::size_t value) { return value / 2; };
    const auto twoThirds = [](std::size_t value) { return (value * 2) / 3; };
    const std::size_t widthThird = truncatedThird(width);
    const std::size_t widthHalf = roundedHalf(width);
    const std::size_t widthTwoThirds = twoThirds(width);
    const std::size_t heightThird = truncatedThird(height);
    const std::size_t heightHalf = roundedHalf(height);
    const std::size_t heightTwoThirds = twoThirds(height);

    const std::array<SegmentationVector, 12> perimeterSamples{
        samplePoint(widthThird, 1),
        samplePoint(widthHalf, 1),
        samplePoint(widthTwoThirds, 1),
        samplePoint(1, heightThird),
        samplePoint(1, heightHalf),
        samplePoint(1, heightTwoThirds),
        samplePoint(width - 2, heightThird),
        samplePoint(width - 2, heightHalf),
        samplePoint(width - 2, heightTwoThirds),
        samplePoint(widthThird, height - 2),
        samplePoint(widthHalf, height - 2),
        samplePoint(widthTwoThirds, height - 2)};
    const std::size_t widthEighthPoint = static_cast<std::size_t>(static_cast<double>(width) / 8.5);
    const std::size_t heightEighthPoint =
        static_cast<std::size_t>(static_cast<double>(height) / 8.5);
    const std::array<std::pair<std::size_t, std::size_t>, 20> interiorCoordinates{
        {{widthThird, height / 12},
         {widthTwoThirds, height / 12},
         {widthTwoThirds, height / 10},
         {widthThird, height / 10},
         {width / 12, heightThird},
         {width / 12, heightTwoThirds},
         {width / 10, heightThird},
         {width / 10, heightTwoThirds},
         {width - 1 - width / 12, heightThird},
         {width - 1 - width / 12, heightTwoThirds},
         {width - 1 - width / 10, heightThird},
         {width - 1 - width / 10, heightTwoThirds},
         {widthThird, height - 1 - height / 12},
         {widthTwoThirds, height - 1 - height / 12},
         {widthThird, height - 1 - height / 10},
         {widthTwoThirds, height - 1 - height / 10},
         {widthEighthPoint, heightEighthPoint},
         {width - 1 - widthEighthPoint, heightEighthPoint},
         {widthEighthPoint, height - 1 - heightEighthPoint},
         {width - 1 - widthEighthPoint, height - 1 - heightEighthPoint}}};
    std::array<SegmentationVector, 20> interiorSamples{};
    for (std::size_t i = 0; i < interiorCoordinates.size(); ++i) {
        interiorSamples[i] =
            samplePoint(interiorCoordinates[i].first, interiorCoordinates[i].second);
    }

    const auto mean = [](const auto &samples) {
        SegmentationVector result{};
        for (const auto &sample : samples) {
            for (std::size_t channel = 0; channel < 3; ++channel)
                result[channel] += sample[channel];
        }
        const float reciprocal = 1.0f / static_cast<float>(samples.size());
        for (std::size_t channel = 0; channel < 3; ++channel)
            result[channel] *= reciprocal;
        return result;
    };
    const auto squaredDeviationSum = [&rgbDistance](const auto &samples,
                                                    const SegmentationVector &center) {
        float sum = 0.0f;
        for (const auto &sample : samples) {
            const float distance = rgbDistance(sample, center);
            sum += distance * distance;
        }
        return sum;
    };
    const SegmentationVector perimeterMean = mean(perimeterSamples);
    const SegmentationVector interiorMean = mean(interiorSamples);
    const float perimeterVariance = squaredDeviationSum(perimeterSamples, perimeterMean);
    const float interiorVariance = squaredDeviationSum(interiorSamples, interiorMean);

    std::size_t scanInsetX = 0;
    std::size_t seedY = 2;
    if (rgbDistance(interiorMean, perimeterMean) > 0.19607843f &&
        perimeterVariance / 12.0f <= 0.003921569f && interiorVariance / 20.0f > 0.003921569f) {
        scanInsetX = widthTwoThirds;
        seedY = heightTwoThirds;
    }
    const std::size_t seedX = scanInsetX == 0 ? 2 : scanInsetX;
    const SegmentationVector seed = colorAt(seedX, seedY);
    const std::size_t seedPixelOffset = (seedY * width + seedX) * 4;

    constexpr std::size_t borderSamplingWidth = 2;
    bool foundExactBorderPixel = false;
    auto compare = [&](std::size_t x, std::size_t y) {
        if (x >= width || y >= height)
            return;
        const std::size_t pixelOffset = (y * width + x) * 4;
        if (sourceRGBA[pixelOffset] == sourceRGBA[seedPixelOffset] &&
            sourceRGBA[pixelOffset + 1] == sourceRGBA[seedPixelOffset + 1] &&
            sourceRGBA[pixelOffset + 2] == sourceRGBA[seedPixelOffset + 2]) {
            foundExactBorderPixel = true;
        }
    };
    const std::size_t left = std::min(scanInsetX, width - 1);
    const std::size_t right = width - 1 - left;
    const std::size_t top = std::min(seedY, height - 1);
    const std::size_t bottom = height - 1 - top;
    const std::size_t verticalTop = std::min(scanInsetX, height - 1);
    const std::size_t verticalBottom = height - 1 - verticalTop;
    const std::size_t sideInset = std::min(seedY, width - 1);
    for (std::size_t x = left; x <= right && !foundExactBorderPixel; ++x) {
        for (std::size_t offset = 0; offset < borderSamplingWidth && top + offset <= bottom;
             ++offset) {
            compare(x, top + offset);
            compare(x, bottom - offset);
        }
    }
    for (std::size_t y = verticalTop; y <= verticalBottom && !foundExactBorderPixel; ++y) {
        for (std::size_t offset = 0;
             offset < borderSamplingWidth && sideInset + offset <= width - 1 - sideInset;
             ++offset) {
            compare(sideInset + offset, y);
            compare(width - 1 - sideInset - offset, y);
        }
    }

    if (foundExactBorderPixel) {
        constexpr std::size_t maximumSamples = 1400;
        constexpr std::size_t clusterCount = 10;
        constexpr std::size_t maximumIterations = 50;
        constexpr float clusterDistanceThreshold = 1.0f;
        const float borderNoiseScale = strict ? 0.015686275f : 0.1764706f;
        const float inverseRandomRange = 4.656613e-10f;
        unsigned int randomSeed = 10;
        std::vector<SegmentationVector> samples;
        samples.reserve(maximumSamples);
        const auto randomUnit = [&randomSeed, inverseRandomRange]() {
            return static_cast<float>(::rand_r(&randomSeed)) * inverseRandomRange;
        };
        const auto tryBorderSample = [&](std::size_t x, std::size_t y) {
            const SegmentationVector color = colorAt(x, y);
            const float sampleLuma = segmentationLuma(color);
            if (randomUnit() > sampleLuma * -0.47619045f + 1.0f)
                return;

            const std::size_t minimumX = x == 0 ? 0 : x - 1;
            const std::size_t maximumX = std::min(x + 1, width - 1);
            const std::size_t minimumY = y == 0 ? 0 : y - 1;
            const std::size_t maximumY = std::min(y + 1, height - 1);
            std::size_t similarNeighborCount = 0;
            for (std::size_t neighborY = minimumY; neighborY <= maximumY; ++neighborY) {
                for (std::size_t neighborX = minimumX; neighborX <= maximumX; ++neighborX) {
                    if (rgbDistance(colorAt(neighborX, neighborY), color) <= 0.043137256f) {
                        ++similarNeighborCount;
                    }
                }
            }
            if (similarNeighborCount <= 5 || samples.size() >= maximumSamples)
                return;

            SegmentationVector noisySample = color;
            for (std::size_t channel = 0; channel < 3; ++channel) {
                noisySample[channel] +=
                    segmentationSampleNormalDistribution(randomSeed) * borderNoiseScale;
            }
            noisySample[3] = 0.0f;
            samples.push_back(noisySample);
        };

        const std::size_t attemptCount = (maximumSamples + 3) / 4;
        const float horizontalSpan = static_cast<float>(width - scanInsetX - scanInsetX);
        for (std::size_t attempt = 0; attempt < attemptCount; ++attempt) {
            const std::size_t x = static_cast<std::size_t>(static_cast<float>(scanInsetX) +
                                                           horizontalSpan * randomUnit());
            const std::size_t y = static_cast<std::size_t>(
                static_cast<float>(seedY) + static_cast<float>(borderSamplingWidth) * randomUnit());
            tryBorderSample(std::min(x, width - 1), std::min(y, height - 1));
        }

        const float rightStart = static_cast<float>(width - seedY - borderSamplingWidth);
        const float rightSpan = static_cast<float>(borderSamplingWidth);
        const float verticalSpan = static_cast<float>(height - scanInsetX - scanInsetX);
        for (std::size_t attempt = 0; attempt < attemptCount; ++attempt) {
            const std::size_t x = static_cast<std::size_t>(rightStart + rightSpan * randomUnit());
            const std::size_t y = static_cast<std::size_t>(static_cast<float>(scanInsetX) +
                                                           verticalSpan * randomUnit());
            tryBorderSample(std::min(x, width - 1), std::min(y, height - 1));
        }

        const float bottomStart = static_cast<float>(height - seedY - borderSamplingWidth);
        const float bottomSpan = static_cast<float>(borderSamplingWidth);
        for (std::size_t attempt = 0; attempt < attemptCount; ++attempt) {
            const std::size_t x = static_cast<std::size_t>(static_cast<float>(scanInsetX) +
                                                           horizontalSpan * randomUnit());
            const std::size_t y = static_cast<std::size_t>(bottomStart + bottomSpan * randomUnit());
            tryBorderSample(std::min(x, width - 1), std::min(y, height - 1));
        }

        const float leftStart = static_cast<float>(seedY);
        const float leftSpan = static_cast<float>(borderSamplingWidth);
        for (std::size_t attempt = 0; attempt < attemptCount; ++attempt) {
            const std::size_t x = static_cast<std::size_t>(leftStart + leftSpan * randomUnit());
            const std::size_t y = static_cast<std::size_t>(static_cast<float>(scanInsetX) +
                                                           verticalSpan * randomUnit());
            tryBorderSample(std::min(x, width - 1), std::min(y, height - 1));
        }

        SegmentationGaussianMixture mixture;
        if (samples.empty() ||
            !segmentationFitGaussianMixture(samples.data(), samples.size(), clusterCount,
                                            maximumIterations, mixture)) {
            return false;
        }

        std::size_t seedComponent = 0;
        for (std::size_t component = 1; component < mixture.components.size(); ++component) {
            if (mixture.components[component].weight < mixture.components[seedComponent].weight) {
                seedComponent = component;
            }
        }

        std::vector<std::uint8_t> selected(mixture.components.size(), 0);
        std::vector<std::size_t> pending;
        const SegmentationVector black{};
        const SegmentationVector white{1.0f, 1.0f, 1.0f, 0.0f};
        const SegmentationVector &seedMean = mixture.components[seedComponent].mean;
        const float whiteDistance = rgbDistance(seedMean, white) * 0.19f;
        const float blackDistance = rgbDistance(seedMean, black) * 0.19f;
        for (std::size_t component = 0; component < mixture.components.size(); ++component) {
            const SegmentationVector &mean = mixture.components[component].mean;
            const SegmentationVector projectionToWhite =
                segmentationClampedProject(mean, seedMean, white);
            const SegmentationVector projectionToBlack =
                segmentationClampedProject(mean, seedMean, black);
            const float whiteRayDistance = rgbDistance(mean, projectionToWhite);
            const float blackRayDistance = rgbDistance(mean, projectionToBlack);
            const float distanceFromSeedToWhiteProjection =
                rgbDistance(seedMean, projectionToWhite);
            const float distanceFromSeedToBlackProjection =
                rgbDistance(seedMean, projectionToBlack);
            const bool continueToBlackTest = !(whiteRayDistance < 0.019607844f) ||
                                             std::isnan(whiteDistance) ||
                                             std::isnan(distanceFromSeedToWhiteProjection) ||
                                             whiteDistance <= distanceFromSeedToWhiteProjection;
            const bool selectedByWhiteBranch = !continueToBlackTest;
            const bool selectedByBlackBranch = continueToBlackTest &&
                                               blackRayDistance < 0.019607844f &&
                                               blackDistance > distanceFromSeedToBlackProjection;
            if (selectedByWhiteBranch || selectedByBlackBranch) {
                selected[component] = 1;
                pending.push_back(component);
            }
        }

        while (!pending.empty()) {
            const std::size_t current = pending.back();
            pending.pop_back();
            for (std::size_t candidate = 0; candidate < mixture.components.size(); ++candidate) {
                if (selected[candidate] != 0)
                    continue;
                if (segmentationBhattacharyyaDistance(
                        mixture.components[current].mean, mixture.components[current].covariance,
                        mixture.components[candidate].mean,
                        mixture.components[candidate].covariance) <= clusterDistanceThreshold) {
                    selected[candidate] = 1;
                    pending.push_back(candidate);
                }
            }
        }

        for (std::size_t index = 0; index < pixelCount; ++index) {
            const SegmentationVector pixel = colorAt(index % width, index / width);
            float coverage = 1.0f;
            for (std::size_t component = 0; component < mixture.components.size(); ++component) {
                if (selected[component] == 0)
                    continue;
                const float distance = segmentationSquaredMahalanobisDistance(
                    pixel, mixture.components[component].mean,
                    mixture.components[component].inverseCovariance);
                coverage *= segmentationChiSquaredCDF3(distance);
            }
            rgbaMaskOutput[index * 4 + 3] = nativeByteFromFloat(coverage * 255.0f);
        }

        const std::uint8_t alphaThreshold = strict ? 2u : 150u;
        std::size_t foregroundBorderCount = 0;
        std::size_t backgroundBorderCount = 0;
        auto countBorder = [&](std::size_t index) {
            if (rgbaMaskOutput[index * 4 + 3] > alphaThreshold)
                ++foregroundBorderCount;
            else
                ++backgroundBorderCount;
        };
        const std::size_t frameInsetY = std::min(seedY, height - 1);
        const std::size_t frameInsetX = std::min(seedY, width - 1);
        const std::size_t borderRows = std::min(borderSamplingWidth, height - frameInsetY);
        const std::size_t borderColumns = std::min(borderSamplingWidth, width - frameInsetX);
        const std::size_t bottom = height - frameInsetY - borderRows;
        const std::size_t right = width - frameInsetX - borderColumns;
        for (std::size_t y = frameInsetY; y < frameInsetY + borderRows; ++y) {
            for (std::size_t x = 0; x < width; ++x)
                countBorder(y * width + x);
        }
        for (std::size_t y = 0; y < height; ++y) {
            for (std::size_t x = right; x < right + borderColumns; ++x) {
                countBorder(y * width + x);
            }
        }
        for (std::size_t y = bottom; y < bottom + borderRows; ++y) {
            for (std::size_t x = 0; x < width; ++x)
                countBorder(y * width + x);
        }
        for (std::size_t y = 0; y < height; ++y) {
            for (std::size_t x = frameInsetX; x < frameInsetX + borderColumns; ++x) {
                countBorder(y * width + x);
            }
        }
        return foregroundBorderCount <= backgroundBorderCount;
    }

    const float averageSeed = (seed[0] + seed[1] + seed[2]) / 3.0f;
    const float distanceThreshold =
        strict ? averageSeed * -1.0999999f + 7.41f : averageSeed * -36.999992f + 139.523f;
    for (std::size_t index = 0; index < pixelCount; ++index) {
        const float red = static_cast<float>(sourceRGBA[index * 4]) - seed[0] * 255.0f;
        const float green = static_cast<float>(sourceRGBA[index * 4 + 1]) - seed[1] * 255.0f;
        const float blue = static_cast<float>(sourceRGBA[index * 4 + 2]) - seed[2] * 255.0f;
        const float distance = std::sqrt(blue * blue + red * red + green * green);
        rgbaMaskOutput[index * 4 + 3] = distance > distanceThreshold ? 0xffu : 0u;
    }
    return true;
}

SegmentationMatrix segmentationCovariance(const SegmentationVector *values, std::size_t count,
                                          const SegmentationVector &mean) {
    SegmentationMatrix result{};
    if (values == nullptr || count == 0)
        return result;
    for (std::size_t i = 0; i < count; ++i) {
        SegmentationVector delta{};
        for (std::size_t c = 0; c < 4; ++c)
            delta[c] = values[i][c] - mean[c];
        for (std::size_t row = 0; row < 3; ++row) {
            for (std::size_t column = 0; column < 4; ++column) {
                result[row][column] += delta[row] * delta[column];
            }
        }
    }
    const float reciprocal = 1.0f / static_cast<float>(count);
    for (std::size_t row = 0; row < 3; ++row) {
        for (std::size_t column = 0; column < 4; ++column)
            result[row][column] *= reciprocal;
    }
    return result;
}

SegmentationVector segmentationClampedProject(const SegmentationVector &value,
                                              const SegmentationVector &start,
                                              const SegmentationVector &end) {
    SegmentationVector direction{};
    SegmentationVector relative{};
    for (std::size_t channel = 0; channel < 3; ++channel) {
        direction[channel] = end[channel] - start[channel];
        relative[channel] = value[channel] - start[channel];
    }
    float projection = dot3(relative, direction) / dot3(direction, direction);
    if (projection <= 0.0f)
        projection = 0.0f;
    if (std::isnan(projection))
        projection = 1.0f;
    else
        projection = std::min(projection, 1.0f);

    SegmentationVector result{};
    for (std::size_t channel = 0; channel < 4; ++channel) {
        result[channel] = start[channel] + projection * (end[channel] - start[channel]);
    }
    return result;
}

float segmentationSquaredMahalanobisDistance(const SegmentationVector &value,
                                             const SegmentationVector &mean,
                                             const SegmentationMatrix &inverseCovariance) {
    SegmentationVector delta{};
    for (std::size_t channel = 0; channel < 3; ++channel)
        delta[channel] = value[channel] - mean[channel];
    SegmentationVector projected{};
    for (std::size_t row = 0; row < 3; ++row) {
        for (std::size_t column = 0; column < 3; ++column) {
            projected[row] += inverseCovariance[row][column] * delta[column];
        }
    }
    return dot3(delta, projected);
}

float segmentationBhattacharyyaDistance(const SegmentationVector &meanA,
                                        const SegmentationMatrix &covarianceA,
                                        const SegmentationVector &meanB,
                                        const SegmentationMatrix &covarianceB) {
    SegmentationMatrix average{};
    for (std::size_t row = 0; row < 3; ++row) {
        for (std::size_t column = 0; column < 3; ++column) {
            average[row][column] = 0.5f * (covarianceA[row][column] + covarianceB[row][column]);
        }
    }
    SegmentationMatrix inverse{};
    const float detA = determinant3(covarianceA);
    const float detB = determinant3(covarianceB);
    const float detAverage = determinant3(average);
    if (!inverse3(average, inverse) || detA <= 0.0f || detB <= 0.0f || detAverage <= 0.0f) {
        return std::numeric_limits<float>::infinity();
    }
    SegmentationVector delta{};
    for (std::size_t channel = 0; channel < 3; ++channel)
        delta[channel] = meanA[channel] - meanB[channel];
    const float quadratic = segmentationSquaredMahalanobisDistance(delta, {}, inverse);
    return 0.125f * quadratic + 0.5f * std::log(detAverage / std::sqrt(detA * detB));
}

float segmentationContrastRatio(const SegmentationVector &foreground,
                                const SegmentationVector &background) {
    const float luminanceA = segmentationLuma(foreground);
    const float luminanceB = segmentationLuma(background);
    const float lighter = std::max(luminanceA, luminanceB);
    const float darker = std::min(luminanceA, luminanceB);
    return (lighter + 0.05f) / (darker + 0.05f);
}

SegmentationVector segmentationRGBToHSV(const SegmentationVector &rgb) {
    // Match the branchless RGB2HSV SIMD path: tie handling is part of the
    // conversion, and the small denominators keep near-black colors finite.
    const SegmentationVector pBase{rgb[2], rgb[1], -1.0f, 0.6666667f};
    const SegmentationVector pTarget{rgb[1], rgb[2], 0.0f, -0.33333334f};
    const float pSelect = rgb[2] <= rgb[1] ? 1.0f : 0.0f;
    SegmentationVector p{};
    for (std::size_t channel = 0; channel < 4; ++channel) {
        p[channel] = std::fma(pTarget[channel] - pBase[channel], pSelect, pBase[channel]);
    }

    const SegmentationVector qBase{p[0], p[1], p[3], rgb[0]};
    const SegmentationVector qTarget{rgb[0], p[1], p[2], p[0]};
    const float qSelect = p[0] <= rgb[0] ? 1.0f : 0.0f;
    SegmentationVector q{};
    for (std::size_t channel = 0; channel < 4; ++channel) {
        q[channel] = std::fma(qTarget[channel] - qBase[channel], qSelect, qBase[channel]);
    }

    const float maximum = q[0];
    const float delta = maximum - std::min(q[3], q[1]);
    constexpr double nativeHueDenominatorBias = 0.007800937622957499;
    constexpr float nativeSaturationDenominatorBias = 0.0001f;
    const double hueNumerator = static_cast<double>(q[3] - q[1]);
    const double hueDenominator =
        std::fma(static_cast<double>(delta), 6.0, nativeHueDenominatorBias);
    const float hue =
        static_cast<float>(std::abs(static_cast<double>(q[2]) + hueNumerator / hueDenominator));
    const float saturation = delta / (maximum + nativeSaturationDenominatorBias);
    return {hue, saturation, maximum, rgb[3]};
}

float segmentationLuma(const SegmentationVector &rgb) {
    auto linearize = [](float channel) {
        if (channel <= 0.04045f)
            return channel / 12.92f;
        return std::pow((channel + 0.055f) / 1.055f, 2.4f);
    };
    return 0.2126f * linearize(rgb[0]) + 0.7152f * linearize(rgb[1]) + 0.0722f * linearize(rgb[2]);
}

float segmentationChiSquaredCDF3(float value) {
    static constexpr std::uint32_t tableBits[4000] = {
#include "P18ChiSquaredCDF3.inc"
    };
    if (!std::isfinite(value) || value <= 0.0f)
        return 0.0f;
    const float scaledIndex = value * 200.0f;
    if (scaledIndex >= 4000.0f)
        return 1.0f;
    const auto index = static_cast<std::size_t>(scaledIndex);
    float result = 0.0f;
    const std::uint32_t bits = tableBits[index];
    std::memcpy(&result, &bits, sizeof(result));
    return result;
}

float segmentationSampleNormalDistribution(unsigned int &randomSeed) {
    float x;
    float y;
    float radiusSquared;
    do {
        const auto first = static_cast<float>(::rand_r(&randomSeed));
        x = (first + first) / 2.1474836e9f - 1.0f;
        const auto second = static_cast<float>(::rand_r(&randomSeed));
        y = (second + second) / 2.1474836e9f - 1.0f;
        radiusSquared = x * x + y * y;
    } while (radiusSquared == 0.0f || radiusSquared >= 1.0f);

    return std::sqrt((-2.0f * std::log(radiusSquared)) / radiusSquared) * x;
}

bool segmentationMaskSingleForegroundContinuousBackground(std::size_t width, std::size_t height,
                                                          const std::uint8_t *rgba,
                                                          const SegmentationVector &foregroundColor,
                                                          float distanceScale,
                                                          std::uint8_t *maskOutput,
                                                          std::uint8_t *rgbaOutput) {
    if (width != 0 && height != 0 &&
        (rgba == nullptr || width > std::numeric_limits<std::size_t>::max() / height ||
         width * height > std::numeric_limits<std::size_t>::max() / 4)) {
        return false;
    }
    if (width == 0 || height == 0)
        return true;

    const std::size_t pixelCount = width * height;
    const auto sourceColor = [rgba](std::size_t index, std::size_t channel) {
        return static_cast<float>(rgba[index * 4 + channel]) / 255.0f;
    };
    const std::size_t topRightIndex = width - 1;
    const std::size_t bottomLeftIndex = (height - 1) * width;
    const std::size_t bottomRightIndex = pixelCount - 1;
    SegmentationVector topLeft{};
    SegmentationVector topRight{};
    SegmentationVector bottomLeft{};
    SegmentationVector bottomRight{};
    for (std::size_t channel = 0; channel < 3; ++channel) {
        topLeft[channel] = sourceColor(0, channel);
        topRight[channel] = sourceColor(topRightIndex, channel);
        bottomLeft[channel] = sourceColor(bottomLeftIndex, channel);
        bottomRight[channel] = sourceColor(bottomRightIndex, channel);
    }

    for (std::size_t y = 0; y < height; ++y) {
        const float verticalPosition = static_cast<float>(y) / static_cast<float>(height - 1);
        for (std::size_t x = 0; x < width; ++x) {
            const std::size_t index = y * width + x;
            const float red = sourceColor(index, 0) - foregroundColor[0];
            const float green = sourceColor(index, 1) - foregroundColor[1];
            const float blue = sourceColor(index, 2) - foregroundColor[2];
            float mask = std::sqrt(blue * blue + red * red + green * green) / distanceScale;
            if (mask <= 0.0f)
                mask = 0.0f;
            if (std::isnan(mask))
                mask = 1.0f;
            else
                mask = std::min(mask, 1.0f);
            mask = 1.0f - mask;

            if (maskOutput != nullptr) {
                maskOutput[index] = nativeByteFromFloat(mask * 255.0f);
            }
            if (rgbaOutput != nullptr) {
                const float horizontalPosition =
                    static_cast<float>(x) / static_cast<float>(width - 1);
                const float gradientRedTop =
                    topLeft[0] + (topRight[0] - topLeft[0]) * horizontalPosition;
                const float gradientGreenTop =
                    topLeft[1] + (topRight[1] - topLeft[1]) * horizontalPosition;
                const float gradientBlueTop =
                    topLeft[2] + (topRight[2] - topLeft[2]) * horizontalPosition;
                const float gradientRedBottom =
                    bottomLeft[0] + (bottomRight[0] - bottomLeft[0]) * horizontalPosition;
                const float gradientGreenBottom =
                    bottomLeft[1] + (bottomRight[1] - bottomLeft[1]) * horizontalPosition;
                const float gradientBlueBottom =
                    bottomLeft[2] + (bottomRight[2] - bottomLeft[2]) * horizontalPosition;
                const float gradientRed =
                    gradientRedTop + (gradientRedBottom - gradientRedTop) * verticalPosition;
                const float gradientGreen =
                    gradientGreenTop + (gradientGreenBottom - gradientGreenTop) * verticalPosition;
                const float gradientBlue =
                    gradientBlueTop + (gradientBlueBottom - gradientBlueTop) * verticalPosition;
                rgbaOutput[index * 4] = nativeByteFromFloat(gradientRed * 255.0f * mask);
                rgbaOutput[index * 4 + 1] = nativeByteFromFloat(gradientGreen * 255.0f * mask);
                rgbaOutput[index * 4 + 2] = nativeByteFromFloat(gradientBlue * 255.0f * mask);
                rgbaOutput[index * 4 + 3] = nativeByteFromFloat(mask * 255.0f);
            }
        }
    }
    return true;
}

bool segmentationMaskMultipleForegroundColorsSingleBackground(
    std::size_t width, std::size_t height, const SegmentationVector &lumaWeights,
    const SegmentationVector &backgroundColor, const SegmentationVector *foregroundColors,
    std::size_t foregroundColorCount, const std::uint8_t *rgba, std::uint8_t *flags,
    std::uint8_t *maskOutput, const SegmentationVector *singleColorOverride,
    std::uint8_t *rgbaOutput) {
    if (width == 0 || height == 0)
        return true;
    if (rgba == nullptr || flags == nullptr || foregroundColors == nullptr ||
        foregroundColorCount == 0 || width > std::numeric_limits<std::size_t>::max() / height ||
        width * height > std::numeric_limits<std::size_t>::max() / 4) {
        return false;
    }

    const std::size_t pixelCount = width * height;
    constexpr float inverseByte = 1.0f / 255.0f;
    constexpr float maximumFloat = std::numeric_limits<float>::max();
    const auto distanceRGB = [](const SegmentationVector &a, const SegmentationVector &b) {
        const float red = a[0] - b[0];
        const float green = a[1] - b[1];
        const float blue = a[2] - b[2];
        return std::sqrt(blue * blue + red * red + green * green);
    };
    const auto squaredLengthRGB = [](const SegmentationVector &color) {
        return color[2] * color[2] + color[0] * color[0] + color[1] * color[1];
    };
    const auto pixelAt = [rgba](std::size_t index) {
        return SegmentationVector{rgba[index * 4] * inverseByte, rgba[index * 4 + 1] * inverseByte,
                                  rgba[index * 4 + 2] * inverseByte,
                                  rgba[index * 4 + 3] * inverseByte};
    };
    const auto clampedLuma = [&lumaWeights](const SegmentationVector &color) {
        const float luma =
            color[2] * lumaWeights[2] + color[0] * lumaWeights[0] + color[1] * lumaWeights[1];
        return std::fmax(0.0f, std::fmin(luma, 1.0f));
    };
    const auto clampUnit = [](float value) {
        if (value <= 0.0f)
            return 0.0f;
        return std::fmin(value, 1.0f);
    };
    const auto project = [](const SegmentationVector &value, const SegmentationVector &start,
                            const SegmentationVector &end) {
        return segmentationClampedProject(value, start, end);
    };
    std::vector<std::size_t> connectedGroup(foregroundColorCount);
    for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount; ++colorIndex) {
        SegmentationVector direction{};
        for (std::size_t channel = 0; channel < 3; ++channel) {
            direction[channel] = foregroundColors[colorIndex][channel] - backgroundColor[channel];
        }
        const float directionLengthSquared = squaredLengthRGB(direction);
        const float directionInverseLength = refinedReciprocalSquareRoot(directionLengthSquared);
        float furthestDistance = 0.0f;
        std::size_t furthestIndex = 0;
        for (std::size_t candidateIndex = 0; candidateIndex < foregroundColorCount;
             ++candidateIndex) {
            const SegmentationVector &candidate = foregroundColors[candidateIndex];
            SegmentationVector candidateDirection{};
            for (std::size_t channel = 0; channel < 3; ++channel) {
                candidateDirection[channel] = candidate[channel] - backgroundColor[channel];
            }
            const float candidateLengthSquared = squaredLengthRGB(candidateDirection);
            const float candidateInverseLength =
                refinedReciprocalSquareRoot(candidateLengthSquared);
            const float cosine = (direction[2] * directionInverseLength * candidateDirection[2] *
                                      candidateInverseLength +
                                  direction[0] * directionInverseLength * candidateDirection[0] *
                                      candidateInverseLength +
                                  direction[1] * directionInverseLength * candidateDirection[1] *
                                      candidateInverseLength);
            if (cosine > 0.9f) {
                const float candidateDistance =
                    distanceRGB(foregroundColors[colorIndex], candidate);
                if (candidateDistance > furthestDistance) {
                    furthestDistance = candidateDistance;
                    furthestIndex = candidateIndex;
                }
            }
        }
        connectedGroup[colorIndex] = furthestIndex;
    }

    std::vector<std::pair<std::size_t, std::size_t>> connectedPairs;
    for (std::size_t first = 0; first < foregroundColorCount; ++first) {
        for (std::size_t second = first + 1; second < foregroundColorCount; ++second) {
            if (connectedGroup[first] == connectedGroup[second]) {
                connectedPairs.emplace_back(first, second);
            }
        }
    }

    float minimumLuma = 1.0f;
    float maximumLuma = 0.0f;
    for (std::size_t i = 0; i < foregroundColorCount; ++i) {
        const float luma = clampedLuma(foregroundColors[i]);
        minimumLuma = std::fmin(minimumLuma, luma);
        maximumLuma = std::fmax(maximumLuma, luma);
    }
    const float lumaRange = maximumLuma - std::fmin(minimumLuma, maximumLuma - 1.0e-5f);
    float contrastFloor = 1.0f - std::fmin(0.5f / lumaRange, 1.6f) * lumaRange;
    if (contrastFloor <= 0.5f)
        contrastFloor = 0.5f;

    const SegmentationVector white{1.0f, 1.0f, 1.0f, 0.0f};
    const bool connectedBackground =
        foregroundColorCount >= 3 && distanceRGB(backgroundColor, white) < 0.11764706f;
    if (connectedBackground)
        segmentationMarkConnectedBackground(width, height, flags);

    // Native bounds are x-major for processing, while each pixel buffer remains
    // row-major. This ordering also determines tie-breaking in the confidence
    // count and eye-feature checks.
    const std::size_t marginX = width / 60;
    const std::size_t marginY = height / 60;
    const std::size_t minimumAcceptedPixels = pixelCount / 2500;
    std::size_t rejectedPixelCount = 0;

    for (std::size_t x = 0; x < width; ++x) {
        for (std::size_t y = 0; y < height; ++y) {
            const std::size_t index = x + y * width;
            if (connectedBackground &&
                segmentationTestEyeFeature(width, height, x, y, rgba, flags)) {
                return false;
            }

            const SegmentationVector pixel = pixelAt(index);
            if (distanceRGB(pixel, backgroundColor) < 0.007843138f) {
                if (maskOutput != nullptr)
                    maskOutput[index] = 0;
                if (rgbaOutput != nullptr) {
                    std::memset(rgbaOutput + index * 4, 0, 4);
                }
                continue;
            }

            std::vector<std::size_t> nearbyCounts(foregroundColorCount, 0);
            const std::size_t minimumX = x > 2 ? x - 2 : 0;
            const std::size_t maximumX = std::min(x + 2, width - 1);
            const std::size_t minimumY = y > 2 ? y - 2 : 0;
            const std::size_t maximumY = std::min(y + 2, height - 1);
            for (std::size_t sampleY = minimumY; sampleY <= maximumY; ++sampleY) {
                for (std::size_t sampleX = minimumX; sampleX <= maximumX; ++sampleX) {
                    const std::size_t sampleIndex = sampleX + sampleY * width;
                    if ((flags[sampleIndex] & 0x03u) != 0x03u)
                        continue;
                    const SegmentationVector sample = pixelAt(sampleIndex);
                    float nearestDistance = maximumFloat;
                    std::size_t nearestIndex = 0;
                    for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount;
                         ++colorIndex) {
                        const float candidateDistance =
                            distanceRGB(sample, foregroundColors[colorIndex]);
                        if (nearestDistance <= candidateDistance)
                            continue;
                        nearestDistance = candidateDistance;
                        nearestIndex = colorIndex;
                    }
                    if (nearestDistance <= 0.039215688f)
                        ++nearbyCounts[nearestIndex];
                }
            }

            SegmentationVector bestColor = foregroundColors[0];
            float bestError = maximumFloat;
            float bestAlphaError = maximumFloat;
            SegmentationVector bestAlphaColor = foregroundColors[0];
            const SegmentationVector sampleFromBackground{pixel[0] - backgroundColor[0],
                                                          pixel[1] - backgroundColor[1],
                                                          pixel[2] - backgroundColor[2], 0.0f};

            bool hasNearbyColor = false;
            for (std::size_t count : nearbyCounts)
                hasNearbyColor = hasNearbyColor || count != 0;
            if (hasNearbyColor && foregroundColorCount >= 2) {
                for (std::size_t first = 0; first + 1 < foregroundColorCount; ++first) {
                    if (nearbyCounts[first] == 0)
                        continue;
                    SegmentationVector firstFromBackground{
                        foregroundColors[first][0] - backgroundColor[0],
                        foregroundColors[first][1] - backgroundColor[1],
                        foregroundColors[first][2] - backgroundColor[2], 0.0f};
                    for (std::size_t second = first + 1; second < foregroundColorCount; ++second) {
                        if (nearbyCounts[second] == 0)
                            continue;
                        SegmentationVector secondFromBackground{
                            foregroundColors[second][0] - backgroundColor[0],
                            foregroundColors[second][1] - backgroundColor[1],
                            foregroundColors[second][2] - backgroundColor[2], 0.0f};
                        const SegmentationRatioAndAlpha estimate = segmentationGetRatioAndAlpha(
                            sampleFromBackground, firstFromBackground, secondFromBackground);
                        const float ratio = clampUnit(estimate.ratio);
                        const float alpha = clampUnit(estimate.alpha);
                        SegmentationVector candidate{};
                        for (std::size_t channel = 0; channel < 4; ++channel) {
                            candidate[channel] = foregroundColors[first][channel] +
                                                 (foregroundColors[second][channel] -
                                                  foregroundColors[first][channel]) *
                                                     ratio;
                        }
                        const float rawError = distanceRGB(pixel, candidate);
                        if (rawError < bestError) {
                            bestError = rawError;
                            bestColor = candidate;
                        }
                        SegmentationVector composited{};
                        for (std::size_t channel = 0; channel < 3; ++channel) {
                            composited[channel] =
                                backgroundColor[channel] +
                                (candidate[channel] - backgroundColor[channel]) * alpha;
                        }
                        const float alphaError = distanceRGB(pixel, composited);
                        if (alphaError < bestAlphaError) {
                            bestAlphaError = alphaError;
                            bestAlphaColor = candidate;
                        }
                    }
                }
            }

            // With no local pair estimate, project onto each native color ray.
            // The connected-color path refines this choice from a radius-three
            // neighborhood below, matching the native second-pass selection.
            const bool permitsConnectedColorRefinement =
                (flags[index] & 0x09u) != 0x09u && !connectedPairs.empty();
            if (bestError == maximumFloat ||
                (bestError > 0.039215688f && !permitsConnectedColorRefinement)) {
                for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount; ++colorIndex) {
                    const SegmentationVector candidate =
                        project(pixel, backgroundColor, foregroundColors[colorIndex]);
                    const float error = distanceRGB(pixel, candidate);
                    if (error < bestError) {
                        bestError = error;
                        // The projection measures how well this foreground ray
                        // explains the sample. Native retains the foreground
                        // endpoint as the color model; using the projection here
                        // would make every antialiased ray sample fully opaque.
                        bestColor = foregroundColors[colorIndex];
                    }
                }
            } else if (bestError > 0.13725491f && bestAlphaError < maximumFloat) {
                bestError = bestAlphaError;
                bestColor = bestAlphaColor;
            }

            if (bestError > 0.039215688f && permitsConnectedColorRefinement) {
                float nearestColorError = maximumFloat;
                std::size_t nearestColorIndex = 0;
                for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount; ++colorIndex) {
                    const SegmentationVector candidate =
                        project(pixel, backgroundColor, foregroundColors[colorIndex]);
                    const float error = distanceRGB(pixel, candidate);
                    if (error < nearestColorError) {
                        nearestColorError = error;
                        nearestColorIndex = colorIndex;
                    }
                }
                bool selectedColorHasPair = false;
                for (const auto &pair : connectedPairs) {
                    selectedColorHasPair = selectedColorHasPair ||
                                           pair.first == nearestColorIndex ||
                                           pair.second == nearestColorIndex;
                }
                if (selectedColorHasPair) {
                    std::vector<std::size_t> widerCounts(foregroundColorCount, 0);
                    const std::size_t widerMinimumX = x > 3 ? x - 3 : 0;
                    const std::size_t widerMaximumX = std::min(x + 3, width - 1);
                    const std::size_t widerMinimumY = y > 3 ? y - 3 : 0;
                    const std::size_t widerMaximumY = std::min(y + 3, height - 1);
                    for (std::size_t sampleY = widerMinimumY; sampleY <= widerMaximumY; ++sampleY) {
                        for (std::size_t sampleX = widerMinimumX; sampleX <= widerMaximumX;
                             ++sampleX) {
                            const std::size_t sampleIndex = sampleX + sampleY * width;
                            if ((flags[sampleIndex] & 0x03u) != 0x03u)
                                continue;
                            const SegmentationVector sample = pixelAt(sampleIndex);
                            float nearestDistance = maximumFloat;
                            std::size_t nearestIndex = 0;
                            for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount;
                                 ++colorIndex) {
                                const float candidateDistance =
                                    distanceRGB(sample, foregroundColors[colorIndex]);
                                if (nearestDistance <= candidateDistance)
                                    continue;
                                nearestDistance = candidateDistance;
                                nearestIndex = colorIndex;
                            }
                            if (nearestDistance <= 0.039215688f)
                                ++widerCounts[nearestIndex];
                        }
                    }
                    std::size_t selectedColor = nearestColorIndex;
                    for (std::size_t colorIndex = 0; colorIndex < foregroundColorCount;
                         ++colorIndex) {
                        if (connectedGroup[colorIndex] == connectedGroup[nearestColorIndex] &&
                            widerCounts[colorIndex] > widerCounts[selectedColor]) {
                            selectedColor = colorIndex;
                        }
                    }
                    bestColor = project(pixel, backgroundColor, foregroundColors[selectedColor]);
                    bestError = distanceRGB(pixel, bestColor);
                }
            }

            const bool inCentralBand =
                x >= marginX && x < width - marginX && y >= marginY && y < height - marginY;
            const bool maskFailureRegion = maskOutput != nullptr && bestError > 1.0f &&
                                           x >= marginX && x < width - marginX && y >= marginY &&
                                           y < height - marginY && foregroundColorCount > 1;
            if ((inCentralBand && bestError > 0.235f && rgbaOutput != nullptr) ||
                maskFailureRegion) {
                ++rejectedPixelCount;
                if ((maskOutput != nullptr && rejectedPixelCount > 0) ||
                    (rgbaOutput != nullptr && rejectedPixelCount >= minimumAcceptedPixels)) {
                    return false;
                }
            }

            const float colorLuma = clampedLuma(bestColor);
            SegmentationVector direction{};
            SegmentationVector relative{};
            for (std::size_t channel = 0; channel < 3; ++channel) {
                direction[channel] = bestColor[channel] - backgroundColor[channel];
                relative[channel] = pixel[channel] - backgroundColor[channel];
            }
            const float denominator = direction[2] * direction[2] + direction[0] * direction[0] +
                                      direction[1] * direction[1];
            float position = (relative[2] * direction[2] + relative[0] * direction[0] +
                              relative[1] * direction[1]) /
                             denominator;
            if (position <= 0.0f)
                position = 0.0f;
            position = std::fmin(position, 1.0f);
            const float attenuation = 1.0f - (maximumLuma - colorLuma) / lumaRange;
            const float clampedAttenuation = clampUnit(attenuation);
            const float maskAlpha =
                position * (contrastFloor + (1.0f - contrastFloor) * clampedAttenuation);
            if (maskOutput != nullptr)
                maskOutput[index] = nativeByteFromFloat(maskAlpha * 255.0f);
            if (rgbaOutput != nullptr) {
                const SegmentationVector &outputColor =
                    singleColorOverride != nullptr ? *singleColorOverride : bestColor;
                rgbaOutput[index * 4] = nativeByteFromFloat(outputColor[0] * 255.0f * position);
                rgbaOutput[index * 4 + 1] = nativeByteFromFloat(outputColor[1] * 255.0f * position);
                rgbaOutput[index * 4 + 2] = nativeByteFromFloat(outputColor[2] * 255.0f * position);
                rgbaOutput[index * 4 + 3] = nativeByteFromFloat(position * 255.0f);
            }
        }
    }
    return true;
}

bool segmentationTestEyeFeature(std::size_t width, std::size_t height, std::size_t x, std::size_t y,
                                const std::uint8_t *rgba, const std::uint8_t *mask) {
    if (width == 0 || height == 0 || x >= width || y >= height || rgba == nullptr ||
        mask == nullptr || width > std::numeric_limits<std::size_t>::max() / height ||
        width * height > std::numeric_limits<std::size_t>::max() / 4) {
        return false;
    }

    const std::size_t pixelIndex = x + y * width;
    const SegmentationVector pixel{static_cast<float>(rgba[pixelIndex * 4]) / 255.0f,
                                   static_cast<float>(rgba[pixelIndex * 4 + 1]) / 255.0f,
                                   static_cast<float>(rgba[pixelIndex * 4 + 2]) / 255.0f, 0.0f};
    const SegmentationVector white{1.0f, 1.0f, 1.0f, 0.0f};
    const auto distance = [](const SegmentationVector &a, const SegmentationVector &b) {
        const float red = a[0] - b[0];
        const float green = a[1] - b[1];
        const float blue = a[2] - b[2];
        return std::sqrt(blue * blue + red * red + green * green);
    };
    if (distance(pixel, white) >= 0.27450982f)
        return false;

    const std::size_t minX = x > 3 ? x - 3 : 0;
    const std::size_t maxX = std::min(x + 3, width - 1);
    const std::size_t minY = y > 3 ? y - 3 : 0;
    const std::size_t maxY = std::min(y + 3, height - 1);
    for (std::size_t scanY = minY; scanY <= maxY; ++scanY) {
        for (std::size_t scanX = minX; scanX <= maxX; ++scanX) {
            if ((mask[scanX + scanY * width] & 0x80u) != 0)
                return false;
        }
    }

    const SegmentationVector black{};
    const auto grayscaleDistance = [&distance, &black, &white](const SegmentationVector &color) {
        return distance(color, segmentationClampedProject(color, black, white));
    };
    const std::size_t horizontalRadius = width / 20;
    const std::size_t leftBound = x > horizontalRadius ? x - horizontalRadius : 0;
    const std::size_t rightBound = std::min(x + horizontalRadius, width - 1);

    auto pixelAt = [rgba, width](std::size_t sampleX, std::size_t sampleY) {
        const std::size_t index = (sampleX + sampleY * width) * 4;
        return SegmentationVector{static_cast<float>(rgba[index]) / 255.0f,
                                  static_cast<float>(rgba[index + 1]) / 255.0f,
                                  static_cast<float>(rgba[index + 2]) / 255.0f, 0.0f};
    };

    std::size_t leftWhiteRun = 0;
    bool leftFeature = false;
    // Native uses RGB magnitude from black for the scan threshold; its near-white
    // checks above and inside the scan use separate white-relative distances.
    for (std::size_t sampleX = x;; --sampleX) {
        const SegmentationVector sample = pixelAt(sampleX, y);
        const bool colorAboveScanThreshold = distance(sample, black) >= 0.3529412f;
        if (leftWhiteRun == 0) {
            if (colorAboveScanThreshold) {
                if (grayscaleDistance(sample) >= 0.19607843f)
                    break;
            } else {
                leftWhiteRun = 1;
            }
        } else if (colorAboveScanThreshold) {
            if (distance(sample, white) < 0.27450982f)
                break;
            if (grayscaleDistance(sample) >= 0.19607843f) {
                leftFeature = true;
                break;
            }
        } else {
            ++leftWhiteRun;
        }
        if (sampleX == leftBound)
            break;
    }

    std::size_t rightWhiteRun = 0;
    bool rightFeature = false;
    for (std::size_t sampleX = x; sampleX <= rightBound; ++sampleX) {
        const SegmentationVector sample = pixelAt(sampleX, y);
        const bool colorAboveScanThreshold = distance(sample, black) >= 0.3529412f;
        if (rightWhiteRun == 0) {
            if (colorAboveScanThreshold) {
                if (grayscaleDistance(sample) >= 0.19607843f)
                    break;
            } else {
                rightWhiteRun = 1;
            }
        } else if (colorAboveScanThreshold) {
            if (distance(sample, white) < 0.27450982f)
                break;
            if (grayscaleDistance(sample) >= 0.19607843f) {
                rightFeature = true;
                break;
            }
        } else {
            ++rightWhiteRun;
        }
    }

    const std::size_t countThreshold = (width * height) / 100000;
    return leftFeature && rightFeature && leftWhiteRun > countThreshold &&
           rightWhiteRun > countThreshold;
}

bool segmentationComputeContinuousGradientBackgroundMask(
    std::size_t width, std::size_t height, bool useSecondMask, const std::uint8_t *rgba,
    std::uint8_t *maskA, std::uint8_t *maskB, const SegmentationVector &lumaWeights,
    const SegmentationVector &selectedGrayscaleColor,
    const SegmentationVector &backgroundEndpointColor, std::uint8_t *optionalMaskOutput,
    std::uint8_t *optionalRGBAOutput) {
    if (width != 0 && height != 0 &&
        (rgba == nullptr || maskA == nullptr || (useSecondMask && maskB == nullptr) ||
         width > std::numeric_limits<std::size_t>::max() / height ||
         width * height > std::numeric_limits<std::size_t>::max() / 4)) {
        return false;
    }
    if (width == 0 || height == 0)
        return true;

    const std::size_t pixelCount = width * height;
    const auto rgbAt = [rgba](std::size_t index) {
        return SegmentationVector{rgba[index * 4] / 255.0f, rgba[index * 4 + 1] / 255.0f,
                                  rgba[index * 4 + 2] / 255.0f, 0.0f};
    };
    const auto fullColorAt = [rgba](std::size_t index) {
        return SegmentationVector{rgba[index * 4] / 255.0f, rgba[index * 4 + 1] / 255.0f,
                                  rgba[index * 4 + 2] / 255.0f, rgba[index * 4 + 3] / 255.0f};
    };
    const auto subtract = [](const SegmentationVector &a, const SegmentationVector &b) {
        SegmentationVector result{};
        for (std::size_t channel = 0; channel < 4; ++channel)
            result[channel] = a[channel] - b[channel];
        return result;
    };
    const auto add = [](const SegmentationVector &a, const SegmentationVector &b) {
        SegmentationVector result{};
        for (std::size_t channel = 0; channel < 4; ++channel)
            result[channel] = a[channel] + b[channel];
        return result;
    };
    const auto scaled = [](const SegmentationVector &value, float factor) {
        SegmentationVector result{};
        for (std::size_t channel = 0; channel < 4; ++channel)
            result[channel] = value[channel] * factor;
        return result;
    };
    const auto dotRGB = [](const SegmentationVector &a, const SegmentationVector &b) {
        return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    };
    const auto distanceRGB = [&subtract, &dotRGB](const SegmentationVector &a,
                                                  const SegmentationVector &b) {
        const SegmentationVector difference = subtract(a, b);
        return std::sqrt(dotRGB(difference, difference));
    };
    const auto clampNative = [](float value) { return std::fmax(0.0f, std::fmin(value, 1.0f)); };
    const auto lerp = [&add, &subtract, &scaled](const SegmentationVector &a,
                                                 const SegmentationVector &b, float factor) {
        return add(a, scaled(subtract(b, a), factor));
    };
    const auto selectedByte = [useSecondMask, maskA, maskB](std::size_t index) {
        return useSecondMask ? maskB[index] : maskA[index];
    };

    float maxLuma = 0.0f;
    float minLuma = 1.0f;
    for (std::size_t index = 0; index < pixelCount; ++index) {
        const std::uint8_t selector = selectedByte(index);
        if ((maskA[index] & 0x01u) != 0 && (selector & 0x08u) != 0) {
            const float luma = clampNative(dotRGB(rgbAt(index), lumaWeights));
            minLuma = std::fmin(minLuma, luma);
            maxLuma = std::fmax(maxLuma, luma);
        }
    }

    const SegmentationVector white{1.0f, 1.0f, 1.0f, 0.0f};
    const bool nearWhiteReference = distanceRGB(selectedGrayscaleColor, white) < 0.11764706f;
    if (nearWhiteReference)
        segmentationMarkConnectedBackground(width, height, maskA);
    if (width == 0)
        return true;

    const float range = maxLuma - std::fmin(minLuma, maxLuma - 1.0e-5f);
    float contrastFloor = 1.0f - std::fmin(0.5f / range, 1.6f) * range;
    if (contrastFloor <= 0.5f)
        contrastFloor = 0.5f;
    for (std::size_t x = 0; x < width; ++x) {
        for (std::size_t y = 0; y < height; ++y) {
            const std::size_t index = x + y * width;
            const SegmentationVector pixel = rgbAt(index);
            const std::uint8_t selector = selectedByte(index);
            if (nearWhiteReference &&
                segmentationTestEyeFeature(width, height, x, y, rgba, maskA)) {
                return false;
            }

            const float initialDistance =
                useSecondMask
                    ? distanceRGB(pixel, segmentationClampedProject(pixel, selectedGrayscaleColor,
                                                                    backgroundEndpointColor))
                    : distanceRGB(pixel, selectedGrayscaleColor);

            float bestDistance = 0.0f;
            SegmentationVector bestStart = selectedGrayscaleColor;
            SegmentationVector bestEnd = pixel;
            if (initialDistance >= 0.007843138f) {
                const bool selectedForeground =
                    (maskA[index] & 0x01u) != 0 && (selector & 0x04u) != 0;
                if (!selectedForeground) {
                    bestDistance = std::numeric_limits<float>::max();
                    const std::size_t x0 = x > 7 ? x - 7 : 0;
                    const std::size_t x1 = std::min(x + 7, width - 1);
                    const std::size_t y0 = y > 7 ? y - 7 : 0;
                    const std::size_t y1 = std::min(y + 7, height - 1);
                    std::size_t nearestDistance = std::numeric_limits<std::size_t>::max();
                    std::size_t nearestCount = 0;
                    SegmentationVector nearestSum{};
                    bool nearestContainsCurrentColor = false;
                    for (std::size_t ny = y0; ny <= y1; ++ny) {
                        for (std::size_t nx = x0; nx <= x1; ++nx) {
                            const std::size_t neighborIndex = nx + ny * width;
                            const std::uint8_t neighborSelector = selectedByte(neighborIndex);
                            if ((maskA[neighborIndex] & 0x01u) == 0 ||
                                (neighborSelector & 0x04u) == 0) {
                                continue;
                            }
                            const std::size_t manhattanDistance =
                                (nx > x ? nx - x : x - nx) + (ny > y ? ny - y : y - ny);
                            if (manhattanDistance > nearestDistance)
                                continue;
                            if (manhattanDistance < nearestDistance) {
                                nearestDistance = manhattanDistance;
                                nearestCount = 0;
                                nearestSum = {};
                                nearestContainsCurrentColor = false;
                            }
                            const SegmentationVector neighborColor = fullColorAt(neighborIndex);
                            nearestSum = add(nearestSum, neighborColor);
                            ++nearestCount;
                            if (distanceRGB(pixel, neighborColor) < 0.007843138f) {
                                nearestContainsCurrentColor = true;
                            }
                        }
                    }
                    if (nearestCount != 0) {
                        const SegmentationVector endpoint =
                            nearestContainsCurrentColor
                                ? fullColorAt(index)
                                : scaled(nearestSum, 1.0f / static_cast<float>(nearestCount));
                        SegmentationVector projected{};
                        if (!useSecondMask) {
                            bestStart = selectedGrayscaleColor;
                            bestEnd = endpoint;
                            projected = segmentationClampedProject(pixel, bestStart, bestEnd);
                        } else {
                            const SegmentationRatioAndAlpha ratioAndAlpha =
                                segmentationGetRatioAndAlpha(
                                    {0, 0, 0, 0}, subtract(selectedGrayscaleColor, pixel),
                                    subtract(backgroundEndpointColor, pixel));
                            const float ratio = clampNative(ratioAndAlpha.ratio);
                            const float endpointWeight = clampNative(1.0f - ratioAndAlpha.alpha);
                            bestStart =
                                lerp(selectedGrayscaleColor, backgroundEndpointColor, ratio);
                            bestEnd = endpoint;
                            projected = lerp(bestStart, endpoint, endpointWeight);
                        }
                        bestDistance = distanceRGB(pixel, projected);
                    }
                }

                const std::size_t x0 = x > 7 ? x - 7 : 0;
                const std::size_t x1 = std::min(x + 7, width - 1);
                const std::size_t y0 = y > 7 ? y - 7 : 0;
                const std::size_t y1 = std::min(y + 7, height - 1);
                for (std::size_t ny = y0; ny <= y1; ++ny) {
                    for (std::size_t nx = x0; nx <= x1; ++nx) {
                        const std::size_t neighborIndex = nx + ny * width;
                        const bool candidate = useSecondMask
                                                   ? ((maskA[neighborIndex] & 0x01u) != 0 &&
                                                      (maskB[neighborIndex] & 0x08u) != 0)
                                                   : ((maskA[neighborIndex] & 0x09u) == 0x09u);
                        if (!candidate)
                            continue;

                        const SegmentationVector endpoint = fullColorAt(neighborIndex);
                        SegmentationVector start{};
                        SegmentationVector projected{};
                        if (!useSecondMask) {
                            start = selectedGrayscaleColor;
                            projected = segmentationClampedProject(pixel, start, endpoint);
                        } else {
                            const SegmentationRatioAndAlpha ratioAndAlpha =
                                segmentationGetRatioAndAlpha(
                                    subtract(pixel, endpoint),
                                    subtract(selectedGrayscaleColor, endpoint),
                                    subtract(backgroundEndpointColor, endpoint));
                            const float ratio = clampNative(ratioAndAlpha.ratio);
                            const float endpointWeight = clampNative(1.0f - ratioAndAlpha.alpha);
                            start = lerp(selectedGrayscaleColor, backgroundEndpointColor, ratio);
                            projected = lerp(start, endpoint, endpointWeight);
                        }
                        const float candidateDistance = distanceRGB(pixel, projected);
                        if (candidateDistance < bestDistance) {
                            bestDistance = candidateDistance;
                            bestStart = start;
                            bestEnd = endpoint;
                        }
                    }
                }

                if (bestDistance > 1.2f)
                    return false;
            }

            float maskAlpha = 0.0f;
            SegmentationVector outputColor{};
            if (initialDistance >= 0.007843138f) {
                const SegmentationVector segment = subtract(bestEnd, bestStart);
                const float segmentLengthSquared = dotRGB(segment, segment);
                float position = dotRGB(subtract(pixel, bestStart), segment) / segmentLengthSquared;
                if (position <= 0.0f)
                    position = 0.0f;
                if (std::isnan(position))
                    position = 1.0f;
                else
                    position = std::min(position, 1.0f);
                const float luma = clampNative(dotRGB(bestEnd, lumaWeights));
                float brightnessFactor = 1.0f - (maxLuma - luma) / range;
                if (brightnessFactor <= 0.0f)
                    brightnessFactor = 0.0f;
                brightnessFactor = std::fmin(brightnessFactor, 1.0f);
                maskAlpha = position * (contrastFloor + (1.0f - contrastFloor) * brightnessFactor);
                outputColor = {bestEnd[0] * position, bestEnd[1] * position, bestEnd[2] * position,
                               position};
            }

            if (optionalMaskOutput != nullptr) {
                optionalMaskOutput[index] = nativeByteFromFloat(maskAlpha * 255.0f);
            }
            if (optionalRGBAOutput != nullptr) {
                optionalRGBAOutput[index * 4] = nativeByteFromFloat(outputColor[0] * 255.0f);
                optionalRGBAOutput[index * 4 + 1] = nativeByteFromFloat(outputColor[1] * 255.0f);
                optionalRGBAOutput[index * 4 + 2] = nativeByteFromFloat(outputColor[2] * 255.0f);
                optionalRGBAOutput[index * 4 + 3] = nativeByteFromFloat(outputColor[3] * 255.0f);
            }
        }
    }
    return true;
}

bool segmentationFitGaussianMixture(const SegmentationVector *samples, std::size_t sampleCount,
                                    std::size_t componentCount, std::size_t maximumIterations,
                                    SegmentationGaussianMixture &result) {
    result = {};
    if (samples == nullptr || sampleCount == 0 || componentCount == 0 ||
        sampleCount > std::numeric_limits<std::size_t>::max() / componentCount ||
        sampleCount > static_cast<std::size_t>(std::numeric_limits<int>::max()) ||
        componentCount > static_cast<std::size_t>(std::numeric_limits<int>::max())) {
        return false;
    }
    for (std::size_t sample = 0; sample < sampleCount; ++sample) {
        for (std::size_t channel = 0; channel < 3; ++channel) {
            if (!std::isfinite(samples[sample][channel]))
                return false;
        }
    }

    constexpr float determinantFloor = 1.0e-20f;
    constexpr float gaussianNormalization = 0.25801226f;
    constexpr float covarianceRegularizer = 1.00495004e-6f;
    result.sampleCount = sampleCount;
    result.components.resize(componentCount);
    result.responsibilities.resize(sampleCount * componentCount);

    unsigned int randomSeed = 10;
    for (SegmentationGaussianComponent &component : result.components) {
        for (std::size_t channel = 0; channel < 3; ++channel) {
            component.mean[channel] = static_cast<float>(::rand_r(&randomSeed)) * 4.656613e-10f;
        }
        component.mean[3] = 0.0f;
        component.covariance = {};
        component.inverseCovariance = {};
        for (std::size_t channel = 0; channel < 3; ++channel) {
            component.covariance[channel][channel] = 1.0f;
            component.inverseCovariance[channel][channel] = 1.0f;
        }
        component.weight = 1.0f / static_cast<float>(componentCount);
    }

    auto responsibilitiesFor = [&result, sampleCount](std::size_t component,
                                                      std::size_t sample) -> float & {
        return result.responsibilities[component * sampleCount + sample];
    };

    for (std::size_t iteration = 0; iteration < maximumIterations; ++iteration) {
        for (std::size_t componentIndex = 0; componentIndex < componentCount; ++componentIndex) {
            const SegmentationGaussianComponent &component = result.components[componentIndex];
            const float determinant = determinant3(component.covariance);
            const float safeDeterminant = std::max(determinant, determinantFloor);
            const float normalizer =
                component.weight / std::sqrt(safeDeterminant * gaussianNormalization);
            for (std::size_t sampleIndex = 0; sampleIndex < sampleCount; ++sampleIndex) {
                const float distance = segmentationSquaredMahalanobisDistance(
                    samples[sampleIndex], component.mean, component.inverseCovariance);
                responsibilitiesFor(componentIndex, sampleIndex) =
                    normalizer * std::exp(-0.5f * distance);
            }
        }

        for (std::size_t sampleIndex = 0; sampleIndex < sampleCount; ++sampleIndex) {
            float probabilitySum = 0.0f;
            for (std::size_t componentIndex = 0; componentIndex < componentCount;
                 ++componentIndex) {
                probabilitySum += responsibilitiesFor(componentIndex, sampleIndex);
            }
            if (probabilitySum != 0.0f) {
                for (std::size_t componentIndex = 0; componentIndex < componentCount;
                     ++componentIndex) {
                    responsibilitiesFor(componentIndex, sampleIndex) /= probabilitySum;
                }
            }
        }

        std::vector<SegmentationGaussianComponent> updated = result.components;
        bool unchanged = true;
        for (std::size_t componentIndex = 0; componentIndex < componentCount; ++componentIndex) {
            SegmentationGaussianComponent &next = updated[componentIndex];
            const SegmentationGaussianComponent &previous = result.components[componentIndex];
            float effectiveCount = 0.0f;
            for (std::size_t sampleIndex = 0; sampleIndex < sampleCount; ++sampleIndex) {
                effectiveCount += responsibilitiesFor(componentIndex, sampleIndex);
            }

            if (effectiveCount == 0.0f) {
                next.mean = {};
                next.covariance = {};
                next.inverseCovariance = {};
                for (std::size_t channel = 0; channel < 3; ++channel) {
                    next.covariance[channel][channel] = 1.0f;
                    next.inverseCovariance[channel][channel] = 1.0f;
                }
                next.weight = 0.0f;
            } else {
                next.mean = {};
                for (std::size_t sampleIndex = 0; sampleIndex < sampleCount; ++sampleIndex) {
                    const float responsibility = responsibilitiesFor(componentIndex, sampleIndex);
                    for (std::size_t channel = 0; channel < 4; ++channel) {
                        next.mean[channel] += samples[sampleIndex][channel] * responsibility;
                    }
                }
                for (float &channel : next.mean)
                    channel /= effectiveCount;

                next.covariance = {};
                for (std::size_t sampleIndex = 0; sampleIndex < sampleCount; ++sampleIndex) {
                    SegmentationVector delta{};
                    for (std::size_t channel = 0; channel < 4; ++channel) {
                        delta[channel] = samples[sampleIndex][channel] - next.mean[channel];
                    }
                    const float responsibility = responsibilitiesFor(componentIndex, sampleIndex);
                    for (std::size_t row = 0; row < 3; ++row) {
                        for (std::size_t column = 0; column < 4; ++column) {
                            next.covariance[row][column] +=
                                delta[row] * delta[column] * responsibility;
                        }
                    }
                }
                const float reciprocalCount = 1.0f / effectiveCount;
                for (std::size_t row = 0; row < 3; ++row) {
                    for (std::size_t column = 0; column < 4; ++column) {
                        next.covariance[row][column] *= reciprocalCount;
                    }
                    next.covariance[row][row] += covarianceRegularizer;
                }
                if (!inverse3(next.covariance, next.inverseCovariance)) {
                    next.inverseCovariance = {};
                    for (std::size_t channel = 0; channel < 3; ++channel) {
                        next.inverseCovariance[channel][channel] = 1.0f;
                    }
                }
                next.weight = effectiveCount / static_cast<float>(sampleCount);
            }

            unchanged = unchanged && previous.weight == next.weight;
            for (std::size_t channel = 0; channel < 4; ++channel) {
                unchanged = unchanged && previous.mean[channel] == next.mean[channel];
            }
            for (std::size_t row = 0; row < 3; ++row) {
                for (std::size_t other = 0; other < 4; ++other) {
                    unchanged = unchanged &&
                                previous.covariance[row][other] == next.covariance[row][other] &&
                                previous.inverseCovariance[row][other] ==
                                    next.inverseCovariance[row][other];
                }
            }
        }
        result.components = std::move(updated);
        result.iterations = iteration + 1;
        if (unchanged) {
            result.converged = true;
            break;
        }
    }

    return true;
}

void segmentationMarkMoreConfidence(std::size_t width, std::size_t height, std::uint8_t *flags) {
    if (flags == nullptr || width == 0 || height == 0 ||
        width > std::numeric_limits<std::size_t>::max() / height) {
        return;
    }

    for (std::size_t y = 0; y < height; ++y) {
        const std::size_t minimumY = y == 0 ? 0 : y - 1;
        const std::size_t maximumY = std::min(y + 1, height - 1);
        for (std::size_t x = 0; x < width; ++x) {
            const std::size_t index = y * width + x;
            const std::uint8_t currentFlags = flags[index];
            if ((currentFlags & 0x02u) == 0)
                continue;

            const std::size_t minimumX = x == 0 ? 0 : x - 1;
            const std::size_t maximumX = std::min(x + 1, width - 1);
            bool allForeground = true;
            for (std::size_t neighborY = minimumY; neighborY <= maximumY; ++neighborY) {
                for (std::size_t neighborX = minimumX; neighborX <= maximumX; ++neighborX) {
                    if ((flags[neighborY * width + neighborX] & 0x02u) == 0) {
                        allForeground = false;
                    }
                }
            }

            if (allForeground)
                flags[index] = currentFlags | 0x04u;
        }
    }
}

void segmentationMarkExtraConfidence(std::size_t width, std::size_t height, std::uint8_t *flags) {
    if (flags == nullptr || width == 0 || height == 0 ||
        width > std::numeric_limits<std::size_t>::max() / height) {
        return;
    }

    for (std::size_t y = 0; y < height; ++y) {
        const std::size_t minimumY = y > 2 ? y - 2 : 0;
        const std::size_t maximumY = std::min(y + 2, height - 1);
        for (std::size_t x = 0; x < width; ++x) {
            const std::size_t index = y * width + x;
            const std::uint8_t currentFlags = flags[index];
            if ((currentFlags & 0x02u) == 0)
                continue;

            const std::size_t minimumX = x > 2 ? x - 2 : 0;
            const std::size_t maximumX = std::min(x + 2, width - 1);
            bool allForeground = true;
            for (std::size_t neighborY = minimumY; neighborY <= maximumY; ++neighborY) {
                const std::size_t verticalDistance = neighborY > y ? neighborY - y : y - neighborY;
                for (std::size_t neighborX = minimumX; neighborX <= maximumX; ++neighborX) {
                    const std::size_t horizontalDistance =
                        neighborX > x ? neighborX - x : x - neighborX;
                    if (horizontalDistance + verticalDistance >= 3)
                        continue;
                    if ((flags[neighborY * width + neighborX] & 0x02u) == 0) {
                        allForeground = false;
                    }
                }
            }

            if (allForeground)
                flags[index] = currentFlags | 0x08u;
        }
    }
}

void segmentationMarkConnectedBackground(std::size_t width, std::size_t height,
                                         std::uint8_t *flags) {
    if (flags == nullptr || width == 0 || height == 0 ||
        width > std::numeric_limits<std::size_t>::max() / height) {
        return;
    }

    for (std::size_t x = 0; x < width; ++x) {
        for (std::size_t y = 0; y < height; ++y) {
            flags[y * width + x] &= 0x7fu;
        }
    }

    auto markIfConnected = [width, height, flags](std::size_t x, std::size_t y) {
        const std::size_t index = y * width + x;
        const std::uint8_t value = flags[index];
        bool connected = (x == 0 || y == 0 || x + 1 == width || y + 1 == height);
        if (!connected && (value & 0x01u) == 0) {
            const std::size_t minX = x - 1;
            const std::size_t maxX = x + 1;
            const std::size_t minY = y - 1;
            const std::size_t maxY = y + 1;
            for (std::size_t neighborY = minY; neighborY <= maxY; ++neighborY) {
                for (std::size_t neighborX = minX; neighborX <= maxX; ++neighborX) {
                    connected = connected || ((flags[neighborY * width + neighborX] & 0x80u) != 0);
                }
            }
        }
        if ((value & 0x01u) == 0 && connected)
            flags[index] = value | 0x80u;
    };

    for (std::size_t inset = 0; inset < width && inset < height; ++inset) {
        const std::size_t oppositeY = height - inset - 1;
        const std::size_t oppositeX = width - inset - 1;
        for (std::size_t x = 0; x < width; ++x) {
            markIfConnected(x, inset);
            markIfConnected(x, oppositeY);
        }
        for (std::size_t x = width; x > 1; --x) {
            markIfConnected(x - 1, inset);
            markIfConnected(x - 1, oppositeY);
        }
        for (std::size_t y = 0; y < height; ++y) {
            markIfConnected(inset, y);
            markIfConnected(oppositeX, y);
        }
        for (std::size_t y = height; y > 1; --y) {
            markIfConnected(inset, y - 1);
            markIfConnected(oppositeX, y - 1);
        }
        if (oppositeX <= inset || inset >= oppositeY)
            break;
    }
}

SegmentationRatioAndAlpha segmentationGetRatioAndAlpha(const SegmentationVector &sample,
                                                       const SegmentationVector &colorA,
                                                       const SegmentationVector &colorB) {
    SegmentationVector delta{};
    for (std::size_t channel = 0; channel < 3; ++channel) {
        delta[channel] = colorB[channel] - colorA[channel];
    }

    const float colorALengthSquared = dot3(colorA, colorA);
    const float colorBLengthSquared = dot3(colorB, colorB);
    const float sampleLength = std::sqrt(dot3(sample, sample));
    if (sampleLength < std::sqrt(colorALengthSquared) * 1.0e-5f &&
        sampleLength < std::sqrt(colorBLengthSquared) * 1.0e-5f) {
        return {};
    }

    const float inverseALength = refinedReciprocalSquareRoot(colorALengthSquared);
    const float inverseBLength = refinedReciprocalSquareRoot(colorBLengthSquared);
    const float cosine = colorA[0] * inverseALength * colorB[0] * inverseBLength +
                         colorA[1] * inverseALength * colorB[1] * inverseBLength +
                         colorA[2] * inverseALength * colorB[2] * inverseBLength;
    if (cosine > 0.9992f) {
        const SegmentationVector sampleFromA{sample[0] - colorA[0], sample[1] - colorA[1],
                                             sample[2] - colorA[2], 0.0f};
        const float deltaLengthSquared = dot3(delta, delta);
        const float ratio =
            deltaLengthSquared > 0.0f ? dot3(sampleFromA, delta) / deltaLengthSquared : 0.0f;
        return {ratio, 1.0f};
    }

    const SegmentationVector sampleFromA{sample[0] - colorA[0], sample[1] - colorA[1],
                                         sample[2] - colorA[2], 0.0f};
    const float aDotDelta = dot3(colorA, delta);
    const float sampleDotA = dot3(sample, colorA);
    const float sampleDotDelta = dot3(sample, delta);
    const float deltaLengthSquared = dot3(delta, delta);
    const float denominator = colorALengthSquared * deltaLengthSquared - aDotDelta * aDotDelta;
    if (denominator >= 1.0e-6f) {
        const float alpha =
            (deltaLengthSquared * sampleDotA - aDotDelta * sampleDotDelta) / denominator;
        const float beta =
            (colorALengthSquared * sampleDotDelta - aDotDelta * sampleDotA) / denominator;
        return {beta / alpha, alpha};
    }

    const float ratio =
        deltaLengthSquared > 0.0f ? dot3(sampleFromA, delta) / deltaLengthSquared : 0.0f;
    return {ratio, 1.0f};
}

std::size_t segmentationDBSCAN(const SegmentationVector *samples, std::size_t count,
                               std::size_t minimumPoints, float epsilon, std::vector<int> &labels) {
    constexpr int unvisited = std::numeric_limits<int>::min();
    constexpr int noise = -1;
    labels.assign(count, unvisited);
    if (samples == nullptr || count == 0 || minimumPoints == 0 || !std::isfinite(epsilon) ||
        epsilon < 0.0f)
        return 0;

    std::size_t clusterCount = 0;
    const float epsilonSquared = epsilon * epsilon;
    std::vector<std::uint8_t> queued(count, 0);
    for (std::size_t point = 0; point < count; ++point) {
        if (labels[point] != unvisited)
            continue;
        auto pointNeighbors = neighbors(samples, count, point, epsilonSquared);
        if (pointNeighbors.size() < minimumPoints) {
            labels[point] = noise;
            continue;
        }

        const int cluster = static_cast<int>(clusterCount++);
        labels[point] = cluster;
        std::vector<std::size_t> frontier;
        for (std::size_t neighbor : pointNeighbors) {
            if (!queued[neighbor]) {
                queued[neighbor] = 1;
                frontier.push_back(neighbor);
            }
        }
        for (std::size_t cursor = 0; cursor < frontier.size(); ++cursor) {
            const std::size_t candidate = frontier[cursor];
            if (labels[candidate] == noise)
                labels[candidate] = cluster;
            if (labels[candidate] != unvisited)
                continue;
            labels[candidate] = cluster;
            auto candidateNeighbors = neighbors(samples, count, candidate, epsilonSquared);
            if (candidateNeighbors.size() >= minimumPoints) {
                for (std::size_t neighbor : candidateNeighbors) {
                    if (!queued[neighbor]) {
                        queued[neighbor] = 1;
                        frontier.push_back(neighbor);
                    }
                }
            }
        }
        for (std::size_t queuedPoint : frontier)
            queued[queuedPoint] = 0;
    }
    return clusterCount;
}

} // namespace palette18
