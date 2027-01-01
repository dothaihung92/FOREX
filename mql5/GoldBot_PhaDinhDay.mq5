//+------------------------------------------------------------------+
//| GoldBot_PhaDinhDay.mq5   (XAUUSD, tai khoan HEDGING)             |
//| Pha dinh/day H1, 4 engine A-B-C-D, theo mo ta cong khai cua      |
//| "Scraper Gold". Code viet moi, KHONG phai code goc.              |
//| - Dinh H1 chua bi pha -> BUY STOP ngay duoi dinh; day -> SELL    |
//|   STOP ngay tren day. SL + TP co san, trailing khi co lai.       |
//| - Khong luoi, khong martingale, khong nhoi lenh lo.              |
//| SL/TP/trailing doc tu video; khoang dat lenh va cach tim dinh/day|
//| la UOC LUONG. Khoang cach tinh bang GIA (1 gia = 1 USD gia vang).|
//| CHUA bien dich/kiem thu tren MT5. Chi dung Tester / DEMO.        |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

enum ENUM_EXIT { EXIT_VIDEO = 0 /*Trailing sat nhu video*/, EXIT_WIDE = 1 /*Trailing rong*/, EXIT_NONE = 2 /*Chi SL/TP*/ };

input group "=== Chung ==="
input double    InpLot           = 0.01;
input double    InpLotPer1000    = 0;          // > 0: lot = so nay cho moi 1000 USD so du (0 = dung InpLot)
input ENUM_EXIT InpExit          = EXIT_VIDEO; // Kieu thoat lenh
input bool      InpBuy           = true;
input bool      InpSell          = true;
input long      InpMagic         = 20270110;   // dung 4 so lien tiep cho A-B-C-D
input double    InpMaxSpreadGia  = 0.50;       // khong dat lenh khi spread lon hon

input group "=== Trailing (gia) ==="
input double    InpVidStart      = 0.80;       // kieu video: bat dau khi lai
input double    InpVidDist       = 0.90;       // kieu video: SL cach gia
input double    InpWideStart     = 3.00;
input double    InpWideDist      = 3.00;

input group "=== Engine A: pha cau truc ngan ==="
input bool      InpA             = true;
input int       InpASwing        = 2;          // so nen H1 moi ben cua dinh/day
input int       InpALook         = 50;         // so nen H1 quet lai
input double    InpAOff          = 0.80;       // dat truoc dinh/day bao nhieu gia
input double    InpASl           = 5;
input double    InpATp           = 15;
input int       InpAMax          = 5;          // lenh mo + cho toi da moi chieu
input int       InpAExpireHours  = 72;
input group "=== Engine B: pha theo phien ==="
input bool      InpB             = true;
input int       InpBSwing        = 3;
input int       InpBLook         = 100;
input double    InpBOff          = 0.50;
input double    InpBSl           = 5;
input double    InpBTp           = 25;
input int       InpBFrom         = 75;         // phut trong ngay, gio SERVER (75 = 01:15)
input int       InpBTo           = 1335;       // 1335 = 22:15, het phien thi dong lenh B
input group "=== Engine C: dinh/day trung han ==="
input bool      InpC             = true;
input int       InpCSwing        = 5;
input int       InpCLook         = 200;
input double    InpCOff          = 1.20;
input double    InpCSl           = 10;
input double    InpCTp           = 25;
input group "=== Engine D: dinh/day lon ==="
input bool      InpD             = true;
input int       InpDSwing        = 10;
input int       InpDLook         = 400;
input double    InpDOff          = 1.20;
input double    InpDSl           = 8;
input double    InpDTp           = 17;

input group "=== Bao ve ==="
input double    InpDailyLossPct  = 5;          // lo trong ngay >= % thi dong het, nghi den mai (0 = tat)
input int       InpFridayHour    = 20;         // thu 6 tu gio nay (server): xoa lenh cho, khong dat moi (24 = tat)
input bool      InpNews          = false;      // nghi quanh tin USD manh (lich MT5, khong chay trong Tester)
input int       InpNewsMinutes   = 15;
input bool      InpPanel         = true;

struct Engine { bool on; int swing, look; double off, sl, tp; int maxn; };
Engine   E[4];
string   NAME[4] = {"A", "B", "C", "D"};
CTrade   trade;
datetime g_bar = 0, g_newsCheck = 0;
int      g_day = -1;
double   g_dayEq = 0, g_net[4];
int      g_n[4], g_w[4];
bool     g_halt = false, g_news = false;
ulong    g_vTk[];                // trailing ao khi san khong cho doi SL
double   g_vSl[];

void SetEngine(const int i, const bool on, const int sw, const int lk, const double off, const double sl, const double tp, const int mx)
  {
   E[i].on = on; E[i].swing = sw; E[i].look = lk; E[i].off = off; E[i].sl = sl; E[i].tp = tp; E[i].maxn = mx;
  }

int OnInit()
  {
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Alert("Bot can tai khoan HEDGING"); return INIT_FAILED; }
   SetEngine(0, InpA, InpASwing, InpALook, InpAOff, InpASl, InpATp, InpAMax);
   SetEngine(1, InpB, InpBSwing, InpBLook, InpBOff, InpBSl, InpBTp, 1);
   SetEngine(2, InpC, InpCSwing, InpCLook, InpCOff, InpCSl, InpCTp, 1);
   SetEngine(3, InpD, InpDSwing, InpDLook, InpDOff, InpDSl, InpDTp, 1);
   for(int i = 0; i < 4; i++)
      if(E[i].on && (E[i].swing < 1 || E[i].look <= 2 * E[i].swing || E[i].sl <= 0 || E[i].tp <= 0 || E[i].off < 0 || E[i].maxn < 1))
        { Alert("SAI INPUTS o engine " + NAME[i] + ": swing >= 1, look > 2 x swing, SL/TP > 0, off >= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpLot <= 0 || InpVidDist <= 0 || InpWideDist <= 0)
     { Alert("SAI INPUTS: InpLot, InpVidDist, InpWideDist phai > 0"); return INIT_PARAMETERS_INCORRECT; }
   trade.SetDeviationInPoints(30);
   trade.SetTypeFillingBySymbol(_Symbol);
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, true);
   g_bar = 0;
   LoadStats();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason) { Comment(""); }

int EngineOf(const long magic) { long k = magic - InpMagic; return k >= 0 && k < 4 ? (int)k : -1; }

//--- thong ke: lai/lo rong, da tru phi luc vao va luc ra
void LoadStats()
  {
   ArrayInitialize(g_net, 0); ArrayInitialize(g_n, 0); ArrayInitialize(g_w, 0);
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   for(int i = 0; i < HistoryDealsTotal(); i++) AddDeal(HistoryDealGetTicket(i));
  }

void AddDeal(const ulong tk)
  {
   int e = EngineOf(HistoryDealGetInteger(tk, DEAL_MAGIC));
   if(e < 0 || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) return;
   double v = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
   g_net[e] += v;
   if(HistoryDealGetInteger(tk, DEAL_ENTRY) == DEAL_ENTRY_IN) return;
   g_n[e]++;
   if(v + HistoryDealGetDouble(tk, DEAL_COMMISSION) > 0) g_w[e]++;      // uoc luong phi vao ~ phi ra
  }

void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type == TRADE_TRANSACTION_DEAL_ADD && HistoryDealSelect(t.deal)) AddDeal(t.deal);
  }

//--- dinh (s=0) / day (s=1) H1 gan nhat chua bi pha; 0 = khong co
double SwingLevel(const int e, const int s)
  {
   double p[];
   ArraySetAsSeries(p, true);
   int need = E[e].look + E[e].swing + 1;
   int got = s == 0 ? CopyHigh(_Symbol, PERIOD_H1, 0, need, p) : CopyLow(_Symbol, PERIOD_H1, 0, need, p);
   if(got < need) return 0;
   double sg = s == 0 ? 1.0 : -1.0, mx = sg * p[0];                     // p[0] = nen dang chay
   for(int j = 1; j <= E[e].look; j++)
     {
      double v = sg * p[j];
      if(j > E[e].swing && v >= mx)
        {
         bool ok = true;
         for(int m = 1; m <= E[e].swing && ok; m++) if(sg * p[j + m] > v) ok = false;
         if(ok) return p[j];
        }
      mx = MathMax(mx, v);
     }
   return 0;
  }

string Tag(const int e, const double level) { return "PD" + NAME[e] + " " + DoubleToString(level, 2); }

//--- moi dinh/day chi danh 1 lan (xem lich su 60 ngay)
bool LevelUsed(const int e, const int s, const string tag)
  {
   if(!HistorySelect(TimeCurrent() - 60 * 86400, TimeCurrent() + 60)) return true;
   ENUM_DEAL_TYPE want = s == 0 ? DEAL_TYPE_BUY : DEAL_TYPE_SELL;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic + e || HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(HistoryDealGetInteger(tk, DEAL_TYPE) == want && HistoryDealGetString(tk, DEAL_COMMENT) == tag) return true;
     }
   return false;
  }

bool MyOrder(const ulong tk, int &e, int &s)
  {
   if(tk == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol) return false;
   e = EngineOf(OrderGetInteger(ORDER_MAGIC));
   s = OrderGetInteger(ORDER_TYPE) == ORDER_TYPE_BUY_STOP ? 0 : 1;
   return e >= 0;
  }

bool MyPos(const ulong tk, int &e, int &s)
  {
   if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) return false;
   e = EngineOf(PositionGetInteger(POSITION_MAGIC));
   s = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 0 : 1;
   return e >= 0;
  }

void DeletePendings(const int only)            // only = -1: tat ca
  {
   int e, s;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(MyOrder(tk, e, s) && (only < 0 || e == only)) trade.OrderDelete(tk);
     }
  }

void ClosePositions(const int only)
  {
   int e, s;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(MyPos(tk, e, s) && (only < 0 || e == only)) trade.PositionClose(tk);
     }
  }

double Lots()
  {
   double v = InpLotPer1000 > 0 ? AccountInfoDouble(ACCOUNT_BALANCE) / 1000.0 * InpLotPer1000 : InpLot;
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 0.01;
   v = MathFloor(v / st + 1e-9) * st;
   v = MathMax(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   return NormalizeDouble(MathMin(v, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)), 2);
  }

void Place(const int e, const int s)
  {
   double lv = SwingLevel(e, s);
   string tag = Tag(e, lv);
   double sg = s == 0 ? 1.0 : -1.0;
   int pos = 0, pend = 0, pe, ps;
   double best = 0;
   bool same = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(MyPos(tk, pe, ps) && pe == e && ps == s) pos++;
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(!MyOrder(tk, pe, ps) || pe != e || ps != s) continue;
      if(OrderGetString(ORDER_COMMENT) == tag) { same = true; pend++; continue; }
      bool old = e == 0 ? TimeCurrent() - (datetime)OrderGetInteger(ORDER_TIME_SETUP) > InpAExpireHours * 3600 : lv > 0;
      if(old && trade.OrderDelete(tk)) continue;                        // A: het han; B-C-D: thay bang dinh/day moi
      pend++;
      double op = sg * OrderGetDouble(ORDER_PRICE_OPEN);
      if(pend == 1 || best == 0 || op < best) best = op;
     }
   if(lv <= 0 || same || pos + pend >= E[e].maxn) return;
   double entry = NormalizeDouble(lv - sg * E[e].off, _Digits);
   if(best != 0 && sg * entry >= best) return;                          // A: chi them lenh cho gan gia hon
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minD = MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point, _Point);
   if(ask - bid > InpMaxSpreadGia) return;
   if(s == 0 ? entry - ask < minD : bid - entry < minD) return;         // gia da qua muc
   if(LevelUsed(e, s, tag)) return;
   double lot = Lots(), mg = 0;
   if(!OrderCalcMargin(s == 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, entry, mg) || mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) return;
   double sl = NormalizeDouble(entry - sg * E[e].sl, _Digits), tp = NormalizeDouble(entry + sg * E[e].tp, _Digits);
   trade.SetExpertMagicNumber(InpMagic + e);
   bool ok = s == 0 ? trade.BuyStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag)
                    : trade.SellStop(lot, entry, _Symbol, sl, tp, ORDER_TIME_GTC, 0, tag);
   if(!ok) PrintFormat("Dat lenh %s loi %d %s", tag, trade.ResultRetcode(), trade.ResultRetcodeDescription());
  }

int VIndex(const ulong tk)
  {
   for(int i = ArraySize(g_vTk) - 1; i >= 0; i--) if(g_vTk[i] == tk) return i;
   return -1;
  }

void Trail()
  {
   if(InpExit == EXIT_NONE) return;
   double start = InpExit == EXIT_VIDEO ? InpVidStart : InpWideStart;
   double dist  = InpExit == EXIT_VIDEO ? InpVidDist : InpWideDist;
   double minD = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int e, s;
   if(PositionsTotal() == 0 && ArraySize(g_vTk) > 0) { ArrayResize(g_vTk, 0); ArrayResize(g_vSl, 0); }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(!MyPos(tk, e, s)) continue;
      double sg = s == 0 ? 1.0 : -1.0, px = s == 0 ? bid : ask;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      int v = VIndex(tk);
      if(v >= 0 && sg * (px - g_vSl[v]) <= 0) { trade.PositionClose(tk); continue; }
      if(sg * (px - op) < start) continue;
      double ns = NormalizeDouble(px - sg * dist, _Digits);
      if(sl > 0 && sg * (ns - sl) < 0.05) continue;
      if(dist > minD && trade.PositionModify(tk, ns, tp)) continue;
      if(v < 0) { v = ArraySize(g_vTk); ArrayResize(g_vTk, v + 1); ArrayResize(g_vSl, v + 1); g_vTk[v] = tk; g_vSl[v] = ns; }
      else if(sg * (ns - g_vSl[v]) > 0) g_vSl[v] = ns;
     }
  }

bool NewsNow()
  {
   if(!InpNews || MQLInfoInteger(MQL_TESTER)) return false;
   if(TimeCurrent() - g_newsCheck < 60) return g_news;
   g_newsCheck = TimeCurrent();
   g_news = false;
   MqlCalendarValue val[];
   datetime now = TimeTradeServer();
   int n = CalendarValueHistory(val, now - InpNewsMinutes * 60, now + InpNewsMinutes * 60, NULL, "USD");
   for(int i = 0; i < n; i++)
     {
      MqlCalendarEvent ev;
      if(CalendarEventById(val[i].event_id, ev) && ev.importance == CALENDAR_IMPORTANCE_HIGH) g_news = true;
     }
   return g_news;
  }

void Panel(const string state)
  {
   static uint last = 0;
   if(!InpPanel || GetTickCount() - last < 500) return;
   last = GetTickCount();
   string t = "PHA DINH/DAY H1  |  " + state + "\n";
   double sum = 0;
   for(int i = 0; i < 4; i++)
     {
      sum += g_net[i];
      t += StringFormat("Engine %s: %s  %d lenh, thang %.0f%%, rong %.2f USD\n", NAME[i], E[i].on ? "BAT" : "TAT", g_n[i], g_n[i] > 0 ? 100.0 * g_w[i] / g_n[i] : 0.0, g_net[i]);
     }
   t += StringFormat("TONG rong (da tru phi): %.2f USD", sum);
   Comment(t);
  }

void OnTick()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(dt.day_of_year != g_day) { g_day = dt.day_of_year; g_dayEq = eq; g_halt = false; }
   if(!g_halt && InpDailyLossPct > 0 && eq <= g_dayEq * (1 - InpDailyLossPct / 100.0))
     { g_halt = true; Alert("Cham gioi han lo ngay, bot nghi den ngay mai"); }
   if(g_halt) { DeletePendings(-1); ClosePositions(-1); Panel("NGHI: cham gioi han lo ngay"); return; }

   Trail();
   int mins = dt.hour * 60 + dt.min;
   bool inB = mins >= InpBFrom && mins < InpBTo;
   if(!inB) { DeletePendings(1); ClosePositions(1); }
   bool friday = dt.day_of_week == 5 && dt.hour >= InpFridayHour;
   bool news = NewsNow();
   if(friday || news) { DeletePendings(-1); g_bar = 0; Panel(friday ? "NGHI: cuoi tuan" : "NGHI: tin USD manh"); return; }

   datetime bar = iTime(_Symbol, PERIOD_M15, 0);                        // quet lai moi nen M15
   if(bar != g_bar)
     {
      g_bar = bar;
      for(int e = 0; e < 4; e++)
        {
         if(!E[e].on || (e == 1 && !inB)) continue;
         if(InpBuy)  Place(e, 0);
         if(InpSell) Place(e, 1);
        }
     }
   Panel("DANG CHAY");
  }
//+------------------------------------------------------------------+
