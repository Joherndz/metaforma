// DragSlider — a minimal horizontal slider that we fully control.
//
// Why this exists: ControlP5's Slider / Numberbox have awkward drag UX that
// we kept fighting with (no visible thumb, tiny hit target, or drag requiring
// an exact-hit on an invisible strip). Writing our own slider is <150 lines
// and gives us exactly the "grab the ball and drag it" behavior users expect.
//
// Usage: buildUI() creates DragSliders and stashes them in UI.pde's `sliders`
// map. PortolanEngineV3.pde's draw() calls s.draw(this) after card chrome is
// painted, and its mouse callbacks forward events to sliders *before* the
// PortolanApp so a click-on-slider never reaches the drawing canvas.
class DragSlider {
  // Name matches the ControlP5 W_* constant for the widget this replaces —
  // UI.pde switches on it in onSliderChange() to route value changes to the app.
  String name;

  // Geometry (top-left of the full row; track itself is inset).
  float x, y, w, h;

  // Value range and current value.
  float minV, maxV, value;
  int decimals;        // how many digits to display (0 for integers)
  boolean integerSnap; // true → value is rounded on every update

  // Display.
  String label;
  boolean visible = true;
  boolean dragging = false;

  // Optional hover tooltip. When non-null, an "(i)" icon is rendered next
  // to the label and hovering it shows `tooltip` in a small dark bubble.
  // The actual bubble is painted by drawTooltipIfHover() in a separate
  // pass so it draws above all other widgets — see UI.drawSliderTooltips.
  String tooltip = null;
  // Cached center + radius of the (i) icon, written in draw() and read by
  // hoverInfo() / drawTooltipIfHover() on the same frame.
  float infoCx = -1, infoCy = -1, infoR = 0;

  // When true (default), onSliderChange fires on every drag tick so the
  // mesh/pattern update continuously while you scrub. When false, it fires
  // only on release — useful for sliders whose change triggers expensive
  // work (e.g. a full mesh.recompute after setGraph).
  boolean liveUpdate = true;

  DragSlider setLiveUpdate(boolean v) { this.liveUpdate = v; return this; }
  DragSlider setTooltip(String t) { this.tooltip = t; return this; }

  // Styling constants (matched to the right-panel "soft gray" theme in
  // UI.pde — see THEME_BTN_* / THEME_BORDER for related values).
  // FILL_COLOR is set equal to TRACK_COLOR so the whole track reads as a
  // single light-gray bar; the only position cue is the thumb circle,
  // which keeps a white fill against a medium-gray ring.
  final int TRACK_COLOR    = 0xffd6d6d6;  // single-tone gray track
  final int FILL_COLOR     = 0xffd6d6d6;  // (intentionally identical to TRACK_COLOR)
  final int THUMB_FILL     = 0xffffffff;  // white ball
  final int THUMB_STROKE   = 0xff8e8e8e;  // soft gray ring around the ball
  final int THUMB_R        = 8;
  final int HIT_PAD        = 6;   // extra vertical slop so the track is easy to grab

  DragSlider(String name, float x, float y, float w, float h,
             float minV, float maxV, float value,
             int decimals, boolean integerSnap, String label) {
    this.name = name;
    this.x = x; this.y = y; this.w = w; this.h = h;
    this.minV = minV; this.maxV = maxV;
    this.decimals = decimals;
    this.integerSnap = integerSnap;
    this.label = label;
    this.value = clampAndSnap(value);
  }

  float clampAndSnap(float v) {
    float c = constrain(v, minV, maxV);
    if (integerSnap) c = round(c);
    return c;
  }

  void setValue(float v) { value = clampAndSnap(v); }

  // Is (mx,my) inside the clickable area for this slider? We include vertical
  // padding so the user doesn't have to hit the 2 px track exactly.
  boolean hit(float mx, float my) {
    if (!visible) return false;
    return mx >= x && mx <= x + w
        && my >= y - HIT_PAD && my <= y + h + HIT_PAD;
  }

  // Called by PortolanEngineV3.pde's mousePressed.
  // Returns true if this slider took ownership of the drag.
  boolean press(float mx, float my) {
    // Clicks on the (i) info icon are absorbed (no drag, no fall-through).
    // The bottom half of the icon overlaps the slider's vertical hit pad,
    // so this prevents accidental scrubbing when poking the icon.
    if (hoverInfo(mx, my)) return true;
    if (!hit(mx, my)) return false;
    dragging = true;
    return updateFromMouse(mx);
  }

  // Called while dragging.
  boolean drag(float mx, float my) {
    if (!dragging) return false;
    updateFromMouse(mx);
    return true;
  }

  // Called on mouse release. Returns true iff we were dragging.
  boolean release() {
    boolean was = dragging;
    dragging = false;
    return was;
  }

  // Returns true if the value actually changed.
  boolean updateFromMouse(float mx) {
    float t = constrain((mx - x) / w, 0, 1);
    float newV = clampAndSnap(lerp(minV, maxV, t));
    if (newV == value) return false;
    value = newV;
    return true;
  }

  // Render the slider. `p` is the sketch (PApplet).
  void draw(PApplet p) {
    if (!visible) return;

    float trackY = y + h / 2.0f;
    float t = (maxV == minV) ? 0 : (value - minV) / (maxV - minV);
    float tx = x + t * w;

    // Caption (label left, current value right) above the track.
    p.textSize(11);
    p.fill(UI_LABEL_COLOR);
    p.textAlign(p.LEFT, p.BASELINE);
    p.text(label, x, y - 4);
    p.textAlign(p.RIGHT, p.BASELINE);
    p.text(formatValue(), x + w, y - 4);

    // Optional "(i)" info icon next to the label. When the user hovers
    // it, drawTooltipIfHover() (called by UI.drawSliderTooltips after
    // cp5.draw) paints the tooltip body. We only stash the icon center +
    // radius here — the icon itself is a small ringed circle with a
    // lowercase "i" inside.
    if (tooltip != null && tooltip.length() > 0) {
      float lblW = p.textWidth(label);
      infoR = 6;
      infoCx = x + lblW + 8 + infoR;
      // Center the icon on the cap-height of the label so it doesn't sit
      // visually low next to a glyph like "τ" or "λ".
      infoCy = y - 4 - 4;
      p.noFill();
      p.stroke(UI_LABEL_COLOR);
      p.strokeWeight(1);
      p.ellipse(infoCx, infoCy, infoR * 2, infoR * 2);
      p.noStroke();
      p.fill(UI_LABEL_COLOR);
      p.textAlign(p.CENTER, p.CENTER);
      p.textSize(8);
      p.text("i", infoCx, infoCy + 1);
      p.textSize(11);
      p.textAlign(p.LEFT, p.BASELINE);
    } else {
      infoCx = -1;
      infoCy = -1;
    }

    // Track (full width, unfilled portion).
    p.strokeWeight(4);
    p.stroke(TRACK_COLOR);
    p.line(x, trackY, x + w, trackY);

    // Filled portion (from left up to thumb).
    p.stroke(FILL_COLOR);
    p.line(x, trackY, tx, trackY);

    // Thumb.
    p.strokeWeight(2);
    p.stroke(THUMB_STROKE);
    p.fill(THUMB_FILL);
    p.ellipse(tx, trackY, THUMB_R * 2, THUMB_R * 2);

    // Reset stroke weight so we don't leak into later drawing.
    p.strokeWeight(1);
    p.noStroke();
  }

  String formatValue() {
    if (integerSnap || decimals == 0) return str((int) value);
    // Use Java's String.format so we don't pull in Processing's locale.
    return String.format(java.util.Locale.US, "%." + decimals + "f", value);
  }

  // True when the cursor is inside the (i) icon's clickable area.
  boolean hoverInfo(float mx, float my) {
    if (!visible || tooltip == null || infoCx < 0) return false;
    float dx = mx - infoCx, dy = my - infoCy;
    // Slightly larger hit radius than the visible ring so the icon is
    // easy to land on even with a 12 px circle.
    float hitR = infoR + 3;
    return dx * dx + dy * dy <= hitR * hitR;
  }

  // Tooltip body — painted in a separate pass after every other widget
  // has drawn so it appears above sliders, buttons, and ControlP5
  // dropdowns. Lines are split on '\n' and the bubble auto-sizes to the
  // longest line. The bubble is positioned to the right of the icon,
  // flipping or clamping if it would run past the window edge.
  void drawTooltipIfHover(PApplet p) {
    if (!hoverInfo(p.mouseX, p.mouseY)) return;
    if (tooltip == null) return;

    String[] lines = tooltip.split("\n");
    p.textSize(11);
    p.textAlign(p.LEFT, p.TOP);

    float maxLineW = 0;
    for (String ln : lines) {
      float lw = p.textWidth(ln);
      if (lw > maxLineW) maxLineW = lw;
    }
    float padX = 10, padY = 8, lineH = 14;
    float bw = maxLineW + padX * 2;
    float bh = lines.length * lineH + padY * 2;

    // Default to the right of the icon.
    float bx = infoCx + infoR + 6;
    float by = infoCy - bh / 2.0f;

    // Flip to the left if the bubble would run off the right edge.
    if (bx + bw > p.width - 4) bx = infoCx - infoR - 6 - bw;
    // Clamp to top/bottom.
    if (by < 4) by = 4;
    if (by + bh > p.height - 4) by = p.height - bh - 4;

    p.noStroke();
    p.fill(40, 40, 40, 235);
    p.rect(bx, by, bw, bh, 4);
    p.fill(255);
    for (int i = 0; i < lines.length; i++) {
      p.text(lines[i], bx + padX, by + padY + i * lineH);
    }
    p.textAlign(p.LEFT, p.BASELINE);
  }
}
