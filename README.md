# MetaForma (PortolanEngineV3)

> Encoding and transforming Venetian ornamental geometries through a generative system.

MetaForma is a [Processing](https://processing.org/) sketch that lets you
sketch a small graph on the left canvas (vertices + optional constraint
edges) and watch an ornamental "rosone" pattern get generated on the
right canvas in real time. The rosone is derived from a four-stage
pipeline — Constrained Delaunay Triangulation → circle packing →
cyclic polygons → per-cell motif — so editing the graph immediately
reshapes every cell of the pattern.

> The codebase still contains four rosone variants (`drawRosone{1,2,3,4}`),
> but Rosones 1/2/3 are currently disabled and the shipping UI only
> renders Rosone 4 (the kite/rhombus tessellation). Search for
> `drawCurrentRosone` in `PortolanApp.pde` to re-enable the chooser.

The sketch folder is still named `PortolanEngineV3` because Processing
derives the main class name from the folder; the in-app window title
shown to the user is **MetaForma**.

---

## Running it

1. Install [Processing 4](https://processing.org/download).
2. In Processing, open **Sketch → Import Library → Add Library…** and
   install **ControlP5** by Andreas Schlegel.
3. Open `PortolanEngineV3.pde` (Processing will load every `.pde` tab in
   the folder automatically).
4. Press the **Run** button (▶).

The window opens at `1540 × 886` (canvas + right control column +
banner). Pattern parameters live in `Settings.pde` if you want to tweak
defaults before launch.

---

## Window layout

```
┌──────────────────────────────────────────────────────────────────────┐
│  Banner: "MetaForma" + description                          (BANNER_H)
├───────────────────────────────────┬──────────────────────────────────┤
│                                   │                                  │
│  Left canvas (graph editor)       │  Right canvas (pattern view)     │
│  ┌────────┐                       │  …rosone on dark gray bg…        │
│  │ ░░ ░░ ░ │  grid + mesh +       │                                  │
│  │ ░ V ░░░│  constraints          │                                  │
│  └────────┘                       │                                  │
│                                   │                                  │
│  [✎][⤧][⌫]  ← canvas toolbar      │                                  │
│                                   │                                  │
├───────────────────────────────────┴──────────────────────────────────┤
│                          right control column                        │
│  ┌──  Graphical Encoding ──┐     ┌── Generated Pattern ──┐           │
│  │ Graph Type  ▾           │     │ [τ + λ box]           │           │
│  │ [Size sliders]          │     │ ☐ Pack  ☐ Tile        │           │
│  │ Clear / Export / Import │     │ [Zoom/LineW/Star]     │           │
│  └─────────────────────────┘     │ Export Pattern / Full │           │
│                                  └───────────────────────┘           │
└──────────────────────────────────────────────────────────────────────┘
```

* **Left canvas** is the graph editor — click the grid to drop vertices,
  drag them around, optionally connect pairs of them with constraint
  edges. The three icon buttons in the bottom-left switch interaction
  modes (see [Canvas toolbar](#canvas-toolbar) below).
* **Right canvas** shows the generated rosone pattern on a dark gray
  background, with white strokes.
* **Right control column** is a single ControlP5 + custom-slider panel
  split into two cards.

---

## File map


| File                  | Role                                                                          |
| --------------------- | ----------------------------------------------------------------------------- |
| `PortolanEngineV3.pde`| Sketch entry point. `settings()` / `setup()` / `draw()`, mouse + keyboard dispatch, banner + card chrome rendering. |
| `Settings.pde`        | Top-level `final` constants: window/canvas dimensions, banner height, default τ / λ / innerTau, graph-size defaults, debug flag. |
| `PortolanApp.pde`     | Central app class. Owns the editable `Mesh`, all four `drawRosone*` renderers (only Rosone 4 is reachable today), the `pack()` step, the canvas toolbar (Draw/Move/Erase), and `mouseP/D/R` dispatch for the left canvas. |
| `UI.pde`              | Right-control-column layout. Creates all ControlP5 widgets + `DragSlider`s, theme-recolors them, paints widget borders + dropdown chrome, handles ControlP5 events, runs JSON / SVG I/O. |
| `DragSlider.pde`      | Custom slider widget with grab-the-thumb UX, optional `(i)` info icon, and a separate-pass tooltip body. |
| `Geometry.pde`        | The `Renderer` interface + concrete `PARenderer` (screen) / `SVGRenderer` (export) implementations, polygon / arc helpers, convex hull. |
| `Constellation.pde`   | `PattC` (per-vertex packing circle) and `CycP` (cyclic polygon) classes, plus the `pcPop` step that links them together. |
| `Mesh.pde`            | CDT (Constrained Delaunay Triangulation), boundary detection, and the iterative circle packing. |
| `GPoint.pde`          | Lightweight `(x, y)` value type (renamed from `Point` so it doesn't clash with `java.awt.Point`). |
| `VertProperty.pde`    | Per-vertex side data attached by `Mesh.recompute()`: boundary flag, adjacency list, packing center / radius. |
| `BoundingBox.pde`     | Tiny `width / height / center` value type used by `Geometry.computeBoundingBox()`. |
| `VectorUtil.pde`      | Single top-level `rotate2D` helper because `PVector` doesn't expose in-place rotation. |

---

## Data flow

A single render of the right canvas walks the pipeline below. Whenever
the user changes anything that affects the *graph* (adding / moving /
deleting a vertex, adding a constraint, switching graph type, dragging
a size slider), `PortolanApp.markMeshDirty()` is called and the next
`drawAll()` re-runs the whole pipeline. Changes that affect only the
*pattern parameters* (τ, λ, innerTau, line scale, zoom) skip the mesh
stage and only redraw.

```
  user input on left canvas         user input on right panel
        │                                    │
        ▼                                    ▼
   PortolanApp.mesh                  τ / λ / innerTau / zoom
        │                            line scale / rosone kind
        │                                    │
        │  Mesh.recompute()                  │
        │   ├─ delaunay()                    │
        │   ├─ constrainEdges()              │
        │   ├─ calcGraphStructure()          │
        │   └─ calcCirclePacking()           │
        ▼                                    │
   pCirc (PattC per vertex) ◄────────────────┤
        │                                    │
        │  PortolanApp.pack()                │
        ▼                                    │
   pCyc (CycP per internal vertex) ◄─────────┤
        │                                    │
        ▼                                    ▼
   drawCurrentRosone(Renderer) ──┬─► PARenderer    (screen, forceWhite)
                                 └─► SVGRenderer   (export)
        │
        ▼
   drawRosone4Cells(r)            (the only motif we currently ship)
```

The `Renderer` indirection is what makes "Export Pattern SVG" produce
the *exact* same figure on disk that the canvas shows — both call the
same `drawRosone4Cells` code, just with a different sink for the
primitive `line()` / `circle()` calls.

---

## How the .pde files communicate

### Module dependency

```mermaid
graph LR
  Sketch[PortolanEngineV3.pde] --> UI[UI.pde]
  Sketch --> App[PortolanApp.pde]
  Sketch --> Slider[DragSlider.pde]
  Sketch --> Settings[Settings.pde]

  UI --> Slider
  UI --> App
  UI --> Geom[Geometry.pde]

  App --> Mesh[Mesh.pde]
  App --> Const[Constellation.pde]
  App --> Geom

  Mesh --> Geom
  Mesh --> Vert[VertProperty.pde]
  Mesh --> GP[GPoint.pde]
  Mesh --> Vec[VectorUtil.pde]

  Const --> GP
  Geom --> GP
  Geom --> BB[BoundingBox.pde]

  classDef entry fill:#fef3c7,stroke:#b45309
  class Sketch entry
```

### Boot sequence

```mermaid
sequenceDiagram
  participant P as Processing runtime
  participant S as PortolanEngineV3.pde
  participant App as PortolanApp
  participant UI as UI.pde
  participant CP5 as ControlP5
  participant M as Mesh

  P->>S: settings()
  S->>P: size(WINDOW_W, WINDOW_H)
  P->>S: setup()
  S->>App: new PortolanApp(this)
  S->>CP5: new ControlP5(this)
  S->>CP5: seed default theme colors
  S->>UI: buildUI(cp5, app)
  UI->>CP5: addScrollableList / addButton / addToggle …
  UI->>UI: addSlider(...) ×N  (registers DragSliders in `sliders` map)
  S->>UI: applyPanelTheme(cp5)
  S->>App: runSetup()
  App->>App: setGraph(0)  (triangular grid default)
  App->>M: addPoint / addConstraint …
  App->>M: recompute()
  M-->>App: vertProps[] populated
  S->>UI: syncUIFromApp(cp5, app)
  S->>P: noLoop()
  Note over P,S: draw() now only runs when something calls redraw()
```

### Typical interactive flows

```mermaid
sequenceDiagram
  participant U as User
  participant P as Processing
  participant S as PortolanEngineV3.pde
  participant UI as UI.pde
  participant DS as DragSlider
  participant App as PortolanApp
  participant M as Mesh
  participant CP5 as ControlP5

  rect rgba(128, 128, 128, 0.18)
    Note over U,M: A) Click on the left canvas in DRAW mode
    U->>P: mousePressed
    P->>S: mousePressed()
    S->>UI: slidersMousePressed(x, y)
    UI-->>S: false (click not on a slider)
    S->>App: mouseP()
    App->>App: canvasToolbarHit(x, y) → -1
    App->>M: addPoint(GPoint)
    App->>App: markMeshDirty()
    S->>P: redraw()
    P->>S: draw()
    S->>App: drawAll()
    App->>M: recompute()
    M-->>App: pCirc + pCyc inputs ready
    App->>App: pack()  →  pCirc + pCyc
    App->>App: drawCurrentRosone(PARenderer)
  end

  rect rgba(128, 128, 128, 0.18)
    Note over U,App: B) Drag the τ slider (live, no mesh recompute)
    U->>P: mouseDragged
    P->>S: mouseDragged()
    S->>UI: slidersMouseDragged(x, y)
    UI->>DS: drag(x, y)
    DS-->>UI: true (value changed)
    UI->>App: onSliderChange → app.innerTau = v
    S->>P: redraw()
    P->>S: draw()
    S->>App: drawAll()
    Note over App,M: meshDirty == false → Mesh.recompute() is skipped
    App->>App: pack() + drawCurrentRosone()
  end

  rect rgba(128, 128, 128, 0.18)
    Note over U,M: C) Pick a different Graph Type from the dropdown
    U->>CP5: click ScrollableList item
    CP5->>UI: controlEvent(W_GRAPH_TYPE)
    UI->>App: app.graphKind = idx
    UI->>UI: setGraphTypeBarLabel + syncUIFromApp
    UI->>App: setGraph(idx)
    App->>M: addPoint / addConstraint × many
    App->>M: recompute()
    UI->>P: redraw()
    P->>S: draw() → drawAll() → drawCurrentRosone()
  end

  rect rgba(128, 128, 128, 0.18)
    Note over U,App: D) Switch the canvas toolbar (Draw → Move)
    U->>P: mousePressed on toolbar button
    P->>S: mousePressed()
    S->>App: mouseP()
    App->>App: canvasToolbarHit(x, y) → 1
    App->>App: setInteraction(I_MOVE)
    Note over App: sel = -1, mode = 0 (forced out of edge mode)
    S->>P: redraw()
    P->>S: draw() → toolbar repainted with Move highlighted
  end
```

### Draw-pass ordering (every `draw()` call)

The sketch runs in `noLoop()` mode, so `draw()` only fires when
something calls `redraw()`. When it does, the pipeline is:

1. **`background(245)`** — clear the window.
2. **`app.drawAll()`** — calls `pa.background(255)` (which wipes the
   *whole* window), then paints:
   - left canvas (grid + mesh + rubber-band + canvas toolbar via
     `drawL()`)
   - right canvas (dark gray fill + zoomed rosone via
     `drawCurrentRosone(PARenderer)` inside a `clip()` region).
3. **`drawBanner()`** — title + description across the top.
4. Right control column — solid fill, then the two cards, then the
   three inset gray sub-boxes.
5. **`drawSliders(this)`** — every `DragSlider` paints itself. Drawn
   *before* `cp5.draw()` so an expanded dropdown can paint over the
   sliders it overlaps without bleed-through.
6. **`cp5.draw()`** — ControlP5 widgets (dropdowns, buttons, toggles).
   Auto-draw is disabled in `setup()` so we own the order.
7. **`drawWidgetBorders` + `drawDropdownChrome`** — 1-px outlines on
   buttons / toggles, and the custom chevron + bar outline on
   dropdowns (covers ControlP5's built-in caret to avoid a double
   arrow).
8. **`drawSliderTooltips`** — `(i)` hover bubbles, on top of every
   widget.
9. **`app.drawCanvasToolbarTooltip()`** — same idea for the
   Draw/Move/Erase buttons.

---

## Interaction guide

### Canvas toolbar

Three icon buttons in the bottom-left of the left canvas:

| Button | Behaviour                                                                  |
| ------ | -------------------------------------------------------------------------- |
| ✎ Draw  | **Default.** Click empty grid to add a vertex. Click an existing vertex to grab it; drag to move. Shift+click still deletes (back-compat shortcut). |
| ⤧ Move  | Click an existing vertex to grab it; drag to move. No new vertices.        |
| ⌫ Erase | Click a vertex to delete it. No drag, no Shift.                            |

Switching modes resets `sel` and forces edge mode off, so the toolbar
is always the source of truth.

### Keyboard shortcuts

| Key       | Action                                                            |
| --------- | ----------------------------------------------------------------- |
| `v`       | Vertex mode (`mode = 0`) — paired with the toolbar.               |
| `e`       | Edge mode (`mode = 1`) — click two vertices to add a constraint edge. The rubber-band line in `drawL()` is only drawn here. |
| `Enter`   | `reset()` — clear the mesh.                                       |
| `Space`   | `reset()` + `seed()` — clear and re-seed with the small default grid. |
| Mouse wheel | Zoom the right pattern view in/out (only when the cursor is over the right half of the canvas; keeps `app.rightZoom` in sync with the Zoom slider). |

### Right panel — Graphical Encoding card

* **Graph Type** dropdown — Triangular Grid / King's Graph /
  Triangulated Spider Graph / Random Delaunay. Re-runs `setGraph(kind)`.
* **Size sliders** (one row visible at a time, driven by the active
  graph type via `syncUIFromApp`):
  * Triangular: *Size*
  * King's: *Size*
  * Spider: *Layers* + *Points per Layer*
  * Random: *Number of Points*
  These use `setLiveUpdate(false)` so the heavy `Mesh.recompute()` only
  fires on release, not on every drag tick.
* **Clear Graph** — wipes the mesh (`app.reset()`).
* **Export Graph JSON** / **Export Graph SVG** — open file dialogs.
* **Import Graph JSON** — loads a graph (and, if present, every saved
  pattern / view parameter from the `meta` block).

### Right panel — Generated Pattern card

* **τ slider** (label: `τ`) — inner-circle radius as a fraction of the
  packing-circle radius. Has a hover tooltip.
* **λ slider** (label: `λ`) — star-tip sharpness. Higher = pointier.
  Has a hover tooltip.
* **Show Packing** / **Show Tiling** — overlay toggles.
* **Zoom** / **Line Weight** / **Star Size** — view-only adjustments
  (don't affect exported geometry positions, only stroke weight and
  the outer-rosette radius).
* **Export Pattern SVG** — emits only the rosone.
* **Export Full SVG** — emits packing circles + cyclic polygon
  outlines + the rosone.

---

## State / redraw model

Important things to know if you're editing the code:

* The sketch is in **`noLoop()` mode**. Every interactive handler that
  changes something visible must call `redraw()` explicitly. Hover
  effects (slider `(i)` icons, canvas toolbar) work by tracking the
  *last* hovered element and calling `redraw()` only on transitions.
* **`PortolanApp.meshDirty`** gates the expensive `Mesh.recompute()`
  call inside `drawAll()`. Any mutation that changes mesh topology
  must call `markMeshDirty()`; pure render-parameter changes (τ, λ,
  innerTau, line scale, zoom) must *not*.
* **ControlP5's `setAutoDraw(false)`** lets `draw()` call `cp5.draw()`
  manually at the right point in the draw-pass order so tooltips can
  paint above expanded dropdowns.
* **Dropdown item colours are snapshot at creation time** by
  ControlP5's `ScrollableList`. That's why `setup()` seeds the cp5
  default colors *before* `buildUI`, even though `applyPanelTheme`
  runs after.

---

## File formats

### Graph JSON

```jsonc
{
  "points":      [ { "x": 100.0, "y": 200.0 }, … ],
  "constraints": [ { "a": 0, "b": 1 }, … ],
  "meta": {
    "graphKind":  0,
    "triSz":      10, "kSz": 10, "sLay": 3, "sPt": 8, "rN": 30,
    "rosoneKind": 3,    // dormant — Rosone 4 is the only motif rendered today, but the field is still round-tripped
    "tau":        1.000,
    "innerTau":   0.300,
    "lambda":     0.420,
    "shPack":     false, "shTile": false,
    "lineScale":  0.550,
    "rightZoom":  1.000
  }
}
```

The `meta` block is a Processing-port
extension — files missing it still load, falling back to whatever the
editor currently has set.

### SVG export

Three flavours:

* **Graph SVG** — triangles, constraints, vertex circles. Cropped to a
  padded bounding box of the mesh.
* **Pattern SVG** — only the active rosone, on a white background.
* **Full SVG** — packing circles + cyclic polygon outlines + the
  active rosone.

`SVGRenderer` emits one `<g>` per `(stroke colour, stroke weight)` run,
so any future motif that mixes colours/weights (the disabled Rosone 3
did, for instance) lands as a clean set of grouped SVG strokes rather
than as one undifferentiated path.

---

