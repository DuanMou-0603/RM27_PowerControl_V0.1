#pragma once
#include <stdint.h>
#include "Calibration.hpp"
#include "Config.hpp"

namespace Sampling {
constexpr unsigned cycles = 4;
struct Sums {
    uint32_t values[5]; // IA, IR, VA, IB, VB
};

inline Sums unpack(const volatile uint32_t (&words)[4 * cycles])
{
    Sums s{};
    for (unsigned n = 0; n < 4 * cycles; n += 4) {
        const uint32_t currents = words[n];
        const uint32_t reference = words[n + 1];
        const uint32_t voltages = words[n + 2];
        s.values[0] += currents & 0xfffU;
        s.values[1] += reference & 0xfffU;
        s.values[2] += voltages & 0xfffU;
        s.values[3] += currents >> 16;
        s.values[4] += voltages >> 16;
    }
    return s;
}

// Calibration uses four conversions. Watchdogs compare a single conversion.
constexpr unsigned count(float x, float k, float b)
{
    const float raw = (x - b) / (cycles * k);
    return raw < 0 || raw > 4095 ? 4096U : static_cast<unsigned>(raw);
}

constexpr uint32_t voltage(float limit, float k, float b)
{
    return count(limit, k, b) << 16;
}

// AWD2/3 use the top eight bits. Round the window inward to complete bins.
constexpr uint32_t current(float limit, float k, float b)
{
    const float hi = k > 0 ? limit : -limit;
    const unsigned low = (count(-hi, k, b) >> 4) + 1U;
    const unsigned high = count(hi, k, b) >> 4;
    return low < high && high < 256 ? ((high - 1U) << 16) | low : 0U;
}

constexpr auto va = voltage(OVP_A, ADC_VA_K, ADC_VA_B);
constexpr auto vb = voltage(OVP_B, ADC_VB_K, ADC_VB_B);
constexpr auto ia = current(OCP_CHASSIS, ADC_IA_K, ADC_IA_B);
constexpr auto ib = current(OCP_CAPARR, ADC_IB_K, ADC_IB_B);
constexpr auto ir = current(OCP_REFEREE, ADC_IREF_K, ADC_IREF_B);
static_assert(va && vb && va < (4096U << 16) && vb < (4096U << 16), "Check voltage calibration");
static_assert(ia && ib && ir, "Check current calibration and limits");
static_assert(!boardCalibrated || (HARDWARE_UID_W0 | HARDWARE_UID_W1 | HARDWARE_UID_W2),
              "Set the CBT6 UID before commissioning");
}
