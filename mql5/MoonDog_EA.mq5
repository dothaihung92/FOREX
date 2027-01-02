//+------------------------------------------------------------------+
//| MoonDog_EA.mq5 - ban TU LAM LAI (XAUUSD, tai khoan HEDGING)      |
//| 5 module pha dinh/day H1, SL ngan, khoa 50% lai. Luat suy ra tu  |
//| bao cao Strategy Tester va file .set cua "MoonDog EA"; code viet |
//| moi, KHONG phai code goc. Bo loc la ban GAN DUNG do tu bao cao.   |
//|  - Dinh H1 co k nen xac nhan ben phai -> BUY STOP ngay duoi dinh |
//|    Day -> SELL STOP ngay tren day. SL 2 gia, TP 15 gia.          |
//|  - Lai cao nhat >= 1 gia: SL khoa 50% muc lai cao nhat.          |
//| RAT NHAY VOI CHI PHI: thu bang "real ticks" + Delays >= 100 ms.  |
//| CHUA bien dich/kiem thu tren MT5. Chi dung Tester / DEMO.        |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "2.03"
#include <Trade/Trade.mqh>

input group "=== Khoi luong ==="
input double InpLot          = 0.01;
input double InpRiskPct      = 0;       // > 0: lot theo % so du mat khi dinh SL (0 = dung InpLot)
input double InpMaxLot       = 1.0;     // tran lot

input group "=== Module (so nen H1 xac nhan) ==="
input bool   InpNova         = true;    // 19 nen
input bool   InpPulse        = true;    // 20 nen
input bool   InpZenith       = true;    // 23 nen
input bool   InpApex         = true;    // 24 nen
input bool   InpEclipse      = true;    // 5 nen
input double InpFilter       = 0.50;    // bo loc giong MoonDog (0 = tat; 0.35 nhieu lenh hon; 0.60 it hon)
input int    InpMaxReentry   = 5;       // toi da so lan vao cung mot muc gia
input bool   InpBuy          = true;
input bool   InpSell         = true;

input group "=== Thoat lenh (gia) ==="
input double InpSl           = 2.0;
input double InpTp           = 15.0;
input double InpLockStart    = 1.0;     // lai cao nhat dat muc nay thi bat dau khoa
input double InpLockPct      = 50;      // khoa bao nhieu % lai cao nhat
input bool   InpLockPerModule = false;  // true = muc khoa rieng tung module (SET 2 cua ban goc), bo qua 2 dong tren

input group "=== Bao ve ==="
input double InpMaxSpreadGia = 0.25;
input double InpMaxSlipGia   = 1.50;    // khop xau hon gia dat qua muc nay thi dong ngay (0 = tat)
input double InpDailyLossPct = 5;       // lo trong ngay >= % thi nghi den mai (0 = tat)
input int    InpStartMin     = 1395;    // 1395 = 23:15 gio server: dat lenh cho lai, giu qua dem
input int    InpEndMin       = 1303;    // 1303 = 21:43: xoa lenh cho, nghi toi InpStartMin
input int    InpMonHour      = 5;       // thu 2 bat dau tu gio nay (ban goc: 05:00)
input bool   InpFriday       = true;    // giao dich thu 6 toi InpFriHour (sach huong dan ban goc: toi 18:00 UTC)
input int    InpFriHour      = 18;      // neu co: thu 6 tu gio nay xoa lenh cho
input int    InpServerGmt    = 0;       // gio server tru gio GMT (Exness = 0)
input bool   InpNews         = true;    // nghi quanh NFP, CPI, FOMC (lich MT5; KHONG chay trong Tester)
input int    InpNewsBefore   = 30;      // NFP, CPI: nghi truoc (phut)
input int    InpNewsAfter    = 60;      // NFP, CPI: nghi sau (phut)
input int    InpFomcBefore   = 60;      // FOMC: nghi truoc (phut)
input int    InpFomcAfter    = 150;     // FOMC: nghi sau (phut)

input group "=== Khac ==="
input long   InpMagic        = 20270130; // dung 5 so lien tiep
input bool   InpPanel        = true;

struct Mod { bool on; string name; int k, left, ageB, ageS; double ob, os, tp; };
Mod      M[5];
CTrade   trade;
datetime g_bar = 0, g_newsChk = 0;
int      g_day = -1;
double   g_dayEq = 0, g_net[5], g_slip = 0;
int      g_n[5], g_w[5], g_slipN = 0;
bool     g_halt = false, g_news = false, g_todo[10];
ulong    g_tk[];      // lai cao nhat cua tung lenh
double   g_pk[];

void SetM(const int i, const bool on, const string name, const int k, const int left, const int ageB, const int ageS, const double ob, const double os, const double tp)
  { M[i].on = on; M[i].name = name; M[i].k = k; M[i].left = left; M[i].ageB = ageB; M[i].ageS = ageS; M[i].ob = ob * 1e-4; M[i].os = os * 1e-4; M[i].tp = tp; }

//--- muc khoa lai rieng (sach huong dan V4.40): lai bat dau khoa (gia), % khoa. Nova, Pulse, Zenith, Apex, Eclipse
const double LOCK2[5][2] = { {1.25, 40}, {0.75, 50}, {0.50, 30}, {0.75, 50}, {1.00, 50} };

//--- bo loc: hoi quy logistic, khop voi luc MoonDog co/khong co lenh cho (2021-2025). Dong = module*2 + phia
//    he so: chan, ln ATR10 H1, da 12 nen/ATR14, lech MA144 H1, do thang D1 20 nen, ln ATR14 D1, thu 2, thu 3, 14-20h, 23-1h, 2-4h
const double CO[10][11] =
  {
   {-14.486,  -0.120,  -0.497,   0.622,  -2.484,   3.123,  -1.486,  -0.599,   2.050,   0.743,   0.747},  // Nova BUY
   {-21.986,   0.478,  -0.616,   0.494,  -5.035,   4.102,  -1.454,  -1.015,   2.329,   1.137,   0.804},  // Nova SELL
   {-15.475,  -0.076,  -0.521,   0.651,  -2.787,   3.295,  -1.555,  -0.641,   2.107,   0.793,   0.781},  // Pulse BUY
   {-28.985,   1.083,  -0.648,   0.444,  -5.517,   5.260,  -1.684,  -1.263,   2.162,   0.816,   0.769},  // Pulse SELL
   {-10.846,   0.322,  -0.522,   0.448,  -3.362,   2.467,  -1.926,  -1.041,   1.666,  -0.402,  -0.091},  // Zenith BUY
   {-28.708,   0.817,  -0.682,   0.403,  -5.611,   5.419,  -1.677,  -1.205,   2.202,   0.680,   0.531},  // Zenith SELL
   { -9.555,   0.479,  -0.532,   1.057,  -4.542,   2.059,  -1.549,  -0.680,   1.746,  -0.135,   0.082},  // Apex BUY
   {-23.549,   1.358,  -0.697,   1.027,  -6.827,   3.916,  -1.769,  -1.184,   2.186,   0.860,   0.646},  // Apex SELL
   {-30.675,   2.097,  -0.930,   1.246,  -5.407,   4.678,  -2.544,  -0.881,   2.293,   1.319,   1.483},  // Eclipse BUY
   {-37.315,   2.053,  -0.658,   0.826,  -5.903,   5.723,  -1.649,  -0.766,   1.947,   0.786,   0.653}   // Eclipse SELL
  };

int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Alert("Bot can tai khoan HEDGING"); return INIT_FAILED; }
   if(InpLot <= 0 || InpSl <= 0 || InpTp <= 0 || InpLockStart <= 0 || InpLockPct <= 0 || InpLockPct >= 100 || InpFilter < 0 || InpFilter >= 1 || InpMaxReentry < 1)
     { Alert("SAI INPUTS: InpLot, InpSl, InpTp, InpLockStart > 0; InpLockPct trong 1-99; InpFilter 0-0.99; InpMaxReentry >= 1"); return INIT_PARAMETERS_INCORRECT; }
   // khoang vao lenh: phan van cua gia (1e-4), do tu bao cao
   SetM(0, InpNova,    "Nova",    19, 25, 240, 150, 3.64, 5.04, InpTp);
   SetM(1, InpPulse,   "Pulse",   20, 25, 240, 210, 4.00, 6.84, InpTp);
   SetM(2, InpZenith,  "Zenith",  23, 25, 170, 210, 1.39, 6.37, InpTp);
   SetM(3, InpApex,    "Apex",    24, 26, 150, 150, 3.85, 6.78, MathMax(InpTp - 1.0, 0.5));   // ban goc: TP 14
   SetM(4, InpEclipse, "Eclipse",  5, 7, 180, 215, 6.87, 8.33, InpTp);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, true);
   g_bar = 0;
   string miss = "";
   for(int wd = 1; wd <= 5; wd++)
     { datetime a, b; if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)wd, 0, a, b)) miss += " Thu" + IntegerToString(wd + 1); }
   if(miss != "") Alert("CANH BAO: san dang dong phien:" + miss + ". Backtest luc nay se THIEU cac ngay do.");
   LoadStats();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) { Comment(""); }

int ModOf(const long magic) { long i = magic - InpMagic; return i >= 0 && i < 5 ? (int)i : -1; }
string Tag(const int i, const double lv) { return "Moon " + M[i].name + " " + DoubleToString(lv, 2); }

void LoadStats()
  {
   ArrayInitialize(g_net, 0); ArrayInitialize(g_n, 0); ArrayInitialize(g_w, 0);
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   long ids[];
   int  md[], n = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      int m = ModOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
      if(m < 0) continue;
      ArrayResize(ids, n + 1); ArrayResize(md, n + 1);
      ids[n] = HistoryDealGetInteger(tk, DEAL_POSITION_ID); md[n] = m; n++;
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
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN) m = ModOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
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
   if(ModOf(HistoryDealGetInteger(t.deal, DEAL_MAGIC)) < 0) return;
   ulong ord = (ulong)HistoryDealGetInteger(t.deal, DEAL_ORDER), pos = (ulong)HistoryDealGetInteger(t.deal, DEAL_POSITION_ID);
   double px = HistoryDealGetDouble(t.deal, DEAL_PRICE);
   int dir = HistoryDealGetInteger(t.deal, DEAL_TYPE) == DEAL_TYPE_BUY ? 1 : -1;
   if(!HistoryOrderSelect(ord)) return;
   double want = HistoryOrderGetDouble(ord, ORDER_PRICE_OPEN);
   if(want <= 0) return;
   double slip = dir * (px - want);
   g_slip += slip; g_slipN++;
   if(InpMaxSlipGia > 0 && slip > InpMaxSlipGia && PositionSelectByTicket(pos))
     { PrintFormat("Khop xau %.2f gia, dong lenh", slip); trade.PositionClose(pos); }
  }

//--- dinh (side 0) / day (side 1) H1 gan nhat con hieu luc; 0 = khong co, -1 = chua co du lieu
double FindLevel(const int i, const int side)
  {
   double p[];
   ArraySetAsSeries(p, true);
   int need = 300;
   int got = side == 0 ? CopyHigh(_Symbol, PERIOD_H1, 0, need, p) : CopyLow(_Symbol, PERIOD_H1, 0, need, p);
   if(got < need) return -1;
   double sg = side == 0 ? 1.0 : -1.0, mx = sg * p[0];
   for(int j = 1; j <= (side == 0 ? M[i].ageB : M[i].ageS); j++)
     {
      double v = sg * p[j];
      if(j > M[i].k && v > mx)
        {
         bool ok = true;
         for(int m = 1; m <= M[i].left && ok; m++) if(sg * p[j + m] > v) ok = false;
         if(ok) return p[j];
        }
      mx = MathMax(mx, v);
     }
   return 0;
  }

//--- da vao muc nay bao nhieu lan
int LevelUsed(const int i, const int side, const string tag)
  {
   if(!HistorySelect(TimeCurrent() - 60 * 86400, TimeCurrent() + 60)) return 999;
   ENUM_DEAL_TYPE want = side == 0 ? DEAL_TYPE_BUY : DEAL_TYPE_SELL;
   int n = 0;
   for(int h = HistoryDealsTotal() - 1; h >= 0; h--)
     {
      ulong tk = HistoryDealGetTicket(h);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic + i || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(HistoryDealGetInteger(tk, DEAL_TYPE) == want && HistoryDealGetString(tk, DEAL_COMMENT) == tag) n++;
     }
   return n;
  }

//--- ATR trung binh cong n nen da dong
double Atr(const ENUM_TIMEFRAMES tf, const int n)
  {
   double h[], l[], c[];
   ArraySetAsSeries(h, true); ArraySetAsSeries(l, true); ArraySetAsSeries(c, true);
   if(CopyHigh(_Symbol, tf, 1, n + 1, h) < n + 1 || CopyLow(_Symbol, tf, 1, n + 1, l) < n + 1 || CopyClose(_Symbol, tf, 1, n + 1, c) < n + 1) return 0;
   double s = 0;
   for(int j = 0; j < n; j++) s += MathMax(h[j], c[j + 1]) - MathMin(l[j], c[j + 1]);
   return s / n;
  }

//--- xac suat MoonDog co lenh cho luc nay; -1 = chua du du lieu
double Score(const int i, const int side, const int hour, const int dow)
  {
   double c[], d[];
   ArraySetAsSeries(c, true); ArraySetAsSeries(d, true);
   if(CopyClose(_Symbol, PERIOD_H1, 1, 144, c) < 144 || CopyClose(_Symbol, PERIOD_D1, 1, 21, d) < 21) return -1;
   double a10 = Atr(PERIOD_H1, 10), a14 = Atr(PERIOD_H1, 14), ad = Atr(PERIOD_D1, 14), ma = 0, path = 0, sg = side == 0 ? 1.0 : -1.0;
   if(a10 <= 0 || a14 <= 0 || ad <= 0) return -1;
   for(int j = 0; j < 144; j++) ma += c[j] / 144.0;
   for(int j = 0; j < 20; j++) path += MathAbs(d[j] - d[j + 1]);
   if(path <= 0) return -1;
   int r = i * 2 + side;
   double z = CO[r][0] + CO[r][1] * MathLog(a10 / c[0] * 1e4) + CO[r][2] * sg * (c[0] - c[12]) / a14 + CO[r][3] * sg * (c[0] / ma - 1.0) * 100.0
            + CO[r][4] * MathAbs(d[0] - d[20]) / path + CO[r][5] * MathLog(ad / d[0] * 1e4);
   if(dow == 1) z += CO[r][6];
   if(dow == 2) z += CO[r][7];
   if(hour >= 14 && hour < 21) z += CO[r][8];
   if(hour == 23 || hour < 2) z += CO[r][9];
   if(hour >= 2 && hour < 5) z += CO[r][10];
   return 1.0 / (1.0 + MathExp(-z));
  }

bool MyOrder(const ulong tk, int &i, int &side)
  {
   if(tk == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol) return false;
   i = ModOf(OrderGetInteger(ORDER_MAGIC));
   side = OrderGetInteger(ORDER_TYPE) == ORDER_TYPE_BUY_STOP ? 0 : 1;
   return i >= 0;
  }

bool MyPos(const ulong tk, int &i, int &side)
  {
   if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) return false;
   i = ModOf(PositionGetInteger(POSITION_MAGIC));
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
   double v = InpLot, tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE), st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(InpRiskPct > 0 && tv > 0) v = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0 / (InpSl * tv);
   if(st <= 0) st = 0.01;
   v = MathFloor(MathMin(v, InpMaxLot) / st + 1e-9) * st;
   v = MathMax(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   return NormalizeDouble(MathMin(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)), 2);
  }

//--- tra ve false neu can thu lai trong gio nay (spread rong, thieu du lieu)
bool Sync(const int i, const int side)
  {
   double lv = FindLevel(i, side);
   if(lv < 0) return false;
   if(lv > 0 && InpFilter > 0)
     {
      MqlDateTime g;
      TimeToStruct(TimeCurrent() - InpServerGmt * 3600, g);
      double pr = Score(i, side, g.hour, g.day_of_week);
      if(pr < 0) return false;
      if(pr <= InpFilter) lv = 0;
     }
   string tag = Tag(i, lv);
   int zi, zs;
   bool have = false;
   for(int z = OrdersTotal() - 1; z >= 0; z--)
     {
      ulong tk = OrderGetTicket(z);
      if(!MyOrder(tk, zi, zs) || zi != i || zs != side) continue;
      if(!have && lv > 0 && OrderGetString(ORDER_COMMENT) == tag) have = true;
      else trade.OrderDelete(tk);
     }
   if(have || lv == 0) return true;
   for(int z = PositionsTotal() - 1; z >= 0; z--) { ulong tk = PositionGetTicket(z); if(MyPos(tk, zi, zs) && zi == i && zs == side) return true; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), sg = side == 0 ? 1.0 : -1.0;
   if(ask - bid > InpMaxSpreadGia) return false;
   double minD = MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point, _Point);
   double entry = NormalizeDouble(lv * (1.0 - sg * (side == 0 ? M[i].ob : M[i].os)), _Digits);
   if(side == 0 ? entry - ask < minD : bid - entry < minD) return true;
   if(LevelUsed(i, side, tag) >= InpMaxReentry) return true;
   double lot = Lots(), mg = 0;
   if(!OrderCalcMargin(side == 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, entry, mg) || mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) return true;
   double sl = NormalizeDouble(entry - sg * InpSl, _Digits), tp = NormalizeDouble(entry + sg * M[i].tp, _Digits);
   trade.SetExpertMagicNumber(InpMagic + i);
   bool ok = side == 0 ? trade.BuyStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag)
                       : trade.SellStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag);
   if(!ok) PrintFormat("Dat lenh %s loi %d %s", tag, trade.ResultRetcode(), trade.ResultRetcodeDescription());
   return true;
  }

//--- khoa InpLockPct % lai cao nhat
void Lock()
  {
   int i, side, n = PositionsTotal();
   if(n == 0) { if(ArraySize(g_tk) > 0) { ArrayResize(g_tk, 0); ArrayResize(g_pk, 0); } return; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minD = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   for(int z = n - 1; z >= 0; z--)
     {
      ulong tk = PositionGetTicket(z);
      if(!MyPos(tk, i, side)) continue;
      double sg = side == 0 ? 1.0 : -1.0, px = side == 0 ? bid : ask;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double gain = sg * (px - op);
      int q = -1;
      for(int a = ArraySize(g_tk) - 1; a >= 0; a--) if(g_tk[a] == tk) { q = a; break; }
      if(q < 0) { q = ArraySize(g_tk); ArrayResize(g_tk, q + 1); ArrayResize(g_pk, q + 1); g_tk[q] = tk; g_pk[q] = 0; }
      g_pk[q] = MathMax(g_pk[q], gain);
      if(g_pk[q] < (InpLockPerModule ? LOCK2[i][0] : InpLockStart)) continue;
      double ns = NormalizeDouble(op + sg * g_pk[q] * (InpLockPerModule ? LOCK2[i][1] : InpLockPct) / 100.0, _Digits);
      if(sg * (px - ns) <= 0) { trade.PositionClose(tk); continue; }   // gia da qua muc khoa ma SL chua kip doi
      if(sl > 0 && sg * (ns - sl) < 0.02) continue;
      if(sg * (px - ns) <= minD) continue;
      trade.PositionModify(tk, ns, tp);
     }
  }

bool NewsNow()
  {
   if(!InpNews || MQLInfoInteger(MQL_TESTER)) return false;
   if(TimeCurrent() - g_newsChk < 60) return g_news;
   g_newsChk = TimeCurrent();
   g_news = false;
   MqlCalendarValue val[];
   datetime now = TimeTradeServer();
   int wb = MathMax(InpNewsBefore, InpFomcBefore), wa = MathMax(InpNewsAfter, InpFomcAfter);
   int n = CalendarValueHistory(val, now - wa * 60, now + wb * 60, NULL, "USD");
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(val[i].event_id, ev) || ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
      string nm = ev.name;
      StringToLower(nm);
      bool fomc = (StringFind(nm, "fomc") >= 0 && StringFind(nm, "minutes") < 0) || StringFind(nm, "fed interest rate") >= 0;
      bool data = StringFind(nm, "nonfarm payrolls") >= 0 || StringFind(nm, "cpi") >= 0;
      if(!fomc && !data) continue;
      long left = (long)(val[i].time - now);
      if(left <= (fomc ? InpFomcBefore : InpNewsBefore) * 60 && -left <= (fomc ? InpFomcAfter : InpNewsAfter) * 60) g_news = true;
     }
   return g_news;
  }

void Panel(const string state)
  {
   static uint last = 0;
   if(!InpPanel || GetTickCount() - last < 500) return;
   last = GetTickCount();
   string t = "MOONDOG EA (ban tu lam lai)  |  " + state + "\n";
   double sum = 0;
   int all = 0;
   for(int i = 0; i < 5; i++)
     {
      sum += g_net[i]; all += g_n[i];
      t += StringFormat("%s %s: %d lenh, thang %.0f%%, rong %.2f USD\n", M[i].name, M[i].on ? "BAT" : "TAT", g_n[i], g_n[i] > 0 ? 100.0 * g_w[i] / g_n[i] : 0.0, g_net[i]);
     }
   t += StringFormat("TONG rong (da tru phi): %.2f USD | TB %.2f moi lenh\nTruot gia luc vao TB: %.2f gia (%d lenh)", sum, all > 0 ? sum / all : 0.0, g_slipN > 0 ? g_slip / g_slipN : 0.0, g_slipN);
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
      string kd = StringFormat("KL_%I64d_day", InpMagic), ke = StringFormat("KL_%I64d_eq", InpMagic);
      double key = dt.year * 1000.0 + dt.day_of_year;
      bool live = !MQLInfoInteger(MQL_TESTER);
      if(live && GlobalVariableCheck(kd) && GlobalVariableGet(kd) == key) g_dayEq = GlobalVariableGet(ke);
      else if(live) { GlobalVariableSet(kd, key); GlobalVariableSet(ke, eq); }
     }
   if(!g_halt && InpDailyLossPct > 0 && eq <= g_dayEq * (1 - InpDailyLossPct / 100.0))
     { g_halt = true; Alert("Cham gioi han lo ngay, bot nghi den ngay mai"); }
   if(g_halt) { Flat(true, true); Panel("NGHI: gioi han lo ngay"); return; }
   Lock();
   int now = dt.hour * 60 + dt.min;
   bool rest = InpStartMin > InpEndMin ? (now >= InpEndMin && now < InpStartMin) : (now < InpStartMin || now >= InpEndMin);
   bool off = rest || dt.day_of_week == 0 || dt.day_of_week == 6 || (dt.day_of_week == 1 && dt.hour < InpMonHour) || (dt.day_of_week == 5 && (!InpFriday || dt.hour >= InpFriHour));
   bool news = NewsNow();
   if(off || news) { Flat(true, false); g_bar = 0; Panel(news ? "NGHI: tin NFP/CPI/FOMC" : "NGHI: ngoai gio"); return; }
   // giong ban mau: chi xet lai luc mo nen H1 (va luc het gio nghi)
   datetime bar = iTime(_Symbol, PERIOD_H1, 0);
   static datetime retry = 0;
   if(bar != g_bar) { g_bar = bar; retry = 0; ArrayInitialize(g_todo, true); }
   if(TimeCurrent() >= retry)
     {
      retry = TimeCurrent() + 5;
      for(int i = 0; i < 5; i++)
         for(int side = 0; side < 2; side++)
            if(g_todo[i * 2 + side] && M[i].on && (side == 0 ? InpBuy : InpSell)) g_todo[i * 2 + side] = !Sync(i, side);
     }
   Panel("DANG CHAY");
  }
//+------------------------------------------------------------------+
