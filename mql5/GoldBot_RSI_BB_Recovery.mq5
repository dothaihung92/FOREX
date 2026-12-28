//+------------------------------------------------------------------+
//| GoldBot_RSI_BB_Recovery.mq5                                      |
//| XAUUSD M5. Tin hieu: RSI(14) <=20 & %B(BB20,2) <=0.2 -> BUY;     |
//| RSI >=80 & %B >=0.8 -> SELL (chi bar dau tien cua vung).         |
//| DCA tuy chinh + bo loc PHA GIA manh (ngung vao lenh).
//| TP = SL = $5 (khoang gia, khi tat DCA). Lot dau 0.01. Thua -> lot lenh sau    |
//| duoc tinh de 1 lenh thang go HET lo tich luy + 1 lenh 0.01.      |
//| Tu ve BB + RSI (moc 20/80) + mui ten BUY/SELL + bang trang thai |
//| len bieu do (InpShowChart). Thang -> ve 0.01. KHONG tran lot (InpMaxLots=0), chi bi chan     |
//| boi ky quy / volume toi da cua broker.                           |
//| CANH BAO: tin hieu khong co loi the (thang ~49%, hoa von ~51.7%).|
//| Lot gap ~2.1 lan moi lenh thua: 10 thua ~9.6 lot, 12 thua ~41 lot,|
//| ~13-14 thua lien tiep = het ky quy / chay tai khoan 100k.         |
//| CHUA bien dich/kiem thu tren MT5 that - chay DEMO truoc.         |
//+------------------------------------------------------------------+
#property copyright "FOREX gold bot"
#property version   "1.00"
#include <Trade/Trade.mqh>

// Chi dung cho AFTER_SHUTDOWN_PC: can bat Tools > Options > Expert Advisors > "Allow DLL imports"
#import "shell32.dll"
long ShellExecuteW(long hwnd, string operation, string file, string parameters, string directory, int showCmd);
#import

enum ENUM_AFTER_WIN
  {
   AFTER_NONE        = 0,   // Khong lam gi
   AFTER_STOP_EA     = 1,   // Dung vao lenh moi (EA van chay, bang van hien)
   AFTER_CLOSE_MT5   = 2,   // Dung vao lenh + tat MetaTrader 5
   AFTER_SHUTDOWN_PC = 3    // Dung vao lenh + TAT MAY (shutdown co dem nguoc, huy duoc)
  };

input group "=== Tin hieu ==="
input ENUM_TIMEFRAMES InpTF = PERIOD_M1;   // khung thoi gian EA chay (M1). PERIOD_CURRENT = theo chart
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
input string InpLotList = "";           // TU CHINH: lot tung buoc, cach nhau dau phay. VD "0.01,0.02,0.03,0.05,0.08". Lenh 1 = so dau; moi lenh thua -> so ke tiep; het danh sach thi giu so cuoi. De TRONG = dung he so ben duoi
input double InpLotMultiplier = 1.5;    // sau moi lenh THUA: lot lenh ke = lot lenh vua thua x he so nay (0 = tinh lot de go HET lo, nhu ban cu)
input int    InpResetAfter  = 0;        // 0 = khong reset; N = bo gap lo sau N lenh thua lien tiep

input bool   InpRecoveryReentry = true;   // dang go lo: vao lenh tiep khi RSI/%B VAN con trong vung (khong can nen dau cua vung moi)

input group "=== DCA (nhoi them lenh khi gia di nguoc) ==="
input bool   InpUseDCA       = true;    // bat DCA (chi chay tren tai khoan HEDGING)
input double InpDcaStepGia   = 1.0;     // GIA di nguoc bao nhieu GIA thi nhoi (vd 1 = BUY 4000.00, nhoi tai 3999.00, 3998.00...)
input double InpDcaStepMult  = 1.0;     // gian khoang cach: buoc sau = buoc truoc x he so (1 = deu)
input int    InpDcaMaxAdds   = 3;       // so lenh nhoi toi da (khong tinh lenh dau)
input double InpDcaLotMult   = 1.5;     // lot lenh nhoi = lot lenh truoc x he so (1 = bang nhau)
input double InpDcaTpGia     = 3.0;     // chot ca ro khi GIA vuot gia trung binh bao nhieu GIA
input double InpDcaProfitUsd = 1.0;     // DA NHOI roi: CAT TOAN BO lenh khi tong ca ro duong >= so USD nay (0 = tat, chi dung TP gia)
input bool   InpDcaUseSL     = false;   // false = DCA KHONG co SL (lo KHONG gioi han, co the CHAY tai khoan)
input double InpDcaStopGia   = 5.0;     // SL CUNG cho ca ro: cach muc nhoi cuoi cung bao nhieu GIA
input bool   InpDcaUseRecovery = false; // lot lenh DAU cua ro lay theo cong thuc go lo (NGUY HIEM: chong 2 lop tang lot)

input group "=== Du bao pha gia manh -> ngung vao lenh ==="
input bool   InpBreakFilter   = true;   // bat bo loc pha gia
input int    InpBrMinScore    = 3;      // so dau hieu (1-4) can co de ket luan PHA GIA (nho = nhay hon)
input int    InpBrCooldown    = 10;     // ngung vao lenh bao nhieu nen sau dau hieu cuoi
input double InpBrCandleAtr   = 2.5;    // DH1: nen lon > x lan ATR14
input double InpBrAtrRatio    = 1.5;    // DH2: ATR14 > x lan ATR100 (bien dong bung no)
input double InpBrAdx         = 30.0;   // DH3: ADX14 > muc nay va dang tang
input int    InpBrChannelBars = 50;     // DH4: gia dong cua pha dinh/day cua N nen truoc
input bool   InpBrBlockDca    = true;   // khi pha gia: khong nhoi DCA them
input bool   InpBrCloseAll    = false;  // khi pha gia NGUOC huong lenh dang mo: cat luon ca ro
input bool   InpBrAlert       = true;   // canh bao (Alert + thong bao dien thoai) khi phat hien

input group "=== Hien thi tren bieu do ==="
input bool   InpShowChart   = true;     // ve BB + RSI (cua so con, moc 20/80) + mui ten tin hieu + bang trang thai
input int    InpHistBars    = 1000;     // so nen lich su ve mui ten tin hieu
input color  InpBuyColor    = clrLime;
input color  InpSellColor   = clrRed;
input int    InpPanelFont   = 14;       // co chu bang thong ke (to hon: 16-20)
input int    InpPanelX      = 10;       // vi tri bang (pixel tu goc trai tren)
input int    InpPanelY      = 25;

input group "=== Sau khi go lo thanh cong ==="
input ENUM_AFTER_WIN InpAfterRecovery = AFTER_NONE;  // hanh dong khi LENH THANG ket thuc chuoi thua (dang can go lo)
input int    InpTriggerMinLosses = 1;   // chi kich hoat neu chuoi thua truoc do >= so lenh nay
input int    InpShutdownDelaySec = 60;  // dem nguoc truoc khi tat may (huy: mo CMD go  shutdown /a )
input bool   InpClearHalt   = false;    // dat true 1 lan de BO trang thai "da dung" va cho EA vao lenh lai

input group "=== An toan ==="
input bool   InpEnabled     = true;
input double InpKillDDPct   = 0.0;      // 0 = tat. >0: dung bot neu equity giam >= % so voi dinh (equity peak)
input double InpMaxSpreadUsd= 0.60;     // bo qua khi spread (gia, USD/oz) lon hon. XAUUSDm 3 so le: spread $0.20 = 200 point
input long   InpMagic       = 20260610;
input int    InpDeviation   = 30;

CTrade   trade;
int      hRSI = INVALID_HANDLE, hBB = INVALID_HANDLE;
datetime g_lastBar = 0;
ENUM_TIMEFRAMES g_tf = PERIOD_M1;
string   gvCum, gvStreak, gvPeak;
const string PFX = "RSIBB_";
string   g_bbName = "", g_rsiName = "";
double   g_totalPnl = 0.0;      // tong lai/lo da dong cua EA (tinh tu lich su)
int      g_nWin = 0, g_nLoss = 0;

double   g_lotTab[];        // bang lot tu chinh (tu InpLotList)
double   g_nextLot = 0.0;   // lot lenh ke (che do nhan he so); 0 = lot goc
string   gvNext;
double   g_cum = 0.0;      // lo tich luy tu lan thang cuoi (so duong, USD)
int      g_streak = 0;
double   g_peak = 0.0;
bool     g_halt = false;            // da dung vao lenh sau khi go lo xong
string   gvHalt;
// thong ke
int      g_curLossRun = 0;          // so lenh thua LIEN TIEP hien tai (thong ke, khong bi reset boi InpResetAfter)
int      g_maxLossRun = 0;          // chuoi thua lien tiep dai nhat
double   g_worstLoss = 0.0;         // lenh dong am sau nhat (so duong, USD)
double   g_curLossSum = 0.0;        // tong lo cua chuoi thua lien tiep dang chay (so duong)
double   g_worstStreakSum = 0.0;    // TONG lo lon nhat cua 1 chuoi thua lien tiep (so duong, USD)
int      g_worstStreakN = 0;        // so lenh cua chuoi do
double   g_worstFloat = 0.0;        // lenh dang mo tung am sau nhat (so duong, USD)
double   g_openFloat = 0.0;         // lai/lo dang treo hien tai
string   g_openDesc = "";
string   gvWorst;
// DCA / ro lenh
bool     g_dca = false;             // DCA dang hieu luc
datetime g_bStart = 0;              // thoi diem mo lenh dau cua ro dang chay (0 = khong co)
string   gvBStart;
// bo loc pha gia
int      hATR14 = INVALID_HANDLE, hATR100 = INVALID_HANDLE, hADX = INVALID_HANDLE;
bool     g_brOn = false;            // dang phat hien pha gia
int      g_brDir = 0;               // +1 pha len, -1 pha xuong
int      g_brScore = 0;

void UpdatePanel();
void ParseLotList();
void CheckBasketClosed();
void DcaPlan(const double firstLot, double &vol, double &maxLoss);
void AddStats(const double pnl);
void DrawCloseLabel(const ulong deal, const double pnl);
void DoAfterRecovery(const int lossRun, const double cumBefore, const double pnl);

//+------------------------------------------------------------------+
int OnInit()
  {
   g_tf = (InpTF == PERIOD_CURRENT) ? (ENUM_TIMEFRAMES)Period() : InpTF;
   if(g_tf != (ENUM_TIMEFRAMES)Period())
      PrintFormat("LUU Y: EA chay khung %s nhung chart dang %s -> nen mo chart %s de BB/RSI hien dung", EnumToString(g_tf), EnumToString((ENUM_TIMEFRAMES)Period()), EnumToString(g_tf));
   hRSI = iRSI(_Symbol, g_tf, InpRsiPeriod, PRICE_CLOSE);
   hBB  = iBands(_Symbol, g_tf, InpBbPeriod, 0, InpBbDev, PRICE_CLOSE);
   if(hRSI == INVALID_HANDLE || hBB == INVALID_HANDLE) return INIT_FAILED;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   gvCum    = StringFormat("RECOV_%I64d_cum", InpMagic);
   gvStreak = StringFormat("RECOV_%I64d_streak", InpMagic);
   gvPeak   = StringFormat("RECOV_%I64d_peak", InpMagic);
   g_cum    = GlobalVariableCheck(gvCum)    ? GlobalVariableGet(gvCum)    : 0.0;
   g_streak = GlobalVariableCheck(gvStreak) ? (int)GlobalVariableGet(gvStreak) : 0;
   g_peak   = GlobalVariableCheck(gvPeak)   ? GlobalVariableGet(gvPeak)   : AccountInfoDouble(ACCOUNT_EQUITY);
   gvHalt   = StringFormat("RECOV_%I64d_halt", InpMagic);
   if(InpClearHalt) GlobalVariableDel(gvHalt);
   g_halt = GlobalVariableCheck(gvHalt) && GlobalVariableGet(gvHalt) > 0;
   if(g_halt) Print("EA dang o trang thai DA DUNG (da go lo xong). Dat InpClearHalt=true de chay lai.");
   ParseLotList();
   PrintFormat("CHE DO LOT: %s", ArraySize(g_lotTab) > 0 ? "BANG LOT TU CHINH - 1 lenh thang KHONG chac go het lo" : (InpLotMultiplier > 0 ? StringFormat("NHAN x%.2f - 1 lenh thang KHONG go het lo", InpLotMultiplier) : "GO HET LO - 1 lenh thang go het lo + 1 lenh lot goc"));
   gvNext   = StringFormat("RECOV_%I64d_nextlot", InpMagic);
   g_nextLot = GlobalVariableCheck(gvNext) ? GlobalVariableGet(gvNext) : 0.0;
   gvWorst  = StringFormat("RECOV_%I64d_worstfloat", InpMagic);
   g_worstFloat = GlobalVariableCheck(gvWorst) ? GlobalVariableGet(gvWorst) : 0.0;
   PrintFormat("Recovery EA: cum=%.2f streak=%d peak=%.2f", g_cum, g_streak, g_peak);
   g_dca = InpUseDCA;
   if(g_dca && (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     { Print("DCA can tai khoan HEDGING -> TAT DCA"); g_dca = false; }
   // kiem tra Inputs: ghi ro o nao sai (tab Experts)
   string bad = "";
   if(InpBaseLot <= 0) bad += " InpBaseLot phai > 0;";
   if(!g_dca)
     {
      if(InpTpUsd <= 0) bad += " InpTpUsd phai > 0;";
      if(InpSlUsd <= 0) bad += " InpSlUsd phai > 0;";
     }
   else
     {
      if(InpDcaStepGia <= 0) bad += " InpDcaStepGia phai > 0;";
      if(InpDcaStepMult <= 0) bad += " InpDcaStepMult phai > 0;";
      if(InpDcaLotMult <= 0) bad += " InpDcaLotMult phai > 0;";
      if(InpDcaTpGia <= 0) bad += " InpDcaTpGia phai > 0;";
      if(InpDcaMaxAdds < 0) bad += " InpDcaMaxAdds phai >= 0;";
      if(InpDcaUseSL && InpDcaStopGia <= 0) bad += " InpDcaStopGia phai > 0 (hoac dat InpDcaUseSL = false);";
     }
   if(bad != "") { Print("SAI INPUTS:", bad); Alert("GoldBot sai Inputs:", bad); return INIT_PARAMETERS_INCORRECT; }
   if(InpBreakFilter)
     {
      hATR14 = iATR(_Symbol, g_tf, 14); hATR100 = iATR(_Symbol, g_tf, 100); hADX = iADXWilder(_Symbol, g_tf, 14);
      if(hATR14 == INVALID_HANDLE || hATR100 == INVALID_HANDLE || hADX == INVALID_HANDLE) return INIT_FAILED;
     }
   // ro dang mo tu truoc (khoi dong lai)
   gvBStart = StringFormat("RECOV_%I64d_bstart", InpMagic);
   g_bStart = GlobalVariableCheck(gvBStart) ? (datetime)(long)GlobalVariableGet(gvBStart) : 0;
   if(g_bStart == 0)
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
         datetime pt = (datetime)PositionGetInteger(POSITION_TIME);
         if(g_bStart == 0 || pt < g_bStart) g_bStart = pt;
        }
   if(InpShowChart) SetupChart();
   CheckBasketClosed();   // ro dong trong luc EA tat
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   if(InpShowChart) CleanupChart();
   if(hRSI != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hBB  != INVALID_HANDLE) IndicatorRelease(hBB);
   if(hATR14  != INVALID_HANDLE) IndicatorRelease(hATR14);
   if(hATR100 != INVALID_HANDLE) IndicatorRelease(hATR100);
   if(hADX    != INVALID_HANDLE) IndicatorRelease(hADX);
  }
void SaveState()
  {
   GlobalVariableSet(gvCum, g_cum); GlobalVariableSet(gvStreak, g_streak); GlobalVariableSet(gvPeak, g_peak); GlobalVariableSet(gvWorst, g_worstFloat); GlobalVariableSet(gvNext, g_nextLot);
  }
// Lot ke tiep theo he so nhan (lam tron LEN theo buoc lot, luon tang it nhat 1 buoc)
double MultLot(const double prevLot)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0) step = 0.01;
   double v = MathCeil(prevLot * InpLotMultiplier / step - 1e-9) * step;
   if(v < prevLot + step) v = prevLot + step;
   return NormalizeDouble(v, 2);
  }

// Lot theo bang tu chinh: idx = so lenh thua lien tiep truoc do (0 = lenh dau)
double ListLot(const int idx)
  {
   int n = ArraySize(g_lotTab);
   if(n == 0) return InpBaseLot;
   return g_lotTab[MathMin(MathMax(idx, 0), n - 1)];
  }

// Doc InpLotList, vi du "0.01,0.02,0.03": lam tron theo buoc lot, bo gia tri <= 0
void ParseLotList()
  {
   ArrayResize(g_lotTab, 0);
   string t = InpLotList; StringTrimLeft(t); StringTrimRight(t);
   if(t == "") return;
   string parts[];
   int n = StringSplit(t, ',', parts);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   for(int i = 0; i < n; i++)
     {
      StringTrimLeft(parts[i]); StringTrimRight(parts[i]);
      double v = StringToDouble(parts[i]);
      if(v <= 0) { PrintFormat("InpLotList: bo qua gia tri khong hop le '%s'", parts[i]); continue; }
      v = MathMin(MathMax(MathRound(v / step) * step, minL), maxL);
      int k = ArraySize(g_lotTab); ArrayResize(g_lotTab, k + 1); g_lotTab[k] = NormalizeDouble(v, 2);
     }
   string out = "";
   for(int i = 0; i < ArraySize(g_lotTab); i++) out += (i ? " -> " : "") + DoubleToString(g_lotTab[i], 2);
   PrintFormat("Bang lot tu chinh (%d buoc, het bang giu lot cuoi): %s", ArraySize(g_lotTab), out);
  }

//+------------------------------------------------------------------+
// Moi deal DONG: ve nhan profit; khi ca ro da dong het thi moi tinh thang/thua
void OnTradeTransaction(const MqlTradeTransaction &t, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(t.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong tk = t.deal;
   if(!HistoryDealSelect(tk)) return;
   if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) return;
   long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
   if(e == DEAL_ENTRY_IN)
     {
      if(g_bStart == 0) { g_bStart = (datetime)HistoryDealGetInteger(tk, DEAL_TIME); GlobalVariableSet(gvBStart, (double)g_bStart); }
      return;
     }
   if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY) return;
   double pnl = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
   if(InpShowChart) DrawCloseLabel(tk, pnl);
   CheckBasketClosed();
  }

// Ro da dong het (khoi luong vao = khoi luong ra) -> cap nhat chuoi go lo + thong ke
void CheckBasketClosed()
  {
   if(g_bStart == 0) return;
   if(!HistorySelect(g_bStart, TimeCurrent() + 60)) return;
   double volIn = 0, volOut = 0, pnl = 0, firstVol = 0;
   long ids[];                        // position id cua cac lenh thuoc ro nay
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
      double v = HistoryDealGetDouble(tk, DEAL_VOLUME);
      long pid = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      if(e == DEAL_ENTRY_IN)
        { int k = ArraySize(ids); ArrayResize(ids, k + 1); ids[k] = pid; volIn += v; if(firstVol == 0) firstVol = v; }
      else
        {
         bool mine = false;           // bo qua lenh dong cua ro TRUOC (dong cung giay voi luc mo ro moi)
         for(int k = 0; k < ArraySize(ids); k++) if(ids[k] == pid) { mine = true; break; }
         if(!mine) continue;
         volOut += v;
        }
      pnl += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
     }
   if(volIn <= 0 || volOut < volIn - 0.000001) return;   // ro chua dong het
   g_bStart = 0; GlobalVariableSet(gvBStart, 0);

   int    lossRunBefore = g_curLossRun;
   double cumBefore = g_cum;
   AddStats(pnl);
   if(pnl > 0) { g_cum = 0; g_streak = 0; g_nextLot = 0; }
   else
     {
      g_cum += -pnl; g_streak++;
      if(InpLotMultiplier > 0) g_nextLot = MultLot(firstVol);
      if(InpResetAfter > 0 && g_streak >= InpResetAfter) { g_cum = 0; g_streak = 0; g_nextLot = 0; }
     }
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_peak) g_peak = eq;
   SaveState();
   PrintFormat("Ro lenh dong pnl=%.2f -> cum=%.2f streak=%d | chuoi thua max %d | tong am chuoi lon nhat -%.2f (%d chu ky) | tong EA %.2f", pnl, g_cum, g_streak, g_maxLossRun, g_worstStreakSum, g_worstStreakN, g_totalPnl);
   if(InpShowChart) UpdatePanel();
   if(pnl > 0 && lossRunBefore >= InpTriggerMinLosses && InpAfterRecovery != AFTER_NONE && !g_halt)
      DoAfterRecovery(lossRunBefore, cumBefore, pnl);
  }

// Lenh THANG vua ket thuc 1 chuoi thua -> thuc hien hanh dong nguoi dung chon
void DoAfterRecovery(const int lossRun, const double cumBefore, const double pnl)
  {
   g_halt = true; GlobalVariableSet(gvHalt, 1); SaveState();
   string m = StringFormat("%s: THANG +%.2f USD sau chuoi %d lenh thua (lo tich luy truoc do %.2f). Tong profit EA: %.2f", _Symbol, pnl, lossRun, cumBefore, g_totalPnl);
   Print(m); Alert(m); SendNotification(m);
   if(InpAfterRecovery == AFTER_CLOSE_MT5) { Print("Tat MetaTrader 5"); TerminalClose(0); }
   else if(InpAfterRecovery == AFTER_SHUTDOWN_PC)
     {
      int d = MathMax(InpShutdownDelaySec, 10);
      long r = ShellExecuteW(0, "open", "shutdown.exe", StringFormat("/s /f /t %d /c \"GoldBot da go lo xong, tat may sau %d giay. Huy: shutdown /a\"", d, d), "", 0);
      if(r <= 32) Print("Khong goi duoc shutdown (bat 'Allow DLL imports' trong Tools > Options > Expert Advisors). Ma loi=", r);
      else PrintFormat("Da lenh TAT MAY sau %d giay. Huy bang CMD: shutdown /a", d);
     }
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
   double winPerLot = PerLot((g_dca ? InpDcaTpGia : InpTpUsd) - spread);   // lai rong 1 lot khi chay TP
   if(winPerLot <= 0) return 0;
   double lots = InpBaseLot;
   bool useRec = !g_dca || InpDcaUseRecovery;
   if(g_cum > 0 && useRec)
     {
      if(InpLotMultiplier > 0) lots = MathMax(g_nextLot, InpBaseLot);
      else lots = MathCeil((g_cum + InpBaseLot * winPerLot) / winPerLot / step) * step;
     }
   if(ArraySize(g_lotTab) > 0 && useRec) lots = ListLot(g_cum > 0 ? g_streak : 0);   // bang lot tu chinh uu tien
   lots = MathMax(lots, minL);
   if(lots > maxL) lots = MathFloor(maxL / step) * step;   // chi bi chan boi tran broker/tran nguoi dung
   // kiem tra ky quy
   double px = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID), margin;
   if(!OrderCalcMargin(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, px, margin)) return 0;
   double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > freeM * InpMarginUsePct / 100.0)
     {
      PrintFormat("Khong du ky quy cho %.2f lot (can %.2f, free %.2f) -> RESET gap lo, mo lot goc", lots, margin, freeM);
      g_cum = 0; g_streak = 0; g_nextLot = 0; SaveState();
      lots = InpBaseLot;
      if(!OrderCalcMargin(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, px, margin) || margin > freeM) return 0;
     }
   return NormalizeDouble(lots, 2);
  }
//+------------------------------------------------------------------+
// Tin hieu tai nen dong 'shift' (1 = nen vua dong): chi nen DAU cua vung
bool SignalAt(const int shift, bool &buy, bool &sell, double &rsiOut, double &pbOut, const bool zoneState = false)
  {
   double rsi[], up[], lo[];
   ArraySetAsSeries(rsi, true); ArraySetAsSeries(up, true); ArraySetAsSeries(lo, true);
   if(CopyBuffer(hRSI, 0, shift, 2, rsi) != 2 || CopyBuffer(hBB, 1, shift, 2, up) != 2 || CopyBuffer(hBB, 2, shift, 2, lo) != 2) return false;
   double c1 = iClose(_Symbol, g_tf, shift), c2 = iClose(_Symbol, g_tf, shift + 1);
   double w1 = up[0] - lo[0], w2 = up[1] - lo[1];
   if(w1 <= 0 || w2 <= 0) return false;
   double pb1 = (c1 - lo[0]) / w1, pb2 = (c2 - lo[1]) / w2;
   bool buyNow  = rsi[0] <= InpRsiLow  && pb1 <= InpPbLow,  buyPrev = rsi[1] <= InpRsiLow  && pb2 <= InpPbLow;
   bool selNow  = rsi[0] >= InpRsiHigh && pb1 >= InpPbHigh, selPrev = rsi[1] >= InpRsiHigh && pb2 >= InpPbHigh;
   buy  = zoneState ? buyNow : (buyNow && !buyPrev);     // zoneState: chi can dang trong vung (dung khi dang go lo)
   sell = zoneState ? selNow : (selNow && !selPrev);
   rsiOut = rsi[0]; pbOut = pb1;
   return true;
  }

//+------------------------------------------------------------------+
// ---- Du bao pha gia manh: cham 4 dau hieu tren nen 'shift' da dong ----
int BreakScore(const int shift, int &dir)
  {
   double a14[], a100[], adx[], pdi[], ndi[];
   ArraySetAsSeries(a14, true); ArraySetAsSeries(a100, true); ArraySetAsSeries(adx, true); ArraySetAsSeries(pdi, true); ArraySetAsSeries(ndi, true);
   dir = 0;
   if(CopyBuffer(hATR14, 0, shift, 2, a14) != 2 || CopyBuffer(hATR100, 0, shift, 1, a100) != 1) return 0;
   if(CopyBuffer(hADX, 0, shift, 4, adx) != 4 || CopyBuffer(hADX, 1, shift, 1, pdi) != 1 || CopyBuffer(hADX, 2, shift, 1, ndi) != 1) return 0;
   double hi = iHigh(_Symbol, g_tf, shift), lw = iLow(_Symbol, g_tf, shift), cl = iClose(_Symbol, g_tf, shift);
   int score = 0;
   if(hi - lw > InpBrCandleAtr * a14[1]) score++;                 // nen soc
   if(a14[0] > InpBrAtrRatio * a100[0]) score++;                  // bien dong bung no
   if(adx[0] > InpBrAdx && adx[0] > adx[3]) score++;              // xu huong manh len
   int ih = iHighest(_Symbol, g_tf, MODE_HIGH, InpBrChannelBars, shift + 1), il = iLowest(_Symbol, g_tf, MODE_LOW, InpBrChannelBars, shift + 1);
   if(ih >= 0 && il >= 0 && (cl > iHigh(_Symbol, g_tf, ih) || cl < iLow(_Symbol, g_tf, il))) score++;   // pha khung gia
   dir = pdi[0] >= ndi[0] ? 1 : -1;
   return score;
  }

// Goi moi nen moi: pha gia neu 1 trong InpBrCooldown nen gan nhat du diem
void UpdateBreakout()
  {
   if(!InpBreakFilter) return;
   bool was = g_brOn;
   g_brOn = false; g_brScore = 0; g_brDir = 0;
   for(int sh = 1; sh <= MathMax(InpBrCooldown, 1); sh++)
     {
      int dir; int sc = BreakScore(sh, dir);
      if(sc >= InpBrMinScore) { g_brOn = true; g_brScore = sc; g_brDir = dir; break; }
     }
   if(g_brOn && !was)
     {
      string m = StringFormat("%s: PHA GIA %s (%d/4 dau hieu) -> EA ngung vao lenh", _Symbol, g_brDir > 0 ? "LEN" : "XUONG", g_brScore);
      Print(m);
      if(InpBrAlert) { Alert(m); SendNotification(m); }
     }
   else if(!g_brOn && was) Print("Het pha gia -> EA duoc vao lenh lai");
  }

//+------------------------------------------------------------------+
// ---- DCA ----
// khoang cach tu lenh dau den muc nhoi thu k (k = 1..MaxAdds)
double DcaDist(const int k)
  {
   double d = 0, st = InpDcaStepGia;
   for(int i = 0; i < k; i++) { d += st; st *= InpDcaStepMult; }
   return d;
  }

double DcaNextLot(const double prev)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   if(InpMaxLots > 0) maxL = MathMin(maxL, InpMaxLots);
   double v = MathCeil(prev * InpDcaLotMult / step - 1e-9) * step;
   return NormalizeDouble(MathMax(MathMin(v, maxL), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)), 2);
  }

// Tong lot va lo toi da (USD) cua 1 ro neu nhoi du va cham SL cung
void DcaPlan(const double firstLot, double &vol, double &maxLoss)
  {
   double lot = firstLot, stopDist = DcaDist(InpDcaMaxAdds) + InpDcaStopGia;
   vol = 0; maxLoss = 0;
   for(int k = 0; k <= InpDcaMaxAdds; k++)
     {
      vol += lot; maxLoss += lot * PerLot(stopDist - DcaDist(k));
      lot = DcaNextLot(lot);
     }
  }

bool CloseBasket()
  {
   bool ok = true;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(!trade.PositionClose(t)) ok = false;
     }
   return ok;
  }

// Moi tick: dat chung TP/SL cho ca ro va nhoi them lenh khi du khoang cach
void ManageDca()
  {
   int cnt = 0; bool isBuy = true; double vol = 0, pv = 0, first = 0, worst = 0, lastLot = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      bool b = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double op = PositionGetDouble(POSITION_PRICE_OPEN), v = PositionGetDouble(POSITION_VOLUME);
      if(cnt == 0) { isBuy = b; first = op; worst = op; lastLot = v; }
      if(isBuy ? op > first : op < first) first = op;                 // lenh dau = gia tot nhat
      if(isBuy ? op <= worst : op >= worst) { worst = op; lastLot = v; }  // lenh cuoi = gia xau nhat
      vol += v; pv += op * v; cnt++;
     }
   if(cnt == 0) return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   int dir = isBuy ? 1 : -1;
   if(InpBreakFilter && InpBrCloseAll && g_brOn && g_brDir == -dir) { Print("Pha gia nguoc huong -> CAT CA RO"); CloseBasket(); return; }

   // TP chung theo gia trung binh, SL cung tinh tu lenh dau
   double tpDist = InpDcaTpGia;
   if(InpDcaProfitUsd > 0 && cnt >= 2 && PerLot(1.0) > 0)      // da nhoi: chi can ca ro lai 1 chut la cat het
      tpDist = MathMin(tpDist, InpDcaProfitUsd / (vol * PerLot(1.0)));
   double tp = NormalizeDouble(pv / vol + dir * tpDist, digits);
   double sl = InpDcaUseSL ? NormalizeDouble(first - dir * (DcaDist(InpDcaMaxAdds) + InpDcaStopGia), digits) : 0.0;
   double px = isBuy ? bid : ask;
   bool enough = InpDcaProfitUsd > 0 && cnt >= 2 && g_openFloat >= InpDcaProfitUsd;   // g_openFloat = tong lai/lo ca ro (TrackFloat)
   if(enough || dir * (px - tp) >= 0 || (sl > 0 && dir * (px - sl) <= 0)) { CloseBasket(); return; }
   static uint lastMod = 0;
   if(GetTickCount() - lastMod > 500 || MQLInfoInteger(MQL_TESTER))
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong t = PositionGetTicket(i);
         if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
         if(MathAbs(PositionGetDouble(POSITION_TP) - tp) > _Point || MathAbs(PositionGetDouble(POSITION_SL) - sl) > _Point)
           { lastMod = GetTickCount(); if(!trade.PositionModify(t, sl, tp)) PrintFormat("Modify loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription()); }
        }
     }

   // nhoi them
   if(!InpEnabled || g_halt || cnt > InpDcaMaxAdds) return;
   if(InpBreakFilter && InpBrBlockDca && g_brOn) return;
   double level = first - dir * DcaDist(cnt);
   double entry = isBuy ? ask : bid;
   if(dir * (entry - level) > 0) return;                  // chua du khoang cach
   if(dir * (entry - worst) >= 0) return;                 // chi nhoi o gia tot hon lenh cuoi
   if(ask - bid > InpMaxSpreadUsd) return;
   static uint lastAdd = 0;
   if(!MQLInfoInteger(MQL_TESTER) && GetTickCount() - lastAdd < 3000) return;
   lastAdd = GetTickCount();
   double lot = DcaNextLot(lastLot), margin;
   if(!OrderCalcMargin(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, entry, margin) || margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpMarginUsePct / 100.0)
     { static datetime warned = 0; if(warned != g_lastBar) { warned = g_lastBar; PrintFormat("DCA: khong du ky quy cho %.2f lot", lot); } return; }
   bool ok = isBuy ? trade.Buy(lot, _Symbol, ask, sl, 0, "DCA") : trade.Sell(lot, _Symbol, bid, sl, 0, "DCA");
   if(ok) PrintFormat("DCA lan %d: %s %.2f lot @ %.2f (cach lenh dau %.2f gia)", cnt, isBuy ? "BUY" : "SELL", lot, entry, MathAbs(entry - first));
   else PrintFormat("DCA loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
  }

//+------------------------------------------------------------------+
// ---- Hien thi tren bieu do ----
void DrawSignalArrow(const int shift, const bool isBuy)
  {
   datetime t = iTime(_Symbol, g_tf, shift);
   string nm = PFX + (isBuy ? "B_" : "S_") + (string)(long)t;
   if(ObjectFind(0, nm) >= 0) return;
   double px = isBuy ? iLow(_Symbol, g_tf, shift) - 0.6 : iHigh(_Symbol, g_tf, shift) + 0.6;
   ObjectCreate(0, nm, isBuy ? OBJ_ARROW_UP : OBJ_ARROW_DOWN, 0, t, px);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, isBuy ? InpBuyColor : InpSellColor);
   ObjectSetInteger(0, nm, OBJPROP_WIDTH, 3);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, nm, OBJPROP_TOOLTIP, isBuy ? "Tin hieu BUY (RSI<=20 & %B<=0.2)" : "Tin hieu SELL (RSI>=80 & %B>=0.8)");
  }

// Cong don thong ke theo CHU KY (1 ro lenh = 1 chu ky; khong DCA thi = 1 lenh)
void AddStats(const double pnl)
  {
   g_totalPnl += pnl;
   if(pnl > 0) { g_nWin++; g_curLossRun = 0; g_curLossSum = 0; }
   else
     {
      g_nLoss++; g_curLossRun++;
      if(g_curLossRun > g_maxLossRun) g_maxLossRun = g_curLossRun;
      if(-pnl > g_worstLoss) g_worstLoss = -pnl;
      g_curLossSum += -pnl;
      if(g_curLossSum > g_worstStreakSum) { g_worstStreakSum = g_curLossSum; g_worstStreakN = g_curLossRun; }
     }
  }

// Ve nhan profit cua 1 lenh dong tai gia cat lenh
void DrawCloseLabel(const ulong deal, const double pnl)
  {
   datetime t = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   double px = HistoryDealGetDouble(deal, DEAL_PRICE);
   string nm = PFX + "P_" + (string)deal;
   if(ObjectFind(0, nm) >= 0) return;
   bool win = pnl > 0;
   ObjectCreate(0, nm, OBJ_TEXT, 0, t, px);
   ObjectSetString(0, nm, OBJPROP_TEXT, StringFormat("%s$%.2f", win ? "+" : "-", MathAbs(pnl)));
   ObjectSetInteger(0, nm, OBJPROP_COLOR, win ? InpBuyColor : InpSellColor);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, win ? ANCHOR_LOWER : ANCHOR_UPPER);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, nm, OBJPROP_TOOLTIP, StringFormat("Dong lenh: %.2f USD", pnl));
   ChartRedraw();
  }

// Nap lai lich su: ve nhan profit + tinh thong ke theo chu ky
void LoadHistory()
  {
   g_totalPnl = 0; g_nWin = 0; g_nLoss = 0; g_curLossRun = 0; g_maxLossRun = 0; g_curLossSum = 0; g_worstStreakSum = 0; g_worstStreakN = 0; g_worstLoss = 0;
   if(!HistorySelect(0, TimeCurrent() + 60)) return;
   double vol = 0, sum = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      long e = HistoryDealGetInteger(tk, DEAL_ENTRY);
      double v = HistoryDealGetDouble(tk, DEAL_VOLUME);
      double pnl = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
      sum += pnl;
      if(e == DEAL_ENTRY_IN) { vol += v; continue; }
      if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_OUT_BY) continue;
      vol -= v;
      DrawCloseLabel(tk, pnl);
      if(vol < 0.000001) { AddStats(sum); sum = 0; vol = 0; }
     }
  }

void SetupChart()
  {
   // Bollinger tren cua so gia, RSI o cua so con
   if(g_tf == (ENUM_TIMEFRAMES)Period()) { ChartIndicatorAdd(0, 0, hBB); ChartIndicatorAdd(0, 1, hRSI); }
   int total = ChartIndicatorsTotal(0, 0);
   if(total > 0) g_bbName = ChartIndicatorName(0, 0, total - 1);
   int sw = ChartWindowFind(0, "RSI(" + (string)InpRsiPeriod + ")");
   if(sw < 0) sw = 1;
   if(ChartIndicatorsTotal(0, sw) > 0) g_rsiName = ChartIndicatorName(0, sw, ChartIndicatorsTotal(0, sw) - 1);
   // moc 20 / 80 trong cua so RSI
   double lv[2] = {InpRsiLow, InpRsiHigh};
   for(int k = 0; k < 2; k++)
     {
      string nm = PFX + "LV" + (string)k;
      ObjectCreate(0, nm, OBJ_HLINE, sw, 0, lv[k]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, k == 0 ? InpBuyColor : InpSellColor);
      ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
     }
   LoadHistory();
   // mui ten lich su
   int bars = MathMin(InpHistBars, Bars(_Symbol, g_tf) - InpBbPeriod - InpRsiPeriod - 5);
   for(int sh = bars; sh >= 1; sh--)
     {
      bool b, s; double r, p;
      if(!SignalAt(sh, b, s, r, p)) continue;
      if(b) DrawSignalArrow(sh, true);
      if(s) DrawSignalArrow(sh, false);
     }
   ChartRedraw();
  }

void CleanupChart()
  {
   ObjectsDeleteAll(0, PFX);
   Comment("");
   // go bo cac chi bao EA da them (BB tren cua so gia, RSI o cua so con)
   if(g_bbName != "") ChartIndicatorDelete(0, 0, g_bbName);
   if(g_rsiName != "")
     {
      int sw = ChartWindowFind(0, g_rsiName);
      if(sw > 0) ChartIndicatorDelete(0, sw, g_rsiName);
     }
  }

// Von hien tai chiu duoc toi da bao nhieu lenh thua lien tiep NUA (theo luat gap lo, SL = InpSlUsd)
int SurviveLosses(double &lastLot, string &why)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(InpMaxLots > 0) maxL = MathMin(maxL, InpMaxLots);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), spread = ask - bid;
   double winPerLot = PerLot(InpTpUsd - spread), lossPerLot = PerLot(InpSlUsd + spread);
   lastLot = 0; why = "";
   if(winPerLot <= 0 || lossPerLot <= 0 || step <= 0) return 0;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY), cum = g_cum, newLoss = 0;
   int k = 0;
   for(int n = 0; n < 500; n++)
     {
      double lots;
      if(ArraySize(g_lotTab) > 0) lots = ListLot((g_cum > 0 ? g_streak : 0) + n);
      else if(InpLotMultiplier > 0) lots = (cum > 0 || n > 0) ? (n == 0 ? MathMax(g_nextLot, InpBaseLot) : MultLot(lastLot)) : InpBaseLot;
      else lots = (cum > 0) ? MathCeil((cum + InpBaseLot * winPerLot) / winPerLot / step) * step : InpBaseLot;
      lots = MathMax(MathMin(lots, MathFloor(maxL / step) * step), minL);
      double m;
      if(!OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lots, ask, m)) { why = "khong tinh duoc ky quy"; break; }
      double eqNow = eq - newLoss;
      if(m > eqNow * InpMarginUsePct / 100.0) { why = "het ky quy"; break; }
      double loss = lots * lossPerLot;
      if(loss >= eqNow) { why = "het von"; break; }
      newLoss += loss; cum += loss; k++; lastLot = lots;
     }
   if(why == "") why = "tren 500";
   return k;
  }

// Theo doi lai/lo dang treo; ghi nho muc am sau nhat cua lenh dang mo
void TrackFloat()
  {
   g_openFloat = 0; g_openDesc = "Khong co lenh mo";
   double vol = 0; int cnt = 0; bool isBuy = true;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      g_openFloat += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      vol += PositionGetDouble(POSITION_VOLUME); cnt++;
      isBuy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
     }
   if(cnt > 0) g_openDesc = StringFormat("%s %d lenh %.2f lot", isBuy ? "BUY" : "SELL", cnt, vol);
   if(-g_openFloat > g_worstFloat) { g_worstFloat = -g_openFloat; GlobalVariableSet(gvWorst, g_worstFloat); }
  }

// Bang thong ke lon: nen toi + chu to, moi dong 1 label
void PanelRow(const int row, const string text, const color clr)
  {
   string nm = PFX + "ROW" + (string)row;
   if(ObjectFind(0, nm) < 0)
     {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX + 12);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY + 10 + row * (InpPanelFont * 2 + 2));
      ObjectSetString(0, nm, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, InpPanelFont);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_ZORDER, 1);
     }
   ObjectSetString(0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
  }

void UpdatePanel()
  {
   double rsi[], up[], lo[];
   ArraySetAsSeries(rsi, true); ArraySetAsSeries(up, true); ArraySetAsSeries(lo, true);
   if(CopyBuffer(hRSI, 0, 0, 1, rsi) != 1 || CopyBuffer(hBB, 1, 0, 1, up) != 1 || CopyBuffer(hBB, 2, 0, 1, lo) != 1) return;
   double c0 = iClose(_Symbol, g_tf, 0), w = up[0] - lo[0], pb = w > 0 ? (c0 - lo[0]) / w : 0.5;
   string st = "Trung tinh"; color stc = clrSilver;
   if(rsi[0] <= InpRsiLow && pb <= InpPbLow) { st = "QUA BAN - cho BUY"; stc = InpBuyColor; }
   else if(rsi[0] >= InpRsiHigh && pb >= InpPbHigh) { st = "QUA MUA - cho SELL"; stc = InpSellColor; }
   double winPerLot = PerLot(InpTpUsd);
   double nextLot = InpBaseLot;
   bool useRec = !g_dca || InpDcaUseRecovery;
   if(!useRec) nextLot = InpBaseLot;
   else if(ArraySize(g_lotTab) > 0) nextLot = ListLot(g_cum > 0 ? g_streak : 0);
   else if(g_cum > 0) nextLot = (InpLotMultiplier > 0) ? MathMax(g_nextLot, InpBaseLot) : ((winPerLot > 0) ? MathCeil((g_cum + InpBaseLot * winPerLot) / winPerLot / 0.01) * 0.01 : InpBaseLot);
   int rows = 11;
   string bg = PFX + "BG";
   int rowH = InpPanelFont * 2 + 2, W = InpPanelFont * 36, H = rows * rowH + 20;
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPanelX);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPanelY);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'16,20,32');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, clrDimGray);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_ZORDER, 0);
     }
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, W); ObjectSetInteger(0, bg, OBJPROP_YSIZE, H);
   color pc = g_totalPnl >= 0 ? InpBuyColor : InpSellColor;
   color fc = g_openFloat >= 0 ? InpBuyColor : InpSellColor;
   PanelRow(0, StringFormat("GOLDBOT RSI+BB  %s  [%s]", EnumToString(g_tf), g_halt ? "DA DUNG - GO LO XONG" : (InpEnabled ? "BAT" : "TAT")), g_halt ? clrYellow : clrWhite);
   PanelRow(1, StringFormat("RSI %.1f | %%B %.2f | %s", rsi[0], pb, st), stc);
   PanelRow(2, StringFormat("Tong chu ky: %d  (thang %d / thua %d)", g_nWin + g_nLoss, g_nWin, g_nLoss), clrWhite);
   PanelRow(3, StringFormat("PROFIT DA DONG: %s$%.2f", g_totalPnl >= 0 ? "+" : "-", MathAbs(g_totalPnl)), pc);
   PanelRow(4, StringFormat("CHUOI THUA DAI NHAT: %d lenh", g_maxLossRun), clrOrangeRed);
   PanelRow(5, StringFormat("TONG AM LON NHAT 1 CHUOI: -$%.2f (%d lenh)", g_worstStreakSum, g_worstStreakN), clrOrangeRed);
   double worst1 = MathMax(g_worstLoss, g_openFloat < 0 ? -g_openFloat : 0.0);   // lenh am sau nhat (ke ca lenh dang mo)
   PanelRow(6, StringFormat("LENH AM SAU NHAT: -$%.2f", worst1), clrOrangeRed);
   PanelRow(7, StringFormat("Dang mo: %s  %s$%.2f", g_openDesc, g_openFloat >= 0 ? "+" : "-", MathAbs(g_openFloat)), g_openDesc == "Khong co lenh mo" ? clrSilver : fc);
   if(g_openDesc == "Khong co lenh mo" && g_cum > 0 && InpEnabled && !g_halt)
      PanelRow(7, StringFormat("DANG GO LO $%.2f - cho %s", g_cum, InpRecoveryReentry ? "RSI vao vung" : "nen tin hieu moi"), clrOrange);
   if(!useRec)
     {
      double vol, maxLoss; DcaPlan(InpBaseLot, vol, maxLoss);
      PanelRow(8, StringFormat("DCA: nguoc %.1f gia thi nhoi (toi da %d), lot x%.2f, TP TB+%.1f gia", InpDcaStepGia, InpDcaMaxAdds, InpDcaLotMult, InpDcaTpGia), clrAqua);
      if(InpDcaUseSL)
        {
         int sv = maxLoss > 0 ? (int)(AccountInfoDouble(ACCOUNT_EQUITY) / maxLoss) : 0;
         PanelRow(9, StringFormat("1 RO THUA TOI DA ~$%.0f (tong %.2f lot) | von chiu ~%d ro", maxLoss, vol, sv), sv < 8 ? clrOrangeRed : (sv < 20 ? clrOrange : InpBuyColor));
        }
      else
        {
         double perGia = vol * PerLot(1.0);   // USD lo them cho moi 1 gia di nguoc khi da nhoi du
         double room = perGia > 0 ? AccountInfoDouble(ACCOUNT_EQUITY) / perGia : 0;
         PanelRow(9, StringFormat("KHONG SL! nhoi du %.2f lot: von chiu them ~%.0f gia nguoc", vol, room), clrRed);
        }
     }
   else
     {
      string lotMode = ArraySize(g_lotTab) > 0 ? "BANG LOT TU CHINH (KHONG go het lo)" : (InpLotMultiplier > 0 ? StringFormat("NHAN x%.2f (KHONG go het lo)", InpLotMultiplier) : "GO HET LO");
      PanelRow(8, StringFormat("Lot ke tiep: %.2f  | %s%s", nextLot, lotMode, g_dca ? " + DCA" : ""), InpLotMultiplier > 0 || ArraySize(g_lotTab) > 0 ? clrOrange : clrSilver);
      double lastLot; string why; int sv = SurviveLosses(lastLot, why);
      PanelRow(9, StringFormat("VON CON CHIU DUOC: %d lenh thua nua (lot cuoi %.2f, %s)", sv, lastLot, why), sv < 8 ? clrOrangeRed : (sv < 11 ? clrOrange : InpBuyColor));
     }
   if(!InpBreakFilter) PanelRow(10, "Loc pha gia: TAT", clrSilver);
   else if(g_brOn) PanelRow(10, StringFormat("!! PHA GIA %s (%d/4 dau hieu) - NGUNG VAO LENH", g_brDir > 0 ? "LEN" : "XUONG", g_brScore), clrRed);
   else PanelRow(10, "Thi truong binh thuong - cho phep vao lenh", InpBuyColor);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   TrackFloat();
   datetime cur = iTime(_Symbol, g_tf, 0);
   static datetime brBar = 0;
   if(cur != brBar) { brBar = cur; UpdateBreakout(); }
   CheckBasketClosed();               // phong khi lo mat su kien giao dich
   if(g_dca) ManageDca();
   static uint lastPanel = 0;
   if(InpShowChart && GetTickCount() - lastPanel > 1000) { lastPanel = GetTickCount(); UpdatePanel(); }
   if(!InpEnabled || g_halt) return;
   if(cur == g_lastBar) return;
   g_lastBar = cur;
   if(InpShowChart)
     {
      bool bb, ss; double r0, p0;                       // ve mui ten ke ca khi dang co lenh mo
      if(SignalAt(1, bb, ss, r0, p0)) { if(bb) DrawSignalArrow(1, true); if(ss) DrawSignalArrow(1, false); }
     }

   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_peak) { g_peak = eq; SaveState(); }
   if(InpKillDDPct > 0 && eq <= g_peak * (1.0 - InpKillDDPct / 100.0))
     { Print("KILL-SWITCH: equity giam qua muc, EA dung vao lenh"); return; }

   if(HasPosition()) return;

   bool buy, sell; double rsiV, pbV;
   bool recov = (InpRecoveryReentry && g_cum > 0 && (!g_dca || InpDcaUseRecovery));
   if(!SignalAt(1, buy, sell, rsiV, pbV, recov)) return;
   if(!buy && !sell) return;
   if(InpShowChart) DrawSignalArrow(1, buy);
   if(InpBreakFilter && g_brOn)
     { PrintFormat("Co tin hieu %s nhung BO QUA: dang pha gia %s", buy ? "BUY" : "SELL", g_brDir > 0 ? "LEN" : "XUONG"); return; }
   double spreadUsd = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(spreadUsd > InpMaxSpreadUsd)
     { PrintFormat("Co tin hieu %s nhung BO QUA: spread $%.3f > gioi han $%.2f", buy ? "BUY" : "SELL", spreadUsd, InpMaxSpreadUsd); return; }

   double lots = CalcLots(buy);
   if(lots <= 0) return;
   double minStop = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double sld = MathMax(g_dca ? DcaDist(InpDcaMaxAdds) + InpDcaStopGia : InpSlUsd, minStop);
   double tpd = MathMax(g_dca ? InpDcaTpGia : InpTpUsd, minStop);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   bool noSL = g_dca && !InpDcaUseSL;
   if(buy)
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(!trade.Buy(lots, _Symbol, px, noSL ? 0.0 : NormalizeDouble(px - sld, digits), NormalizeDouble(px + tpd, digits), "RECOV"))
         PrintFormat("Buy loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   else
     {
      double px = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!trade.Sell(lots, _Symbol, px, noSL ? 0.0 : NormalizeDouble(px + sld, digits), NormalizeDouble(px - tpd, digits), "RECOV"))
         PrintFormat("Sell loi %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }
   PrintFormat("Mo %s %.2f lot (cum=%.2f, streak=%d)", buy ? "BUY" : "SELL", lots, g_cum, g_streak);
  }
//+------------------------------------------------------------------+
