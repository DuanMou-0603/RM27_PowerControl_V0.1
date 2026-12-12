#include "Communication.hpp"
#include "PowerManager.hpp"
#include "fdcan.h"
#include <math.h>
#include <string.h>

RxData rxData;
RxData rxData1;
TxData txData;
TxDataNew txDataNew;

namespace CANcomm {

FDCAN_TxHeaderTypeDef getTxHeader(uint16_t id)
{
    FDCAN_TxHeaderTypeDef txHeader = {
            id,
            FDCAN_STANDARD_ID,
            FDCAN_DATA_FRAME,
            FDCAN_DLC_BYTES_8,
            FDCAN_ESI_PASSIVE,
            FDCAN_BRS_OFF,
            FDCAN_CLASSIC_CAN,
            FDCAN_NO_TX_EVENTS,
            0
    };
    return txHeader;
}

static FDCAN_TxHeaderTypeDef txHeader = getTxHeader(CanFrames::feedback);
static FDCAN_TxHeaderTypeDef txHeaderNew = getTxHeader(CanFrames::feedbackNew);

static FDCAN_RxHeaderTypeDef rxHeader = {};

void init()
{
    static_assert(sizeof(RxData) == 8, "RxData size error");
    static_assert(sizeof(TxData) == 8, "TxData size error");

    static_assert(sizeof(TxDataNew) == 8, "TxDataNew size error");
    FDCAN_FilterTypeDef filter{};
    filter.IdType = FDCAN_STANDARD_ID;
    filter.FilterIndex = 0;
    filter.FilterType = FDCAN_FILTER_DUAL;
    filter.FilterConfig = FDCAN_FILTER_TO_RXFIFO0;
    filter.FilterID1 = CanFrames::request;
    filter.FilterID2 = CanFrames::request;

    rxData.enableDCDC = 1;
    rxData.systemRestart = 0;
    rxData.clearError = 0;
    rxData.enableActiveChargingLimit = 0;

    if (HAL_FDCAN_ConfigFilter(&hfdcan3, &filter) != HAL_OK) Error_Handler();
    if (HAL_FDCAN_ConfigGlobalFilter(&hfdcan3, FDCAN_REJECT, FDCAN_REJECT, FDCAN_REJECT_REMOTE, FDCAN_REJECT_REMOTE) != HAL_OK) Error_Handler();
    if (HAL_FDCAN_ActivateNotification(&hfdcan3, FDCAN_IT_RX_FIFO0_NEW_MESSAGE, 0) != HAL_OK) Error_Handler();
    if (HAL_FDCAN_Start(&hfdcan3) != HAL_OK) Error_Handler();
}

template<typename Frame>
static void generateTxData(Frame &td)
{
    td.statusCode = CanFrames::status(psData.outputABEnabled, ctrlData.refLoop.useNewFeedbackMessage,
                                      ctrlData.limitFactor, errorData.errorLevel);
    const float ratio = adcData.vCaplf / CAPARR_MAX_VOLTAGE;
    td.capEnergy = M_CLAMP(ratio * ratio * 250.0f, 0.0f, 255.0f);
    td.chassisPower = CanFrames::power(adcData.pChassislf);
    td.refereePower = CanFrames::power(adcData.pRefereelf);
    // Do not advertise extra capacitor power on a locked board.
    const uint32_t available = rxData1.refereePowerLimit +
        (sysData.outputAuthorized ? CAPARR::getMaxPowerFeedback() : 0U);
    td.chassisPowerLimit = M_MIN(available, 65535U);
}

void sendSCData()
{
    if (hfdcan3.Instance->PSR & FDCAN_PSR_BO_Msk)
    {
        hfdcan3.Instance->CCCR &= ~FDCAN_CCCR_INIT;
    }

    if(!ctrlData.refLoop.useNewFeedbackMessage)
    {
        generateTxData(txData);
        HAL_FDCAN_AddMessageToTxFifoQ(
            &hfdcan3,
            &txHeader,
            reinterpret_cast<uint8_t *>(&txData)
        );
    }
    else
    {
        generateTxData(txDataNew);
        HAL_FDCAN_AddMessageToTxFifoQ(
            &hfdcan3,
            &txHeaderNew,
            reinterpret_cast<uint8_t *>(&txDataNew)
        );
    }
}

void rxDataHandler(const RxData &rd)
{
    rxData1 = rd;

    psData.allowEnableOutput = rd.enableDCDC;
    ctrlData.refLoop.useNewFeedbackMessage = rd.useNewFeedbackMessage;

    if(!rd.enableDCDC && psData.outputABEnabled)
    {
        HRTIM::disableOutputAB();
    }
    if(rd.systemRestart)
    {
        HRTIM::disableOutputAB();
        __disable_irq();
        while (true)
            NVIC_SystemReset();
    }
    if(rd.clearError)
    {
        Protection::autoClearError();
        Protection::manualClearError();
    }
    if(rd.enableActiveChargingLimit)
    {
        ctrlData.vCapArrNormal =
            M_CLAMP(sqrtf((rd.activeChargingLimitRatio/255.0f)) * CAPARR_MAX_VOLTAGE, CAPARR_LOW_VOLTAGE, CAPARR_MAX_VOLTAGE);
    }
    else
    {
        ctrlData.vCapArrNormal = CAPARR_MAX_VOLTAGE;
    }
}
}

extern "C"
{
    void FDCAN3_IT0_IRQHandler(void)
    {
        HAL_FDCAN_IRQHandler(&hfdcan3);

        uint8_t payload[64];
        auto &header = CANcomm::rxHeader;
        while (HAL_FDCAN_GetRxFifoFillLevel(&hfdcan3, FDCAN_RX_FIFO0) != 0U)
        {
            if (HAL_FDCAN_GetRxMessage(&hfdcan3, FDCAN_RX_FIFO0, &header, payload) != HAL_OK)
                break;
            if (header.Identifier != CanFrames::request || header.DataLength != FDCAN_DLC_BYTES_8 ||
                header.IdType != FDCAN_STANDARD_ID || header.RxFrameType != FDCAN_DATA_FRAME ||
                header.FDFormat != FDCAN_CLASSIC_CAN)
                continue;

            memcpy(&rxData, payload, sizeof(rxData));
            ctrlData.refLoop.isConnected = true;
            CANcomm::rxDataHandler(rxData);
            PowerControl::updateRefereePower(rxData1, sysData.vTick);
        }
    }
}
