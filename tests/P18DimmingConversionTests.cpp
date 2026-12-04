#include "../src/icons/segmentation/P18DimmingConversion.hpp"

#include <cassert>
#include <cstdint>
#include <iostream>
#include <vector>

namespace {

void testMeanAdjustmentPreservesBlackPixels() {
    constexpr std::uint8_t rgba[] = {
        0, 0, 0, 255, 128, 128, 128, 255,
    };
    const palette18::RGBA8ImageView image = {
        rgba, 2, 1, 8, 0, 1, 2, 3, palette18::AlphaMode::Premultiplied};
    const palette18::DimmingParameters parameters = {true, false,  true,  1.0F,
                                                     0.5F, 0.925F, 0.45F, 0.65F};

    const std::vector<std::uint8_t> output = palette18::applyIntelligentDimming(image, parameters);
    assert(output.size() == sizeof(rgba));
    assert(output[0] == 0 && output[1] == 0 && output[2] == 0);
    assert(output[3] == 255);
    assert(output[4] < rgba[4] && output[5] < rgba[5] && output[6] < rgba[6]);
    assert(output[7] == 255);
}

} // namespace

int main() {
    testMeanAdjustmentPreservesBlackPixels();
    std::cout << "Dimming conversion checks passed.\n";
}
