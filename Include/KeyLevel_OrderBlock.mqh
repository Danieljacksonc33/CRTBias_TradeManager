//+------------------------------------------------------------------+
//| KeyLevel_OrderBlock.mqh                                          |
//| Transcript does NOT define OB mathematics.                       |
//| Detector returns INVALID (no proprietary invention).             |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_ORDERBLOCK_MQH
#define KEYLEVEL_ORDERBLOCK_MQH

#include "KeyLevel_FVG.mqh" // SCRTKeyLevelSet

void KeyLevel_OrderBlock_Detect(SCRTKeyLevelSet &set)
{
   // No transcript-precise math → add nothing (INVALID / no key level).
   return;
}

#endif
