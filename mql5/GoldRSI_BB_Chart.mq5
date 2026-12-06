//+------------------------------------------------------------------+
//| GoldRSI_BB_Chart.mq5  (CUA SO GIA)                               |
//| Ve Bollinger(20,2) len bieu do gia + mui ten tin hieu cua EA     |
//| GoldBot_RSI_BB_Recovery: RSI<=20 & %B<=0.2 -> BUY ;              |
//| RSI>=80 & %B>=0.8 -> SELL (chi nen DAU tien cua vung).           |
//| Tu dong them cua so con RSI(14) co moc 20/80 (GoldRSI_Panel).    |
//| Bang trang thai goc trai: RSI, %B, trang thai hien tai.          |
//| CHUA bien dich tren MT5 that - bien dich bang MetaEditor (F7).   |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   5
#property indicator_label1  "BB tren"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrDodgerBlue
#property indicator_label2  "BB giua"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrGray
#property indicator_style2  STYLE_DOT
#property indicator_label3  "BB duoi"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrDodgerBlue
#property indicator_label4  "BUY"
#property indicator_type4   DRAW_ARROW
#property indicator_color4  clrLime
#property indicator_width4  3
#property indicator_label5  "SELL"
#property indicator_type5   DRAW_ARROW
#property indicator_color5  clrRed
#property indicator_width5  3

input int    InpRsiPeriod = 14;
input double InpRsiLow    = 20.0;
input double InpRsiHigh   = 80.0;
input int    InpBbPeriod  = 20;
input double InpBbDev     = 2.0;
input double InpPbLow     = 0.20;
input double InpPbHigh    = 0.80;
input bool   InpShowRsiWindow = true;   // tu them cua so RSI duoi bieu do
input bool   InpAlerts    = true;       // popup khi co tin hieu tren nen vua dong
input bool   InpPush      = false;

double bUp[], bMid[], bLo[], bBuy[], bSell[];
int hRSI = INVALID_HANDLE, hBB = INVALID_HANDLE;
datetime g_alertBar = 0;
const string PFX = "GRB_";

int OnInit()
  {
   SetIndexBuffer(0, bUp, INDICATOR_DATA); SetIndexBuffer(1, bMid, INDICATOR_DATA); SetIndexBuffer(2, bLo, INDICATOR_DATA);
   SetIndexBuffer(3, bBuy, INDICATOR_DATA); SetIndexBuffer(4, bSell, INDICATOR_DATA);
   PlotIndexSetInteger(3, PLOT_ARROW, 233); PlotIndexSetInteger(4, PLOT_ARROW, 234);   // mui ten len / xuong
   PlotIndexSetDouble(3, PLOT_EMPTY_VALUE, EMPTY_VALUE); PlotIndexSetDouble(4, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE); PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, EMPTY_VALUE); PlotIndexSetDouble(2, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   hRSI = iRSI(_Symbol, _Period, InpRsiPeriod, PRICE_CLOSE);
   hBB  = iBands(_Symbol, _Period, InpBbPeriod, 0, InpBbDev, PRICE_CLOSE);
   if(hRSI == INVALID_HANDLE || hBB == INVALID_HANDLE) return INIT_FAILED;
   if(InpShowRsiWindow)
     {
      int hp = iCustom(_Symbol, _Period, "GoldRSI_Panel", InpRsiPeriod, InpRsiLow, InpRsiHigh);
      if(hp != INVALID_HANDLE) ChartIndicatorAdd(0, 1, hp);
      else Print("Chua co GoldRSI_Panel - bien dich file GoldRSI_Panel.mq5 de co cua so RSI");
     }
   IndicatorSetString(INDICATOR_SHORTNAME, "GoldRSI_BB");
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   if(hRSI != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hBB  != INVALID_HANDLE) IndicatorRelease(hBB);
   ObjectsDeleteAll(0, PFX);
   Comment("");
  }
//+------------------------------------------------------------------+
int OnCalculate(const int total, const int prev, const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[], const long &volume[], const int &spread[])
  {
   if(total < InpBbPeriod + InpRsiPeriod + 5) return 0;
   double rsi[], up[], md[], lo[];
   if(CopyBuffer(hRSI, 0, 0, total, rsi) != total || CopyBuffer(hBB, 0, 0, total, md) != total ||
      CopyBuffer(hBB, 1, 0, total, up) != total || CopyBuffer(hBB, 2, 0, total, lo) != total) return 0;
   int start = (prev > 1) ? prev - 2 : 1;
   if(start < 1) start = 1;
   for(int i = start; i < total; i++)
     {
      bUp[i] = up[i]; bMid[i] = md[i]; bLo[i] = lo[i]; bBuy[i] = EMPTY_VALUE; bSell[i] = EMPTY_VALUE;
      double w = up[i] - lo[i], wp = up[i-1] - lo[i-1];
      if(w <= 0 || wp <= 0) continue;
      double pb = (close[i] - lo[i]) / w, pbp = (close[i-1] - lo[i-1]) / wp;
      bool bn = rsi[i]   <= InpRsiLow  && pb  <= InpPbLow,  bp = rsi[i-1] <= InpRsiLow  && pbp <= InpPbLow;
      bool sn = rsi[i]   >= InpRsiHigh && pb  >= InpPbHigh, sp = rsi[i-1] >= InpRsiHigh && pbp >= InpPbHigh;
      if(i < total - 1)                         // chi nen da dong moi ve mui ten
        {
         if(bn && !bp) bBuy[i]  = low[i]  - 0.5 * w * 0.15;
         if(sn && !sp) bSell[i] = high[i] + 0.5 * w * 0.15;
        }
     }
   // bang trang thai tren nen hien tai + canh bao nen vua dong (total-2)
   int k = total - 1, c = total - 2;
   double wk = up[k] - lo[k], pbk = wk > 0 ? (close[k] - lo[k]) / wk : 0.5;
   string st = "Trung tinh";
   if(rsi[k] <= InpRsiLow && pbk <= InpPbLow) st = "VUNG QUA BAN (cho BUY khi nen dong)";
   else if(rsi[k] >= InpRsiHigh && pbk >= InpPbHigh) st = "VUNG QUA MUA (cho SELL khi nen dong)";
   Comment(StringFormat("RSI(%d): %.1f   %%B: %.2f   BB: %.2f - %.2f\nTrang thai: %s", InpRsiPeriod, rsi[k], pbk, lo[k], up[k], st));
   if(InpAlerts && time[c] != g_alertBar && (bBuy[c] != EMPTY_VALUE || bSell[c] != EMPTY_VALUE))
     {
      g_alertBar = time[c];
      string m = StringFormat("%s %s: tin hieu %s (RSI %.1f) - vao o nen ke tiep", _Symbol, EnumToString(_Period), bBuy[c] != EMPTY_VALUE ? "BUY" : "SELL", rsi[c]);
      Alert(m); if(InpPush) SendNotification(m);
     }
   return total;
  }
