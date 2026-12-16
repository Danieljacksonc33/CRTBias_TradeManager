"""Run the MQL journal collector against deterministic broker API fixtures.

The collector's C-like subset is translated to C# and compiled with Windows'
built-in C# compiler. No MT5 terminal, account, settings, or trades are used.
"""
import os
from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "journal_native_fixture.cs"
EXE = ROOT / "journal_native_fixture.exe"
CSC = Path(os.environ["WINDIR"]) / r"Microsoft.NET\Framework64\v4.0.30319\csc.exe"


def translate(text):
    text = re.sub(r"(?m)^\s*#.*\n", "", text)
    text = re.sub(r"\bconst\s+", "", text)
    text = re.sub(r"\bdatetime\b", "long", text)
    text = re.sub(r"\bENUM_TIMEFRAMES\b", "int", text)
    text = re.sub(r"\bsealed\b", "isSealed", text)
    text = re.sub(r"\bbase\b", "baseText", text)
    text = text.replace("struct SCRTJournalLeg", "class SCRTJournalLeg")
    text = text.replace("struct SCRTJournalSnapshot", "class SCRTJournalSnapshot")
    text = text.replace("SCRTJournalLeg leg[2];",
                        "public SCRTJournalLeg[] leg = {new SCRTJournalLeg(), new SCRTJournalLeg()};")
    for typ, name in (("bool", "activated"), ("bool", "running"), ("ulong", "entryOrder"),
                      ("ulong", "positionId"), ("int", "entryDirection"),
                      ("double", "filledVolume"), ("double", "filledValue")):
        text = text.replace(f"{typ} {name}[2];", f"public {typ}[] {name} = new {typ}[2];")
    text = re.sub(r"(?m)^(\s*)(double|int|bool|string|ulong|long)\s+(\w+);",
                  r"\1public \2 \3;", text)
    text = text.replace("string fields[];", "string[] fields = null;")
    text = text.replace("SCRTJournalPosition &positions[]", "SCRTJournalPosition[] positions")
    text = text.replace("SCRTJournalPosition positions[CRT_JOURNAL_POSITIONS_MAX];",
                        "SCRTJournalPosition[] positions = new SCRTJournalPosition[CRT_JOURNAL_POSITIONS_MAX];")
    text = text.replace("SCRTJournalSnapshot s;", "SCRTJournalSnapshot s = new SCRTJournalSnapshot();")
    text = re.sub(r"\b(SCRTJournalLeg|SCRTJournalSnapshot)\s*&\s*(\w+)", r"\1 \2", text)
    text = re.sub(r"\b(int|string|double|long|bool|ulong)\s*&\s*(\w+)", r"ref \1 \2", text)
    text = re.sub(r"(?m)^(void|bool|string|int)\s+(CRT_(?:Journal|XmlBroker|XmlCloseTrade)\w*\()",
                  r"static \1 \2", text)
    text = text.replace("CRT_JournalAddPosition(positions, count,", "CRT_JournalAddPosition(positions, ref count,")
    text = text.replace("StringSubstr(comment, symbolStart, symbolEnd - symbolStart), symbol)",
                        "StringSubstr(comment, symbolStart, symbolEnd - symbolStart), ref symbol)")
    text = re.sub(r"CRT_JournalLegResult\(s\.leg\[(i|leg)\], false, rr\)",
                  r"CRT_JournalLegResult(s.leg[\1], false, ref rr)", text)
    text = text.replace("CRT_JournalIdentity(g_crtXml[idx].id, pair, tf, confirmation)",
                        "CRT_JournalIdentity(g_crtXml[idx].id, ref pair, ref tf, ref confirmation)")
    text = text.replace("CRT_JournalAccountIdentity(login, server)",
                        "CRT_JournalAccountIdentity(ref login, ref server)")
    text = text.replace("CRT_OteGateMaintenanceAcquire(symbol, token)",
                        "CRT_OteGateMaintenanceAcquire(symbol, ref token)")
    text = text.replace("CRT_JournalSealReadState(symbol, tf, confirmation, magic, alreadySealed)",
                        "CRT_JournalSealReadState(symbol, tf, confirmation, magic, ref alreadySealed)")
    text = text.replace("StringSplit(text, '|', fields)", "StringSplit(text, '|', ref fields)")
    text = text.replace("StringSplit(StringSubstr(comment, symbolEnd + 1), ':', fields)",
                        "StringSplit(StringSubstr(comment, symbolEnd + 1), ':', ref fields)")
    text = text.replace("magic, record)", "magic, ref record)")
    text = text.replace("magic, existing)", "magic, ref existing)")
    text = text.replace("CRT_TRADE_MAGIC, sealRecord)", "CRT_TRADE_MAGIC, ref sealRecord)")
    text = text.replace("int error = GetLastError();\n   bool ending = FileIsEnding(file);",
                        "int readError = GetLastError();\n   bool ending = FileIsEnding(file);")
    text = text.replace("if(error != 0 || !ending)", "if(readError != 0 || !ending)")
    text = text.replace('StringFormat("%08X%08X", a, b)', 'a.ToString("X8") + b.ToString("X8")')
    text = text.replace('StringFormat("%04X", (uint)StringGetCharacter(value, i))',
                        '((uint)StringGetCharacter(value, i)).ToString("X4")')
    return text


MOCKS = r"""
using System;
using System.Collections.Generic;
using System.Globalization;
class Fixture {
const int CRT_JOURNAL_POSITIONS_MAX=64;
const int PERIOD_MN1=49153, PERIOD_W1=32769, PERIOD_D1=16408, PERIOD_H12=16396,
 PERIOD_H8=16392, PERIOD_H6=16390, PERIOD_H4=16388, PERIOD_H3=16387,
 PERIOD_H2=16386, PERIOD_H1=16385, PERIOD_M30=30, PERIOD_M15=15, PERIOD_M5=5, PERIOD_M3=3, PERIOD_M1=1;
const int ACCOUNT_LOGIN=1, ACCOUNT_SERVER=2, ACCOUNT_MARGIN_MODE=3, ACCOUNT_MARGIN_MODE_RETAIL_HEDGING=4;
const int POSITION_IDENTIFIER=10, POSITION_MAGIC=11, POSITION_SYMBOL=12, POSITION_COMMENT=13;
const int ORDER_SYMBOL=20, ORDER_MAGIC=21, ORDER_COMMENT=22, ORDER_SL=23;
const int DEAL_SYMBOL=30, DEAL_MAGIC=31, DEAL_ENTRY=32, DEAL_ORDER=33, DEAL_POSITION_ID=34,
 DEAL_TYPE=35, DEAL_COMMENT=36, DEAL_PRICE=37, DEAL_VOLUME=38, DEAL_TIME=39;
const int DEAL_ENTRY_IN=0, DEAL_ENTRY_OUT=1, DEAL_ENTRY_OUT_BY=3, DEAL_TYPE_BUY=0, DEAL_TYPE_SELL=1;
const int CRT_TRADE_MAGIC=880011, SYMBOL_EXIST=100;
const int MQL_TESTER=1, TERMINAL_CONNECTED=2;
const int PERIOD_CURRENT=0, INVALID_HANDLE=-1, FILE_READ=1, FILE_WRITE=2, FILE_TXT=4, FILE_ANSI=8;
static Dictionary<string,string> files=new Dictionary<string,string>();
static string currentFile; static int fileError=0; static bool failWrite=false;
static void ResetLastError() { fileError=0; } static int GetLastError() { return fileError; }
static bool FileIsExist(string path) { return files.ContainsKey(path); }
static int FileOpen(string path,int flags) {
 if((flags&FILE_WRITE)!=0) { if(!files.ContainsKey(path))files[path]=""; currentFile=path; return 1; }
 if(!files.ContainsKey(path))return INVALID_HANDLE; currentFile=path; return 1; }
static long FileSize(int f) { return files[currentFile].Length; }
static uint FileWriteString(int f,string text) {
 if(failWrite) { files[currentFile]="partial"; fileError=5001; return 0; }
 files[currentFile]=text; return (uint)text.Length; }
static string FileReadString(int f) { return files[currentFile].TrimEnd('\r','\n'); }
static bool FileIsEnding(int f) { return true; } static void FileFlush(int f) {} static void FileClose(int f) {}
class SCRTXmlTrade {
 public bool used=true, brokerUncertain, hitTp, failed, brokerEvidenceKnown;
 public string id="",outcome="open",comment="",brokerAccount="",brokerSymbol="";
 public int brokerMask; public long closedTime;
 public ulong brokerPos1, brokerOrder1, brokerPos2, brokerOrder2;
}
static SCRTXmlTrade[] g_crtXml = new SCRTXmlTrade[1];
static int g_crtXmlCount=1, g_crtXmlTotalClosed=0, g_crtXmlClosedSinceSummary=0;
static bool CRT_XmlIsLiveOutcome(string s) { return s=="open" || s.StartsWith("M1A SL"); }
static void CRT_XmlMirrorSheet(SCRTXmlTrade t) {}
static bool CRT_XmlRewrite() { CRT_XmlBrokerRefreshAll(); return true; }
static void CRT_XmlMaybeSummary() {}
static string CRT_ChartSymbolSuffix() { return ".x"; }
static bool SymbolInfoInteger(string symbol,int property) { return symbol=="EURUSD.x"; }
class D { public ulong order, pos; public long magic, entry, type; public double price, volume; public string symbol="EURUSD.x", comment=""; }
class O { public ulong ticket; public long magic=880011; public string symbol="EURUSD.x", comment; public double sl; }
class P { public ulong ticket, id; public long magic=880011; public string symbol="EURUSD.x", comment; }
static List<D> deals=new List<D>(); static List<O> orders=new List<O>(); static List<P> open=new List<P>();
static List<O> pending=new List<O>(); static O selectedOrder;
static P selected; static bool historyOk=true, connected=true, tester=false;
static bool InpCrtJournalAutoSealExclusive=false, gateAvailable=true, gateHeld=false,
 openOnAcquire=false, changeOnAcquire=false;
static bool CRT_OteGateMaintenanceAcquire(string symbol,ref double token) {
 if(!gateAvailable)return false; gateHeld=true; token=42;
 if(openOnAcquire)open.Add(new P {ticket=602,id=502,comment=orders[1].comment});
 if(changeOnAcquire)deals[0].price=101;
 return true;
}
static bool CRT_OteGateMaintenanceRelease(double token) { gateHeld=false; return true; }
static void Print(string text) {}
static long accountMode=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING, testLogin=12345;
static string testServer="TestServer";
static bool MQLInfoInteger(int p) { return tester; } static bool TerminalInfoInteger(int p) { return connected; }
static long AccountInfoInteger(int p) { return p==ACCOUNT_MARGIN_MODE ? accountMode : testLogin; }
static string AccountInfoString(int p) { return testServer; }
static int PositionsTotal() { return open.Count; }
static ulong PositionGetTicket(int i) { return open[i].ticket; }
static bool PositionSelectByTicket(ulong t) { selected=open.Find(p=>p.ticket==t); return selected!=null; }
static long PositionGetInteger(int p) { return p==POSITION_MAGIC ? selected.magic : (long)selected.id; }
static string PositionGetString(int p) { return p==POSITION_SYMBOL ? selected.symbol : selected.comment; }
static int OrdersTotal() { return pending.Count; } static ulong OrderGetTicket(int i) { return pending[i].ticket; }
static bool OrderSelect(ulong t) { selectedOrder=pending.Find(o=>o.ticket==t); return selectedOrder!=null; }
static long OrderGetInteger(int p) { return selectedOrder.magic; }
static string OrderGetString(int p) { return p==ORDER_SYMBOL?selectedOrder.symbol:selectedOrder.comment; }
static bool HistorySelect(long a,long b) { return historyOk; }
static int HistoryDealsTotal() { return deals.Count; } static ulong HistoryDealGetTicket(int i) { return (ulong)(i+1); }
static long HistoryDealGetInteger(ulong t,int p) {
 D d=deals[(int)t-1]; if(p==DEAL_ORDER)return (long)d.order; if(p==DEAL_POSITION_ID)return (long)d.pos;
 if(p==DEAL_MAGIC)return d.magic; if(p==DEAL_ENTRY)return d.entry;
 if(p==DEAL_TIME)return 1767232800; return d.type; }
static string HistoryDealGetString(ulong t,int p) { D d=deals[(int)t-1]; return p==DEAL_SYMBOL?d.symbol:d.comment; }
static double HistoryDealGetDouble(ulong t,int p) { D d=deals[(int)t-1]; return p==DEAL_PRICE?d.price:d.volume; }
static O FindOrder(ulong t) { return orders.Find(o=>o.ticket==t); }
static long HistoryOrderGetInteger(ulong t,int p) { O o=FindOrder(t); return o==null?0:o.magic; }
static string HistoryOrderGetString(ulong t,int p) { O o=FindOrder(t); return o==null?"":(p==ORDER_SYMBOL?o.symbol:o.comment); }
static double HistoryOrderGetDouble(ulong t,int p) { O o=FindOrder(t); return o==null?0:o.sl; }
static long TimeCurrent() { return 1767312000; }
static bool MathIsValidNumber(double n) { return !double.IsNaN(n) && !double.IsInfinity(n); }
static double MathAbs(double n) { return Math.Abs(n); } static double MathMax(double a,double b) { return Math.Max(a,b); }
static int StringLen(string s) { return s.Length; } static ushort StringGetCharacter(string s,int i) { return s[i]; }
static int StringFind(string s,string what,int from=0) { return s.IndexOf(what,from,StringComparison.Ordinal); }
static string StringSubstr(string s,int from,int n=-1) { return n<0?s.Substring(from):s.Substring(from,Math.Min(n,s.Length-from)); }
static long StringToInteger(string s) { long n; return long.TryParse(s,out n)?n:0; }
static string IntegerToString(long n) { return n.ToString(CultureInfo.InvariantCulture); }
static string ShortToString(ushort n) { return ((char)n).ToString(); }
static string DoubleToString(double n,int d) { return n.ToString("F"+d,CultureInfo.InvariantCulture); }
static int StringSplit(string s,ushort delimiter,ref string[] parts) { parts=s.Split((char)delimiter); return parts.Length; }
"""

TESTS = r"""
static void Check(bool ok,string name) { if(!ok) throw new Exception(name); }
static void Add(ulong o,ulong p,long magic,long entry,long type,double price,double volume) {
 deals.Add(new D {order=o,pos=p,magic=magic,entry=entry,type=type,price=price,volume=volume}); }
static void RestoreJournal(string saved,long setup) {
 int mask=0; string symbol="";
 string account=CRT_JournalMarkerAccount(saved,ref mask,ref symbol);
 ulong p1=0,o1=0,p2=0,o2=0;
 bool known=CRT_JournalMarkerEvidence(saved,mask,ref p1,ref o1,ref p2,ref o2);
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment=saved,
  brokerAccount=account,brokerSymbol=symbol,brokerMask=mask,brokerEvidenceKnown=known,
  brokerPos1=p1,brokerOrder1=o1,brokerPos2=p2,brokerOrder2=o2};
}
static void Main() {
 long setup=1767225600; string suffix="|16388|"+setup;
 orders.Add(new O {ticket=101,comment="CRT OTE"+suffix,sl=90});
 orders.Add(new O {ticket=102,comment="CRT OTE2"+suffix,sl=90});
 Add(101,501,880011,0,0,100,1); Add(102,502,880011,0,0,100,1);
 Add(201,501,0,1,1,120,1); Add(202,502,0,1,1,130,1);
 SCRTJournalSnapshot s=new SCRTJournalSnapshot(), restart=new SCRTJournalSnapshot();
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(s.activated[0]&&s.activated[1]&&!s.running[0]&&!s.running[1],"both closed");
 Check(CRT_JournalDescribe(s,true).Contains("OTE1:2RR + OTE2:3RR = 5RR"),"2+3");
 Check(CRT_JournalDescribe(s).Contains("total unavailable"),"unsealed");
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,restart);
 Check(CRT_JournalDescribe(s)==CRT_JournalDescribe(restart),"restart");
 deals[2].price=90; CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(CRT_JournalDescribe(s,true).Contains("OTE1:-1RR + OTE2:3RR = 2RR"),"signed combined loss");
 deals[2].price=120; CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 bool isSealed=true;
 Check(CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&!isSealed,
       "initially unsealed");
 Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,false,true,501,502),
       "seal requires fence");
 Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,false,501,502),
       "seal requires drained requests");
 Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,999),
       "seal requires exact broker position identifiers");
 Check(!CRT_JournalTryAutoSeal("EURUSD.x",PERIOD_H4,setup,880011,false,s),"auto seal requires attestation");
 gateAvailable=false;
 Check(!CRT_JournalTryAutoSeal("EURUSD.x",PERIOD_H4,setup,880011,true,s)&&files.Count==0,
       "in-flight request prevents maintenance lock");
 gateAvailable=true; openOnAcquire=true;
 Check(!CRT_JournalTryAutoSeal("EURUSD.x",PERIOD_H4,setup,880011,true,s)&&files.Count==0&&!gateHeld,
       "broker rechecked under maintenance lock");
 openOnAcquire=false; open.Clear();
 changeOnAcquire=true;
 Check(!CRT_JournalTryAutoSeal("EURUSD.x",PERIOD_H4,setup,880011,true,s)&&files.Count==0&&!gateHeld,
       "changed entry evidence under maintenance lock cannot seal");
 changeOnAcquire=false; deals[0].price=100;
 deals.RemoveAt(3); open.Add(new P {ticket=602,id=502,comment="broker changed"});
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(s.running[1]&&CRT_JournalDescribe(s).Contains("OTE2 Running"),"open by position id");
 Check(!CRT_JournalDescribe(s,true).Contains(" = "),"no running total");
 Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,502),
       "open position cannot be sealed");
 historyOk=false; open[0].comment="CRT OTE2"+suffix;
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(s.running[1]&&CRT_JournalDescribe(s).Contains("unavailable"),"history unavailable");
 connected=false; CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(!s.running[1]&&s.ambiguous,"disconnected cached position");
 connected=true;
 historyOk=true; open.Clear(); deals.Clear();
 Add(101,501,880011,0,0,100,1); Add(101,501,880011,0,0,104,3);
 Add(201,501,0,1,1,113,1);
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(CRT_JournalDescribe(s).Contains("status unavailable"),"partial close");
 Add(202,501,0,1,1,123,3);
 CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 double rr=0; Check(CRT_JournalLegResult(s.leg[0],false,ref rr)&&Math.Abs(rr-17.5/13)<1e-8,"VWAP");
 Check(CRT_JournalDescribe(s).Contains("OTE2 not observed"),"missing second");
 pending.Add(orders[1]); CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(s.pending&&!CRT_JournalDescribe(s,true).Contains(" = "),"pending order"); pending.Clear();
 orders[0].sl=0; CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(CRT_JournalDescribe(s).Contains("original stop"),"missing stop");
 accountMode=0; CRT_JournalInspect("EURUSD.x",PERIOD_H4,setup,880011,s);
 Check(CRT_JournalDescribe(s).Contains("identity"),"netting");
 SCRTJournalLeg sell=new SCRTJournalLeg(); CRT_JournalLegInit(sell);
 CRT_JournalLegEntry(sell,100,1,110,-1); CRT_JournalLegExit(sell,105,1);
 Check(CRT_JournalLegResult(sell,false,ref rr)&&Math.Abs(rr+0.5)<1e-8,"negative sell");
 string pair="",symbol=""; int tf=0,mask=0; long when=0;
 Check(CRT_JournalIdentity("EUR_USD_4hr_"+setup,ref pair,ref tf,ref when)&&pair=="EUR_USD"&&tf==PERIOD_H4&&when==setup,"setup identity");
 string marker="note [CRT-BROKER-v1:0123456789ABCDEF:3:"+CRT_JournalHex("EURUSD.x")+":x]";
 Check(CRT_JournalMarkerAccount(marker,ref mask,ref symbol)=="0123456789ABCDEF"&&mask==3&&symbol=="EURUSD.x","marker restart");
 Check(CRT_JournalCommentOtherSetup("CRT OTE2|16388|"+(setup+1),PERIOD_H4,setup),
       "other setup recognised");
 Check(!CRT_JournalCommentOtherSetup("CRT OTE2|16388|broken",PERIOD_H4,setup),
       "unknown setup fails closed");
 accountMode=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING; orders[0].sl=90; deals.Clear();
 Add(101,501,880011,0,0,100,1); Add(102,502,880011,0,0,100,1);
 Add(201,501,0,1,1,120,1); open.Add(new P {ticket=602,id=502,comment="CRT OTE2"+suffix});
 string account=CRT_JournalAccountKey();
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment="original note",
   brokerAccount=account,brokerSymbol="EURUSD.x",brokerEvidenceKnown=true};
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].comment.Contains("original note")&&g_crtXml[0].comment.Contains("OTE2 Running"),"journal running update");
 Check(g_crtXml[0].brokerMask==3&&g_crtXml[0].outcome=="open","activated masks");
 CRT_XmlCloseTrade(0,"TP Hit - 6RR","chart touched target");
 Check(g_crtXml[0].outcome=="open"&&g_crtXml[0].comment.Contains("OTE2 Running"),
       "chart touch cannot close broker position");
 string saved=g_crtXml[0].comment; mask=0; symbol="";
 string savedAccount=CRT_JournalMarkerAccount(saved,ref mask,ref symbol);
 ulong pos1=0, order1=0, pos2=0, order2=0;
 bool known=CRT_JournalMarkerEvidence(saved,mask,ref pos1,ref order1,ref pos2,ref order2);
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment=saved,
   brokerAccount=savedAccount,brokerSymbol=symbol,brokerMask=mask,brokerEvidenceKnown=known,
   brokerPos1=pos1,brokerOrder1=order1,brokerPos2=pos2,brokerOrder2=order2};
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].comment.Contains("OTE2 Running")&&g_crtXml[0].brokerMask==3,"journal restart");
 g_crtXml[0].outcome="TP Hit - 6RR"; g_crtXml[0].closedTime=100; g_crtXmlTotalClosed=1;
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].outcome=="open"&&g_crtXml[0].closedTime==0&&g_crtXmlTotalClosed==0,"virtual close repaired");
 open.Clear(); Add(202,502,0,1,1,130,1);
 InpCrtJournalAutoSealExclusive=true;
 D oldEntry=deals[0], oldExit=deals[2];
 deals.RemoveAt(2); deals.RemoveAt(0); RestoreJournal(saved,setup);
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].brokerUncertain&&files.Count==0&&!g_crtXml[0].comment.Contains(" = "),
       "restart with missing previously observed leg cannot seal");
 deals.Insert(0,oldEntry); deals.Insert(2,oldExit);
 deals[0].pos=777; deals[2].pos=777; RestoreJournal(saved,setup);
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].brokerUncertain&&files.Count==0&&!g_crtXml[0].comment.Contains(" = "),
       "restart with changed position identity cannot seal");
 deals[0].pos=501; deals[2].pos=501;
 orders.Add(new O {ticket=103,comment="CRT OTE"+suffix,sl=90});
 deals[0].order=103; RestoreJournal(saved,setup); CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].brokerUncertain&&files.Count==0&&!g_crtXml[0].comment.Contains(" = "),
       "restart with changed order identity cannot seal");
 deals[0].order=101; orders.RemoveAt(2);
 string oldMarker="note [CRT-BROKER-v1:"+account+":3:"+CRT_JournalHex("EURUSD.x")+":running]";
 RestoreJournal(oldMarker,setup); CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].brokerUncertain&&files.Count==0&&!g_crtXml[0].comment.Contains(" = "),
       "legacy activated marker cannot be retroactively sealed");
 RestoreJournal(saved,setup); InpCrtJournalAutoSealExclusive=false;
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].comment.Contains("OTE1:2RR + OTE2:3RR")&&
       g_crtXml[0].comment.Contains("total unavailable")&&!g_crtXml[0].comment.Contains(" = "),
       "closed broker legs require lifecycle witness");
 InpCrtJournalAutoSealExclusive=true; gateAvailable=false;
 CRT_XmlBrokerRefreshOne(0);
 Check(!g_crtXml[0].comment.Contains(" = "),"busy maintenance gate withholds total");
 gateAvailable=true; CRT_XmlBrokerRefreshOne(0);
 Check(CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,502),
       "automatic seal persists idempotently");
 Check(CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&isSealed,
       "read persisted seal across charts");
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].outcome=="Broker closed"&&g_crtXml[0].closedTime==1767232800&&
       g_crtXml[0].comment.Contains("OTE1:2RR + OTE2:3RR = 5RR"),"sealed broker total");
 Check(!CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880013,ref isSealed)&&isSealed,
       "different EA magic fails closed");
 saved=g_crtXml[0].comment; mask=0; symbol="";
 savedAccount=CRT_JournalMarkerAccount(saved,ref mask,ref symbol);
 known=CRT_JournalMarkerEvidence(saved,mask,ref pos1,ref order1,ref pos2,ref order2);
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment=saved,outcome="Broker closed",
   brokerAccount=savedAccount,brokerSymbol=symbol,brokerMask=mask,closedTime=1767232800,
   brokerEvidenceKnown=known,brokerPos1=pos1,brokerOrder1=order1,brokerPos2=pos2,brokerOrder2=order2};
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].outcome=="Broker closed"&&g_crtXml[0].comment.Contains(" = 5RR"),
       "seal and result survive restart");
 string sealPath=CRT_JournalSealPath("EURUSD.x",PERIOD_H4,setup,880011);
 string originalSeal=files[sealPath]; files[sealPath]="partial";
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].outcome=="open"&&!g_crtXml[0].comment.Contains(" = ")&&g_crtXml[0].brokerUncertain,
       "corrupt seal suppresses total");
 Check(!CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&isSealed,
       "corrupt seal blocks entry");
 files[sealPath]=originalSeal; deals[0].price=101;
 CRT_XmlBrokerRefreshOne(0);
 Check(!g_crtXml[0].comment.Contains(" = ")&&g_crtXml[0].brokerUncertain,
       "changed entry history mismatches seal");
 deals[0].price=100; CRT_XmlBrokerRefreshOne(0);
 historyOk=false; CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].brokerUncertain&&g_crtXml[0].comment.Contains("unavailable"),"lost broker history");
 historyOk=true; g_crtXml[0].brokerAccount="OTHERACCOUNTKEY1"; string unchanged=g_crtXml[0].comment;
 CRT_XmlBrokerRefreshOne(0); Check(g_crtXml[0].comment==unchanged,"other account history untouched");
 files.Clear(); deals.Clear(); open.Clear();
 Add(101,501,880011,0,0,100,1); Add(201,501,0,1,1,120,1);
 Check(CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,0),
       "seal single filled leg");
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment="single leg",
   brokerAccount=account,brokerSymbol="EURUSD.x",brokerEvidenceKnown=true};
 CRT_XmlBrokerRefreshOne(0);
 Check(g_crtXml[0].comment.Contains("OTE2 not observed")&&g_crtXml[0].comment.Contains("OTE1:2RR = 2RR"),
       "unfilled second leg not fabricated");
 files.Clear(); failWrite=true;
 Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,0)&&
       !CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&isSealed,
       "partial write blocks entry"); failWrite=false; files.Clear();
 deals.Clear(); open.Clear();
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment="initial note",
   brokerAccount=account,brokerSymbol="EURUSD.x",brokerEvidenceKnown=true};
 CRT_XmlCloseTrade(0,"TP Hit","chart touched target");
 Check(g_crtXml[0].outcome=="TP Hit"&&g_crtXml[0].comment.Contains("not a broker result")&&
       g_crtXml[0].comment.Contains("no broker fills observed"),"virtual-only setup remains distinct");
 g_crtXml[0]=new SCRTXmlTrade {id="EURUSD_4hr_"+setup,comment="initial note",
   brokerAccount=account,brokerSymbol="EURUSD.x",brokerEvidenceKnown=true};
 pending.Add(orders[1]); CRT_XmlCloseTrade(0,"TP Hit","chart touched target");
 Check(g_crtXml[0].outcome=="open"&&g_crtXml[0].comment.Contains("order pending"),
       "pending order blocks chart close");
 pending.Clear(); files.Clear(); testLogin=0; testServer=""; tester=false;
 Check(CRT_JournalAccountKey()==""&&
       !CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&isSealed,
       "missing live account identity blocks");
 tester=true;
 Check(CRT_JournalAccountKey()!=""&&
       CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&!isSealed,
       "tester account fallback permits absent seal");
 Add(101,501,880011,0,0,100,1); Add(201,501,0,1,1,120,1);
 Check(CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x",PERIOD_H4,setup,880011,true,true,501,0)&&
       CRT_JournalSealReadState("EURUSD.x",PERIOD_H4,setup,880011,ref isSealed)&&isSealed,
       "tester fallback persists seal");
 Console.WriteLine("All mocked broker journal cases passed.");
}
}
"""


def main():
    if not CSC.exists():
        raise SystemExit(f"Windows C# compiler not found: {CSC}")
    mql = (ROOT / "Include" / "CRT_JournalLegMath.mqh").read_text(encoding="utf-8")
    mql += (ROOT / "Include" / "CRT_JournalBroker.mqh").read_text(encoding="utf-8")
    mql += (ROOT / "Include" / "CRT_JournalSeal.mqh").read_text(encoding="utf-8")
    mql += (ROOT / "Include" / "CRT_JournalAutoSeal.mqh").read_text(encoding="utf-8")
    mql += (ROOT / "Include" / "CRT_JournalXmlIntegration.mqh").read_text(encoding="utf-8")
    close_functions = []
    for name in ("CRT_XmlLog.mqh", "Sandbox_CRT_XmlLog.mqh"):
        journal = (ROOT / "Include" / name).read_text(encoding="utf-8-sig")
        start = journal.index("void CRT_XmlCloseTrade(")
        opening = journal.index("{", start)
        depth = 1
        end = opening + 1
        while depth:
            depth += (journal[end] == "{") - (journal[end] == "}")
            end += 1
        close_functions.append(journal[start:end])
    if close_functions[0] != close_functions[1]:
        raise SystemExit("Manager and Sandbox journal close guards differ")
    mql += close_functions[0]
    if SOURCE.exists() or EXE.exists():
        raise SystemExit("Refusing to overwrite journal_native_fixture files")
    try:
        SOURCE.write_text(MOCKS + translate(mql) + TESTS, encoding="utf-8")
        env = dict(os.environ, TEMP=str(ROOT), TMP=str(ROOT))
        subprocess.run([str(CSC), "/nologo", f"/out:{EXE}", str(SOURCE)],
                       cwd=ROOT, env=env, check=True)
        subprocess.run([str(EXE)], cwd=ROOT, env=env, check=True)
    finally:
        SOURCE.unlink(missing_ok=True)
        EXE.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
