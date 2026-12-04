#import "P18ColorConversionBridge.h"

#include "P18ColorConversion.hpp"

#include <vector>

bool P18ChooseBiasedGrayscaleWeights(const float *samples, size_t sampleCount,
                                     P18RandomValueCallback randomValue, void *context,
                                     float weights[3]) {
    if (samples == nullptr || weights == nullptr || sampleCount == 0) {
        return false;
    }

    std::vector<palette18::RGBSample> representativeSamples;
    representativeSamples.reserve(sampleCount);
    for (size_t index = 0; index < sampleCount; ++index) {
        const size_t componentIndex = index * 3;
        representativeSamples.push_back(
            {samples[componentIndex], samples[componentIndex + 1], samples[componentIndex + 2]});
    }

    const palette18::GrayscaleWeights result =
        randomValue == nullptr
            ? palette18::chooseBiasedGrayscaleWeights(representativeSamples)
            : palette18::chooseBiasedGrayscaleWeights(representativeSamples, randomValue, context);
    weights[0] = result.red;
    weights[1] = result.green;
    weights[2] = result.blue;
    return true;
}
