//+------------------------------------------------------------------+
//| GoldBot_Straddle_Trail.mq5  (XAUUSD M1)                          |
//| Dat BUY STOP + SELL STOP cach gia 1.0; khop 1 ben thi xoa ben    |
//| kia; SL 3.0; lai 1.0 gia thi doi SL bam gia (trailing). Lot co dinh, khong   |
//| DCA, khong gap lot. Thong so do tu video, KHONG phai code goc.   |
//| Ket qua phu thuoc RAT MANH vao spread/truot gia. CHUA bien dich  |
//| tren MT5 - backtest "Every tick based on real ticks" roi DEMO.   |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

input group "=== Lenh cho (khoang GIA) ==="
input double InpLot          = 0.01;
input double InpDistGia      = 1.00;   // BUY STOP / SELL STOP cach gia hien tai bao nhieu GIA
input double InpSlGia        = 3.00;   // SL ban dau (GIA)
input double InpTpGia        = 0.0;    // TP (GIA), 0 = khong TP, chi thoat bang trailing
input int    InpRefreshSec   = 10;     // sau bao nhieu giay chua khop thi dat lai quanh gia moi

input group "=== Doi SL (trailing, GIA) ==="
input double InpTrailStartGia = 1.00;  // lai bao nhieu GIA thi bat dau doi SL
input double InpTrailDistGia  = 0.30;  // SL cach gia hien tai bao nhieu GIA
input double InpTrailStepGia  = 0.02;  // chi doi khi SL tot them it nhat bay nhieu
input double InpLockGia       = 0.12;  // chi doi SL khi khoa duoc it nhat bay nhieu GIA lai (du tra commission; 0.11 USD/0.01 lot = 0.11 gia; 0 = tat)

input group "=== An toan ==="
input bool   InpEnabled        = true;
input double InpMaxSpreadGia   = 0.25;  // spread lon hon thi khong dat lenh
input int    InpStartHour      = 0;     // gio server bat dau (0-23)
input int    InpEndHour        = 24;    // gio server ket thuc (1-24)
input double InpMaxDailyLoss   = 20.0;  // lo trong ngay qua so USD nay thi nghi den ngay mai (0 = tat)
input int    InpPauseAfterLoss = 5;     // thua lien tiep N lenh thi tam nghi (0 = tat)
input int    InpPauseMinutes   = 30;
input long   InpMagic          = 20261231;
input int    InpDeviation      = 20;
input int    InpPanelFont      = 13;

CTrade   trade;
const string PFX = "STRD_";
int      g_digits = 2;
double   g_day = 0, g_total = 0;
int      g_win = 0, g_loss = 0, g_lossRun = 0, g_maxLossRun = 0;
datetime g_pauseUntil = 0, g_lastPlace = 0, g_dayStart = 0, g_retryAt = 0;
string   g_status = "";

//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpLot <= 0 || InpDistGia <= 0 || InpSlGia <= 0 || InpTrailDistGia <= 0 || InpTrailStartGia < 0)
     { Print("SAI INPUTS: InpLot, InpDistGia, InpSlGia, InpTrailDistGia phai > 0"); return INIT_PARAMETERS_INCORRECT; }
   g_digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   trade.SetTypeFillingBySymbol(_Symbol);
   // hien khung gia nhu trong MT5: duong BUY STOP / SELL STOP / gia vao / SL, kem duong Ask
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, true);
   ChartSetInteger(0, CHART_SHOW_ASK_LINE, true);
   ChartSetInteger(0, CHART_SHIFT, true);       // chua khoang trong ben phai de doc nhan
   ChartRedraw();
   LoadStats();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   DeletePendings();        // khong de lenh cho mo coi khi tat EA
   ObjectsDeleteAll(0, PFX);
  }

double Price(const double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts > 0) return NormalizeDouble(MathRound(p / ts) * ts, g_digits);
   return NormalizeDouble(p, g_digits);
  }

double MinStop()
  {
   return MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
  }

// Tinh thong ke tu lich su (ca phi commission cua deal vao)
void LoadStats()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d); d.hour = 0; d.min = 0; d.sec = 0;
   g_dayStart = StructToTime(d);
   g_day = 0; g_total = 0; g_win = 0; g_loss = 0; g_lossRun = 0; g_maxLossRun = 0;
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   datetime lastLossTime = 0;
   long ids[]; double inCost[];          // vi the chua dong: id + commission luc vao
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      double comm = HistoryDealGetDouble(tk, DEAL_COMMISSION);
      double pnl = HistoryDealGetDouble(tk, DEAL_PROFIT) + comm + HistoryDealGetDouble(tk, DEAL_SWAP);
      datetime t = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
      g_total += pnl;
      if(t >= g_dayStart) g_day += pnl;
      long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
      long pid = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      int n = ArraySize(ids);
      if(e == DEAL_ENTRY_IN)
        { ArrayResize(ids, n + 1, 16); ArrayResize(inCost, n + 1, 16); ids[n] = pid; inCost[n] = comm; continue; }
      if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY) continue;
      for(int k = n - 1; k >= 0; k--)    // cong commission luc vao -> thang/thua tinh SAU PHI
         if(ids[k] == pid)
           {
            pnl += inCost[k];
            ids[k] = ids[n - 1]; inCost[k] = inCost[n - 1];
            ArrayResize(ids, n - 1, 16); ArrayResize(inCost, n - 1, 16);
            break;
           }
      if(pnl > 0) { g_win++; g_lossRun = 0; }
      else
        {
         g_loss++; g_lossRun++; lastLossTime = t;
         if(g_lossRun > g_maxLossRun) g_maxLossRun = g_lossRun;
        }
     }
   // tam nghi sau N lenh thua lien tiep
   if(InpPauseAfterLoss > 0 && g_lossRun > 0 && g_lossRun % InpPauseAfterLoss == 0)
      g_pauseUntil = lastLossTime + InpPauseMinutes * 60;
  }

void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(t.deal)) return;
   if(HistoryDealGetInteger(t.deal, DEAL_MAGIC) != InpMagic || HistoryDealGetString(t.deal, DEAL_SYMBOL) != _Symbol) return;
   LoadStats();
   g_lastPlace = 0;      // dong lenh xong dat cap moi ngay
  }

// Doi SL bam gia cho moi lenh dang mo; tra ve so lenh
int Trail()
  {
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      cnt++;
      int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double px = SymbolInfoDouble(_Symbol, dir > 0 ? SYMBOL_BID : SYMBOL_ASK);   // gia se dong lenh
      // chua co SL (vd mat khi khop) -> dat ngay; da vuot muc lo thi cat
      if(sl == 0)
        {
         if(dir * (open - px) >= InpSlGia) { trade.PositionClose(tk); continue; }
         trade.PositionModify(tk, Price(open - dir * InpSlGia), tp);
         continue;
        }
      if(dir * (px - open) < InpTrailStartGia) continue;
      double newSl = Price(px - dir * MathMax(InpTrailDistGia, MinStop()));
      if(dir * (newSl - open) < InpLockGia) continue;      // chua du tra phi thi giu SL cu
      if(dir * (newSl - sl) < MathMax(InpTrailStepGia, _Point)) continue;
      if(!trade.PositionModify(tk, newSl, tp))
         PrintFormat("Doi SL loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   return cnt;
  }

ulong FindPending(const ENUM_ORDER_TYPE type)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic && OrderGetInteger(ORDER_TYPE) == type) return tk;
     }
   return 0;
  }

void DeletePendings()
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic) trade.OrderDelete(tk);
     }
  }

// Ly do khong duoc dat lenh; "" = duoc
string Blocked()
  {
   if(!InpEnabled) return "EA dang TAT";
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   bool inHours = InpStartHour < InpEndHour ? (d.hour >= InpStartHour && d.hour < InpEndHour) : (d.hour >= InpStartHour || d.hour < InpEndHour);
   if(!inHours) return "Ngoai gio giao dich";
   if(InpMaxDailyLoss > 0 && g_day <= -InpMaxDailyLoss) return "Cham muc LO NGAY - nghi den ngay mai";
   if(TimeCurrent() < g_pauseUntil) return "Tam nghi sau chuoi thua den " + TimeToString(g_pauseUntil, TIME_MINUTES);
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(spread > InpMaxSpreadGia) return StringFormat("Spread %.2f > %.2f", spread, InpMaxSpreadGia);
   return "";
  }

void PlacePendings()
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double dist = MathMax(InpDistGia, MinStop() + _Point);
   ulong b = FindPending(ORDER_TYPE_BUY_STOP), s = FindPending(ORDER_TYPE_SELL_STOP);
   bool refresh = TimeCurrent() - g_lastPlace >= InpRefreshSec;
   if(b != 0 && s != 0 && !refresh) return;
   if(TimeCurrent() < g_retryAt) return;
   double bp = Price(ask + dist), sp = Price(bid - dist);
   double bsl = Price(bp - InpSlGia), ssl = Price(sp + InpSlGia);
   double btp = InpTpGia > 0 ? Price(bp + InpTpGia) : 0, stp = InpTpGia > 0 ? Price(sp - InpTpGia) : 0;
   bool ok = true;
   if(b == 0) ok = trade.BuyStop(InpLot, bp, _Symbol, bsl, btp, ORDER_TIME_GTC, 0, "STRADDLE") && ok;
   else if(refresh && OrderSelect(b) && MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - bp) > InpTrailStepGia)
      ok = trade.OrderModify(b, bp, bsl, btp, ORDER_TIME_GTC, 0) && ok;
   if(s == 0) ok = trade.SellStop(InpLot, sp, _Symbol, ssl, stp, ORDER_TIME_GTC, 0, "STRADDLE") && ok;
   else if(refresh && OrderSelect(s) && MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - sp) > InpTrailStepGia)
      ok = trade.OrderModify(s, sp, ssl, stp, ORDER_TIME_GTC, 0) && ok;
   if(refresh) g_lastPlace = TimeCurrent();
   if(!ok)
     {
      PrintFormat("Dat lenh cho loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
      g_retryAt = TimeCurrent() + 5;
     }
  }

void Row(const int r, const string text, const color clr)
  {
   string nm = PFX + (string)r;
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 14);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 30 + r * (InpPanelFont * 2 + 2));
      ObjectSetString(0, nm, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, InpPanelFont);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
     }
   ObjectSetString(0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
  }

void Panel()
  {
   int n = g_win + g_loss;
   Row(0, "GOLDBOT STRADDLE  |  " + g_status, clrGold);
   Row(1, StringFormat("Lenh: %d  thang %d / thua %d  (%.1f%%)", n, g_win, g_loss, n > 0 ? 100.0 * g_win / n : 0.0), clrWhite);
   Row(2, StringFormat("Hom nay: %.2f USD (gioi han lo: %s)  |  Tong: %.2f USD", g_day, InpMaxDailyLoss > 0 ? DoubleToString(InpMaxDailyLoss, 0) : "TAT", g_total), g_total >= 0 ? clrLime : clrOrangeRed);
   Row(3, StringFormat("Chuoi thua: hien tai %d, dai nhat %d", g_lossRun, g_maxLossRun), clrOrange);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   datetime today = TimeCurrent() - (TimeCurrent() % 86400);
   if(today != g_dayStart) LoadStats();
   if(Trail() > 0)
     {
      DeletePendings();                 // da khop 1 ben -> xoa ben kia
      g_status = "Dang giu lenh, doi SL";
     }
   else
     {
      string why = Blocked();
      if(why != "") { DeletePendings(); g_status = why; }
      else { PlacePendings(); g_status = "Cho gia pha len/xuong"; }
     }
   static uint last = 0;
   if(GetTickCount() - last > 500) { last = GetTickCount(); Panel(); }
  }
//+------------------------------------------------------------------+
