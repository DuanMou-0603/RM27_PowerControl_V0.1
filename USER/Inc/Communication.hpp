#pragma once
#include "CanFrames.hpp"
extern RxData rxData;
extern RxData rxData1;
extern TxData txData;
extern TxDataNew txDataNew;

namespace CANcomm
{
    void init();

    void sendSCData();

    void rxDataHandler(const RxData &rd);

}  // namespace Communication
