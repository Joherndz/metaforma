// Top-level constants (fields of the sketch class). Processing does not allow
// `static` on classes defined in .pde tabs because they compile as inner
// classes, so we expose settings as plain top-level final fields and reference
// them by bare name from any tab / inner class.

// Canvas / grid
final int CANVAS_W = 1200;
final int CANVAS_H = 800;
final int GRID_SIZE = 5;
// Rendering density is now selected at runtime via displayDensity() inside
// settings(), so we no longer expose a hard-coded PIXEL_DENSITY here.

// UI side panel (right-hand column only). Mesh draws at canvas-local coords
// 0..CANVAS_W so no translation is needed; the control column lives in
// absolute window coords to the right of the drawing area.
final int RIGHT_PANEL_W = 340;
final int WINDOW_W = CANVAS_W + RIGHT_PANEL_W;
// Legacy name retained so PortolanApp's mouse offset stays 0 (drawing starts
// at x=0). The controls now live entirely on the right.
final int LEFT_PANEL_W = 0;

// Top banner ("MetaForma" title + description) drawn above the canvas.
// The canvas + cards both sit BELOW it, so the window grows by BANNER_H.
// Mesh point coordinates remain in 0..CANVAS_H — drawAll() translates the
// canvas down by yOff so the mesh's (0,0) lands at window (0, BANNER_H).
final int BANNER_H = 50;
// Right-panel total height needs to fit:
//   BANNER_H (50) + 12 (gap) + UI_ENC_H (320) + 12 (gap) + UI_DEC_H (442) = 836
// The canvas itself only needs BANNER_H + CANVAS_H = 850, so the canvas
// extends slightly past the bottom of Card 2 — the leftover 14 px below
// Card 2 is the harmless cream strip you see in the bottom-right corner.
// (Card 2 used to be 50 px taller to fit a Type-of-Shape dropdown; that
// dropdown is gone now that Rosone 4 is the only motif, so the panel
// got the 50 px back.)
final int WINDOW_H = 850;

// Pattern parameters
final float TAU_DEFAULT = 1.0f;
final float LAMBDA_DEFAULT = 0.42f;
// Inner-circle radius / packing-circle radius. Default 0.30 keeps every
// rosone's inner ring well inside its mid/outer rings at startup
// (Rosone 2 used to hardcode INNER_R_F = 0.30, so this preserves a
// familiar look). Clamped at draw time so it never exceeds tau (the
// outer rosette's fraction of the packing circle).
final float INNER_TAU_DEFAULT = 0.30f;

// Flip DEBUG_LOG to true when diagnosing Mesh / setGraph behavior. It's
// kept off by default because each println flushes to the Processing
// console synchronously and those flushes dominate the frame time when
// dragging a slider across an integer range.
final boolean DEBUG_LOG = false;

// Graph defaults
final int TRI_SIZE_DEF = 10;
final int KING_SIZE_DEF = 10;
final int SPIDER_LAYERS_DEF = 3;
final int SPIDER_POINTS_DEF = 8;
final int RAND_POINTS_DEF = 30;
