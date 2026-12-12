#include "Sampling.hpp"
#include "CanFrames.hpp"
#include <cassert>
#include <initializer_list>
#include <cstring>

static_assert(sizeof(RxData) == 8 && sizeof(TxData) == 8 && sizeof(TxDataNew) == 8, "CAN layout");
static_assert(CanFrames::request == 0x061 && CanFrames::feedback == 0x051 &&
              CanFrames::feedbackNew == 0x052, "CAN identifiers");

int main()
{
    uint32_t dma[16]{};
    for (unsigned i = 0; i < 4; ++i) {
        dma[4*i] = (400U + i) << 16 | (100U + i);
        dma[4*i+1] = (4095U << 16) | (200U + i);
        dma[4*i+2] = (500U + i) << 16 | (300U + i);
        dma[4*i+3] = 0x0fff0fff;
    }
    auto sums = Sampling::unpack(dma);
    for (unsigned i = 0; i < 5; ++i)
        assert(sums.values[i] == 400 * (i + 1) + 6);
    for (auto &word : dma) word = 0x0fff0fff;
    for (auto value : Sampling::unpack(dma).values) assert(value == 16380);

    for (auto window : {Sampling::ia, Sampling::ib, Sampling::ir}) {
        assert((window & 0xffU) < 128 && (window >> 16) > 128);
        assert((window & 0xff00ff00U) == 0);
    }
    const uint8_t bytes[8] = {0xe1, 80, 0, 57, 0, 200, 0, 0};
    RxData rx{};
    std::memcpy(&rx, bytes, sizeof(rx));
    assert(rx.enableDCDC && rx.useNewFeedbackMessage && rx.clearError && !rx.systemRestart);
    assert(rx.refereePowerLimit == 80 && rx.refereeEnergyBuffer == 57);
    assert(rx.enableActiveChargingLimit && rx.activeChargingLimitRatio == 200);
    assert(CanFrames::status(false, false, 0, 0) == 0x10);
    assert(CanFrames::status(false, true, 4, 1) == 0x5d);
    assert(CanFrames::power(0) == 16384 && CanFrames::power(-1) == 16320);
    assert(CanFrames::power(-300) == 0 && CanFrames::power(800) == 65535);
}
