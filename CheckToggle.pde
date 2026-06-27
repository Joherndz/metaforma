// CheckToggle — a minimal checkbox toggle that we fully control.
//
// Why this exists: ControlP5's Toggle had fragile hit-area behavior in
// this layout. Two toggles laid side-by-side in the same row (Show
// Packing + Show Tiling) cross-triggered one another — clicking on the
// rightmost box's pixels would fire the leftmost toggle's callback.
// The root cause appears to be cp5 including caption-label geometry
// in its hit test, which makes adjacent same-row toggles unreliable.
//
// Rather than fight cp5 further, we replace those two toggles with
// CheckToggle — same pattern as DragSlider replacing cp5.Slider. The
// hit box is exactly the painted square (no label-as-clickable area),
// so the only way to flip Pack is to click directly on Pack's 18x18
// box, and the only way to flip Tile is to click directly on Tile's
// 18x18 box. No cross-talk possible.
//
// Usage: buildUI() creates CheckToggles via addToggle(...) and stashes
// them in UI.pde's `toggles` map. PortolanEngineV3.draw() calls
// drawToggles(this) after the card chrome; mousePressed forwards to
// togglesMousePressed(...) before anything else so a click on a
// toggle box never reaches the canvas or a slider.
class CheckToggle {
  // Name matches the W_* widget constant — onToggleChange() in UI.pde
  // switches on this to route value changes to the app state.
  String name;

  // Top-left of the 18x18 (or whatever `size`) box.
  float x, y;
  int size;

  boolean value;
  String label;
  boolean visible = true;
  // Hover is tracked so the border darkens slightly when the cursor
  // sits over the box. Updated by updateHover(mx, my) from mouseMoved.
  boolean hover = false;

  // Painting palette — matches the gray-toggle theme from UI.pde
  // (THEME_TOG_OFF / THEME_TOG_ON / THEME_BORDER).
  final int BOX_BG_OFF       = 0xffffffff;  // unchecked fill (pure white)
  final int BOX_BG_ON        = 0xff5a5a5a;  // checked fill (dark gray)
  final int BOX_BORDER       = 0xffcfcfcf;  // idle border
  final int BOX_BORDER_HOVER = 0xff8e8e8e;  // hover border (slight darken)
  final int CHECK_MARK       = 0xffffffff;  // checkmark stroke (white on dark bg)

  CheckToggle(String name, float x, float y, int size,
              boolean value, String label) {
    this.name = name;
    this.x = x; this.y = y;
    this.size = size;
    this.value = value;
    this.label = label;
  }

  void setValue(boolean v) { value = v; }
  boolean getValue() { return value; }

  // Hit test is precisely the painted box — the caption label is NOT
  // clickable, so adjacent toggles in the same row cannot cross-trigger
  // one another regardless of label width / padding.
  boolean hit(float mx, float my) {
    if (!visible) return false;
    return mx >= x && mx < x + size && my >= y && my < y + size;
  }

  // Click handler. Returns true iff this toggle was hit (and the value
  // was flipped). Caller is responsible for dispatching the change.
  boolean press(float mx, float my) {
    if (!hit(mx, my)) return false;
    value = !value;
    return true;
  }

  // Refresh hover state and return true if it changed. Drawn-state
  // visible feedback (border darken) only updates when the caller
  // redraws on a true return.
  boolean updateHover(float mx, float my) {
    boolean h = hit(mx, my);
    if (h == hover) return false;
    hover = h;
    return true;
  }

  void draw(PApplet p) {
    if (!visible) return;

    // Box fill — checked = solid dark gray, unchecked = pure white.
    // The two states are deliberately maximally contrasted (and the
    // checkmark adds a second cue when on) so the toggle's state can
    // never be misread, regardless of mouse position.
    p.noStroke();
    p.fill(value ? BOX_BG_ON : BOX_BG_OFF);
    p.rect(x, y, size, size, 2);

    // Border (slightly darker on hover for affordance).
    p.noFill();
    p.stroke(hover ? BOX_BORDER_HOVER : BOX_BORDER);
    p.strokeWeight(1);
    // Inset by 0.5 so the 1 px stroke lands cleanly on integer pixels
    // (same trick as drawWidgetBorders in UI.pde).
    p.rect(x + 0.5f, y + 0.5f, size - 1, size - 1, 2);

    // Checkmark when on — two line segments forming a tick. Endpoints
    // are calculated relative to `size` so the mark scales with the
    // box if we ever change box size.
    if (value) {
      p.stroke(CHECK_MARK);
      p.strokeWeight(2);
      float pad = size * 0.22f;
      float ax = x + pad;                   // bottom of short leg
      float ay = y + size * 0.55f;
      float bx = x + size * 0.42f;          // hinge point
      float by = y + size - pad;
      float cx = x + size - pad;            // top of long leg
      float cy = y + pad + 1;
      p.line(ax, ay, bx, by);
      p.line(bx, by, cx, cy);
    }

    // Caption to the right of the box (vertically centered on the box).
    p.noStroke();
    p.fill(UI_LABEL_COLOR);
    p.textSize(11);
    p.textAlign(p.LEFT, p.CENTER);
    p.text(label, x + size + 8, y + size / 2.0f + 0.5f);
    // Reset alignment so we don't leak into later text drawing.
    p.textAlign(p.LEFT, p.BASELINE);
    p.strokeWeight(1);
  }
}
