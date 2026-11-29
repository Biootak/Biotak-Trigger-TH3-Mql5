//+------------------------------------------------------------------+
//| TH3Tool_BandLadder.mqh - P-TH3-BAND-11 (2026-11-23)              |
//|                                                                  |
//| THE B BOX'S LADDER. WRITTEN AGAIN FROM AN EMPTY FILE, FOR SPEED.  |
//|                                                                  |
//| WHAT IS DRAWN (the law is the level family's own, unchanged since |
//| P-TH3-BAND-04..09 - see the MT4 twin, which is the reference):    |
//|                                                                  |
//|   P = the box's height            S = 2 * P  (the step)           |
//|   a rung at centre +/- k*S, k = -9..-1 and 1..9 (both sides)      |
//|   |k| odd  -> a Step: its own hue and a band of height P          |
//|   |k| even -> the mid rung: grey, dotted, and NO band             |
//|   a rung's caption = `Step+n (distance) ========band` in pips      |
//|   the box itself carries `P=.. S=..` at its right edge for 2 s    |
//|                                                                  |
//| The two colour rows still win: the moment inpTH3Color or          |
//| inpTH3ZoneColor leaves its shipped seat, every rung wears the     |
//| row's ink and every rung is banded (the single-ink look).         |
//|                                                                  |
//| WHAT CHANGED, AND WHY - THE ONLY QUESTION IS TERMINAL WORK.       |
//|                                                                  |
//| On MT5 every `ObjectGet*` is a SYNCHRONOUS round trip through the |
//| chart thread (~0.7 ms on a loaded chart, and it drains the queue  |
//| the last pass filled). `ObjectMove`/`ObjectSet*`/`ObjectDelete`   |
//| are enqueues - microseconds. MT4 has neither distinction, which   |
//| is why the MT4 twin can read the band on every move and still     |
//| feel instant. So the whole design here is "how few calls".        |
//|                                                                  |
//|   * TWELVE OBJECTS, NOT FIFTY-NINE. Ten plain filled rectangles   |
//|     (one per Step - the band the eye reads; the old shape was a   |
//|     zone: a fill plus three bevel segments per band), ONE         |
//|     eighteen-level FIBO that carries every rung (per-level ink,   |
//|     style and caption), and the box's own caption.                |
//|                                                                  |
//|   * TWO MOVES FOR ALL EIGHTEEN RUNGS. The one FIBO spans           |
//|     centre +/- 9.5*S and its level VALUES are the constant ratios |
//|     (k + 9.5) / 19, so a move or a resize never rewrites them:    |
//|     the anchors carry every rung.                                 |
//|                                                                  |
//|   * ZERO READS ON THE GESTURE PATH. The caller that already read  |
//|     the box's four anchors hands them over                     |
//|     (`TH3BaseLadderSeedAnchors`); the render never asks twice. A   |
//|     still chart asks nothing at all: the memo below (anchors +    |
//|     span + ink) returns before touching an object.                |
//|                                                                  |
//|   * NO SECOND CHANNEL, NO COALESCER, NO LEAD. The terminal's own  |
//|     OBJECT_DRAG is the gesture's cadence on MT5 (measured at      |
//|     ~64/s, P-PERF-201), so this module renders when it is told    |
//|     and drops nothing: a pass whose inputs did not change writes  |
//|     NOTHING, which is cheaper than any gate that could throw away |
//|     the last step of a gesture (a dropped last step is exactly    |
//|     «وقتی موس رو برمی‌دارم جابه‌جا می‌شه»). The MOUSE_MOVE probe   |
//|     in TH3Tool.mqh stays as a 4 Hz NET for the commits the        |
//|     terminal never announces - it is not a second writer.         |
//|                                                                  |
//|   * NO FILE, NO PRINT, NO WITNESS. The hunt instruments of this   |
//|     morning cost more than the handlers they measured             |
//|     (P-PERF-213): a drag wrote a flushed line per event. Nothing  |
//|     in this file writes anything but chart objects.               |
//|                                                                  |
//| The frame law is P-PERF-210's: a gesture ASKS for its frame        |
//| (`DragFrameAskNoPaint`) because a blocking `ChartRedraw` inside a  |
//| chart event measured 47..125 ms on this terminal; the release      |
//| edge pays the guaranteed one (`DragFrameSettle`). A commit (a      |
//| typed row, a shown editor, an attach) paints normally.            |
//+------------------------------------------------------------------+
#ifndef TH3_TOOL_BANDLADDER_MQH
#define TH3_TOOL_BANDLADDER_MQH

// Under TH3_BASE_ on purpose: the deinit sweep already owns that prefix.
#define TH3_BXL_PREFIX     "TH3_BASE_Ladder_"
#define TH3_BXL_RUNG       "TH3_BASE_Ladder_Rung"
#define TH3_BXL_CAP        "TH3_BASE_Ladder_Cap"
#define TH3_BXL_SIDE       9                    // rungs each side: 18 rungs, 10 Steps (P-TH3-BAND-06)
#define TH3_BXL_LEVELS     (2 * TH3_BXL_SIDE)
#define TH3_BXL_PASS_MS    15                   // "a pass just ran" - the double-render guard
#define TH3_BXL_HAND_MS    400                  // a hand is on the box (see TH3BaseLadderHandLive)
#define TH3_BXL_SEED_MS    50                   // how long a handed-over anchor pair stays valid

//--- the picture this module last put on the chart -----------------------
static bool      s_blLive = false;              // the memo below describes objects that exist
static datetime  s_blT1 = 0, s_blT2 = 0;        // the box's anchors that pass drew
static double    s_blP1 = 0.0, s_blP2 = 0.0;
static datetime  s_blTL = 0, s_blTR = 0;        // the span it drew
static string    s_blInk = "";                  // the ink/rows half of the memo
static bool      s_blBand[2 * TH3_BXL_SIDE + 1];   // per k + SIDE: the band exists
#ifdef BTRS_TEST_HOOKS
bool g_btrsFailBaseNativeCreate = false;
#endif

//--- the captions are functions of the HEIGHT alone ----------------------
static bool      s_blTextsOk = false;
static bool      s_blTextsClear = false;
static double    s_blTxStep = 0.0, s_blTxBox = 0.0, s_blTxPip = 0.0;

//--- the box's own `P=.. S=..` caption --------------------------------
static string    s_blCapTxt = "";

//--- the anchors a caller already read (one shot, never older than 50 ms)
static bool      s_blSeedOk = false;
static uint      s_blSeedMs = 0;
static datetime  s_blSeedT1 = 0, s_blSeedT2 = 0;
static double    s_blSeedP1 = 0.0, s_blSeedP2 = 0.0;

//--- the gesture's own clock -------------------------------------------
static uint      s_blHandMs = 0;
static uint      s_blPassMs = 0;

// TH3Tool.mqh defines this below the include; the frame owner asks it.
bool TH3LadderGestureLive();

//=====================================================================
// P-TH3-BAND-15 (2026-11-24) — THE WHOLE LADDER IS PAINTED ON OUR CANVAS.
//
// The user's order: «ببر همه رو روی موتور کانواس خودمون صفر تا صد».
// The engine is armed again (RBridgeDisarmed=false), and LevelPipeline already
// sends its 289 zones there. The ladder was the last family still making chart
// objects (10 rectangles + one 18-level FIBO + a caption). It now stages all of
// them onto the engine's bitmap layers instead: the bands through
// RBridgePatternBand/Seg (the P-PERF-208 shape, proven on this chart), and the
// rungs through RBridgePatternSeg as horizontal full-width segments.
//
// The bridge is included AFTER this module, so its entry points are declared
// here - the same forward-declaration pattern the old canvas ladder used.
//=====================================================================
#ifdef BIOTAK_RENDER_ENGINE
#define TH3_BXL_CANVAS_BASE "TH3_BASE_Ladder"
bool RBridgeActive();
void RBridgePatternBegin(const string base);
void RBridgePatternBand(const string name,const long t0,const long t1,
                        const double p0,const double p1,const color clr,
                        const bool rayRight,const bool visible);
void RBridgePatternSeg(const string name,const long t1,const double p1,
                       const long t2,const double p2,const color clr,
                       const int style,const int width,const bool rayRight,
                       const bool visible);
void RBridgePatternText(const string name,const long t,const double price,
                        const string text,const color clr,const int fontSize,
                        const int anchor,const uint fontFlags,
                        const string fontName,const bool visible=true);
void RBridgePatternCommit(const string base);
void RBridgePatternDropBase(const string base);
static bool s_blCanvas = false;   // the canvas owns this family's picture right now
static bool s_blObjectsMasked = false;
#endif

//+------------------------------------------------------------------+
//| The palette law (P-TH3-BAND-05): the old TH3 Tools' Step hues.    |
//| Degrade to the colour rows, never to nothing.                     |
//+------------------------------------------------------------------+
bool TH3BaseLadderPalette()
{
   return (inpTH3Color == clrDarkBlue && inpTH3ZoneColor == clrNONE);
}

bool TH3BaseLadderIsStep(const int k)
{
   const int n = (k < 0 ? -k : k);
   return ((n % 2) == 1);
}

color TH3BaseLadderStepHue(const int k)
{
   const int n = (k < 0 ? -k : k);
   switch(((n - 1) / 2) % 4)
   {
      case 0:  return clrDodgerBlue;   // Step 1
      case 1:  return clrOrangeRed;    // Step 3
      case 2:  return clrLimeGreen;    // Step 5
      default: return clrBrown;        // Step 7 (9 repeats 1, P-TH3-BAND-06)
   }
}

//--- level index 0..17 -> rung k (-9..-1 then 1..9): level 0 IS the box, so
//--- the FIBO carries only the rungs (the box wears its own band).
int TH3BaseLadderRungK(const int i)
{
   return (i < TH3_BXL_SIDE) ? (i - TH3_BXL_SIDE) : (i - TH3_BXL_SIDE + 1);
}

// The one FIBO spans centre +/- (SIDE + 0.5) * S, i.e. 19 steps, and a FIBO
// level v sits at p1 + (p0 - p1) * v, so the rung k lands on
//   v = (k + 9.5) / 19.
double TH3BaseLadderLevelValue(const int k)
{
   return ((double)k + (double)TH3_BXL_SIDE + 0.5) / (double)(2 * TH3_BXL_SIDE + 1);
}

// The ink half of the memo: every input this file READS. No terminal call -
// these are the indicator's own rows. A row that moves one of them must re-ink
// even when the geometry did not move.
string TH3BaseLadderInkKey()
{
   return StringFormat("%d|%d|%d|%d|%d|%d|%d|%d|%d",
                       (int)inpTH3Color, (int)inpTH3ZoneColor,
                       inpTH3ZoneTransparency, (int)inpTH3ZoneStyle,
                       inpTH3ZoneBorderStyle, inpTH3ZoneBorderWidth,
                       (int)TH3LabelsVisible(), (int)g_showTH3BaseLabel,
                       (int)inpABCDExtendCD);
}

//+------------------------------------------------------------------+
//| The sweep: one family, one call. At OFF, at the band's delete,    |
//| and by the render when the box itself is gone.                    |
//+------------------------------------------------------------------+
#ifdef BIOTAK_RENDER_ENGINE
// The object family an older build left on the chart is MASKED, never deleted
// (the product's show/hide law). Now that the whole ladder lives on the canvas,
// every name under the ladder prefix is masked on takeover and restored on the
// hand-back. Rare events - one walk when the painter changes, never per frame.
void TH3BaseLadderObjectsMask(const bool visible)
{
   const long tf = (long)(visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
   for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
   {
      const string nm = ObjectName(0, i, -1, -1);
      if(StringFind(nm, TH3_BXL_PREFIX) == 0)
         ObjectSetInteger(0, nm, OBJPROP_TIMEFRAMES, tf);
   }
   s_blObjectsMasked = !visible;
}

void TH3BaseLadderCanvasInvalidate()
{
   if(s_blCanvas && !IsIndicatorHidden()) TH3BaseLadderObjectsMask(true);
   s_blCanvas=false;
   s_blLive=false;
   s_blInk="";
   s_blPassMs=0;
}

bool TH3BaseLadderNativeReady()
{
   if(s_blCanvas || !s_blLive || ObjectFind(0, TH3_BXL_RUNG) < 0) return false;
   if(g_showTH3BaseLabel && ObjectFind(0, TH3_BXL_CAP) < 0) return false;
   for(int i = 0; i <= 2 * TH3_BXL_SIDE; i++)
      if(s_blBand[i] && ObjectFind(0, TH3_BXL_PREFIX + "Z_" +
         (i - TH3_BXL_SIDE < 0 ? "D" : "U") +
         IntegerToString(i - TH3_BXL_SIDE < 0 ? TH3_BXL_SIDE - i : i - TH3_BXL_SIDE)) < 0)
         return false;
   return true;
}

// One band painted the way CreateZone would have painted it: the same
// GetZoneRenderColor blend and BioZoneEdgeTones bevel, so the canvas cannot
// show a different tint than the object path it replaces.
void TH3BaseLadderCanvasBand(const string nm, const color ink,
                             const double zTop, const double zBot,
                             const datetime tL, const datetime tR,
                             const bool fillWanted, const bool edgeWanted)
{
   const color bandC = GetZoneRenderColor(ink, inpTH3ZoneTransparency);
   int bStyle = (int)inpTH3ZoneBorderStyle;
   if(bStyle < (int)STYLE_SOLID || bStyle > (int)STYLE_DASHDOTDOT) bStyle = (int)STYLE_SOLID;
   int bWidth = (int)inpTH3ZoneBorderWidth;
   if(bWidth < 1 || bWidth > 5) bWidth = 1;
   if(fillWanted)
      RBridgePatternBand(nm, (long)tL, (long)tR, zTop, zBot, bandC, true, true);
   if(edgeWanted)
   {
      const color under = fillWanted ? bandC : GetCachedChartBgColor();
      color lt = bandC, sd = bandC, lit = bandC, shd = bandC;
      BioZoneEdgeTones(bandC, under, lt, sd); lit = lt;
      BioZoneEdgeTones(bandC, under, lt, sd); shd = sd;
      RBridgePatternSeg(nm + "_B_Top",    (long)tL, zTop, (long)tR, zTop, lit, bStyle, bWidth, true,  true);
      RBridgePatternSeg(nm + "_B_Bottom", (long)tL, zBot, (long)tR, zBot, shd, bStyle, bWidth, true,  true);
      RBridgePatternSeg(nm + "_B_Left",   (long)tL, zBot, (long)tL, zTop, lit, bStyle, bWidth, false, true);
   }
}
#endif

void TH3BaseLadderSweep()
{
   ObjectsDeleteAll(0, TH3_BXL_PREFIX);
#ifdef BIOTAK_RENDER_ENGINE
   RBridgePatternDropBase(TH3_BXL_CANVAS_BASE);   // the canvas twin of this sweep
   s_blCanvas = false;
   s_blObjectsMasked = false;
#endif
   for(int i = 0; i <= 2 * TH3_BXL_SIDE; i++) s_blBand[i] = false;
   s_blLive     = false;
   s_blT1 = 0; s_blT2 = 0; s_blP1 = 0.0; s_blP2 = 0.0;
   s_blTL = 0; s_blTR = 0;
   s_blInk      = "";
   s_blTextsOk  = false;
   s_blTextsClear = false;
   s_blCapTxt   = "";
   s_blSeedOk   = false;
   s_blPassMs   = 0;
}

//+------------------------------------------------------------------+
//| The gesture's clock.                                              |
//|                                                                  |
//| On MT5 a native object drag does not keep reporting the button,   |
//| but the box's anchors DO move while it runs, so "a hand is on the |
//| box" is a 400 ms window that every observed movement re-stamps.   |
//| It closes by itself, which is exactly what a drag released        |
//| somewhere we never heard must look like.                          |
//+------------------------------------------------------------------+
void TH3BaseLadderHandTouch() { s_blHandMs = GetTickCount(); }

bool TH3BaseLadderHandLive()
{
   if(s_blHandMs == 0) return false;
   const uint now = GetTickCount();
   if(now < s_blHandMs) return true;                  // wrap-safe
   return ((now - s_blHandMs) <= TH3_BXL_HAND_MS);
}

//+------------------------------------------------------------------+
//| The anchors a caller ALREADY read.                                |
//|                                                                  |
//| One shot: the render clears the flag, and a seed older than 50 ms |
//| is ignored, so a stale pair can never outlive the pass that       |
//| earned it. A zero anywhere means "no box" - the render sweeps.    |
//+------------------------------------------------------------------+
void TH3BaseLadderSeedAnchors(const datetime t1, const datetime t2,
                              const double p1, const double p2)
{
   s_blSeedOk = (t1 > 0 && t2 > 0 && p1 > 0.0 && p2 > 0.0);
   s_blSeedT1 = t1; s_blSeedT2 = t2;
   s_blSeedP1 = p1; s_blSeedP2 = p2;
   s_blSeedMs = GetTickCount();
}

//+------------------------------------------------------------------+
//| Did the hand move the box since the ladder was last drawn?        |
//|                                                                  |
//| This is the NET (the caller runs it at 4 Hz), not the gesture's   |
//| cadence - the terminal's own OBJECT_DRAG is that. It reads the    |
//| four anchors ONCE, hands them to the render below (so the render  |
//| pays no round trips of its own) and answers whether the box       |
//| moved.                                                            |
//+------------------------------------------------------------------+
bool TH3BaseLadderGeometryMoved()
{
   const datetime t1 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 0);
   const datetime t2 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 1);
   const double   p1 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 0);
   const double   p2 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 1);
   TH3BaseLadderSeedAnchors(t1, t2, p1, p2);
   if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0) return false;
   const bool moved = (t1 != s_blT1 || t2 != s_blT2 || p1 != s_blP1 || p2 != s_blP2);
   if(moved) TH3BaseLadderHandTouch();
   return moved;
}

//+------------------------------------------------------------------+
//| Did a pass run inside the current display frame?                  |
//|                                                                  |
//| The drag body draws the ladder and then calls UpdateAllTH3Objects |
//| (which asks this too); without it that second ask bought five     |
//| more synchronous reads for a memo that already describes the live |
//| box. One compare when a pass is recent, so nothing is lost: the   |
//| ask it suppresses is the same picture.                            |
//+------------------------------------------------------------------+
bool TH3BaseLadderJustRendered()
{
   if(s_blPassMs == 0) return false;
   const uint now = GetTickCount();
   if(now < s_blPassMs) return true;                  // wrap-safe
   return ((now - s_blPassMs) <= TH3_BXL_PASS_MS);
}

//+------------------------------------------------------------------+
//| THE RENDER.                                                       |
//|                                                                  |
//| In: the box's two anchors (handed over by the caller, or read     |
//| once when nobody did) and the input rows.                        |
//| Out: ten rectangles, one eighteen-level FIBO, one text.          |
//|                                                                  |
//| A pass whose anchors, span and ink are the memo's returns after   |
//| two compares - that is a still chart, and it costs no terminal     |
//| call at all.                                                     |
//+------------------------------------------------------------------+
void TH3BaseLadderRender()
{
   // The F mute owns the chart (P-UI-160b): its walk masks this family, and a
   // render underneath it would re-create what the mute swept.
   if(IsIndicatorHidden()) return;

   //--- 1. THE INPUT: one shot from the caller, or one read of our own ----
   const uint nowMs = GetTickCount();
   const bool seeded = (s_blSeedOk && s_blSeedMs != 0 &&
                        (nowMs < s_blSeedMs || (nowMs - s_blSeedMs) <= TH3_BXL_SEED_MS));
   datetime t1, t2;
   double   p1, p2;
   if(seeded)
   {
      t1 = s_blSeedT1; t2 = s_blSeedT2;
      p1 = s_blSeedP1; p2 = s_blSeedP2;
   }
   else
   {
      if(ObjectFind(0, TH3_BASE_EDITOR) < 0)
      {
         if(s_blLive) TH3BaseLadderSweep();
         s_blSeedOk = false;
         return;
      }
      t1 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 0);
      t2 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 1);
      p1 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 0);
      p2 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 1);
   }
   s_blSeedOk = false;                    // one shot: never outlive the pass that earned it

   if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0)
   {
      if(s_blLive) TH3BaseLadderSweep();
      return;
   }

   //--- 2. THE LAW: P is the box, S is the box doubled (P-TH3-BAND-03) ----
   const double top    = MathMax(p1, p2);
   const double bot    = MathMin(p1, p2);
   const double box    = top - bot;
   const double centre = 0.5 * (top + bot);      // level 0 = the box's own centre
   if(!(box > 0.0) || !MathIsValidNumber(box) || !MathIsValidNumber(centre))
   {
      if(s_blLive) TH3BaseLadderSweep();
      return;
   }

   double pip = GetCachedPipSize();
   if(!(pip > 0.0)) pip = Point;
   if(!(pip > 0.0)) return;

   const double   step = 2.0 * box;
   const datetime tL   = (t1 < t2 ? t1 : t2);
   const datetime tBR  = (t1 > t2 ? t1 : t2);    // the box's own right edge
   const datetime tR   = tL + (datetime)(100 * PeriodSeconds());
   if(tR <= tL) return;

   //--- 3. THE MEMO: geometry first (no strings), then the ink -----------
   const string ink        = TH3BaseLadderInkKey();
   const bool   inkChanged = (ink != s_blInk);
   if(s_blLive && !inkChanged &&
      t1 == s_blT1 && t2 == s_blT2 && p1 == s_blP1 && p2 == s_blP2 &&
      tL == s_blTL && tR == s_blTR)
   {
      s_blPassMs = GetTickCount();
      return;                              // the picture on the chart IS this input
   }

   const int   digits   = GetCachedDigits();
   const color lineInk  = TH3InkForChart(inpTH3Color);
   const bool  bandFill = (inpTH3ZoneStyle != TH3_ZONE_BOX_EMPTY);
   const bool  pal      = TH3BaseLadderPalette();
   const color rowInk   = TH3InkForChart((inpTH3ZoneColor == clrNONE) ? inpTH3Color : inpTH3ZoneColor);
   // P-TH3-BAND-11b (2026-11-23): THE FIBO'S TREND LINE IS PAINTED IN THE CHART'S
   // OWN BACKGROUND, NOT IN `clrNONE`. BAND-11a tried `clrNONE` and the red
   // diagonal stayed on the chart: MT5 does not read `clrNONE` as "draw nothing"
   // for OBJ_FIBO's anchor line - it falls back to the object's default ink, and
   // the user's screenshot (23 Nov 11:29) still carries the red line from
   // centre+9.5S down to centre-9.5S. The background colour is the one value
   // that is invisible by construction, and it follows a theme change because
   // GetCachedChartBgColor is the same owner the zone fills already blend with.
   const color bgInk    = GetCachedChartBgColor();
   const bool  reInk    = (inkChanged || !s_blLive);

   int bStyle = (int)inpTH3ZoneBorderStyle;
   if(bStyle < (int)STYLE_SOLID || bStyle > (int)STYLE_DASHDOTDOT) bStyle = (int)STYLE_SOLID;
   int bWidth = inpTH3ZoneBorderWidth;
   if(bWidth < 1 || bWidth > 5) bWidth = 1;

#ifdef BIOTAK_RENDER_ENGINE
   //=================================================================
   // P-TH3-BAND-15: THE CANVAS PATH. The whole ladder - bands, their edge
   // segments, the eighteen rungs and the caption - is staged onto our bitmap
   // layers. NOT ONE chart object is created on this path: the terminal has no
   // family to re-project on a drag, which is the entire point of the move.
   // The object path below stays byte-for-byte as the A/B fallback.
   //=================================================================
   if(RBridgeActive())
   {
      if(!s_blCanvas) { TH3BaseLadderObjectsMask(false); s_blCanvas = true; }
      const bool gestureFrame = (TH3LadderGestureLive() || TH3BaseLadderHandLive());
      const bool paintHeld = REnginePaintDeferred();
      const bool ownGestureDeferral = (gestureFrame && !paintHeld);
      if(ownGestureDeferral) REngineDeferPaint(true);
      RBridgePatternBegin(TH3_BXL_CANVAS_BASE);   // clear seen for this pass
      const bool bandEdge = (inpTH3ZoneStyle != TH3_ZONE_BOX_FILLED);
      for(int k = -TH3_BXL_SIDE; k <= TH3_BXL_SIDE; k++)
      {
         if(k == 0) continue;
         const bool isStep = TH3BaseLadderIsStep(k);
         const bool wanted = (!pal || isStep);
         const double lvl  = centre + (double)k * step;
         const double zTop = NormalizeDouble(lvl + 0.5 * box, digits);
         const double zBot = NormalizeDouble(lvl - 0.5 * box, digits);
         if(lvl <= 0.0 || zBot <= 0.0) continue;
         const color rungInk = pal ? TH3InkForChart(isStep ? TH3BaseLadderStepHue(k) : clrGray)
                                   : lineInk;
         const int   rStyle  = (pal && !isStep) ? (int)STYLE_DOT : (int)STYLE_SOLID;
         if(wanted && (bandFill || bandEdge))
         {
            const string bnm = TH3_BXL_PREFIX + "Z_" + (k < 0 ? "D" : "U") +
                               IntegerToString(k < 0 ? -k : k);
            TH3BaseLadderCanvasBand(bnm, pal ? rungInk : rowInk,
                                    zTop, zBot, tL, tR, bandFill, bandEdge);
         }
         // The rung: a full-width horizontal segment. One canvas rec instead
         // of one FIBO object, with the same ink and style it would have worn.
         const string rnm = TH3_BXL_PREFIX + "L_" + (k < 0 ? "D" : "U") +
                            IntegerToString(k < 0 ? -k : k);
         RBridgePatternSeg(rnm, (long)tL, lvl, (long)tR, lvl,
                           rungInk, rStyle, 1, inpABCDExtendCD, true);
         // The caption rides the rung on the canvas text layer.
         if(TH3LabelsVisible())
         {
            const string txt = StringFormat("Step%s%d (%.1f) ========%.1f",
                                 (k > 0 ? "+" : "-"), (k < 0 ? -k : k),
                                 MathAbs((double)k) * step / pip, box / pip);
            RBridgePatternText(rnm + "_T", 0, lvl, txt, rungInk, 8,
                               (int)(TA_RIGHT|TA_BOTTOM), 0, "Arial", true);
         }
      }
      // The box's P=/S= caption stays above its own right edge.
      if(g_showTH3BaseLabel)
         RBridgePatternText(TH3_BXL_CAP, (long)tBR, top,
                            StringFormat("P=%.1fp  S=%.1fp", box / pip, step / pip),
                            lineInk, 8, (int)(TA_LEFT|TA_BOTTOM), 0, "Arial", true);
      RBridgePatternCommit(TH3_BXL_CANVAS_BASE);   // one diff-commit of the latest scene
      if(ownGestureDeferral) REngineDeferPaint(false);
      if(RBridgeActive() && s_blCanvas)
      {
         // The memo this pass earned, then the gesture's frame.
         s_blT1 = t1; s_blT2 = t2; s_blP1 = p1; s_blP2 = p2;
         s_blTL = tL; s_blTR = tR;
         s_blInk = ink; s_blLive = true; s_blPassMs = GetTickCount();
         if(!paintHeld)
         {
            if(gestureFrame) DragFrameRedrawBudgeted();
            else               ThrottledChartRedraw();
         }
         return;
      }
   }
   else if(s_blCanvas) { TH3BaseLadderObjectsMask(true); s_blCanvas = false; }
   if(s_blObjectsMasked) TH3BaseLadderObjectsMask(true);
#endif

   //=================================================================
   // THE BANDS - one filled rectangle per Step.
   //
   // The band the eye reads IS a rectangle. It wears the same fill
   // colour, border style and width the zone shape took from the same
   // rows, so the picture is the zone's - for a quarter of the calls.
   //=================================================================
   bool nativeOk = true;
   for(int k = -TH3_BXL_SIDE; k <= TH3_BXL_SIDE; k++)
   {
      if(k == 0) continue;                   // level 0 IS the box: it wears the box's own band
      const int    idx  = k + TH3_BXL_SIDE;
      const string nm   = TH3_BXL_PREFIX + "Z_" + (k < 0 ? "D" : "U") +
                          IntegerToString(k < 0 ? -k : k);

      // The palette's even rungs carry no band (their fill is swept).
      const bool wanted = (!pal || TH3BaseLadderIsStep(k));
      const double lvl  = centre + (double)k * step;
      const double zTop = NormalizeDouble(lvl + 0.5 * box, digits);
      const double zBot = NormalizeDouble(lvl - 0.5 * box, digits);

      if(!wanted || lvl <= 0.0 || zBot <= 0.0)
      {
         if(s_blBand[idx])
         {
            if(!ObjectDelete(0, nm)) nativeOk=false;
            s_blBand[idx] = false;
         }
         continue;
      }

      const color bandClr = GetZoneRenderColor(pal ? TH3InkForChart(TH3BaseLadderStepHue(k))
                                                   : rowInk,
                                               inpTH3ZoneTransparency);
      bool born = false;
      if(!s_blBand[idx])
      {
#ifdef BTRS_TEST_HOOKS
         born = (g_btrsFailBaseNativeCreate ? false : ObjectCreate(0, nm, OBJ_RECTANGLE, 0, tL, zTop, tR, zBot));
#else
         born = ObjectCreate(0, nm, OBJ_RECTANGLE, 0, tL, zTop, tR, zBot);
#endif
         if(born)
         {
            ObjectSetInteger(0, nm, OBJPROP_BACK,       true);
            ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, nm, OBJPROP_ZORDER,     Z_CHART_ZONE);
            ObjectSetInteger(0, nm, OBJPROP_RAY_RIGHT,  true);
            ObjectSetInteger(0, nm, OBJPROP_COLOR,      bandClr);
            ObjectSetInteger(0, nm, OBJPROP_FILL,       bandFill);
            ObjectSetInteger(0, nm, OBJPROP_STYLE,      bStyle);
            ObjectSetInteger(0, nm, OBJPROP_WIDTH,      bWidth);
         }
         // A name that already exists (a restored chart) is ours to move,
         // never a reason to paint nothing (Touch rule 4).
         s_blBand[idx] = born || (ObjectFind(0, nm) >= 0);
         if(s_blBand[idx] && !born)
         {
            const bool movedA = ObjectMove(0, nm, 0, tL, zTop);
            const bool movedB = ObjectMove(0, nm, 1, tR, zBot);
            if(!movedA || !movedB) { nativeOk=false; s_blBand[idx]=false; }
         }
      }
      else
      {
         // Two moves: the write IS the existence test on this chart.
         const bool movedA = ObjectMove(0, nm, 0, tL, zTop);
         const bool movedB = ObjectMove(0, nm, 1, tR, zBot);
         if(!movedA || !movedB) { nativeOk=false; s_blBand[idx]=false; }
      }
      if(!s_blBand[idx]) nativeOk=false;
      if(s_blBand[idx] && !born && reInk)
      {
         ObjectSetInteger(0, nm, OBJPROP_COLOR, bandClr);
         ObjectSetInteger(0, nm, OBJPROP_FILL,  bandFill);
         ObjectSetInteger(0, nm, OBJPROP_STYLE, bStyle);
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, bWidth);
      }
   }

   //=================================================================
   // THE RUNGS - ONE eighteen-level FIBO.
   //
   // Its anchors span centre +/- 9.5*S and its level VALUES are the
   // constant ratios (k + 9.5) / 19, so every rung lands on
   // centre + k*S. A move or a resize is two `ObjectMove`s; nothing
   // rewrites the eighteen level values, ever.
   //=================================================================
   const double pA = centre + ((double)TH3_BXL_SIDE + 0.5) * step;
   const double pB = centre - ((double)TH3_BXL_SIDE + 0.5) * step;
   if(pA > 0.0 && pB > 0.0)
   {
      bool born = false;
      bool rungOk = false;
      if(ObjectFind(0, TH3_BXL_RUNG) < 0)
      {
#ifdef BTRS_TEST_HOOKS
         born = (g_btrsFailBaseNativeCreate ? false : ObjectCreate(0, TH3_BXL_RUNG, OBJ_FIBO, 0, tL, pA, tR, pB));
#else
         born = ObjectCreate(0, TH3_BXL_RUNG, OBJ_FIBO, 0, tL, pA, tR, pB);
#endif
         if(born)
         {
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_WIDTH,      1);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_RAY_RIGHT,  inpABCDExtendCD);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELS,     TH3_BXL_LEVELS);
            // P-TH3-BAND-11a (2026-11-23): THE BASE LINE IS NOT PART OF THIS
            // SURFACE. An OBJ_FIBO draws the trend line between its two anchors
            // in OBJPROP_COLOR (default red) and its rungs in OBJPROP_LEVELCOLOR,
            // so ONE fibo spanning centre+9.5S down to centre-9.5S drew the red
            // diagonal the user saw across the chart («این خط قرمز چرا گذاشتی»).
            // The rungs are the object; the base line is the shipping cost of
            // carrying eighteen of them in one object, so its colour is NONE
            // (levels keep their own), and the row is re-asserted on every re-ink
            // because a restored chart may carry an older build's red.
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_COLOR,      bgInk);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_STYLE,      STYLE_SOLID);
            for(int i = 0; i < TH3_BXL_LEVELS; i++)
            {
               const int    k      = TH3BaseLadderRungK(i);
               const bool   isStep = TH3BaseLadderIsStep(k);
               const color  rungInk = pal ? TH3InkForChart(isStep ? TH3BaseLadderStepHue(k) : clrGray)
                                          : lineInk;
               const int    rStyle  = (pal && !isStep) ? (int)STYLE_DOT : (int)STYLE_SOLID;
               ObjectSetDouble(0,  TH3_BXL_RUNG, OBJPROP_LEVELVALUE, i, TH3BaseLadderLevelValue(k));
               ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELCOLOR, i, rungInk);
               ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELSTYLE, i, rStyle);
               ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELWIDTH, i, 1);
            }
            s_blTextsOk = false;             // a born object wears no captions yet
         }
      }
      const bool movedA = ObjectMove(0, TH3_BXL_RUNG, 0, tL, pA);
      const bool movedB = ObjectMove(0, TH3_BXL_RUNG, 1, tR, pB);
      rungOk = (born || ObjectFind(0, TH3_BXL_RUNG) >= 0) && movedA && movedB;
      if(!rungOk) nativeOk=false;

      // A pass whose INK rows did not move skips the eighteen ink writes: the
      // object already wears them, so the pixels cannot differ. A rung born by
      // THIS pass is the exception - it wears nothing yet. `inpABCDExtendCD` is
      // an ink row too, so a pass that re-inks puts the ray back with the rest:
      // a row that stops answering after the first pass is worse than no row.
      if(born || reInk)
      {
         ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_RAY_RIGHT, inpABCDExtendCD);
         ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_COLOR,     bgInk);   // P-TH3-BAND-11b: no base line
         for(int i = 0; i < TH3_BXL_LEVELS; i++)
         {
            const int   k      = TH3BaseLadderRungK(i);
            const bool  isStep = TH3BaseLadderIsStep(k);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELCOLOR, i,
                             pal ? TH3InkForChart(isStep ? TH3BaseLadderStepHue(k) : clrGray)
                                 : lineInk);
            ObjectSetInteger(0, TH3_BXL_RUNG, OBJPROP_LEVELSTYLE, i,
                             (pal && !isStep) ? (int)STYLE_DOT : (int)STYLE_SOLID);
         }
      }

      // The captions are a function of the HEIGHT (and the pip) alone, so a
      // move never rebuilds one and a resize pays eighteen writes once.
      if(rungOk && !TH3LabelsVisible())
      {
         if(s_blTextsOk || born || !s_blTextsClear)
         {
            bool clearOk = true;
            for(int i = 0; i < TH3_BXL_LEVELS; i++)
               if(ObjectGetString(0, TH3_BXL_RUNG, OBJPROP_LEVELTEXT, i) != "")
                  if(!ObjectSetString(0, TH3_BXL_RUNG, OBJPROP_LEVELTEXT, i, "")) clearOk=false;
            s_blTextsOk = false;
            s_blTextsClear = clearOk;
            if(!clearOk) nativeOk=false;
         }
      }
      else if(rungOk && (!s_blTextsOk || born || step != s_blTxStep || box != s_blTxBox || pip != s_blTxPip))
      {
         bool textsOk = true;
         for(int i = 0; i < TH3_BXL_LEVELS; i++)
         {
            const int k = TH3BaseLadderRungK(i);
            if(!ObjectSetString(0, TH3_BXL_RUNG, OBJPROP_LEVELTEXT, i,
                                StringFormat("Step%s%d (%.1f) ========%.1f",
                                             (k > 0 ? "+" : "-"), (k < 0 ? -k : k),
                                             MathAbs((double)k) * step / pip, box / pip))) textsOk=false;
         }
         s_blTxStep = step; s_blTxBox = box; s_blTxPip = pip;
         s_blTextsOk = textsOk;
         s_blTextsClear = false;
         if(!textsOk) nativeOk=false;
      }
   }

   // THE BOX'S OWN CAPTION — `P=.. S=..` above the box's right edge.
   //=================================================================
   bool capOk = !g_showTH3BaseLabel;
   if(!g_showTH3BaseLabel)
   {
      if(ObjectFind(0, TH3_BXL_CAP) >= 0 && !ObjectDelete(0, TH3_BXL_CAP)) capOk=false;
      s_blCapTxt   = "";
   }
   else
   {
      bool labBorn = false;
      bool labHere = (ObjectMove(0, TH3_BXL_CAP, 0, tBR, top) == true);
      if(!labHere)
      {
#ifdef BTRS_TEST_HOOKS
         labHere  = (g_btrsFailBaseNativeCreate ? false : ObjectCreate(0, TH3_BXL_CAP, OBJ_TEXT, 0, tBR, top));
#else
         labHere  = ObjectCreate(0, TH3_BXL_CAP, OBJ_TEXT, 0, tBR, top);
#endif
         labBorn  = labHere;
         if(labHere)
         {
            ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_COLOR,      lineInk);
            ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_FONTSIZE,   8);
            ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_ANCHOR,     ANCHOR_LEFT_LOWER);
         }
      }
      else if(reInk)
         ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_COLOR, lineInk);

      capOk = labHere;
      if(labHere)
      {
         if((int)ObjectGetInteger(0, TH3_BXL_CAP, OBJPROP_ANCHOR) != (int)ANCHOR_LEFT_LOWER)
            if(!ObjectSetInteger(0, TH3_BXL_CAP, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER)) capOk=false;
         const string capTxt = StringFormat("P=%.1fp  S=%.1fp", box / pip, step / pip);
         if(labBorn || capTxt != s_blCapTxt)
            if(!ObjectSetString(0, TH3_BXL_CAP, OBJPROP_TEXT, capTxt)) capOk=false;
         if(capOk) s_blCapTxt = capTxt;
      }
   }
   if(!capOk) nativeOk=false;

   //=================================================================
   // The memo this pass earned, and its frame.
   //=================================================================
   s_blLive = nativeOk;
   s_blPassMs = nativeOk ? GetTickCount() : 0;
   if(nativeOk)
   {
      s_blT1 = t1; s_blT2 = t2; s_blP1 = p1; s_blP2 = p2;
      s_blTL = tL; s_blTR = tR;
      s_blInk = ink;
   }

   // P-TH3-BAND-11c (2026-11-23) — THE GESTURE'S FRAME IS PAINTED, NOT PARKED.
   //
   // P-PERF-210 replaced the gesture's paint with `DragFrameAskNoPaint`, on the
   // bet that "MT5 repaints a chart whose objects changed without being asked".
   // The bet is FALSE for objects we move ourselves, and the live ledger says so
   // in one line per event (TH3_FOCUS_XAUUSDb_1, 11:28 build, one drag):
   //
   //   [BDEV] id=10 gap=31 ind=15 ... frame=0 asked=0     (x11 in ~1.1 s)
   //   [BDR]  win=1078ms steps=1 skip=10 paints=0 budget=20ms
   //
   // `asked=0` is CompatFrameEnd reporting that the event asked for no frame at
   // all, so nothing was painted during the gesture; `paints=0` says the budgeted
   // owner never ran either. The only painter left was `DragFrameDeferredTick` on
   // the 250 ms timer — i.e. the bands were painted FOUR TIMES A SECOND while the
   // terminal painted its own dragged rectangle at the mouse rate. That is the
   // reported shape exactly: «زون ها خیلی کند رسم جابجا میشه و خط ها سریع».
   //
   // So the gesture paints in its own event again, through the budget that already
   // exists for this purpose: `DragFrameRedrawBudgeted` paints at most once per
   // twice the machine's measured frame cost (16..120 ms, DragFrameBudgetMs) and
   // REMEMBERS a refused frame (`s_dfrPending`), so the release edge still pays
   // the last position through `DragFrameSettle`. That is the same anti-backlog
   // law P-PERF-197/202 built — it was simply bypassed by the no-paint bet.
   if(TH3LadderGestureLive() || TH3BaseLadderHandLive()) DragFrameRedrawBudgeted();
   else                                                  ThrottledChartRedraw();
}

#endif // TH3_TOOL_BANDLADDER_MQH
