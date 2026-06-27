// PortolanApp — central application class for MetaForma.
//
// Owns the editable graph (the Mesh on the left canvas), the derived
// circle-packing + cyclic polygons (pCirc / pCyc), and all four Rosone
// renderers that draw the pattern on the right canvas. The right-hand
// control column lives in PortolanEngineV3.pde / UI.pde and mutates this
// app's fields directly (τ, λ, innerTau, line scale, zoom, etc.).
//
// Originally ported from constelation/sketch.js (the JS reference under
// PortolanEngineV3/constelation/). The CDT + circle packing in Mesh.pde
// preserve the JS numeric semantics so JSON files round-trip between
// the two implementations.

class PortolanApp {
  PApplet pa;
  int grid = GRID_SIZE;
  int drawW = CANVAS_W, drawH = CANVAS_H;
  // Offset of the drawing area inside the window (so mouseX/mouseY can be
  // converted to canvas-local coords). xOff = LEFT_PANEL_W (the controls
  // live to the right). yOff = BANNER_H (the title banner sits above the
  // canvas). Set by the main sketch in setup().
  int xOff = 0;
  int yOff = 0;
  Mesh mesh;
  // Legacy vertex/edge toggle driven by the 'v' / 'e' keyboard shortcuts:
  //   0 = vertex mode (clicks pick / add / drag vertices — combined with
  //                    the canvas-toolbar `interaction` below)
  //   1 = edge mode   (click-and-release between two vertices to add a
  //                    constraint edge; the rubber-band line in drawL is
  //                    only drawn while mode == 1 && sel >= 0)
  // Reset to 0 by setInteraction() whenever the user clicks one of the
  // three canvas-toolbar buttons so the toolbar always takes precedence.
  int mode;
  // Index of the currently-grabbed vertex (or the source vertex of an
  // in-progress constraint edge). -1 means "no selection".
  int sel = -1;

  // === Canvas interaction mode (the three icon buttons at the
  // bottom-left of the left canvas). Independent of `mode` above
  // (which is the legacy vertex/edge toggle controlled by the v/e
  // keyboard shortcuts).
  //
  //   I_DRAW  — default. Clicking the empty grid adds a new vertex.
  //             Clicking on an existing vertex picks it up so it can
  //             be dragged. (Shift+click still deletes here, for
  //             back-compat with the original keyboard shortcut.)
  //   I_MOVE  — clicking on an existing vertex picks it up; dragging
  //             moves it. No new vertices are added on empty-grid
  //             clicks. Erase is disabled.
  //   I_ERASE — clicking on an existing vertex deletes it. No drag,
  //             no add, no Shift modifier.
  static final int I_DRAW  = 0;
  static final int I_MOVE  = 1;
  static final int I_ERASE = 2;
  int interaction = I_DRAW;

  // Canvas-toolbar geometry (canvas-local coords; drawL runs inside
  // pa.translate(0, yOff) so y is measured from the top of the canvas,
  // not the window). Three 36×36 buttons stacked horizontally at the
  // bottom-left of the left canvas, where the mesh never lays out points
  // for any of the seed graphs.
  static final int TB_BTN    = 36;
  static final int TB_GAP    = 6;
  static final int TB_MARGIN = 12;
  // Plain instance field — Java disallows `static final` array initialisers
  // on inner classes (which is what .pde tabs compile to) because an array
  // literal isn't a compile-time constant expression.
  final String[] TB_TIPS = {
    "Draw — click to add new points on the grid",
    "Move — drag existing points to reposition them",
    "Erase — click a point to delete it"
  };
  float tau = TAU_DEFAULT, lambda = LAMBDA_DEFAULT;
  // Inner-circle radius as a fraction of the packing circle (q.sc / 2).
  // Each rosone uses this for its primary "inner ring" — the central
  // star's tip circle (Rosone 1 / 2), the central rosette's first ring
  // (Rosone 3), or the rhombus tessellation's inner-vertex ring
  // (Rosone 4). Clamped to stay strictly inside the outer rosette
  // (tau-driven) at draw time via effectiveInnerFactor().
  float innerTau = INNER_TAU_DEFAULT;
  int triSz = TRI_SIZE_DEF, kSz = KING_SIZE_DEF;
  int sLay = SPIDER_LAYERS_DEF, sPt = SPIDER_POINTS_DEF, rN = RAND_POINTS_DEF;
  boolean shPack = false, shTile = false;
  int graphKind; // 0 tri 1 king 2 spider 3 random
  // Pattern style for the right-panel render. Historically dispatched
  // via drawCurrentRosone(); currently the dispatcher is hard-wired to
  // Rosone 4 (the only motif we ship) and this field is kept only for
  // JSON round-trip compatibility with older files. The other rosones
  // (1/2/3) and their drawRosone*Cells methods are left in place but
  // unreachable — flip drawCurrentRosone back to a switch on this
  // value if you want them back.
  //
  //   0 = Rosone 1 — chord-based {n/skip} star per cyclic polygon.
  //   1 = Rosone 2 — per-cell rosette w/ concentric V/W/U rings.
  //   2 = Rosone 3 — gothic rosette inscribed in each apothem.
  //   3 = Rosone 4 — N kite cells fanning out from the cell's center
  //                  (rhombus tessellation when q is a regular N-gon).
  int rosoneKind = 3;

  // View-only zoom for the right pattern canvas. 1.0 = no zoom. Applied as
  // a matrix scale around the right-canvas pattern center in drawAll();
  // packing/cyclic-polygon coordinates and the left graph editor are
  // completely unaffected, so the pattern's data and exports stay correct
  // regardless of zoom level.
  float rightZoom = 1.0f;

  // Multiplier on every stroke weight used by the rosone draws on the
  // right canvas. Default 0.55 produces noticeably thinner lines than
  // raw weight values would, so fine details (chord intersections, kite
  // edges, construction guides) stay legible even when overlaid. Each
  // rosone keeps its OWN relative thick/thin ratios — we just scale the
  // whole set down. The left graph editor's stroke weights are not
  // touched (its drawL() doesn't reference this field).
  float lineScale = 0.55f;
  java.util.HashMap<Integer, PattC> pCirc = new java.util.HashMap<Integer, PattC>();
  java.util.HashMap<Integer, CycP> pCyc = new java.util.HashMap<Integer, CycP>();
  java.util.ArrayList<Pent> p5 = new java.util.ArrayList<Pent>();

  PortolanApp(PApplet p) {
    pa = p;
    mesh = new Mesh();
    mode = 0;
    graphKind = 0;
    if (DEBUG_LOG) println("  [LOG] PortolanApp ctor done: grid=" + grid + " tau=" + tau + " lambda=" + lambda);
  }

  void runSetup() {
    setGraph(0);
    if (DEBUG_LOG) println("  [LOG] runSetup: points=" + mesh.numPoints()
      + " tris=" + mesh.tri.size() + " conEdges=" + mesh.conEdge.size());
  }

  int vtxCol(int idx, int tot) {
    pa.pushStyle();
    pa.colorMode(PApplet.HSB, 360, 100, 100);
    int c = pa.color(360.0f * idx / max(1, tot), 70, 85);
    pa.popStyle();
    return c;
  }

  // Flag set whenever graph topology changes (points/constraints added,
  // removed, or moved). Controls whether drawAll() re-runs the expensive
  // mesh.recompute() — τ/λ slider drags shouldn't trigger it.
  boolean meshDirty = true;
  void markMeshDirty() { meshDirty = true; }

  // ------ Canvas toolbar (Draw / Move / Erase) ------
  int tbY() { return drawH - TB_MARGIN - TB_BTN; }
  int tbX(int i) { return TB_MARGIN + i * (TB_BTN + TB_GAP); }

  // Returns 0/1/2 for the button under (wx, wy) — both in window coords
  // — or -1 if the cursor is not over a button. Used by both the main
  // sketch's mousePressed (to route clicks to setInteraction) and
  // mouseMoved (to drive hover-tooltip redraws).
  int canvasToolbarHit(int wx, int wy) {
    int lx = wx - xOff;
    int ly = wy - yOff;
    int by = tbY();
    if (ly < by || ly > by + TB_BTN) return -1;
    for (int i = 0; i < 3; i++) {
      int bx = tbX(i);
      if (lx >= bx && lx <= bx + TB_BTN) return i;
    }
    return -1;
  }

  // Centralise interaction-mode changes so we always reset state that
  // would otherwise leak across modes (in-flight vertex selection,
  // accidental edge mode left over from a previous 'e' keypress).
  void setInteraction(int i) {
    if (i < I_DRAW || i > I_ERASE) return;
    interaction = i;
    sel = -1;
    mode = 0;
  }

  // Paint the three toolbar buttons. Called at the end of drawL() so the
  // buttons land on top of the grid + mesh (canvas-local coords).
  void drawCanvasToolbar() {
    int hover = canvasToolbarHit(pa.mouseX, pa.mouseY);
    pa.pushStyle();
    for (int i = 0; i < 3; i++) {
      int bx = tbX(i), by = tbY();
      boolean active = (i == interaction);
      boolean isHover = (i == hover);

      // Active = dark filled, inactive = white. Hover lightly tints the
      // inactive buttons so the cursor target is obvious.
      int fillCol;
      if (active) fillCol = pa.color(64, 64, 64);
      else if (isHover) fillCol = pa.color(232, 232, 232);
      else fillCol = pa.color(255, 255, 255);

      pa.stroke(186, 186, 186);
      pa.strokeWeight(1);
      pa.fill(fillCol);
      pa.rect(bx + 0.5f, by + 0.5f, TB_BTN - 1, TB_BTN - 1, 4);

      int iconCol = active ? pa.color(255) : pa.color(64);
      drawCanvasToolbarIcon(i, bx, by, iconCol);
    }
    pa.popStyle();
  }

  // Per-button icon. Centred inside the 36×36 button rect. Pencil for
  // Draw, four-directional arrow for Move, eraser for Erase.
  void drawCanvasToolbarIcon(int idx, int bx, int by, int col) {
    pa.pushStyle();
    pa.stroke(col);
    pa.noFill();
    pa.strokeWeight(1.6f);
    pa.strokeCap(PApplet.ROUND);
    pa.strokeJoin(PApplet.ROUND);
    float cx = bx + TB_BTN * 0.5f;
    float cy = by + TB_BTN * 0.5f;

    if (idx == 0) {
      // Pencil: a 45° diagonal body with a small pointed tip at the
      // top-right corner and a stubby flat eraser cap at the bottom-left.
      float x1 = cx - 9, y1 = cy + 9;   // eraser end
      float x2 = cx + 5, y2 = cy - 5;   // body→tip junction
      float x3 = cx + 9, y3 = cy - 9;   // tip
      pa.line(x1, y1, x2, y2);
      pa.line(x2, y2, x3, y3);
      pa.line(x2 - 3, y2 - 3, x2 + 3, y2 + 3);
      pa.line(x1 + 3, y1 - 3, x1 - 3, y1 + 3);
    } else if (idx == 1) {
      // Four-directional arrow (a plus sign with arrowheads on each tip).
      float r = 10;
      pa.line(cx - r, cy, cx + r, cy);
      pa.line(cx, cy - r, cx, cy + r);
      float a = 3.5f;
      pa.line(cx,      cy - r, cx - a, cy - r + a);
      pa.line(cx,      cy - r, cx + a, cy - r + a);
      pa.line(cx,      cy + r, cx - a, cy + r - a);
      pa.line(cx,      cy + r, cx + a, cy + r - a);
      pa.line(cx - r,  cy,     cx - r + a, cy - a);
      pa.line(cx - r,  cy,     cx - r + a, cy + a);
      pa.line(cx + r,  cy,     cx + r - a, cy - a);
      pa.line(cx + r,  cy,     cx + r - a, cy + a);
    } else {
      // Eraser block: a small rounded rectangle tilted ~30° with a
      // dividing line that marks the rubber end vs the metal ferrule.
      pa.pushMatrix();
      pa.translate(cx, cy);
      pa.rotate(-PApplet.PI / 6);
      pa.rect(-10, -5, 20, 10, 2);
      pa.line(-2, -5, -2, 5);
      pa.popMatrix();
    }
    pa.popStyle();
  }

  // Tooltip painted in a separate pass (called from PortolanEngineV3.draw
  // AFTER cp5 + slider tooltips) so it floats above every other widget.
  // Uses window-space coords because the active matrix is identity at the
  // point this is called.
  void drawCanvasToolbarTooltip() {
    int idx = canvasToolbarHit(pa.mouseX, pa.mouseY);
    if (idx < 0) return;
    String tip = TB_TIPS[idx];

    pa.pushStyle();
    pa.textSize(11);
    pa.textAlign(PApplet.LEFT, PApplet.TOP);

    float padX = 10, padY = 7;
    float bw = pa.textWidth(tip) + padX * 2;
    float bh = 14 + padY * 2;

    // Anchor above the hovered button (button rects live in canvas-local
    // coords; add xOff/yOff to get window coords).
    int bxLocal = tbX(idx);
    int byLocal = tbY();
    float anchorX = xOff + bxLocal + TB_BTN * 0.5f;
    float anchorY = yOff + byLocal;
    float bx = anchorX - bw * 0.5f;
    float by = anchorY - bh - 8;

    // Clamp to window bounds so a wide tip on the leftmost button
    // doesn't get clipped off-screen.
    if (bx < 4) bx = 4;
    if (bx + bw > pa.width - 4) bx = pa.width - bw - 4;
    if (by < 4) by = anchorY + TB_BTN + 8;  // flip below if no room above

    pa.noStroke();
    pa.fill(40, 40, 40, 235);
    pa.rect(bx, by, bw, bh, 4);
    pa.fill(255);
    pa.text(tip, bx + padX, by + padY);
    pa.popStyle();
  }

  void drawAll() {
    if (mesh == null) return;
    if (meshDirty) {
      mesh.recompute();
      meshDirty = false;
    }
    pCirc.clear();
    pCyc.clear();
    p5.clear();
    pa.background(255);

    // The mesh is laid out in canvas-local coords (0..drawW, 0..drawH)
    // but the window has a banner above the canvas. Push a translate so
    // every canvas-local draw — drawL, the right-pattern matrix below —
    // is shifted down by yOff to land just under the banner.
    pa.pushMatrix();
    pa.translate(0, yOff);
    drawL();

    // Right canvas: clip to the right half so a zoomed-in pattern can't
    // bleed into the left graph editor, then scale the rendered geometry
    // around the pattern's natural center (drawW * 0.75, drawH * 0.5).
    // Only the *visual output* is transformed — pCirc / pCyc positions
    // are still computed in unzoomed canvas coordinates, so the data
    // the SVG export reads, the cyclic polygons the user clicks, and
    // the mesh itself are all unaffected by the zoom level.
    //
    // pa.clip() respects the current transformation matrix, so we pass
    // y=0 here — the active translate(0, yOff) above maps it to the
    // intended window y=yOff. Passing yOff explicitly would double the
    // offset and leave a yOff-tall white gap at the top of the right
    // canvas. The try/finally below guards the matrix/clip stack so an
    // exception inside drawing can't leave the renderer in a half-popped
    // state.
    pa.pushStyle();
    pa.clip(drawW * 0.5f, 0, drawW * 0.5f, drawH);

    // Right-canvas background — dark gray, painted BEFORE the zoom
    // matrix so it always covers the full clipped region (regardless
    // of zoom level). The rosone strokes drawn after this come out as
    // white lines on the dark bg via PARenderer.forceWhite.
    pa.noStroke();
    pa.fill(83, 83, 83);
    pa.rect(drawW * 0.5f, 0, drawW * 0.5f, drawH);

    pa.pushMatrix();
    float zcx = drawW * 0.75f, zcy = drawH * 0.5f;
    pa.translate(zcx, zcy);
    pa.scale(rightZoom);
    pa.translate(-zcx, -zcy);

    try {
      // Layer order on the right canvas (back → front):
      //   1. pack() — paints the Show-Packing soft amber/gray disks
      //      UNDER everything else (it's a backdrop, putting it on top
      //      would obscure the rosone).
      //   2. drawCurrentRosone() — the rosone motif itself, white on
      //      the dark gray bg via PARenderer.forceWhite.
      //   3. drawTilingOverlay() — the cyclic-polygon scaffold, drawn
      //      LAST so the teal outlines sit on top of the rosone. The
      //      tiling is a debug/scaffolding view of the underlying
      //      tessellation; layering it above the motif makes it
      //      possible to actually trace which cell each strand of the
      //      motif belongs to. Uses its OWN PARenderer (forceWhite
      //      false) so the teal stroke color survives.
      pack();
      drawCurrentRosone(new PARenderer(pa).setForceWhite(true));
      if (shTile) drawTilingOverlay(new PARenderer(pa));
    } finally {
      pa.popMatrix();
      pa.noClip();
      pa.popStyle();
      // Pop the outer (banner) translate.
      pa.popMatrix();
    }
  }

  // Single dispatch entry point: drawAll() and patternToSvg() both call
  // this with their respective Renderer (PARenderer for screen,
  // SVGRenderer for export), so the on-screen pattern and the exported
  // SVG always come from the same drawing code.
  //
  // Hard-wired to Rosone 4 right now — Rosones 1/2/3 are disabled (the
  // shipping UI no longer offers a way to pick them). The other
  // drawRosone*Cells methods are kept in place but unreachable; to
  // re-enable the chooser, restore the rosoneKind switch below and
  // bring back the Type-of-Shape dropdown in UI.pde.
  void drawCurrentRosone(Renderer r) {
    pa.pushStyle();
    pa.noFill();
    drawRosone4Cells(r);
    pa.popStyle();
  }

  // Show-Tiling overlay: trace the cyclic-polygon cells (built by
  // pcPop / buildCycP) that each rosone is anchored to. This is a debug
  // visualization — it shows the underlying tessellation the rosone is
  // packed into. Decoupled from drawCurrentRosone so it works no matter
  // which rosone variant is active, and so the rosone's white strokes
  // sit cleanly on top of these teal cell outlines.
  void drawTilingOverlay(Renderer r) {
    pa.pushStyle();
    pa.noFill();
    r.setStroke(0, 155, 170, 0.75f * lineScale);
    for (CycP q : pCyc.values()) {
      if (!q.on) continue;
      renderPolygonClosed(r, cycPVerts(q));
    }
    pa.popStyle();
  }

  // Rosone 1 — chord-based star polygon per cyclic polygon. For each q in
  // pCyc, draw the {q.n / skip} star polygon connecting its vertices,
  // where skip is picked from the lambda slider (low λ → small skip,
  // near-polygon look; high λ → max skip, sharpest star). The chord
  // intersections carve out the rosette's pentagonal cells and central
  // star automatically — no separate cell construction needed.
  void drawRosone1Cells(Renderer r) {
    if (shTile) {
      r.setStroke(0, 155, 170, 0.75f * lineScale);
      for (CycP q : pCyc.values()) {
        if (!q.on) continue;
        renderPolygonClosed(r, cycPVerts(q));
      }
    }
    r.setStroke(220, 90, 80, 1.0f * lineScale);
    for (CycP q : pCyc.values()) {
      if (!q.on || q.n < 4) continue;
      drawRosone1OnPolygon(r, q);
    }
  }

  void drawRosone1OnPolygon(Renderer r, CycP q) {
    // q.v is the full packing-circle polygon; tau scales the chord-star
    // vertices toward the cell's center so the star size becomes a
    // fraction of the enclosing packing circle (tau=1.0 → vertices on
    // the packing circle, tau=0.85 → 85% of the way out, etc.). lambda
    // picks the chord skip {n/skip}: low λ → small skip (near polygon,
    // blunt), high λ → max skip (sharpest, deepest star points).
    int skip = chooseStarSkipLambda(q.n, lambdaSharpness());
    drawStarPolygon(r, scaleVerticesTowardCenter(q, tau), skip);
    // Inner concentric chord star at the "inner circle" radius. The
    // outer chord star's logic is untouched; this is an additive layer
    // controlled exclusively by Tau (innerTau), giving Rosone 1 a
    // visible nested rosette whose size scales with the new slider.
    drawStarPolygon(r, scaleVerticesTowardCenter(q, effectiveInnerFactor()), skip);
  }

  // Convenience: copy q's vertex list into a primitive array (which is
  // what drawStarPolygon / renderPolygonClosed expect).
  GPoint[] cycPVerts(CycP q) {
    GPoint[] V = new GPoint[q.n];
    for (int i = 0; i < q.n; ++i) V[i] = q.v.get(i);
    return V;
  }

  // Rosone 2 — for each cyclic polygon produced by the packing, render a
  // self-contained Rosone 2 motif inscribed in it. The polygon (a CycP) is
  // treated as the OUTER inscribed n-gon of the rosette, and we build the
  // rest of the rosette parametrically from its vertices and circumradius:
  //
  //   1. Outer circle (passes through the polygon's vertices, radius q.sc/2)
  //   2. Polygon outline (q itself)
  //   3. Lens petal arc on each polygon edge (chord-bulge arc; the outer
  //      circle's arc is the petal's outer edge)
  //   4. Mid-ring W: q.v scaled toward q.center by MID_R_F
  //   5. n outer pentagonal cells: V[i], V[i+1], W[i+1], apex, W[i]
  //   6. Mid-ring polygon outline
  //   7. Inner-ring U: q.v scaled toward q.center by INNER_R_F
  //   8. n inner pentagonal cells: W[i], W[i+1], U[i+1], apex, U[i]
  //   9. Central {n/skip} star polygon connecting U vertices across center
  //
  // This is fully driven by the graph the user designs on the left: each
  // polygon's size (q.sc), shape, and side count (q.n) come from the
  // circle packing the user's mesh produces, so editing the graph
  // immediately changes every mini-rosette on the right.
  void drawRosone2Cells(Renderer r) {
    r.setStroke(220, 90, 80, 1.0f * lineScale);
    for (CycP q : pCyc.values()) {
      if (!q.on) continue;
      drawRosone2OnPolygon(r, q);
    }
  }

  void drawRosone2OnPolygon(Renderer r, CycP q) {
    // lambda controls how pointed the rosette feels. S ∈ [0,1]: at S=0
    // the lens petals are nearly flat and the pentagonal cells' apexes
    // sit out near the rings (blunt cells, gentle bulges); at S=1 the
    // petals bulge out aggressively and apexes are pulled hard toward
    // the center, sharpening the inner star points. The central
    // {n/skip} star also uses the λ-driven skip so its tips match.
    float S = lambdaSharpness();
    final float MID_R_F   = 0.62f;                  // mid-ring fraction of outer rosette
    // Inner ring (where the central star's tips sit) is driven by the
    // Tau slider as a direct fraction of the packing-circle radius.
    // INNER_R_F is therefore derived: it has to be relative to the
    // outer rosette (which is tau * R_pack), so INNER_R_F = innerTau / tau.
    final float innerFactor = effectiveInnerFactor();
    final float INNER_R_F = tau > 1e-3f ? innerFactor / tau : 0.30f;
    final float APEX_F    = lerp(1.00f, 0.55f, S);
    final float APEX2_F   = lerp(0.95f, 0.50f, S);
    final float PETAL_F   = lerp(0.04f, 0.30f, S);

    int N = q.n;
    if (N < 3) return;
    GPoint C = new GPoint(q.x, q.y);

    // Outer ring: tau scales the polygon vertices toward C, making the
    // rosette's outer extent a fraction of the packing circle. All
    // nested rings (mid, inner) are then proportional to this outer
    // ring, so the entire motif scales together while q.sc / q.v stay
    // anchored to the (full) packing circle.
    GPoint[] V = scaleVerticesTowardCenter(q, tau);
    float R = q.sc / 2.0f * tau;

    r.circle(q.x, q.y, q.sc * tau);

    renderPolygonClosed(r, V);

    for (int i = 0; i < N; ++i) {
      GPoint p1 = V[i];
      GPoint p2 = V[(i + 1) % N];
      float dx = p2.x - p1.x, dy = p2.y - p1.y;
      float L = sqrt(dx * dx + dy * dy);
      if (L < 1e-3f) continue;
      drawArcBulge(r, p1, p2, C, L * PETAL_F, 16);
    }

    GPoint[] W = scaleVerticesTowardCenter(q, tau * MID_R_F);
    GPoint[] U = scaleVerticesTowardCenter(q, tau * INNER_R_F);

    for (int i = 0; i < N; ++i) {
      GPoint v1 = V[i];
      GPoint v2 = V[(i + 1) % N];
      GPoint mid = new GPoint((v1.x + v2.x) / 2, (v1.y + v2.y) / 2);
      GPoint apex = pullToRadius(mid, C, R * MID_R_F * APEX_F);
      renderPolygonClosed(r, new GPoint[] { v1, v2, W[(i + 1) % N], apex, W[i] });
    }

    renderPolygonClosed(r, W);

    for (int i = 0; i < N; ++i) {
      GPoint w1 = W[i];
      GPoint w2 = W[(i + 1) % N];
      GPoint mid = new GPoint((w1.x + w2.x) / 2, (w1.y + w2.y) / 2);
      GPoint apex = pullToRadius(mid, C, R * INNER_R_F * APEX2_F);
      renderPolygonClosed(r, new GPoint[] { w1, w2, U[(i + 1) % N], apex, U[i] });
    }

    drawStarPolygon(r, U, chooseStarSkipLambda(N, S));
  }

  // ===================================================================
  // Rosone 3 — gothic per-cell rosette + irregular polygonal gap filler
  // ===================================================================
  //
  // For each cyclic polygon q in pCyc:
  //
  //   • Inscribe a gothic rosette inside q's *apothem* (q's inscribed
  //     circle), so the rosette never crosses a polygon edge. The space
  //     between the rosette's outer circle and the polygon edges is the
  //     "gap" we leave for drawRosone3Gaps() to fill.
  //   • Build the rosette from polar coordinates: a center (q.x, q.y), an
  //     angular subdivision n = constrain(q.n * 2, 12, 16), and four
  //     concentric construction radii r1..r4 (a fifth, r3ext, pushes
  //     petal-layer outer points outward to create the pointed gothic
  //     petals). Aligning the rosette's first ray with q.v[0] makes the
  //     rosette's symmetry follow the polygon's own.
  //   • Render in three visually-distinct layers: thin gray construction
  //     guides (concentric circles + radial spokes), thick red main lines
  //     (inner star + cross-sector diagonals + petals + outer ring), and
  //     a separate gap-filler pass that draws every polygon outline so
  //     the irregular network around the rosettes is clearly visible.
  //
  // Same per-polygon, graph-driven model as Rosone 1 / 2 — editing the
  // graph on the left immediately changes every Rosone 3 cell.
  void drawRosone3Cells(Renderer r) {
    // Gap pass first so the rosettes draw on top of the polygon outlines.
    drawRosone3Gaps(r);
    for (CycP q : pCyc.values()) {
      if (!q.on || q.n < 3) continue;
      drawRosone3OnPolygon(r, q);
    }
  }

  void drawRosone3OnPolygon(Renderer r, CycP q) {
    int n = constrain(q.n * 2, 12, 16);
    float R = q.sc / 2.0f;
    // tau scales the rosette outward toward the polygon's apothem
    // (cos(PI/q.n) * R = distance from center to a polygon edge mid).
    // tau=1.0 → rosette touches the polygon edges; tau<1.0 → leaves an
    // annular gap inside the polygon for drawRosone3Gaps() to fill.
    float rosR = tau * R * cos(PI / max(3, q.n));
    // lambda controls gothic petal sharpness via r3ext (how far the
    // petal-layer outer points are pushed past the r3 ring) and the
    // inner chord star's skip — higher λ = sharper petals + deeper
    // chord star intersections.
    float S = lambdaSharpness();
    float r2 = rosR * 0.42f;
    float r3 = rosR * 0.65f;
    float r3ext = r3 * lerp(1.00f, 1.22f, S);
    float r4 = rosR * 0.95f;
    // r1 (the central rosette's first ring) is driven by the new Tau
    // slider as a fraction of the packing-circle radius (q.sc / 2 = R).
    // Clamped to be strictly inside r2 so the cross-sector diagonals
    // (ring1 → ring2) don't invert when the user pushes Tau very high.
    float r1 = constrain(effectiveInnerFactor() * R, R * 0.05f, r2 * 0.85f);
    int innerSkip = chooseStarSkipLambda(n, S);

    float a0 = atan2(q.v.get(0).y - q.y, q.v.get(0).x - q.x);
    float angleStep = TWO_PI / n;

    GPoint[] ring1  = new GPoint[n];
    GPoint[] ring2  = new GPoint[n];
    GPoint[] ring3  = new GPoint[n];
    GPoint[] ring3e = new GPoint[n];
    GPoint[] ring4  = new GPoint[n];
    for (int i = 0; i < n; ++i) {
      float a = a0 + i * angleStep;
      float cc = cos(a), ss = sin(a);
      ring1[i]  = new GPoint(q.x + cc * r1,    q.y + ss * r1);
      ring2[i]  = new GPoint(q.x + cc * r2,    q.y + ss * r2);
      ring3[i]  = new GPoint(q.x + cc * r3,    q.y + ss * r3);
      ring3e[i] = new GPoint(q.x + cc * r3ext, q.y + ss * r3ext);
      ring4[i]  = new GPoint(q.x + cc * r4,    q.y + ss * r4);
    }

    // ---- Construction guides (thin, light gray) ----
    r.setStroke(190, 190, 190, 0.5f * lineScale);
    r.circle(q.x, q.y, r1 * 2);
    r.circle(q.x, q.y, r2 * 2);
    r.circle(q.x, q.y, r3 * 2);
    r.circle(q.x, q.y, r4 * 2);
    for (int i = 0; i < n; ++i) {
      r.line(q.x, q.y, ring4[i].x, ring4[i].y);
    }

    // ---- Main rosette (thick, red) ----
    r.setStroke(220, 90, 80, 1.5f * lineScale);

    // Inner star — center → ring 1 spokes.
    for (int i = 0; i < n; ++i) {
      r.line(q.x, q.y, ring1[i].x, ring1[i].y);
    }
    // Ring 1 chord star (i → i+innerSkip mod n) — the sharp inner
    // rosette. innerSkip is λ-driven so sliding lambda visibly changes
    // the central star pattern's depth.
    drawStarPolygon(r, ring1, innerSkip);

    // Cross-sector diagonals between ring 1 and ring 2 — each ring 1 point
    // connects to its two angular neighbours one ring out, producing the
    // diamond facet pattern visible around the central star in gothic
    // rosettes.
    for (int i = 0; i < n; ++i) {
      r.line(ring1[i].x, ring1[i].y, ring2[(i + 1) % n].x,         ring2[(i + 1) % n].y);
      r.line(ring1[i].x, ring1[i].y, ring2[(i - 1 + n) % n].x,     ring2[(i - 1 + n) % n].y);
    }
    renderPolygonClosed(r, ring2);

    // Petal kites between ring 2 and the extended r3ext ring. Each kite's
    // four corners are (ring2[i], r3ext[i], r3ext[i+1], ring2[i+1]). We
    // skip the inner edge (ring2[i] → ring2[i+1]) here because it is
    // already drawn by renderPolygonClosed(ring2) above.
    for (int i = 0; i < n; ++i) {
      GPoint p2a = ring2[i],  p2b = ring2[(i + 1) % n];
      GPoint p3a = ring3e[i], p3b = ring3e[(i + 1) % n];
      r.line(p2a.x, p2a.y, p3a.x, p3a.y);
      r.line(p3a.x, p3a.y, p3b.x, p3b.y);
      r.line(p3b.x, p3b.y, p2b.x, p2b.y);
    }

    // Outer ring closure + radial connectors closing each petal cell.
    renderPolygonClosed(r, ring4);
    for (int i = 0; i < n; ++i) {
      r.line(ring3[i].x, ring3[i].y, ring4[i].x, ring4[i].y);
    }
  }

  // Gap filler — every cyclic polygon's outline drawn as the irregular
  // network around the per-cell rosettes. Because drawRosone3OnPolygon
  // confines its rosette inside the polygon's apothem, the polygon edges
  // are always visible as a clean boundary between adjacent cells, and
  // chaining them produces the "irregular polygonal mesh" look the
  // reference image has surrounding its central rosette.
  void drawRosone3Gaps(Renderer r) {
    r.setStroke(80, 80, 80, 1.0f * lineScale);
    for (CycP q : pCyc.values()) {
      if (!q.on) continue;
      renderPolygonClosed(r, cycPVerts(q));
    }
  }

  // ===================================================================
  // Rosone 4 — N kite / rhombus cells fanning out from each cell center
  // ===================================================================
  //
  // For each cyclic polygon q in pCyc:
  //
  //   • Build a REGULAR outer ring V[0..N-1] of N evenly-spaced
  //     apexes around q's center at radius R = (q.sc/2) * tau. Anchored
  //     to the angle of q.v[0] so the rosette feels attached to the
  //     cell. Using a regular ring (instead of q's irregular vertices
  //     directly) ensures every kite occupies the same angular slice
  //     and therefore has roughly the same size — even when the
  //     underlying packing polygon is irregular.
  //   • Build an inner ring W[0..N-1] where W[k] sits on the bisector
  //     between V[k] and V[k+1] at radius rInner. For a regular N-gon
  //     this bisector is just an angle offset of (π/N) from V[k].
  //   • Each cell becomes a kite with vertices (C, W[k-1], V[k], W[k]).
  //     Drawn as: N spokes from C to each W, plus 2N edges V↔W (each
  //     V connects to the W on its left and right), plus an outer
  //     closing outline that traces V[0..N-1] (the regular petal-apex
  //     ring). The outline used to trace q.v (the irregular packing
  //     polygon) but that would drift off the petal tips whenever q
  //     was irregular — using V guarantees the side count of the
  //     outer outline always equals the petal count.
  //
  // Triangles (q.n = 3) are skipped because rInner = R/(2·cos(60°)) = R
  // would put the inner ring on top of the outer ring (degenerate). For
  // N ≥ 4 the construction is well-defined.
  //
  // Same per-polygon, graph-driven model as the other Rosones.
  void drawRosone4Cells(Renderer r) {
    r.setStroke(220, 90, 80, 1.5f * lineScale);
    for (CycP q : pCyc.values()) {
      if (!q.on || q.n < 4) continue;
      drawRosone4OnPolygon(r, q);
    }
  }

  void drawRosone4OnPolygon(Renderer r, CycP q) {
    int N = q.n;
    if (N < 4) return;
    // tau still sets the outer V ring radius as a fraction of the
    // packing circle, so the whole Rosone 4 motif sizes itself
    // relative to its enclosing cell.
    float R = q.sc / 2.0f * tau;
    float S = lambdaSharpness();
    float R_pack = q.sc / 2.0f;
    // Inner W ring radius — same formula as before (innerTau-driven
    // with mild lambda bias). Always clamped strictly inside the
    // outer V ring so the kites can't invert.
    float rInner = effectiveInnerFactor() * R_pack * lerp(1.00f, 0.75f, S);

    // Petal count is unchanged (M = q.n) but apexes are now placed on
    // a REGULAR ring around the cell center so every kite occupies the
    // same angular slice, regardless of how irregular the underlying
    // packing polygon is. Without this, an irregular q (vertices not
    // evenly spaced around q.center) produces visibly mismatched petal
    // sizes within the same rosone.
    //
    // The polygon outline (q.v) is still drawn unchanged, so the cell
    // boundary is exactly what the packing produced.
    //
    // Anchor the regular ring to q.v[0]'s angle so the rosette feels
    // visually attached to the polygon rather than rotated arbitrarily.
    GPoint v0 = q.v.get(0);
    float baseAngle = atan2(v0.y - q.y, v0.x - q.x);
    float step = TWO_PI / N;

    GPoint[] V = new GPoint[N];
    for (int k = 0; k < N; ++k) {
      float a = baseAngle + k * step;
      V[k] = new GPoint(q.x + cos(a) * R, q.y + sin(a) * R);
    }

    // W[k] sits on the bisector between V[k] and V[k+1] at radius
    // rInner. With the regular V ring above this is just an angle
    // offset of step/2 from V[k].
    GPoint[] W = new GPoint[N];
    for (int k = 0; k < N; ++k) {
      float a = baseAngle + (k + 0.5f) * step;
      W[k] = new GPoint(q.x + cos(a) * rInner, q.y + sin(a) * rInner);
    }

    // Spokes: center → each inner-ring vertex. Radial diagonals of the
    // kite cells.
    for (int k = 0; k < N; ++k) {
      r.line(q.x, q.y, W[k].x, W[k].y);
    }

    // Each outer V[k] is the apex of one kite; it connects to the two
    // inner-ring vertices on either side of it (W[k-1] on the left,
    // W[k] on the right). These are the kite's outer side edges.
    for (int k = 0; k < N; ++k) {
      GPoint v = V[k];
      GPoint wL = W[(k - 1 + N) % N];
      GPoint wR = W[k];
      r.line(v.x, v.y, wL.x, wL.y);
      r.line(v.x, v.y, wR.x, wR.y);
    }

    // Outer outline — drawn LAST and traced through V[] (the regular
    // petal-apex ring), NOT through q.v (the irregular packing polygon).
    // q.v is what the packing produced, but the petals were laid out on
    // a regular N-gon so every kite has the same angular slice; outlining
    // q.v would therefore drift off the petal tips whenever the cell is
    // irregular. Tracing V[] guarantees the boundary passes exactly
    // through each petal apex and the petal count visibly matches the
    // outline's side count.
    renderPolygonClosed(r, V);
  }

  // Scale each vertex of q.v toward q's center by `factor`. Because every
  // vertex of a CycP sits on the circumscribed packing circle (pack()
  // calls PattC.bPoly with tau = 1.0, so q.v is anchored to the full
  // packing circle), this produces a smaller similar polygon at radius
  // factor * R, with vertices on the same radials. The rosone draws use
  // this with the tau slider as the factor to scale star/motif size as
  // a fraction of the enclosing packing circle.
  GPoint[] scaleVerticesTowardCenter(CycP q, float factor) {
    GPoint[] out = new GPoint[q.n];
    for (int i = 0; i < q.n; ++i) {
      GPoint v = q.v.get(i);
      out[i] = new GPoint(q.x + (v.x - q.x) * factor, q.y + (v.y - q.y) * factor);
    }
    return out;
  }

  // Project `p` onto the ray from `c` through `p`, scaled so the result is
  // exactly `targetR` away from `c`. Used to place each pentagonal cell's
  // apex at a chosen ring radius along the bisector of its base edge.
  GPoint pullToRadius(GPoint p, GPoint c, float targetR) {
    float dx = p.x - c.x, dy = p.y - c.y;
    float r = sqrt(dx * dx + dy * dy);
    if (r < 1e-6f) return new GPoint(c.x + targetR, c.y);
    float k = targetR / r;
    return new GPoint(c.x + dx * k, c.y + dy * k);
  }

  // Normalize the lambda slider's [0.3, 0.5] range into a "sharpness"
  // parameter S ∈ [0, 1] that every rosone interprets as "how pointed
  // the star points should look". S = 0 → blunt, S = 1 → sharp/deep.
  // Default λ = 0.42 → S = 0.6, a moderately sharp look.
  float lambdaSharpness() {
    return constrain((lambda - 0.3f) / 0.2f, 0.0f, 1.0f);
  }

  // Inner-ring radius as a fraction of the packing circle, clamped so it
  // never reaches the outer rosette (whose fraction is tau). The clamp
  // keeps the inner star strictly inside the outer star even when the
  // user slides Tau higher than Star Size — instead of exploding outside,
  // the inner ring caps just inside the outer one.
  float effectiveInnerFactor() {
    return constrain(innerTau, 0.0f, tau * 0.95f);
  }

  // λ-aware star skip picker. Interpolates target skip from 2 (blunt,
  // near polygon) to ⌊(n-1)/2⌋ (deepest possible {n/skip} star) by S,
  // then walks outward from `target` to find a coprime skip so the
  // chord star traces a single connected line. Falls back to `target`
  // (drawStarPolygon handles compound stars) if no coprime skip is
  // found in range.
  int chooseStarSkipLambda(int n, float S) {
    if (n < 4) return 1;
    int maxSkip = (n - 1) / 2;
    int target = round(lerp(2, maxSkip, S));
    target = constrain(target, 2, maxSkip);
    for (int delta = 0; delta <= maxSkip; ++delta) {
      int up   = target + delta;
      int down = target - delta;
      if (up   >= 2 && up   <= maxSkip && gcd2(n, up)   == 1) return up;
      if (down >= 2 && down <= maxSkip && gcd2(n, down) == 1) return down;
    }
    return max(2, target);
  }

  // Pick a star-polygon skip {n/skip} that produces a visually pleasing
  // star: large enough to look pointy (skip > 1), but coprime-ish with n
  // so the polygon traces a single connected line rather than collapsing
  // to a smaller regular polygon. We aim for skip ≈ ⌈n/3⌉ which gives
  // 6→2 (hexagram), 8→3 (octagram), 10→3 (decagram), etc., then walk
  // outward to find a coprime skip when ⌈n/3⌉ shares a factor with n.
  int chooseStarSkip(int n) {
    if (n < 4) return 1;
    int target = (n + 2) / 3;          // ⌈n/3⌉
    if (target < 2) target = 2;
    int maxSkip = (n - 1) / 2;
    if (target > maxSkip) target = maxSkip;
    for (int delta = 0; delta <= maxSkip; ++delta) {
      int up   = target + delta;
      int down = target - delta;
      if (up >= 2 && up <= maxSkip && gcd2(n, up) == 1) return up;
      if (down >= 2 && down <= maxSkip && gcd2(n, down) == 1) return down;
    }
    // No coprime skip found in range → fall back to ⌈n/3⌉; drawStarPolygon
    // handles compound stars via multi-traversal so this still draws.
    return max(2, target);
  }

  int gcd2(int a, int b) {
    while (b != 0) { int t = b; b = a % b; a = t; }
    return a;
  }

  // Draw a {n/skip} star polygon through `pts`. When gcd(n, skip) > 1 the
  // single traversal would close after only n/gcd vertices, leaving the
  // others unvisited — so we restart at each unvisited index, producing
  // the correct compound (e.g. {6/2} = hexagram = two interlocked tris).
  void drawStarPolygon(Renderer r, GPoint[] pts, int skip) {
    int n = pts.length;
    if (n < 2 || skip < 1) return;
    boolean[] seen = new boolean[n];
    for (int start = 0; start < n; ++start) {
      if (seen[start]) continue;
      int idx = start;
      do {
        seen[idx] = true;
        int next = (idx + skip) % n;
        r.line(pts[idx].x, pts[idx].y, pts[next].x, pts[next].y);
        idx = next;
      } while (idx != start);
    }
  }

  void drawL() {
    pa.pushStyle();
    pa.noStroke();
    pa.fill(250, 250, 250);
    pa.rect(0, 0, drawW / 2, drawH);
    pa.fill(220, 220, 220);
    for (int x = 0; x <= drawW / 2; x += grid) {
      for (int y = 0; y <= drawH; y += grid) {
        pa.ellipse(x, y, 2, 2);
      }
    }
    pa.noFill();
    pa.stroke(72, 72, 72);
    pa.strokeWeight(0.5f);
    for (int t = 0; t < mesh.tri.size(); t++) {
      int[] T = mesh.tri.get(t);
      for (int i = 0; i < 3; i++) {
        GPoint a = mesh.vert.get(T[i]), b = mesh.vert.get(T[(i + 1) % 3]);
        pa.line(a.x, a.y, b.x, b.y);
      }
    }
    pa.strokeWeight(1.5f);
    pa.stroke(50, 50, 50);
    for (int e = 0; e < mesh.conEdge.size(); e++) {
      int[] c = mesh.conEdge.get(e);
      GPoint a = mesh.vert.get(c[0]), b = mesh.vert.get(c[1]);
      pa.line(a.x, a.y, b.x, b.y);
    }
    int n = mesh.numPoints();
    for (int i = 0; i < n; i++) {
      GPoint p0 = mesh.vert.get(i);
      int c0 = vtxCol(i, n);
      if (i < mesh.vertProps.size() && mesh.vertProps.get(i).boundary) {
        pa.stroke(255);
        pa.strokeWeight(1.5f);
        pa.fill(c0);
      } else {
        pa.noStroke();
        pa.fill(c0);
      }
      pa.ellipse(p0.x, p0.y, 8, 8);
    }
    if (mode == 1 && sel >= 0) {
      pa.stroke(50, 50, 50);
      pa.strokeWeight(2);
      GPoint a = mesh.vert.get(sel);
      pa.line(a.x, a.y, mx(), my());
    }
    pa.popStyle();

    // Toolbar painted last so it sits above the mesh + grid + rubber-band.
    drawCanvasToolbar();
  }

  void pack() {
    BoundingBox bb = computeBoundingBox(mesh);
    float sB = max(bb.width, bb.height);
    float sc = sB == 0 ? 1.0f : (0.42f * drawW) / sB;
    int n = mesh.numPoints();
    for (int i = 0; i < n; i++) {
      VertProperty vp = mesh.vertProps.get(i);
      if (vp.center == null) continue;
      GPoint c = vp.center;
      int col = vtxCol(i, n);
      PattC pc = new PattC(
        i, drawW * 0.75f + (c.x - bb.center.x) * sc, drawH * 0.5f + (c.y - bb.center.y) * sc, vp.radius * sc * 2, vp.boundary, col);
      pCirc.put(i, pc);
      if (shPack) {
        // Packing-circle overlay. Painted UNDER the rosone strokes so
        // the white rosone lines sit clearly on top. Colors are tuned
        // for the dark gray (83, 83, 83) right-canvas background:
        //   - interior cells: amber tint (warm against the gray bg)
        //   - boundary cells: cool light-gray tint (subtler than interior)
        // NOTE: do NOT bracket the pa.fill(...) in its own
        // pushStyle/popStyle — the pop would revert the fill before
        // the ellipse renders, leaving it to paint with the
        // (83, 83, 83) bg fill and thus disappear.
        pa.pushStyle();
        pa.noStroke();
        pa.colorMode(PApplet.RGB, 255);
        if (!vp.boundary) {
          pa.fill(240, 173, 78, 90);
        } else {
          pa.fill(200, 200, 200, 70);
        }
        float cx0 = drawW * 0.75f + (c.x - bb.center.x) * sc;
        float cy0 = drawH * 0.5f + (c.y - bb.center.y) * sc;
        float d = vp.radius * sc * 2;
        pa.ellipse(cx0, cy0, d, d);
        pa.popStyle();
      }
    }
    pcPop(mesh, pCirc);
    pCyc.clear();
    // Build cyclic polygons at the FULL packing-circle radius (tau = 1.0).
    // tau no longer shrinks the polygon itself — each rosone applies tau
    // to its own inner geometry instead, so the slider controls the star
    // size *relative to the enclosing packing circle* (the user's mental
    // model) rather than scaling the whole rosone uniformly.
    for (PattC c : pCirc.values()) {
      if (!c.bd) c.bPoly(1.0f, pCyc);
    }
  }

  void key(int k) {
    if (k == 'v' || k == 'V') { mode = 0; sel = -1; }
    if (k == 'e' || k == 'E') { mode = 1; sel = -1; }
    if (k == PApplet.ENTER) { reset(); }
    if (k == ' ') { reset(); seed(); }
  }

  void reset() { mesh = new Mesh(); sel = -1; markMeshDirty(); }

  void seed() { mesh = new Mesh(); mSeed(); markMeshDirty(); }

  void mSeed() {
    int sp = 10 * grid;
    int r = 8, c = 8, gw = (c - 1) * sp, gh = (r - 1) * sp;
    float cx = drawW / 4.0f, cy = drawH / 2.0f, sx = cx - gw / 2, sy = cy - gh / 2, off = sp / 2.0f;
    for (int i = 0; i < r; i++) for (int j = 0; j < c; j++) mesh.addPoint(new GPoint(sx + j * sp, sy + i * sp));
    for (int i = 0; i < r - 1; i++) for (int j = 0; j < c - 1; j++) mesh.addPoint(new GPoint(sx + off + j * sp, sy + off + i * sp));
  }

  int mx() { return pa.mouseX - xOff; }
  int my() { return pa.mouseY - yOff; }

  void mouseP() {
    // The toolbar lives inside the canvas's bottom-left corner, so a
    // click on a toolbar button arrives here before any vertex logic
    // can fire. Consume it and switch interaction mode.
    int tb = canvasToolbarHit(pa.mouseX, pa.mouseY);
    if (tb >= 0) { setInteraction(tb); return; }

    int lmx = mx(), lmy = my();
    if (lmy > drawH) return;
    if (lmx > drawW / 2) return;

    // Erase: a click directly on an existing vertex deletes it. No grid
    // snap (we want the user to be able to hit any visible dot), no
    // drag, no add. mode (edge-toggle) is ignored.
    if (interaction == I_ERASE) {
      for (int i = 0; i < mesh.numPoints(); i++) {
        if (PApplet.dist(mesh.vert.get(i).x, mesh.vert.get(i).y, lmx, lmy) < 7) {
          mesh.removePoint(i);
          sel = -1;
          markMeshDirty();
          return;
        }
      }
      return;
    }

    // Draw + Move + (legacy) Edge all start by trying to pick up an
    // existing vertex near the grid-snapped click point.
    float sx = round(lmx / (float) grid) * grid, sy = round(lmy / (float) grid) * grid;
    for (int i = 0; i < mesh.numPoints(); i++) {
      if (PApplet.dist(mesh.vert.get(i).x, mesh.vert.get(i).y, sx, sy) < 7) {
        sel = i;
        // Back-compat shortcut: Shift+click in Draw also deletes the
        // vertex. Disabled in Move/Erase so the toolbar mode stays the
        // source of truth.
        if (interaction == I_DRAW && mode == 0
            && pa.keyPressed && pa.key == PApplet.CODED && pa.keyCode == PApplet.SHIFT) {
          mesh.removePoint(i);
          sel = -1;
          markMeshDirty();
        }
        return;
      }
    }

    // No vertex under the cursor.
    //  - Draw: drop a new vertex on the snap point.
    //  - Move: nothing to do — the drag has nothing to drag.
    //  - Edge (keyboard 'e'): cancel any in-progress edge.
    if (interaction == I_DRAW && mode == 0) {
      boolean ok = true;
      for (GPoint p0 : mesh.vert) { if (PApplet.dist(p0.x, p0.y, sx, sy) < 5) { ok = false; break; } }
      if (ok) { mesh.addPoint(new GPoint(sx, sy)); markMeshDirty(); }
    } else if (mode == 1) {
      sel = -1;
    }
  }

  void mouseD() {
    // Erase has no drag concept, and the legacy edge mode (mode==1)
    // never dragged either — both Draw and Move drag the picked vertex.
    if (interaction == I_ERASE) return;
    if (mode != 0 || sel < 0) return;
    int lmx = mx(), lmy = my();
    if (lmy > drawH) return;
    int nx = min(drawW / 2 - 10, max(10, round(lmx / (float) grid) * grid));
    int ny = min(drawH - 10, max(10, round(lmy / (float) grid) * grid));
    for (GPoint p0 : mesh.vert) { if (p0 == mesh.vert.get(sel)) continue; if (PApplet.dist(p0.x, p0.y, nx, ny) < 5) return; }
    mesh.setPoint(sel, new GPoint(nx, ny));
    markMeshDirty();
  }

  void mouseR() {
    int lmx = mx(), lmy = my();
    if (lmy <= drawH && mode == 1 && sel >= 0) {
      // Legacy edge-mode release: drop a constraint between sel and
      // whichever vertex is under the cursor. Untouched by interaction
      // mode — Move/Erase have mode==0 so this branch is inert there.
      int t = -1;
      for (int i = 0; i < mesh.numPoints(); i++) {
        if (PApplet.dist(mesh.vert.get(i).x, mesh.vert.get(i).y, lmx, lmy) < 7) { t = i; break; }
      }
      if (t >= 0 && t != sel) { mesh.addConstraint(sel, t); markMeshDirty(); }
    }
    sel = -1;
  }

  void setGraph(int k) {
    graphKind = k;
    mesh = new Mesh();
    int margin = 4 * grid, sp = 8 * grid;
    float cx = drawW / 4.0f, cy = drawH / 2.0f;
    if (k == 0) {
      int n = triSz, rows = n, cols = n;
      float gw = (cols - 1) * sp, gh = (rows - 1) * sp, sx = cx - gw / 2, sy = cy - gh / 2;
      int[][] g = new int[rows][cols];
      for (int i = 0; i < rows; i++) for (int j = 0; j < cols; j++) { int v = mesh.vert.size(); g[i][j] = v; mesh.addPoint(new GPoint(sx + j * sp, sy + i * sp)); }
      for (int j = 0; j < cols - 1; j++) mesh.addConstraint(g[0][j], g[0][j + 1]);
      for (int j = 0; j < cols - 1; j++) mesh.addConstraint(g[rows - 1][j], g[rows - 1][j + 1]);
      for (int i = 0; i < rows - 1; i++) mesh.addConstraint(g[i][0], g[i + 1][0]);
      for (int i = 0; i < rows - 1; i++) mesh.addConstraint(g[i][cols - 1], g[i + 1][cols - 1]);
    } else if (k == 1) {
      // King's Graph — rows×cols main grid + (rows-1)×(cols-1) cell-
      // center points (the offset "queen-move" lattice). Only the
      // perimeter is constrained; Delaunay handles the interior, which
      // naturally produces the 8-neighbour (king-move) triangulation
      // because every center point sits equidistant from its 4 corner
      // neighbours. Ports constelation/sketch.js#generateKingsGraph.
      int n = kSz, rows = n, cols = n;
      float gw = (cols - 1) * sp, gh = (rows - 1) * sp, sx = cx - gw / 2, sy = cy - gh / 2;
      int[][] g = new int[rows][cols];
      for (int i = 0; i < rows; i++) for (int j = 0; j < cols; j++) { int v = mesh.vert.size(); g[i][j] = v; mesh.addPoint(new GPoint(sx + j * sp, sy + i * sp)); }
      for (int i = 0; i < rows - 1; i++) for (int j = 0; j < cols - 1; j++) {
        mesh.addPoint(new GPoint(sx + (j + 0.5f) * sp, sy + (i + 0.5f) * sp));
      }
      for (int j = 0; j < cols - 1; j++) mesh.addConstraint(g[0][j], g[0][j + 1]);
      for (int j = 0; j < cols - 1; j++) mesh.addConstraint(g[rows - 1][j], g[rows - 1][j + 1]);
      for (int i = 0; i < rows - 1; i++) mesh.addConstraint(g[i][0], g[i + 1][0]);
      for (int i = 0; i < rows - 1; i++) mesh.addConstraint(g[i][cols - 1], g[i + 1][cols - 1]);
    } else if (k == 2) {
      // Triangulated Spider Graph — `numLayers` concentric rings of
      // `pointsPerLayer` points around a center vertex, fully
      // triangulated with radial spokes, ring chords, and cross-layer
      // diagonals. Produces the heptagonal/octagonal "net" pattern.
      // Ports constelation/sketch.js#generateSpiderGraph.
      int numLayers = sLay, pointsPerLayer = sPt;
      float spMargin = grid * 2;
      float maxRadius = min(drawW / 2.0f - 2 * spMargin, drawH - 2 * spMargin) / 2.0f;
      float outerRadius = maxRadius * 0.85f;

      int centerIdx = mesh.vert.size();
      mesh.addPoint(new GPoint(cx, cy));

      int[][] layers = new int[numLayers + 1][];
      layers[0] = new int[] { centerIdx };

      for (int layer = 1; layer <= numLayers; layer++) {
        float layerRadius = ((float) layer / numLayers) * outerRadius;
        int[] layerIdx = new int[pointsPerLayer];
        for (int i = 0; i < pointsPerLayer; i++) {
          float angle = (i * TWO_PI) / pointsPerLayer - HALF_PI;
          float px = cx + layerRadius * cos(angle);
          float py = cy + layerRadius * sin(angle);
          layerIdx[i] = mesh.vert.size();
          mesh.addPoint(new GPoint(px, py));
        }
        layers[layer] = layerIdx;
      }

      // Outer ring constraint (closes the boundary so the CDT respects it).
      int[] outerLayer = layers[numLayers];
      for (int i = 0; i < outerLayer.length; i++) {
        mesh.addConstraint(outerLayer[i], outerLayer[(i + 1) % outerLayer.length]);
      }

      // Center → layer-1 spokes + layer-1 ring edges.
      for (int i = 0; i < layers[1].length; i++) {
        mesh.addConstraint(centerIdx, layers[1][i]);
        mesh.addConstraint(layers[1][i], layers[1][(i + 1) % layers[1].length]);
      }

      // Cross-layer triangulation: between each pair of adjacent
      // layers, add the four constraints that pin two triangles per
      // sector (inner→outer, outer→innerNext, outer→outerNext,
      // outerNext→innerNext) so the band stays a clean net even if
      // the Delaunay step would otherwise pick different diagonals.
      for (int layer = 1; layer < numLayers; layer++) {
        int[] inner = layers[layer];
        int[] outer = layers[layer + 1];
        for (int i = 0; i < inner.length; i++) {
          int innerNext = (i + 1) % inner.length;
          int outerNext = (i + 1) % outer.length;
          mesh.addConstraint(inner[i], outer[i]);
          mesh.addConstraint(outer[i], inner[innerNext]);
          mesh.addConstraint(outer[i], outer[outerNext]);
          mesh.addConstraint(outer[outerNext], inner[innerNext]);
        }
      }
    } else {
      for (int i = 0; i < rN; i++) {
        float rx = pa.random(margin, drawW / 2f - margin), ry = pa.random(margin, drawH - margin);
        mesh.addPoint(new GPoint(rx, ry));
      }
    }
    mesh.recompute();
    meshDirty = false; // recompute() we just ran is authoritative
    if (DEBUG_LOG) println("    [LOG] setGraph(" + k + "): points=" + mesh.numPoints()
      + " tris=" + mesh.tri.size());
  }
}
