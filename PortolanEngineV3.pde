// MetaForma — Processing port of constelation/ with ControlP5 side panels.
// (Sketch folder is still named PortolanEngineV3 because Processing derives
// the main class name from the folder; the in-app title displayed to the
// user is "MetaForma".)
// Install the ControlP5 library once via Sketch → Import Library → Add Library
// (search "ControlP5" by Andreas Schlegel).

import controlP5.*;

PortolanApp app;
ControlP5 cp5;
String setupError = null;

// Banner content rendered at the top of the window in drawBanner().
final String APP_TITLE = "MetaForma";
final String APP_DESCRIPTION = "Encoding and transforming Venetian ornamental geometries through a generative system";

void settings() {
  size(WINDOW_W, WINDOW_H);
  // Use the display's native density (2 on Retina, 1 otherwise). pixelDensity
  // silently caps at whatever the device supports, so asking for the actual
  // display density gives us the crispest output without surprises.
  pixelDensity(displayDensity());
  // smooth(N): N = samples per pixel for MSAA. 2 is the Processing default;
  // 8 is the max and gives the nicest edges on strokes and glyphs.
  smooth(8);
}

void setup() {
  try {
    // Real TTF font for the sketch. Processing's default (a tiny bitmap
    // "Lucida Sans") pixelates badly once you scale it. createFont loads a
    // system TrueType font which is then rendered through the vector path,
    // so glyph edges get antialiased together with the rest of the scene.
    PFont uiFont = createFont("Helvetica", 14, true);
    textFont(uiFont);

    app = new PortolanApp(this);
    app.xOff = LEFT_PANEL_W;
    app.yOff = BANNER_H;
    surface.setTitle(APP_TITLE);
    cp5 = new ControlP5(this);
    // Apply the same font to every ControlP5 widget caption / value label so
    // slider labels, button titles, and numberbox values are crisp too.
    cp5.setFont(uiFont, 11);
    // Render ControlP5 widgets manually inside draw() instead of after it
    // returns. Lets us paint slider tooltips on TOP of cp5 widgets — see
    // the call sequence at the bottom of draw().
    cp5.setAutoDraw(false);
    // Seed cp5's default color palette BEFORE buildUI so widgets that
    // bake their colors at creation time (ScrollableList items in
    // particular) inherit the gray dropdown theme. applyPanelTheme()
    // below then overrides bar/button/toggle bgs as needed; the option
    // items keep these gray defaults because they're snapshot when
    // addItems(...) runs.
    cp5.setColorBackground(THEME_DD_BG);
    cp5.setColorForeground(THEME_DD_HOVER);
    cp5.setColorActive(THEME_DD_ACTIVE);
    cp5.setColorCaptionLabel(THEME_BTN_LABEL);
    cp5.setColorValueLabel(THEME_BTN_LABEL);
    buildUI(cp5, app);
    applyPanelTheme(cp5);
    app.runSetup();
    syncUIFromApp(cp5, app);
    noLoop();
  } catch (Throwable t) {
    setupError = t.getClass().getSimpleName() + ": " + t.getMessage();
    println("[ERR] setup() threw:");
    t.printStackTrace();
  }
}

void draw() {
  background(245);

  // 1) Canvas drawing first. PortolanApp.drawAll() calls pa.background(255)
  //    which wipes the entire window, including any panel chrome painted
  //    before it — so we paint the right panel AFTER drawAll. The fallback
  //    error handler still paints inside the canvas area, where the right
  //    panel will overdraw it cleanly.
  if (app != null) {
    try {
      app.drawAll();
    } catch (Throwable t) {
      println("[ERR] drawAll() threw:");
      t.printStackTrace();
      fill(255);
      rect(0, BANNER_H, CANVAS_W, CANVAS_H);
      fill(200, 0, 0);
      textSize(14);
      textAlign(LEFT, BASELINE);
      text("drawAll() error: " + t.getClass().getSimpleName() + " — " + t.getMessage(), 20, BANNER_H + 30);
    }
  }

  // 2) Top banner — title + description rendered across the entire
  //    window width above the canvas. Painted after drawAll because
  //    pa.background(255) inside drawAll wipes the entire window.
  drawBanner();

  // 3) Right control column background + cards + inner sub-boxes. Drawn
  //    bottom-up: column fill → cards → inset boxes → ControlP5 widgets
  //    → custom DragSliders → tooltip pass.
  noStroke();
  fill(247);
  rect(CANVAS_W, BANNER_H, RIGHT_PANEL_W, WINDOW_H - BANNER_H);

  drawPanelCard(CANVAS_W + 12, UI_ENC_Y1, RIGHT_PANEL_W - 24, UI_ENC_H, "Graphical Encoding");
  drawPanelCard(CANVAS_W + 12, UI_ENC_Y2 + 12, RIGHT_PANEL_W - 24, UI_DEC_H, "Generated Pattern");

  drawPanelInnerBox(UI_BOX_X, UI_BOX1_Y, UI_BOX_W, UI_BOX1_H);
  drawPanelInnerBox(UI_BOX_X, UI_BOX2_Y, UI_BOX_W, UI_BOX2_H);
  drawPanelInnerBox(UI_BOX_X, UI_BOX3_Y, UI_BOX_W, UI_BOX3_H);

  // 3) Custom DragSliders + CheckToggles. Drawn BEFORE the cp5 widgets
  //    so when a dropdown is expanded its option list paints on top of
  //    (and fully covers) anything it overlaps. Without this ordering
  //    the slider thumbs / toggle boxes visibly bleed through the open
  //    list.
  drawSliders(this);
  drawToggles(this);

  // 4) ControlP5 widgets (manual draw; auto-draw is disabled in setup).
  if (cp5 != null) cp5.draw();

  // 5) Thin outlines around buttons + toggle boxes — drawn AFTER cp5
  //    so the strokes land on top of the widget fills (otherwise cp5's
  //    own painting would erase them).
  drawWidgetBorders(this);
  // Dropdown bars get the same 1 px outline plus a manual chevron arrow
  // (ControlP5's ScrollableList doesn't render one). When the list is
  // expanded, the outline grows to wrap the option items too.
  drawDropdownChrome(this);

  // 6) Slider hover tooltips — last pass, so any (i) bubble paints on
  //    top of every other widget (including expanded dropdowns).
  drawSliderTooltips(this);

  // 7) Canvas-toolbar tooltip (Draw / Move / Erase). Same idea — drawn
  //    last so the bubble floats above the canvas content.
  if (app != null) app.drawCanvasToolbarTooltip();

  if (app == null) {
    fill(200, 0, 0);
    textSize(16);
    text("app is NULL. setupError=" + setupError, 20, BANNER_H + 60);
  }
}

// Draw a single card: rounded-ish rectangle with a section title at the top.
void drawPanelCard(int x, int y, int w, int h, String title) {
  noStroke();
  fill(255);
  rect(x, y, w, h, 6);
  stroke(222);
  noFill();
  rect(x, y, w, h, 6);
  noStroke();
  fill(40);
  textSize(13);
  textAlign(LEFT, CENTER);
  text(title, x + 14, y + 20);
  stroke(232);
  line(x + 10, y + 36, x + w - 10, y + 36);
  noStroke();
}

// Top banner: app title + one-line description, separated from the canvas
// by a thin rule. Sized to BANNER_H (50 px) and rendered across the full
// window width so the right-control-column repaint below cleanly butts up
// against it.
void drawBanner() {
  noStroke();
  fill(255);
  rect(0, 0, WINDOW_W, BANNER_H);

  fill(40);
  textSize(15);
  textAlign(LEFT, BASELINE);
  text(APP_TITLE, 18, 22);

  fill(110);
  textSize(11);
  text(APP_DESCRIPTION, 18, 40);

  stroke(220);
  line(0, BANNER_H - 1, WINDOW_W, BANNER_H - 1);
  noStroke();
}

// Inset sub-box used to visually group a cluster of related sliders inside
// a card (e.g. the (τ + λ) box, or the (Zoom + Line Weight + Star Size)
// box). Filled with a slightly darker gray than the card so the grouping
// is obvious without competing with the card's own border. Drawn under
// the sliders — DragSlider.draw() paints the slider track + thumb on top.
void drawPanelInnerBox(int x, int y, int w, int h) {
  noStroke();
  fill(243);
  rect(x, y, w, h, 4);
  stroke(228);
  noFill();
  rect(x, y, w, h, 4);
  noStroke();
}

// Mouse dispatch order on every event:
//   1. DragSliders get first crack (they live in the right panel).
//   2. If no slider consumed it, and the click is inside the drawing canvas,
//      forward to PortolanApp.
//   3. ControlP5 handles clicks on its own widgets through its own listener
//      registration — we don't forward to it manually.
boolean inCanvas() {
  return mouseX >= LEFT_PANEL_W
    && mouseX < LEFT_PANEL_W + CANVAS_W
    && mouseY >= BANNER_H
    && mouseY < BANNER_H + CANVAS_H;
}

void mousePressed() {
  if (togglesMousePressed(mouseX, mouseY)) { redraw(); return; }
  if (slidersMousePressed(mouseX, mouseY)) { redraw(); return; }
  if (app != null && inCanvas()) { app.mouseP(); redraw(); }
}

void mouseDragged() {
  if (slidersMouseDragged(mouseX, mouseY)) { redraw(); return; }
  if (app != null && inCanvas()) { app.mouseD(); redraw(); }
}

void mouseReleased() {
  boolean wasSlider = slidersMouseReleased();
  if (wasSlider) { redraw(); return; }
  if (app != null) { app.mouseR(); redraw(); }
}

// The sketch runs in noLoop() mode, so passive cursor motion doesn't
// normally trigger a redraw. Slider tooltips AND the canvas toolbar
// (Draw / Move / Erase) are hover-driven, though, so we track what the
// cursor is currently over and call redraw() on every transition. We
// compare full references for the slider icon (so moving from one icon
// to another still triggers a redraw) and a simple int for the toolbar
// button index (-1 = nothing).
DragSlider lastHoverIconSlider = null;
int lastHoverCanvasTool = -1;

void mouseMoved() {
  DragSlider current = null;
  for (DragSlider s : sliders.values()) {
    if (s.hoverInfo(mouseX, mouseY)) { current = s; break; }
  }
  int curTool = (app != null) ? app.canvasToolbarHit(mouseX, mouseY) : -1;
  // CheckToggle hover darkens its border slightly; togglesMouseMoved
  // returns true on any enter/leave so we only redraw on a transition.
  boolean toggleHoverChanged = togglesMouseMoved(mouseX, mouseY);
  if (current != lastHoverIconSlider
      || curTool != lastHoverCanvasTool
      || toggleHoverChanged) {
    lastHoverIconSlider = current;
    lastHoverCanvasTool = curTool;
    redraw();
  }
}

void keyPressed() { if (app != null) { app.key(key); redraw(); } }

// Mouse wheel over the right half of the canvas zooms the pattern in/out
// (1.10x per wheel notch), keeping app.rightZoom in sync with the Zoom
// slider so both controls always agree. Wheel events outside the right
// canvas (the left graph editor or the right control column) are ignored.
void mouseWheel(MouseEvent event) {
  if (app == null) return;
  int rightX0 = LEFT_PANEL_W + CANVAS_W / 2;
  int rightX1 = LEFT_PANEL_W + CANVAS_W;
  if (mouseX < rightX0 || mouseX >= rightX1) return;
  if (mouseY < BANNER_H || mouseY >= BANNER_H + CANVAS_H) return;
  float delta = event.getCount();
  float factor = (delta < 0) ? 1.10f : 1.0f / 1.10f;
  float newZoom = constrain(app.rightZoom * factor, 0.5f, 5.0f);
  if (newZoom == app.rightZoom) return;
  app.rightZoom = newZoom;
  DragSlider zs = sliders.get(W_ZOOM);
  if (zs != null) zs.setValue(newZoom);
  redraw();
}
