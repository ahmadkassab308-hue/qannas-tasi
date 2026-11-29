//+------------------------------------------------------------------+
//|                                              KassabcoSniper.mq5  |
//|                       كسابكو للقنص - KassabCo Sniper EA             |
//|  Tick-momentum scalper with on-chart Start/Stop control panel   |
//+------------------------------------------------------------------+
#property copyright   "KassabCo"
#property version     "1.00"
#property description "كسابكو للقنص - بوت قنص لحظي على حركة التيك"
#property strict

#include <Trade\Trade.mqh>

//--- signal mode
enum ENUM_SNIPER_MODE
  {
   SNIPER_MOMENTUM = 0, // ركوب الاندفاع (Momentum)
   SNIPER_REVERSAL = 1  // عكس الاندفاع (Reversal)
  };

//====================== INPUTS ======================================
input group "=== التشغيل ==="
input bool     InpStartOnLoad      = false;    // تشغيل تلقائي عند التحميل
input ulong    InpMagic            = 770077;   // الرقم السحري Magic
input string   InpComment          = "KassabCo Sniper";

input group "=== حجم الصفقة ==="
input double   InpLots             = 0.01;     // اللوت الثابت
input bool     InpUseRiskPercent   = false;    // حساب اللوت بنسبة مخاطرة
input double   InpRiskPercent      = 0.5;      // نسبة المخاطرة لكل صفقة %

input group "=== الإشارة (القنص) ==="
input ENUM_SNIPER_MODE InpMode     = SNIPER_MOMENTUM; // نمط القنص
input int      InpWindowMs         = 400;      // نافذة القياس بالملي ثانية
input int      InpTriggerPoints    = 12;       // الحركة المطلوبة بالنقاط داخل النافذة
input int      InpMinTicks         = 3;        // أقل عدد تيكات داخل النافذة
input int      InpCooldownMs       = 0;        // فاصل بين الصفقات ms (0 = بلا انتظار)
input int      InpTimerMs          = 10;       // سرعة الفحص بالمؤقت ms
input bool     InpBothDirections   = true;     // السماح بالشراء والبيع معا

input group "=== حدود الصفقات ==="
input int      InpMaxPositions     = 0;        // أقصى صفقات مفتوحة (0 = بلا حد)
input int      InpMaxPerSignal     = 1;        // عدد الصفقات لكل إشارة (طلقات)
input int      InpMaxSpreadPoints  = 30;       // أقصى سبريد مسموح بالنقاط (0 = تعطيل)
input int      InpSlippagePoints   = 20;       // الانزلاق المسموح
input bool     InpAsyncOrders      = true;     // إرسال غير متزامن (أسرع)

input group "=== إدارة الصفقة ==="
input int      InpSLPoints         = 150;      // وقف الخسارة بالنقاط (0 = بدون)
input int      InpTPPoints         = 100;      // جني الربح بالنقاط (0 = بدون)
input int      InpBreakEvenPoints  = 30;       // نقل الوقف للدخول بعد ربح (0 = تعطيل)
input int      InpTrailStartPoints = 40;       // بدء الوقف المتحرك (0 = تعطيل)
input int      InpTrailDistPoints  = 25;       // مسافة الوقف المتحرك
input int      InpTrailStepPoints  = 5;        // خطوة تحديث الوقف المتحرك

input group "=== حماية الحساب ==="
input double   InpMaxDailyLossPct  = 10.0;     // أقصى خسارة يومية % (0 = تعطيل)
input double   InpDailyTargetPct   = 0.0;      // هدف ربح يومي % (0 = تعطيل)
input bool     InpCloseAllOnLimit  = true;     // إغلاق الكل عند بلوغ الحد

input group "=== اللوحة ==="
input bool     InpArabicPanel      = true;     // لوحة بالعربي (false = English)
input int      InpPanelX           = 15;       // موقع اللوحة X
input int      InpPanelY           = 30;       // موقع اللوحة Y

//====================== GLOBALS =====================================
CTrade   trade;

#define  BUF   1024
#define  PFX   "KSB_"

double   g_bid[BUF];
long     g_msc[BUF];
long     g_total      = 0;
long     g_lastMsc    = 0;
long     g_armMsc     = 0;       // ticks before this time are ignored (re-arm after a shot)
ulong    g_lastShot   = 0;       // GetTickCount64 of last entry

bool     g_running    = false;
string   g_lockReason = "";
int      g_dayKey     = 0;
double   g_dayStartBal= 0.0;
long     g_shotsToday = 0;
ulong    g_lastPanel  = 0;
string   g_gvName;

const color CLR_BG     = C'16,28,52';    // dark navy
const color CLR_BORDER = C'110,120,135'; // gray
const color CLR_TEXT   = C'205,210,218';
const color CLR_TITLE  = C'120,170,255';
const color CLR_ON     = C'20,140,70';
const color CLR_OFF    = C'190,35,35';
const color CLR_BTN    = C'70,80,95';

//+------------------------------------------------------------------+
string T(const string ar, const string en) { return InpArabicPanel ? ar : en; }

//+------------------------------------------------------------------+
int OnInit()
  {
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(InpAsyncOrders);
   trade.LogLevel(LOG_LEVEL_ERRORS);

   g_gvName = PFX + _Symbol + "_" + (string)InpMagic + "_RUN";
   if(GlobalVariableCheck(g_gvName))
      g_running = (GlobalVariableGet(g_gvName) > 0.5);
   else
      g_running = InpStartOnLoad;

   ResetDay();
   CreatePanel();
   UpdatePanel(true);

   EventSetMillisecondTimer(MathMax(1, InpTimerMs));
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, false);
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   GlobalVariableSet(g_gvName, g_running ? 1.0 : 0.0);
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void OnTick()  { Engine(); }
void OnTimer() { Engine(); }

//+------------------------------------------------------------------+
//| main loop - called on every tick and every timer event           |
//+------------------------------------------------------------------+
void Engine()
  {
   PushTick();
   CheckDay();
   CheckAccountLimits();

   if(g_running)
     {
      int sig = GetSignal();
      if(sig != 0) Fire(sig);
     }

   ManagePositions();

   ulong now = GetTickCount64();
   if(now - g_lastPanel >= 250) { UpdatePanel(false); g_lastPanel = now; }
  }

//+------------------------------------------------------------------+
void PushTick()
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t)) return;
   if(t.time_msc == g_lastMsc) return;
   g_lastMsc = t.time_msc;
   int k = (int)(g_total % BUF);
   g_bid[k] = t.bid;
   g_msc[k] = t.time_msc;
   g_total++;
  }

//+------------------------------------------------------------------+
//| +1 buy, -1 sell, 0 nothing                                       |
//+------------------------------------------------------------------+
int GetSignal()
  {
   if(g_total < 2) return 0;
   long   lastIdx = g_total - 1;
   int    kl      = (int)(lastIdx % BUF);
   long   nowMsc  = g_msc[kl];
   double price   = g_bid[kl];
   double ref     = price;
   int    ticks   = 0;
   long   stop    = MathMax(0, g_total - BUF);

   for(long i = lastIdx - 1; i >= stop; i--)
     {
      int k = (int)(i % BUF);
      if(nowMsc - g_msc[k] > InpWindowMs) break;
      if(g_msc[k] < g_armMsc) break;
      ref = g_bid[k];
      ticks++;
     }
   if(ticks < InpMinTicks) return 0;

   double move = (price - ref) / _Point;
   int s = 0;
   if(move >=  InpTriggerPoints) s =  1;
   if(move <= -InpTriggerPoints) s = -1;
   if(InpMode == SNIPER_REVERSAL) s = -s;
   return s;
  }

//+------------------------------------------------------------------+
void Fire(const int dir)
  {
   ulong now = GetTickCount64();
   if(InpCooldownMs > 0 && now - g_lastShot < (ulong)InpCooldownMs) return;

   if(InpMaxSpreadPoints > 0 &&
      SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPoints) return;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)) return;

   if(!InpBothDirections)
     {
      int b, s; CountPositions(b, s);
      if(dir > 0 && s > 0) return;
      if(dir < 0 && b > 0) return;
     }

   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t)) return;

   double lots  = CalcLots();
   if(lots <= 0) return;
   int    shots = MathMax(1, InpMaxPerSignal);

   for(int i = 0; i < shots; i++)
     {
      if(InpMaxPositions > 0 && TotalPositions() >= InpMaxPositions) break;

      double sl = 0, tp = 0;
      bool ok;
      if(dir > 0)
        {
         if(InpSLPoints > 0) sl = NormalizeDouble(t.ask - InpSLPoints * _Point, _Digits);
         if(InpTPPoints > 0) tp = NormalizeDouble(t.ask + InpTPPoints * _Point, _Digits);
         ok = trade.Buy(lots, _Symbol, t.ask, sl, tp, InpComment);
        }
      else
        {
         if(InpSLPoints > 0) sl = NormalizeDouble(t.bid + InpSLPoints * _Point, _Digits);
         if(InpTPPoints > 0) tp = NormalizeDouble(t.bid - InpTPPoints * _Point, _Digits);
         ok = trade.Sell(lots, _Symbol, t.bid, sl, tp, InpComment);
        }
      if(ok) g_shotsToday++;
      else   PrintFormat("KassabCo: order failed %d - %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
     }

   g_lastShot = now;
   g_armMsc   = g_lastMsc + 1;   // re-arm: wait for a fresh burst
  }

//+------------------------------------------------------------------+
double CalcLots()
  {
   double minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double lots = InpLots;

   if(InpUseRiskPercent && InpSLPoints > 0)
     {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tv > 0 && ts > 0)
        {
         double perPointPerLot = tv * _Point / ts;
         double risk = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPercent / 100.0;
         lots = risk / (InpSLPoints * perPointPerLot);
        }
     }
   if(step <= 0) step = 0.01;
   lots = MathFloor(lots / step) * step;
   lots = MathMax(minL, MathMin(maxL, lots));
   return NormalizeDouble(lots, 2);
  }

//+------------------------------------------------------------------+
void ManagePositions()
  {
   if(InpBreakEvenPoints <= 0 && InpTrailStartPoints <= 0) return;
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t)) return;
   long   stopLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = (stopLvl + 1) * _Point;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      long   type  = PositionGetInteger(POSITION_TYPE);
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl    = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      double newSL = sl;

      if(type == POSITION_TYPE_BUY)
        {
         double profitPts = (t.bid - open) / _Point;
         if(InpBreakEvenPoints > 0 && profitPts >= InpBreakEvenPoints && (sl < open || sl == 0))
            newSL = open + _Point;
         if(InpTrailStartPoints > 0 && profitPts >= InpTrailStartPoints)
           {
            double cand = t.bid - InpTrailDistPoints * _Point;
            if(cand > newSL + InpTrailStepPoints * _Point || newSL == 0) newSL = cand;
           }
         newSL = NormalizeDouble(newSL, _Digits);
         if(newSL > sl + _Point / 2 && t.bid - newSL >= minDist)
            trade.PositionModify(tk, newSL, tp);
        }
      else
        {
         double profitPts = (open - t.ask) / _Point;
         if(InpBreakEvenPoints > 0 && profitPts >= InpBreakEvenPoints && (sl > open || sl == 0))
            newSL = open - _Point;
         if(InpTrailStartPoints > 0 && profitPts >= InpTrailStartPoints)
           {
            double cand = t.ask + InpTrailDistPoints * _Point;
            if(cand < newSL - InpTrailStepPoints * _Point || newSL == 0) newSL = cand;
           }
         newSL = NormalizeDouble(newSL, _Digits);
         if((sl == 0 || newSL < sl - _Point / 2) && newSL > 0 && newSL - t.ask >= minDist)
            trade.PositionModify(tk, newSL, tp);
        }
     }
  }

//+------------------------------------------------------------------+
int TotalPositions()
  {
   int b, s; CountPositions(b, s);
   return b + s;
  }

//+------------------------------------------------------------------+
void CountPositions(int &buys, int &sells)
  {
   buys = 0; sells = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) buys++; else sells++;
     }
  }

//+------------------------------------------------------------------+
double FloatingProfit()
  {
   double p = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      p += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return p;
  }

//+------------------------------------------------------------------+
void CloseAll()
  {
   bool wasAsync = InpAsyncOrders;
   trade.SetAsyncMode(true);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      trade.PositionClose(tk);
     }
   trade.SetAsyncMode(wasAsync);
  }

//+------------------------------------------------------------------+
int DayKey()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   return d.year * 1000 + d.day_of_year;
  }

void ResetDay()
  {
   g_dayKey      = DayKey();
   g_dayStartBal = AccountInfoDouble(ACCOUNT_BALANCE);
   g_shotsToday  = 0;
   if(StringLen(g_lockReason) > 0) g_lockReason = "";
  }

void CheckDay() { if(DayKey() != g_dayKey) ResetDay(); }

//+------------------------------------------------------------------+
void CheckAccountLimits()
  {
   if(g_dayStartBal <= 0) return;
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double pct = (eq - g_dayStartBal) / g_dayStartBal * 100.0;

   if(InpMaxDailyLossPct > 0 && pct <= -InpMaxDailyLossPct)
      Lock(T("تم بلوغ حد الخسارة اليومي", "Daily loss limit hit"));
   else if(InpDailyTargetPct > 0 && pct >= InpDailyTargetPct)
      Lock(T("تم تحقيق الهدف اليومي", "Daily target reached"));
  }

void Lock(const string why)
  {
   if(g_lockReason == why && !g_running) return;
   g_lockReason = why;
   if(g_running) { g_running = false; GlobalVariableSet(g_gvName, 0.0); }
   if(InpCloseAllOnLimit && TotalPositions() > 0) CloseAll();
   PrintFormat("KassabCo: %s", why);
   UpdatePanel(true);
  }

//====================== PANEL =======================================
void MakeRect(const string n, int x, int y, int w, int h, color bg, color br)
  {
   ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, br);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 0);
  }

void MakeLabel(const string n, int x, int y, const string txt, color c, int size = 9)
  {
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, n, OBJPROP_FONT, "Tahoma");
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 1);
  }

void MakeButton(const string n, int x, int y, int w, int h, const string txt, color bg)
  {
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, CLR_BORDER);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 10);
   ObjectSetString(0, n, OBJPROP_FONT, "Tahoma");
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 2);
  }

//+------------------------------------------------------------------+
void CreatePanel()
  {
   int x = InpPanelX, y = InpPanelY, w = 250, h = 236;
   MakeRect(PFX + "BG", x, y, w, h, CLR_BG, CLR_BORDER);
   MakeRect(PFX + "HDR", x, y, w, 30, C'28,48,90', CLR_BORDER);
   MakeLabel(PFX + "TITLE", x + 12, y + 6, T("كسابكو للقنص", "KassabCo Sniper"), CLR_TITLE, 12);

   MakeButton(PFX + "BTN_RUN",   x + 10,  y + 40, 112, 34, "", CLR_OFF);
   MakeButton(PFX + "BTN_CLOSE", x + 128, y + 40, 112, 34, T("إغلاق الكل", "Close All"), CLR_BTN);
  }

//+------------------------------------------------------------------+
void UpdatePanel(const bool force)
  {
   int x = InpPanelX + 12, y = InpPanelY + 84, dy = 20;

   string runTxt = g_running ? T("■ إيقاف", "■ STOP") : T("▶ تشغيل", "▶ START");
   ObjectSetString (0, PFX + "BTN_RUN", OBJPROP_TEXT, runTxt);
   ObjectSetInteger(0, PFX + "BTN_RUN", OBJPROP_BGCOLOR, g_running ? CLR_OFF : CLR_ON);

   int b, s; CountPositions(b, s);
   double fl   = FloatingProfit();
   double eq   = AccountInfoDouble(ACCOUNT_EQUITY);
   double day  = eq - g_dayStartBal;
   double dpct = g_dayStartBal > 0 ? day / g_dayStartBal * 100.0 : 0;
   long   spr  = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);

   string st = g_running ? T("الحالة: يعمل - يقنص", "Status: RUNNING")
                         : T("الحالة: متوقف", "Status: STOPPED");
   MakeLabel(PFX + "L0", x, y,          st, g_running ? C'80,220,130' : CLR_TEXT, 10);
   MakeLabel(PFX + "L1", x, y + dy,     StringFormat("%s %d   (B %d / S %d)", T("الصفقات:", "Positions:"), b + s, b, s), CLR_TEXT);
   MakeLabel(PFX + "L2", x, y + dy * 2, StringFormat("%s %.2f", T("الربح العائم:", "Floating:"), fl), fl >= 0 ? C'80,220,130' : C'255,80,80');
   MakeLabel(PFX + "L3", x, y + dy * 3, StringFormat("%s %.2f  (%.2f%%)", T("نتيجة اليوم:", "Today:"), day, dpct), day >= 0 ? C'80,220,130' : C'255,80,80');
   MakeLabel(PFX + "L4", x, y + dy * 4, StringFormat("%s %I64d", T("طلقات اليوم:", "Shots today:"), g_shotsToday), CLR_TEXT);
   MakeLabel(PFX + "L5", x, y + dy * 5, StringFormat("%s %d   %s %s", T("السبريد:", "Spread:"), spr,
             T("الحد:", "Max:"), InpMaxPositions > 0 ? (string)InpMaxPositions : T("مفتوح", "∞")), 
             (InpMaxSpreadPoints > 0 && spr > InpMaxSpreadPoints) ? C'255,80,80' : CLR_TEXT);
   MakeLabel(PFX + "L6", x, y + dy * 6, g_lockReason == "" ? " " : "⚠ " + g_lockReason, C'255,60,60', 9);

   ChartRedraw();
  }

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id != CHARTEVENT_OBJECT_CLICK) return;

   if(sparam == PFX + "BTN_RUN")
     {
      g_running = !g_running;
      if(g_running)
        {
         g_lockReason = "";
         g_armMsc     = g_lastMsc + 1;  // start fresh, ignore old ticks
        }
      GlobalVariableSet(g_gvName, g_running ? 1.0 : 0.0);
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      UpdatePanel(true);
     }
   else if(sparam == PFX + "BTN_CLOSE")
     {
      CloseAll();
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      UpdatePanel(true);
     }
  }
//+------------------------------------------------------------------+
