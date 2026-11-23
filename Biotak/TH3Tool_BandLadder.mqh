// TH3Tool_BandLadder.mqh — P-TH3-BAND-04 (2026-11-19): THE B BOX IS A LADDER ON
// ITS OWN — no ABCD pattern required.
//
// The report: «باکس نیازی به رسم پترن نداشته باشه دیگه» + «رابط گام در همونجا هم
// بیاد که دقیقا مثل همون سطوح رسم بشه». The ABCD ladder is a consequence of a
// PLACED pattern (TH3Renderer_B projects every rung from D), and
// UpdateAllTH3Objects returns on `patCount <= 0` — so a chart carrying only a B
// box drew NOTHING. This module is the box's own family: it renders from the
// editor band's two anchors alone, so the box is a complete surface.
//
// THE LAW — one ratio, the level family's own (docs/contract.md:1039, P-ZB-23):
//   P = the box's height                  (the band, exactly what the box draws)
//   S = 2 * P                             (the step: the box doubled — P-TH3-BAND-03)
//   levels at centre +/- k*S, both sides   (a box has no direction)
//   |k| odd -> a Step: its own hue + a band of height P, |k| in 1/3/5/7/9 (P-TH3-BAND-05/06)
//   |k| even -> the mid rung: grey, dotted, no band (its band is swept)
//   the rung's caption = Step+n, its distance and the band, in pips
//   the box's own caption = P=.. S=..      (the two numbers the ladder is built from)
//
// The ABCD ladder is NOT replaced — both families coexist (the user's answer).
// This one answers the BOX's writers only: the B commit, the two live drags, the
// typed row, the band's delete, plus ONE probe at the top of UpdateAllTH3Objects
// so a settings row that repaints TH3 re-renders this too.
//
// COST: a still frame costs ZERO writes. The memo keys on (centre, height, span,
// ink) and returns before touching an object; the band's own style/colour rows
// are part of the key, so a row change re-inks instead of being skipped.
//
// P-TH3-BAND-07 (2026-11-20) — THE LADDER FOLLOWS THE HAND, NOT THE RELEASE.
// The report: «این step ها … همون لحظه که باکس ریسایز میکنم اونها بره و جابجا
// بشه … الان وقتی که موس رو بر میدارم جابجا میشه». MEASURED MT4 fact: while the
// terminal drags an object it does NOT report CHARTEVENT_OBJECT_DRAG — that event
// is the mouse-UP. Every live follow built on it is therefore a RELEASE follow,
// which is exactly the picture the user described. The terminal DOES write the
// dragged object's own anchors on every step (that is how it draws it) and the
// MOUSE_MOVE stream IS delivered while the button is down, so the follow reads the
// band on THAT stream: `TH3BaseLadderGeometryMoved` (four reads, four compares)
// answers "did the hand move the box" before the render is asked at all.
#ifndef TH3_TOOL_BANDLADDER_MQH
#define TH3_TOOL_BANDLADDER_MQH

#define TH3_BXL_PREFIX "TH3_BASE_Ladder_"   // under TH3_BASE_ on purpose: the deinit sweep already owns that prefix

// P-PERF-208 (2026-11-23) — THE LADDER'S PAINT BELONGS TO THE ENGINE, NOT TO THE
// CHART'S OBJECT LIST.
//
// Every round so far made the OBJECT path cheaper, which is the wrong end: the
// object family is ten filled rectangles, thirty edge segments and eighteen FIBO
// rungs — fifty-nine chart objects in one family — and on MT5 every one of them
// holds a disk write, so a redraw has to re-project all of them. The product
// already ships the answer for exactly this problem: `Engine\RenderBridge.mqh`
// paints the TH3 pattern's bands and segments on a bitmap layer, and the user's
// own report names the difference — the LINES (canvas) ride the hand while the
// ZONES (objects) arrive late.
//
// The bridge is included AFTER this module (it follows LevelPipeline in the
// entry), so the three calls are declared here the same way the ladder's own
// gesture latch already is. They are `#ifdef`-guarded with everything else, so
// a build without the engine compiles this file to the object path verbatim.
//
// The BANDS (fill + its three edges) move to the canvas first: they are forty of
// the fifty-nine objects and the heaviest to paint. The rungs stay objects for
// one more round because their captions are `OBJPROP_LEVELTEXT` of a FIBO — the
// one part of the picture whose placement the canvas text painter would have to
// reproduce exactly, and a wrong caption is worse than a slow one.
#ifdef BIOTAK_RENDER_ENGINE
#define TH3_BXL_CANVAS_BASE "TH3_BASE_Ladder"   // RBridgePattern family of the whole ladder
bool RBridgeActive();
void RBridgePatternBegin(const string base);
void RBridgePatternBand(const string name,const long t0,const long t1,
                        const double p0,const double p1,const color clr,
                        const bool rayRight,const bool visible);
void RBridgePatternSeg(const string name,const long t1,const double p1,
                       const long t2,const double p2,const color clr,
                       const int style,const int width,const bool rayRight,
                       const bool visible);
void RBridgePatternCommit(const string base);
void RBridgePatternDropBase(const string base);
#endif
// P-TH3-BAND-06 (2026-11-19): NINE STEPS PER SIDE («استپ7 نداره چرا تا 9 تا باشه
// اوکی»). The side was 6, so the highest odd rung was 5 — Step7 could not exist,
// by arithmetic and not by a missing hue. Nine makes the odd rungs 1/3/5/7/9 on
// each side of the box (18 rungs, 10 of them Steps).
#define TH3_BXL_SIDE   9                    // rungs each side: 19 levels, level 0 = the box itself

// P-TH3-BAND-08 (2026-11-20) — THE BOX'S OWN CAPTION IS A GLANCE, AT THE RIGHT
// OF THE BOX. The report (his frame): `P=2.4p S=4.8p` straddled the dashed top
// border at the left edge — «این اطلاعات جای بهتری باشه», then «سمت راست باکس
// بیاد» — and «بعد دو ثانیه مثل بقیه بره», i.e. every other readout leaves after
// a couple of seconds (the leg plate's 2 s, P-LM-09; the base note's
// BK_INFO_GRACE_MS = 2000). So the caption rides the box's own RIGHT anchor above
// the top line, it is armed on every frame that CHANGED the ladder (a resize, a
// re-ink — the render's own memo already gates that), and it is taken down by
// `TH3BaseLadderCaptionSweep` on the 250 ms clock of the Full entry
// (Lite compiles `TH3Tool.mqh` out — TH3TOOL-ON — so that tree has no caption).
// A still box therefore costs one compare per beat, and the caption
// comes back on the next change of the box it describes.
#define TH3_BXL_CAPTION_MS 2000   // ms the P=/S= caption stays up

string s_th3BxlKey = "";   // the render's memo: geometry + span + ink, "" = nothing on the chart
uint   s_th3BxlCapUntil = 0;   // P-TH3-BAND-08: 0 = no caption to expire (wrap-safe deadline)
string s_th3BxlInk = "";   // P-TH3-BAND-07: the ink half alone — unchanged ink skips six writes per rung
// P-TH3-BAND-07: the band's own anchors as the last pass READ them. The move
// stream asks this pair of the memo, never the memo itself: a held move must cost
// four property reads and four compares, not two DoubleToString/TimeToString
// conversions and an eight-field StringFormat (that is the still-frame cost of the
// render, and a hand drags at ~100 events a second).
datetime s_th3BxlT1 = 0, s_th3BxlT2 = 0;
double   s_th3BxlP1 = 0.0, s_th3BxlP2 = 0.0;
// P-PERF-202 (2026-11-23): the STRING half of the memo. A slide gesture (both
// anchors move, the height does not) re-wrote 18 identical LEVELTEXT captions
// plus the box caption on every step — string writes the terminal must re-parse
// and re-blit. One compare per rung skips them; a born rung or an ink change
// (the label row is part of the ink key) forces the write, so a rebuilt or
// re-shown family never wears a stale or bare caption.
string s_th3BxlTxt[2 * TH3_BXL_SIDE + 1];

// P-PERF-206 (2026-11-23) — THE PASS'S OWN BILL, CUT WHERE THE LEDGER SAID IT WAS.
//
// MEASURED on this chart (06:11, one drag): `[BDR] rend_avg=6766us
// rend_max=46777us ... in[band_avg=47us rung_avg=96us cap_avg=2us]`. Read it the
// right way round: the LOOP that moves 10 bands + 18 rungs costs 145 us, the
// typical pass costs ~1 ms, and the 46.8 ms is ONE pass — a queue drain. So the
// thing the hand feels is not the loop, it is everything the pass does AROUND the
// loop on a gesture that runs 8-27 times a second:
//   * eighteen `StringFormat` calls building captions;
//   * nineteen name builds (prefix + tag + IntegerToString + concat);
//   * nineteen `ObjectFind`s asking whether an object exists right before the
//     write that asks the same question anyway;
//   * a fourteen-part diagnostic line concatenated on EVERY pass and thrown away.
// All four are pure per-pass garbage, and all four go here. The caption is the
// important one to understand: it names the step, its distance and the band —
// `|k|*step` and `box`, i.e. a function of the box's HEIGHT alone. A MOVE cannot
// change one character of it, so it is rebuilt only when the height (or the ink)
// can have changed.
bool     s_th3BxlTxtOk   = false;   // the table below describes THIS height
double   s_th3BxlTxtStep = 0.0;     // ... built from this step
double   s_th3BxlTxtBox  = 0.0;     // ... and this box

//=============================================================================
// P-PERF-207 (TEMPORARY — REMOVE WITH THE DRAG FIX) — THE ABLATION SWITCH.
//
// Every round so far argued from a whole-gesture average (rend_avg, steps, gap),
// and every round therefore named a different suspect. What is actually needed
// is the opposite: draw ONE layer at a time and let the hand say which one
// trails. `Y` cycles this at runtime — no rebuild and no input dialog — the
// journal names the mode, and `[BDR]` / `[P-TH3-BAND-05]` carry it, so a log can
// never be read against the wrong layer.
//
//   0  everything (the shipped picture)
//   1  no band FILL      - the ten rectangles off; edges + rungs on
//   2  no band EDGES     - the thirty `_B_*` segments off; fill + rungs on
//   3  no BANDS at all   - rungs only
//   4  no RUNGS          - bands only
//   5  no HAND LEAD      - published geometry only (the pre-P-PERF-205 shape)
//
// The question each mode answers is not "is it fast" but "does the LAG move":
// a layer that is not drawn cannot be the one the hand sees trailing.
//=============================================================================
int  g_th3AblMode = 0;
bool TH3AblBandFill() { return (g_th3AblMode != 1 && g_th3AblMode != 3); }
bool TH3AblBandEdge() { return (g_th3AblMode != 2 && g_th3AblMode != 3); }
bool TH3AblRungs()    { return (g_th3AblMode != 4); }
bool TH3AblLead()     { return (g_th3AblMode != 5); }
string s_th3BxlCapTxt = "";
bool   s_th3BxlMidSwept = false;   // the even-rung band sweep already ran under THIS ink

//=============================================================================
// P-PERF-204 (2026-11-23) — ON MT5 A READ IS THE EXPENSIVE THING, SO READ ONCE.
//
// MEASURED on the live XAUUSDb,M15 drag (TH3_FOCUS_XAUUSDb_15, 05:37 — the object
// path this build ships, canvas disarmed):
//   [BDR] win=1031ms steps=30 skip=6 paints=18 geo_avg=2778us rend_avg=5242us
//         rend_max=74647us | in[band_avg=40us rung_avg=86us cap_avg=3us] obj=248
// Four `ObjectGet*` cost 2.8 ms; a render whose real object writes cost 0.13 ms
// costs 5.2 ms. The difference is not work, it is the terminal: a synchronous
// object read on MT5 is a round trip through the chart thread, and this chart
// answers one in ~700 us — so EVERY read the gesture makes is paid at that price,
// and the drag made ~19 of them per step (the move-stream probe 4, the render's
// `ObjectFind` + 4, the drag body's 4, the render again 5, `HandLinesSelection-
// Guard` up to 6). MT4 reads the same numbers and nobody counts them, which is
// exactly why «مال متاترید 4 خیلی سریع هستش».
//
// Three rules, and they are all "do what MT4's free read lets it do for free":
//   1. THE PROBE'S FOUR NUMBERS ARE THE RENDER'S INPUT. The move stream already
//      read t1/t2/p1/p2 microseconds before the render asked for the same four;
//      handing them over deletes five round trips per step, and the render's own
//      `ObjectFind` was answered by that read anyway (a missing box returns 0,
//      which its guard already treats as "sweep"). The drag body does the same:
//      the four anchors it reads for the height decision are the render's input.
//   2. THE FAMILY-ALIVE PROBE IS A HEAL, NOT A PER-FRAME QUESTION. `ObjectFind`
//      on one rung existed to rebuild a family the deinit (or an older build)
//      wiped. Twice a second answers that; forty-eight times a second is forty-
//      eight round trips the gesture paid for a fact that had not changed.
//   3. NOTHING ELSE IN THE PASS MAY READ. `ObjectFind`, `ObjectMove` and
//      `ObjectSet*` are enqueues and cost microseconds (measured: the whole rung
//      loop, probe and writes included, is 86 us per step) — only `ObjectGet*`
//      waits for the chart thread. So the pass reads exactly once and then only
//      writes, which is the shape MT4 has for free.
//=============================================================================
#define TH3_BXL_ALIVE_MS      500   // ms between family-alive heals

// The anchors the LAST probe read, waiting for the render that follows it. One
// shot: the render clears the flag, so a stale pair can never outlive the pass
// that earned it (a still box stores the same numbers anyway).
bool     s_th3BxlProbeOk = false;
datetime s_th3BxlProbeT1 = 0, s_th3BxlProbeT2 = 0;
double   s_th3BxlProbeP1 = 0.0, s_th3BxlProbeP2 = 0.0;
uint     s_th3BxlProbeMs = 0;   // when the seed was taken — a seed is fresh or it is ignored
uint     s_th3BxlAliveMs = 0;   // when the family-alive heal last asked the chart
uint     s_th3BxlRendMs  = 0;   // when this memo last described the LIVE box

//=============================================================================
// P-PERF-205 (2026-11-23) — THE BOX THE TERMINAL **PAINTS** AND THE BOX IT
// **PUBLISHES** ARE NOT THE SAME BOX.
//
// Every round before this one tuned the wrong end. The renders are cheap now
// (MEASURED: rend_avg=1450us, band_avg=64us, rung_avg=259us), the frames are
// cheap (avgMs=10 maxMs=16), the writes are single `ObjectMove`s — and the
// ladder still trails the hand. The remaining number is the input itself:
//
//   [BDR] win=1031ms steps=3 skip=24
//
// i.e. ~27 held MOUSE_MOVEs arrived in that second and the box's published
// anchors (ObjectGetDouble PRICE0/1, which the memo deliberately never caches)
// had changed on only THREE of them. The terminal drags the rectangle at the
// mouse rate — it is the terminal's own gesture and the user sees it move — but
// it publishes the new OBJPROP_TIME/PRICE to the indicator script at its own
// commit pace. So the rungs and bands CANNOT be re-derived faster than that
// pace, however fast the pass is: they are waiting for a number, not for CPU.
// That is also why this tree cannot reproduce MT4's feel by tuning: MT4 has no
// such gap, it hands the drag over at the mouse rate.
//
// So the ladder stops waiting for the publish. While the hand is on the box
// (`TH3BaseLadderHandLive`, the 400 ms window any published change stamps), the
// pass renders from the PUBLISHED box plus the hand's own displacement SINCE
// that publish — the cursor price the move stream already carries, minus the
// cursor price at the moment the published anchors last moved. Nothing is
// guessed and nothing accumulates: every publish restarts the window at zero,
// so the lead is bounded by one commit interval and the picture snaps onto the
// truth several times a second. On a machine that publishes at the mouse rate
// the lead is ~0 and this code cannot be seen at all.
//
// The lead is a PRICE offset only (a vertical lead is the gesture the report is
// about, and a bar-quantised time lead would step a whole M1 bar at a time), it
// is refused while the box's HEIGHT is changing (a resize is not a move: the two
// anchors do not travel together), and the probe's memo keeps the PUBLISHED
// anchors so `TH3BaseLadderGeometryMoved` can never mistake our own lead for the
// terminal having caught up.
//=============================================================================
double   s_th3BxlLeadCurP  = 0.0;   // cursor price at the latest held move
double   s_th3BxlLeadRefP  = 0.0;   // cursor price when the published box last moved
double   s_th3BxlLeadPubP1 = 0.0;   // the published box at that moment
double   s_th3BxlLeadPubP2 = 0.0;
double   s_th3BxlLeadH    = 0.0;    // its height, so a resize can be told from a move
bool     s_th3BxlLeadOn    = false; // a published box has been seen (the window is armed)
bool     s_th3BxlLeadMove  = false; // ... and it is TRAVELLING, not being resized

// A pass asked for in the same frame as one that already ran has nothing to add:
// the memo it would rebuild is the memo that is already there. This is the guard
// `UpdateAllTH3Objects` uses, because the drag body calls it right after the
// render it already paid for (5 more synchronous reads for a picture that cannot
// have changed). A settings-row repaint is never this close to a drag render, so
// that path still re-renders.
bool TH3BaseLadderJustRendered()
{
   if(s_th3BxlRendMs == 0) return false;
   const uint now = GetTickCount();
   if(now < s_th3BxlRendMs) return true;
   return (now - s_th3BxlRendMs) <= 16;
}

// Hand the render a pair of anchors that were already read. The four values must
// be the box's LIVE ones; a zero in any of them is "no box", which leaves the
// flag clear so the render's own probe runs and sweeps.
void TH3BaseLadderSeedAnchors(const datetime t1, const datetime t2,
                              const double p1, const double p2)
{
   s_th3BxlProbeOk = (t1 > 0 && t2 > 0 && p1 > 0.0 && p2 > 0.0);
   s_th3BxlProbeT1 = t1; s_th3BxlProbeT2 = t2;
   s_th3BxlProbeP1 = p1; s_th3BxlProbeP2 = p2;
   s_th3BxlProbeMs = GetTickCount();
   // P-PERF-205: BOTH channels (the move stream's probe and the terminal's own
   // OBJECT_DRAG body) hand their published anchors over HERE, so this is the one
   // place that can tell a NEW published box from the same one re-read. A new box
   // restarts the hand's lead window at zero — that is what keeps the lead bounded
   // instead of growing into a guess. A box whose HEIGHT moved is a resize, and a
   // resize never leads (its two anchors do not travel together).
   if(p1 > 0.0 && p2 > 0.0)
   {
      const double h = MathAbs(p1 - p2);
      double pip = GetCachedPipSize();
      if(!(pip > 0.0)) pip = Point;
      const double tol = 0.5 * pip;
      const bool fresh = (p1 != s_th3BxlLeadPubP1 || p2 != s_th3BxlLeadPubP2);
      if(fresh)
      {
         s_th3BxlLeadMove  = (s_th3BxlLeadH <= 0.0 || MathAbs(h - s_th3BxlLeadH) <= tol);
         s_th3BxlLeadH     = h;
         s_th3BxlLeadPubP1 = p1; s_th3BxlLeadPubP2 = p2;
         s_th3BxlLeadRefP  = s_th3BxlLeadCurP;   // the lead is measured FROM here
         s_th3BxlLeadOn    = (s_th3BxlLeadRefP > 0.0);
      }
   }
}

// P-TH3-BAND-07 — THE WITNESS NO BUILD SWITCH CAN COMPILE AWAY (P-UI-230-W's shape,
// `ZBWitness`). `DrawStripDiagEmit` is a NOP in a shipped build (P-PERF-181), so the
// ONE fact this fix stands on — "does the terminal publish the dragged box's anchors
// WHILE the button is down?" — could not be answered by the diag channel, and a
// follow built on a stale read would be a silent no-op with a green compile.
// This writer owns its own file, opens it with FILE_SHARE_READ and flushes per line
// (P-LOG-3), and it is RATE-BOUNDED: at most one line per 500 ms of HELD move and
// ZERO lines while still. A resize costs two lines a second; the sequence of p1/p2
// changing with the button down IS the proof that the follow is live.
uint s_th3BxlWitMs = 0;
void TH3BaseLadderWitness(const string line)
{
   static int h = INVALID_HANDLE;
   if(h == INVALID_HANDLE)
      h = FileOpen("biotak_bxl_" + Symbol() + "_" + IntegerToString(ChartID()) + ".txt",
                   FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE) return;
   FileWrite(h, line);
   // P-PERF-194 (2026-11-23) — same rule as ZBWitness: a per-line `FileFlush` is a
   // synchronous disk round-trip, and this one rides the B-box resize itself (its
   // caller is TH3BaseLadderGeometryMoved, reached from every held MOUSE_MOVE of the
   // drag). Rate-bounded to one sync a second; every line still lands.
   static uint s_bxlFlushMs = 0;
   const uint bxlNowMs = GetTickCount();
   if(s_bxlFlushMs == 0 || bxlNowMs < s_bxlFlushMs || bxlNowMs - s_bxlFlushMs >= 1000)
   { s_bxlFlushMs = bxlNowMs; FileFlush(h); }
}

//=============================================================================
// P-PERF-200 (2026-11-23) — A HAND IS ON THE BOX, AND NEITHER CHANNEL SAYS SO
// IN SO MANY WORDS.
//
// The report, from the beginning and after every paint fix: «مال متاترید 4 خیلی
// سریع هستش», i.e. the same box drag that is smooth on MT4 trails on MT5. The two
// trees differ in exactly one thing here: which event carries the drag.
//   MT4 : OBJECT_DRAG continuously while the box is held (the shared comment at
//         P-TH3-PB-DRAG-LOCK says so) — the ladder is re-stepped per event.
//   MT5 : the terminal speaks OBJECT_DRAG on its own schedule (MEASURED: `[BDEV]
//         gap=93` on the live XAUUSDb chart) and the move stream does NOT report
//         the left button during a native object drag (`[BDR]` never ran, the
//         band's lock never latched). So "while the button is down" — the gate
//         the follow below was written with — is a condition MT5 never satisfies
//         for this gesture, and the ladder simply stopped following the box.
//
// So the question is not "is the button down" but "is the box MOVING right now",
// and MT5 answers that one directly: the box's live anchors change. This latch is
// that answer turned into a window: any pass that sees the anchors move stamps
// the clock, and for TH3_BXL_HAND_MS afterwards the ladder's frame owner treats
// the family as being held (machine-paced frames instead of the 100 ms tick gate,
// P-PERF-193/197). It needs no acquire, no release and no bookkeeping to leak: a
// window that is not re-stamped expires by itself, which is exactly what a drag
// that ended somewhere else (a release we never heard) must look like.
//=============================================================================
#define TH3_BXL_HAND_MS 400     // ms a moving box still counts as a held gesture
uint s_th3BxlHandMs = 0;       // last time the box's anchors CHANGED (0 = never)

void TH3BaseLadderHandTouch() { s_th3BxlHandMs = GetTickCount(); }

bool TH3BaseLadderHandLive()
{
   if(s_th3BxlHandMs == 0) return false;
   const uint now = GetTickCount();
   if(now < s_th3BxlHandMs) return true;                 // wrap-safe
   return (now - s_th3BxlHandMs) <= TH3_BXL_HAND_MS;
}

// P-PERF-205 — WHERE THE HAND IS, fed by the move stream, and HOW FAR IT HAS
// TRAVELLED since the terminal last published the box. Both are cheap; the
// second is the whole fix: it is the distance the terminal has not told us yet.
void TH3BaseLadderLeadCursor(const double cp)
{
   if(cp > 0.0 && MathIsValidNumber(cp)) s_th3BxlLeadCurP = cp;
}

// P-PERF-211 (2026-11-23) — THE MOVE CHANNEL MAKES ZERO TERMINAL CALLS.
//
// THE ARITHMETIC THAT NAMED THE ROOT CAUSE, read off the user's own event ledger
// (XAUUSDb,M1, 359-421 objects): every slow chart event cost 47 / 62 / 78 / 94 /
// 109 / 125 ms — 3 / 4 / 5 / 6 / 7 / 8 times 15.6 ms, ONE DISPLAY FRAME. The
// event path was not computing, it was WAITING, and the number of frames it
// waited was exactly the number of SYNCHRONOUS terminal calls it made:
//
//   * per MOUSE_MOVE (the hand's own channel, ~64 a second): one
//     `ChartXYToTimePrice` for the lead + FOUR `ObjectGet` in
//     `TH3BaseLadderGeometryMoved` = 5 calls = the 78 ms bucket, 64 times a
//     second — five seconds of waiting per second of dragging;
//   * per OBJECT_DRAG: the same four reads again (eight when the magnet settles)
//     = the 62..125 ms buckets.
//
// Every one of those calls is a round trip through the chart thread, and the
// thread is exactly where the terminal is painting the box the hand is dragging,
// so each call costs at least a frame. A handler that pays 5 frames per move can
// never be in step with the hand: the picture arrives late and then snaps — the
// report, verbatim.
//
// THE CURE is to stop asking the chart questions whose answers we already have.
// The cursor is the only thing that arrives at the hand's rate, and while a
// gesture holds the view (`ChartViewLockAcquire`), the pixel-to-price map cannot
// change: two conversions calibrate it ONCE per gesture and every later move is
// arithmetic. The box's four anchors are the terminal's to publish, and it
// publishes them on its OWN channel (`OBJECT_DRAG`), which reads them and SEEDS
// the render — so the move channel re-reads them only as a 250 ms net, never per
// move. Net cost of a move after this: microseconds, and the drag is the hand's.
static double s_th3BxlMapP0 = 0.0;   // price at s_th3BxlMapY0
static double s_th3BxlMapK  = 0.0;   // price per pixel, downward (negative on a price-up chart)
static int    s_th3BxlMapY0 = 0;
static bool   s_th3BxlMapOk = false;
bool TH3BaseLadderLeadMapOk()   { return s_th3BxlMapOk; }
void TH3BaseLadderLeadMapDrop() { s_th3BxlMapOk = false; }
bool TH3BaseLadderLeadMapCalib(const int y)
{
   s_th3BxlMapOk = false;
   int w = 0, yy = 0;
   datetime t = 0;
   double p0 = 0.0, p1 = 0.0;
   // Two probes, 64 px apart: the map is affine inside one window, and a drag
   // holds the view, so this pair stays true for the whole gesture.
   if(!ChartXYToTimePrice(0, 1, y, w, t, p0)) return false;
   if(!ChartXYToTimePrice(0, 1, y + 64, w, t, p1)) return false;
   if(!(p0 > 0.0) || !(p1 > 0.0)) return false;
   s_th3BxlMapY0 = y;
   s_th3BxlMapP0 = p0;
   s_th3BxlMapK  = (p1 - p0) / 64.0;
   s_th3BxlMapOk = (s_th3BxlMapK != 0.0);
   return s_th3BxlMapOk;
}
double TH3BaseLadderLeadPriceAtY(const int y)
{
   if(!s_th3BxlMapOk || !(s_th3BxlMapP0 > 0.0)) return 0.0;
   return s_th3BxlMapP0 + (double)(y - s_th3BxlMapY0) * s_th3BxlMapK;
}

// The lead, in price, for the pass about to run. Zero whenever the hand is not
// on the box (the 400 ms window), the gesture is a resize, or nothing has been
// published yet to measure from — i.e. exactly the cases where leading would be
// an invention rather than a correction.
#define TH3_BXL_LEAD_MAX_BOXES 4.0   // a lead beyond four box heights is not a hand
double TH3BaseLadderLeadPrice()
{
   if(!TH3AblLead()) return 0.0;   // P-PERF-207 (TEMPORARY): the ablation switch
   if(!s_th3BxlLeadOn || !s_th3BxlLeadMove) return 0.0;
   if(!TH3BaseLadderHandLive()) return 0.0;
   if(!(s_th3BxlLeadCurP > 0.0) || !(s_th3BxlLeadRefP > 0.0)) return 0.0;
   double lead = s_th3BxlLeadCurP - s_th3BxlLeadRefP;
   if(lead == 0.0) return 0.0;
   const double box = MathAbs(s_th3BxlLeadPubP1 - s_th3BxlLeadPubP2);
   if(!(box > 0.0)) return 0.0;
   const double cap = TH3_BXL_LEAD_MAX_BOXES * box;
   if(MathAbs(lead) > cap) lead = (lead > 0.0 ? cap : -cap);
   int digits = GetCachedDigits();
   if(digits < 0) digits = 0;
   return NormalizeDouble(lead, digits);
}

// Did the hand move the box since the ladder was last rendered? The band's LIVE
// anchors are the truth (never the saved number: while a drag runs the number is
// still the old one until the release). A missing band answers false — the
// render's own ObjectFind guard owns the sweep, not this probe.
bool TH3BaseLadderGeometryMoved()
{
   datetime t1 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 0);
   datetime t2 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 1);
   double   p1 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 0);
   double   p2 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 1);
   // P-PERF-204: these four numbers ARE the render's input — hand them over so the
   // pass that follows does not buy the same round trips a second time.
   TH3BaseLadderSeedAnchors(t1, t2, p1, p2);
   if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0) return false;
   bool moved = (t1 != s_th3BxlT1 || t2 != s_th3BxlT2 || p1 != s_th3BxlP1 || p2 != s_th3BxlP2);
   if(moved)
   {
      // P-PERF-200: THE BOX IS MOVING — say so once, for every reader (this is
      // the probe both the move stream and the OBJECT_DRAG body ask, and the
      // latch is what makes the render's frame owner treat the family as held).
      TH3BaseLadderHandTouch();
      uint now = GetTickCount();
      if(s_th3BxlWitMs == 0 || now < s_th3BxlWitMs || now - s_th3BxlWitMs >= 500)
      {
         s_th3BxlWitMs = now;
         TH3BaseLadderWitness("[P-TH3-BAND-07] live t1=" + TimeToString(t1) +
                              " p1=" + DoubleToString(p1, GetCachedDigits()) +
                              " t2=" + TimeToString(t2) +
                              " p2=" + DoubleToString(p2, GetCachedDigits()));
      }
   }
   return moved;
}

// P-PERF-206: THE FAMILY'S NAMES ARE CONSTANTS. The prefix, the tag and the
// index cannot change for a given k, so building `TH3_..._L_U3` out of four
// string operations nineteen times per pass was building the same nineteen
// strings again and again. Built once, handed out forever.
string s_th3BxlNm[2][2 * TH3_BXL_SIDE + 1];
bool   s_th3BxlNmOk = false;

string TH3BaseLadderName(const string tag, const int k)
{
   const int row = (tag == "L_" ? 0 : (tag == "Z_" ? 1 : -1));
   const int col = k + TH3_BXL_SIDE;
   if(row < 0 || col < 0 || col > 2 * TH3_BXL_SIDE)
      return TH3_BXL_PREFIX + tag + (k < 0 ? "D" : "U") + IntegerToString(k < 0 ? -k : k);
   if(!s_th3BxlNmOk)
   {
      for(int i = 0; i <= 2 * TH3_BXL_SIDE; i++)
      {
         const int kk = i - TH3_BXL_SIDE;
         const string suf = (kk < 0 ? "D" : "U") + IntegerToString(kk < 0 ? -kk : kk);
         s_th3BxlNm[0][i] = TH3_BXL_PREFIX + "L_" + suf;
         s_th3BxlNm[1][i] = TH3_BXL_PREFIX + "Z_" + suf;
      }
      s_th3BxlNmOk = true;
   }
   return s_th3BxlNm[row][col];
}

// The ink half of the memo: every input the painter READS. A row that changes
// one of them must re-ink even when the geometry did not move.
string TH3BaseLadderInkKey()
{
   return StringFormat("%d|%d|%d|%d|%d|%d|%d|%d",
                       (int)inpTH3Color, (int)inpTH3ZoneColor,
                       inpTH3ZoneTransparency, (int)inpTH3ZoneStyle,
                       (int)inpTH3ZoneBorderStyle, inpTH3ZoneBorderWidth,
                       (int)inpTH3LabelPosition, (int)inpABCDExtendCD);
}

// P-TH3-BAND-05 (2026-11-19) — THE OLD TH3 TOOLS' STEP LAW, AS THE SHIPPED LOOK.
//
// The report: «رنگ سطوح مثل قدیم th3 tools بزار» then «رنگها اینطوری باشه استایل
// ها و غیره», carrying the old tool's own EURUSD Monthly frame: Step1 blue,
// Step3 orange, Step5 green, Step7 brown, every EVEN step a grey DOTTED line
// with NO band, and a caption that names the step, its distance and the band:
// `Step1 (553.4) ==========182.6`.
//
// That is not a new palette — it is the law this project already recorded when
// it rebuilt the ladder (`TH3Renderer_B.mqh:1204-1211` and `:1236`): odd rungs
// wear `{DodgerBlue, OrangeRed, LimeGreen, Brown}`, even rungs ride with "another
// ink". The box ladder shipped one ink for all 13 rungs; this restores the old
// identity on it.
//
//   |k| odd  -> a Step: 1 blue, 3 orange, 5 green, 7 brown, 9 blue again (the
//               old spec's FOUR target inks cycle; P-TH3-BAND-06 set the side to
//               9, so 9 is the one Step that repeats a hue)
//   |k| even -> the mid rung: grey, dotted, and its band is SWEPT (old chart
//               shows a fill only on a colored step)
//
// THE TWO COLOUR ROWS STILL WIN. `inpTH3Color` / `inpTH3ZoneColor` are the
// user's own decision: the moment either leaves its shipped seat the ladder
// returns to the row's single ink and every rung is banded again (today's look
// verbatim) — a control that stops answering is worse than a default nobody
// likes.
bool TH3BaseLadderPalette()
{
   return (inpTH3Color == clrDarkBlue && inpTH3ZoneColor == clrNONE);
}

bool TH3BaseLadderIsStep(const int k)
{
   int n = (k < 0 ? -k : k);
   return ((n % 2) == 1);
}

color TH3BaseLadderStepHue(const int k)
{
   int n = (k < 0 ? -k : k);
   switch(((n - 1) / 2) % 4)
   {
      case 0:  return clrDodgerBlue;   // Step 1
      case 1:  return clrOrangeRed;    // Step 3 — the primary target
      case 2:  return clrLimeGreen;    // Step 5 — the macro milestone
      default: return clrBrown;        // Step 7 — the exhaustion level
   }
}

// One family, one sweep: the rung lines, the bands AND the bands' border
// segments (`_B_Top/_B_Bottom/_B_Left`, born by ZoneFactory under the same
// prefix) and the box caption. Called at OFF, at the band's delete and at attach.
#ifdef BIOTAK_RENDER_ENGINE
static bool s_th3BxlCanvas = false;   // the canvas owns this family's picture right now

// P-PERF-208b — THE FAMILY IS MASKED, NEVER DELETED.
//
// When the engine takes the ladder over, the object family that an older build
// (or the A/B path) left on the chart must stop being DRAWN — but it must not be
// destroyed: the product's own law is that a show/hide is a bulk MASK
// (`OBJPROP_TIMEFRAMES`), never a delete, because a delete cannot be undone and
// the mask system then has nothing to manage. A masked object also costs the
// chart no paint, which is the whole point: the canvas paints this family now.
//
// So the takeover is `OBJ_NO_PERIODS` on every name under the ladder's prefix,
// and the hand-back (engine off) is `OBJ_ALL_PERIODS` on the same names. Rare
// events — one walk when the painter changes, never per frame.
void TH3BaseLadderObjectsMask(const bool visible)
{
   // `long`, not ENUM_TIMEFRAMES: the property's value is a long and the
   // ternary's own type is int, so an enum here is the implicit conversion the
   // compiler warns about (warning 42). One cast at the source, none at the call.
   const long tf = (long)(visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
   const int pfx = StringLen(TH3_BXL_PREFIX);
   for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
   {
      const string nm = ObjectName(0, i, -1, -1);
      if(StringFind(nm, TH3_BXL_PREFIX) != 0) continue;
      // ONLY THE HALF THE CANVAS PAINTS. The band names (`Z_...`) and their three
      // `_B_*` segments are the canvas's; the rungs (`L_...`) and the box caption
      // (`...Label`) are still objects and must keep their own mask — masking the
      // whole prefix took the ladder's lines and captions off the chart, which is
      // exactly what a prefix-wide mask would do.
      const string rest = StringSubstr(nm, pfx);
      if(StringFind(rest, "Z_") != 0) continue;
      ObjectSetInteger(0, nm, OBJPROP_TIMEFRAMES, tf);
   }
}

// P-PERF-208 — ONE BAND, PAINTED THE WAY `CreateZone` WOULD HAVE PAINTED IT.
//
// The colours are not re-invented: `CreateZone` blends the request's colour with
// the chart background at `transparency` (`GetZoneRenderColor`), derives the two
// bevel tones from that blend (`BioZoneEdgeTones`, light from the top-left), and
// styles the three segments from the border rows. This is the same three calls
// in the same order, so the canvas cannot show a different tint than the object
// path — and a later change to the blend moves both together because there is
// still only one owner of the formula.
void TH3BaseLadderCanvasBand(const string nm, const color ink,
                             const double zTop, const double zBot,
                             const datetime tL, const datetime tR,
                             const bool fillWanted, const bool edgeWanted)
{
   const color bandC = GetZoneRenderColor(ink, inpTH3ZoneTransparency);
   int bStyle = inpTH3ZoneBorderStyle;
   if(bStyle < STYLE_SOLID || bStyle > STYLE_DASHDOTDOT) bStyle = STYLE_SOLID;
   int bWidth = inpTH3ZoneBorderWidth;
   if(bWidth < 1 || bWidth > 5) bWidth = 1;
   const bool doFill = (fillWanted && TH3AblBandFill());
   const bool doEdge = (edgeWanted && TH3AblBandEdge());
   if(doFill)
      RBridgePatternBand(nm, (long)tL, (long)tR, zTop, zBot, bandC, true, true);
   if(doEdge)
   {
      const color under = doFill ? bandC : GetCachedChartBgColor();
      color lit = bandC, shd = bandC, lt = bandC, sd = bandC;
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
   RBridgePatternDropBase(TH3_BXL_CANVAS_BASE);   // P-PERF-208: the canvas twin of this sweep
   s_th3BxlCanvas = false;                        // the next pass takes any object family off again
#endif
   s_th3BxlKey = "";
   s_th3BxlInk = "";                       // P-TH3-BAND-07: a rebuilt family is re-inked
   s_th3BxlT1 = 0; s_th3BxlT2 = 0;         // ...and the probe has no anchors to compare
   s_th3BxlP1 = 0.0; s_th3BxlP2 = 0.0;
   s_th3BxlCapUntil = 0;                   // P-TH3-BAND-08: the caption died with the family
   for(int k = 0; k < 2 * TH3_BXL_SIDE + 1; k++) s_th3BxlTxt[k] = "";   // P-PERF-202
   s_th3BxlTxtOk = false;                  // P-PERF-206: a swept family owes its captions
   s_th3BxlCapTxt = "";
   s_th3BxlMidSwept = false;
   // P-PERF-204: a swept family is not alive, so the next pass must ask the chart
   // again; and a seed taken from the family that just died is not this box's.
   s_th3BxlAliveMs = 0;
   s_th3BxlProbeOk = false;
   s_th3BxlRendMs = 0;
}

// P-TH3-BAND-08 — THE CAPTION'S VISIT, ON THE CLOCK BOTH ENTRIES ALREADY RUN.
// One question while the deadline is armed or nothing is on the chart, one
// delete + one frame when the 2 s run out (asked through the wrap-safe owner,
// TickDeadlinePending — [tick-wrap]). It runs BEFORE any heal of this family, so
// nothing can put the caption back after its visit ended: the next frame that
// CHANGES the ladder re-arms the clock in the render below.
void TH3BaseLadderCaptionSweep()
{
   if(s_th3BxlCapUntil == 0) return;                       // nothing to expire
   if(TickDeadlinePending(s_th3BxlCapUntil)) return;       // still visiting
   s_th3BxlCapUntil = 0;
   if(ObjectDelete(0, TH3_BXL_PREFIX + "Label"))
      ThrottledChartRedraw();                              // the visit's end paints like its start
}

// [BXPROF] TEMPORARY (2026-11-22): which half of a drag step costs what on MT5.
#ifdef __MQL5__
uint s_bxProfBandUs=0, s_bxProfRungUs=0, s_bxProfCapUs=0, s_bxProfN=0;
#endif
// P-PERF-193 (2026-11-23) - IS A HAND HOLDING THIS FAMILY RIGHT NOW?
// Defined in TH3Tool.mqh: the two latches it reads (the band's own anchor drag and
// a pattern point's live drag) are declared BELOW this include, and the strip's
// witness (DrawStripDragLive) belongs to DrawStrip.mqh, which is included above.
bool TH3LadderGestureLive();

void TH3BaseLadderRender()
{
   // P-PERF-202: the pass no longer prices itself for the frame budget. On MT5 the
   // paint it asks for is DEFERRED to the event's end (R-POINTER-FRAME), so a note
   // taken here measured writes only and pinned the budget at its 16 ms floor.
   // The entry feeds the budget the whole frame-owning event, paint included
   // (DragFrameBudgetFrame in UtilityFunctions).
   // The F mute owns the chart (P-UI-160b): its walk masks this family, and a
   // render underneath it would re-create what the mute swept.
   if(IsIndicatorHidden()) return;
   // The BAND is the seat, never the saved number: while a B drag draws one the
   // number is still 0 until the release, and its LIVE geometry is the truth.
   // A box that is gone takes its ladder with it (Touch rule 2).
   //
   // P-PERF-204: unless a caller that ALREADY read this box handed the anchors
   // over (TH3BaseLadderSeedAnchors). Then this pass costs zero terminal reads —
   // the four numbers are the same ones, taken microseconds earlier, and the
   // `ObjectFind` the old shape opened with was answered by them (a missing box
   // reads 0, which the guard below turns into the same sweep).
   datetime t1, t2;
   double   p1, p2;
   const uint seedNow = GetTickCount();
   const bool seedFresh = s_th3BxlProbeOk && s_th3BxlProbeMs != 0 &&
                          (seedNow < s_th3BxlProbeMs || seedNow - s_th3BxlProbeMs <= 50);
   if(seedFresh)
   {
      t1 = s_th3BxlProbeT1; t2 = s_th3BxlProbeT2;
      p1 = s_th3BxlProbeP1; p2 = s_th3BxlProbeP2;
   }
   else
   {
      s_th3BxlProbeOk = false;
      if(ObjectFind(0, TH3_BASE_EDITOR) < 0) { TH3BaseLadderSweep(); return; }
      t1 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 0);
      t2 = (datetime)ObjectGetInteger(0, TH3_BASE_EDITOR, OBJPROP_TIME, 1);
      p1 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 0);
      p2 = ObjectGetDouble(0, TH3_BASE_EDITOR, OBJPROP_PRICE, 1);
   }
   s_th3BxlProbeOk = false;                  // one shot: never outlive the pass that earned it
   if(t1 <= 0 || t2 <= 0 || p1 <= 0.0 || p2 <= 0.0) { TH3BaseLadderSweep(); return; }

   // P-PERF-205 — THE HAND LEADS THE PUBLISHED BOX (see the state's own note at
   // the top of this file). `pubP1/pubP2` are what the terminal SAYS; `p1/p2` are
   // what this pass DRAWS, and the difference is the commit the terminal has not
   // made yet. Keeping the two apart is what lets the probe below stay honest:
   // the memo it compares against stores the PUBLISHED pair, never the led one.
   const double pubP1 = p1, pubP2 = p2;
   const double leadP = TH3BaseLadderLeadPrice();
   if(leadP != 0.0) { p1 += leadP; p2 += leadP; }

   double top    = MathMax(p1, p2);
   double bot    = MathMin(p1, p2);
   double box    = top - bot;                 // P: the box IS the band
   double centre = 0.5 * (top + bot);         // level 0 = the box's own centre
   if(!(box > 0.0) || !MathIsValidNumber(box) || !MathIsValidNumber(centre))
   { TH3BaseLadderSweep(); return; }

   double pip = GetCachedPipSize();
   if(!(pip > 0.0)) pip = Point;
   if(!(pip > 0.0)) return;

   double   step = 2.0 * box;                 // S: the step is the box doubled (P-TH3-BAND-03)
   datetime tL   = (t1 < t2 ? t1 : t2);
   datetime tBR  = (t1 > t2 ? t1 : t2);              // P-TH3-BAND-08b: the box's own RIGHT edge
   datetime tR   = tL + (datetime)(100 * PeriodSeconds());   // P-TH3-ZONE-03/05: the band trades forward
   if(tR <= tL) return;

   // P-TH3-BAND-07: the anchors this pass is about to render FROM are the ones the
   // move-stream probe will compare against. Stored before the memo returns, so a
   // still frame leaves them correct too.
   s_th3BxlT1 = t1; s_th3BxlT2 = t2; s_th3BxlP1 = pubP1; s_th3BxlP2 = pubP2;
   // P-PERF-204: from here the memo describes the LIVE box, so a second pass asked
   // for in the same frame (UpdateAllTH3Objects does exactly that — the drag body
   // calls both) can answer "already current" without buying the read again.
   s_th3BxlRendMs = GetTickCount();

   string ink = TH3BaseLadderInkKey();
   string key = DoubleToString(centre, 8) + "|" + DoubleToString(box, 8) + "|" +
                TimeToString(tL) + "|" + TimeToString(tR) + "|" + ink;
   // A still frame costs zero writes; the rung probe is what heals a family the
   // deinit (or an older build) swept under a memo that survived it.
   //
   // P-PERF-204: that probe is a HEAL, not a per-frame question. It answers "is
   // this family still on the chart", which changes only when something wipes it
   // — and the answer cost the gesture one synchronous round trip per step (48 a
   // second at the measured rate). Twice a second is the heal; between asks the
   // family is assumed alive, and any wipe is rebuilt within TH3_BXL_ALIVE_MS.
   const uint aliveNow = GetTickCount();
   bool probeAlive = (s_th3BxlAliveMs == 0 || aliveNow < s_th3BxlAliveMs ||
                      aliveNow - s_th3BxlAliveMs >= TH3_BXL_ALIVE_MS);
   bool familyAlive = true;
   // P-PERF-208: on the canvas there is no object family to ask about — the seen/
   // unseen sweep in `RBridgePatternCommit` IS the alive answer, and it is free.
#ifdef BIOTAK_RENDER_ENGINE
   const bool rbr = RBridgeActive();
#else
   const bool rbr = false;
#endif
   if(!rbr && probeAlive)
   {
      familyAlive = (ObjectFind(0, TH3BaseLadderName("L_", 1)) >= 0);
      s_th3BxlAliveMs = aliveNow;
   }
   if(rbr) s_th3BxlAliveMs = aliveNow;
   if(key == s_th3BxlKey && familyAlive) return;
#ifdef BIOTAK_RENDER_ENGINE
   if(rbr)
   {
      // The FIRST canvas pass takes an older build's object family off the chart:
      // two painters on one picture is the one outcome this must never have.
      if(!s_th3BxlCanvas)
      {
         TH3BaseLadderObjectsMask(false);   // P-PERF-208b: mask, never delete
         s_th3BxlCanvas = true;
      }
      RBridgePatternBegin(TH3_BXL_CANVAS_BASE);   // clears `seen` for this pass
   }
   else if(s_th3BxlCanvas)
   {
      // The engine went away (or was never armed): give the object family its
      // mask back, so the object path below paints a visible ladder again.
      TH3BaseLadderObjectsMask(true);
      s_th3BxlCanvas = false;
   }
#endif
   // P-TH3-BAND-07: a family that had to be REBUILT wears none of our ink yet, so
   // the ink is written with it. A pass whose ink key is unchanged — the live drag,
   // the typed row, a resize — skips the six per-rung colour/style writes: those
   // objects already carry them, so the OUTPUT is byte-identical and the pass is
   // ~110 terminal calls cheaper, which is what lets a drag pay a frame per step.
   bool inkSame = (familyAlive && ink == s_th3BxlInk);
   if(ink != s_th3BxlInk) s_th3BxlMidSwept = false;   // P-PERF-202: a re-ink may band the mid rungs again

   int   digits  = GetCachedDigits();
   color lineInk = TH3InkForChart(inpTH3Color);
   bool  bandFill = (inpTH3ZoneStyle != TH3_ZONE_BOX_EMPTY);
   bool  bandEdge = (inpTH3ZoneStyle != TH3_ZONE_BOX_FILLED);
   // P-TH3-BAND-05: the shipped palette, or the two colour rows' one ink.
   bool  pal      = TH3BaseLadderPalette();
   color rowInk   = TH3InkForChart((inpTH3ZoneColor == clrNONE) ? inpTH3Color : inpTH3ZoneColor);
   int   rungN = 0, bandN = 0;   // the witness' own count: what this pass really put on the chart

   for(int k = -TH3_BXL_SIDE; k <= TH3_BXL_SIDE; k++)
   {
      if(k == 0) continue;                    // level 0 IS the box — it already wears the band
      double lvl = centre + (double)k * step;
      if(lvl <= 0.0) continue;
      double zTop = NormalizeDouble(lvl + 0.5 * box, digits);
      double zBot = NormalizeDouble(lvl - 0.5 * box, digits);
      if(zBot <= 0.0) continue;

      // P-TH3-BAND-05: THIS rung's identity. Odd = a Step, it owns a band in
      // its own hue; even = the mid rung, grey + dotted, and no band at all.
      bool  isStep    = TH3BaseLadderIsStep(k);
      bool  born      = false;                // P-TH3-BAND-07: did THIS pass create the rung?
      color rungInk   = pal ? TH3InkForChart(isStep ? TH3BaseLadderStepHue(k) : clrGray)
                            : lineInk;
      int   rungStyle = (pal && !isStep) ? (int)STYLE_DOT : (int)STYLE_SOLID;

      // The band first: a surface is born under the ink it hosts (P-LOG-10 law 2).
#ifdef __MQL5__
      uint _bp = (uint)GetMicrosecondCount();
#endif
      if((!pal || isStep) && (TH3AblBandFill() || TH3AblBandEdge()))
      {
         SZoneCreationRequest req = ZoneRequestNew();
         req.name                = TH3BaseLadderName("Z_", k);
         req.topPrice            = zTop;
         req.bottomPrice         = zBot;
         req.zoneColor           = (pal ? rungInk : rowInk);
         req.transparency        = inpTH3ZoneTransparency;
         req.borderTransparency  = inpTH3ZoneTransparency;   // the edge follows its own band unless a row says otherwise
         req.filled              = (bandFill && TH3AblBandFill());
         req.outline             = (bandEdge && TH3AblBandEdge());
         req.borderStyle         = inpTH3ZoneBorderStyle;
         req.borderWidth         = inpTH3ZoneBorderWidth;
         req.startTime           = tL;
         req.endTime             = tR;
         // P-PERF-208: the canvas paints this band (fill + its three edges) on the
         // engine layer; the object path is the fallback and the A/B reference, and
         // a build without the engine compiles to exactly that one line.
#ifdef BIOTAK_RENDER_ENGINE
         if(rbr) TH3BaseLadderCanvasBand(req.name, req.zoneColor, zTop, zBot, tL, tR, bandFill, bandEdge);
         else
#endif
         CreateZone(req);                        // the level family's own band (one ratio, one painter)
         bandN++;
      }
      else
      {
         // An older build banded every rung: the mid rung sweeps its own
         // family, so the chart matches the law and not the previous frame.
         // P-PERF-202: ONE sweep per ink, not one ObjectFind per even rung per
         // changed pass — on MT5 ObjectFind is a SYNCHRONOUS drain of the whole
         // enqueued write queue (MT5ObjMemo's header), so nine probes per step
         // were nine queue round-trips inside the gesture the hand feels.
         if(!rbr && !s_th3BxlMidSwept)
         {
            string midBand = TH3BaseLadderName("Z_", k);
            if(ObjectFind(0, midBand) >= 0) DeleteZone(midBand);
         }
      }

#ifdef __MQL5__
      s_bxProfBandUs += (uint)GetMicrosecondCount() - _bp;
      uint _bp2 = (uint)GetMicrosecondCount();
#endif
      // Then the rung. The caption names the step, its distance and the band —
      // the old tool's own reading order (`TH3Renderer_B.mqh:1339`).
      if(!TH3AblRungs()) continue;   // P-PERF-207 (TEMPORARY): the ablation switch
      string ln  = TH3BaseLadderName("L_", k);
      // P-PERF-206: THE MOVE IS THE EXISTENCE TEST. `ObjectMoveCompat` already
      // asks the memoized find and answers MQL4's false for a missing name, so
      // the `ObjectFind` that used to sit here asked the same question a second
      // time — nineteen times a pass, in the drain-sensitive half of the gesture.
      if(!ObjectMove(0, ln, 0, tL, lvl) || !ObjectMove(0, ln, 1, tR, lvl))
      {
         if(ObjectCreate(0, ln, OBJ_FIBO, 0, tL, lvl, tR, lvl))
         {
            ObjectSetInteger(0, ln, OBJPROP_WIDTH, 1);
            ObjectSetInteger(0, ln, OBJPROP_LEVELWIDTH, 1);
            ObjectSetInteger(0, ln, OBJPROP_RAY_RIGHT, inpABCDExtendCD);
            ObjectSetInteger(0, ln, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, ln, OBJPROP_LEVELS, 1);
            ObjectSetDouble(0, ln, OBJPROP_LEVELVALUE, 0, 0.0);
            born = true;      // P-TH3-BAND-07: a NEW rung wears no ink yet — see below
         }
      }
      // The ink and the stroke sit on the object, not on its birth: a colour
      // row (or a palette flip) re-inks without a re-birth, and the memo above
      // has already returned on a still frame, so this is free when still.
      // P-TH3-BAND-07: and a pass whose INK did not change skips all six writes —
      // the object already wears them, so the pixels cannot differ. A rung this
      // pass CREATED is the one exception: it wears nothing yet, so skipping its
      // ink would leave a bare line (Touch rule 4: degrade to the old look, never
      // to nothing).
      if(!inkSame || born)
      {
         ObjectSetInteger(0, ln, OBJPROP_COLOR, rungInk);
         ObjectSetInteger(0, ln, OBJPROP_LEVELCOLOR, rungInk);
         ObjectSetInteger(0, ln, OBJPROP_STYLE, rungStyle);
         ObjectSetInteger(0, ln, OBJPROP_LEVELSTYLE, rungStyle);
      }
      // P-PERF-202: a slide re-wrote 18 identical LEVELTEXT strings per step. The
      // memo skips the write; a born rung or an ink change (the label row is part
      // of the ink) forces it, so nothing shows a stale or bare caption.
      // P-PERF-206: built only when the numbers in it can have changed (see the
      // state's note at the top of this file) — a move rebuilds nothing.
      if(inpTH3LabelPosition != TH3_LABEL_HIDDEN)
      {
         if(born || !inkSame || !s_th3BxlTxtOk ||
            step != s_th3BxlTxtStep || box != s_th3BxlTxtBox)
         {
            string txt = StringFormat("Step%s%d (%.1f) ========%.1f",
                                      (k > 0 ? "+" : "-"), (k < 0 ? -k : k),
                                      MathAbs((double)k) * step / pip, box / pip);
            if(born || !inkSame || txt != s_th3BxlTxt[k + TH3_BXL_SIDE])
               ObjectSetString(0, ln, OBJPROP_LEVELTEXT, 0, txt);
            s_th3BxlTxt[k + TH3_BXL_SIDE] = txt;
         }
      }
#ifdef __MQL5__
      s_bxProfRungUs += (uint)GetMicrosecondCount() - _bp2;
#endif
      rungN++;
   }
   s_th3BxlMidSwept = true;   // P-PERF-202: the mid-rung sweep ran under this ink
   // P-PERF-206: the caption table above now describes THIS height, so every pass
   // that does not change the height (i.e. every move) skips all nineteen builds.
   s_th3BxlTxtOk   = (inpTH3LabelPosition != TH3_LABEL_HIDDEN);
   s_th3BxlTxtStep = step;
   s_th3BxlTxtBox  = box;

   // The box's own caption: the two numbers the whole ladder is built from, on
   // the object the user drags (so a resize reads its own consequence).
   // P-TH3-BAND-08b: it sits at the RIGHT of the box, above the top edge
   // (ANCHOR_RIGHT_LOWER on the box's own right anchor, so the text ends at the
   // frame's right corner and still clears the dashed border his frame showed it
   // straddling) and it is a 2 s VISITOR: every frame that reaches here changed
   // the ladder, so this arm IS the re-arm, and TH3BaseLadderCaptionSweep takes
   // it down on the 250 ms clock. The anchor is written on the EXISTING path too
   // — a chart restored after a killed terminal carries an older build's anchor,
   // and Touch rule 4 says heal, never leave it on the line.
#ifdef __MQL5__
   uint _bp2c = (uint)GetMicrosecondCount();
#endif
   string lab = TH3_BXL_PREFIX + "Label";
   if(inpTH3LabelPosition == TH3_LABEL_HIDDEN)
   {
      ObjectDelete(0, lab);
      s_th3BxlCapUntil = 0;
   }
   else
   {
      // P-PERF-206: the same law as the rungs — the move is the existence test,
      // and on the EXISTING path it IS the write the old `else` branch made.
      bool labHere = ObjectMove(0, lab, 0, tBR, top);
      if(!labHere)
      {
         labHere = ObjectCreate(0, lab, OBJ_TEXT, 0, tBR, top);
         if(labHere)
         {
            ObjectSetInteger(0, lab, OBJPROP_COLOR, lineInk);
            ObjectSetInteger(0, lab, OBJPROP_FONTSIZE, 8);
            ObjectSetInteger(0, lab, OBJPROP_SELECTABLE, false);
         }
      }
      if(labHere)
      {
         ObjectSetInteger(0, lab, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
         // P-PERF-202: a slide re-wrote the same P=/S= string every step; the memo
         // skips the write when the caption is byte-identical (a new label object
         // always writes, so a restored chart heals).
         string capTxt = StringFormat("P=%.1fp  S=%.1fp", box / pip, step / pip);
         if(!labHere || capTxt != s_th3BxlCapTxt)
            ObjectSetString(0, lab, OBJPROP_TEXT, capTxt);
         s_th3BxlCapTxt = capTxt;
         s_th3BxlCapUntil = GetTickCount() + TH3_BXL_CAPTION_MS;
      }
      else
         s_th3BxlCapUntil = 0;
   }

#ifdef __MQL5__
   s_bxProfCapUs += (uint)GetMicrosecondCount() - _bp2c; s_bxProfN++;
#endif
   s_th3BxlKey = key;
   s_th3BxlInk = ink;      // P-TH3-BAND-07: the ink this family now wears
#ifndef BUILD_LITE
   // The witness is the FLUSHED channel (P-LOG-3), and it is emitted once per
   // CHANGED frame - a still frame returns above and pays nothing for it. It
   // answers the only question a report can raise about this surface: how many
   // rungs the box put on the chart, at what P/S, and where level 0 sits.
   //
   // MT5-ONLY (P-PERF-190, 2026-11-22) — AND IT IS RATE-BOUNDED, BECAUSE IT SITS
   // ON THE REALTIME PATH. `DrawStripDiagEmit` is one `Print`, i.e. a synchronous
   // journal write on MT5, and a live resize changes this geometry on EVERY
   // step: measured 25 lines in 1.2 s while the hand dragged the box (~20
   // journal writes a second inside the gesture the user feels). The question
   // the witness exists for — "does the terminal publish the dragged box's
   // anchors while the button is down?" — is answered and shipped, so the line
   // keeps its evidence and loses its cadence: at most one per 500 ms of held
   // move, the same bound its sibling probe (TH3BaseLadderWitness) already uses.
#ifdef __MQL5__
   static uint s_bxEmitMs = 0;
   uint bxNow = GetTickCount();
   bool bxEmit = (s_bxEmitMs == 0 || bxNow < s_bxEmitMs || bxNow - s_bxEmitMs >= 500);
   if(bxEmit) s_bxEmitMs = bxNow;
#else
   const bool bxEmit = true;
#endif
   // P-PERF-206: THE LINE IS BUILT ONLY WHEN IT WILL BE EMITTED. It used to be
   // concatenated on EVERY pass — fourteen conversions plus a `Print`-sized
   // string — and then dropped by the 500 ms gate below: pure garbage on the
   // gesture's own path. The evidence it exists for is unchanged.
   if(bxEmit)
   DrawStripDiagEmit("[P-TH3-BAND-05] box=" + DoubleToString(box / pip, 1) +
                     "p P=" + DoubleToString(box / pip, 1) +
                     " S=" + DoubleToString(step / pip, 1) +
                     "p centre=" + DoubleToString(centre, digits) +
                     " rungs=" + IntegerToString(rungN) +
                     " bands=" + IntegerToString(bandN) +
                     " side=" + IntegerToString(TH3_BXL_SIDE) +
                     " style=" + IntegerToString((int)inpTH3ZoneStyle) +
                     " edge=" + IntegerToString((int)bandEdge) +
                     " fill=" + IntegerToString((int)bandFill) +
                     " step1=" + IntegerToString((int)TH3BaseLadderStepHue(1)) +
                     " palette=" + IntegerToString(TH3BaseLadderPalette()) +
                     " abl=" + IntegerToString(g_th3AblMode) +
                     " tL=" + TimeToString(tL) +
                     " spanH=" + IntegerToString((int)((tR - tL) / 3600)));
#endif
   // P-DRAW-127's law, on this surface: the pass that CHANGED the ladder owns
   // its frame. A still frame returns above and pays nothing.
   //
   // P-PERF-193 (2026-11-23) - A LIVE GESTURE OWNS ITS OWN FRAME, AND THE 100 ms
   // TICK THROTTLE WAS HOLDING IT BACK.
   //
   // The report: «موقع جابجایی زون‌ها با تاخیر جابجا میشه». MEASURED on the live
   // XAUUSDb,M1 chart (one drag of the B box, 00:59:28..00:59:42):
   //   [mvus-avg] n=29 tot=11 ind=11 abcd=8 gmax=578
   // i.e. ~30 hand steps a second arrived, every one of them applied the ladder's
   // geometry in ~1 ms ([BXP] step avg=1ms) - and the chart was then repainted at
   // most TEN times a second, because `ThrottledChartRedraw` is
   // `CHART_REDRAW_THROTTLE_MS` = 100 ms. The box itself is the TERMINAL's to draw
   // and it moves at the full rate, so the ladder visibly trailed the hand by up to
   // 100 ms. That is exactly the defect P-UI-75b fixed for the panel card («the
   // card visibly jumped behind the cursor») - the drag's own window is the
   // coalescer, never the tick throttle - and this surface was left on the tick
   // throttle. On MT5 a `DragFrameRedraw` inside a chart event is a flag (R-POINTER-
   // FRAME), so the gesture still pays exactly ONE paint per applied batch.
   // P-PERF-202: no self-note here — on MT5 the frame this pass asks for is painted
   // at the EVENT's end (R-POINTER-FRAME), so a note taken here measured writes only
   // and pinned the budget at its 16 ms floor (~60 full-chart paints/s asked for on
   // a chart whose paint costs tens of ms -> queue backlog -> the zones jump behind
   // the hand). The entry feeds the budget the whole paid frame, paint included:
   // DragFrameBudgetFrame in UtilityFunctions.
   // P-PERF-200: a MOVING BOX is a held gesture on MT5 even when no button bit
   // and no view lock ever said so (see the latch at the top of this file).
   // P-PERF-208: the staged family becomes pixels HERE — one commit, one layer,
   // the same commit the TH3 pattern's own bands and segments ride on a drag.
#ifdef BIOTAK_RENDER_ENGINE
   if(rbr) RBridgePatternCommit(TH3_BXL_CANVAS_BASE);
#endif
   // P-PERF-210: the gesture's frame is ASKED, never PAID here — a blocking
   // ChartRedraw on this chart costs 47..125 ms (three to eight display frames of
   // waiting), which the budget then turned into an 8..10 fps drag. MT5 repaints a
   // chart whose objects changed without being asked, so the hand gets the
   // terminal's own pace and this event returns to the mouse at once; the release
   // edge still pays one guaranteed frame (DragFrameSettle).
   if(TH3LadderGestureLive() || TH3BaseLadderHandLive()) DragFrameAskNoPaint();
   else ThrottledChartRedraw();
}

#endif // TH3_TOOL_BANDLADDER_MQH
