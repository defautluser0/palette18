#include "../src/icons/segmentation/P18IconSegmentation.hpp"
#include "../src/icons/segmentation/P18ColorConversion.hpp"
#include "../src/icons/segmentation/P18Segmentation.hpp"

#include <algorithm>
#include <cassert>
#include <cmath>
#include <iostream>
#include <vector>

namespace {

void testNarrowGaussianDistances() {
    palette18::SegmentationMatrix covariance{};
    for (std::size_t channel = 0; channel < 3; ++channel)
        covariance[channel][channel] = 0.0001f;
    const palette18::SegmentationVector mean = {0.25f, 0.5f, 0.75f, 0.0f};
    float distance =
        palette18::segmentationBhattacharyyaDistance(mean, covariance, mean, covariance);
    assert(std::isfinite(distance) && std::fabs(distance) < 0.00001f);

    auto shifted = mean;
    shifted[0] += 0.01f;
    distance = palette18::segmentationBhattacharyyaDistance(mean, covariance, shifted, covariance);
    assert(std::isfinite(distance) && std::fabs(distance - 0.125f) < 0.00001f);
}

void testNarrowGaussianInverse() {
    std::vector<palette18::SegmentationVector> samples;
    for (unsigned int corner = 0; corner < 8; ++corner) {
        samples.push_back({0.25f + ((corner & 1) ? 0.002f : -0.002f),
                           0.50f + ((corner & 2) ? 0.002f : -0.002f),
                           0.75f + ((corner & 4) ? 0.002f : -0.002f), 0.0f});
    }
    palette18::SegmentationGaussianMixture mixture;
    assert(
        palette18::segmentationFitGaussianMixture(samples.data(), samples.size(), 1, 2, mixture));
    assert(mixture.components.size() == 1);
    const auto &component = mixture.components.front();
    for (std::size_t row = 0; row < 3; ++row) {
        for (std::size_t column = 0; column < 3; ++column) {
            float product = 0.0f;
            for (std::size_t index = 0; index < 3; ++index)
                product +=
                    component.covariance[row][index] * component.inverseCovariance[index][column];
            assert(std::fabs(product - (row == column ? 1.0f : 0.0f)) < 0.0001f);
        }
    }
}

void testBiasedGrayscaleWeightsPreserveWhite() {
    const std::vector<palette18::RGBSample> samples = {
        {1.0f, 0.0f, 0.0f},
        {0.0f, 1.0f, 0.0f},
        {0.0f, 0.0f, 1.0f},
        {1.0f, 1.0f, 1.0f},
    };
    const palette18::GrayscaleWeights weights = palette18::chooseBiasedGrayscaleWeights(samples);
    const float whiteProjection = weights.red + weights.green + weights.blue;
    assert(std::fabs(whiteProjection - 1.0f) < 0.00001f);
}

void testFlatBackgroundSegmentation() {
    constexpr std::size_t side = 60;
    std::vector<std::uint8_t> pixels(side * side * 4, 255), mask(side * side),
        dark(side * side * 4);
    for (std::size_t y = 17; y < 43; ++y) {
        for (std::size_t x = 17; x < 43; ++x) {
            auto *pixel = pixels.data() + (y * side + x) * 4;
            pixel[0] = 0;
            pixel[1] = 100;
            pixel[2] = 255;
        }
    }
    assert(palette18::segmentIcon(side, side, pixels.data(), mask.data(), nullptr));
    assert(palette18::segmentIcon(side, side, pixels.data(), nullptr, dark.data()));
    assert(mask[30 * side + 30] > 250 && mask[0] < 5);
    assert(dark[(30 * side + 30) * 4 + 3] > 250 && dark[3] < 5);

    for (std::size_t y = 17; y < 43; ++y) {
        for (std::size_t x = 17; x < 30; ++x)
            pixels[(y * side + x) * 4] = 255;
    }
    assert(palette18::segmentIcon(side, side, pixels.data(), mask.data(), nullptr));
    assert(palette18::segmentIcon(side, side, pixels.data(), nullptr, dark.data()));
    // Multiple foreground colors keep relative luminance in the tint coverage.
    assert(mask[30 * side + 23] >= 127 && mask[30 * side + 36] >= 127 && mask[0] < 5);
    assert(mask[30 * side + 23] != mask[30 * side + 36]);
    assert(dark[(30 * side + 23) * 4 + 3] > 250 && dark[(30 * side + 36) * 4 + 3] > 250);

    std::fill(pixels.begin(), pixels.end(), 255);
    assert(!palette18::segmentIcon(side, side, pixels.data(), mask.data(), nullptr));
    assert(!palette18::segmentIcon(0, 0, nullptr, mask.data(), nullptr));
    assert(!palette18::segmentIcon(side, side - 1, pixels.data(), mask.data(), nullptr));
}

void testContinuousForegroundRingOnWhiteBackground() {
    constexpr std::size_t side = 180;
    constexpr float centerX = 90.0f;
    constexpr float centerY = 72.0f;
    std::vector<std::uint8_t> pixels(side * side * 4, 255), dark(side * side * 4);
    for (std::size_t y = 0; y < side; ++y) {
        for (std::size_t x = 0; x < side; ++x) {
            const float dx = static_cast<float>(x) + 0.5f - centerX;
            const float dy = static_cast<float>(y) + 0.5f - centerY;
            const float radius = std::sqrt(dx * dx + dy * dy);
            const float stemHalfWidth =
                std::max(0.0f, 20.0f - (static_cast<float>(y) - 108.0f) * 0.43f);
            const bool ring = radius >= 14.0f && radius <= 44.0f;
            const bool stem = y >= 108 && y <= 154 && std::fabs(dx) <= stemHalfWidth;
            if (!ring && !stem)
                continue;

            const float gradient = std::clamp((static_cast<float>(y) - 28.0f) / 126.0f, 0.0f, 1.0f);
            auto *pixel = pixels.data() + (y * side + x) * 4;
            pixel[0] = 255;
            pixel[1] = static_cast<std::uint8_t>(40.0f + gradient * 50.0f);
            pixel[2] = static_cast<std::uint8_t>(12.0f + gradient * 20.0f);
        }
    }

    assert(palette18::segmentIcon(side, side, pixels.data(), nullptr, dark.data()));
    assert(dark[3] == 0);
    assert(dark[(static_cast<std::size_t>(72) * side + 90) * 4 + 3] == 0);
    assert(dark[(static_cast<std::size_t>(72) * side + 120) * 4 + 3] > 200);
    assert(dark[(static_cast<std::size_t>(140) * side + 90) * 4 + 3] > 200);

    const auto *upperRing = dark.data() + (35 * side + 90) * 4;
    const auto *lowerStem = dark.data() + (140 * side + 90) * 4;
    assert(upperRing[0] == 255 && upperRing[1] == 42 && upperRing[2] == 13 && upperRing[3] == 255);
    assert(lowerStem[0] == 255 && lowerStem[1] == 84 && lowerStem[2] == 29 && lowerStem[3] == 255);
}

void testSingleForegroundRayPreservesAntialiasedCoverage() {
    constexpr std::size_t width = 5;
    constexpr std::size_t height = 1;
    const std::uint8_t levels[width] = {255, 192, 128, 64, 0};
    std::vector<std::uint8_t> pixels(width * height * 4), flags(width * height, 0x03),
        mask(width * height), dark(width * height * 4);
    for (std::size_t x = 0; x < width; ++x) {
        for (std::size_t channel = 0; channel < 3; ++channel)
            pixels[x * 4 + channel] = levels[x];
        pixels[x * 4 + 3] = 255;
    }

    const palette18::SegmentationVector weights{},
        background = {1, 1, 1, 0}, foreground = {0, 0, 0, 0}, whiteOverride = {1, 1, 1, 1};
    assert(palette18::segmentationMaskMultipleForegroundColorsSingleBackground(
        width, height, weights, background, &foreground, 1, pixels.data(), flags.data(),
        mask.data(), &whiteOverride, dark.data()));

    assert(mask[0] == 0 && mask[4] == 255);
    for (std::size_t x = 1; x < 4; ++x) {
        const int expected = 255 - levels[x];
        assert(std::abs(static_cast<int>(mask[x]) - expected) <= 1);
        assert(std::abs(static_cast<int>(dark[x * 4 + 3]) - expected) <= 1);
        assert(dark[x * 4] == dark[x * 4 + 3]);
        assert(dark[x * 4 + 1] == dark[x * 4 + 3]);
        assert(dark[x * 4 + 2] == dark[x * 4 + 3]);
    }
}

} // namespace

int main() {
    testNarrowGaussianDistances();
    testNarrowGaussianInverse();
    testBiasedGrayscaleWeightsPreserveWhite();
    testFlatBackgroundSegmentation();
    testContinuousForegroundRingOnWhiteBackground();
    testSingleForegroundRayPreservesAntialiasedCoverage();
    std::cout << "Segmentation checks passed.\n";
}
