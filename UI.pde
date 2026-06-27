// Hybrid UI for the Processing port.
//
// Numeric inputs (Size / N / τ / λ / Zoom / Line Weight / Star Size) use
// our own DragSlider class — see DragSlider.pde. ControlP5's Slider /
// Numberbox drag UX was unintuitive enough that we replaced it with a
// custom widget. Everything else (buttons, toggles, the Graph Type and
// Rosone Type dropdowns) still uses ControlP5, theme-recolored to match
// the rest of the panel (see applyPanelTheme + drawWidgetBorders +
// drawDropdownChrome below).
//
// Layout: a single right-hand control column (RIGHT_PANEL_W wide) split
// into two stacked cards, each with inset gray "sub-boxes" that group
// related sliders together:
//
//   • "Graphical Encoding"
//       Graph Type dropdown
//       Inner box 1 — size sliders for the active graph type
//                     (Size / Layers + Points per Layer / Number of Points,
//                      visibility driven by syncUIFromApp())
//       Clear Graph button
//       Export Graph JSON / Export Graph SVG (side-by-side)
//       Import Graph JSON
//
//   • "Generated Pattern"
//       Type of Shape label + Rosone Type dropdown
//       Inner box 2 — τ + λ shape sliders (with (i) tooltip icons)
//       Show Packing / Show Tiling toggles (side-by-side)
//       Inner box 3 — Zoom + Line Weight + Star Size view-only sliders
//       Export Pattern SVG
//       Export Full SVG (packing + tiling + pattern)
//
// The whole panel is repainted from scratch every draw() — see the
// numbered draw passes in PortolanEngineV3.draw(). buildUI() runs once
// in setup() and stashes every DragSlider in the `sliders` map so the
// main sketch can dispatch mouse + draw events into them.

import java.io.File;
import java.io.FileReader;
import java.io.BufferedReader;
import java.io.FileNotFoundException;

// ControlP5 widget names (must match across buildUI / controlEvent / sync).
final String W_GRAPH_TYPE  = "graphType";
final String W_TRI_SIZE    = "triSize";
final String W_KING_SIZE   = "kingSize";
final String W_SPI_LAYERS  = "spiderLayers";
final String W_SPI_POINTS  = "spiderPoints";
final String W_RAND_PTS    = "randomPoints";
final String W_ROSONE_TYPE = "rosoneType";
final String W_CLEAR       = "clearGraph";
final String W_EXP_JSON    = "exportGraphJson";
final String W_EXP_GSVG    = "exportGraphSvg";
final String W_IMP_JSON    = "importGraphJson";

final String W_TAU        = "tau";          // slider label: "Star Size"   (Card 2, box 3)
final String W_INNER_TAU  = "innerTau";      // slider label: "τ"            (Card 2, box 2 — inner-circle radius)
final String W_LAMBDA     = "lambda";        // slider label: "λ"            (Card 2, box 2 — star-tip sharpness)
final String W_ZOOM       = "rightZoom";
final String W_LINE_SCALE = "lineScale";
final String W_SHOW_PACK  = "showPacking";
final String W_SHOW_TILE  = "showTiling";
final String W_EXP_PAT    = "exportPatternSvg";
final String W_EXP_FULL   = "exportFullSvg";

// Dark text color for widget captions so they're legible on the light
// grey panel background. ControlP5's default caption color is white.
final int UI_LABEL_COLOR = 0xff222222;

// ===== Right-panel "soft gray" theme for ControlP5 widgets =====
// ControlP5 ships with a dark-blue default theme. We override these on
// every controller after buildUI so buttons / toggles / dropdowns blend
// into the cream control column instead of jumping out as bright blue.
//
// All colors are 0xAARRGGBB; alpha is left at FF for solid fills.
final int THEME_BTN_BG       = 0xfff0f0f0; // button base fill (slightly darker than panel 247)
final int THEME_BTN_HOVER    = 0xffe0e0e0; // mouse-over
final int THEME_BTN_PRESSED  = 0xffc8c8c8; // active (clicked)
final int THEME_BTN_LABEL    = 0xff323232; // text on buttons / dropdowns / toggles

// Dropdowns. The bar AND the expanded option list both use the same
// "background" color in ControlP5 — there's no separate item-bg API —
// so we pick a light gray that:
//   • is darker than the card fill (255) so the bar reads as a chip, and
//   • is darker than the inner sub-box (243) so the option list still
//     stands out when it expands over a sub-box.
final int THEME_DD_BG        = 0xffe8e8e8; // bar + list items idle
final int THEME_DD_HOVER     = 0xffd6d6d6; // hovered list item / hovered bar
final int THEME_DD_ACTIVE    = 0xffbfbfbf; // selected list item highlight

// Toggle colors are baked into CheckToggle.pde now (cp5's Toggle was
// replaced by our own widget — see CheckToggle's class comment).
// These constants are kept as a single reference point in case the
// rest of the UI ever wants to color-match the toggle palette.
final int THEME_TOG_OFF      = 0xffffffff; // toggle empty box (unchecked)
final int THEME_TOG_HOVER    = 0xff8e8e8e; // toggle box border on hover
final int THEME_TOG_ON       = 0xff5a5a5a; // toggle filled (checked)

// Border color used by drawWidgetBorders() to outline buttons + toggles.
final int THEME_BORDER       = 0xffcfcfcf;

// Labels shown in the "Graph Type" dropdown. Order must match the indices
// used by PortolanApp.setGraph()/graphKind (0=triangular, 1=king, 2=spider,
// 3=random). Stored as a field so controlEvent() can look up the current
// selection's display name when refreshing the dropdown's bar caption.
final String[] GRAPH_TYPE_LABELS = {
  "Triangular Grid Graph",
  "King's Graph",
  "Triangulated Spider Graph",
  "Random Delaunay Triangulation"
};

// Labels for the "Rosone Type" dropdown. Index → PortolanApp.rosoneKind.
// 0 = "Rosone 1" — chord-based {N/skip} star polygon per cell.
// 1 = "Rosone 2" — per-cell rosette with outer circle, lens petals, nested
//                  rings (full geometry — no gap to the polygon edges).
// 2 = "Rosone 3" — gothic per-cell rosette inscribed in a smaller circle,
//                  paired with a separate gap-filler that draws the cyclic
//                  polygon outlines as the irregular network around them.
// 3 = "Rosone 4" — N kite/rhombus cells fanning out from the cell's center
//                  (rhombus tessellation; true rhombi when q is a regular
//                  N-gon), bounded by the polygon outline.
final String[] ROSONE_TYPE_LABELS = {
  "Rosone 1",
  "Rosone 2",
  "Rosone 3",
  "Rosone 4"
};

// ===== Layout constants (referenced by PortolanEngineV3.pde's card-drawing) =====
// The right column is 340px wide. Each card is inset 12px on each side.
final int UI_CARD_X  = CANVAS_W + 12;
final int UI_CARD_W  = RIGHT_PANEL_W - 24;       // 316
final int UI_ENC_Y1  = BANNER_H + 12;            // top of "Graphical Encoding" card (sits below the banner)
final int UI_ENC_H   = 320;                      // holds Graph Type + size-slider sub-box + Clear + Export row + Import (taller after bumping inner-box top pad 14→20)
final int UI_ENC_Y2  = UI_ENC_Y1 + UI_ENC_H;     // bottom (start of gap before Card 2)
// Card 2 used to hold a "Type of Shape" dropdown above Box 2; that
// dropdown is gone (Rosone 4 is the only motif now), saving 50 px
// (16 label + 24 bar + 10 gap). UI_DEC_H is therefore 442, not 492.
final int UI_DEC_H   = 442;                      // (τ+λ) sub-box + Show row + (Zoom+Line Weight+Star Size) sub-box + 2 export buttons

// Inner padding inside each card (text/widgets kept off the rounded border).
final int UI_CARD_PAD_X = 14;
final int UI_CARD_PAD_Y_TOP = 40; // leaves room for the title bar + separator

// Inner sub-boxes (visual grouping of related sliders inside a card). They
// sit slightly inset from the card edge and are painted by
// drawPanelInnerBox() in PortolanEngineV3.pde, BEFORE the sliders so the
// sliders render on top. Coordinates are absolute window coords — same
// system the cards use.
final int UI_BOX_INSET = 8;
final int UI_BOX_X = UI_CARD_X + UI_BOX_INSET;
final int UI_BOX_W = UI_CARD_W - UI_BOX_INSET * 2;

// Inner-box Y positions are derived from the card layout (UI_ENC_Y1,
// UI_ENC_Y2, UI_CARD_PAD_Y_TOP) so they automatically follow when the
// banner shifts the cards down.
//
// Inner-box heights are derived from the slider stack inside them:
//   2-slider boxes (Box 1, Box 2): 20 (top pad) + 38 + 10 + 38 + 8 (bottom pad) = 114
//   3-slider box (Box 3):          20 (top pad) + 38 + 10 + 38 + 10 + 38 + 8   = 162
//
// The 20 px top pad is intentionally much larger than the 8 px bottom pad
// so the slider captions sit visually centered-low inside the gray box,
// matching the wireframe's vertical rhythm.
//
// Box 1: graph-size sliders inside Card 1 (Layers / Points per Layer / Size / N).
final int UI_BOX1_Y = UI_ENC_Y1 + UI_CARD_PAD_Y_TOP + 16 + 24 + 10;     // label(16) + dropdown bar(24) + gap(10)
final int UI_BOX1_H = 114;

// Box 2: τ + λ inside Card 2. Sits directly at the top of Card 2's
// content area now that the Type-of-Shape label + Rosone Type dropdown
// have been removed.
final int UI_BOX2_Y = UI_ENC_Y2 + 12 + UI_CARD_PAD_Y_TOP;
final int UI_BOX2_H = 114;

// Box 3: Zoom + Line Weight + Star Size inside Card 2 (below the Show toggles).
// Offset from Box 2: BOX2_H + 10 (gap) + 28 (toggle row) + 10 (gap).
final int UI_BOX3_Y = UI_BOX2_Y + UI_BOX2_H + 10 + 28 + 10;
final int UI_BOX3_H = 162;

// All DragSliders live here so PortolanEngineV3.pde can iterate them for
// drawing and mouse dispatch, and syncUIFromApp() can toggle visibility.
HashMap<String, DragSlider> sliders = new HashMap<String, DragSlider>();

// Create a DragSlider, register it in `sliders`, and return it for chaining.
DragSlider addSlider(String name, int x, int y, int w,
                     float min, float max, float value,
                     int decimals, boolean integerSnap, String label) {
  DragSlider s = new DragSlider(name, x, y, w, 22,
    min, max, value, decimals, integerSnap, label);
  sliders.put(name, s);
  return s;
}

// All CheckToggles live here (sibling of `sliders`). Replaces what used
// to be a pair of ControlP5 Toggles — see CheckToggle.pde for the
// reasoning. Drawn / dispatched in lockstep with DragSlider.
HashMap<String, CheckToggle> toggles = new HashMap<String, CheckToggle>();

// Create a CheckToggle and register it. The size is fixed at 18 px to
// match the surrounding UI scale (slider thumb diameter is 16 px).
CheckToggle addToggle(String name, int x, int y, boolean value, String label) {
  CheckToggle t = new CheckToggle(name, x, y, 18, value, label);
  toggles.put(name, t);
  return t;
}

// Render every visible toggle. Called by PortolanEngineV3.draw() after
// the card chrome and before cp5.draw() so an expanded dropdown still
// paints over the toggle row when it overlaps.
void drawToggles(PApplet p) {
  for (CheckToggle t : toggles.values()) t.draw(p);
}

// Mouse-press dispatch for toggles. Returns true iff a toggle consumed
// the click (and its value flipped); the caller should redraw and
// return immediately so the click doesn't reach sliders / canvas.
boolean togglesMousePressed(float mx, float my) {
  for (CheckToggle t : toggles.values()) {
    if (t.press(mx, my)) {
      onToggleChange(t.name, t.value);
      return true;
    }
  }
  return false;
}

// Refresh hover state on every toggle and return true if anything
// changed. Used by mouseMoved() in PortolanEngineV3.pde to trigger a
// redraw when the user enters/leaves a box (noLoop() mode).
boolean togglesMouseMoved(float mx, float my) {
  boolean changed = false;
  for (CheckToggle t : toggles.values()) {
    if (t.updateHover(mx, my)) changed = true;
  }
  return changed;
}

// Single dispatcher for CheckToggle value changes. Mirrors the cp5
// controlEvent() branches that used to handle W_SHOW_PACK / W_SHOW_TILE.
void onToggleChange(String name, boolean value) {
  if (app == null) return;
  if (name.equals(W_SHOW_PACK)) {
    app.shPack = value;
  } else if (name.equals(W_SHOW_TILE)) {
    app.shTile = value;
  }
  redraw();
}

void styleCaption(Controller c) {
  if (c == null) return;
  c.getCaptionLabel()
    .align(ControlP5.LEFT, ControlP5.TOP_OUTSIDE)
    .setPaddingX(0)
    .setColor(UI_LABEL_COLOR);
}

void buildUI(ControlP5 cp, PortolanApp a) {
  int btnH = 26;

  int colX = UI_CARD_X + UI_CARD_PAD_X;
  int colW = UI_CARD_W - UI_CARD_PAD_X * 2;
  int btnGap = 4;
  int halfBtnW = (colW - btnGap) / 2;

  // Slider geometry: each row is 16px caption (holds label + (i) icon
  // baseline) + 22px track = 38px. Inner-box paddings are 8 top/bottom
  // and 10 between rows. Keep these in sync with the BOX*_H constants
  // above.
  int sliderRowH   = 38;
  int sliderRowGap = 10;

  // ===================================================================
  // Card 1 — "Graphical Encoding"
  // ===================================================================
  int y = UI_ENC_Y1 + UI_CARD_PAD_Y_TOP;       // 52

  // Static label for the dropdown (ControlP5 Label renders as text only).
  cp.addLabel("lbl_graphType")
    .setText("Graph Type")
    .setPosition(colX, y)
    .setColorValue(UI_LABEL_COLOR);
  y += 16;                                     // 68

  java.util.List<String> graphItems = java.util.Arrays.asList(GRAPH_TYPE_LABELS);
  cp.addScrollableList(W_GRAPH_TYPE)
    .setPosition(colX, y)
    .setSize(colW, 24 + 22 * GRAPH_TYPE_LABELS.length)
    .setBarHeight(24)
    .setItemHeight(22)
    .addItems(graphItems)
    .setType(ControlP5.LIST)
    .setOpen(false)
    .close()
    .setValue(a.graphKind);
  // ScrollableList uses the caption label as the text shown on the collapsed
  // bar, not the selected item. Seed it with the initial graph-type name;
  // controlEvent() updates it whenever the user picks a new option.
  setGraphTypeBarLabel(cp, a.graphKind);
  y += 24 + 10;                                // 102 — top of inner box 1

  // Inner box 1 — graph-size sliders. Only one (or one pair, for spider)
  // is visible at a time; syncUIFromApp() toggles `visible` based on
  // graphKind. The box reserves space for two rows so the layout doesn't
  // shift when switching between graph types.
  //
  // setLiveUpdate(false): changing graph topology runs mesh.recompute()
  // (CDT + circle packing, which iterates up to 2000 times). We don't
  // want to pay that cost on every pixel of drag, so these commit only on
  // release. The number readout still updates live during drag.
  int innerY = y + 20;                         // top inner pad 20 — pushes the slider captions well clear of the gray box's top edge
  addSlider(W_TRI_SIZE,   colX, innerY, colW, 5, 15,  a.triSz, 0, true, "Size").setLiveUpdate(false);
  addSlider(W_KING_SIZE,  colX, innerY, colW, 5, 12,  a.kSz,   0, true, "Size").setLiveUpdate(false);
  addSlider(W_SPI_LAYERS, colX, innerY, colW, 3, 8,   a.sLay,  0, true, "Layers").setLiveUpdate(false);
  addSlider(W_RAND_PTS,   colX, innerY, colW, 10, 100, a.rN,   0, true, "Number of Points").setLiveUpdate(false);
  addSlider(W_SPI_POINTS, colX, innerY + sliderRowH + sliderRowGap, colW, 8, 20, a.sPt, 0, true, "Points per Layer").setLiveUpdate(false);
  y += UI_BOX1_H;                              // bottom of inner box 1
  y += 10;                                     // gap below box

  // Buttons: Clear (full width), Export JSON | Export SVG (side by side),
  // Import JSON (full width).
  cp.addButton(W_CLEAR).setPosition(colX, y).setSize(colW, btnH).setCaptionLabel("Clear Graph");
  y += btnH + 8;                               // 248
  cp.addButton(W_EXP_JSON).setPosition(colX, y).setSize(halfBtnW, btnH).setCaptionLabel("Export Graph JSON");
  cp.addButton(W_EXP_GSVG).setPosition(colX + halfBtnW + btnGap, y).setSize(halfBtnW, btnH).setCaptionLabel("Export Graph SVG");
  y += btnH + 8;                               // 282
  cp.addButton(W_IMP_JSON).setPosition(colX, y).setSize(colW, btnH).setCaptionLabel("Import Graph JSON");

  // ===================================================================
  // Card 2 — "Generated Pattern"
  // ===================================================================
  //
  // Card 2 used to start with a "Type of Shape" label + Rosone Type
  // dropdown for picking between Rosones 1/2/3/4. Now that Rosone 4 is
  // the only motif we ship, both have been removed and Box 2 sits
  // directly at the top of the card. To re-enable the chooser, restore
  // the label + addScrollableList(W_ROSONE_TYPE) block here, bump
  // UI_DEC_H + WINDOW_H + UI_BOX2_Y back by 50 px, and flip
  // PortolanApp.drawCurrentRosone back to a rosoneKind switch.
  y = UI_ENC_Y2 + 12 + UI_CARD_PAD_Y_TOP;      // top of inner box 2

  // Inner box 2 — pattern-shape sliders (τ, λ).
  // τ (innerTau) = inner-circle radius / packing-circle radius — drives
  //                each rosone's inner ring (clamped to stay inside the
  //                outer rosette at draw time).
  // λ (lambda)   = star-tip sharpness (chord skip / cell apex pull).
  innerY = y + 20;
  addSlider(W_INNER_TAU, colX, innerY, colW, 0.1f, 0.9f, a.innerTau, 2, false, "τ")
    .setTooltip("τ — inner-circle radius as a fraction of\nthe packing-circle radius. Drives each\nrosone's inner ring; clamped to stay\ninside the outer rosette.");
  addSlider(W_LAMBDA, colX, innerY + sliderRowH + sliderRowGap, colW, 0.3f, 0.5f, a.lambda, 2, false, "λ")
    .setTooltip("λ — star-tip sharpness. Higher values\nproduce sharper points; lower values\nproduce blunter, fuller shapes.");
  y += UI_BOX2_H;
  y += 10;                                     // gap below box

  // Show Packing / Show Tiling — side-by-side CUSTOM toggles. Built
  // with CheckToggle (see CheckToggle.pde) instead of cp5.Toggle because
  // cp5's hit detection cross-triggered the adjacent toggle in this
  // layout — clicking on Tile would fire Pack's callback. CheckToggle's
  // hit box is the painted 18x18 square only, so the two boxes are
  // strictly independent regardless of label width or spacing.
  int toggleColW = colW / 2;
  addToggle(W_SHOW_PACK, colX, y, a.shPack, "Show Packing");
  addToggle(W_SHOW_TILE, colX + toggleColW, y, a.shTile, "Show Tiling");
  y += 28;                                     // 562
  y += 10;                                     // 572 — top of inner box 3

  // Inner box 3 — view-only adjustments. None of these change the pattern
  // geometry, only how it's drawn.
  //   Zoom        — matrix scale around the right-canvas center.
  //   Line Weight — multiplier on every rosone stroke weight.
  //   Star Size   = outer-rosette radius / packing-circle radius (old "tau").
  innerY = y + 20;
  addSlider(W_ZOOM,       colX, innerY,                                       colW, 0.5f, 5.0f, a.rightZoom, 2, false, "Zoom");
  addSlider(W_LINE_SCALE, colX, innerY + sliderRowH + sliderRowGap,           colW, 0.2f, 2.0f, a.lineScale, 2, false, "Line Weight");
  addSlider(W_TAU,        colX, innerY + (sliderRowH + sliderRowGap) * 2,     colW, 0.4f, 1.2f, a.tau,       2, false, "Star Size");
  y += UI_BOX3_H;
  y += 10;                                     // gap below box

  cp.addButton(W_EXP_PAT) .setPosition(colX, y).setSize(colW, btnH).setCaptionLabel("Export Pattern SVG");
  y += btnH + 8;                               // 766
  cp.addButton(W_EXP_FULL).setPosition(colX, y).setSize(colW, btnH).setCaptionLabel("Export Full - Packing + Tiling + Pattern SVG");

  // Keep the Graph Type dropdown's expanded list on top of every other
  // widget. ControlP5 renders in add order so later additions otherwise
  // paint above it, which would let the buttons below hide its options
  // when it expands.
  Controller gt = cp.getController(W_GRAPH_TYPE);
  if (gt != null) gt.bringToFront();

  // ControlP5's Label class force-uppercases caption/value text by default
  // (the `toUpperCase` flag defaults to true), which is why widgets render
  // as "CLEAR GRAPH" even though the source string is "Clear Graph". Walk
  // every controller built so far and disable that flag on both the
  // caption (button text, dropdown bar text, toggle text) and the value
  // (numeric value labels, dropdown item rows). Done in one sweep at the
  // end of buildUI so individual addButton / addToggle / addScrollableList
  // calls above can stay readable.
  disableUppercaseLabels(cp);
}

// Walk every ControlP5 controller built so far and recolor it with the
// "soft gray" theme defined above. Called once from setup() after
// buildUI(). Runs after the existing disableUppercaseLabels() pass so we
// don't have to touch label casing here.
void applyPanelTheme(ControlP5 cp) {
  if (cp == null) return;
  for (controlP5.ControllerInterface<?> ci : cp.getAll()) {
    if (!(ci instanceof Controller)) continue;
    Controller<?> c = (Controller<?>) ci;

    if (c instanceof ScrollableList) {
      // Dropdowns: the bar uses Background; expanded list items use
      // Background for idle and Foreground for hover. Active is the
      // currently-selected item's highlight.
      c.setColorBackground(THEME_DD_BG);
      c.setColorForeground(THEME_DD_HOVER);
      c.setColorActive(THEME_DD_ACTIVE);
    } else if (c instanceof Button) {
      c.setColorBackground(THEME_BTN_BG);
      c.setColorForeground(THEME_BTN_HOVER);
      c.setColorActive(THEME_BTN_PRESSED);
    }

    // Caption + value labels — applies to every controller type.
    if (c.getCaptionLabel() != null) c.getCaptionLabel().setColor(THEME_BTN_LABEL);
    if (c.getValueLabel() != null)   c.getValueLabel().setColor(THEME_BTN_LABEL);
  }
}

// Painted by PortolanEngineV3.draw() AFTER cp5.draw(). Draws a 1 px
// outline around every Button so it reads as an outlined chip against
// the panel, matching the wireframe. (Toggles paint their own border
// from CheckToggle.draw() — see CheckToggle.pde.)
void drawWidgetBorders(PApplet p) {
  if (cp5 == null) return;
  p.noFill();
  p.stroke(THEME_BORDER);
  p.strokeWeight(1);
  for (controlP5.ControllerInterface<?> ci : cp5.getAll()) {
    if (!(ci instanceof Controller)) continue;
    Controller<?> c = (Controller<?>) ci;
    if (!(c instanceof Button)) continue;
    float bx = c.getPosition()[0];
    float by = c.getPosition()[1];
    float bw = c.getWidth();
    float bh = c.getHeight();
    // Inset by 0.5 so the 1 px stroke lands cleanly on integer pixels
    // (otherwise Processing's anti-aliasing renders it as a grayish 2 px
    // band when pixelDensity is 2).
    p.rect(bx + 0.5f, by + 0.5f, bw - 1, bh - 1, 2);
  }
  p.noStroke();
}

// Painted by PortolanEngineV3.draw() AFTER cp5.draw(). Adds two pieces
// of chrome that ControlP5's ScrollableList doesn't render itself:
//   1. A 1 px outline around the dropdown bar (and around the expanded
//      list area when it's open), matching the button outlines.
//   2. A small chevron (▾) at the right edge of the bar so the user can
//      see at a glance that the widget is a dropdown.
//
// Drawn AFTER cp5 so neither the outline nor the chevron get clobbered
// by ControlP5's own rendering on the next pass.
void drawDropdownChrome(PApplet p) {
  if (cp5 == null) return;
  for (controlP5.ControllerInterface<?> ci : cp5.getAll()) {
    if (!(ci instanceof ScrollableList)) continue;
    ScrollableList sl = (ScrollableList) ci;
    float bx = sl.getPosition()[0];
    float by = sl.getPosition()[1];
    float bw = sl.getWidth();
    float barH = sl.getBarHeight();
    // getHeight() returns the configured total (bar + N items). When the
    // list is collapsed, only the bar is visible, so we outline just
    // that. When expanded, we outline the full bar + items area.
    float outlineH = sl.isOpen() ? sl.getHeight() : barH;

    // ControlP5's ScrollableList paints its own caret/triangle on the
    // right side of the bar — leaving us with two arrows once the
    // custom chevron is drawn below. Cover that built-in caret with a
    // bar-colored rectangle so only our chevron shows. The rect lives
    // INSIDE the border outline (1 px inset top/right/bottom) so it
    // doesn't smudge the outline we draw next.
    float coverW = 22;
    p.noStroke();
    p.fill(THEME_DD_BG);
    p.rect(bx + bw - coverW - 1, by + 1, coverW, barH - 2);

    p.noFill();
    p.stroke(THEME_BORDER);
    p.strokeWeight(1);
    p.rect(bx + 0.5f, by + 0.5f, bw - 1, outlineH - 1, 2);

    // Chevron — two short strokes forming a downward V on the right
    // side of the bar. Sized 8 px wide × 4 px tall.
    float aw = 8, ah = 4;
    float ax = bx + bw - aw - 10;          // 10 px right inset
    float ay = by + (barH - ah) / 2.0f;    // vertically centered in bar
    p.stroke(THEME_BTN_LABEL);
    p.strokeWeight(1.5f);
    p.noFill();
    p.line(ax, ay, ax + aw / 2.0f, ay + ah);
    p.line(ax + aw / 2.0f, ay + ah, ax + aw, ay);

    // Small separator line between the bar and the option list when the
    // list is open — gives the items their own visual ceiling.
    if (sl.isOpen()) {
      p.stroke(THEME_BORDER);
      p.strokeWeight(1);
      p.line(bx + 1, by + barH, bx + bw - 1, by + barH);
    }
  }
  p.noStroke();
}

void disableUppercaseLabels(ControlP5 cp) {
  if (cp == null) return;
  for (controlP5.ControllerInterface<?> ci : cp.getAll()) {
    if (!(ci instanceof Controller)) continue;
    Controller<?> c = (Controller<?>) ci;
    if (c.getCaptionLabel() != null) c.getCaptionLabel().toUpperCase(false);
    if (c.getValueLabel() != null) c.getValueLabel().toUpperCase(false);
  }
}

// Update the collapsed dropdown bar so it reads the currently selected
// graph type's display name instead of ControlP5's default caption.
void setGraphTypeBarLabel(ControlP5 cp, int idx) {
  if (cp == null) return;
  Controller c = cp.getController(W_GRAPH_TYPE);
  if (c == null) return;
  int safe = constrain(idx, 0, GRAPH_TYPE_LABELS.length - 1);
  c.setCaptionLabel(GRAPH_TYPE_LABELS[safe]);
}

// Same idea as setGraphTypeBarLabel but for the Rosone Type dropdown.
// Dormant — the Rosone Type dropdown was removed when Rosone 4 became
// the only shipping motif, so cp.getController(W_ROSONE_TYPE) always
// returns null today and this function no-ops. Kept here so re-adding
// the dropdown later is a single-file change.
void setRosoneTypeBarLabel(ControlP5 cp, int idx) {
  if (cp == null) return;
  Controller c = cp.getController(W_ROSONE_TYPE);
  if (c == null) return;
  int safe = constrain(idx, 0, ROSONE_TYPE_LABELS.length - 1);
  c.setCaptionLabel(ROSONE_TYPE_LABELS[safe]);
}

// Adjust slider visibility based on the current graph kind.
void syncUIFromApp(ControlP5 cp, PortolanApp a) {
  setSliderVisible(W_TRI_SIZE,   a.graphKind == 0);
  setSliderVisible(W_KING_SIZE,  a.graphKind == 1);
  setSliderVisible(W_SPI_LAYERS, a.graphKind == 2);
  setSliderVisible(W_SPI_POINTS, a.graphKind == 2);
  setSliderVisible(W_RAND_PTS,   a.graphKind == 3);
}

void setSliderVisible(String name, boolean visible) {
  DragSlider s = sliders.get(name);
  if (s != null) s.visible = visible;
}

// Route a DragSlider value change to the app. Mirrors what the old
// numberbox branch of controlEvent() used to do — when the slider name
// affects graph topology we call app.setGraph() so the mesh is regenerated.
void onSliderChange(DragSlider s) {
  if (app == null) return;
  String n = s.name;
  float v = s.value;
  if (n.equals(W_TRI_SIZE))        { app.triSz = (int) v; if (app.graphKind == 0) app.setGraph(0); }
  else if (n.equals(W_KING_SIZE))  { app.kSz   = (int) v; if (app.graphKind == 1) app.setGraph(1); }
  else if (n.equals(W_SPI_LAYERS)) { app.sLay  = (int) v; if (app.graphKind == 2) app.setGraph(2); }
  else if (n.equals(W_SPI_POINTS)) { app.sPt   = (int) v; if (app.graphKind == 2) app.setGraph(2); }
  else if (n.equals(W_RAND_PTS))   { app.rN    = (int) v; if (app.graphKind == 3) app.setGraph(3); }
  else if (n.equals(W_TAU))        { app.tau      = v; }
  else if (n.equals(W_INNER_TAU))  { app.innerTau = v; }
  else if (n.equals(W_LAMBDA))     { app.lambda   = v; }
  else if (n.equals(W_ZOOM))       { app.rightZoom = v; }
  else if (n.equals(W_LINE_SCALE)) { app.lineScale = v; }
}

// True when the Graph Type dropdown is currently expanded. We suppress
// slider hit-testing in that case so clicks on the dropdown's list items
// don't also drag a slider underneath. (The Rosone Type dropdown used to
// be checked here too; it was removed when Rosone 4 became the only motif.)
boolean isDropdownOpen() {
  if (cp5 == null) return false;
  return isScrollableListOpen(W_GRAPH_TYPE);
}

boolean isScrollableListOpen(String name) {
  Controller c = cp5.getController(name);
  return (c instanceof ScrollableList) && ((ScrollableList) c).isOpen();
}

// Forward mouse events to any DragSlider that wants them. Returns true if
// a slider consumed the event (in which case PortolanApp should NOT see it).
//
// Live-update sliders (τ, λ) fire onSliderChange on every press/drag so the
// pattern redraws continuously. Deferred sliders (the size sliders) skip
// those callbacks and only fire onSliderChange on release — the number in
// the caption still updates live because drag() mutates `value` directly.
boolean slidersMousePressed(float mx, float my) {
  if (isDropdownOpen()) return false;
  for (DragSlider s : sliders.values()) {
    if (s.press(mx, my)) {
      if (s.liveUpdate) onSliderChange(s);
      return true;
    }
  }
  return false;
}

boolean slidersMouseDragged(float mx, float my) {
  boolean any = false;
  for (DragSlider s : sliders.values()) {
    if (s.drag(mx, my)) {
      if (s.liveUpdate) onSliderChange(s);
      any = true;
    }
  }
  return any;
}

boolean slidersMouseReleased() {
  boolean any = false;
  for (DragSlider s : sliders.values()) {
    // Capture whether this slider was dragging *before* release() resets it,
    // so we know to fire a deferred commit.
    boolean wasDragging = s.dragging;
    if (s.release()) {
      any = true;
      if (!s.liveUpdate && wasDragging) onSliderChange(s);
    }
  }
  return any;
}

void drawSliders(PApplet p) {
  for (DragSlider s : sliders.values()) s.draw(p);
}

// Tooltip pass — runs AFTER cp5.draw() in PortolanEngineV3.draw() so the
// hover-bubble paints on top of every other widget instead of being
// hidden underneath neighbouring sliders/buttons. Each DragSlider tracks
// its own (i) icon hit area; only the slider whose icon is hovered emits
// a tooltip.
void drawSliderTooltips(PApplet p) {
  for (DragSlider s : sliders.values()) s.drawTooltipIfHover(p);
}

// Pending-graph-export flags so SVG/JSON file dialogs run asynchronously
// without blocking ControlP5 event dispatch.
String pendingSvgExport = null; // "pattern", "full", or "graph"
boolean pendingJsonExport = false;

// Set true while applyLoadedStateToUi() is pushing values into ControlP5
// widgets during a JSON import. ControlP5's setValue fires controlEvent
// synchronously, and W_GRAPH_TYPE's handler regenerates the mesh from
// scratch — which would wipe the points + constraints we just loaded.
// Guarding controlEvent with this flag lets us reuse the same
// dropdown/toggle setters without disabling the user's interactions.
boolean suppressControlEvents = false;

// Single dispatcher for all ControlP5 events.
void controlEvent(ControlEvent ce) {
  if (app == null) return;
  if (suppressControlEvents) return;
  String n = ce.getName();
  if (n == null) return;

  if (n.equals(W_GRAPH_TYPE)) {
    int idx = (int) ce.getValue();
    app.graphKind = constrain(idx, 0, GRAPH_TYPE_LABELS.length - 1);
    setGraphTypeBarLabel(cp5, app.graphKind);
    // Collapse the list immediately after a selection. ControlP5's
    // ScrollableList keeps the list open after a click by default, which
    // leaves it obscuring the sliders below.
    Controller gt = cp5.getController(W_GRAPH_TYPE);
    if (gt instanceof ScrollableList) ((ScrollableList) gt).close();
    syncUIFromApp(cp5, app);
    app.setGraph(app.graphKind);
  } else if (n.equals(W_CLEAR)) {
    app.reset();
  } else if (n.equals(W_EXP_JSON)) {
    pendingJsonExport = true;
  } else if (n.equals(W_EXP_GSVG)) {
    pendingSvgExport = "graph";
  } else if (n.equals(W_IMP_JSON)) {
    selectInput("Load graph JSON", "loadGraphFileSelected");
  } else if (n.equals(W_EXP_PAT)) {
    pendingSvgExport = "pattern";
  } else if (n.equals(W_EXP_FULL)) {
    pendingSvgExport = "full";
  } else {
    return;
  }
  redraw();

  // File dialogs must run after we've returned from the ControlP5 event.
  if (pendingJsonExport) {
    pendingJsonExport = false;
    selectOutput("Save graph as JSON", "saveGraphJsonSelected");
  }
  if (pendingSvgExport != null) {
    String kind = pendingSvgExport;
    pendingSvgExport = null;
    selectOutput("Save " + kind + " as SVG", "saveSvgSelected_" + kind);
  }
}

// ===== File-dialog callbacks (must be top-level) =====

void loadGraphFileSelected(File f) {
  if (f == null || app == null) return;
  try {
    StringBuilder sb = new StringBuilder();
    BufferedReader br = new BufferedReader(new FileReader(f));
    String line;
    while ((line = br.readLine()) != null) sb.append(line).append('\n');
    br.close();
    loadGraphFromJson(app, sb.toString());
    redraw();
  } catch (Exception e) {
    println("[UI] loadGraph failed: " + e.getMessage());
    e.printStackTrace();
  }
}

void saveGraphJsonSelected(File f) {
  if (f == null || app == null) return;
  String path = f.getAbsolutePath();
  if (!path.toLowerCase().endsWith(".json")) path += ".json";
  saveStrings(path, new String[] { graphToJson(app) });
  println("[UI] graph JSON saved: " + path);
}

void saveSvgSelected_pattern(File f) { saveSvgFile(f, "pattern"); }
void saveSvgSelected_full(File f)    { saveSvgFile(f, "full"); }
void saveSvgSelected_graph(File f)   { saveSvgFile(f, "graph"); }

void saveSvgFile(File f, String kind) {
  if (f == null || app == null) return;
  String path = f.getAbsolutePath();
  if (!path.toLowerCase().endsWith(".svg")) path += ".svg";
  String svg;
  if (kind.equals("graph"))        svg = graphToSvg(app);
  else if (kind.equals("pattern")) svg = patternToSvg(app, false);
  else                             svg = patternToSvg(app, true);
  saveStrings(path, new String[] { svg });
  println("[UI] " + kind + " SVG saved: " + path);
}

// ===== JSON helpers (minimal, tailored to our payload shape) =====

// Graph JSON shape:
//   { "points": [...], "constraints": [...], "meta": { ... } }
//
// `points` and `constraints` match the JS reference exactly (same field
// names, same numeric format) so files exported here remain importable
// by the original constelation/ web app and vice versa.
//
// The `meta` block is a Processing-port extension that captures the
// rest of the editor state — graph type + per-type sizes, the active
// rosone, all three pattern shape sliders (Star Size, Tau, Lambda),
// the show-packing/show-tiling toggles, and view-only line scale +
// zoom — so loading restores the entire workspace, not just the mesh.
// `loadGraphFromJson` reads `meta` if present and silently ignores it
// when missing (i.e. files from the JS app still load cleanly).
String graphToJson(PortolanApp a) {
  StringBuilder sb = new StringBuilder();
  sb.append("{\n  \"points\": [\n");
  for (int i = 0; i < a.mesh.vert.size(); i++) {
    GPoint p = a.mesh.vert.get(i);
    sb.append("    { \"x\": ").append(nfJson(p.x)).append(", \"y\": ").append(nfJson(p.y)).append(" }");
    if (i < a.mesh.vert.size() - 1) sb.append(',');
    sb.append('\n');
  }
  sb.append("  ],\n  \"constraints\": [\n");
  for (int i = 0; i < a.mesh.conEdge.size(); i++) {
    int[] e = a.mesh.conEdge.get(i);
    sb.append("    { \"a\": ").append(e[0]).append(", \"b\": ").append(e[1]).append(" }");
    if (i < a.mesh.conEdge.size() - 1) sb.append(',');
    sb.append('\n');
  }
  sb.append("  ],\n  \"meta\": {\n");
  sb.append("    \"graphKind\": ").append(a.graphKind).append(",\n");
  sb.append("    \"triSz\": ").append(a.triSz).append(",\n");
  sb.append("    \"kSz\": ").append(a.kSz).append(",\n");
  sb.append("    \"sLay\": ").append(a.sLay).append(",\n");
  sb.append("    \"sPt\": ").append(a.sPt).append(",\n");
  sb.append("    \"rN\": ").append(a.rN).append(",\n");
  sb.append("    \"rosoneKind\": ").append(a.rosoneKind).append(",\n");
  sb.append("    \"tau\": ").append(nfJson(a.tau)).append(",\n");
  sb.append("    \"innerTau\": ").append(nfJson(a.innerTau)).append(",\n");
  sb.append("    \"lambda\": ").append(nfJson(a.lambda)).append(",\n");
  sb.append("    \"shPack\": ").append(a.shPack).append(",\n");
  sb.append("    \"shTile\": ").append(a.shTile).append(",\n");
  sb.append("    \"lineScale\": ").append(nfJson(a.lineScale)).append(",\n");
  sb.append("    \"rightZoom\": ").append(nfJson(a.rightZoom)).append("\n");
  sb.append("  }\n}\n");
  return sb.toString();
}

String nfJson(float v) {
  // Avoid locale-specific comma decimals.
  return String.format(java.util.Locale.US, "%.3f", v);
}

void loadGraphFromJson(PortolanApp a, String json) {
  // Tiny bespoke parser that only understands the shape graphToJson emits.
  Mesh m = new Mesh();
  java.util.regex.Matcher pm = java.util.regex.Pattern
    .compile("\"x\"\\s*:\\s*([-0-9\\.eE]+)\\s*,\\s*\"y\"\\s*:\\s*([-0-9\\.eE]+)")
    .matcher(json);
  while (pm.find()) {
    m.addPoint(new GPoint(Float.parseFloat(pm.group(1)), Float.parseFloat(pm.group(2))));
  }
  java.util.regex.Matcher cm = java.util.regex.Pattern
    .compile("\"a\"\\s*:\\s*(\\d+)\\s*,\\s*\"b\"\\s*:\\s*(\\d+)")
    .matcher(json);
  while (cm.find()) {
    int aa = Integer.parseInt(cm.group(1));
    int bb = Integer.parseInt(cm.group(2));
    if (aa < m.vert.size() && bb < m.vert.size()) m.addConstraint(aa, bb);
  }
  a.mesh = m;
  a.sel = -1;
  a.markMeshDirty();

  // Parse optional `meta` fields. Each readJson*() walks the whole JSON
  // and grabs the first match for that key, returning a default when
  // the field is absent — that way files exported by the JS reference
  // (which only has `points` + `constraints`) load with the current
  // editor settings preserved instead of getting reset.
  a.graphKind  = readJsonInt(json, "graphKind",  a.graphKind);
  a.triSz      = readJsonInt(json, "triSz",      a.triSz);
  a.kSz        = readJsonInt(json, "kSz",        a.kSz);
  a.sLay       = readJsonInt(json, "sLay",       a.sLay);
  a.sPt        = readJsonInt(json, "sPt",        a.sPt);
  a.rN         = readJsonInt(json, "rN",         a.rN);
  a.rosoneKind = readJsonInt(json, "rosoneKind", a.rosoneKind);
  a.tau        = readJsonFloat(json, "tau",        a.tau);
  a.innerTau   = readJsonFloat(json, "innerTau",   a.innerTau);
  a.lambda     = readJsonFloat(json, "lambda",     a.lambda);
  a.shPack     = readJsonBool(json,  "shPack",     a.shPack);
  a.shTile     = readJsonBool(json,  "shTile",     a.shTile);
  a.lineScale  = readJsonFloat(json, "lineScale",  a.lineScale);
  a.rightZoom  = readJsonFloat(json, "rightZoom",  a.rightZoom);

  applyLoadedStateToUi(a);
}

int readJsonInt(String json, String key, int fallback) {
  java.util.regex.Matcher m = java.util.regex.Pattern
    .compile("\"" + java.util.regex.Pattern.quote(key) + "\"\\s*:\\s*(-?\\d+)")
    .matcher(json);
  return m.find() ? Integer.parseInt(m.group(1)) : fallback;
}
float readJsonFloat(String json, String key, float fallback) {
  java.util.regex.Matcher m = java.util.regex.Pattern
    .compile("\"" + java.util.regex.Pattern.quote(key) + "\"\\s*:\\s*(-?[0-9]*\\.?[0-9]+(?:[eE][-+]?\\d+)?)")
    .matcher(json);
  return m.find() ? Float.parseFloat(m.group(1)) : fallback;
}
boolean readJsonBool(String json, String key, boolean fallback) {
  java.util.regex.Matcher m = java.util.regex.Pattern
    .compile("\"" + java.util.regex.Pattern.quote(key) + "\"\\s*:\\s*(true|false)")
    .matcher(json);
  return m.find() ? m.group(1).equals("true") : fallback;
}

// After a JSON load mutates app fields directly, the UI widgets still
// show their pre-load values — DragSliders cache `value` internally,
// ControlP5 dropdowns/toggles keep their own state. This pushes the
// freshly-loaded app state back into every visible widget so the panel
// matches the file we just imported. ControlP5's setValue fires
// controlEvent synchronously, so we guard with suppressControlEvents
// to keep the dropdown handler from regenerating the mesh and wiping
// the freshly-loaded points.
void applyLoadedStateToUi(PortolanApp a) {
  if (cp5 == null) return;
  setSliderValue(W_TRI_SIZE,    a.triSz);
  setSliderValue(W_KING_SIZE,   a.kSz);
  setSliderValue(W_SPI_LAYERS,  a.sLay);
  setSliderValue(W_SPI_POINTS,  a.sPt);
  setSliderValue(W_RAND_PTS,    a.rN);
  setSliderValue(W_TAU,         a.tau);
  setSliderValue(W_INNER_TAU,   a.innerTau);
  setSliderValue(W_LAMBDA,      a.lambda);
  setSliderValue(W_LINE_SCALE,  a.lineScale);
  setSliderValue(W_ZOOM,        a.rightZoom);

  suppressControlEvents = true;
  try {
    Controller gt = cp5.getController(W_GRAPH_TYPE);
    if (gt != null) gt.setValue(a.graphKind);
    setGraphTypeBarLabel(cp5, a.graphKind);

    // The Rosone Type dropdown is no longer in the UI (Rosone 4 is the
    // only motif). app.rosoneKind is still loaded from JSON for forwards
    // compatibility, but there's no widget to push it back into.

    // Show toggles are CheckToggles (not cp5 Toggles) — see
    // CheckToggle.pde. Push the loaded state straight into our own
    // registry instead of going through cp5.getController().
    CheckToggle togPack = toggles.get(W_SHOW_PACK);
    if (togPack != null) togPack.setValue(a.shPack);
    CheckToggle togTile = toggles.get(W_SHOW_TILE);
    if (togTile != null) togTile.setValue(a.shTile);
  } finally {
    suppressControlEvents = false;
  }

  syncUIFromApp(cp5, a);
}

void setSliderValue(String name, float v) {
  DragSlider s = sliders.get(name);
  if (s != null) s.setValue(v);
}

// ===== SVG helpers =====

String graphToSvg(PortolanApp a) {
  Mesh m = a.mesh;
  if (m.numPoints() == 0) return "<svg xmlns=\"http://www.w3.org/2000/svg\"/>";
  float minX = Float.POSITIVE_INFINITY, minY = Float.POSITIVE_INFINITY;
  float maxX = Float.NEGATIVE_INFINITY, maxY = Float.NEGATIVE_INFINITY;
  for (GPoint p : m.vert) {
    if (p.x < minX) minX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.x > maxX) maxX = p.x;
    if (p.y > maxY) maxY = p.y;
  }
  float pad = 30;
  minX -= pad; minY -= pad; maxX += pad; maxY += pad;
  float w = maxX - minX, h = maxY - minY;
  StringBuilder s = new StringBuilder();
  s.append("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n");
  s.append(String.format(java.util.Locale.US,
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%.0f\" height=\"%.0f\" viewBox=\"%.0f %.0f %.0f %.0f\">\n",
    w, h, minX, minY, w, h));
  s.append(String.format(java.util.Locale.US,
    "  <rect x=\"%.0f\" y=\"%.0f\" width=\"%.0f\" height=\"%.0f\" fill=\"#e7f5f7\"/>\n",
    minX, minY, w, h));
  s.append("  <g stroke=\"#484848\" stroke-width=\"0.5\" fill=\"none\">\n");
  for (int[] t : m.tri) {
    GPoint a0 = m.vert.get(t[0]), b0 = m.vert.get(t[1]), c0 = m.vert.get(t[2]);
    s.append(String.format(java.util.Locale.US,
      "    <polygon points=\"%.3f,%.3f %.3f,%.3f %.3f,%.3f\"/>\n",
      a0.x, a0.y, b0.x, b0.y, c0.x, c0.y));
  }
  s.append("  </g>\n  <g stroke=\"#dd7c74\" stroke-width=\"1.5\" fill=\"none\">\n");
  for (int[] e : m.conEdge) {
    GPoint p = m.vert.get(e[0]), q = m.vert.get(e[1]);
    s.append(String.format(java.util.Locale.US,
      "    <line x1=\"%.3f\" y1=\"%.3f\" x2=\"%.3f\" y2=\"%.3f\"/>\n",
      p.x, p.y, q.x, q.y));
  }
  s.append("  </g>\n  <g>\n");
  for (int i = 0; i < m.numPoints(); i++) {
    GPoint p = m.vert.get(i);
    int col = a.vtxCol(i, m.numPoints());
    String hex = String.format("#%02x%02x%02x", (col >> 16) & 0xff, (col >> 8) & 0xff, col & 0xff);
    boolean b = i < m.vertProps.size() && m.vertProps.get(i).boundary;
    if (b) {
      s.append(String.format(java.util.Locale.US,
        "    <circle cx=\"%.3f\" cy=\"%.3f\" r=\"4\" fill=\"%s\" stroke=\"#ffffff\" stroke-width=\"1.5\"/>\n",
        p.x, p.y, hex));
    } else {
      s.append(String.format(java.util.Locale.US,
        "    <circle cx=\"%.3f\" cy=\"%.3f\" r=\"4\" fill=\"%s\"/>\n",
        p.x, p.y, hex));
    }
  }
  s.append("  </g>\n</svg>\n");
  return s.toString();
}

// Pattern SVG: emit the currently-selected Rosone (1, 2, 3, or 4) and
// optionally the underlying packing circles + cyclic-polygon outlines.
// drawAll() and this function both go through the SAME drawCurrentRosone
// dispatcher so the SVG is geometrically identical to what's on screen,
// and SVGRenderer.setStroke produces a separate <g> per color/weight
// run (preserving Rosone 3's gray construction guides + red main rosette,
// Rosone 1's optional teal tile outlines, etc.).
//
// The viewBox is computed from the packing circles (with padding) so the
// exported file crops tightly around the actual pattern instead of the
// full canvas area.
String patternToSvg(PortolanApp a, boolean includePackingAndTiling) {
  // -- Bounding box from packing circles (the rosones never extend past
  //    their enclosing packing circle, so this gives a tight crop). --
  float bbMinX = Float.POSITIVE_INFINITY, bbMinY = Float.POSITIVE_INFINITY;
  float bbMaxX = Float.NEGATIVE_INFINITY, bbMaxY = Float.NEGATIVE_INFINITY;
  for (PattC c : a.pCirc.values()) {
    float r = c.d / 2.0f;
    if (c.x - r < bbMinX) bbMinX = c.x - r;
    if (c.y - r < bbMinY) bbMinY = c.y - r;
    if (c.x + r > bbMaxX) bbMaxX = c.x + r;
    if (c.y + r > bbMaxY) bbMaxY = c.y + r;
  }
  if (bbMinX == Float.POSITIVE_INFINITY) {
    // No packing — fall back to the right half of the canvas so the SVG
    // is still well-formed (just with an empty pattern area).
    bbMinX = CANVAS_W * 0.5f; bbMinY = 0;
    bbMaxX = CANVAS_W;        bbMaxY = CANVAS_H;
  }
  float pad = 30;
  bbMinX -= pad; bbMinY -= pad; bbMaxX += pad; bbMaxY += pad;
  float bbW = bbMaxX - bbMinX, bbH = bbMaxY - bbMinY;

  StringBuilder s = new StringBuilder();
  s.append("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n");
  s.append(String.format(java.util.Locale.US,
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%.0f\" height=\"%.0f\" viewBox=\"%.3f %.3f %.3f %.3f\">\n",
    bbW, bbH, bbMinX, bbMinY, bbW, bbH));
  s.append(String.format(java.util.Locale.US,
    "  <title>Portolan pattern (Rosone %d)</title>\n", a.rosoneKind + 1));
  s.append(String.format(java.util.Locale.US,
    "  <desc>tau=%.2f, innerTau=%.2f, lambda=%.2f</desc>\n",
    a.tau, a.innerTau, a.lambda));
  s.append(String.format(java.util.Locale.US,
    "  <rect x=\"%.3f\" y=\"%.3f\" width=\"%.3f\" height=\"%.3f\" fill=\"#ffffff\"/>\n",
    bbMinX, bbMinY, bbW, bbH));

  // Layer order in the exported SVG matches the on-screen order in
  // PortolanApp.drawAll(), back-to-front:
  //   1. packing (soft amber disks, backdrop)
  //   2. pattern (the rosone)
  //   3. tiling  (teal cyclic-polygon scaffold, on TOP so the cell
  //              structure is readable above the motif strokes)
  if (includePackingAndTiling) {
    s.append("  <g id=\"packing\" fill=\"rgba(240,173,78,0.16)\" stroke=\"none\">\n");
    for (PattC c : a.pCirc.values()) {
      s.append(String.format(java.util.Locale.US,
        "    <circle cx=\"%.3f\" cy=\"%.3f\" r=\"%.3f\"/>\n", c.x, c.y, c.d / 2.0f));
    }
    s.append("  </g>\n");
  }

  // Pattern itself — drawCurrentRosone routes every stroke change
  // through SVGRenderer.setStroke, so each color/weight run becomes
  // its own <g>. After dispatch we close the trailing group.
  s.append("  <g id=\"pattern\">\n");
  SVGRenderer patR = new SVGRenderer(s, "    ");
  a.drawCurrentRosone(patR);
  patR.close();
  s.append("  </g>\n");

  if (includePackingAndTiling) {
    s.append("  <g id=\"tiling\">\n");
    SVGRenderer tileR = new SVGRenderer(s, "    ");
    tileR.setStroke(0x88, 0x88, 0x88, 0.75f);
    for (CycP q : a.pCyc.values()) {
      if (!q.on) continue;
      renderPolygonClosed(tileR, a.cycPVerts(q));
    }
    tileR.close();
    s.append("  </g>\n");
  }

  s.append("</svg>\n");
  return s.toString();
}
