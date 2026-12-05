//+------------------------------------------------------------------+
//| GoldBot_RSI_BB_Recovery.mq5                                      |
//| XAUUSD M5. Tin hieu: RSI(14) <=20 & %B(BB20,2) <=0.2 -> BUY;     |
//| RSI >=80 & %B >=0.8 -> SELL (chi bar dau tien cua vung).         |
//| TP = SL = $5 (khoang gia). Lot dau 0.01. Thua -> lot lenh sau    |
//| duoc tinh de 1 lenh thang go HET lo tich luy + 1 lenh 0.01.      |
//| Thang -> ve 0.01. KHONG tran lot (InpMaxLots=0), chi bi chan     |
//| boi ky quy / volume toi da cua broker.                           |
//| CANH BAO: tin hieu khong co loi the (thang ~49%, hoa von ~51.7%).|
//| Lot gap ~2.1 lan moi lenh thua: 10 thua ~9.6 lot, 12 thua ~41 lot,|
//| ~13-14 thua lien tiep = het ky quy / chay tai khoan 100k.         |
//| CHUA bien dich/kiem thu tren MT5 that - chay DEMO truoc.         |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

input group "=== Tin hieu ==="
input int    InpRsiPeriod   = 14;
input double InpRsiLow      = 20.0;
input double InpRsiHigh     = 80.0;
input int    InpBbPeriod    = 20;
input double InpBbDev       = 2.0;
input double InpPbLow       = 0.20;     // %B <= gia tri nay
input double InpPbHigh      = 0.80;     // %B >= gia tri nay

input group "=== TP / SL (khoang gia, USD/oz) ==="
input double InpTpUsd       = 5.0;
input double InpSlUsd       = 5.0;

input group "=== Lot gap lo ==="
input double InpBaseLot     = 0.01;
input double InpMaxLots     = 0.0;      // 0 = KHONG gioi han (chi theo ky quy + volume max broker)
input double InpMarginUsePct= 90.0;     // chi mo neu ky quy can <= % free margin
input int    InpResetAfter  = 0;        // 0 = khong reset; N = bo gap lo sau N lenh thua lien tiep

input group "=== An toan ==="
input bool   InpEnabled     = true;
input double InpKillDDPct   = 0.0;      // 0 = tat. >0: dung bot neu equity giam >= % so voi dinh (equity peak)
input int    InpMaxSpreadPts= 60;
input long   InpMagic       = 20260610;
input int    InpDeviation   = 30;

CTrade   trade;
int      hRSI = INVALID_HANDLE, hBB = INVALID_HANDLE;
datetime g_lastBar = 0;
string   gvCum, gvStreak, gvPeak;

double   g_cum = 0.0;      // lo tich luy tu lan thang cuoi (so duong, USD)
int      g_streak = 0;
double   g_peak = 0.0;

//+------------------------------------------------------------------+
int OnInit()
  {
   hRSI = iRSI(_Symbol, _Period, InpRsiPeriod, PRICE_CLOSE);
   hBB  = iBands(_Symbol, _Period, InpBbPeriod, 0, InpBbDev, PRICE_CLOSE);
   if(hRSI == INVALID_HANDLE || hBB == INVALID_HANDLE) return INIT_FAILED;
   if(InpTpUsd <= 0 || InpSlUsd <= 0 || InpBaseLot <= 0) return INIT_PARAMETERS_INCORRECT;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   gvCum    = StringFormat("RECOV_%I64d_cum", InpMagic);
   gvStreak = StringFormat("RECOV_%I64d_streak", InpMagic);
   gvPeak   = StringFormat("RECOV_%I64d_peak", InpMagic);
   g_cum    = GlobalVariableCheck(gvCum)    ? GlobalVariableGet(gvCum)    : 0.0;
   g_streak = GlobalVariableCheck(gvStreak) ? (int)GlobalVariableGet(gvStreak) : 0;
   g_peak   = GlobalVariableCheck(gvPeak)   ? GlobalVariableGet(gvPeak)   : AccountInfoDouble(ACCOUNT_EQUITY);
   PrintFormat("Recovery EA: cum=%.2f streak=%d peak=%.2f", g_cum, g_streak, g_peak);
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   if(hRSI != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hBB  != INVALID_HANDLE) IndicatorRelease(hBB);
  }
void SaveState()
  {
   GlobalVariableSet(gvCum, g_cum); GlobalVariableSet(gvStreak, g_streak); GlobalVariableSet(gvPeak, g_peak);
  }
//+------------------------------------------------------------------+
// Cap nhat trang thai khi 1 lenh cua EA dong
void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong tk = t.deal;
   if(!HistoryDealSelect(tk)) return;
   if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) return;
   long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
   if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY) return;
   double pnl = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
   if(pnl > 0) { g_cum = 0; g_streak = 0; }
   else
     {
      g_cum += -pnl; g_streak++;
      if(InpResetAfter > 0 && g_streak >= InpResetAfter) { g_cum = 0; g_streak = 0; }
     }
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_peak) g_peak = eq;
   SaveState();
   PrintFormat("Lenh dong pnl=%.2f -> cum=%.2f streak=%d", pnl, g_cum, g_streak);
  }
//+------------------------------------------------------------------+
bool HasPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic) return true;
     }
   return false;
  }

// loi nhuan USD cua 1 lot khi gia chay dist (da tru spread hien tai)
double PerLot(const double dist)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0 || tv <= 0) return 0;
   return dist / ts * tv;
  }

double CalcLots(const bool isBuy)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(InpMaxLots > 0) maxL = MathMin(maxL, InpMaxLots);
   double spread = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID));
   double winPerLot = PerLot(InpTpUsd - spread);         // lai rong 1 lot khi chay TP
   if(winPerLot <= 0) return 0;
   double lots = InpBaseLot;
   if(g_cum > 0)
      lots = MathCeil((g_cum + InpBaseLot * winPerLot) / winPerLot / step) * step;
   lots = MathMax(lots, minL);
   if(lots > maxL) lots = MathFloor(maxL / step) * step;   // chi bi chan boi tran broker/tran nguoi dung
   // kiem tra ky quy
   double px = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID), margin;
   if(!OrderCalcMargin(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, px, margin)) return 0;
   double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > freeM * InpMarginUsePct / 100.0)
     {
      PrintFormat("Khong du ky quy cho %.2f lot (can %.2f, free %.2f) -> RESET gap lo, mo lot goc", lots, margin, freeM);
      g_cum = 0; g_streak = 0; SaveState();
      lots = InpBaseLot;
      if(!OrderCalcMargin(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, px, margin) || margin > freeM) return 0;
     }
   return NormalizeDouble(lots, 2);
  }
//+------------------------------------------------------------------+
void OnTick()
  {
   if(!InpEnabled) return;
   datetime cur = iTime(_Symbol, _Period, 0);
   if(cur == g_lastBar) return;
   g_lastBar = cur;

   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_peak) { g_peak = eq; SaveState(); }
   if(InpKillDDPct > 0 && eq <= g_peak * (1.0 - InpKillDDPct / 100.0))
     { Print("KILL-SWITCH: equity giam qua muc, EA dung vao lenh"); return; }

   if(HasPosition()) return;
   if((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPts) return;

   double rsi[], up[], lo[];
   ArraySetAsSeries(rsi, true); ArraySetAsSeries(up, true); ArraySetAsSeries(lo, true);
   if(CopyBuffer(hRSI, 0, 1, 2, rsi) != 2 || CopyBuffer(hBB, 1, 1, 2, up) != 2 || CopyBuffer(hBB, 2, 1, 2, lo) != 2) return;
   double c1 = iClose(_Symbol, _Period, 1), c2 = iClose(_Symbol, _Period, 2);
   double w1 = up[0] - lo[0], w2 = up[1] - lo[1];
   if(w1 <= 0 || w2 <= 0) return;
   double pb1 = (c1 - lo[0]) / w1, pb2 = (c2 - lo[1]) / w2;

   bool buyNow  = rsi[0] <= InpRsiLow  && pb1 <= InpPbLow;
   bool buyPrev = rsi[1] <= InpRsiLow  && pb2 <= InpPbLow;
   bool selNow  = rsi[0] >= InpRsiHigh && pb1 >= InpPbHigh;
   bool selPrev = rsi[1] >= InpRsiHigh && pb2 >= InpPbHigh;
   bool buy = buyNow && !buyPrev, sell = selNow && !selPrev;   // chi bar dau tien cua vung
   if(!buy && !sell) return;

   double lots = CalcLots(buy);
   if(lots <= 0) return;
   double minStop = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double sld = MathMax(InpSlUsd, minStop), tpd = MathMax(InpTpUsd, minStop);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(buy)
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.Buy(lots, _Symbol, px, NormalizeDouble(px - sld, digits), NormalizeDouble(px + tpd, digits), "RECOV"))
         PrintFormat("Buy loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   else
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.Sell(lots, _Symbol, px, NormalizeDouble(px + sld, digits), NormalizeDouble(px - tpd, digits), "RECOV"))
         PrintFormat("Sell loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   PrintFormat("Mo %s %.2f lot (cum=%.2f, streak=%d)", buy ? "BUY" : "SELL", lots, g_cum, g_streak);
  }
//+------------------------------------------------------------------+
