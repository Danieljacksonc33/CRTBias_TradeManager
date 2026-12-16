#ifndef CRT_JOURNAL_AUTO_SEAL_MQH
#define CRT_JOURNAL_AUTO_SEAL_MQH

#include "CRT_OteGate.mqh"
#include "CRT_JournalSeal.mqh"

// OTE1 requires a live OTE2, and the gate prevents a filled OTE2 reopening.
// The caller must attest that all account senders honor that gate and seal.
bool CRT_JournalTryAutoSeal(const string symbol, const ENUM_TIMEFRAMES tf,
                            const datetime confirmation, const long magic,
                            const bool everySenderFenced,
                            const SCRTJournalSnapshot &observed)
{
   if(!everySenderFenced || !observed.historyReady || observed.ambiguous ||
      observed.pending || observed.running[0] || observed.running[1] ||
      !observed.activated[1] || observed.positionId[1] == 0 ||
      observed.lastExitTime < confirmation)
      return(false);
   for(int i = 0; i < 2; i++)
   {
      if(!observed.activated[i])
         continue;
      const double tolerance = MathMax(1e-10, observed.filledVolume[i] * 1e-8);
      if(observed.positionId[i] == 0 || observed.entryOrder[i] == 0 ||
         observed.filledVolume[i] <= 0.0 ||
         MathAbs(observed.filledVolume[i] - observed.leg[i].exitVolume) > tolerance)
         return(false);
   }
   bool alreadySealed = true;
   if(!CRT_JournalSealReadState(symbol, tf, confirmation, magic, alreadySealed) ||
      alreadySealed)
      return(false);
   double token = 0.0;
   if(!CRT_OteGateMaintenanceAcquire(symbol, token))
      return(false);
   // Maintenance ownership proves that no cooperating gate request is in
   // flight; the seal API re-reads broker state while the gate is still held.
   const bool persisted = CRT_JournalSealSetupUnderExclusiveGate(
      symbol, tf, confirmation, magic, true, true,
      observed.positionId[0], observed.positionId[1],
      CRT_JournalSealRecord(symbol, tf, confirmation, magic, observed));
   if(!CRT_OteGateMaintenanceRelease(token))
      Print("CRT journal: maintenance release failed; entry gate remains locked.");
   return(persisted);
}

#endif
