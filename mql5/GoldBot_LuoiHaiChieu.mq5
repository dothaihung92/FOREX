//+------------------------------------------------------------------+
//| GoldBot_LuoiHaiChieu.mq5  (XAUUSD M5, tai khoan HEDGING)         |
//| Kieu clip "Gold Hitter": luon co lenh BUY va SELL. Ben nao bi    |
//| nguoc 2.3 gia thi nhoi them, lot x1.3. Moi ben la 1 ro rieng,    |
//| dong ca ro khi gia vuot gia trung binh 1.0 gia. Khong SL tung    |
//| lenh. Luat suy ra tu hinh trong clip, KHONG phai code goc.       |
//|                                                                  |
//| CANH BAO (mo phong XAUUSD 2020-2025, khong cat lo, bat dau o moi |
//| thang): von 446 chay 98% trong 30 ngay; 5000: 57%; 50000: 19%    |
//| trong 30 ngay, 67% trong 180 ngay. CHUA bien dich tren MT5.      |
//| Chi chay Strategy Tester / DEMO.                                 |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

input group "=== Luoi (khoang GIA) ==="
input double InpBaseLot    = 0.01;
input double InpLotMult    = 1.3;    // lot lenh thu n = lot goc x he so^n (0.01 0.01 0.02 0.02 0.03 0.04 0.05...)
input double InpStepGia    = 2.3;    // gia di nguoc bao nhieu GIA thi nhoi
input double InpTpGia      = 1.0;    // dong ca ro khi gia vuot GIA TRUNG BINH bao nhieu GIA
input int    InpMaxLegs    = 0;      // so lenh toi da moi ben (0 = khong gioi han, giong clip)

input group "=== An toan ==="
input bool   InpEnabled      = true;  // false = khong mo ro moi, van quan ly ro dang co
input double InpMaxLossPct   = 10.0;  // lo treo >= % so du thi CAT HET ca 2 ben (0 = tat, giong clip)
input int    InpPauseHours   = 24;    // nghi bao nhieu gio sau khi cat lo
input double InpMaxSpreadGia = 0.50;
input long   InpMagic        = 20270101;
input int    InpDeviation    = 30;

input group "=== Hien thi ==="
input int    InpFont         = 20;

CTrade   trade;
const string PFX = "GRID2_";
double   g_closed = 0;               // lai/lo da dong (ca phi)
bool     g_closing[2] = {false, false};
datetime g_pause = 0, g_retry[2] = {0, 0};
string   g_gvPause = "";

struct Side { int cnt; double vol, pv, worst, profit; };

int OnInit()
  {
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Alert("GoldBot luoi hai chieu can tai khoan HEDGING"); return INIT_FAILED; }
   if(InpBaseLot <= 0 || InpLotMult <= 0 || InpStepGia <= 0 || InpTpGia <= 0)
     { Alert("SAI INPUTS: InpBaseLot, InpLotMult, InpStepGia, InpTpGia phai > 0"); return INIT_PARAMETERS_INCORRECT; }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   trade.SetTypeFillingBySymbol(_Symbol);
   g_gvPause = StringFormat("GRID2_%I64d_pause", InpMagic);
   if(GlobalVariableCheck(g_gvPause)) g_pause = (datetime)(long)GlobalVariableGet(g_gvPause);
   if(MQLInfoInteger(MQL_TESTER)) g_pause = 0;
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, true);
   LoadClosed();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) { ObjectsDeleteAll(0, PFX); }

void LoadClosed()
  {
   g_closed = 0;
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   for(int i = 0; i < HistoryDealsTotal(); i++) AddDeal(HistoryDealGetTicket(i));
  }

void AddDeal(const ulong tk)
  {
   if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) return;
   g_closed += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
  }

void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type == TRADE_TRANSACTION_DEAL_ADD && HistoryDealSelect(t.deal)) AddDeal(t.deal);
  }

// Gom thong tin 1 ben: s = 0 BUY, 1 SELL
void ReadSide(const int s, Side &x)
  {
   x.cnt = 0; x.vol = 0; x.pv = 0; x.worst = 0; x.profit = 0;
   ENUM_POSITION_TYPE want = s == 0 ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != want) continue;
      double v = PositionGetDouble(POSITION_VOLUME), op = PositionGetDouble(POSITION_PRICE_OPEN);
      if(x.cnt == 0 || (s == 0 ? op < x.worst : op > x.worst)) x.worst = op;   // lenh nhoi gan nhat
      x.cnt++; x.vol += v; x.pv += v * op;
      x.profit += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
  }

void CloseSide(const int s)
  {
   ENUM_POSITION_TYPE want = s == 0 ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != want) continue;
      if(!trade.PositionClose(tk)) PrintFormat("Dong lenh loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

double LegLot(const int n)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); if(step <= 0) step = 0.01;
   double v = MathRound(InpBaseLot * MathPow(InpLotMult, n) / step) * step;
   v = MathMax(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   return NormalizeDouble(MathMin(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)), 2);
  }

void OpenLeg(const int s, const int n)
  {
   if(TimeCurrent() < g_retry[s]) return;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask - bid > InpMaxSpreadGia) return;
   double lot = LegLot(n), m;
   ENUM_ORDER_TYPE type = s == 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!OrderCalcMargin(type, _Symbol, lot, s == 0 ? ask : bid, m) || m > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     { PrintFormat("Khong du ky quy de mo %.2f lot", lot); g_retry[s] = TimeCurrent() + 60; return; }
   bool ok = s == 0 ? trade.Buy(lot, _Symbol, ask, 0, 0, "LUOI2") : trade.Sell(lot, _Symbol, bid, 0, 0, "LUOI2");
   g_retry[s] = TimeCurrent() + (ok ? 1 : 5);       // tranh mo trung khi danh sach lenh chua cap nhat
   if(!ok) PrintFormat("Mo lenh loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
  }

void Label(const string id, const int y, const int size, const string text, const color clr)
  {
   string nm = PFX + id;
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 20);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, nm, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
     }
   ObjectSetString(0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
  }

void OnTick()
  {
   Side x[2];
   ReadSide(0, x[0]); ReadSide(1, x[1]);
   double fl = x[0].profit + x[1].profit, bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   if(InpMaxLossPct > 0 && !(g_closing[0] && g_closing[1]) && fl <= -bal * InpMaxLossPct / 100.0)
     {
      string msg = StringFormat("CAT LO ca 2 ben: lo treo %.2f USD. Nghi %d gio", fl, InpPauseHours);
      Print(msg); Alert(msg); SendNotification(msg);
      g_closing[0] = true; g_closing[1] = true;
      g_pause = TimeCurrent() + InpPauseHours * 3600;
      GlobalVariableSet(g_gvPause, (double)(long)g_pause);
     }

   for(int s = 0; s < 2; s++)
     {
      if(g_closing[s])
        {
         if(x[s].cnt == 0) g_closing[s] = false;
         else { CloseSide(s); continue; }             // dong cho het roi moi lam viec khac
        }
      int dir = s == 0 ? 1 : -1;
      double pxOut = s == 0 ? bid : ask, pxIn = s == 0 ? ask : bid;
      if(x[s].cnt == 0)
        {
         if(InpEnabled && TimeCurrent() >= g_pause) OpenLeg(s, 0);
         continue;
        }
      if(dir * (pxOut - x[s].pv / x[s].vol) >= InpTpGia) { g_closing[s] = true; CloseSide(s); continue; }
      if(InpMaxLegs > 0 && x[s].cnt >= InpMaxLegs) continue;
      if(dir * (pxIn - x[s].worst) <= -InpStepGia) OpenLeg(s, x[s].cnt);
     }

   static uint last = 0;
   if(GetTickCount() - last < 300) return;
   last = GetTickCount();
   Label("NET", 70, InpFont, StringFormat("Net Profit: %.2f", g_closed + fl), g_closed + fl >= 0 ? clrYellow : clrOrangeRed);
   Label("INF", 45, InpFont / 2 + 2, StringFormat("BUY %d lenh %.2f lot | SELL %d lenh %.2f lot | lo treo %.2f", x[0].cnt, x[0].vol, x[1].cnt, x[1].vol, fl), clrWhite);
   Label("STT", 20, InpFont / 2 + 2, TimeCurrent() < g_pause ? "Dang nghi sau cat lo den " + TimeToString(g_pause)
         : (InpMaxLossPct > 0 ? StringFormat("Cat het khi lo treo %.0f USD", bal * InpMaxLossPct / 100.0) : "KHONG CAT LO - co the chay tai khoan"),
         InpMaxLossPct > 0 ? clrSilver : clrRed);
   ChartRedraw();
  }
//+------------------------------------------------------------------+
