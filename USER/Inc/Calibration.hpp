#pragma once

// Set these from the CBT6 board after verifying the measurements and limits.
// An uncommissioned board can sample and communicate but cannot enable PWM.
constexpr bool boardCalibrated = false;
constexpr unsigned HARDWARE_UID_W0 = 0;
constexpr unsigned HARDWARE_UID_W1 = 0;
constexpr unsigned HARDWARE_UID_W2 = 0;

// Provisional profile 512. Input is the sum of four 12-bit readings.

#define ADC_VA_K        0.00282542758343889f
#define ADC_VA_B        0.0907390930207796f
#define ADC_VB_K        0.00284076789175945f
#define ADC_VB_B        0.0851852744361885f

#define ADC_IA_K        -0.00435224207986773f
#define ADC_IA_B        35.3029460603346f
#define ADC_IB_K        0.00416180715562786f
#define ADC_IB_B        -33.6898021905994f

#define ADC_IREF_K      0.00432128684560235f
#define ADC_IREF_B      -35.1520018853118f
