// ============================================================================
// OWNED MT5 module - forked from the MetaTrader 4 source on 2026-10-12.
//   MT4 source : Biotak/Biotak/BiotakKit.mqh
//
// MT4 remains the LOGIC reference and tools/parity/module-report.py flags
// any drift, but nothing regenerates this file: MT5-only changes live here
// directly, marked MT5-ONLY / P-MT5-* / P-PERF-*.
//
// MT5-only changes this file already carries:
//   * none
// ============================================================================
//+------------------------------------------------------------------+
//|                                              BiotakKit.mqh     |
//|  UI support module for the Biotak Trigger TH3 circular menu:     |
//|    · REFRESH_* flags + ApplyRefreshFlags dispatcher              |
//|    · shared UI state (g_UI / GetGVName / panel geometry)         |
//|    · palette color kinds + factory default colors                |
//|    · wiring to RuntimeSettings.mqh (persistence owner)          |
//|  (No Biotak drawing — the panels edit THIS indicator's own     |
//|   runtime globals, which the base logic consumes via macros.)    |
//+------------------------------------------------------------------+
#ifndef BIOTAK_KIT_MQH
#define BIOTAK_KIT_MQH

#property strict

//==============================================================================
// REFRESH FLAGS — OR-able; returned by the menu/panels, consumed by
// RefreshDisplay(). REFRESH_ALL = every indicator subsystem except HTF.
//==============================================================================
#define REFRESH_NONE    0
#define REFRESH_BUFFERS 1    // line style/width/visibility changed → redraw
#define REFRESH_RECALC  2    // periods/steps/factor changed → recompute levels
#define REFRESH_LABELS  4    // ATR/TH label layout changed
#define REFRESH_HTF     8    // HTF candles changed
#define REFRESH_TH3     16   // TH3 tool settings changed
#define REFRESH_ALL     23   // BUFFERS|RECALC|LABELS|TH3

//==============================================================================
// Small helpers
//==============================================================================
int ClampInt(const int v, const int lo, const int hi)
{
   if(v < lo) return lo;
   if(v > hi) return hi;
   return v;
}

//--- line style indices shown in the panel STYLE steppers. 0-4 map 1:1 to
//    MT4 native ENUM_LINE_STYLE values (names via StyleName in panels).
#define ILS_SOLID        0
#define ILS_DASH         1
#define ILS_DOT          2
#define ILS_DASH_DOT     3
#define ILS_DASH_DOT_DOT 4
#define ILS_COUNT        5

ENUM_LINE_STYLE NativeStyleFromIdx(const int idx)
{
   switch(ClampInt(idx, 0, ILS_COUNT - 1))
   {
      case ILS_DASH:         return STYLE_DASH;
      case ILS_DOT:          return STYLE_DOT;
      case ILS_DASH_DOT:     return STYLE_DASHDOT;
      case ILS_DASH_DOT_DOT: return STYLE_DASHDOTDOT;
   }
   return STYLE_SOLID;
}

//==============================================================================
// UI STATE — shared by the circular menu and the settings panels
//==============================================================================
struct UIState {
   string btnPrefix;
   string gvPrefix;
   bool   menuVisible;
   int    menuX;            // orb center (pixels, top-left origin)
   int    menuY;
   bool   showHTF;
   // P-UI-126: the hover chip's MODE — false = «با موس» (a hover tip, the shipped
   // default, the user's own pick), true = «همیشه فعال» (the orb's banner stays up at
   // its place). The PLACE itself is the chip's own state (BiotakMenu's s_TipHomeX/Y)
   // and rides the same UI-state block as this flag.
   bool   tipPin;
};
static UIState g_UI;

string GetGVName(string key) { return g_UI.gvPrefix + key; }

//--- settings-panel geometry (drag-to-move persistence; panel slots 0..16,
//     1 = the main Zones & Levels card; 12 = Base Box card; 14 = General Settings,
//     15 = Sessions, 16 = Session Editor).
//     PNL_COUNT lives here (Kit is included before Panels) so every loop
//     and slot array in both files stays in sync from one define.
#define PNL_COUNT 17
static int  g_PnlX[PNL_COUNT] = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
static int  g_PnlY[PNL_COUNT] = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};
static bool g_PnlManualPos[PNL_COUNT] = {false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false};
static bool g_PnlPinSpot = false;

//==============================================================================
// PALETTE COLOR KINDS — one kind per colorable setting of THIS indicator.
// Names/labels for the "Apply to" cycler live in BiotakPanels.mqh.
//==============================================================================
#define PAL_TRIGGER       0   // Trigger base color
#define PAL_TRIGGER_LABEL 1   // Trigger label color (clrNONE = AUTO); its TR channel is the LABEL OPACITY row (P-UI-131j)
#define PAL_SS            2   // SS level color
#define PAL_LS            3   // LS level color
#define PAL_TH3           4   // TH3 line color
#define PAL_TH3_PIP       5   // TH3 pip text color
#define PAL_HTF_BULL      6   // HTF bullish candle
#define PAL_HTF_BEAR      7   // HTF bearish candle
#define PAL_HTF_WICK      8   // HTF wick
#define PAL_HTF_BORDER    9   // HTF border
#define PAL_CUSTOM_PRICE 10   // Custom price line
#define PAL_FACTOR       11   // Factor level color
#define PAL_LINE         12   // Unified [08.4] line color (ALL pipeline lines)
#define PAL_BOX          13   // Base box border color (card 12)
#define PAL_BK_ENTRY       14   // Base box Entry line color (card 12)
#define PAL_BK_SL          15   // Base box Stop line color (card 12)
#define PAL_BK_TP          16   // Base box Target line color (card 12)
#define PAL_BOX_FILL       17   // Base box FILL color (TV-parity 2026-09-07 — bucket button)
#define PAL_BK_TEXT        18   // Base box user-TEXT color (TV-parity 2026-09-07 — T button)
#define PAL_COUNTDOWN      19   // Live bar-close countdown tag color (own layer)
// P-UI-70d — the TRex TRADE CARD's own five colours. They are palette kinds
// like any other, so a colour picked for them rides the same RECENT ring, the
// same persistence and the same "apply to" cycler; the count below is the ONE
// owner of how many targets exist (PalTgtLabel's names table must match it).
#define PAL_ATR_TR     20   // TRex card: the `TR` half of the wordmark
#define PAL_ATR_EX     21   // TRex card: the `ex` half
#define PAL_ATR_HUNTER 22   // TRex card: the Hunter SL / Eng.SL row
#define PAL_ATR_TRADE  23   // TRex card: the #SL/#TP row
#define PAL_ATR_SPREAD 24   // TRex card: the live-spread superscript
// P-UI-131h — the MID ZONE EDGE's TWO HALVES as surfaces of their own. They are palette
// kinds so the ONE picker, the RECENT ring, the persistence and the row↔kind map all
// serve them unchanged; clrNONE is AUTO (the derived lit/shaded tone), which is why they
// sit OUTSIDE the count below: the "apply to" cycler is for surfaces a bulk pick makes
// sense on, and a bulk pick here would only turn AUTO off everywhere.
#define PAL_ZONE_EDGE_TOP    26   // MID ZONE edge upper line (the LIT half)
#define PAL_ZONE_EDGE_BOTTOM 27   // MID ZONE edge lower line (the SHADED half)
//--- P-PAL-19 (2026-10-02) — THE STRIP'S OWN TWO TARGETS. The strip no longer has a
//--- colour board of its own: it opens THIS palette (the one every card already
//--- uses) on the drawing it serves, and these two kinds are how the popup says
//--- which. They are APPENDED, never inserted — a kind index is persisted in the
//--- panel's own state and in the recent/target rings, so renumbering one would
//--- repaint old targets with new meanings.
#define PAL_DRAW_BORDER   28  // the strip's drawing BORDER colour
#define PAL_DRAW_FILL     29  // …and its FILL
//--- P-PAL-19c: the RING now reaches the strip's two, so «cycle >>» walks
//--- Edge Top / Edge Bottom / Drawing Border / Drawing Fill at its end. The name
//--- table (PAL_TGT_NAMES_N 29) already maps that tail; the ring's stop was still
//--- 25, which made a page opened on a drawing unreachable BY cycling — the user
//--- asked for border and fill to be separate, and a target you cannot cycle to is
//--- not separate, it is missing.
#define PAL_BASE_TARGETS 29

//--- factory default colors (Reset actions)
color DefTriggerColor()      { return clrBlack; }
// P-UI-131j: AUTO — the factory look IS the derivation (follow the Lines colour),
// so a Reset returns to "never pinned" instead of pinning a colour nobody chose.
color DefTriggerLabelColor() { return clrNONE; }
color DefTH3Color()          { return clrDarkBlue; }
color DefTH3PipColor()       { return clrDarkBlue; }
color DefCustomPriceColor()  { return clrDodgerBlue; }
color DefFactorColor()       { return C'0,100,0'; }
color DefLineColor()         { return clrBlack; }
color DefBoxBorderColor()    { return clrDarkBlue; }   // P-BK-69: DARK BLUE — the shipped Base Box look; it is the mark's ink AND the ink of its two points
color DefBoxFillColor()      { return BIO_CLR_BRAND; }  // amber fill (invisible until FILL TR < 100) — P-UI-117: the brand token, not a copy of it
color DefBKTextColor()       { return C'255,255,255'; } // white user text inside the box
color DefBKEntryColor()      { return C'30,144,255'; }    // dodger blue Entry ray
color DefBKStopColor()       { return C'220,50,50'; }     // red Stop ray
color DefBKTargetColor()     { return C'46,139,87'; }     // sea green Target ray

//==============================================================================
// LIVE-GESTURE REDRAW BUDGET (P-UI-33)
// A slider / mixer drag changes the value ~33×/s. Applying EVERY tick ran the
// full heavy pass (RedrawAllObjects on the whole chart) 33×/s — the drag became
// a slideshow that only settled on release. The cheap half of a drag (knob +
// value chip) still moves every tick in PnlHandleMouseMove; the HEAVY pass is
// coalesced here to one per UI_DRAG_HEAVY_MS and flushed exactly once when the
// gesture ends, so the last value can never be left unrendered.
// Armed by the four knob/mixer gesture sites (PnlHandleMouseMove x3 — palette
// mixer, slider knob, slider track — and PnlHandleDrag for a native knob drag)
// and ended by EACH release path plus ChartPointerFinalizeOnUps, the ONE net
// every button-up passes through: a forgotten release cannot strand a gesture.
// Same shape as the domain's BaseKnotDragPaint budget (one heavy pass per window).
//==============================================================================
#define UI_DRAG_HEAVY_MS 120
static bool s_UIDragLive   = false;
static int  s_UIDragPend   = REFRESH_NONE;   // flags owed to the chart
static uint s_UIDragHeavy  = 0;              // last heavy pass (0 = none yet)

//==============================================================================
// P-PERF-117 (2026-10-17) — THE MID-ZONES SWITCH PAINTS IN ITS OWN EVENT.
//
// «خاموش و روشن کردن زون ها کند هستش» — the ring's ZONES & LEVELS light and
// the Zones card's MID ZONES row flipped the state and then asked the RENDER
// for the pixels (`g_redrawTHLevelsNeeded + REFRESH_BUFFERS`): the dispatcher
// below re-asserted the whole ladder (RedrawAllObjects) for a family whose
// pixels are a MASK — the same defect P-PERF-32b fixed for the trigger light,
// and the reason the trigger now feels instant while this one did not.
//
// It lives in the kit, not next to SetTriggerLevelsVisible, because it RETURNS
// REFRESH_* — the flags are defined here and its callers (the ring, the card
// rows) are included after this module.
//
// IN CANVAS MODE the family is ONE layer mask over the recs
// (R-RENDER-ENGINE): hiding/showing moves no price, and the recs keep the last
// build's picture. The store goes STALE exactly while no render could see the
// family (the OFF branch of RenderZones skips the staging), so the ON press
// owes a build in that one case — ScheduleHeavyFrame, which the entry's
// same-event pump runs (P-PERF-40), the same arm SetTriggerLevelsVisible keeps
// for `bands=0`.
//
// THE OBJECT PATH IS UNTOUCHED: the family has no show walk of its own
// (HideAllZoneFamilyObjects is the OFF half only), so the render re-asserts —
// which is what the switch always did, and what its return value still asks
// for. One owner decides both, so the ring and the card cannot drift.
int SetMidZonesVisible(const bool on)
{
   g_showMidZones = on;   // P-UI-93: one writer for the restored state
   RuntimeSettingsSaveOverridesThrottled();   // ZO outlives the session
#ifdef BIOTAK_RENDER_ENGINE
   if(RBridgeActive())
   {
      // MT5-ONLY (R-RENDER-ENGINE): ONE layer mask, then the family's own
      // frame. The press NEVER runs RenderZones, so the presented zone bitmap
      // must not be trusted after it: a resize (or any layer recreation) empties
      // the resource and the OFF render that would raise `stale` may never run.
      // `stale` used to gate the ON frame, which is why zones appeared only
      // after a timeframe change rebuilt them. MT4's press always re-asserted
      // the family (REFRESH_BUFFERS); the canvas equivalent is one owed frame
      // per discrete press, never a stream.
      const bool wasStale = RBridgeZonesStale();
      RBridgeZoneFamilyMask(on);
      RBridgeZonesMarkStale();
      if(on)
      {
         // MT4's REFRESH_BUFFERS: the frame re-asserts the family even when
         // frameSig already carries the new switch (a staged frame can seal
         // the signature without ever rendering the zone family).
         g_redrawTHLevelsNeeded = true;
         g_renderAllNeeded      = true;
         // P-PERF-117 was WRONG to trust the scheduler here. MEASURED 2026-11-20 on
         // XAUUSDb M5: the family OFF at 13:55:50, ON at 14:05:02 (en=1, 289 zones,
         // stale_before=1) - and between those two presses NO `[P-ZN] RenderZones`
         // line and NO coop `heavy-frame` job ran at all, so the chart stayed bare
         // for as long as the user watched («این روشن میکنم اصلا بالا نمیاد»). The
         // earlier ON (13:54:54) did paint, but 28 s late. A scheduled frame is a
         // maybe; MT4's press is a synchronous render, and that is what this is.
         // Cost: ONE forced frame per discrete ON press (the same frame the object
         // path's REFRESH_BUFFERS already pays) instead of a schedule that delivered
         // zero frames in 12 s.
         if(g_initialized) RedrawAllObjects(true);
      }
      _LOG_GATE_W Print("[P-UI-224] MID ZONES press on=", (on?1:0),
            " stale_before=", (wasStale?1:0), " zoneShow=", (g_rbrZoneShow?1:0),
            " stage=", g_buildStage, " init=", (g_initialized?1:0));
      RepaintForDiscreteAction();      // P-PERF-24: the press paints NOW
      return REFRESH_NONE;
   }
#endif
   g_redrawTHLevelsNeeded = true;   // the object path's render re-assert
   return REFRESH_BUFFERS;
}

//==============================================================================
// REFRESH DISPATCHER — applies REFRESH_* flags returned by the menu/panels
//==============================================================================
void ApplyRefreshFlags(const int flags)
{
   if(flags == REFRESH_NONE) return;

   // `flags` is CONST (the signature is the contract), so the mask the domain
   // actually applies lives in `apply`: while a gesture is live the budget may
   // widen the tick's own flags to everything owed since the previous pass.
   int apply = flags;

   if(s_UIDragLive)
   {
      s_UIDragPend |= apply;
      uint tNow = GetTickCount();
      // First call after Begin passes through; then one coalesced pass per
      // budget window. Everything between is a bare repaint (the drag's own
      // knob/chip already moved) — never a full domain redraw.
      if(s_UIDragHeavy != 0 && tNow - s_UIDragHeavy < UI_DRAG_HEAVY_MS)
      {
         // P-PERF-06: throttled follow (raw here = ~33 full repaints/s).
         ThrottledChartRedraw();
         return;
      }
      s_UIDragHeavy = tNow;
      apply = s_UIDragPend;      // the owed mask, delivered once
      s_UIDragPend = REFRESH_NONE;
      if(apply == REFRESH_NONE) return;
   }

   if((apply & REFRESH_HTF) != 0)
   {
      static uint s_LastHtfRefresh = 0;
      uint now = GetTickCount();
      if(now - s_LastHtfRefresh >= 50)
      {
         s_LastHtfRefresh = now;
         RefreshHTFCandles();
      }
   }
   if((apply & (REFRESH_ALL | REFRESH_BUFFERS | REFRESH_RECALC | REFRESH_LABELS | REFRESH_TH3)) != 0)
   {
      if((apply & (REFRESH_LABELS | REFRESH_ALL)) != 0) g_labelsRelayoutNeeded = true;
      // TH3TOOL-ON (2026-09-19): restored from TH3TOOL-OFF.
      if((apply & (REFRESH_TH3 | REFRESH_ALL)) != 0)
      {
         UpdateAllTH3Objects();
      }
      // P-PERF-30: this dispatcher is only ever reached from a USER action
      // (click, key, gesture end) - never from the tick or a drag loop - so the
      // edit must paint even when the geometry signature cannot see the input
      // that changed (structure switches, line look, mid-zone border, trigger
      // transparency, the midpoint line ... none of which frameSig enumerates).
      g_renderAllNeeded = true;
      g_redrawTHLevelsNeeded = true;
      RedrawAllObjects(true);
   }
   RuntimeSettingsSaveOverridesThrottled();
   // P-PERF-06: RedrawAllObjects above already ends in ThrottledChartRedraw —
   // a second RAW repaint here doubled every heavy pass (and every discrete
   // panel press). One repaint is the whole feedback.
   // P-PERF-24: ... but that one repaint was the THROTTLED one, so a press that
   // landed inside the 100 ms window was never painted, and the tick frame that
   // follows cannot repaint it either (nothing is pending by then). This
   // dispatcher is only ever reached from a USER action (click, key, gesture
   // end), never from the tick or a drag loop, so the paint is forced here.
   //
   // P-PERF-40: the frame this dispatcher owes is NOT drained here — the event
   // entry points (OnChartEvent in both .mq4 files) pump right after they clear
   // `g_inChartEvent`, so ONE owner covers every event path, including ones added
   // later. Same reasoning as P-PERF-34's flag itself. See the P-PERF-40 note
   // there for the measured `waited=46..266ms` this removes.
   RepaintForDiscreteAction();
}

//--- alias used by the panels' internal calls
void RefreshDisplay(const int flags)
{
   ApplyRefreshFlags(flags);
}

//--- budget gesture boundaries (below the dispatcher: End() settles through it)
// Gesture armed (slider knob/track, palette mixer, native knob drag). The next
// refresh still passes straight through, so the FIRST touch feels instant.
void UIDragBudgetBegin()
{
   if(s_UIDragLive) return;                  // nested claims: one budget
   s_UIDragLive  = true;
   s_UIDragPend  = REFRESH_NONE;
   s_UIDragHeavy = 0;
}

// Gesture over (release / Esc / Done / lost button-up) → settle the tail ONCE.
// Idempotent: every release path may call it.
void UIDragBudgetEnd()
{
   if(!s_UIDragLive) return;
   s_UIDragLive  = false;
   s_UIDragHeavy = 0;
   int owed = s_UIDragPend;
   s_UIDragPend = REFRESH_NONE;
   if(owed != REFRESH_NONE) ApplyRefreshFlags(owed);   // the final value lands
}

//==============================================================================
// INIT / SAVE / PER-TICK
//==============================================================================
// P-UI-165: the pre-165 chart-free fraction — a READ-ONLY migration source. It is
// never written and never deleted: every other pair still reads it until its own
// first attach migrates it (a pair that never attached again keeps working).
string PnlFracKeyShared(const int item) { return "BIOMENU_PNL_" + IntegerToString(item) + "_F"; }
void InitializeUISupport()
{
#ifndef BUILD_LITE
   bool th3LabelsBefore = g_showTH3Labels;
   bool th3BaseLabelBefore = g_showTH3BaseLabel;
#endif
   RuntimeSettingsLoadOverrides();
#ifndef BUILD_LITE
   if(th3LabelsBefore != g_showTH3Labels || th3BaseLabelBefore != g_showTH3BaseLabel)
      UpdateAllTH3Objects();
#endif
   // P-UI-229: reconcile custom-price armed state with the lock just loaded (CPL).
   CustomPriceLineOwnArm(g_cpLineArmed);
   SyncTHFlagsFromMode();   // OV-loaded flags must match the restored g_thLabelsMode
   RestoreDiscreteToggles();   // P-UI-142: chart key, else the OV_-seeded mirror (restart-durable; the early dialog-fallback block stays for Lite)
   LoadPalRecent();

   // P-UI-140p/q/165: panel drag positions.
   // Read priority: (1) pair-scoped fraction BIOMENU_{SYM}_PNL_{i}_F [canonical]
   //                (2) chart-free fraction BIOMENU_PNL_{i}_F        [140q legacy, migrate]
   //                (3) symbol-prefixed fraction PNLPF{i}           [140p legacy, migrate]
   //                (4) symbol-prefixed pixel    PNLP{i}            [pre-140p legacy, migrate]
   // A fraction is re-derived against the LIVE window so the panel comes back to the
   // same relative place after a restart, resize, monitor change or symbol switch.
   int kcw = 0, kch = 0; HomeChartSize(kcw, kch);
   for(int i = 0; i < PNL_COUNT; i++)
   {
      string cfk = PnlFracKey(i);                              // canonical, pair-scoped
      string sfk = PnlFracKeyShared(i);                        // P-UI-165 legacy, read-only
      string ofk = GetGVName("PNLPF" + IntegerToString(i));   // old symbol-prefixed frac
      string opk = GetGVName("PNLP"  + IntegerToString(i));   // old symbol-prefixed pixel
      if(GlobalVariableCheck(cfk))
      {
         // canonical: unpack integer-scaled fractions, re-derive pixels
         double fx = 0, fy = 0;
         PnlFracUnpack(GlobalVariableGet(cfk), fx, fy);
         g_PnlX[i] = (int)MathRound(fx * kcw);
         g_PnlY[i] = (int)MathRound(fy * kch);
         g_PnlManualPos[i] = true;
      }
      else if(GlobalVariableCheck(sfk))
      {
         // P-UI-165: the pre-165 chart-free fraction — adopt the place and snapshot it
         // into the pair's own key. The shared key is NEVER written or deleted: every
         // other pair still reads it until it migrates (its own first attach).
         double fx = 0, fy = 0;
         PnlFracUnpack(GlobalVariableGet(sfk), fx, fy);
         g_PnlX[i] = (int)MathRound(fx * kcw);
         g_PnlY[i] = (int)MathRound(fy * kch);
         g_PnlManualPos[i] = true;
         GlobalVariableSet(cfk, PnlFracPack(fx, fy));
      }
      else if(GlobalVariableCheck(ofk))
      {
         // 140p symbol-prefixed fraction (old float encoding): migrate to canonical
         double packed = GlobalVariableGet(ofk);
         double fx = HomeFracClamp(packed / 10000.0);
         double fy = HomeFracClamp(MathMod(packed, 10000.0));
         g_PnlX[i] = (int)MathRound(fx * kcw);
         g_PnlY[i] = (int)MathRound(fy * kch);
         g_PnlManualPos[i] = true;
         GlobalVariableSet(cfk, PnlFracPack(fx, fy));   // re-encode correctly
         GlobalVariableDel(ofk);
      }
      else if(GlobalVariableCheck(opk))
      {
         // pre-140p pixel key: migrate once to canonical fraction, delete old
         double packed = GlobalVariableGet(opk);
         int px = (int)(packed / 10000.0);
         int py = (int)MathMod(packed, 10000.0);
         if(px < 0) px = 0; if(px > kcw) px = kcw;
         if(py < 0) py = 0; if(py > kch) py = kch;
         g_PnlX[i] = px; g_PnlY[i] = py;
         g_PnlManualPos[i] = true;
         double fx = HomeFracClamp(HomeFracOf(px, kcw));
         double fy = HomeFracClamp(HomeFracOf(py, kch));
         GlobalVariableSet(cfk, PnlFracPack(fx, fy));
         GlobalVariableDel(opk);
      }
   }
}

void SaveUISupport()
{
   RuntimeSettingsSaveOverrides();
   SavePalRecent();
}

//--- per-tick UI refresh: live update of the forming HTF candle (cheap)
//     + throttled menu sync so hotkey toggles (T/L/A/S keys) and any state
//     change made outside the menu are reflected in the icons/badges.
// PERF: the icon sync lives in BiotakMenu.mqh (needs RING_COUNT) and is
// change-guarded there — re-pushing OBJPROP_BMPFILE forces MT4 to re-decode
// each bitmap, so it must only run when a feature actually flipped.
void RefreshUIPerTick()
{
#ifdef __MQL5__
   uint _pk0 = CompatUsNow();
   static uint _pkMaxWarm=0,_pkMaxHtf=0,_pkMaxTip=0,_pkMaxHeal=0,_pkMaxMenu=0,_pkMaxTrade=0,_pkMaxTot=0;
#define PK_STEP(slot) { uint _pkN = CompatUsNow(); uint _pkD = _pkN - _pkL; _pkL = _pkN; if(_pkD > slot) slot = _pkD; }
   uint _pkL = _pk0;
#else
#define PK_STEP(slot)
#endif
   // P-PERF-03: drain one ATR-warmup timeframe per pass (attach / TF-switch
   // used to compute all eight inside OnInit and stall the terminal).
   WarmupATRStep();
   PK_STEP(_pkMaxWarm)
   UpdateHTFFormingCandle();
   HTFEnsureDrawn();   // self-healing full HTF draw after TF switch / missing data (O(1) steady state)
   PK_STEP(_pkMaxHtf)
   CircTipTick();   // armed hover tooltip (dwell-gated, ungated cheap checks)
   CircHealRingStep();   // P-UI-163: one seat's existence probe per tick (2 ObjectFind, 0 writes while whole)
   PK_STEP(_pkMaxTip)
   PK_STEP(_pkMaxHeal)

   static uint s_LastMenuSync = 0;
   uint now = GetTickCount();
   if(now - s_LastMenuSync >= 500)
   {
      s_LastMenuSync = now;
      UpdateMenuSyncIfChanged();
      // P-BK-29/47: the note's BREAK STORY is measured in MOVEMENT STEPS (TH points,
      // P-BK-92, was ATR) - the type itself is the node's LENGTH and needs no size -
      // and TH lives in THCalculations (below this file), so the pump pushes it in
      // and the domain never reads it (layer law). Change-guarded inside: one cached
      // TH read and one compare per round, and only a value that MOVED re-arms the re-read.
       BaseKnotStepPush(THAbilityPriceNorm(inpTHVolNorm, Period(), 0));
      // P-BK-46: the knot's trade is measured in EngSL of ITS OWN TF, and EngSL is
      // trade-plan math (TradePlanFormulas, above this file too) — the same pump
      // hands it in: it asks the tool which TFs its boxes call their own, computes
      // one EngSL per TF, and pushes the pairs back. Change-guarded inside, so a
      // warm chart pays cache hits and compares and rebuilds nothing.
      BaseKnotEngPump();
      BaseKnotSyncBadges();   // pixel badges re-glued after scroll/zoom (cheap, runs only with boxes)
      BaseKnotNoteWitness();   // P-BK-115a: the note keeper's own pulse — silent on a still chart
      BaseKnotPipWitness();    // P-BK-116: the line-end column's numbers — silent when they did not move
      BaseKnotHintTick();     // result-hint auto-hide pump
   }
   PK_STEP(_pkMaxMenu)
   TradePlanLiveTick();   // right-side trade block: 2s-throttled, change-guarded (P-LBL-03)
   PK_STEP(_pkMaxTrade)
#ifdef __MQL5__
   uint _pkTot = CompatUsNow() - _pk0;
   if(_pkTot > _pkMaxTot) _pkMaxTot = _pkTot;
   static uint _pkGate = 0; uint _pkNow = GetTickCount();
   if(_pkTot >= 4000 && (_pkGate == 0 || _pkNow - _pkGate >= 1000))
   {
      _pkGate = _pkNow;
      if(g_hotProbeOn) Print("[PKP] tot=", (int)(_pkTot/1000), "ms warm=", (int)(_pkMaxWarm/1000),
            " htf=", (int)(_pkMaxHtf/1000), " tip=", (int)(_pkMaxTip/1000),
            " heal=", (int)(_pkMaxHeal/1000), " menu=", (int)(_pkMaxMenu/1000),
            " trade=", (int)(_pkMaxTrade/1000), " maxtot=", (int)(_pkMaxTot/1000));
      _pkMaxWarm=0;_pkMaxHtf=0;_pkMaxTip=0;_pkMaxHeal=0;_pkMaxMenu=0;_pkMaxTrade=0;_pkMaxTot=0;
   }
   #undef PK_STEP
#endif
}

#endif // BIOTAK_KIT_MQH
