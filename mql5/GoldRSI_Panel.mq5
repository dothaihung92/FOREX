//+------------------------------------------------------------------+
//| GoldRSI_Panel.mq5  (CUA SO CON)                                  |
//| RSI(14) voi moc 20 / 80 ro rang, doi mau khi vao vung qua ban /  |
//| qua mua (xanh <=20, do >=80). Dung chung voi GoldRSI_BB_Chart.   |
//| CHUA bien dich tren MT5 that - bien dich bang MetaEditor (F7).   |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#property indicator_separate_window
#property indicator_minimum 0
#property indicator_maximum 100
#property indicator_buffers 2
#property indicator_plots   1
#property indicator_label1  "RSI"
#property indicator_type1   DRAW_COLOR_LINE
#property indicator_color1  clrSilver, clrLime, clrRed
#property indicator_width1  2
#property indicator_levelcolor clrGray
#property indicator_levelstyle STYLE_DASH

input int    InpRsiPeriod = 14;
input double InpRsiLow    = 20.0;
input double InpRsiHigh   = 80.0;

double bRsi[], bCol[];
int hRSI = INVALID_HANDLE;

int OnInit()
  {
   SetIndexBuffer(0, bRsi, INDICATOR_DATA); SetIndexBuffer(1, bCol, INDICATOR_COLOR_INDEX);
   hRSI = iRSI(_Symbol, _Period, InpRsiPeriod, PRICE_CLOSE);
   if(hRSI == INVALID_HANDLE) return INIT_FAILED;
   IndicatorSetInteger(INDICATOR_LEVELS, 3);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 0, InpRsiLow);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 1, 50.0);
   IndicatorSetDouble(INDICATOR_LEVELVALUE, 2, InpRsiHigh);
   IndicatorSetString(INDICATOR_SHORTNAME, StringFormat("RSI(%d) %g/%g", InpRsiPeriod, InpRsiLow, InpRsiHigh));
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { if(hRSI != INVALID_HANDLE) IndicatorRelease(hRSI); }

int OnCalculate(const int total, const int prev, const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[], const long &volume[], const int &spread[])
  {
   double rsi[];
   if(CopyBuffer(hRSI, 0, 0, total, rsi) != total) return 0;
   int start = prev > 1 ? prev - 1 : 0;
   for(int i = start; i < total; i++)
     {
      bRsi[i] = rsi[i];
      bCol[i] = rsi[i] <= InpRsiLow ? 1 : (rsi[i] >= InpRsiHigh ? 2 : 0);
     }
   return total;
  }
