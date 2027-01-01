//+------------------------------------------------------------------+
//| GoldBot_PhaCanDaKhung.mq5     (XAUUSD, tai khoan HEDGING)        |
//| Pha khang cu/ho tro tren nhieu khung (H1, H4, D1, W1), 7 chien   |
//| luoc con. Luat dung lai tu bang lenh trong video "Gold Reaper";  |
//| code viet moi, KHONG phai code goc.                              |
//|  - Dinh/day co du so nen xac nhan 2 ben va chua bi pha           |
//|    -> BUY STOP ngay duoi dinh, SELL STOP ngay tren day.          |
//|  - Moi lenh co SL + TP. S5-S7 khoa hoa von, S5 co trailing.      |
//|  - Lenh nguoc chieu cung chien luoc khop -> dong lenh cu.        |
//|  - Khong luoi, khong martingale.                                 |
//| Khoang cach la GIA tai muc vang 2040, tu phong theo gia vang.    |
//| Gan len 1 chart XAUUSD bat ky khung nao. CHUA co backtest tick that du.   |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.11"
#include <Trade/Trade.mqh>

enum ENUM_LOT { LOT_FIXED = 0 /*Lot co dinh*/, LOT_DD = 1 /*Theo sut giam toi da chap nhan*/ };

input group "=== Khoi luong ==="
input ENUM_LOT InpLotMode      = LOT_FIXED;
input double   InpLot          = 0.01;     // lot co dinh / lot toi thieu
input double   InpMaxDDPct     = 20;       // sut giam toi da chap nhan, % (chi dung khi LOT_DD)
input double   InpDdPer001     = 500;      // sut giam mo phong cho moi 0.01 lot, USD tai gia vang 2040

input group "=== Chien luoc con ==="
input bool     InpS1           = true;     // S1: W1, dinh/day rat lon (hiem lenh)
input bool     InpS2           = true;     // S2: H4, SL 7  TP 49
input bool     InpS3           = true;     // S3: D1, SL 10 TP 41
input bool     InpS4           = true;     // S4: D1, SL 6  TP 33
input bool     InpS5           = true;     // S5: H1, SL 53 TP 9
input bool     InpS6           = true;     // S6: H1, SL 101 TP 8 (SL rat xa)
input bool     InpS7           = true;     // S7: H1, SL 22.5 TP 14.5
input bool     InpBuy          = true;
input bool     InpSell         = true;

input group "=== Quan ly lenh ==="
input bool     InpScale        = true;     // phong khoang cach theo gia vang / 2040
input double   InpBeTrigger    = 3.0;      // lai bao nhieu gia thi khoa hoa von (S1, S5-S7)
input double   InpTrailDist    = 5.0;      // S5: lai hon muc nay thi SL di theo, cach gia muc nay
input bool     InpCloseOnReverse = true;   // dong lenh cu khi lenh nguoc chieu cung chien luoc khop

input group "=== Bao ve ==="
input double   InpMaxSpreadGia = 0.50;     // khong dat lenh khi spread lon hon
input double   InpDailyLossPct = 10;       // lo trong ngay >= % thi dong het, nghi den mai (0 = tat)
input int      InpFriPendHour  = 20;       // thu 6 tu gio nay (server): chi xoa LENH CHO, giu lenh dang mo (24 = tat)
input int      InpFridayHour   = 24;       // thu 6 tu gio nay (server): dong het truoc cuoi tuan (24 = tat)
input bool     InpNfp          = false;    // nghi quanh tin NFP (8:30 New York, thu 6 dau thang)
input bool     InpNfpClosePos  = false;    // dong ca lenh dang mo truoc NFP
input int      InpNfpBefore    = 30;       // phut
input int      InpNfpAfter     = 60;       // phut
input int      InpGmtWinter    = 0;        // mui gio server mua dong (Exness 0; nhieu san khac 2)
input int      InpGmtSummer    = 0;        // mui gio server mua he   (Exness 0; nhieu san khac 3)

input group "=== Khac ==="
input long     InpMagic        = 20270120; // dung 7 so lien tiep cho S1-S7
input bool     InpPanel        = true;

const int NS = 7;
struct Strat { bool on; ENUM_TIMEFRAMES tf; int k, look; double offB, offS, sl, tp, lock; bool trail; };
Strat    S[7];
CTrade   trade;
datetime g_bar = 0;
int      g_day = -1;
double   g_dayEq = 0;
bool     g_halt = false;
double   g_net[7];
int      g_n[7], g_w[7];

void SetS(const int i, const bool on, const ENUM_TIMEFRAMES tf, const int k, const int look, const double ob, const double os,
          const double sl, const double tp, const double lock, const bool trail)
  {
   S[i].on = on; S[i].tf = tf; S[i].k = k; S[i].look = look; S[i].offB = ob; S[i].offS = os;
   S[i].sl = sl; S[i].tp = tp; S[i].lock = lock; S[i].trail = trail;
  }

int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Alert("Bot can tai khoan HEDGING"); return INIT_FAILED; }
   if(InpLot <= 0 || InpBeTrigger <= 0.8 || InpTrailDist <= 0 || InpDdPer001 <= 0 || InpMaxDDPct <= 0)
     { Alert("SAI INPUTS: InpLot, InpTrailDist, InpDdPer001, InpMaxDDPct phai > 0; InpBeTrigger phai > 0.8"); return INIT_PARAMETERS_INCORRECT; }
   SetS(0, InpS1, PERIOD_W1,  3,  60, 3.10, 1.50,  61.0, 14.5, 0.3, false);
   SetS(1, InpS2, PERIOD_H4,  8, 400, 0.40, 1.00,   7.0, 49.0, 0.0, false);
   SetS(2, InpS3, PERIOD_D1,  3, 200, 1.70, 0.70,  10.0, 41.0, 0.0, false);
   SetS(3, InpS4, PERIOD_D1,  2, 200, 1.30, 1.20,   6.0, 33.0, 0.0, false);
   SetS(4, InpS5, PERIOD_H1, 19, 600, 1.20, 1.10,  53.0,  9.0, 0.8, true);
   SetS(5, InpS6, PERIOD_H1, 24, 600, 1.15, 1.45, 101.0,  8.0, 0.8, false);
   SetS(6, InpS7, PERIOD_H1, 23, 600, 0.60, 1.45,  22.5, 14.5, 0.3, false);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, true);
   g_bar = 0;
   CheckSessions();
   LoadStats();
   return INIT_SUCCEEDED;
  }

//--- Tester dung lich phien HIEN TAI cua san cho ca qua khu: dip nghi le co the lam mat han 1 ngay trong tuan
void CheckSessions()
  {
   string miss = "";
   for(int wd = 1; wd <= 5; wd++)
     {
      datetime from, to;
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)wd, 0, from, to)) miss += (wd == 5 ? " Thu6" : " Thu" + IntegerToString(wd + 1));
     }
   if(miss == "") return;
   string msg = "CANH BAO: san dang dong phien giao dich:" + miss + ". Backtest luc nay se THIEU cac ngay do, ket qua khong dung.";
   Print(msg);
   Alert(msg);
  }

void OnDeinit(const int reason) { Comment(""); }

double Scale(const double price) { return InpScale ? price / 2040.0 : 1.0; }
int    StratOf(const long magic) { long i = magic - InpMagic; return i >= 0 && i < NS ? (int)i : -1; }
string Tag(const int i, const double level) { return "PC" + IntegerToString(i + 1) + " " + DoubleToString(level, 2); }

//--- thong ke rong theo tung lenh (da tru phi vao + phi ra)
void LoadStats()
  {
   ArrayInitialize(g_net, 0); ArrayInitialize(g_n, 0); ArrayInitialize(g_w, 0);
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   long ids[];
   int  st[], n = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      int s = StratOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
      if(s < 0) continue;
      ArrayResize(ids, n + 1); ArrayResize(st, n + 1);
      ids[n] = HistoryDealGetInteger(tk, DEAL_POSITION_ID); st[n] = s; n++;
     }
   for(int i = 0; i < n; i++) AddPosition(ids[i], st[i]);
  }

void AddPosition(const long id, const int s)
  {
   if(!HistorySelectByPosition(id)) return;
   double v = 0;
   bool closed = false;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      v += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) closed = true;
     }
   if(!closed) return;
   g_net[s] += v; g_n[s]++;
   if(v > 0) g_w[s]++;
  }

void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(t.deal)) return;
   if(HistoryDealGetString(t.deal, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(t.deal, DEAL_ENTRY) == DEAL_ENTRY_IN) return;
   long id = HistoryDealGetInteger(t.deal, DEAL_POSITION_ID);
   if(!HistorySelectByPosition(id)) return;
   int s = -1;                                         // lenh dong tay/SL co the mang magic khac: lay magic luc vao
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN) s = StratOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
     }
   if(s >= 0) AddPosition(id, s);
  }

//--- toi da 2 dinh (side 0) / day (side 1) chua bi pha, gan gia nhat truoc
int FindLevels(const int i, const int side, double &out[])
  {
   ArrayResize(out, 0);
   double p[];
   ArraySetAsSeries(p, true);
   int avail = Bars(_Symbol, S[i].tf), need = MathMin(S[i].look + S[i].k + 1, avail);
   if(need < 2 * S[i].k + 3) return 0;
   int got = side == 0 ? CopyHigh(_Symbol, S[i].tf, 0, need, p) : CopyLow(_Symbol, S[i].tf, 0, need, p);
   if(got < need) return -1;                            // du lieu chua tai xong: giu nguyen lenh cho
   double sg = side == 0 ? 1.0 : -1.0, mx = sg * p[0];
   int n = 0;
   for(int j = 1; j + S[i].k < got && n < 2; j++)
     {
      double v = sg * p[j];
      if(j > S[i].k && v > mx)
        {
         bool ok = true;
         for(int m = 1; m <= S[i].k && ok; m++) if(sg * p[j + m] > v) ok = false;
         if(ok) { ArrayResize(out, n + 1); out[n] = p[j]; n++; }
        }
      mx = MathMax(mx, v);
     }
   return n;
  }

//--- moi dinh/day chi danh 1 lan
bool LevelUsed(const int i, const int side, const string tag)
  {
   if(!HistorySelect(TimeCurrent() - 400 * 86400, TimeCurrent() + 60)) return true;
   ENUM_DEAL_TYPE want = side == 0 ? DEAL_TYPE_BUY : DEAL_TYPE_SELL;
   for(int h = HistoryDealsTotal() - 1; h >= 0; h--)
     {
      ulong tk = HistoryDealGetTicket(h);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic + i || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(HistoryDealGetInteger(tk, DEAL_TYPE) == want && HistoryDealGetString(tk, DEAL_COMMENT) == tag) return true;
     }
   return false;
  }

bool MyOrder(const ulong tk, int &i, int &side)
  {
   if(tk == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol) return false;
   i = StratOf(OrderGetInteger(ORDER_MAGIC));
   side = OrderGetInteger(ORDER_TYPE) == ORDER_TYPE_BUY_STOP ? 0 : 1;
   return i >= 0;
  }

bool MyPos(const ulong tk, int &i, int &side)
  {
   if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) return false;
   i = StratOf(PositionGetInteger(POSITION_MAGIC));
   side = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 0 : 1;
   return i >= 0;
  }

void Flat(const bool pend, const bool pos)
  {
   int i, side;
   if(pend) for(int z = OrdersTotal() - 1; z >= 0; z--) { ulong tk = OrderGetTicket(z); if(MyOrder(tk, i, side)) trade.OrderDelete(tk); }
   if(pos)  for(int z = PositionsTotal() - 1; z >= 0; z--) { ulong tk = PositionGetTicket(z); if(MyPos(tk, i, side)) trade.PositionClose(tk); }
  }

double Lots()
  {
   double v = InpLot, bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(InpLotMode == LOT_DD) v = MathMax(v, 0.01 * AccountInfoDouble(ACCOUNT_BALANCE) * InpMaxDDPct / 100.0 / (InpDdPer001 * Scale(bid)));
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 0.01;
   v = MathFloor(v / st + 1e-9) * st;
   v = MathMax(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   return NormalizeDouble(MathMin(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)), 2);
  }

void Sync(const int i, const int side)
  {
   double lv[];
   int n = FindLevels(i, side, lv), zi, zs, pos = 0;
   if(n < 0) return;
   bool have[2] = {false, false};
   for(int z = PositionsTotal() - 1; z >= 0; z--) { ulong tk = PositionGetTicket(z); if(MyPos(tk, zi, zs) && zi == i && zs == side) pos++; }
   for(int z = OrdersTotal() - 1; z >= 0; z--)
     {
      ulong tk = OrderGetTicket(z);
      if(!MyOrder(tk, zi, zs) || zi != i || zs != side) continue;
      string c = OrderGetString(ORDER_COMMENT);
      bool keep = false;
      for(int q = 0; q < n; q++) if(!have[q] && c == Tag(i, lv[q])) { have[q] = true; keep = true; break; }
      if(!keep) trade.OrderDelete(tk);                  // dinh/day khong con hieu luc
     }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask - bid > InpMaxSpreadGia) return;
   double sg = side == 0 ? 1.0 : -1.0;
   double minD = MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point, _Point);
   for(int q = 0; q < n; q++)
     {
      if(have[q] || pos >= 2) continue;
      double f = Scale(lv[q]);
      double entry = NormalizeDouble(lv[q] - sg * (side == 0 ? S[i].offB : S[i].offS) * f, _Digits);
      if(side == 0 ? entry - ask < minD : bid - entry < minD) continue;   // gia da qua diem vao
      string tag = Tag(i, lv[q]);
      if(LevelUsed(i, side, tag)) continue;
      double lot = Lots(), mg = 0;
      if(!OrderCalcMargin(side == 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, entry, mg) || mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) continue;
      double sl = NormalizeDouble(entry - sg * S[i].sl * f, _Digits), tp = NormalizeDouble(entry + sg * S[i].tp * f, _Digits);
      trade.SetExpertMagicNumber(InpMagic + i);
      bool ok = side == 0 ? trade.BuyStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag)
                          : trade.SellStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag);
      if(!ok) PrintFormat("Dat lenh %s loi %d %s", tag, trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
  }

void Manage()
  {
   int i, side;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minD = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   long newest[7];
   int  nside[7];
   ArrayInitialize(newest, 0); ArrayInitialize(nside, -1);
   for(int z = PositionsTotal() - 1; z >= 0; z--)
     {
      ulong tk = PositionGetTicket(z);
      if(!MyPos(tk, i, side)) continue;
      long t = PositionGetInteger(POSITION_TIME_MSC);
      if(t > newest[i]) { newest[i] = t; nside[i] = side; }
     }
   for(int z = PositionsTotal() - 1; z >= 0; z--)
     {
      ulong tk = PositionGetTicket(z);
      if(!MyPos(tk, i, side)) continue;
      if(InpCloseOnReverse && side != nside[i]) { trade.PositionClose(tk); continue; }
      if(S[i].lock <= 0) continue;
      double sg = side == 0 ? 1.0 : -1.0, px = side == 0 ? bid : ask;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double f = Scale(op), gain = sg * (px - op), ns = 0;
      bool set = false;
      if(gain >= InpBeTrigger * f) { ns = op + sg * S[i].lock * f; set = true; }
      if(S[i].trail && gain >= InpTrailDist * f)
        {
         double ts = px - sg * InpTrailDist * f;
         if(!set || sg * (ts - ns) > 0) ns = ts;
         set = true;
        }
      if(!set) continue;
      ns = NormalizeDouble(ns, _Digits);
      if(sl > 0 && sg * (ns - sl) < 0.05) continue;      // SL chi di theo chieu co loi
      if(sg * (px - ns) <= minD) continue;
      trade.PositionModify(tk, ns, tp);
     }
  }

//--- NFP: 8:30 New York, thu 6 dau thang. He (My): CN thu 2 thang 3 -> CN dau thang 11
bool NfpNow(const MqlDateTime &dt)
  {
   if(!InpNfp || dt.day_of_week != 5 || dt.day > 7) return false;
   bool summer = dt.mon > 3 && dt.mon < 11;             // thu 6 dau thang 3 luon truoc ngay doi gio
   if(dt.mon == 11) summer = dt.day <= 5;               // CN dau thang 11 chua toi
   int nfp = summer ? (12 + InpGmtSummer) * 60 + 30 : (13 + InpGmtWinter) * 60 + 30;
   int now = dt.hour * 60 + dt.min;
   return now >= nfp - InpNfpBefore && now < nfp + InpNfpAfter;
  }

void Panel(const string state)
  {
   static uint last = 0;
   if(!InpPanel || GetTickCount() - last < 500) return;
   last = GetTickCount();
   double sum = 0, lot = Lots(), bal = AccountInfoDouble(ACCOUNT_BALANCE);
   string t = "PHA CAN DA KHUNG  |  " + state + "\n";
   for(int i = 0; i < NS; i++)
     {
      sum += g_net[i];
      t += StringFormat("S%d %s: %d lenh, thang %.0f%%, rong %.2f USD\n", i + 1, S[i].on ? "BAT" : "TAT", g_n[i], g_n[i] > 0 ? 100.0 * g_w[i] / g_n[i] : 0.0, g_net[i]);
     }
   double dd = InpDdPer001 * Scale(SymbolInfoDouble(_Symbol, SYMBOL_BID)) * lot / 0.01;
   t += StringFormat("TONG rong (da tru phi): %.2f USD\nLot %.2f | sut giam co the gap ~%.0f USD = %.0f%% so du%s", sum, lot, dd, bal > 0 ? 100.0 * dd / bal : 0.0,
                     dd > 0.5 * bal ? "  << VON QUA NHO" : "");
   Comment(t);
  }

void OnTick()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(dt.day_of_year != g_day)
     {
      g_day = dt.day_of_year; g_halt = false; g_dayEq = eq;
      string kd = StringFormat("PCDK_%I64d_day", InpMagic), ke = StringFormat("PCDK_%I64d_eq", InpMagic);
      double key = dt.year * 1000.0 + dt.day_of_year;
      bool live = !MQLInfoInteger(MQL_TESTER);
      if(live && GlobalVariableCheck(kd) && GlobalVariableGet(kd) == key) g_dayEq = GlobalVariableGet(ke);  // khoi dong lai trong ngay
      else if(live) { GlobalVariableSet(kd, key); GlobalVariableSet(ke, eq); }
     }
   if(!g_halt && InpDailyLossPct > 0 && eq <= g_dayEq * (1 - InpDailyLossPct / 100.0))
     { g_halt = true; Alert("Cham gioi han lo ngay, bot nghi den ngay mai"); }
   if(g_halt) { Flat(true, true); Panel("NGHI: gioi han lo ngay"); return; }
   if(dt.day_of_week == 5 && dt.hour >= InpFridayHour) { Flat(true, true); g_bar = 0; Panel("NGHI: cuoi tuan"); return; }
   Manage();
   if(NfpNow(dt)) { Flat(true, InpNfpClosePos); g_bar = 0; Panel("NGHI: tin NFP"); return; }
   if(dt.day_of_week == 5 && dt.hour >= InpFriPendHour)    // tranh khop lech gia rat xa khi mo cua dau tuan
     { Flat(true, false); g_bar = 0; Panel("Da xoa lenh cho, nghi cuoi tuan"); return; }
   datetime bar = iTime(_Symbol, PERIOD_M5, 0);
   if(bar != g_bar)
     {
      g_bar = bar;
      for(int i = 0; i < NS; i++)
         for(int side = 0; side < 2; side++)
            if(S[i].on && (side == 0 ? InpBuy : InpSell)) Sync(i, side);
     }
   Panel("DANG CHAY");
  }
//+------------------------------------------------------------------+
