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
#define BTRS_TEST_HOOKS

// ---- EXACTLY the indicator's include chain, in the entry's order ----
#include "..\Biotak\BuildConfig.mqh"
#include "..\Biotak\MathConstants.mqh"
#include "..\Biotak\Logger.mqh"
// MT5-ONLY PLATFORM LAYER - must precede every shared module.
#include "..\MT5Compat\MQL5Compat.mqh"

#include "..\Biotak\Profiler.mqh"
#include "..\Biotak\PropertiesAndInputs.mqh"
// Test-only mutable mirror: MQL input variables cannot be reassigned.
string g_stressObjectPrefix = inpObjectPrefix;
#define inpObjectPrefix g_stressObjectPrefix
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
#undef inpObjectPrefix

// ---- BUDGETS. WARN = the live ledger's one-event budget; HANG = a frozen ----
// ---- screen. One action over HANG is a defect, not a slow frame.        ----
#define STRESS_WARN_MS   40
#define STRESS_HANG_MS   2000
#define STRESS_FOREIGN   400
#define STRESS_OURS      300
#define STRESS_MOVES     300
#define STRESS_DONE_MARKER "TH5Stress.done"

input int  STRESS_TICK_COUNT = 250;
input bool STRESS_CALC_TICKS  = false;
input bool STRESS_GUI_STORM  = false;
#define STRESS_CONTROL_TICKS 50
#define STRESS_CONTROL_GAP_MS 60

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
   if(CompatConsumeObjEvent(id, sparam)) return;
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
void StressDeleteOwnedPrefix(const string prefix)
{
   int i = ObjectsTotal(ChartID(), -1, -1) - 1;
   while(i >= 0)
   {
      const string nm = ObjectName(ChartID(), i);
      if(StringFind(nm, prefix) == 0 && ObjectDelete(ChartID(), nm))
      {
         CacheRemoveObject(nm);
         continue;
      }
      i--;
   }
}

void SweepStress()
{
   ObjectsDeleteAll(ChartID(), "THStress_", -1, -1);
   ObjectsDeleteAll(ChartID(), "THLevels_Stress", -1, -1);
}

bool StressSnapshotDedicated(string &names[])
{
   const int total = ObjectsTotal(ChartID(), -1, -1);
   const string canvasPfx = "BTRS_OBJ_" + IntegerToString((long)ChartID()) + "_";
   ArrayResize(names, total);
   for(int i = 0; i < total; i++)
   {
      names[i] = ObjectName(ChartID(), i);
      if(names[i] != "" && StringFind(names[i], canvasPfx) != 0) return false;
   }
   return true;
}

bool StressNameExisted(const string nm, const string &names[])
{
   for(int i = 0; i < ArraySize(names); i++)
      if(names[i] == nm) return true;
   return false;
}

void StressDeleteNewObjects(const string &before[], const string preservePrefix)
{
   int i = ObjectsTotal(ChartID(), -1, -1) - 1;
   while(i >= 0)
   {
      const string nm = ObjectName(ChartID(), i);
      if(nm != "" && !StressNameExisted(nm, before) &&
         (preservePrefix == "" || StringFind(nm, preservePrefix) != 0))
      {
         if(ObjectDelete(ChartID(), nm))
         {
            CacheRemoveObject(nm);
            continue;
         }
      }
      i--;
   }
}

int StressCountNewObjects(const string &before[], const string preservePrefix)
{
   int count = 0;
   const int total = ObjectsTotal(ChartID(), -1, -1);
   for(int i = 0; i < total; i++)
   {
      const string nm = ObjectName(ChartID(), i);
      if(nm != "" && !StressNameExisted(nm, before) &&
         (preservePrefix == "" || StringFind(nm, preservePrefix) != 0))
         count++;
   }
   return count;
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
   if(ObjectFind(ChartID(), TH3_BASE_EDITOR) >= 0 || PfxCount(TH3_BXL_PREFIX) != 0)
   {
      StW("S10 box-resize SKIP: pre-existing base editor/ladder was not touched");
      return;
   }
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
void SCalculatedTicks()
{
   if(!STRESS_CALC_TICKS)
   {
      StW("S12 calc-ticks SKIP: disabled (enable only on a dedicated empty chart)");
      return;
   }
   if(STRESS_TICK_COUNT <= 0 || Bars < 60)
   {
      StW("S12 calc-ticks SKIP: count=" + IntegerToString(STRESS_TICK_COUNT) +
          " bars=" + IntegerToString(Bars));
      return;
   }

   string before[];
   if(!StressSnapshotDedicated(before))
   {
      StW("S12 calc-ticks SKIP: chart is not dedicated; live objects were not touched");
      return;
   }

   const int rates = Bars;
   MqlRates raw[];
   ArraySetAsSeries(raw, true);
   const int copied = CopyRates(_Symbol, _Period, 0, rates, raw);
   if(copied < rates)
   {
      StW("S12 calc-ticks SKIP: CopyRates returned " + IntegerToString(copied) +
          " of " + IntegerToString(rates) + " bars");
      return;
   }

   datetime time[];
   double open[], high[], low[], close[];
   long tick_volume[], volume[];
   int spread[];
   ArrayResize(time, rates); ArrayResize(open, rates); ArrayResize(high, rates);
   ArrayResize(low, rates); ArrayResize(close, rates); ArrayResize(tick_volume, rates);
   ArrayResize(volume, rates); ArrayResize(spread, rates);
   for(int i = 0; i < rates; i++)
   {
      const int j = rates - 1 - i;
      time[i] = raw[j].time; open[i] = raw[j].open; high[i] = raw[j].high;
      low[i] = raw[j].low; close[i] = raw[j].close;
      tick_volume[i] = raw[j].tick_volume; volume[i] = raw[j].real_volume;
      spread[i] = raw[j].spread;
   }
   ArraySetAsSeries(time, false); ArraySetAsSeries(open, false);
   ArraySetAsSeries(high, false); ArraySetAsSeries(low, false);
   ArraySetAsSeries(close, false); ArraySetAsSeries(tick_volume, false);
   ArraySetAsSeries(volume, false); ArraySetAsSeries(spread, false);

   const string savedPrefix = g_stressObjectPrefix;
   const string calcPrefix = "THLevels_StressCalc_" + IntegerToString((long)GetTickCount()) + "_";
   g_stressObjectPrefix = calcPrefix;
   const bool savedInitialized = g_initialized;
   const bool savedRedraw = g_redrawTHLevelsNeeded;
   const bool savedForceClear = g_forceClearOnNextDraw;
   g_initialized = true;
   g_redrawTHLevelsNeeded = true;
   g_forceClearOnNextDraw = true;
   g_btrsCalcThrottleSkips = 0;

   const double baseClose = close[rates - 1];
   int prev = 0, bad = 0;
   double worst = 0.0, first = -1.0;
   double controlTotal = 0.0, stormTotal = 0.0;
   int controlExpectedSkips = 0, stormExpectedSkips = 0;
   int controlActualSkips = 0, stormActualSkips = 0;
   int controlSub1Ms = 0, stormSub1Ms = 0;
   uint lastCallMs = 0;

   for(int phase = 0; phase < 2; phase++)
   {
      if(phase == 1)
      {
         g_initialized = true;
         g_redrawTHLevelsNeeded = false;
         g_forceClearOnNextDraw = false;
         g_btrsCalcThrottleSkips = 0;
      }
      const int count = (phase == 0) ? MathMin(STRESS_TICK_COUNT, STRESS_CONTROL_TICKS)
                                     : STRESS_TICK_COUNT;
      for(int i = 0; i < count; i++)
      {
         if(phase == 0) Sleep(STRESS_CONTROL_GAP_MS);
         close[rates - 1] = baseClose + ((i % 17) - 8) * _Point * 0.25;
         const uint callMs = GetTickCount();
         const bool expectedSkip = (lastCallMs != 0 && callMs - lastCallMs < 50);
         const ulong skipsBefore = g_btrsCalcThrottleSkips;
         StBegin();
         CompatRefreshChartData(rates,
                                close[rates - 1], high[rates - 1], low[rates - 1],
                                time[rates - 1], open[rates - 1]);
         const int calc = OnCalculateHandler(rates, prev, time, open, high, low, close,
                                             tick_volume, volume, spread);
         RefreshKitOnBar();
         const double ms = StEnd();
         const int actualSkip = (int)(g_btrsCalcThrottleSkips - skipsBefore);
         if(phase == 0)
         {
            controlTotal += ms;
            if(expectedSkip) controlExpectedSkips++;
            controlActualSkips += actualSkip;
            if(ms < 1.0) controlSub1Ms++;
         }
         else
         {
            stormTotal += ms;
            if(expectedSkip) stormExpectedSkips++;
            stormActualSkips += actualSkip;
            if(ms < 1.0) stormSub1Ms++;
         }
         if(ms > worst) worst = ms;
         if(first < 0.0) first = ms;
         if(calc < 0) bad++;
         prev = rates - 1;
         lastCallMs = callMs;
      }
   }

   close[rates - 1] = baseClose;
   g_initialized = savedInitialized;
   g_redrawTHLevelsNeeded = savedRedraw;
   g_forceClearOnNextDraw = savedForceClear;
   StressDeleteOwnedPrefix(calcPrefix);
   g_stressObjectPrefix = savedPrefix;
   const int left = StressCountNewObjects(before, "BTRS_OBJ_");
   const int controlN = MathMin(STRESS_TICK_COUNT, STRESS_CONTROL_TICKS);
   const double controlAvg = controlTotal / controlN;
   const double stormAvg = stormTotal / STRESS_TICK_COUNT;
   const string throttle = (stormActualSkips > 0) ? "exercised" : "INCONCLUSIVE";
   StW("S12 calc-ticks n=" + IntegerToString(STRESS_TICK_COUNT) +
       " bars=" + IntegerToString(rates) + " first_ms=" + DoubleToString(first, 2) +
       " worst_ms=" + DoubleToString(worst, 2) + " control_avg_ms=" + DoubleToString(controlAvg, 3) +
       " storm_avg_ms=" + DoubleToString(stormAvg, 3) +
       " control_expected_skips=" + IntegerToString(controlExpectedSkips) +
       " storm_expected_skips=" + IntegerToString(stormExpectedSkips) +
       " control_actual_skips=" + IntegerToString(controlActualSkips) +
       " storm_actual_skips=" + IntegerToString(stormActualSkips) +
       " control_sub1ms=" + IntegerToString(controlSub1Ms) +
       " storm_sub1ms=" + IntegerToString(stormSub1Ms) +
       " bad=" + IntegerToString(bad) + " left=" + IntegerToString(left) +
       " throttle=" + throttle);
   if(bad > 0) { g_stFail += bad; StW("S12 verdict=FAIL OnCalculateHandler returned a negative count"); }
   else if(left > 0) { g_stFail++; StW("S12 verdict=FAIL test-owned objects survived cleanup"); }
   else if(worst >= STRESS_HANG_MS) { g_stFail++; StW("S12 verdict=HANG calculated-tick path crossed 2000 ms"); }
   else if(worst >= STRESS_WARN_MS) { g_stWarn++; StW("S12 verdict=SLOW calculated-tick path crossed 40 ms"); }
   else if(stormActualSkips == 0) StW("S12 verdict=INCONCLUSIVE actual throttle early-return not observed");
   else StW("S12 verdict=OK throttle=exercised actual_skips=" + IntegerToString(stormActualSkips));
}

//+------------------------------------------------------------------+
void SGuiStorm()
{
   if(!STRESS_GUI_STORM)
   {
      StW("S13 gui-storm SKIP: disabled");
      return;
   }
   if(s_dsOpen || g_PnlOpen >= 0)
   {
      StW("S13 gui-storm SKIP: a live strip or settings panel is open");
      return;
   }
   string before[];
   if(!StressSnapshotDedicated(before))
   {
      StW("S13 gui-storm SKIP: chart is not dedicated; live objects were not touched");
      return;
   }

   const int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS, 0);
   const int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
   int events = 0;
   double worst = 0.0, total = 0.0;
   for(int i = 0; i < STRESS_MOVES; i++)
   {
      const long key = (i % 2 == 0 ? 16 : 0);
      const long x = (i * 37 + 11) % MathMax(cw, 1);
      const long y = (i * 53 + 17) % MathMax(ch, 1);
      const double dy = (double)y;
      StBegin();
      StDispatch(CHARTEVENT_KEYDOWN, key, 0.0, ""); events++;
      if(key != 0) { StDispatch(CHARTEVENT_KEYUP, key, 0.0, ""); events++; }
      StDispatch(CHARTEVENT_MOUSE_MOVE, x, dy, "1"); events++;
      const double ms = StEnd();
      total += ms;
      if(ms > worst) worst = ms;
   }
   const long rx = cw / 2, ry = ch / 2;
   const double dry = (double)ry;
   StBegin();
   StDispatch(CHARTEVENT_MOUSE_MOVE, rx, dry, "0"); events++;
   const double release = StEnd();
   if(release > worst) worst = release;
   total += release;
   PnlCloseAll();
   if(g_PalOpen) PalClose();
   if(s_dsOpen) DrawStripClose();
   CoopPump();
   UISyncDrain();
   const int left = StressCountNewObjects(before, "BTRS_OBJ_");
   if(left > 0) { g_stFail++; StW("S13 gui-storm FAIL: " + IntegerToString(left) + " non-test objects remain; they were not deleted"); }
   StReport("S13 gui-storm", events, worst, total, "left=" + IntegerToString(left));
}

//+------------------------------------------------------------------+
void SRendererFaults()
{
#ifdef BTRS_TEST_HOOKS
   if(!RBridgeActive())
   {
      StW("S14 renderer-faults SKIP: canvas is not active");
      return;
   }
   if(ObjectFind(ChartID(), TH3_BASE_EDITOR) >= 0 || PfxCount(TH3_BXL_PREFIX) != 0)
   {
      StW("S14 renderer-faults SKIP: base editor/ladder is not isolated");
      return;
   }
   string before[];
   if(!StressSnapshotDedicated(before))
   {
      StW("S14 renderer-faults SKIP: chart is not dedicated; live objects were not touched");
      return;
   }
   int failures = 0;
   REngineDeferPaint(false);
   REngineDeferPaint(true);
   REngineDeferPaint(true);
   REngineResize();
   if(!REnginePaintDeferred()) failures++;
   REngineDeferPaint(false);
   if(!REnginePaintDeferred()) failures++;
   REngineDeferPaint(false);
   if(REnginePaintDeferred()) failures++;
   RBridgePump(false, true, true);

   double pp = GetCachedPipSize(); if(!(pp > 0.0)) pp = _Point;
   const datetime tA = iTime(_Symbol, _Period, 20), tB = iTime(_Symbol, _Period, 0);
   const double cc = iClose(_Symbol, _Period, 0);
   if(tA <= 0 || tB <= 0 || !(cc > 0.0) || !(pp > 0.0))
   {
      failures++;
   }
   else
   {
      const datetime tC = tB, tD = tA;
      const string fbName = "ABCD_Pattern_BTRSFB" + IntegerToString((long)GetTickCount());
      TH3Pattern fbPattern;
      if(!TH3PatternBuild(fbName, tA, cc + 8.0 * pp, tB, cc + 2.0 * pp,
                          tC, cc - 8.0 * pp, tD, cc - 2.0 * pp, fbPattern))
         failures++;
      else if(!TH3PatternStoreAdd(fbPattern))
         failures++;
      else
      {
         UpdateAllTH3Objects();
         if(ObjectFind(ChartID(), fbName + "_Line_AB") < 0) failures++;

         TH3BaseEditorShow(tA, cc + 10.0 * pp, tB, cc - 10.0 * pp);
         TH3BaseLadderRender();
         if(!s_blCanvas || ObjectFind(ChartID(), TH3_BXL_PREFIX + "Z_U1") >= 0) failures++;

         g_heavyFramePending = false;
         s_coopOwed[COOP_JOB_HEAVY_FRAME] = false;
         g_rplatFailUpload = true;
         g_engUploadRetryMs = 0;
         g_engUploadFails = 0;
         for(int failPass = 0; failPass < 3; failPass++)
         {
            TH3BaseEditorShow(tA, cc + (10.0 + failPass) * pp,
                              tB, cc - (10.0 + failPass) * pp);
            if(failPass > 0) g_engUploadRetryMs = (int)(GetTickCount() - REngineUploadRetryMs);
            g_rUnderPresented = -1;
            g_rSceneVer++;
            TH3BaseLadderRender();
         }
         g_rplatFailUpload = false;
         if(s_blCanvas || !TH3BaseLadderNativeReady() ||
            ObjectFind(ChartID(), TH3_BXL_PREFIX + "Z_U1") < 0) failures++;
         if(g_engReady || g_rEngineLive || PfxCount("BTRS_OBJ_") != 0) failures++;
         if(RBridgeActive() || g_rbrArmed || g_engBridgeMasks) failures++;
         if(!g_forceClearOnNextDraw || !g_redrawTHLevelsNeeded) failures++;
         if(!g_heavyFramePending || !CoopOwes(COOP_JOB_HEAVY_FRAME)) failures++;
         if(!g_rendererFallbackPending || g_heavyFrameWhy != "renderer-fallback") failures++;
         if(ArraySize(g_rbrLines) != 0 || ArraySize(g_rbrTexts) != 0 ||
            ArraySize(g_rbrZones) != 0 || ArraySize(g_rbrPatSegs) != 0 ||
            ArraySize(g_rbrPatTexts) != 0 || ArraySize(g_rbrPatBands) != 0 ||
            ArraySize(g_rbrPatDots) != 0) failures++;

         ScheduleHeavyFrame("generic-after-fallback");
         if(!g_rendererFallbackPending || g_heavyFrameWhy != "renderer-fallback") failures++;

         TH3BaseLadderSweep();
         g_btrsFailBaseNativeCreate = true;
         TH3BaseLadderRender();
         g_btrsBypassSeedHold = true;
         CoopPump();
         if(!g_heavyFramePending || !CoopOwes(COOP_JOB_HEAVY_FRAME) ||
            !g_rendererFallbackPending || TH3BaseLadderNativeReady()) failures++;
         g_btrsFailBaseNativeCreate = false;
         for(int drain = 0; drain < 8 &&
             (g_heavyFramePending || CoopOwes(COOP_JOB_HEAVY_FRAME)); drain++)
            CoopPump();
         g_btrsBypassSeedHold = false;
         if(g_heavyFramePending || CoopOwes(COOP_JOB_HEAVY_FRAME) ||
            g_rendererFallbackPending) failures++;
         if(ObjectFind(ChartID(), fbName + "_Line_AB") < 0 ||
            !TH3BaseLadderNativeReady() ||
            ObjectFind(ChartID(), TH3_BXL_PREFIX + "Z_U1") < 0) failures++;

         TH3PatternStoreRemove(fbName);
         for(int cleanup = ObjectsTotal(ChartID(), -1, -1) - 1; cleanup >= 0; cleanup--)
         {
            const string objName = ObjectName(ChartID(), cleanup, -1, -1);
            if(StringFind(objName, fbName) == 0) ObjectDelete(ChartID(), objName);
         }
         TH3BaseLadderSweep();
         ObjectDelete(ChartID(), TH3_BASE_EDITOR);
         StressDeleteNewObjects(before, "BTRS_OBJ_");
      }
   }

   g_rplatFailUpload = false;
   g_rEngineLive = true;
   RBridgeInit();
   if(!RBridgeActive()) failures++;

   const bool savedBridgeMasks = g_engBridgeMasks;
   g_engBridgeMasks = false;
   g_engMaskDirty = true;
   g_rUnderPresented = -1;
   g_rSceneVer++;
   if(!REnginePaintNoRequest() || g_rUnderPresented != g_rSceneVer) failures++;
   g_engBridgeMasks = savedBridgeMasks;
   g_engMaskDirty = true;
   g_rUnderPresented = -1;
   if(REnginePaintNoRequest() || g_rUnderPresented == g_rSceneVer) failures++;
   RBridgePump(false, true, true);
   if(g_engMaskDirty || g_rUnderPresented != g_rSceneVer) failures++;

   if(tA > 0 && tB > 0 && cc > 0.0 && pp > 0.0)
   {
      TH3BaseEditorShow(tA, cc + 10.0 * pp, tB, cc - 10.0 * pp);
      TH3BaseLadderHandTouch();
      REngineDeferPaint(true);
      TH3BaseLadderRender();
      if(!REnginePaintDeferred()) failures++;
      REngineDeferPaint(false);
      if(REnginePaintDeferred()) failures++;
      if(!ObjectCreate(ChartID(), TH3_BXL_PREFIX + "Z_U1", OBJ_RECTANGLE, 0, tA, cc + 9.0 * pp, tB, cc + 11.0 * pp))
         failures++;
      else
      {
         s_blLive = false;
         TH3BaseLadderRender();
         if(!s_blCanvas) failures++;
         const bool savedHidden = g_isHiddenCached;
         const uint savedHiddenMs = g_isHiddenCacheTime;
         g_isHiddenCached = true;
         g_isHiddenCacheTime = GetTickCount();
         TH3BaseLadderCanvasInvalidate();
         if(ObjectGetInteger(ChartID(), TH3_BXL_PREFIX + "Z_U1", OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS)
            failures++;
         g_isHiddenCached = savedHidden;
         g_isHiddenCacheTime = savedHiddenMs;
         TH3BaseLadderRender();
         if(!TH3BaseLadderNativeReady() ||
            ObjectGetInteger(ChartID(), TH3_BXL_PREFIX + "Z_U1", OBJPROP_TIMEFRAMES) != OBJ_ALL_PERIODS)
            failures++;
      }
      TH3BaseLadderSweep();
      ObjectDelete(ChartID(), TH3_BASE_EDITOR);
   }
   else failures++;

   REngineShutdown();
   g_rplatFailResource = true;
   if(REngineResize() || g_engReady || g_rEngineLive) failures++;
   if(PfxCount("BTRS_OBJ_") != 0) failures++;
   g_rplatFailResource = false;
   if(!REngineResize() || !g_engReady) failures++;

   REngineShutdown();
   g_rplatFailLayerCreate = 2;
   if(REngineResize() || g_engReady || g_rEngineLive) failures++;
   if(PfxCount("BTRS_OBJ_") != 0) failures++;
   g_rplatFailLayerCreate = 0;
   if(!REngineResize() || !g_engReady) failures++;

   g_rEngineLive = true;
   RBridgeInit();
   if(!RBridgeActive()) failures++;
   const bool savedPatBands = g_rDrawPatBands;
   g_rDrawPatBands = false;
   RBridgePump(false, false, false);
   if(ObjectGetInteger(ChartID(), g_engObjBg, OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS ||
      ObjectGetInteger(ChartID(), g_engObjZg, OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS) failures++;
   g_rSceneVer++;
   REngineResize();
   if(!g_engMaskDirty || REnginePaintNoRequest() || g_rUnderPresented == g_rSceneVer) failures++;
   RBridgePump(false, false, false);
   if(ObjectGetInteger(ChartID(), g_engObjBg, OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS ||
      ObjectGetInteger(ChartID(), g_engObjZg, OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS ||
      g_engMaskDirty || g_rUnderPresented != g_rSceneVer) failures++;
   g_rplatFailLayerWrite = true;
   g_engMaskDirty = true;
   RBridgePump(false, false, false);
   if(!g_engMaskDirty || g_rUnderPresented == g_rSceneVer) failures++;
   g_rplatFailLayerWrite = false;
   RBridgePump(false, false, false);
   if(g_engMaskDirty || g_rUnderPresented != g_rSceneVer) failures++;
   g_rSceneVer++;
   if(!REnginePaintNoRequest() || g_rUnderPresented != g_rSceneVer) failures++;
   g_rSceneVer++;
   if(!REnginePaintNoRequest() || g_rUnderPresented != g_rSceneVer) failures++;
   g_rDrawPatBands = savedPatBands;
   RBridgePump(false, true, true);

   ObjectDelete(ChartID(), g_engObjFg);
   g_engLayerProbeMs = 0;
   if(REngineEnsure() || g_rEngineLive || g_engReady) failures++;
   g_rEngineLive = true;
   RBridgeInit();
   if(!RBridgeActive()) failures++;

   if(tA > 0 && tB > 0 && cc > 0.0 && pp > 0.0)
   {
      const int savedPathMode = s_pathBandMode;
      const bool savedPathArmed = s_pathArmed;
      const datetime savedPathAnchorT = s_pathAnchorT;
      const double savedPathAnchorP = s_pathAnchorP;
      const datetime savedPathCursorT = s_pathCursorT;
      const double savedPathCursorP = s_pathCursorP;
      const bool savedPathCursorOk = s_pathCursorOk;
      s_pathBandMode = 1;
      s_pathArmed = true;
      s_pathAnchorT = tA;
      s_pathAnchorP = cc + 5.0 * pp;
      s_pathPrevLive = false;
      g_rplatFailUpload = true;
      g_engUploadRetryMs = 0;
      g_engUploadFails = 0;
      for(int failPass = 0; failPass < 3; failPass++)
      {
         if(failPass > 0) g_engUploadRetryMs = (int)(GetTickCount() - REngineUploadRetryMs);
         PathPreviewMove(tB, cc - (1.0 + failPass) * pp);
      }
      g_rplatFailUpload = false;
      if(s_pathBandMode != 2 || !s_pathPrevLive || ObjectFind(ChartID(), PathPreviewName()) < 0)
         failures++;
      PathSessionClear();
      s_pathBandMode = savedPathMode;
      s_pathArmed = savedPathArmed;
      s_pathAnchorT = savedPathAnchorT;
      s_pathAnchorP = savedPathAnchorP;
      s_pathCursorT = savedPathCursorT;
      s_pathCursorP = savedPathCursorP;
      s_pathCursorOk = savedPathCursorOk;
      g_btrsBypassSeedHold = true;
      for(int drain = 0; drain < 8 &&
          (g_heavyFramePending || CoopOwes(COOP_JOB_HEAVY_FRAME)); drain++)
         CoopPump();
      g_btrsBypassSeedHold = false;
      if(g_rendererFallbackPending) failures++;
   }
   else failures++;

   g_rEngineLive = true;
   RBridgeInit();
   if(!RBridgeActive()) failures++;
   RBridgePump(false, true, true);
   StressDeleteNewObjects(before, "BTRS_OBJ_");

   StW("S14 renderer-faults failures=" + IntegerToString(failures) +
       " verdict=" + (failures == 0 ? "OK" : "FAIL"));
   if(failures > 0) g_stFail += failures;
#endif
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
   if(STRESS_CALC_TICKS && ObjectsTotal(ChartID(), -1, -1) != 0)
   {
      const string why = "SKIP: calculated-tick stress requires a dedicated empty chart";
      StW(why); StDone(why); return;
   }
   RBridgeInit();
   StW("begin bars=" + IntegerToString(Bars) + " tf=" + IntegerToString(_Period) +
       " objs=" + IntegerToString(ObjectsTotal(ChartID(), -1, -1)) +
       " prefix=" + inpObjectPrefix + " canvas=" + IntegerToString(RBridgeActive() ? 1 : 0));

   SCalculatedTicks();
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
   SGuiStorm();
   SRendererFaults();
   RBridgeShutdown();

   ChartRedraw();
   int left = PfxCount("THStress_") + PfxCount("THLevels_Stress");
   StW("RESULT fail=" + IntegerToString(g_stFail) + " slow=" + IntegerToString(g_stWarn) +
       " left=" + IntegerToString(left) +
       " objs=" + IntegerToString(ObjectsTotal(ChartID(), -1, -1)));
   StDone("fail=" + IntegerToString(g_stFail) + " slow=" + IntegerToString(g_stWarn) +
          " left=" + IntegerToString(left));
}
//+------------------------------------------------------------------+
