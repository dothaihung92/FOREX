//+------------------------------------------------------------------+
//| Quantum_Titan.mq5 - ban TU LAM LAI (XAUUSD, tai khoan HEDGING)   |
//| Luat suy ra tu bao cao Strategy Tester (tick that, 2026) cua     |
//| "Quantum Titan MT5"; code viet moi, KHONG phai code goc.         |
//|  Core A: gia sap pha dinh/day NGAY HOM TRUOC -> vao theo huong   |
//|          pha. SL 4 gia, lai >= 0.95 gia thi SL bam sau 0.73 gia. |
//|  Core B: gia sap pha dinh/day H1 lon (25 nen moi ben, tuoi <=130)|
//|          SL 15 gia, TP 0.33% gia, lai 0.15% thi khoa +0.033%.    |
//| Khong luoi, khong gap lot. Core A RAT NHAY VOI TRUOT GIA.        |
//| CHUA bien dich tren MT5. Chi dung Tester / DEMO.                 |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

input group "=== Khoi luong ==="
input bool   InpCoreA        = true;    // Core A: pha dinh/day hom truoc
input bool   InpCoreB        = true;    // Core B: pha dinh/day H1 lon
input double InpLotA         = 0.01;    // SL 4 gia = khoang 4 USD moi 0.01 lot
input double InpLotB         = 0.01;    // SL 15 gia = khoang 15 USD moi 0.01 lot
input bool   InpPer1000      = false;   // true = lot tren la cho moi 1000 USD so du
input double InpMaxLot       = 1.0;     // tran lot
input bool   InpBuy          = true;
input bool   InpSell         = true;

input group "=== Core A (gia) ==="
input double InpAOffBuy      = 1.10;    // vao som truoc dinh bao nhieu gia
input double InpAOffSell     = 1.07;    // vao som truoc day bao nhieu gia
input double InpASl          = 4.0;
input double InpATp          = 51.0;
input double InpATrailStart  = 0.95;    // lai dat muc nay thi bat dau keo SL
input double InpATrailDist   = 0.73;    // SL bam sau dinh lai bao nhieu gia

input group "=== Core B ==="
input int    InpBBars        = 25;      // so nen H1 moi ben cua dinh/day
input int    InpBMaxAge      = 130;     // dinh/day cu toi da bao nhieu nen H1
input double InpBOffBuy      = 0.053;   // vao som truoc dinh (% gia)
input double InpBOffSell     = 0.059;   // vao som truoc day (% gia)
input double InpBSl          = 15.0;    // gia
input double InpBTpPct       = 0.33;    // % gia
input double InpBBePct       = 0.15;    // lai dat % nay thi khoa hoa von (0 = tat)
input double InpBLockPct     = 0.033;   // khoa lai bao nhieu %

input group "=== Gio, ngay nghi (gio server; Exness = GMT) ==="
input int    InpAStartMin    = 65;      // Core A tu phut nay (65 = 01:05); cham muc truoc gio nay thi bo ngay do
input int    InpAEndMin      = 1350;    // Core A toi phut nay (1350 = 22:30)
input bool   InpFriday       = true;
input int    InpFriCloseHour = 20;      // thu 6 tu gio nay: dong het, khong vao (24 = tat)
input bool   InpSkipNfp      = true;    // nghi ca ngay NFP
input bool   InpSkipFomc     = true;    // nghi ca ngay hop FOMC
input bool   InpSkipHoliday  = true;    // nghi ngay le My
input bool   InpSkipYearEnd  = true;    // nghi 16/12 - 19/01 (giong bao cao mau)

input group "=== Bao ve ==="
input double InpMaxSpreadGia = 0.50;
input double InpDailyLossPct = 10;      // lo trong ngay >= % thi nghi den mai (0 = tat)

input group "=== Khac ==="
input long   InpMagic        = 20270140; // dung 2 so: A = so nay, B = so nay + 1
input bool   InpPanel        = true;

CTrade   trade;
datetime g_day = 0, g_hour = 0;
bool     g_ok = false, g_halt = false, g_ready = false;
string   g_why = "";
double   g_dayEq = 0, g_lvA[2], g_lvB[2], g_net[2], g_slip[2], g_sig = 0;
bool     g_useA[2], g_armA[2], g_useB[2], g_armB[2];
int      g_n[2], g_w[2], g_sn[2];
ulong    g_tk[2][2];
double   g_pk[2][2];

// ngay FOMC ket thuc hop; 2027 theo lich du kien. Ngay NFP KHONG roi vao thu 6 dau thang binh thuong duoc ghi rieng.
const string FOMC = "20210127 20210317 20210428 20210616 20210728 20210922 20211103 20211215 20220126 20220316 20220504 20220615 20220727 20220921 20221102 20221214 20230201 20230322 20230503 20230614 20230726 20230920 20231101 20231213 20240131 20240320 20240501 20240612 20240731 20240918 20241107 20241218 20250129 20250319 20250507 20250618 20250730 20250917 20251029 20251210 20260128 20260318 20260429 20260617 20260729 20260916 20261028 20261209 20270127 20270317 20270428 20270609 20270728 20270915 20271027 20271208";
const string NFP = "20210205 20210305 20210402 20210507 20210604 20210702 20210806 20210903 20211008 20211105 20211203 20220204 20220304 20220401 20220506 20220603 20220708 20220805 20220902 20221007 20221104 20221202 20230203 20230310 20230407 20230505 20230602 20230707 20230804 20230901 20231006 20231103 20231208 20240202 20240308 20240405 20240503 20240607 20240705 20240802 20240906 20241004 20241101 20241206 20250207 20250307 20250404 20250502 20250606 20250703 20250801 20250905 20251120 20251216 20260211 20260306 20260403 20260508 20260605 20260702 20260807 20260904 20261002 20261106 20261204";

int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Alert("Bot can tai khoan HEDGING"); return INIT_FAILED; }
   if(InpLotA <= 0 || InpLotB <= 0 || InpASl <= 0 || InpATp <= 0 || InpBSl <= 0 || InpBTpPct <= 0 || InpATrailDist <= 0 || InpBBars < 2 || InpBMaxAge <= InpBBars)
     { Alert("SAI INPUTS: lot, SL, TP, TrailDist phai > 0; InpBBars >= 2; InpBMaxAge > InpBBars"); return INIT_PARAMETERS_INCORRECT; }
   trade.SetDeviationInPoints(100);
   trade.SetTypeFillingBySymbol(_Symbol);
   g_day = 0; g_hour = 0; g_halt = false;
   string miss = "";
   for(int wd = 1; wd <= 5; wd++)
     { datetime a, b; if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)wd, 0, a, b)) miss += " Thu" + IntegerToString(wd + 1); }
   if(miss != "") Alert("CANH BAO: san dang dong phien:" + miss + ". Backtest luc nay se THIEU cac ngay do.");
   LoadStats();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) { Comment(""); }

int CoreOf(const long magic) { return magic == InpMagic ? 0 : (magic == InpMagic + 1 ? 1 : -1); }

void LoadStats()
  {
   ArrayInitialize(g_net, 0); ArrayInitialize(g_n, 0); ArrayInitialize(g_w, 0);
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   long ids[];
   int n = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(CoreOf(HistoryDealGetInteger(tk, DEAL_MAGIC)) < 0) continue;
      ArrayResize(ids, n + 1); ids[n] = HistoryDealGetInteger(tk, DEAL_POSITION_ID); n++;
     }
   for(int i = 0; i < n; i++) AddPosition(ids[i]);
  }

//--- cong ket qua rong cua 1 lenh da dong (tru ca phi vao + ra)
void AddPosition(const long id)
  {
   if(!HistorySelectByPosition(id)) return;
   double v = 0;
   bool closed = false;
   int m = -1;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      v += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN) m = CoreOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
      else closed = true;
     }
   if(!closed || m < 0) return;
   g_net[m] += v; g_n[m]++;
   if(v > 0) g_w[m]++;
  }

void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type != TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(t.deal)) return;
   if(HistoryDealGetString(t.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(t.deal, DEAL_ENTRY) != DEAL_ENTRY_IN) { AddPosition(HistoryDealGetInteger(t.deal, DEAL_POSITION_ID)); return; }
   int c = CoreOf(HistoryDealGetInteger(t.deal, DEAL_MAGIC));
   if(c < 0 || g_sig <= 0) return;
   int dir = HistoryDealGetInteger(t.deal, DEAL_TYPE) == DEAL_TYPE_BUY ? 1 : -1;
   g_slip[c] += dir * (HistoryDealGetDouble(t.deal, DEAL_PRICE) - g_sig); g_sn[c]++;
  }

//--- ngay thu n cua thu wd trong thang (n = 5: thu cuoi cung)
bool NthDay(const MqlDateTime &d, const int wd, const int n)
  {
   if(d.day_of_week != wd) return false;
   return n == 5 ? d.day > 24 : (d.day - 1) / 7 + 1 == n;
  }

bool Holiday(const MqlDateTime &d)
  {
   if(NthDay(d, 1, 3) && (d.mon == 1 || d.mon == 2)) return true;      // MLK, Presidents
   if(d.mon == 5 && NthDay(d, 1, 5)) return true;                      // Memorial
   if(d.mon == 6 && (d.day == 19 || (d.day == 20 && d.day_of_week == 1) || (d.day == 18 && d.day_of_week == 5))) return true;
   if(d.mon == 7 && (d.day == 4 || (d.day == 5 && d.day_of_week == 1) || (d.day == 3 && d.day_of_week == 5))) return true;
   if(d.mon == 9 && NthDay(d, 1, 1)) return true;                      // Labor
   if(d.mon == 10 && NthDay(d, 1, 2)) return true;                     // Columbus
   if(d.mon == 11 && (d.day == 11 || NthDay(d, 4, 4))) return true;    // Veterans, Thanksgiving
   return false;
  }

//--- ly do nghi ca ngay; "" = duoc giao dich
string DayOff(const MqlDateTime &d, const datetime day)
  {
   if(d.day_of_week == 0 || d.day_of_week == 6) return "cuoi tuan";
   if(d.day_of_week == 5 && !InpFriday) return "thu 6";
   if(InpSkipYearEnd && ((d.mon == 12 && d.day >= 16) || (d.mon == 1 && d.day < 20))) return "ky nghi cuoi nam (16/12 - 19/01)";
   if(InpSkipHoliday && Holiday(d)) return "le My";
   string key = IntegerToString(d.year * 10000 + d.mon * 100 + d.day);
   if(InpSkipFomc && StringFind(FOMC, key) >= 0) return "ngay FOMC";
   if(InpSkipNfp && StringFind(NFP, key) >= 0) return "ngay NFP";
   if(!MQLInfoInteger(MQL_TESTER))
     {
      MqlCalendarValue val[];
      int n = CalendarValueHistory(val, day, day + 86399, NULL, "USD");
      for(int i = 0; i < n; i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(val[i].event_id, ev) || ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
         string nm = ev.name;
         StringToLower(nm);
         if(InpSkipNfp && StringFind(nm, "nonfarm payrolls") >= 0 && StringFind(nm, "adp") < 0) return "ngay NFP";
         if(InpSkipFomc && StringFind(nm, "fed interest rate decision") >= 0) return "ngay FOMC";
        }
     }
   return "";
  }

//--- dinh/day H1 lon gan nhat chua bi pha; 0 = khong co, -1 = thieu du lieu
double Swing(const int side)
  {
   double p[];
   ArraySetAsSeries(p, true);
   int need = InpBMaxAge + InpBBars + 1;
   int got = side == 0 ? CopyHigh(_Symbol, PERIOD_H1, 0, need, p) : CopyLow(_Symbol, PERIOD_H1, 0, need, p);
   if(got < need) return -1;
   double sg = side == 0 ? 1.0 : -1.0, mx = -1e18;
   for(int j = 1; j <= InpBMaxAge; j++)
     {
      double v = sg * p[j];
      if(v <= mx) continue;
      if(j > InpBBars)
        {
         bool ok = true;
         for(int m = 1; m <= InpBBars && ok; m++) if(sg * p[j + m] > v) ok = false;
         if(ok) return p[j];
        }
      mx = v;
     }
   return 0;
  }

double Lots(const int core)
  {
   double v = core == 0 ? InpLotA : InpLotB, st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(InpPer1000) v *= AccountInfoDouble(ACCOUNT_BALANCE) / 1000.0;
   if(st <= 0) st = 0.01;
   v = MathFloor(MathMin(v, InpMaxLot) / st + 1e-9) * st;
   v = MathMax(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   return NormalizeDouble(MathMin(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)), 2);
  }

bool HasPos(const int core, const int side)
  {
   for(int z = PositionsTotal() - 1; z >= 0; z--)
     {
      ulong tk = PositionGetTicket(z);
      if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic + core) continue;
      if((PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 0 : 1) == side) return true;
     }
   return false;
  }

//--- da vao lenh B phia nay tu luc "from" chua (chong vao lap khi khoi dong lai bot)
bool EnteredSince(const int core, const int side, const datetime from)
  {
   if(!HistorySelect(from, TimeCurrent() + 60)) return true;
   for(int h = HistoryDealsTotal() - 1; h >= 0; h--)
     {
      ulong tk = HistoryDealGetTicket(h);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic + core || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      if((HistoryDealGetInteger(tk, DEAL_TYPE) == DEAL_TYPE_BUY ? 0 : 1) == side) return true;
     }
   return false;
  }

void Open(const int core, const int side)
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), sg = side == 0 ? 1.0 : -1.0;
   if(ask - bid > InpMaxSpreadGia) { PrintFormat("Bo qua Core %s: spread %.2f", core == 0 ? "A" : "B", ask - bid); return; }
   double px = side == 0 ? ask : bid, lot = Lots(core), mg = 0;
   if(!OrderCalcMargin(side == 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, px, mg) || mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) { Print("Khong du ky quy"); return; }
   double sl = NormalizeDouble(px - sg * (core == 0 ? InpASl : InpBSl), _Digits);
   double tp = NormalizeDouble(px + sg * (core == 0 ? InpATp : px * InpBTpPct / 100.0), _Digits);
   string cm = core == 0 ? "QT S01" : "QT S02";
   g_sig = px;
   trade.SetExpertMagicNumber(InpMagic + core);
   bool ok = side == 0 ? trade.Buy(lot, _Symbol, 0, sl, tp, cm) : trade.Sell(lot, _Symbol, 0, sl, tp, cm);
   if(!ok) PrintFormat("Vao lenh %s loi %d %s", cm, trade.ResultRetcode(), trade.ResultRetcodeDescription());
  }

//--- keo SL: A bam sau dinh lai, B khoa hoa von
void Manage(const double bid, const double ask, const bool closeAll)
  {
   double minD = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   for(int z = PositionsTotal() - 1; z >= 0; z--)
     {
      ulong tk = PositionGetTicket(z);
      if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int c = CoreOf(PositionGetInteger(POSITION_MAGIC));
      if(c < 0) continue;
      if(closeAll) { trade.PositionClose(tk); continue; }
      int side = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 0 : 1;
      double sg = side == 0 ? 1.0 : -1.0, px = side == 0 ? bid : ask;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP), gain = sg * (px - op);
      if(g_tk[c][side] != tk) { g_tk[c][side] = tk; g_pk[c][side] = gain; }
      g_pk[c][side] = MathMax(g_pk[c][side], gain);
      double lock = -1e9, pk = g_pk[c][side];
      if(c == 0 && pk >= InpATrailStart) lock = pk - InpATrailDist;
      if(c == 1 && InpBBePct > 0 && pk >= op * InpBBePct / 100.0) lock = op * InpBLockPct / 100.0;
      if(lock < -1e8) continue;
      double ns = NormalizeDouble(op + sg * lock, _Digits);
      if(sg * (px - ns) <= 0) { trade.PositionClose(tk); continue; }   // gia da qua muc khoa ma SL chua kip doi
      if(sl > 0 && sg * (ns - sl) < 0.01) continue;
      if(sg * (px - ns) <= minD) continue;
      trade.PositionModify(tk, ns, tp);
     }
  }

//--- cham muc chua, tinh tu dau ngay den nen M1 truoc nen hien tai (va ca nen hien tai neu incl)
bool Touched(const int side, const double lv, const datetime from)
  {
   double p[];
   int n = (int)((TimeCurrent() - from) / 60);
   if(n <= 0) return false;
   int got = side == 0 ? CopyHigh(_Symbol, PERIOD_M1, from, TimeCurrent() - 60, p) : CopyLow(_Symbol, PERIOD_M1, from, TimeCurrent() - 60, p);
   for(int i = 0; i < got; i++) if(side == 0 ? p[i] >= lv : p[i] <= lv) return true;
   return false;
  }

void Panel(const string state)
  {
   static uint last = 0;
   if(!InpPanel || GetTickCount() - last < 500) return;
   last = GetTickCount();
   string t = "QUANTUM TITAN (ban tu lam lai)  |  " + state + "\n";
   if(g_ok)
     {
      t += StringFormat("Core A: mua khi cham %.2f%s | ban khi cham %.2f%s\n", g_lvA[0], g_useA[0] ? " (da dung)" : "", g_lvA[1], g_useA[1] ? " (da dung)" : "");
      t += StringFormat("Core B: mua %.2f | ban %.2f (0 = khong co muc)\n", g_lvB[0], g_lvB[1]);
     }
   for(int c = 0; c < 2; c++)
      t += StringFormat("Core %s: %d lenh, thang %.0f%%, rong %.2f USD, truot vao TB %.2f gia\n", c == 0 ? "A" : "B", g_n[c], g_n[c] > 0 ? 100.0 * g_w[c] / g_n[c] : 0.0, g_net[c], g_sn[c] > 0 ? g_slip[c] / g_sn[c] : 0.0);
   t += StringFormat("TONG rong (da tru phi): %.2f USD", g_net[0] + g_net[1]);
   Comment(t);
  }

void OnTick()
  {
   datetime nowT = TimeCurrent(), day = nowT - nowT % 86400, hour = nowT - nowT % 3600;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(bid <= 0 || ask <= 0) return;
   MqlDateTime d;
   TimeToStruct(nowT, d);
   if(day != g_day)
     {
      g_day = day; g_halt = false; g_dayEq = eq; g_ready = false; g_hour = 0;
      g_why = DayOff(d, day); g_ok = g_why == "";
      string kd = StringFormat("QTL_%I64d_day", InpMagic), ke = StringFormat("QTL_%I64d_eq", InpMagic);
      bool live = !MQLInfoInteger(MQL_TESTER);
      if(live && GlobalVariableCheck(kd) && GlobalVariableGet(kd) == (double)day) g_dayEq = GlobalVariableGet(ke);
      else if(live) { GlobalVariableSet(kd, (double)day); GlobalVariableSet(ke, eq); }
     }
   if(!g_halt && InpDailyLossPct > 0 && eq <= g_dayEq * (1 - InpDailyLossPct / 100.0))
     { g_halt = true; Alert("Cham gioi han lo ngay, bot nghi den ngay mai"); }
   bool friOff = d.day_of_week == 5 && d.hour >= InpFriCloseHour;
   Manage(bid, ask, g_halt || friOff);
   if(g_halt) { Panel("NGHI: gioi han lo ngay"); return; }
   if(!g_ok) { Panel("NGHI: " + g_why); return; }
   if(friOff) { Panel("NGHI: het tuan"); return; }
   int mn = d.hour * 60 + d.min;

   //--- Core A
   if(InpCoreA && mn >= InpAStartMin && mn < InpAEndMin)
     {
      if(!g_ready)
        {
         double ph = iHigh(_Symbol, PERIOD_D1, 1), pl = iLow(_Symbol, PERIOD_D1, 1);
         if(ph <= 0 || pl <= 0 || iTime(_Symbol, PERIOD_D1, 0) != day) return;
         g_lvA[0] = ph - InpAOffBuy; g_lvA[1] = pl + InpAOffSell;
         for(int s = 0; s < 2; s++) { g_useA[s] = Touched(s, g_lvA[s], day) || EnteredSince(0, s, day); g_armA[s] = false; }
         g_ready = true;
        }
      for(int s = 0; s < 2; s++)
        {
         if(g_useA[s] || !(s == 0 ? InpBuy : InpSell)) continue;
         bool hit = s == 0 ? bid >= g_lvA[s] : bid <= g_lvA[s];
         if(!hit) { g_armA[s] = true; continue; }
         if(!g_armA[s]) continue;
         g_useA[s] = true;
         if(!HasPos(0, s)) Open(0, s);
        }
     }

   //--- Core B: moi gio H1 xet lai muc, vao toi da 1 lan moi phia
   if(InpCoreB)
     {
      if(hour != g_hour)
        {
         if(iTime(_Symbol, PERIOD_H1, 0) != hour) return;
         double a = Swing(0), b = Swing(1);
         if(a < 0 || b < 0) { Panel("Dang tai du lieu H1"); return; }
         g_lvB[0] = a * (1 - InpBOffBuy / 100.0); g_lvB[1] = b * (1 + InpBOffSell / 100.0);
         for(int s = 0; s < 2; s++) { g_useB[s] = EnteredSince(1, s, hour); g_armB[s] = false; }
         g_hour = hour;
        }
      for(int s = 0; s < 2; s++)
        {
         if(g_useB[s] || g_lvB[s] <= 0 || !(s == 0 ? InpBuy : InpSell)) continue;
         bool hit = s == 0 ? bid >= g_lvB[s] : bid <= g_lvB[s];
         if(!hit) { g_armB[s] = true; continue; }
         if(!g_armB[s] || HasPos(1, s)) { g_armB[s] = false; continue; }
         g_useB[s] = true;
         Open(1, s);
        }
     }
   Panel("DANG CHAY");
  }
//+------------------------------------------------------------------+
