// TH3LegForeign.mqh — P-TH3-LEG-01c (2026-11-21): the TH3 leg rides the
// MT5 leg measure's registry as a FOREIGN entry, so the measure's tested
// gesture (hit-test, take press P-UI-144, drag, abort, ride, selection face)
// owns it instead of a second hand-written one.
//
// Ported from the MT4 tree (Biotak/TH3Tool_LegForeign.mqh) on 2026-11-21.
// The registry arrays stay the measure's own (g_leg*, declared in TH3Tool.mqh,
// included above this file); what lives here is the foreign side — the
// write-back into the TH3 store, the pixel/name resolvers the strip asks, the
// view hold, and the drag sweep/finish the measure's gesture calls.
//
// MT5-ONLY notes:
//   * the register/ask pair (LegMeasureRegisterForeign / LegMeasureForeign)
//     lives in TH3Tool.mqh itself, because MT5's inlined foreign branches in
//     LegMeasureDragApply/End/Abort and LegMeasureEditMouse need it BEFORE
//     this file is reached at entry level;
//   * ObjectDelete/ObjectCreate are compat-wrapped here and
//     CompatConsumeObjEvent() swallows our own programmatic delete events, so
//     MT4's P-TH3-DEL2/DEL3 self-delete guards are unnecessary (the sweep's
//     own deletes cannot come back as a hand's dismissal anyway).
#ifndef TH3_LEG_FOREIGN_MQH
#define TH3_LEG_FOREIGN_MQH

// ── THE WRITE-BACK: ink is not the pattern ──────────────────────────
// A TH3 leg dragged by the measure's gesture must move its STORE anchors,
// caption and ladder too — the same two calls the retired ring gesture made.
// Self-guarding: a base that is not a registered leg pattern costs one store
// lookup and returns, so LM_ measurements pass through untouched.
void TH3LegSyncFromLineEx(const string base, const bool lite)
{
    string ln = base + "_Line";
    if(ObjectFind(0, ln) < 0) return;
    TH3Pattern p;
    if(!TH3PatternStoreGet(base, p)) return;
    if(!TH3CoordsAreLeg(p.A.time, p.A.price, p.B.time, p.B.price,
                        p.C.time, p.C.price)) return;
    datetime t1 = (datetime)ObjectGetInteger(0, ln, OBJPROP_TIME, 0);
    double   p1 = ObjectGetDouble(0, ln, OBJPROP_PRICE, 0);
    datetime t2 = (datetime)ObjectGetInteger(0, ln, OBJPROP_TIME, 1);
    double   p2 = ObjectGetDouble(0, ln, OBJPROP_PRICE, 1);
    // P-TH3-LEG-TIP: after a drag either end can be earlier in time. The tip
    // (later end) is the ladder's D; the ink keeps the click order unchanged.
    {
        datetime te, tt; double pe, pt;
        TH3LegOrderedAnchors(t1, p1, t2, p2, te, pe, tt, pt);
        t1 = te; p1 = pe; t2 = tt; p2 = pt;
    }
    uint t0 = GetTickCount();
    DrawABCDPattern(base, t1, p1, t1, p1, t1, p1, t2, p2, lite);
    uint tDraw = GetTickCount() - t0;
    t0 = GetTickCount();
    TH3RegisterPattern(base, t1, p1, t1, p1, t1, p1, t2, p2);
    uint tReg = GetTickCount() - t0;
    // P-TH3-LEG-01f: the release pass's own cost, witnessed on the flushed
    // channel — «کند» needs a number, and this is the number.
    if(tDraw + tReg >= 20)
        DrawStripDiagEmit(StringFormat("[TH3-LEG] sync base=%s draw=%ums reg=%ums lite=%d",
                                       base, tDraw, tReg, (lite ? 1 : 0)));
}

// ── P-TH3-LEG-01i (2026-11-15) — ONE LEG IS FIVE OBJECTS, ONE DRAWING ────
// The strip SERVES A DRAWING, and a foreign leg's click can name any member:
// the rings are selectable since P-TH3-LEG-01h (the press catcher that stops
// the terminal's drag-pan), while DrawKindOf answers DK_NONE for a bitmap, so
// a click that landed on a dot instead of the line was refused and nothing
// opened. One resolver, used by the strip's click owner: a FOREIGN leg's
// member reduces to its `<base>_Line`; every other name passes through
// untouched (LM_ rulers and the terminal's own drawings are not members of
// this family).
string TH3LegLineOf(const string nm)
{
    int len = StringLen(nm);
    if(len <= 5 || StringFind(nm, TH3_PATTERN_PREFIX) != 0) return nm;
    if(StringSubstr(nm, len - 5) == "_Line") return nm;   // already the body
    int cut = -1;
    if(StringSubstr(nm, len - 3) == "_H1" ||
       StringSubstr(nm, len - 3) == "_H2") cut = len - 3;
    else if(StringSubstr(nm, len - 4) == "_Mid") cut = len - 4;
    if(cut <= 0) return nm;
    string base = StringSubstr(nm, 0, cut);
    if(!LegMeasureForeign(base)) return nm;
    string ln = base + "_Line";
    return (ObjectFind(0, ln) >= 0 ? ln : nm);
}

// P-TH3-LEG-01l (2026-11-15) — THE HAND'S PIXEL NAMES THE LEG, BITMAP OR NOT.
// MEASURED on the user's screenshot: a click on a leg's dot (`…_H2`) was
// answered by the terminal's own «Bitmap Label» dialog and nothing else. The
// measure already owns the exact test — LegMeasureHitTest reads the line's two
// ends in screen pixels and answers the handles and the body within its slop —
// so the strip asks THAT and serves the line. Foreign legs only: an LM_
// ruler's own clicks keep their existing route.
string TH3LegUnderPixel(const int mx, const int my)
{
    string base = ""; int mode = 0;
    if(!LegMeasureHitTest(mx, my, base, mode)) return "";
    if(base == "" || !LegMeasureForeign(base)) return "";
    string ln = base + "_Line";
    return (ObjectFind(0, ln) >= 0 ? ln : "");
}

// The FULL pass — proof, verdict, TH3LOG row: release, abort, restore.
void TH3LegSyncFromLine(const string base) { TH3LegSyncFromLineEx(base, false); }

//+------------------------------------------------------------------+
//| P-TH3-LEG-CLICK (2026-11-15) — WHICH PATTERN A CLICK NAMES.      |
//| Ported 2026-11-21: the MT5 router carried an older inline copy   |
//| that did not know a leg's real object names. The rule is the     |
//| family's: any member name reduces to its base; a LEG has only   |
//| `_Line` (and its selectable rings) as ink; a click on the        |
//| ALREADY-active pattern is the ask for its timed caption.        |
//+------------------------------------------------------------------+
void TH3OnChartClick(const string sparam)
{
    if(StringFind(sparam, TH3_PATTERN_PREFIX) == 0)
    {
        string patternName = "";
        int suffixPos = -1;
        if(StringFind(sparam, "_Point_") > 0) suffixPos = StringFind(sparam, "_Point_");
        else if(StringFind(sparam, "_Label_") > 0) suffixPos = StringFind(sparam, "_Label_");
        else if(StringFind(sparam, "_Line_") > 0) suffixPos = StringFind(sparam, "_Line_");
        else if(StringFind(sparam, "_Target_") > 0) suffixPos = StringFind(sparam, "_Target_");
        else if(StringFind(sparam, "_Zone") > 0) suffixPos = StringFind(sparam, "_Zone");
        else
        {
            // P-TH3-LEG-CLICK: a LEG's only selectable ink is `<base>_Line`
            // (LegMeasureInk, P-TH3-LEG-01) and `_Line_` above does NOT match
            // it — no trailing underscore. The click fell through with the
            // FULL object name as the "pattern", so SetActiveABCDPattern armed
            // a base that does not exist: every real family's ladder was masked
            // and its caption plate dropped («روی لگ کلیک میکنم ... بد فرم میشه»).
            int nl = StringLen(sparam);
            if(nl > 5 && StringSubstr(sparam, nl - 5) == "_Line") suffixPos = nl - 5;
            // P-TH3-LEG-01h: the leg's three rings are SELECTABLE now (they are
            // the press catcher that stops the terminal's drag-pan), so a click
            // can name `_H1`/`_H2`/`_Mid` — they reduce to the family like any
            // other member, same defect, same fix.
            else if(nl > 3 && (StringSubstr(sparam, nl - 3) == "_H1" ||
                               StringSubstr(sparam, nl - 3) == "_H2")) suffixPos = nl - 3;
            else if(nl > 4 && StringSubstr(sparam, nl - 4) == "_Mid") suffixPos = nl - 4;
        }
        if(suffixPos > 0) patternName = StringSubstr(sparam, 0, suffixPos);
        else              patternName = sparam;
        if(suffixPos > 0 && StringSubstr(sparam, StringLen(sparam) - 5) == "_Line")
        {
            DrawStripDiagEmit("[TH3-LEG] click obj=" + sparam + " base=" + patternName);
            LegMeasureRideChart();   // P-TH3-LEG-01c: the selection face lands in THIS event
        }
        // P-TH3-INFO-13b (2026-11-15): A CLICK ON THE ACTIVE LEG IS THE ASK FOR
        // ITS READOUT. The caption is a timed visitor and
        // `SetActiveABCDPattern` returns early for the name that is ALREADY
        // active, so the second click could never bring it back — the report
        // was exactly that: «لیبل اطلاعات فقط یکبار همون اول نشون میده». The
        // family's one owner re-lights rows + plate and re-arms the visit; the
        // P-TH3-DEL4 dismiss latch still outranks it inside.
        if(patternName != "" && patternName == g_activeABCDPattern)
        {
            TH3InfoFamilySetVisible(patternName, true);
            ThrottledChartRedraw();
            return;
        }
        if(patternName != "") SetActiveABCDPattern(patternName);
        return;
    }
    // P-TH3-BANDSEL (2026-09-22): the TH3 tool's OWN objects are not a
    // deselection. Clicking the base editor band — and the click echo that
    // follows EVERY band drag's button-up — fell in here, blanked the active
    // pattern, masked its ladder and dropped its caption plate, and the next
    // band re-step redraw kept them dark: the whole ABCD read as deleted
    // («بیس مبنا که میکشم ... باعث حذف abcd میشه»). The band, its "1" tag, the
    // P6 pivot triangles and the TH3_BASE_ base overlay are the pattern's own
    // tooling — a click on any of them is a no-op here.
    if(StringFind(sparam, "TH3_") != 0) SetActiveABCDPattern("");
}

// ── P-TH3-LEG-01e (2026-11-15) — THE HOLD OWNS NOTHING BUT THE INK ──────
// While the hand is down NOTHING is derived. On the carry press the family's
// dependents LEAVE (one sweep, this event), every held move writes the line
// and its three rings (LegMeasureInk, four guarded writes), and the
// release/abort pays the ONE full pass that brings the ladder, the zones, the
// base overlay and the caption back at the committed anchors. Cost: one sweep
// + one pass per GESTURE instead of ~13 full passes per second, and nothing
// stale is ever left standing to be cleaned "a few seconds later".
static string s_th3LegSwept = "";   // the base whose dependents this gesture took

// ── P-TH3-LEG-01g (2026-11-15) — THE VIEW IS HELD FOR THE WHOLE HOLD ────
// The shared lock alone is NOT the whole answer, because two writers can undo
// it mid-gesture: another owner's `ChartViewLockRelease` (the ring menu
// closing, a card, a template reset) drops the refcount to zero and restores
// MOUSE_SCROLL, and a live chart keeps AUTOSCROLL on so every tick slides the
// view under the hand. The box measure's own recipe is exactly this pair held
// for the gesture; the leg path never had it. So a foreign leg's carry press
// RECORDS the user's auto-scroll, forces both props down, RE-ASSERTS them on
// every held move, and puts the recorded value back on the one exit pass.
static bool s_th3LegAutoWas  = true;
static bool s_th3LegViewHeld = false;

void TH3LegViewHold()
{
    if(!s_th3LegViewHeld) return;
    if((bool)ChartGetInteger(0, CHART_MOUSE_SCROLL))
        ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
    if(s_th3LegAutoWas && ChartGetInteger(0, CHART_AUTOSCROLL) != 0)
        ChartSetInteger(0, CHART_AUTOSCROLL, false);
    ChartViewLockAssert();   // the shared owner's counter stays consistent
}

void TH3LegViewLock()
{
    if(!s_th3LegViewHeld)
    {
        s_th3LegAutoWas = (ChartGetInteger(0, CHART_AUTOSCROLL) != 0);
        s_th3LegViewHeld = true;
    }
    TH3LegViewHold();
}

void TH3LegViewUnlock()
{
    if(!s_th3LegViewHeld) return;
    s_th3LegViewHeld = false;
    if(s_th3LegAutoWas && ChartGetInteger(0, CHART_AUTOSCROLL) == 0)
        ChartSetInteger(0, CHART_AUTOSCROLL, true);
}

// P-TH3-LEG-01f (2026-11-15): the sweep's own seat. The gesture layer asks
// before it pays the release pass for a hold that never moved — a still
// click sweeps nothing, so there is nothing to finish and the pattern must
// not pay a delete+rebuild for a selection.
bool TH3LegSweepOwns(const string base) { return (s_th3LegSwept == base); }

// Is a FOREIGN leg being dragged right now? Every background repaint asks this
// and stands down: the timer's caption heal would otherwise re-grow the very
// plate the sweep just took, and the forward probe would redraw the family at
// the STORE's pre-drag anchors (the leftovers the user reported).
bool TH3LegDragActive()
{
    return (s_legDragMode != 0 && s_legDragBase != "" && LegMeasureForeign(s_legDragBase));
}

// The sweep: every family member this gesture does not own LEAVES here.
// A caption ROW is masked, never deleted — a programmatic row delete arrives as
// OBJECT_DELETE with the anchors alive, which the delete handler reads as the
// hand's dismiss (P-TH3-DEL4): the caption would latch off for that pattern's
// whole life. Its PLATE is deleted (a screen plate cannot be masked), and its
// rows being dark is exactly the "ours" answer that keeps the dismiss quiet.
void TH3LegDragBegin(const string base)
{
    if(base == "") return;
    s_th3LegSwept = base;
    string pre = base + "_";
    string ovl = "TH3_BASE_" + base + "_";
    string leg = "TH3_MP_" + base + "_";
    int gone = 0, masked = 0;
    for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
    {
        string nm = ObjectName(0, i, -1, -1);
        if(StringFind(nm, pre) != 0 && StringFind(nm, ovl) != 0 &&
           StringFind(nm, leg) != 0) continue;
        // the drag's own drawing: the line and its three rings stay
        if(nm == base + "_Line" || nm == base + "_H1" ||
           nm == base + "_H2"   || nm == base + "_Mid") continue;
        if(TH3IsInfoLabelName(nm) && !TH3IsInfoPlateName(nm))
        {
            if((int)ObjectGetInteger(0, nm, OBJPROP_TIMEFRAMES) != OBJ_NO_PERIODS)
            {
                ObjectSetInteger(0, nm, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS);
                masked++;
            }
            continue;
        }
        ObjectDelete(0, nm);
        gone++;
    }
    DrawStripDiagEmit("[TH3-LEG] sweep base=" + base + " gone=" + IntegerToString(gone) +
                      " masked=" + IntegerToString(masked));
}

// P-TH3-LEG-01h (2026-11-15) — THE RING IS THE PRESS CATCHER. MT5 decides
// pan-or-drag on the PRESS itself: a press on the background starts a
// drag-pan that runs for the whole gesture, whatever the lock writes afterwards
// (the property is read at the press). A non-selectable bitmap IS background,
// and a 15px ring around a 2px line is mostly background — the chart slid under
// the hand («چارت پشتش موقع کشیدن لگ تکون میخوره»). A TH3 leg's rings are
// SELECTABLE, so the terminal's press lands on an OBJECT and never starts the
// pan; our carry owns the mouse from there. LM_ measurements keep their flags.
void TH3LegRingsCatchPress(const string base)
{
    string hn = "";
    for(int hi = 0; hi < 3; hi++)
    {
        hn = (hi == 0 ? base + "_H1" : (hi == 1 ? base + "_H2" : base + "_Mid"));
        if(ObjectFind(0, hn) < 0) continue;
        if(!(bool)ObjectGetInteger(0, hn, OBJPROP_SELECTABLE))
            ObjectSetInteger(0, hn, OBJPROP_SELECTABLE, true);
    }
}

// The release/abort pass — the ONE full re-derivation of the gesture.
void TH3LegDragFinish(const string base)
{
    TH3LegViewUnlock();                  // the view is handed back in THIS pass
    uint t0 = GetTickCount();
    TH3LegSyncFromLine(base);            // store, caption, ladder, zones, overlay
    uint tSync = GetTickCount() - t0;
    if(s_th3LegSwept != base) return;
    s_th3LegSwept = "";
    string ln = base + "_Line";
    if(ObjectFind(0, ln) < 0) return;
    // P-LOG-10: the families above were re-BORN in that pass, so the rings —
    // still carrying the drag's CREATION order — would paint under them. The
    // three handles are re-created once (the measure's own writer), which is
    // what puts them back on top of the family the pass just built.
    ObjectDelete(0, base + "_H1");
    ObjectDelete(0, base + "_H2");
    ObjectDelete(0, base + "_Mid");
    datetime t1 = (datetime)ObjectGetInteger(0, ln, OBJPROP_TIME, 0);
    double   p1 = ObjectGetDouble(0, ln, OBJPROP_PRICE, 0);
    datetime t2 = (datetime)ObjectGetInteger(0, ln, OBJPROP_TIME, 1);
    double   p2 = ObjectGetDouble(0, ln, OBJPROP_PRICE, 1);
    LegMeasureInk(base, t1, p1, t2, p2, LegInkFor(t1, p1, t2, p2), false);   // P-TH3-LEG-02: the shared time-ordered rule
    // P-TH3-LEG-01f: a re-drag follows only if this leg already OWNS the chart's
    // anchor (the measure's DragEnd rule) — dragging an old leg must not steal
    // the LAST OBJECT seat from a newer drawing.
    CalcAnchorFollow(base, LegReadAnchor(t1, t2));
    DrawStripDiagEmit(StringFormat("[TH3-LEG] finish base=%s sync=%ums total=%ums",
                                   base, tSync, GetTickCount() - t0));
}

#endif // TH3_LEG_FOREIGN_MQH
