//+------------------------------------------------------------------+
//| GoldBot_RSI_BB_RR5.mq5                                           |
//| EA dao chieu RSI(14) 20/80 + Bollinger(20,2) cho XAUUSD.         |
//| Moi lenh co SL = k*ATR va TP = 5 x SL (1 lenh thang go 5 lenh    |
//| thua). 1 vi the, khong DCA, khong martingale, khong luoi.        |
//|                                                                  |
//| Mac dinh = cau hinh DUY NHAT duong o ca 2020-22 va 2023-25 trong |
//| backtest (M15, che do CROSS, SL 2 ATR): PF 1.15 / 1.10, ~19% thang|
//| Chi la loi the RAT nho (~0.1R/lenh, ~65 lenh/nam), chon tu 48 o   |
//| nen co the chi la nhieu. Ty le thang ~19% => chuoi thua 20-30 lenh|
//| lien tiep la binh thuong. Gan vao chart XAUUSD M15.              |
//| CHUA duoc bien dich/kiem thu tren MT5 that - thu tren DEMO truoc. |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

enum ENUM_SIGNAL_MODE { MODE_CROSS = 0, MODE_TOUCH = 1 };

input group "=== Tin hieu ==="
input int              InpRsiPeriod    = 14;
input double           InpRsiLow       = 20.0;       // RSI qua ban
input double           InpRsiHigh      = 80.0;       // RSI qua mua
input int              InpBbPeriod     = 20;
input double           InpBbDev        = 2.0;
input ENUM_SIGNAL_MODE InpMode         = MODE_CROSS; // CROSS: gia quay lai trong bang; TOUCH: gia cham/ra ngoai bang

input group "=== SL / TP ==="
input int              InpAtrPeriod    = 14;
input double           InpSlAtr        = 2.0;        // SL = k x ATR
input double           InpRewardRisk   = 5.0;        // TP = RR x SL (5 = thang 1 go 5 thua)

input group "=== Quan ly von ==="
input double           InpBaseEquity   = 500.0;      // von CO DINH dung de tinh rui ro (khong cong don lai/lo)
input double           InpRiskPct      = 1.0;        // % von co dinh rui ro moi lenh
input double           InpHardRiskPct  = 2.0;        // neu lot toi thieu vuot muc nay -> BO lenh (khong lam tron len)
input double           InpMaxLots      = 5.0;
input int              InpMaxTradesDay = 3;
input double           InpMaxDailyLossPct = 3.0;     // dung vao lenh trong ngay neu lo >= % von co dinh
input int              InpMaxSpreadPts = 60;         // bo qua khi spread > so point (vang thuong 20-40)

input group "=== Khac ==="
input bool             InpEnabled      = true;       // cong tac tat/mo EA
input int              InpStartHour    = 0;          // gio server bat dau cho phep vao lenh
input int              InpEndHour      = 24;         // gio server ket thuc (24 = ca ngay)
input long             InpMagic        = 20260605;
input int              InpDeviation    = 30;

CTrade   trade;
int      hRSI = INVALID_HANDLE, hBB = INVALID_HANDLE, hATR = INVALID_HANDLE;
datetime g_lastBar = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   hRSI = iRSI(_Symbol, _Period, InpRsiPeriod, PRICE_CLOSE);
   hBB  = iBands(_Symbol, _Period, InpBbPeriod, 0, InpBbDev, PRICE_CLOSE);
   hATR = iATR(_Symbol, _Period, InpAtrPeriod);
   if(hRSI == INVALID_HANDLE || hBB == INVALID_HANDLE || hATR == INVALID_HANDLE)
     { Print("Khong tao duoc chi bao, loi ", GetLastError()); return INIT_FAILED; }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   if(InpRewardRisk <= 0 || InpSlAtr <= 0 || InpRiskPct <= 0)
     { Print("Tham so SL/TP/rui ro khong hop le"); return INIT_PARAMETERS_INCORRECT; }
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   if(hRSI != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hBB  != INVALID_HANDLE) IndicatorRelease(hBB);
   if(hATR != INVALID_HANDLE) IndicatorRelease(hATR);
  }
//+------------------------------------------------------------------+
bool HasPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
     }
   return false;
  }

// Lai/lo da dong trong ngay + so lenh da mo trong ngay (theo magic)
void TodayStats(double &pnl, int &opened)
  {
   pnl = 0; opened = 0;
   datetime start = iTime(_Symbol, PERIOD_D1, 0);
   if(!HistorySelect(start, TimeCurrent())) return;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(e == DEAL_ENTRY_IN) opened++;
      if(e == DEAL_ENTRY_OUT || e == DEAL_ENTRY_OUT_BY)
         pnl += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
     }
  }

double CalcLots(const double slDist)
  {
   double risk = InpBaseEquity * InpRiskPct / 100.0;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickVal <= 0) tickVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0 || tickVal <= 0 || slDist <= 0) return 0;
   double lossPerLot = slDist / tickSize * tickVal;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxL = MathMin(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), InpMaxLots);
   double lots = MathFloor(risk / lossPerLot / step) * step;
   if(lots < minL)
     {
      double minRisk = minL * lossPerLot;           // rui ro that neu phai dung lot toi thieu
      if(minRisk > InpBaseEquity * InpHardRiskPct / 100.0)
        {
         PrintFormat("Bo lenh: lot toi thieu %.2f rui ro $%.2f vuot gioi han %.2f%% von co dinh", minL, minRisk, InpHardRiskPct);
         return 0;
        }
      PrintFormat("Dung lot toi thieu %.2f: rui ro that $%.2f (ngan sach $%.2f)", minL, minRisk, risk);
      lots = minL;
     }
   lots = MathMin(lots, maxL);
   return NormalizeDouble(lots, 2);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   if(!InpEnabled) return;
   datetime cur = iTime(_Symbol, _Period, 0);
   if(cur == g_lastBar) return;                 // chi xet 1 lan khi nen moi mo (dung nen da dong)
   g_lastBar = cur;

   if(HasPosition()) return;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(dt.hour < InpStartHour || dt.hour >= InpEndHour) return;
   if((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPts) return;

   double pnl; int opened;
   TodayStats(pnl, opened);
   if(opened >= InpMaxTradesDay) return;
   if(pnl <= -InpBaseEquity * InpMaxDailyLossPct / 100.0) return;

   double rsi[], up[], lo[], atr[];
   ArraySetAsSeries(rsi, true); ArraySetAsSeries(up, true); ArraySetAsSeries(lo, true); ArraySetAsSeries(atr, true);
   if(CopyBuffer(hRSI, 0, 1, 2, rsi) != 2 || CopyBuffer(hBB, 1, 1, 2, up) != 2 ||
      CopyBuffer(hBB, 2, 1, 2, lo) != 2 || CopyBuffer(hATR, 0, 1, 1, atr) != 1) return;
   double c1 = iClose(_Symbol, _Period, 1), c2 = iClose(_Symbol, _Period, 2);   // index 0 = nen 1, index 1 = nen 2

   bool buy, sell;
   if(InpMode == MODE_CROSS)
     {
      buy  = c2 < lo[1] && c1 >= lo[0] && MathMin(rsi[0], rsi[1]) <= InpRsiLow;
      sell = c2 > up[1] && c1 <= up[0] && MathMax(rsi[0], rsi[1]) >= InpRsiHigh;
     }
   else
     {
      buy  = rsi[0] <= InpRsiLow  && c1 <= lo[0];
      sell = rsi[0] >= InpRsiHigh && c1 >= up[0];
     }
   if(!buy && !sell) return;

   double slDist = InpSlAtr * atr[0];
   double minStop = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(slDist < minStop) slDist = minStop;
   double lots = CalcLots(slDist);
   if(lots <= 0) return;

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(buy)
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double sl = NormalizeDouble(px - slDist, digits), tp = NormalizeDouble(px + InpRewardRisk * slDist, digits);
      if(!trade.Buy(lots, _Symbol, px, sl, tp, "RSI_BB_RR5")) PrintFormat("Buy loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   else
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double sl = NormalizeDouble(px + slDist, digits), tp = NormalizeDouble(px - InpRewardRisk * slDist, digits);
      if(!trade.Sell(lots, _Symbol, px, sl, tp, "RSI_BB_RR5")) PrintFormat("Sell loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }
//+------------------------------------------------------------------+
