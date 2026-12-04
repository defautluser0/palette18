#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace palette18 {

using SegmentationVector = std::array<float, 4>;
using SegmentationMatrix = std::array<SegmentationVector, 4>;

struct SegmentationRatioAndAlpha {
    float ratio = 0.0f;
    float alpha = 0.0f;
};

struct SegmentationGaussianComponent {
    SegmentationVector mean{};
    SegmentationMatrix covariance{};
    SegmentationMatrix inverseCovariance{};
    float weight = 0.0f;
};

struct SegmentationGaussianMixture {
    std::vector<SegmentationGaussianComponent> components;
    /// Component-major: `responsibilities[component * sampleCount + sample]`.
    std::vector<float> responsibilities;
    std::size_t sampleCount = 0;
    std::size_t iterations = 0;
    bool converged = false;
};

/// iOS 18's `ISForegroundSegmentation::computeMaskWithWidth`. The caller
/// supplies a distinct RGBA8 destination because the native method writes its
/// confidence mask into the alpha bytes of that buffer. `strict` selects the
/// native strict/loose thresholds and border-noise scale.
bool segmentationComputeForegroundMask(std::size_t width, std::size_t height,
                                       const std::uint8_t *sourceRGBA, bool strict,
                                       std::uint8_t *rgbaMaskOutput);

SegmentationVector segmentationMean(const SegmentationVector *values, std::size_t count);
SegmentationMatrix segmentationCovariance(const SegmentationVector *values, std::size_t count,
                                          const SegmentationVector &mean);
SegmentationVector segmentationClampedProject(const SegmentationVector &value,
                                              const SegmentationVector &start,
                                              const SegmentationVector &end);
float segmentationSquaredMahalanobisDistance(const SegmentationVector &value,
                                             const SegmentationVector &mean,
                                             const SegmentationMatrix &inverseCovariance);
float segmentationBhattacharyyaDistance(const SegmentationVector &meanA,
                                        const SegmentationMatrix &covarianceA,
                                        const SegmentationVector &meanB,
                                        const SegmentationMatrix &covarianceB);
float segmentationContrastRatio(const SegmentationVector &foreground,
                                const SegmentationVector &background);
SegmentationVector segmentationRGBToHSV(const SegmentationVector &rgb);
float segmentationLuma(const SegmentationVector &rgb);
float segmentationChiSquaredCDF3(float value);
float segmentationSampleNormalDistribution(unsigned int &randomSeed);

/// Generates the native foreground-single-color/background-continuous-gradient
/// mask and optional premultiplied RGBA output from packed RGBA8 source pixels.
/// `foregroundColor` is normalized sRGB; `distanceScale` is the native RGB
/// distance divisor. Either output buffer may be null.
bool segmentationMaskSingleForegroundContinuousBackground(std::size_t width, std::size_t height,
                                                          const std::uint8_t *rgba,
                                                          const SegmentationVector &foregroundColor,
                                                          float distanceScale,
                                                          std::uint8_t *maskOutput,
                                                          std::uint8_t *rgbaOutput);

/// Computes the iOS 18 foreground mask for a palette of foreground colors over
/// one background color. Source is tightly packed, unpremultiplied RGBA8 in
/// row-major order; `foregroundColors` contains `foregroundColorCount`
/// normalized RGB(A) colors and `flags` contains one native segmentation flag
/// byte per pixel. The optional outputs are one byte per pixel and premultiplied
/// RGBA8 respectively. The optional foreground override is used only when the
/// native one-color path is selected. Returns false when the native routine's
/// confidence/eye-feature rejection says this segmentation should be retried.
bool segmentationMaskMultipleForegroundColorsSingleBackground(
    std::size_t width, std::size_t height, const SegmentationVector &lumaWeights,
    const SegmentationVector &backgroundColor, const SegmentationVector *foregroundColors,
    std::size_t foregroundColorCount, const std::uint8_t *rgba, std::uint8_t *flags,
    std::uint8_t *maskOutput, const SegmentationVector *singleColorOverride,
    std::uint8_t *rgbaOutput);

/// Native eye-feature guard used by IconServices' foreground mask helpers.
bool segmentationTestEyeFeature(std::size_t width, std::size_t height, std::size_t x, std::size_t y,
                                const std::uint8_t *rgba, const std::uint8_t *mask);

/// Ports the iOS 18 continuous-gradient foreground mask helper. Input pixels
/// and outputs use tightly packed RGBA8; masks are one byte per pixel. `maskB`
/// is required only for the dual-mask path. The four-vector parameters carry
/// native normalized color semantics, including interpolation alpha.
bool segmentationComputeContinuousGradientBackgroundMask(
    std::size_t width, std::size_t height, bool useSecondMask, const std::uint8_t *rgba,
    std::uint8_t *maskA, std::uint8_t *maskB, const SegmentationVector &lumaWeights,
    const SegmentationVector &selectedGrayscaleColor,
    const SegmentationVector &backgroundEndpointColor, std::uint8_t *optionalMaskOutput,
    std::uint8_t *optionalRGBAOutput);

/// Sets the native 3x3 confidence bit (0x04) when every in-bounds neighbor
/// has foreground bit 0x02.
void segmentationMarkMoreConfidence(std::size_t width, std::size_t height, std::uint8_t *flags);

/// Sets the native Manhattan-radius-2 confidence bit (0x08) when every
/// in-bounds neighbor in that neighborhood has foreground bit 0x02.
void segmentationMarkExtraConfidence(std::size_t width, std::size_t height, std::uint8_t *flags);

/// Marks the 8-connected background reachable from the image boundary with
/// bit 0x80. The input's bit 0x80 values are cleared before the flood pass;
/// bit 0x01 denotes foreground.
void segmentationMarkConnectedBackground(std::size_t width, std::size_t height,
                                         std::uint8_t *flags);

/// Solves `sample = alpha * ((1-ratio) * colorA + ratio * colorB)` in RGB.
/// Values are unpremultiplied and normalized to [0, 1]. Returned values are
/// raw; callers apply the native clamp at the point where they consume them.
SegmentationRatioAndAlpha segmentationGetRatioAndAlpha(const SegmentationVector &sample,
                                                       const SegmentationVector &colorA,
                                                       const SegmentationVector &colorB);

/// Fits the native 3-channel Gaussian mixture with rand_r seed 10, initialized
/// unit covariances, and a maximum iteration count. The fourth sample component
/// is ignored, as in IconServices.
bool segmentationFitGaussianMixture(const SegmentationVector *samples, std::size_t sampleCount,
                                    std::size_t componentCount, std::size_t maximumIterations,
                                    SegmentationGaussianMixture &result);

/// DBSCAN over four-component samples. `labels` is resized to `count`; noise
/// points use -1 and clusters are numbered in discovery order, matching the
/// native routine's traversal order.
std::size_t segmentationDBSCAN(const SegmentationVector *samples, std::size_t count,
                               std::size_t minimumPoints, float epsilon, std::vector<int> &labels);

} // namespace palette18
