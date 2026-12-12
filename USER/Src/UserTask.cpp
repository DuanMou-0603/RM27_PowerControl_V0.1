#include "main.h"
#include "hrtim.h"
#include "stdint.h"
#include "adc.h"
#include "tim.h"
#include "dac.h"

#include "Calibration.hpp"
#include "PowerManager.hpp"
#include "Utility.hpp"
#include "Communication.hpp"
#include "Config.hpp"
#include "Interface.hpp"

static uint16_t cnt500Hz = 0;
void tickCallback(TIM_HandleTypeDef *htim)
{
    if (htim == &htim6) // 4kHz tick
    {
        // 以下每个任务以1kHz运行

        switch (sysData.lfLoopIndex)
        {
        case 0:
            sysData.vTick++;
            Buzzer::update();
            //WS2812::update();
            Protection::errorHandlerLF();
            sysData.lfLoopIndex++;
            break;
        case 1:
            if(sysData.systemInited)
            {

                Interface::updateButtonState();
            }
            sysData.lfLoopIndex++;
            break;
        case 2:
            if(psData.outputABEnabled)
            {
                CAPARR::estimateCapacity(sysData.vTick);
            }
            ADC::updateADClf();
            sysData.lfLoopIndex++;
            break;
        case 3:
            Protection::checkLowBattery();
            Interface::updateBuzzerSequence();

            sysData.lfLoopIndex = 0;
            break;
        default:
            break;
        }

        // CAN feedback at 500 Hz
        if(sysData.systemInited)
        {
            cnt500Hz++;
            if(cnt500Hz >= 8)
            {
                CANcomm::sendSCData();
                PowerControl::checkRxDataTimeout(sysData.vTick);
                cnt500Hz = 0;
            }
        }

        // 以下每个任务以4kHz运行

        if(sysData.systemInited)
        {
            PowerControl::powerOnOffControl();

        }

    }
}

static void init()
{
    if (HAL_HRTIM_WaveformOutputStop(&hhrtim1, HRTIM_OUTPUT_TA1 | HRTIM_OUTPUT_TA2 |
                                                HRTIM_OUTPUT_TB1 | HRTIM_OUTPUT_TB2) != HAL_OK)
        Error_Handler();
    psData.outputABEnabled = false;
    Protection::checkHardwareUID();
    Protection::configAWDG();

    ADC::initAnalog();
    ADC::initADC();

    CANcomm::init();
    //WS2812::init();
    Buzzer::init();

    if (HAL_TIM_RegisterCallback(&htim6, HAL_TIM_PERIOD_ELAPSED_CB_ID, tickCallback) != HAL_OK) Error_Handler();
    if (HAL_TIM_Base_Start_IT(&htim6) != HAL_OK) Error_Handler();

    if (HAL_TIM_Base_Start(&htim16) != HAL_OK) Error_Handler();

    Buzzer::play(800, 150, BUZZER_STATUS_SYSTEM_STARTUP);

    HRTIM::startTimer();

    HAL_Delay(400);
    if (adcData.sampleBlocks == 0 || adcData.missingBlocks != 0)
        sysData.outputAuthorized = false;
    sysData.systemInited = true;
}

extern "C" void systemStart()
{
    init();
    while (true)
        __WFI();
}
