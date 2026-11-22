//+------------------------------------------------------------------+
//| TH3_Stress_Test.mq5                                              |
//| MT5 runtime stress harness - the mirror of tests/TH3_Stress_Test.mq4|
//|                                                                   |
//| Drives the REAL event chain under the worst loads and prices every|
//| action in microseconds. Compiles the SAME production include chain|
//| as `Biotak Trigger TH3.mq5` (including the render engine), so a    |
//| green number is a number from the code the user actually runs.    |
//|                                                                   |
//| LAUNCH (fully automatic, no dragging onto a chart):                |
//|   tools\mt5-stress.ps1  ->  terminal64.exe /config:th3-stress.ini |
//| The [StartUp] section runs this script on a fresh chart. The       |
//| verdict is written to a FLUSHED file + TH5Stress.done marker,      |
//| because MT5's Experts journal is RAM-buffered and can be empty     |
//| minutes after a finished run (the P-DRAW-126 lesson from MT4).     |
//+------------------------------------------------------------------+
#property strict
#property script_show_inputs
#property description "Drives the real MT5 event chain under worst-case load and prices every action"

// The entry's render-engine build. The harness must price the SAME code.
#define BIOTAK_RENDER_ENGINE

// ---- EXACTLY the indicator's include chain, in the entry's order ----
#include "..\Biotak\BuildConfig.mqh"
#include "..\Biotak\MathConstants.mqh"
#include "..\Biotak\Logger.mqh"
// MT5-ONLY PLATFORM LAYER - must precede every shared module.
#include "..\MT5Compat\MQL5Compat.mqh"

#include "..\Biotak\Profiler.mqh"
#include "..\Biotak\PropertiesAndInputs.mqh"
#include "..\Biotak\ConstantsAndEnums.mqh"
#include "..\Biotak\ProjectConstants.mqh"
#include "..\Biotak\InputValidator.mqh"
#include "..\Biotak\FloatingPointHelper.mqh"
#include "..\Biotak\ObjectCountManager.mqh"
#include "..\Biotak\PerformanceOptimizations.mqh"
#include "..\Biotak\InputValidationEnhanced.mqh"
#include "..\Biotak\RuntimeSettings.mqh"
#include "..\Biotak\GlobalVariables.mqh"
#include "..\Biotak\UtilityFunctions.mqh"
#include "..\Biotak\BaseKnotTool.mqh"
#include "..\Biotak\HRayTool.mqh"
#ifdef BIOTAK_RENDER_ENGINE
#include "..\Engine\RenderCore.mqh"
#endif
#include "..\Biotak\PathTool.mqh"
#include "..\Biotak\CalculationCache.mqh"
#include "..\Biotak\ZoneFactory.mqh"
#include "..\Biotak\ZoneConfig.mqh"
#include "..\Biotak\ZoneConstants.mqh"
#include "..\Biotak\ObjectCache.mqh"
#include "..\Biotak\PropertyChangeDetector.mqh"
#include "..\Biotak\VisibilityManager.mqh"
#include "..\Biotak\TimeframeFunctions.mqh"
#include "..\Biotak\FractalTimeframes.mqh"
#include "..\Biotak\StandardTimeframes.mqh"
#include "..\Biotak\THCalculations.mqh"
#include "..\Biotak\ATRCalculations.mqh"
#include "..\Biotak\TradePlanFormulas.mqh"
#include "..\Biotak\AdaptiveScaling.mqh"
#include "..\Biotak\BasePriceManager.mqh"
#include "..\Biotak\WaveAnalysis.mqh"
#include "..\Biotak\FrequencyOptimizer.mqh"
#include "..\Biotak\TH3Tool.mqh"
#include "..\Biotak\ObjectFunctions.mqh"
#include "..\Biotak\DrawToolbar.mqh"
#include "..\Biotak\CardMetrics.mqh"
#include "..\Biotak\DrawStrip.mqh"
#include "..\Biotak\ExtendedDrawingFunctions.mqh"
#include "..\Biotak\ComboEngine.mqh"
#include "..\Biotak\FactorMode.mqh"
#ifdef BIOTAK_RENDER_ENGINE
#include "..\Engine\RenderBridge.mqh"
#endif
#include "..\Biotak\LevelPipeline.mqh"
#include "..\Biotak\ModeDefinitions.mqh"
#include "..\Biotak\LabelFunctions.mqh"
#include "..\Biotak\AlertFunctions.mqh"
#include "..\Biotak\HistoricalDataFunctions.mqh"
#include "..\Biotak\Sessions_Time.mqh"
#include "..\Biotak\Sessions_Model.mqh"
#include "..\Biotak\Sessions_Draw.mqh"
#include "..\Biotak\EventHandlers.mqh"
#include "..\Biotak\HTFCandles.mqh"
#include "..\Biotak\BiotakKit.mqh"
#include "..\Biotak\BiotakMenu.mqh"
#include "..\Biotak\BiotakPanels.mqh"

// ---- BUDGETS. WARN = the live ledger's one-event budget; HANG = a frozen ----
// ---- screen. One action over HANG is a defect, not a slow frame.        ----
#define STRESS_WARN_MS   40
#define STRESS_HANG_MS   2000
#define STRESS_FOREIGN   400
#define STRESS_OURS      300
#define STRESS_MOVES     300
#define STRESS_DONE_MARKER "TH5Stress.done"

int   g_stFail = 0;
int   g_stWarn = 0;
long  g_stUs   = 0;
int   g_linesH = INVALID_HANDLE;
int   g_doneH  = INVALID_HANDLE;

// The verdict owns a channel no build switch can compile away. MT5 buffers
// its Experts journal in RAM, so the reader must never wait on Print().
void StVerdictEmit(const string line)
{
   Print("[STRESS] ", line);
   if(g_linesH == INVALID_HANDLE)
      g_linesH = FileOpen("biotak_diag_STRESS_" + Symbol() + "_" + IntegerToString(ChartID()) + ".txt",
                          FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(g_linesH == INVALID_HANDLE) return;
   FileWrite(g_linesH, line);
   FileFlush(g_linesH);
}
void StW(const string line) { StVerdictEmit(line); }
void StDone(const string verdict)
{
   StW("DONE: " + verdict);
   if(g_linesH != INVALID_HANDLE) { FileClose(g_linesH); g_linesH = INVALID_HANDLE; }
   g_doneH = FileOpen(STRESS_DONE_MARKER, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(g_doneH == INVALID_HANDLE) { Print("[STRESS] marker REFUSED err=", GetLastError()); return; }
   FileWrite(g_doneH, (StringFind(verdict, "SKIP") == 0 ? verdict : ("DONE " + verdict)));
   FileClose(g_doneH);
   g_doneH = INVALID_HANDLE;
}

void   StBegin() { g_stUs = (long)GetMicrosecondCount(); }
long   StUs()    { return (long)GetMicrosecondCount() - g_stUs; }
double StEnd()   { return (double)(StUs() / 10000 * 10) / 100.0; }

void StReport(const string name, const int n, const double worst, const double total, const string extra)
{
   string verdict = "OK";
   if(worst >= STRESS_HANG_MS)      { verdict = "HANG"; g_stFail++; }
   else if(worst >= STRESS_WARN_MS) { verdict = "SLOW"; g_stWarn++; }
   StW(name + " n=" + IntegerToString(n) +
       " worst_ms=" + DoubleToString(worst, 1) +
       " total_ms=" + DoubleToString(total, 1) +
       " objs=" + IntegerToString(ObjectsTotal(ChartID(), -1, -1)) +
       (extra == "" ? "" : (" " + extra)) +
       " verdict=" + verdict);
}

//+------------------------------------------------------------------+
//| THE REAL EVENT CHAIN, mirrored line for line from the entry's     |
//| OnChartEvent (Biotak Trigger TH3.mq5:499-...). A harness that      |
//| called only OnChartEventHandler would price half an event and     |
//| report a green fail=0 that proves nothing about the mouse path.   |
//+------------------------------------------------------------------+
void StDispatch(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   // MT5-ONLY: the entry's two platform filters first (our own programmatic
   // object events and the double-release dedupe). The real event pays these.
   if((id == CHARTEVENT_OBJECT_CREATE || id == CHARTEVENT_OBJECT_DELETE) &&
      CompatConsumeObjEvent(id, sparam)) return;
   if(CompatOneClickDedupe(id, sparam, ClickOwnedByUs(sparam))) return;

   bool wasInEvent = g_inChartEvent;
   g_inChartEvent = true;
   CompatFrameBegin();
   OnChartEventHandler(id, lparam, dparam, sparam);
   HandleUIChartEvent(id, lparam, dparam, sparam);
   DrawStripOnEvent(id, lparam, dparam, sparam);
   int palAsk = DrawStripPalAsked();
   if(palAsk >= 0) PalOpenDraw(DrawStripPlateX(), DrawStripPlateY(), DrawStripPlateW());
   int dsAsk = DrawStripRefreshTake();
   if(dsAsk > 0) RefreshDisplay(REFRESH_ALL);
   if(DrawStripPalRepaintTake()) { DrawStripPaint(); ChartRedraw(); }
   if(!DrawStripPalParentLive() && PalKindIsDrawing(g_PalKind)) PalClose();
   DrawStripSurfaceClear();
   if(g_PalOpen && PalKindIsDrawing(g_PalKind) && DrawStripPalTargetLive())
      DrawStripSurfacePublish(g_PalX, g_PalY, PalW(), PalH());
   CoopPump();
#ifdef BIOTAK_RENDER_ENGINE
   if(id == CHARTEVENT_CHART_CHANGE || id == CHARTEVENT_KEYDOWN || id == CHARTEVENT_OBJECT_CLICK)
      RBridgePump(IsIndicatorHidden(), g_linesVisible, inpShowMidZones);
#endif
   UISyncDrain();
   CompatFrameEnd();
   g_inChartEvent = wasInEvent;
}

// ---- object helpers: foreign rectangles stand in for "other indicators" ----
bool MakeRect(const string nm, const int colorIdx)
{
   if(ObjectFind(ChartID(), nm) >= 0) ObjectDelete(ChartID(), nm);
   datetime t1 = iTime(_Symbol, _Period, 30), t2 = iTime(_Symbol, _Period, 10);
   if(t1 <= 0 || t2 <= 0) return false;
   if(!ObjectCreate(ChartID(), nm, OBJ_RECTANGLE, 0, t1, High[30], t2, Low[10])) return false;
   ObjectSetInteger(ChartID(), nm, OBJPROP_COLOR, (color)(0x202020 + colorIdx * 0x10101));
   return true;
}
int PfxCount(const string pfx)
{
   int n = 0;
   for(int i = ObjectsTotal(ChartID(), -1, -1) - 1; i >= 0; i--)
      if(StringFind(ObjectName(ChartID(), i), pfx) == 0) n++;
   return n;
}
void SweepStress()
{
   ObjectsDeleteAll(ChartID(), "THStress_", -1, -1);
   ObjectsDeleteAll(ChartID(), "THLevels_Stress_", -1, -1);
}

//+------------------------------------------------------------------+
//| S1 - one create through the real event chain                      |
//+------------------------------------------------------------------+
void SCreate()
{
   long zero = 0; double zd = 0.0;
   string nm = "THStress_Box_A";
   if(!MakeRect(nm, 0)) { StW("S1 SKIP: terminal refused a rectangle"); return; }
   StBegin(); StDispatch(CHARTEVENT_OBJECT_CREATE, zero, zd, nm);
   double ms = StEnd();
   StReport("S1 create-single", 1, ms, ms, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S2 - THE O(N^2) TEST: 400 creates priced at 50 / 200 / 400 objs.  |
//| "even alongside other complete indicators" - the foreign objects  |
//| are the other indicators' chart objects. A whole-chart scan per    |
//| create shows up here as a rising worst_ms.                         |
//+------------------------------------------------------------------+
void SCreateStorm()
{
   long zero = 0; double zd = 0.0;
   for(int k = 1; k <= STRESS_FOREIGN; k++) MakeRect("THStress_S2_" + IntegerToString(k), k % 20);
   int marks[3] = { 50, 200, 400 };
   for(int m = 0; m < 3; m++)
   {
      int target = marks[m];
      double worst = 0, total = 0; int n = 0;
      for(int k = 1; k <= target; k++)
      {
         string nm = "THStress_C_" + IntegerToString(m) + "_" + IntegerToString(k);
         if(!MakeRect(nm, k % 20)) break;
         StBegin();
         StDispatch(CHARTEVENT_OBJECT_CREATE, zero, zd, nm);
         double ms = StEnd();
         total += ms; if(ms > worst) worst = ms; n++;
      }
      StReport("S2 create-storm@" + IntegerToString(target), n, worst, total, "");
   }
   SweepStress();
}

//+------------------------------------------------------------------+
//| S3 - the Ctrl+copy gesture: a chain of copies, each wearing the    |
//| source's ink. Ten repeats, priced.                                 |
//+------------------------------------------------------------------+
void SCopyStorm()
{
   long zero = 0; double zd = 0.0;
   string src = "THStress_Box_A";
   if(!MakeRect(src, 0)) { StW("S3 SKIP: terminal refused a rectangle"); return; }
   double worst = 0, total = 0; int n = 0;
   for(int k = 1; k <= 10; k++)
   {
      string dst = "THStress_Copy_" + IntegerToString(k);
      if(!MakeRect(dst, k % 20)) break;
      StBegin();
      StDispatch(CHARTEVENT_OBJECT_CREATE, zero, zd, dst);
      double ms = StEnd();
      total += ms; if(ms > worst) worst = ms; n++;
      src = dst;
   }
   StReport("S3 copy-storm", n, worst, total, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S4 - the one heavy branch a create can reach: a held grab price    |
//| forces a whole-ladder redraw inside the event.                     |
//+------------------------------------------------------------------+
void SGrabDoor()
{
   long zero = 0; double zd = 0.0;
   string nm = "THStress_Box_A";
   if(!MakeRect(nm, 0)) { StW("S4 SKIP: terminal refused a rectangle"); return; }
   s_ownGrabPrice = 0.0;
   StBegin(); StDispatch(CHARTEVENT_OBJECT_CREATE, zero, zd, nm);
   double shut = StEnd();
   s_ownGrabPrice = (double)ObjectGetDouble(0, nm, OBJPROP_PRICE, 0);
   if(s_ownGrabPrice <= 0) s_ownGrabPrice = Close[1];
   StBegin(); StDispatch(CHARTEVENT_OBJECT_CREATE, zero, zd, nm);
   double open = StEnd();
   s_ownGrabPrice = 0.0;
   StW("S4 grab-door shut_ms=" + DoubleToString(shut, 1) +
       " open_ms=" + DoubleToString(open, 1) +
       " ratio=" + DoubleToString(shut > 0 ? open / shut : 0, 1));
   StReport("S4 grab-open", 1, open, open, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S5 - delete storm, suppressed vs. unsuppressed, plus the real HTF  |
//| bulk purge on a chart that carries the foreign load.               |
//+------------------------------------------------------------------+
void SDeleteStorm()
{
   long zero = 0; double zd = 0.0;
   SweepStress();
   for(int i = 1; i <= STRESS_OURS; i++)
   {
      string nm = "THLevels_Stress_" + IntegerToString(i);
      ObjectCreate(ChartID(), nm, OBJ_TREND, 0, iTime(_Symbol, _Period, 30), High[30],
                   iTime(_Symbol, _Period, 10), Low[10]);
   }
   int made = PfxCount("THLevels_Stress_");
   g_suppressDeleteEvents = false;
   double worst = 0, total = 0;
   for(int i = 1; i <= made; i++)
   {
      string nm = "THLevels_Stress_" + IntegerToString(i);
      ObjectDelete(ChartID(), nm);
      StBegin(); StDispatch(CHARTEVENT_OBJECT_DELETE, zero, zd, nm);
      double ms = StEnd(); total += ms; if(ms > worst) worst = ms;
   }
   StReport("S5 delete-open", made, worst, total, "");

   for(int i = 1; i <= made; i++)
      ObjectCreate(ChartID(), "THLevels_Stress_" + IntegerToString(i), OBJ_TREND, 0,
                   iTime(_Symbol, _Period, 30), High[30], iTime(_Symbol, _Period, 10), Low[10]);
   g_suppressDeleteEvents = true;
   worst = 0; total = 0;
   for(int i = 1; i <= made; i++)
   {
      string nm = "THLevels_Stress_" + IntegerToString(i);
      ObjectDelete(ChartID(), nm);
      StBegin(); StDispatch(CHARTEVENT_OBJECT_DELETE, zero, zd, nm);
      double ms = StEnd(); total += ms; if(ms > worst) worst = ms;
   }
   g_suppressDeleteEvents = false;
   StReport("S5 delete-suppressed", made, worst, total, "");

   int before = ObjectsTotal(ChartID(), -1, -1);
   StBegin(); DeleteHTFCandles(); double purge = StEnd();
   int after = ObjectsTotal(ChartID(), -1, -1);
   StReport("S5 htf-purge", 1, purge, purge,
            " chart_objs=" + IntegerToString(before) + "->" + IntegerToString(after));
   SweepStress();
}

//+------------------------------------------------------------------+
//| S6 - the strip's own open/paint/close, twenty times.               |
//+------------------------------------------------------------------+
void SStripCycle()
{
   string nm = "THStress_Box_A";
   if(!MakeRect(nm, 0)) { StW("S6 SKIP: terminal refused a rectangle"); return; }
   SetIndicatorHiddenState(false);
   double worst = 0, total = 0; int n = 0;
   for(int i = 0; i < 20; i++)
   {
      StBegin();
      bool ok = DrawStripOpenAt(nm, 120, 120);
      DrawStripPaint();
      DrawStripClose();
      double ms = StEnd(); n++; total += ms; if(ms > worst) worst = ms;
      if(!ok) break;
   }
   StReport("S6 strip-cycle", n, worst, total, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S7 - the highest-rate event there is: 300 mouse moves.            |
//+------------------------------------------------------------------+
void SMoveStorm()
{
   long lx = 0; double ly = 0;
   double worst = 0, total = 0;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS, 0);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
   if(cw < 80) cw = 800;
   if(ch < 80) ch = 500;
   string off = "0";
   for(int i = 0; i < STRESS_MOVES; i++)
   {
      lx = (i * 7) % cw; ly = (i * 11) % ch;
      StBegin(); StDispatch(CHARTEVENT_MOUSE_MOVE, lx, ly, off);
      double ms = StEnd(); total += ms; if(ms > worst) worst = ms;
   }
   StReport("S7 move-storm", STRESS_MOVES, worst, total, "");
}

//+------------------------------------------------------------------+
//| S8 - the whole-chart walk the attach makes, with 400 foreign objs. |
//+------------------------------------------------------------------+
void SAttachWalk()
{
   for(int k = 1; k <= STRESS_FOREIGN; k++) MakeRect("THStress_S8_" + IntegerToString(k), k % 20);
   StBegin(); DrawInkMemoInit(); double ms = StEnd();
   StReport("S8 attach-walk", PfxCount("THStress_S8_"), ms, ms, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S9 - THE MT5 TIMER BODY, the P-PERF-190 bottleneck. RefreshKitOnBar|
//| runs on every tick AND every 250 ms timer; BoxExtrasPump inside it  |
//| used to walk the whole chart synchronously (worst 269 ms). With    |
//| 400 foreign objects on the chart this prices the sliced pass.      |
//+------------------------------------------------------------------+
void STimerBody()
{
   for(int k = 1; k <= STRESS_FOREIGN; k++) MakeRect("THStress_S9_" + IntegerToString(k), k % 20);
   double worst = 0, total = 0;
   for(int i = 0; i < 40; i++)
   {
      StBegin();
      RefreshKitOnBar();
      ChartScrollReconcile();
      double ms = StEnd(); total += ms; if(ms > worst) worst = ms;
   }
   StReport("S9 timer-body@400", 40, worst, total, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S10 - the live box resize: 20 steps of the SAME two writers the    |
//| drag stream uses (TH3BaseEditorShow + TH3BaseLadderRender).        |
//+------------------------------------------------------------------+
void SBoxResize()
{
   double pp = GetCachedPipSize(); if(!(pp > 0.0)) pp = Point;
   datetime tA = iTime(_Symbol, _Period, 20), tB = iTime(_Symbol, _Period, 0);
   double cc = iClose(_Symbol, _Period, 0);
   if(tA <= 0 || tB <= 0 || cc <= 0.0 || pp <= 0.0)
   { StW("S10 SKIP: no history for the box resize"); return; }
   TH3BaseEditorShow(tA, cc + 10.0 * pp, tB, cc - 10.0 * pp);
   TH3BaseLadderRender();
   double worst = 0, total = 0;
   for(int i = 1; i <= 20; i++)
   {
      double hh = (10.0 + i) * pp;
      StBegin();
      TH3BaseEditorShow(tA, cc + 0.5 * hh, tB, cc - 0.5 * hh);
      TH3BaseLadderRender();
      double ms = StEnd(); total += ms; if(ms > worst) worst = ms;
   }
   TH3BaseLadderSweep();
   ObjectDelete(ChartID(), TH3_BASE_EDITOR);
   StReport("S10 box-resize", 20, worst, total, "");
   SweepStress();
}

//+------------------------------------------------------------------+
//| S11 - the file the tick path writes, priced (P-HANG-01).          |
//+------------------------------------------------------------------+
void SHistoryPath()
{
   MqlDateTime dt;
   TimeToStruct(TimeGMT(), dt);
   int y = dt.year, d = dt.day_of_year + 1;
   string arr[];
   GetHistoryArray(arr);
   int n = ArraySize(arr);
   if(n <= 0) { StW("S11 SKIP: RAM history empty on this chart"); return; }
   StBegin(); bool wrote = SaveBasePriceHistory(y, d, arr, n); double save = StEnd();
   StW("S11 hist entries=" + IntegerToString(n) + " write=" + IntegerToString(wrote ? 1 : 0) +
       " save_ms=" + DoubleToString(save, 1));
   if(save >= STRESS_WARN_MS) { g_stFail++; StW("S11 verdict=HANG the file path cost over 40 ms"); }
   else StW("S11 verdict=OK");
}

//+------------------------------------------------------------------+
// MT5-ONLY: a script launched from [StartUp] runs on a FRESH chart before the
// terminal has finished syncing that symbol's history. MT4 filled Bars[] before
// OnInit; MT5 does not. Force a sync and wait, bounded, instead of skipping a
// run that would have been valid two seconds later.
bool WaitForHistory(const int need, const int maxWaitSec)
{
   for(int i = 0; i <= maxWaitSec; i++)
   {
      // CopyTime asks the terminal to load the missing bars into the series
      // cache; the first call can return 0 while the sync is in flight. Then
      // refresh the emulated MQL4 series arrays (Bars/Time[]/Close[]) from it,
      // exactly as the entry's OnInit does before any module reads them.
      datetime tmp[];
      int got = CopyTime(_Symbol, _Period, 0, need, tmp);
      if(got > 0) CompatRefreshChartData();
      if(Bars >= need) return true;
      Sleep(1000);
   }
   return (Bars >= need);
}

//+------------------------------------------------------------------+
void OnStart()
{
   if(!WaitForHistory(60, 90))
   {
      string why = "SKIP: fewer than 60 bars after 90s (bars=" + IntegerToString(Bars) +
                   " symbol=" + _Symbol + " tf=" + IntegerToString(_Period) + ")";
      StW(why); StDone(why); return;
   }
   g_UI.btnPrefix = "BiotakMenuV2_" + IntegerToString(ChartID()) + "_";
   StW("begin bars=" + IntegerToString(Bars) + " tf=" + IntegerToString(_Period) +
       " objs=" + IntegerToString(ObjectsTotal(ChartID(), -1, -1)) +
       " prefix=" + inpObjectPrefix);

   SCreate();
   SCreateStorm();
   SCopyStorm();
   SGrabDoor();
   SDeleteStorm();
   SStripCycle();
   SMoveStorm();
   SAttachWalk();
   STimerBody();
   SBoxResize();
   SHistoryPath();

   ChartRedraw();
   int left = PfxCount("THStress_") + PfxCount("THLevels_Stress_");
   StW("RESULT fail=" + IntegerToString(g_stFail) + " slow=" + IntegerToString(g_stWarn) +
       " left=" + IntegerToString(left) +
       " objs=" + IntegerToString(ObjectsTotal(ChartID(), -1, -1)));
   StDone("fail=" + IntegerToString(g_stFail) + " slow=" + IntegerToString(g_stWarn) +
          " left=" + IntegerToString(left));
}
//+------------------------------------------------------------------+
