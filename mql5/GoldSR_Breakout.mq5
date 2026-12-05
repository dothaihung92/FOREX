//+------------------------------------------------------------------+
//| GoldSR_Breakout.mq5                                              |
//| Indicator MT5: tu ve vung khang cu / ho tro, cham diem "sap pha" |
//| (0-7) cho chieu len/xuong, canh bao popup / push / am thanh.      |
//|                                                                  |
//| Gan vao chart XAUUSD khung M15 (hoac M5/M30; khung chart <= H1). |
//| Cong cu ho tro quyet dinh, KHONG phai loi khuyen dau tu va       |
//| khong dam bao co lai. CHUA duoc bien dich/kiem thu tren MT5 that.|
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

input group "=== Vung S/R ==="
input ENUM_TIMEFRAMES InpTF1       = PERIOD_H1;  // Khung pivot 1
input ENUM_TIMEFRAMES InpTF2       = PERIOD_H4;  // Khung pivot 2
input int    InpPivotLen           = 5;          // Pivot trai/phai (so nen)
input int    InpScanBars           = 600;        // So nen moi khung de quet pivot
input double InpZoneW              = 0.5;        // Do rong gop vung (x ATR H1)
input int    InpMinTouch           = 2;          // So lan cham toi thieu
input int    InpMaxSide            = 3;          // So vung ve moi phia
input int    InpDrawBars           = 300;        // Vung keo dai ve trai (nen)

input group "=== Canh bao pha ==="
input double InpProxATR            = 0.6;        // Gan vung khi cach <= x ATR chart
input double InpBrkBuf             = 0.15;       // Dem xac nhan pha (x ATR chart)
input int    InpNearScore          = 4;          // Diem GAN PHA >=
input int    InpReadyScore         = 6;          // Diem SAP PHA >=

input group "=== Thong bao ==="
input bool   InpPopup              = true;       // Popup Alert()
input bool   InpPush               = false;      // Push len dien thoai (can MetaQuotes ID)
input bool   InpSound              = true;       // Am thanh
input bool   InpEmail              = false;      // Email
input bool   InpShowPanel          = true;       // Hien bang trang thai

struct Zone { double top; double bot; int cnt; };

Zone     g_zones[];
int      hATRc, hATR5, hATR20, hATRH1, hRSI;
int      hE50_1h, hE100_1h, hE50_4h, hE100_4h;
datetime g_lastBar   = 0;
int      g_lastSt    = 0;
bool     g_firstRun  = true;
datetime g_upTime    = 0, g_dnTime = 0;
double   g_upLvl     = 0, g_dnLvl  = 0;

//+------------------------------------------------------------------+
double Get(const int h, const int shift)
  {
   double b[1];
   if(CopyBuffer(h, 0, shift, 1, b) != 1) return EMPTY_VALUE;
   return b[0];
  }
//+------------------------------------------------------------------+
int OnInit()
  {
   hATRc    = iATR(_Symbol, _Period, 14);
   hATR5    = iATR(_Symbol, _Period, 5);
   hATR20   = iATR(_Symbol, _Period, 20);
   hATRH1   = iATR(_Symbol, InpTF1, 14);
   hRSI     = iRSI(_Symbol, _Period, 14, PRICE_CLOSE);
   hE50_1h  = iMA(_Symbol, PERIOD_H1, 50,  0, MODE_EMA, PRICE_CLOSE);
   hE100_1h = iMA(_Symbol, PERIOD_H1, 100, 0, MODE_EMA, PRICE_CLOSE);
   hE50_4h  = iMA(_Symbol, PERIOD_H4, 50,  0, MODE_EMA, PRICE_CLOSE);
   hE100_4h = iMA(_Symbol, PERIOD_H4, 100, 0, MODE_EMA, PRICE_CLOSE);
   if(hATRc == INVALID_HANDLE || hATR5 == INVALID_HANDLE || hATR20 == INVALID_HANDLE ||
      hATRH1 == INVALID_HANDLE || hRSI == INVALID_HANDLE || hE50_1h == INVALID_HANDLE ||
      hE100_1h == INVALID_HANDLE || hE50_4h == INVALID_HANDLE || hE100_4h == INVALID_HANDLE)
     {
      Print("GoldSR: khong tao duoc handle chi bao, ma loi ", GetLastError());
      return INIT_FAILED;
     }
   IndicatorSetString(INDICATOR_SHORTNAME, "GoldSR Breakout");
   return INIT_SUCCEEDED;
  }
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   int hs[] = {hATRc, hATR5, hATR20, hATRH1, hRSI, hE50_1h, hE100_1h, hE50_4h, hE100_4h};
   for(int i = 0; i < ArraySize(hs); i++)
      if(hs[i] != INVALID_HANDLE) IndicatorRelease(hs[i]);
   ObjectsDeleteAll(0, "GSR_");
   ObjectsDeleteAll(0, "GSRM_");
  }
//+------------------------------------------------------------------+
//| Pivot dinh/day tren khung tf (chi nen da dong)                    |
//+------------------------------------------------------------------+
void PushLevel(double &lv[], const double v)
  {
   for(int i = 0; i < ArraySize(lv); i++)
      if(lv[i] == v) return;               // trung gia (pivot 1h va 4h) -> khong dem 2 lan
   int s = ArraySize(lv);
   ArrayResize(lv, s + 1);
   lv[s] = v;
  }

void CollectPivots(const ENUM_TIMEFRAMES tf, double &lv[])
  {
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, tf, 0, InpScanBars, r);
   int L = InpPivotLen;
   if(n < 2 * L + 3) return;
   for(int i = L + 1; i <= n - 1 - L; i++)   // i-L >= 1: bo nen dang chay
     {
      bool ph = true, pl = true;
      for(int k = 1; k <= L; k++)
        {
         if(r[i].high <= r[i - k].high) ph = false;   // phai cao hon cac nen moi hon
         if(r[i].high <  r[i + k].high) ph = false;   // va >= cac nen cu hon
         if(r[i].low  >= r[i - k].low)  pl = false;
         if(r[i].low  >  r[i + k].low)  pl = false;
        }
      if(ph) PushLevel(lv, r[i].high);
      if(pl) PushLevel(lv, r[i].low);
     }
  }

void AddZone(const double lo, const double hi, const int cnt, const double tol)
  {
   if(cnt < InpMinTouch) return;
   double mid  = (lo + hi) / 2.0;
   double half = MathMax((hi - lo) / 2.0, tol * 0.25);
   int s = ArraySize(g_zones);
   ArrayResize(g_zones, s + 1);
   g_zones[s].top = mid + half;
   g_zones[s].bot = mid - half;
   g_zones[s].cnt = cnt;
  }

bool BuildZones()
  {
   ArrayResize(g_zones, 0);
   double atrH = Get(hATRH1, 1);
   if(atrH == EMPTY_VALUE || atrH <= 0) return false;
   double tol = InpZoneW * atrH;
   double lv[];
   CollectPivots(InpTF1, lv);
   CollectPivots(InpTF2, lv);
   int n = ArraySize(lv);
   if(n == 0) return true;
   ArraySort(lv);
   double lo = lv[0], hi = lv[0];
   int cnt = 1;
   for(int i = 1; i < n; i++)
     {
      if(lv[i] - lo <= tol) { hi = lv[i]; cnt++; }
      else { AddZone(lo, hi, cnt, tol); lo = lv[i]; hi = lv[i]; cnt = 1; }
     }
   AddZone(lo, hi, cnt, tol);
   return true;
  }

// Khang cu gan nhat: vung co dinh > gia (dinh thap nhat). Ho tro: vung co day < gia (day cao nhat).
bool NearestRes(const double px, Zone &z)
  {
   bool f = false; double best = 1e10;
   for(int i = 0; i < ArraySize(g_zones); i++)
      if(g_zones[i].top > px && g_zones[i].top - px < best) { best = g_zones[i].top - px; z = g_zones[i]; f = true; }
   return f;
  }
bool NearestSup(const double px, Zone &z)
  {
   bool f = false; double best = 1e10;
   for(int i = 0; i < ArraySize(g_zones); i++)
      if(g_zones[i].bot < px && px - g_zones[i].bot < best) { best = px - g_zones[i].bot; z = g_zones[i]; f = true; }
   return f;
  }
//+------------------------------------------------------------------+
//| Do doc (slope) cua hoi quy tuyen tinh qua 8 nen da dong            |
//+------------------------------------------------------------------+
double Slope8(const bool useLow)
  {
   double sx = 0, sy = 0, sxy = 0, sxx = 0;
   for(int j = 0; j < 8; j++)
     {
      int shift = 8 - j;                   // j=0 la nen cu nhat
      double y = useLow ? iLow(_Symbol, _Period, shift) : iHigh(_Symbol, _Period, shift);
      sx += j; sy += y; sxy += j * y; sxx += (double)j * j;
     }
   double den = 8 * sxx - sx * sx;
   return den == 0 ? 0 : (8 * sxy - sx * sy) / den;
  }

bool VolumeOk()
  {
   double a3 = 0, a20 = 0;
   for(int s = 1; s <= 20; s++)
     {
      double v = (double)iVolume(_Symbol, _Period, s);
      a20 += v;
      if(s <= 3) a3 += v;
     }
   return (a3 / 3.0) > (a20 / 20.0);
  }

//+------------------------------------------------------------------+
//| Ve vung S/R                                                       |
//+------------------------------------------------------------------+
void SortByDist(int &idx[], double &d[])
  {
   int n = ArraySize(idx);
   for(int a = 0; a < n - 1; a++)
      for(int b = 0; b < n - 1 - a; b++)
         if(d[b] > d[b + 1])
           {
            double td = d[b]; d[b] = d[b + 1]; d[b + 1] = td;
            int ti = idx[b]; idx[b] = idx[b + 1]; idx[b + 1] = ti;
           }
  }

void DrawZone(const int k, const Zone &z, const color col, const string tag, const datetime tL, const datetime tR)
  {
   string nm = "GSR_Z_" + IntegerToString(k);
   ObjectCreate(0, nm, OBJ_RECTANGLE, 0, tL, z.top, tR, z.bot);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, ColorToARGB(col, 70));
   ObjectSetInteger(0, nm, OBJPROP_FILL, true);
   ObjectSetInteger(0, nm, OBJPROP_BACK, true);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   string tn = "GSR_T_" + IntegerToString(k);
   ObjectCreate(0, tn, OBJ_TEXT, 0, tR, (z.top + z.bot) / 2.0);
   ObjectSetString(0, tn, OBJPROP_TEXT, tag + " " + DoubleToString(z.bot, 1) + "-" + DoubleToString(z.top, 1) + " x" + IntegerToString(z.cnt));
   ObjectSetInteger(0, tn, OBJPROP_COLOR, col);
   ObjectSetInteger(0, tn, OBJPROP_ANCHOR, ANCHOR_LEFT);
   ObjectSetInteger(0, tn, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, tn, OBJPROP_SELECTABLE, false);
  }

void DrawZones(const double px)
  {
   ObjectsDeleteAll(0, "GSR_Z_");
   ObjectsDeleteAll(0, "GSR_T_");
   int nb = Bars(_Symbol, _Period);
   datetime tL = iTime(_Symbol, _Period, MathMin(InpDrawBars, nb - 1));
   datetime tR = iTime(_Symbol, _Period, 0) + (datetime)(PeriodSeconds() * 25);
   int nz = ArraySize(g_zones);
   int ires[], isup[], iin[];
   double dres[], dsup[];
   for(int i = 0; i < nz; i++)
     {
      double mid = (g_zones[i].top + g_zones[i].bot) / 2.0;
      bool inside = (px >= g_zones[i].bot && px <= g_zones[i].top);
      if(inside)
        { int s1 = ArraySize(iin); ArrayResize(iin, s1 + 1); iin[s1] = i; }
      else if(mid > px)
        { int s2 = ArraySize(ires); ArrayResize(ires, s2 + 1); ArrayResize(dres, s2 + 1); ires[s2] = i; dres[s2] = g_zones[i].bot - px; }
      else
        { int s3 = ArraySize(isup); ArrayResize(isup, s3 + 1); ArrayResize(dsup, s3 + 1); isup[s3] = i; dsup[s3] = px - g_zones[i].top; }
     }
   SortByDist(ires, dres);
   SortByDist(isup, dsup);
   int k = 0;
   for(int a = 0; a < ArraySize(iin); a++)
      DrawZone(k++, g_zones[iin[a]], clrOrange, "TRONG VUNG", tL, tR);
   for(int b = 0; b < MathMin(InpMaxSide, ArraySize(ires)); b++)
      DrawZone(k++, g_zones[ires[b]], clrRed, "KC", tL, tR);
   for(int c = 0; c < MathMin(InpMaxSide, ArraySize(isup)); c++)
      DrawZone(k++, g_zones[isup[c]], clrLime, "HT", tL, tR);
  }

//+------------------------------------------------------------------+
//| Bang trang thai                                                   |
//+------------------------------------------------------------------+
void PanelLine(const int row, const string text, const color col)
  {
   string nm = "GSR_P_" + IntegerToString(row);
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 10);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 20 + row * 16);
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
     }
   ObjectSetString(0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, col);
  }

void Notify(const string msg)
  {
   if(InpPopup) Alert(msg);
   if(InpPush)  SendNotification(msg);
   if(InpEmail) SendMail("GoldSR", msg);
   if(InpSound) PlaySound("alert.wav");
   Print(msg);
  }

//+------------------------------------------------------------------+
//| Danh gia tren nen vua dong (shift 1)                              |
//+------------------------------------------------------------------+
bool EvaluateBar()
  {
   if(!BuildZones()) return false;
   double c1 = iClose(_Symbol, _Period, 1), c2 = iClose(_Symbol, _Period, 2);
   double atrC = Get(hATRc, 1), atr5 = Get(hATR5, 1), atr20 = Get(hATR20, 1), rsi = Get(hRSI, 1);
   double e50h = Get(hE50_1h, 1), e100h = Get(hE100_1h, 1), e50f = Get(hE50_4h, 1), e100f = Get(hE100_4h, 1);
   if(atrC == EMPTY_VALUE || atr5 == EMPTY_VALUE || atr20 == EMPTY_VALUE || rsi == EMPTY_VALUE ||
      e50h == EMPTY_VALUE || e100h == EMPTY_VALUE || e50f == EMPTY_VALUE || e100f == EMPTY_VALUE || atrC <= 0)
      return false;

   double h1c = iClose(_Symbol, PERIOD_H1, 1), h4c = iClose(_Symbol, PERIOD_H4, 1);
   bool up1h = h1c > e50h && e50h > e100h, dn1h = h1c < e50h && e50h < e100h;
   bool up4h = h4c > e50f && e50f > e100f, dn4h = h4c < e50f && e50f < e100f;
   bool squeeze = atr5 < 0.75 * atr20;
   bool volOk = VolumeOk();

   Zone R, S, Rp, Sp;
   bool hasR = NearestRes(c1, R), hasS = NearestSup(c1, S);
   bool hasRp = NearestRes(c2, Rp), hasSp = NearestSup(c2, Sp);   // tinh theo gia nen truoc

   double distR = hasR ? MathMax(R.bot - c1, 0.0) : 0;
   double distS = hasS ? MathMax(c1 - S.top, 0.0) : 0;
   bool upProx = hasR && distR <= InpProxATR * atrC;
   bool dnProx = hasS && distS <= InpProxATR * atrC;

   int scoreUp = (upProx ? 1 : 0) + (squeeze ? 1 : 0) + (Slope8(true)  > 0 ? 1 : 0) + (volOk ? 1 : 0) + (up1h ? 1 : 0) + (up4h ? 1 : 0) + ((rsi >= 55 && rsi <= 70) ? 1 : 0);
   int scoreDn = (dnProx ? 1 : 0) + (squeeze ? 1 : 0) + (Slope8(false) < 0 ? 1 : 0) + (volOk ? 1 : 0) + (dn1h ? 1 : 0) + (dn4h ? 1 : 0) + ((rsi >= 30 && rsi <= 45) ? 1 : 0);

   bool nearUp  = upProx && scoreUp >= InpNearScore  && scoreUp < InpReadyScore;
   bool readyUp = upProx && scoreUp >= InpReadyScore;
   bool nearDn  = dnProx && scoreDn >= InpNearScore  && scoreDn < InpReadyScore;
   bool readyDn = dnProx && scoreDn >= InpReadyScore;

   // Su kien pha / pha gia (nen shift 1 dong cua)
   datetime t1 = iTime(_Symbol, _Period, 1);
   long ps = PeriodSeconds();
   bool brkUp = hasRp && c1 > Rp.top + InpBrkBuf * atrC && c2 <= Rp.top;
   bool brkDn = hasSp && c1 < Sp.bot - InpBrkBuf * atrC && c2 >= Sp.bot;
   if(brkUp) { g_upTime = t1; g_upLvl = Rp.top; }
   if(brkDn) { g_dnTime = t1; g_dnLvl = Sp.bot; }
   bool fakeUp = g_upTime != 0 && t1 > g_upTime && (t1 - g_upTime) <= 3 * ps && c1 < g_upLvl;
   bool fakeDn = g_dnTime != 0 && t1 > g_dnTime && (t1 - g_dnTime) <= 3 * ps && c1 > g_dnLvl;
   bool upActive = g_upTime != 0 && !fakeUp && (t1 - g_upTime) <= 3 * ps;
   bool dnActive = g_dnTime != 0 && !fakeDn && (t1 - g_dnTime) <= 3 * ps;
   if(fakeUp || (g_upTime != 0 && (t1 - g_upTime) > 3 * ps)) g_upTime = 0;
   if(fakeDn || (g_dnTime != 0 && (t1 - g_dnTime) > 3 * ps)) g_dnTime = 0;

   int st = 0; string txt = "CHUA"; color col = clrGray;
   if(brkUp)         { st = 3;  txt = "DA PHA LEN (dong nen)";  col = clrLime; }
   else if(brkDn)    { st = -3; txt = "DA PHA XUONG (dong nen)"; col = clrRed; }
   else if(fakeUp)   { st = 4;  txt = "PHA GIA LEN";            col = clrOrange; }
   else if(fakeDn)   { st = -4; txt = "PHA GIA XUONG";          col = clrOrange; }
   else if(upActive) { st = 5;  txt = "DA PHA LEN - cho retest"; col = clrLime; }
   else if(dnActive) { st = -5; txt = "DA PHA XUONG - cho retest"; col = clrRed; }
   else if(readyUp)  { st = 2;  txt = "SAP PHA LEN";            col = clrLime; }
   else if(readyDn)  { st = -2; txt = "SAP PHA XUONG";          col = clrRed; }
   else if(nearUp)   { st = 1;  txt = "GAN PHA LEN";            col = clrYellow; }
   else if(nearDn)   { st = -1; txt = "GAN PHA XUONG";          col = clrYellow; }

   DrawZones(c1);

   if(InpShowPanel)
     {
      PanelLine(0, "Trang thai: " + txt, col);
      PanelLine(1, hasR ? "Khang cu: " + DoubleToString(R.bot, 1) + "-" + DoubleToString(R.top, 1) + " (cach " + DoubleToString(distR, 1) + ")" : "Khang cu: -", clrTomato);
      PanelLine(2, hasS ? "Ho tro: "  + DoubleToString(S.bot, 1) + "-" + DoubleToString(S.top, 1) + " (cach " + DoubleToString(distS, 1) + ")" : "Ho tro: -", clrLimeGreen);
      PanelLine(3, "Diem len/xuong: " + IntegerToString(scoreUp) + "/7 | " + IntegerToString(scoreDn) + "/7", clrWhite);
      PanelLine(4, "Volume: " + (volOk ? "tang" : "binh thuong") + "  RSI: " + DoubleToString(rsi, 1), clrWhite);
     }

   // Mui ten danh dau su kien (khong bi xoa khi ve lai vung)
   if(brkUp || brkDn || fakeUp || fakeDn)
     {
      string an = "GSRM_" + IntegerToString((long)t1);
      bool upSide = brkUp || fakeDn;
      ObjectCreate(0, an, OBJ_ARROW, 0, t1, upSide ? iLow(_Symbol, _Period, 1) : iHigh(_Symbol, _Period, 1));
      ObjectSetInteger(0, an, OBJPROP_ARROWCODE, upSide ? 233 : 234);
      ObjectSetInteger(0, an, OBJPROP_COLOR, (fakeUp || fakeDn) ? clrOrange : (upSide ? clrLime : clrRed));
     }

   // Thong bao khi trang thai doi sang GAN/SAP/PHA/PHA GIA (khong bao luc moi load)
   if(!g_firstRun && st != g_lastSt && st != 0 && MathAbs(st) <= 4)
      Notify(StringFormat("%s GoldSR: %s | gia %.2f | KC %s | HT %s", _Symbol, txt, c1,
                          hasR ? DoubleToString(R.bot, 1) + "-" + DoubleToString(R.top, 1) : "-",
                          hasS ? DoubleToString(S.bot, 1) + "-" + DoubleToString(S.top, 1) : "-"));
   g_lastSt = st;
   g_firstRun = false;
   ChartRedraw();
   return true;
  }
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[],
                const double &open[], const double &high[], const double &low[], const double &close[],
                const long &tick_volume[], const long &volume[], const int &spread[])
  {
   if(rates_total < 150) return 0;
   datetime cur = iTime(_Symbol, _Period, 0);
   if(cur != g_lastBar)                    // chi danh gia 1 lan moi khi mo nen moi
     {
      if(EvaluateBar()) g_lastBar = cur;   // neu chi bao chua san sang, thu lai o tick sau
     }
   return rates_total;
  }
//+------------------------------------------------------------------+
