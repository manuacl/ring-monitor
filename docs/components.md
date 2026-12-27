# Visual components

## Body components — wrapper/body split

Three QML files in `contents/ui/core/` pair up with their Plasma wrapper at the top level of `contents/ui/`:

| Body (`core/`) | Wrapper (top level) | Role |
|---|---|---|
| `core/MainContent.qml` | `main.qml` | full widget (rings strip) |
| `core/AppearanceBody.qml` | `configAppearance.qml` | Appearance config page |
| `core/MetricsBody.qml` | `configMetrics.qml` | Metrics config page |

The body owns the rendering, the internal state, and the user
interaction. It imports zero `org.kde.plasma.*` and uses `qsTr()` for
i18n. It exposes plain QML properties for state, and receives
platform adapters (`theme`, `configStore`, `metrics`) as `var` props
where it needs runtime data.

The wrapper is **thin** (~40 lines). Its only job is the Plasma seam:
declare a `PlasmoidItem` / `KCM.SimpleKCM` root, instantiate the
platform adapters, and bridge Plasma's `cfg_<key>` magic properties
to the body's plain properties via `property alias` declarations.
The alias is bidirectional — Plasma writes `cfg_X = value` and the
body sees `body.X = value`; the body writes `body.X = value` and
the wrapper exposes `cfg_X = value` back to Plasma's config store.

For the Metrics page, `MetricsBody` additionally owns:
- a `ListModel` for the displayed metric order
- `loadOrder()` / `commitOrder()` to sync that model with
  `metricOrderCsv` (the bridged property)
- `isEnabled(id)` / `setEnabled(id, on)` for the CSV-encoded
  enabled-list manipulation (delegates to `MetricsCatalog`)
- the i18n `metricDescriptions` dictionary
- an `availableMetrics` input (the backend's live capability list,
  `null` = unknown → everything enable-able) and `isMetricAvailable(id)`,
  which drives each `MetricRow.available` to grey out metrics with no
  data source. The Plasma wrapper sources it from a `MetricsBackend`
  instantiated inside `configMetrics.qml` (the KCM page has no live
  backend of its own); the standalone `SettingsDialog` takes it injected
  from `Main.qml`'s running backend.
- the sensorTemp picker feed (issue #164): `tempSensors` (`[{id, label}]`
  of discovered temperature sensors), `sensorTempResolved` and
  `sensorTempLive` (the configured id's raw °C). Plain passthrough inputs,
  not cfg-bridged. The Plasma wrapper feeds them from the `MetricsBackend`
  instance inside `configMetrics.qml`; the standalone `SettingsDialog`
  feeds them from its own `HwmonTempSensors` probe (it has no backend).
  Empty / false / NaN where discovery is unavailable → the picker
  degrades to a free-text id field.
- the disk-partition picker's **checkbox = ring visibility** rule: the
  body takes a `removablePartitions` prop ([{id,label}] of mounted
  removables, injected by the wrapper from `MetricsBackend.removablePartitions`
  on both hosts) and a `partitionOptOutCsv` (bridged to `cfg_partitionOptOut`).
  `isPartitionEnabled` is `DiskMetrics.isPartitionShown` — a mounted removable
  reads **checked** because its ring auto-shows (#60), a fixed disk reads
  checked iff manually selected. `setPartitionEnabled` is dual: toggling a
  removable writes the **opt-out** list (and keeps it out of the manual
  selection); a fixed disk writes the manual selection. So unchecking an
  auto-shown removable hides its ring (opt-out), re-checking restores it —
  the box reflects *and* controls visibility, identically on Plasma and
  standalone (standalone now exposes `removablePartitions` /
  `mountedPartitionIds` too, so removables auto-show there as well).
- the disk-partition picker's **stale-row handling** (issue #49): a
  partition the user selected then unplugged keeps its UUID in
  `enabledPartitions` / `partitionOrder` but is no longer discovered.
  `stalePartitionList` (via `DiskMetrics.stalePartitions`) surfaces those
  as greyed, non-draggable `PartitionRow`s (its `!available` variant)
  **below** the draggable picker — each with a "not connected" tag and a
  trash button wired to `removeStalePartition`, which clears the id from both
  CSVs and the label cache. The friendly name comes from the UUID→label cache
  (persisted via the `partitionLabels` config key) so a disconnected partition
  shows its last-known label instead of a raw UUID. The cache is **staged**
  (issue #132): `_refreshLabelCache` merges discovery results into the
  non-cfg `_stagedLabelsJson` display copy (which `stalePartitionList` reads),
  and `_flushLabelCache` persists it into the cfg-bridged
  `partitionLabelsJson` only from a user-gesture setter (metric or partition
  toggle, reorder commit, color change, stale-row trash) — the page is legitimately
  dirty there, so the housekeeping write rides along. Discovery alone never
  dirties the KCM, even when the merge *adds* entries (the case the older
  unchanged-map guard, which also treats `""` as `"{}"`, couldn't cover).
  Trade-off: labels merged this session but never flushed aren't persisted —
  the stale row still shows the friendly name for the session (staged read),
  and only a partition unplugged in a *previous* session with no cached entry
  falls back to its UUID.
  **Destructive-action gate:** discovery on Plasma populates incrementally
  (`DiskPartitions._refresh` per `rowsInserted`), so a non-empty
  `diskPartitions` does not mean discovery is complete. `stalePartitionList`
  returns empty unless `partitionsReady` (a wrapper-injected boolean) is true —
  otherwise a not-yet-enumerated partition would flash as stale with a live
  trash button. The Plasma wrapper drives `partitionsReady` from
  `DiskPartitions.ready` (debounced in the adapter, where the incremental-
  population quirk lives); the standalone dialog discovers synchronously and
  passes `true`. Keeping the debounce in the adapter rather than this portable
  view means standalone pays no settle latency, and `availableMetrics` (a
  per-metric readiness signal) isn't misused as a partition-discovery proxy.
- the **per-partition disk ring color** (issue #67): the body holds the
  `partitionColorsJson` map (bridged to `cfg_diskPartitionColors`) and exposes
  `partitionColor` / `setPartitionColor` / `clearPartitionColor` (thin
  delegations to `DiskMetrics`' color helpers). `_refreshColorMap` bounds the
  map to `enabled ∪ order ∪ discovered` (via `DiskMetrics.pruneMap`) — the
  picker lets you color any discovered partition (`orderPartitions` renders
  newly-discovered ids before they reach `partitionOrderCsv`), so a discovered
  one's color is kept even when unchecked/unordered; the referenced half keeps
  the color of a configured-but-unplugged partition so a replug restores it.
  Only a color whose partition is both gone and unreferenced is pruned, so it
  can't outlive its partition. Like the label cache, the map is **staged**
  (issue #134): the prune lands in the non-cfg `_stagedColorsJson` display
  copy (which `partitionColor` reads) and `_flushColorMap` persists it only
  from user-gesture setters (`_flushStaged` flushes both staged maps) — so
  pruning a gone partition's color on dialog open never dirties the KCM. The
  prune is additionally gated on `partitionsReady` + a non-empty
  `diskPartitions` (same gate as `stalePartitionList`): at
  `Component.onCompleted` the async discovery hasn't landed yet, so an
  ungated prune would see a keep-set missing its discovered half and drop a
  discovered-but-unreferenced partition's saved color before discovery could
  vouch for it. The picker view itself is the separate
  [`DiskPartitionPicker.qml`](#diskpartitionpickerqml) — the body injects itself
  as that component's `controller`. The body takes a `colorPickerComponent`
  (same injection contract as `AppearanceBody`) for the per-row swatch, and a
  `sharedRingColor` (the resolved shared color, injected by the config wrapper
  which has both the Theme adapter and the color config) so an un-overridden
  partition's swatch previews the real ring color even when `colorTheme != system`.

**No Plasma writes happen inside the body** — the body only ever
writes to its own properties; the alias propagates the change to
the wrapper's `cfg_*`, which Plasma's `SimpleKCM` flushes to KConfig
on Apply.

Smoke-tested by `tests/qml/tst_AppearanceBody.qml` and
`tests/qml/tst_MetricsBody.qml` — both load cleanly under
qmltestrunner since they only import Kirigami + QtQuick.Controls
(not the Plasma-only modules).

`AppearanceBody` also exposes three sizing properties consumed by
the standalone window auto-size (Plasma reads them too but the
panel container may ignore them):

- `ringSize` (Int, px) — per-ring side length, drives the rings'
  implicit size. Slider range 80-800. The slider that drives this
  property is hidden by default — the body exposes `ringSizeVisible`
  (default `false`) which the standalone `SettingsDialog` flips to
  `true`. The Plasma wrapper leaves it default because on the desktop
  containment the user-dragged frame overrides the implicit size, so
  the slider looks inert once the widget is placed. Unlike
  `ringSpacingPercent` / the window-placement keys, the Plasma `ConfigStore`
  keeps `ringSize` **bound** (not hardcoded): the value is a
  legitimate frame-overridden implicit size, not an actively-wrong one
  the hardcode needs to neutralise. Same opt-in pattern as
  `AboutBody.autostartAvailable`.
- `ringSpacingPercent` (Int, 0-25) — gap between rings as a
  percentage of `ringSize`. 7% reproduces the historic 12px default
  at the original `ringSize=180`. The slider that drives this
  property is hidden by default — the body exposes
  `ringSpacingVisible` (default `false`) which the standalone
  `SettingsDialog` flips to `true`. The Plasma wrapper leaves it
  default AND hardcodes `configStore.ringSpacingPercent` to `0`
  (overriding the schema default), because on the Plasma desktop
  containment the frame is user-dragged-fixed: a non-zero spacing
  eats into the available area and rings shrink to compensate, so
  the slider would be a visual no-op. Same opt-in pattern as
  `AboutBody.autostartAvailable`.
- Window placement (issue #98, #142) — four keys the standalone window
  uses to position itself; the Plasma panel ignores all of them
  (plasmashell owns the slot). The corner → origin / anchor math is
  the pure module `platforms/standalone/WindowPlacement.js`, shared by
  the X11 and Wayland-layer-shell paths.
  - `windowAnchorCorner` (String, default `"top-right"`) — which screen
    corner to anchor to: `top-left` / `top-right` / `bottom-left` /
    `bottom-right`.
  - `windowMarginX` (Int, 0-200 px) — inset from the anchored
    horizontal edge (left or right, per the corner).
  - `windowMarginY` (Int, 0-200 px) — inset from the anchored vertical
    edge (top or bottom).
  - `windowScreen` (String, default `""`) — monitor name to pin the
    window to (e.g. `"HDMI-1"`, `"DP-2"`); empty string means follow the
    window's current screen. A stored name that no longer matches any
    connected monitor falls back to the current screen without overwriting
    the store. Known limit: the name identifies the CONNECTOR, not the
    monitor (the standard Qt/KScreen idiom) — re-plugging the same monitor
    into a different port yields a new name, so the pin silently falls
    back to the current screen until re-picked.

  The placement controls are hidden by default — the body exposes
  `windowPlacementVisible` (default `false`) which the standalone
  `SettingsDialog` flips to `true`. The Plasma wrapper leaves it default
  AND hardcodes the four keys (`"top-right"`, `0`, `0`, `""`); they are never
  read on the Plasma side, so the hardcode makes the "unused on Plasma"
  intent explicit. Same opt-in pattern as `AboutBody.autostartAvailable`.
  Defaults (`top-right`, 0, 0, `""`) reproduce the pre-#98 top-right anchor
  with no screen pinning.

**Text color rationale.** `textColorMode: "system"` is the default — it
follows `Kirigami.Theme.textColor`, pushing users toward the neutral gray
that fits the "anneaux modernes épurés" aesthetic. `"custom"` exposes a
light/dark color pair gated by the same `colorMode` (auto/light/dark)
used by the ring color, so a user on a transparent panel or on the
standalone build can pin the text to whatever reads best against their
wallpaper.

**Background halo.** `backgroundEnabled` (default `false`) turns on the
optional halo painted behind the rings by
[`WidgetBackground.qml`](#widgetbackgroundqml); `backgroundColor`,
`backgroundOpacity`, `backgroundSpread` and `backgroundEdgeSoftness`
describe it. Off by default,
so the historic look — rings straight on the wallpaper — is untouched.
The controls live in their own `core/BackgroundSettings.qml`
(`AppearanceBody` was at the 500-line cap) and `AppearanceBody` re-exposes
their properties by alias, so both hosts bridge them like every other key.
A single colour, not the light/dark pair the ring and text colours use:
the halo is matched against the wallpaper, which does not follow the
system colour scheme.

**Font.** `fontFamily` (default `""` = the system font), `fontWeight`
(default `300`, Qt's `Font.Light`) and `fontScalePercent` (default `100`,
range 50–150) style the text on the rings, on both hosts. The controls live
in `core/FontSettings.qml` (same reason as the halo: the 500-line cap) and
`AppearanceBody` re-exposes the three properties by alias. The family list is
`Qt.fontFamilies()`, injected through the `availableFamilies` property so tests
don't depend on the fonts of the machine; index 0 is "System default" (empty
string). A stored family that isn't installed on this machine shows
"System default" **without writing the store** — only a user pick writes, so
the name survives until the font is back (same rule as the Screen combo). The
weight combo lists every hundred from 100 (Thin) to 900 (Black), the whole
range `main.xml` accepts, so a stored value always shows itself; an off-grid
hand-edited weight shows the nearest entry. How `Ring` applies them:
[Ring → Font](#font).

**Animations.** `animationsEnabled` (default `true`), on both hosts: turns off
the easing of the rings and the update-badge pulse, for machines where the
constant redrawing is too expensive. Why: [Ring → Animation](#animation).

## `WidgetBackground.qml`

A stadium (pill) drawn behind the rings by one `Shape`, mounted by each
host (`contents/ui/main.qml`, `platforms/standalone/Main.qml`) from the
`configStore` background keys. The geometry and stops come from the pure
module [`BackgroundStyle.js`](logic-modules.md#backgroundstylejs).

**Shaped on the rings, not the host.** Each host passes its `MainContent`
as `rings`, and `BackgroundStyle.ringBounds()` unions the centred
`min(w, h)` square every `Ring` delegate draws in its cell. The caps get
the ring radius, so they follow the end rings (rounded top and bottom in a
vertical strip, left and right in a horizontal one). Reading the layout
instead of the host matters on Plasma, where a desktop applet can be
resized bigger than the strip — the cells grow, the rings stay centred
squares, the halo stays on them. The binding walks `rings.children` (only
`Ring` delegates carry `size`, so the `Repeater` is skipped) and tracks
each cell's geometry. Both items fill the same parent, which is what makes
the cell coordinates valid in the halo's space. With no `rings` the halo
is the stadium inscribed in the item.

**Size.** `backgroundSpread` (0-100 % of the ring radius, default `0` =
hugging the rings) grows the stadium on every side, caps included, so they
stay concentric. A spread halo is drawn past the host's edge: Plasma does
not clip an applet. The standalone window, which would, grows by the same
`round(ring radius × spread %)` around the rings instead
(`WindowPlacement.haloInsets`): on its anchored sides the room is borrowed
from `windowMarginX/Y`, so the rings keep their on-screen position and the
margins still set the rings' distance from the screen edge. A halo wider
than the margin is cut by the screen edge rather than pushing the window
off-screen (off-screen placement is compositor-dependent under
layer-shell).

**Soft edge.** `backgroundEdgeSoftness` (0-50 % of the stadium's shorter
side, default `0` = crisp) is the band over which the alpha falls linearly
to 0. It is painted, not blurred: a linear `LinearGradient` across the
straight body and a `RadialGradient` on each half-disc cap (`HaloCap.qml`),
which agree on the distance to the edge at the seam, so they meet without
a step. A `MultiEffect` blur was tried first and dropped: it spreads the
edge both ways, which reads as the plate shrinking rather than fading. At
50 % the fade starts at the centre line — a glow with no solid core. The
path seams sit on whole pixels so the anti-aliased edges of adjacent paths
don't overlap into a line.

On the Plasma side this forced one structural change: `fullRepresentation`
used to *be* `MainContent`, whose root is a `GridLayout` — a layout hands
every child a cell, so the halo cannot be a child of it. The
representation is now a wrapper `Item` holding the halo and the body as
siblings, forwarding `contentBody.implicitWidth/Height` so the panel
allocation stays driven by the rings exactly as before (see § `MainContent.qml`
— implicit dimensions below). The standalone `Window` root has no such
constraint; the halo is anchored to fill it, then shaped on the rings.

## `MainContent.qml` — implicit dimensions

`MainContent` is a `GridLayout` of N square rings (`Ring.qml`
delegates inside a `Repeater`). On the Plasma host
(`contents/ui/main.qml`) its `fullRepresentation` is a wrapper `Item`
that forwards `contentBody.implicitWidth/Height` **with no
`Layout.preferredWidth/Height` override**, so the panel allocation
is driven entirely by the layout's auto-computed implicits. Sizing them wrong squashes every ring in the
panel slot — there is no auto-correction downstream.

The layout's implicits are derived from the **delegate** Layout
hints, not from an explicit binding on the GridLayout itself:
`QQuickLayout` ignores explicit `implicitWidth` / `implicitHeight`
on the layout and recomputes them from its children's
`Layout.preferredWidth` / `Layout.preferredHeight` on each polish
pass. The Ring delegate sets `Layout.preferredWidth: _ringSize` and
`Layout.preferredHeight: _ringSize`, which gives the expected
bounding box for `N` rings of side `ringSize` separated by a
`ringSpacing = round(ringSize × ringSpacingPercent / 100)` gap:

| `orientation`   | `implicitWidth`                            | `implicitHeight`                            |
|---|---|---|
| `"horizontal"`  | `N × ringSize + (N - 1) × ringSpacing`     | `ringSize`                                  |
| `"vertical"`    | `ringSize`                                 | `N × ringSize + (N - 1) × ringSpacing`      |

The standalone host (`platforms/standalone/Main.qml`) computes the
window size with the same formula on the `Window` side and uses
`anchors.fill: parent` on the embedded `MainContent`, so a regression
in the implicit-dimensions formula would not surface there — it only
hits the Plasma fullRepresentation path. Regression-guarded by
`tests/qml/tst_MainContent.qml`.

### The enabled-list derivation chain

`MainContent` derives the rendered ring list in three ordered steps so
the strip self-adapts to the host's real capabilities:

1. `_rawEnabledList` — `(enabledMetrics ∩ metricOrder)` in display order.
2. `_availableEnabledList` — `_rawEnabledList` filtered through
   `Catalog.filterByAvailable(..., metrics.availableMetrics)`, but **only
   once `metrics.loading` is false**. During warm-up the backend hasn't
   resolved every sensor, so the full configured strip keeps showing
   (with the 100% "warming up" sweep); on settle the metrics with no data
   source drop out. This runs **before** step 3 so split-mode never
   engages on an unavailable temperature metric.
3. `enabledList` — `_availableEnabledList` through `applyMergedTempMode`,
   which folds `cpuTemp`/`gpuTemp` into their base ring when merged.

The per-ring `_splitOn` reads `_availableEnabledList` (not the raw list)
for the same reason. A `null` `availableMetrics` (host predates the
surface, or hasn't reported) makes `filterByAvailable` a pass-through, so
nothing is hidden.

**Known warm-up skew (accepted tradeoff).** The gate uses `metrics.loading`,
which clears as soon as the *aggregate* sensors are ready (Plasma: cpu +
ram; standalone: the first `/proc/stat` sample). A metric whose own source
resolves slightly later — a per-GPU sensor reaching `Ready` a tick after
cpu/ram on Plasma, or the standalone CPU-temp hwmon path that resolves over
a bounded retry window — is briefly absent from `availableMetrics` at the
moment the gate clears, so its ring can drop then re-appear a tick or two
later (a short startup reflow). This is deliberate: `availableMetrics`
reports a metric only when there's *real* data behind it (`Sensor.Ready` /
a resolved path), and there is no clean signal that distinguishes
"still resolving" from "genuinely absent" — a non-existent ksysguard
sensor also sits in a non-`Ready` state indefinitely. Widening the gate to
"show until proven absent" would keep dead rings visible on hosts that lack
the metric, which is the exact problem this feature fixes. The sub-second
startup reflow is the lesser evil; per-partition disk values already hold
last-good across rebuilds via `_lastPartValue`, so the disk ring doesn't
flicker to 0 during it.

## `Ring.qml`

A circular gauge: 270° arc starting at 135° (90° gap at the bottom).

### Public properties

| Property | Default | Description |
|---|---|---|
| `label` | `""` | text above the value (e.g. `"CPU"`) |
| `value` | `0` | current percentage (0–100) |
| `ringColor` | `"#3daee9"` | arc color — injected by the parent via the platforms/plasma/Theme adapter |
| `textColor` | `"#eeeeee"` | value/label color — same injection |
| `unit` | `"%"` | string appended to the rendered value |
| `textOpacity` / `trackOpacity` / `arcOpacity` | `1.0` / `0.15` / `1.0` | per-layer opacity |
| `fontFamily` | `""` | font family of the label and values; empty = the application font (see [Font](#font)) |
| `fontWeight` | `Font.Light` | weight of the large centre readouts only; the small label keeps the regular weight |
| `fontScale` | `1.0` | multiplier on `labelPx` / `valuePx` (the ring geometry does not change); `MainContent` passes `fontScalePercent / 100` |
| `animationsEnabled` | `true` | ease value changes and pulse the update badge; off = each value applies at once (see [Animation](#animation)) |
| `nestedValues` | `[]` | optional 0–100 array → thin concentric rings nested *inside* the main ring (CPU cores) |
| `equalValues` | `[]` | optional 0–100 array → equal-thickness concentric rings that *replace* the main arc, one per selected disk partition. When non-empty the main/split arcs hide and the centre shows `rawValue` (the parent passes the partition average). Distinct from `nestedValues`, which keeps the main ring. |
| `equalColors` | `[]` | optional per-index colors aligned to `equalValues` (issue #67) — entry `i` colors ring `i`; a missing/empty entry falls back to `ringColor`. Default `[]` keeps every disk ring on the shared color. `MainContent` fills it from `DiskMetrics.resolveRingColors`. |
| `rawValue` | `NaN` | optional override for the centre text — when finite, the ring shows `Math.round(rawValue) + unit` instead of `value + unit`. Used by temperature rings where `value=tempToPercent(°C)` drives the sweep but the user reads the raw °C / °F. |
| `splitMode` | `false` | split the ring at the top into two half-arcs (see below) |
| `splitValue` | `0` | percentage (0–100) for the right half — usually a `tempToPercent(°C)` mapping |
| `splitRawValue` | `0` | raw value (e.g. °C) displayed in the right-side text |
| `splitUnit` | `"°"` | suffix appended to the right-side text |
| `valueOverride` | `""` | optional preformatted centre-text string — when non-empty, the centre readout shows it verbatim instead of `Math.round(rawValue) + unit`. The arc still uses `value`. Used by the disk-I/O ring (issue #77), whose label is an MB/s rate from `DiskIoScale.formatRate` (one decimal below 100 MB/s, none above) that `Math.round` + a single `unit` can't express. |
| `splitValueOverride` | `""` | same as `valueOverride` for the split-right readout (the diskIo write half); empty → the `Math.round(splitRawValue) + splitUnit` path. |
| `unitSmall` | `false` | render the unit suffix smaller (`<font size="1">`) and tight against the number — no leading space — so a long unit doesn't crowd it. Set only by the disk-I/O ring (its "MB/s"); other rings keep the full-size unit. Uses `<font size>` because Qt's StyledText ignores a CSS `font-size:` span (measured). |
| `splitStacked` | `false` | in split mode, stack the two readouts diagonally (left/read up-and-left toward its half-arc, right/write down-and-right) instead of side-by-side on one line. Set by the disk-I/O split ring, whose "0.1MB/s" readouts are too wide to share a line; temperature split (short "45°C") stays flat. Offsets from [`RingGeometry.splitReadoutOffset`](logic-modules.md#ringgeometryjs). |
| `charging` | `false` | battery charging cue: draws a [`ChargingGlyph`](#chargingglyphqml) bolt above the centre readout without moving it. Set by `MainContent` on the battery ring only. |
| `showUpdateBadge` | `false` | when true, render a small coloured dot in the 90° bottom gap (just left of the label) that pulses a few times, then stays still ([`UpdateBadge`](#updatebadgeqml)). Emits `updateBadgeClicked()` on click — the parent uses it to open the config dialog at the "New release" tab. Set by `MainContent` on the first ring only when `updateChecker.updateAvailable` or `updateChecker.restartPending` is true. |

### Split mode

When `splitMode` is true the full 270° arc is hidden and two half-arcs
(135° each) render in its place, growing **bottom-up** from the edges
of the existing 90° gap and meeting at the top (12 h) when both inputs
hit 100%:

- **Left half** (`startAngle=135`, sweep `+131 × value/100`) — usage %.
- **Right half** (`startAngle=45`, sweep `−131 × splitValue/100`) —
  temperature, mapped locally by `MainContent` via
  `Catalog.tempToPercent(metricRawTemp(id), min, max)` with the
  per-metric configured bounds (#164 — the backend's
  `metricTempPercent` is no longer called by core).

The 131° (instead of the geometric 135°) bakes in an 8° symmetric gap
at the top (`SPLIT_GAP_ANGLE / 2` per side) so the two RoundCap
endpoints don't overlap when both halves reach the midpoint. Both
the active arcs and the static tracks use the same shortened sweep.

The center value text shrinks to 75% of `valuePx` and shifts ±18% of
the ring's size (grown with the text, bounded by the inner edge — see
[Font](#font)) on either side of the geometric center —
empirically the most balanced spot for two 2-3-char readouts in a 180px
ring, clear of the gap label below; the new
`splitValueText` shows the raw °C reading with `splitUnit` suffix.
Cores rings (`nestedValues`) keep their full 270° sweep — they sit
below the value text and overlap is by design (the cores arcs render
at 0.55 opacity, the text on top stays readable).

The geometry constants and helpers (`LEFT_HALF_START`,
`RIGHT_HALF_START`, `HALF_SWEEP_ANGLE`, `leftHalfSweepFor`,
`rightHalfSweepFor`) live in `core/RingGeometry.js` and are unit-tested
in `tests/ring-geometry.test.mjs`.

### Equal mode (disk multi-partition)

When `equalValues` is non-empty the single main arc (and split halves)
hide, and N **equal-thickness** concentric rings render in their place —
one per selected filesystem, outermost at the main radius, each stepping
inward by `(stroke + gap)`. Up to `DISK_COMFORT_RING_COUNT` (5) rings use
the full `ringStroke`; past that the layout shrinks stroke + gap to keep
the stack inside the same envelope (`RingGeometry.equalRingLayout`). The
centre shows the partition **average** via `rawValue`.

This differs from `nestedValues` (CPU cores): cores are *thin* rings
nested inside a still-visible main ring; disk partitions are *full-stroke*
rings that **are** the gauge. Both render through the shared
[`ConcentricArc.qml`](#concentricarcqml) delegate.

### `ChargingGlyph.qml`

`contents/ui/core/ChargingGlyph.qml`: the monochrome vector bolt `Ring` shows
while `charging` is true. A filled `Shape`, so it follows the theme colour and
needs no emoji font. It anchors itself centred above `target`. Why the cue is
a bolt: [`BatterySampler.qml`](#batterysamplerqml-one-per-platform), "Charging
cue".

| Property | Default | Description |
|---|---|---|
| `target` | `null` | the text item to sit above; also drives the glyph's size (0.55 × its `font.pixelSize`) and opacity |
| `color` | `target.color` | fill and stroke colour; `"#eeeeee"` without a `target` |

### `UpdateBadge.qml`

`contents/ui/core/UpdateBadge.qml`: the "update available" dot `Ring` shows
while `showUpdateBadge` is true. It pulses 5 times (9 s) each time it appears,
then stays still: an endless pulse kept the widget redrawing at the display's
refresh rate for as long as the update was pending (#184). Props:
`baseOpacity`, `animationsEnabled` (off = no pulse), `color`, `width`; signal
`clicked`. Covered by `tests/qml/tst_UpdateBadge.qml`.

### `ConcentricArc.qml`

One concentric track + active arc at a given `radius` / `stroke`, with the
same 400 ms OutCubic value smoothing as the main ring. Extracted from
`Ring.qml` so the two stacking modes share one renderer: the cores
`Repeater` passes the thin `nestedStroke` + reduced opacity factors
(`0.6` / `0.55`); the disk `Repeater` passes the full `ringStroke` + the
default `1.0` factors. Props: `radius`, `stroke`, `value` (0–100),
`ringColor`, `trackOpacity`, `arcOpacity`, `trackOpacityFactor`,
`arcOpacityFactor`, `animationsEnabled`. Covered by `tests/qml/tst_ConcentricArc.qml`.

### Sizing

`size = Math.min(width, height)` drives all derived dimensions via
`RingGeometry.dimensionsFor(size)`. Below ~40 px the floors kick in
(`ringStroke ≥ 4`, `labelPx ≥ 8`, …) so the gauge stays legible.

The implicit size is intentionally zero: the parent (the `GridLayout` in
`MainContent` on standalone, or the Plasma panel slot) decides the ring's
bounding box and `Ring` scales to it via `size`. A hardcoded 180 made the
layout's natural size win over `MainContent`'s
`implicitWidth: configStore.ringSize`, so the standalone "Window width" slider
did nothing. Plasma never relied on these implicits.

### Font

`fontFamily`, `fontWeight` and `fontScale` style the three texts (value, split
value, label):

- **Family** — empty falls back to `Qt.application.font.family`. Assigning
  `font.family: ""` is not guaranteed to mean "the app font", so the fallback
  is explicit.
- **Weight** — applies to the big readouts only; the small label stays regular,
  as before the setting existed. `Font.Light` is the default, so an upgrade
  changes nothing.
- **Scale** — a multiplier on `labelPx` and `valuePx` only
  (`RingGeometry.dimensionsFor(size, fontScale)`); the stroke, radius and nested
  rings do not move, and the pixel floors still apply after scaling. An invalid
  scale (`≤ 0`, `NaN`) falls back to `1`, and one outside 0.5–1.5 is clamped
  there (the standalone ini store doesn't enforce `main.xml`'s range). The
  split readouts spread out with the text: the stacked offset follows
  `valuePx`; the flat one (temperature) grows its ±18 % by the *rendered*
  growth (`valuePx / baseValuePx`, so a floored scale-down keeps the spacing)
  and stops where the readout would reach the ring's inner edge. The label
  elides past the 90° gap (~0.6 × size) but never narrower than its unscaled
  width, so the default scale never cuts a label. The update badge keeps the
  unscaled label size (`dims.baseLabelPx`): it is not text. At 150 % the
  centre value overlaps the nested CPU-core rings, as the split readouts
  already do by design (the core arcs render at reduced opacity).

The tooltips keep the system font on purpose: the setting is about the rings.

### Animation

`displayValue` mirrors `value` through a `Behavior on displayValue`
(`NumberAnimation`, 400 ms, `OutCubic`). This means sudden value changes
are eased rather than snapped. Nested rings have their own `dv` with the
same easing.

Samples land every 500 ms, so 400 ms of easing keeps the scene graph drawing
at the display's refresh rate most of the time. On an old GPU or driver that
costs enough to slow the desktop down (#184). `animationsEnabled: false`
(Appearance → Animations, on both hosts) disables every `Behavior` and the
[badge](#updatebadgeqml) pulse: the widget then draws only when a sample
changes something, a few frames per second.

### Tests

`tests/qml/tst_Ring.qml` covers the QML bindings (label text, value text
with rounding + custom unit, sweep angle at 0/50/100 %, dimensions,
nestedValues array). The pure math is covered by
`tests/ring-geometry.test.mjs`.

## Hover-tooltip chrome (`TooltipBehavior.qml`)

Both ring hover tooltips — `ProcessTooltip` (#69) and `DiskTooltip` (#68) —
carry the **same popup chrome** (each cost a live-debug iteration on #69;
`core/CLAUDE.md` § "QQC2 popup over the widget…"): a **guarded** Window-type
`popupType` (Qt 6.8+, so it isn't clipped to the tiny standalone window yet
still loads on the 6.6 floor), an explicit **grow-only width** high-water mark
(a Window popup won't adopt its content's `implicitWidth`, and live-resampling
content would yoyo it), and a 500 ms **show-delay**.

**Placement** is dual, because a Window-type popup ignores its own `x`/`y` on
Wayland: the in-scene (Plasma) path uses item-relative `x`/`y` with a
screen-overflow flip, while the Window (standalone) path parents the popup to a
1×1 `anchorMarker` at the ring's interior-facing top corner — the compositor
anchors the popup to that parent-item rect and grows it into the screen. The
`openRight` prop (fed from `MainContent.windowAnchorCorner` → `_tooltipOpenRight`)
picks the side: a left-anchored widget opens its tooltips right, a right-anchored
one left, so the tooltip is always beside the ring, top-aligned, on-screen.

**Flicker fix**: a Window popup takes an `xdg_popup` pointer grab on open and
steals hover from the ring → hide → reopen loop (QTBUG-38084). The popup window
is marked `Qt.WindowTransparentForInput` (the tooltip is non-interactive), which
fixes it on Wayland; X11/XWayland keeps a faint first-show flash (flags are fixed
at creation, no pre-map QML hook — #148 tracks the C++ fix).

All of that chrome lives **once** in the non-visual **`TooltipBehavior.qml`**
helper (#149). Each tooltip instantiates it (`TooltipBehavior { id: behavior;
armed: root.armed; openRight: root.openRight; tip: tip }`), parents its
`QQC2.ToolTip` to `behavior.anchorMarker`, and binds `visible` / `width` to the
behavior's `_show` / `_maxContentWidth`. The helper owns the `HoverHandler`, the
show-delay `Timer`, the `samplingActive` / `_show` / `_displayed` state, the
`_applyPopupType()` heuristic, and the `anchorMarker`.

What the helper does **not** own is the **body**. A short-lived `HoverTooltip.qml`
base that injected the body via a `Loader` `contentItem` rendered WRONG with a
Window-type popup (in-scene/clipped, not a floating surface — caught live on Qt
6.10, on both rings, identically on standalone), and a default-property slot
captures the base's own `HoverHandler`. So each tooltip keeps its body as the
popup's **DIRECT** inline `ColumnLayout` `contentItem`. The split — chrome shared,
body per-file — is exactly what #149 extracted, and is guarded by
`tests/tooltip-behavior.test.mjs`. Full rationale: `core/CLAUDE.md` § "The body
must be the popup's DIRECT contentItem".

## `DiskTooltip.qml`

The **per-disk hover tooltip** (issue #68); chrome from the shared
`TooltipBehavior` (above), body here. One
line per shown disk: a removable/fixed `Kirigami.Icon` tinted to that ring's
colour (`isMask`), the volume label with a dimmed `mountpoint · fstype`
sub-line, the usage % + used/total, and the free space. All strings come from
the pure [`DiskTooltipModel.buildRows`](logic-modules.md#disktooltipmodeljs);
this view just lays them out, so it stays presentational.

| Property | Role |
|---|---|
| `armed` | True only on the disk ring. |
| `details` | `[partitionDetail]` in ring order (each `metrics.partitionDetail(id)`). `MainContent` computes it **only while hovered**, so `partitionDetail` — which kicks a statvfs (standalone) / reads total-free sensors (Plasma) — doesn't run every tick when no tooltip is up. |
| `colors` | Per-ring colours aligned to `details` (`MainContent._diskColors`); the icon tints to its ring so each line maps to its gauge. |
| `fallbackColor` | The shared ring colour, for a row with no per-partition colour. |
| `openRight` | Which side the Window popup opens toward (see "Placement" above). `MainContent` feeds it `_tooltipOpenRight`. Default `false` (open left). |

`MainContent` also binds `metrics.diskTooltipActive` to its `samplingActive`
(guarded `!== undefined`, so a backend predating the surface stays inert) — on
Plasma that gates the per-partition `total`/`free` Sensor subscriptions while no
tooltip is shown (`usedPercent` stays always-on for the ring). Covered by
`tests/qml/tst_DiskTooltip.qml`.

## `ProcessTooltip.qml`

A ring's **top-processes tooltip** (issues #69/#70); the
`samplingActive`/`armed`/show-delay/Window-popup machinery comes from the shared
`TooltipBehavior` (chrome above), the body stays here. **Generic over the ranked
metric** (Open/Closed): the CPU ring wires it for CPU%, the RAM ring reuses it
as-is by injecting memory `title` / `formatValue` / `footerText`. Dropped in as
a child of the ring delegate in `MainContent`; every other ring leaves it inert
(`armed: false`). Pure QtQuick + Kirigami + QtQuick.Controls — no platform
import, no metric-specific logic; everything comes in as props.

| Property / signal | Role |
|---|---|
| `armed` | Only the owning ring's delegate sets it true — gates the `HoverHandler` so sampling/showing never engage on other rings. |
| `processes` | Ranked `[{pid, name, …}]` (= `backend.topProcesses` or `backend.topMemProcesses`). One row each: name + dimmed `·PID` + the right-aligned value below. |
| `title` | Header line (CPU: `qsTr("Top processes — CPU")`; RAM: `qsTr("Top processes — Memory")`). |
| `formatValue` | `function(process) → string` for the right column — the parent injects the metric (CPU: `p ⇒ ProcessRanking.formatCpuPercent(p.cpuPercent)`; RAM: `p ⇒ ProcessRanking.formatMemory(p.rssKb) + " · " + ProcessRanking.formatMemPercent(p.rssKb, metrics.memTotalKb)`). |
| `footerText` | Footer line, empty → no footer (CPU: load average via `ProcessRanking.formatLoadAverages`; RAM: `"used  <used> / <total>"`). |
| `openRight` | Which side the Window popup opens toward (see "Placement" above). `MainContent` feeds it `_tooltipOpenRight`. Default `false` (open left). |
| `samplingActive` (readonly) | True while the pointer is over the ring. `MainContent` OR's the CPU and RAM delegates' states into a single `Binding` on `metrics.processSamplingActive`, so the backend samples **only** while either is hovered. |

Sampling starts on hover-**enter** (immediately), but the `QQC2.ToolTip`
only appears after a 500 ms delay — so the backend warms up during the
delay and the list is populated by the time the tooltip shows (a
`Gathering…` placeholder covers the rare first-tick gap). The tooltip is
a `Window`-type popup, content-width-bound and edge-aware — see
[`core/CLAUDE.md`](../contents/ui/core/CLAUDE.md) § "QQC2 popup over the
widget…" for why. The data sources are the two
[`ProcessSampler.qml`](#processsamplerqml-one-per-platform) adapters.
Covered by `tests/qml/tst_ProcessTooltip.qml`.

## `GpuTooltip.qml`

The **GPU-ring detail tooltip** (issue #71); chrome from the shared
`TooltipBehavior` (above), body here, the same direct-`contentItem` rule as the
other two. A key/value stat panel (model, utilization, VRAM used/total, temp,
power, clock) followed — on NVIDIA only — by a separator and a top-process
sub-list. All strings come from the pure
[`GpuTooltipModel`](logic-modules.md#gputooltipmodeljs): `buildStatRows(detail)`
emits the ordered rows and **skips any field the host doesn't report**, so the
panel degrades per hardware (NVIDIA shows all six rows; an Intel iGPU may show
only Model + Usage + Temperature). Pure QtQuick + Kirigami — no platform import.

| Property / signal | Role |
|---|---|
| `armed` | True only on the gpu ring; gates the `HoverHandler` so nothing samples/shows on other rings. |
| `detail` | The per-device `gpuDetail` object (`{model, usagePercent, vramUsedBytes, vramTotalBytes, tempC, powerW, clockMhz}`, every field absent-able). `MainContent` reads `metrics.gpuDetail` **only while hovered**, so the gated NVML/sysfs detail reads don't run every tick. |
| `processes` | Raw `[{pid, name, vramBytes}]` from `metrics.gpuProcesses` (NVIDIA only; `[]` on AMD/Intel/Plasma → no process section). The view ranks + caps them with `rankProcesses(…, DEFAULT_LIMIT)`. |
| `title` | Header line; defaults to `qsTr("GPU")`. |
| `openRight` | Which side the Window popup opens toward (see "Placement" above). `MainContent` feeds it `_tooltipOpenRight`. Default `false`. |
| `samplingActive` (readonly) | True while the pointer is over the gpu ring. `MainContent` binds `metrics.gpuDetailSamplingActive` to it via one `when`-gated `Binding` — a single gpu ring, so it follows the **disk** pattern (direct per-delegate gate) rather than the cpu/ram content-scope fan-in. |

`gpuDetail` / `gpuProcesses` are reactive `readonly property var` on **both**
adapters (not functions): a function call isn't a tracked binding dependency, so
the live tooltip would freeze — see
[`core/CLAUDE.md`](../contents/ui/core/CLAUDE.md) § "Reactive argless data". The
NVIDIA process list is ranked + capped to the displayed top-N **before** the
standalone `GpuSampler` resolves pid→name from `/proc`, so only shown pids touch
the GUI thread.

**Known multi-GPU limitation** (single-aggregate-panel by design — the plan
rejected per-GPU rows): on Plasma with more than one GPU, the VRAM row is the
`gpu/all` aggregate (summed across cards) while model / power / clock come from
the first Ready device. The "Model" row identifies which device those per-device
fields belong to. The standalone (NVML) path reads device 0 throughout, so it is
internally consistent. Covered by `tests/qml/tst_GpuTooltip.qml`.

## `MetricRow.qml`

One row of the metrics list:

```
[≡] [☑ CPU]  Overall processor usage
        └─ <optional extraContent — indented sub-row>
[≡] [☐ RAM]  Physical memory used   (description dimmed because disabled)
```

### Public API

| Property / signal | Description |
|---|---|
| `metricId` | the id (`"cpu"`, `"ram"`, …) — looked up in `MetricsCatalog.labelFor()` for the checkbox text |
| `enabled` | whether this metric is selected; drives the checkbox state + the row's dimmed/disabled look |
| `available` | whether the host has a live data source for this metric (default `true`). A **separate axis** from `enabled`: when `false` the description dims and a "not detected" annotation appears. The checkbox is frozen only when the metric is **both unavailable and unchecked** (enabling it would render a dead 0% ring); an already-enabled metric that loses its source stays toggle-able so the stale selection can be unchecked. Fed by `MetricsBody.isMetricAvailable(id)`, which reads the backend's `availableMetrics`. |
| `description` | secondary label to the right of the checkbox |
| `extraContent` | optional `Component` rendered indented below the main row (e.g. CPU's "show cores" toggle) |
| `extraContentEnabled` | whether the `extraContent` Loader's content is interactive (default: follows `enabled`). The `sensorTemp` row overrides it to `true` so its settings stay editable while the metric is off — configuring the sensor ID is precisely how the metric becomes available. |
| `unit` | layout unit (default `18`) — injected by the parent via `platforms/plasma/Theme.unit` |
| `smallSpacing` | row spacing (default `4`) — injected by the parent via `platforms/plasma/Theme.smallSpacing` |
| `toggled(bool on)` | emitted when the user clicks the checkbox |

### Disabled-state convention

When `enabled === false`:

1. **The master checkbox keeps full opacity** so the user can clearly
   see and re-enable it.
2. **The description label dims** (`opacity: 0.3` vs `0.55`).
3. **The `extraContent` Loader gets `enabled: row.extraContentEnabled`.**
   The default (`row.enabled`) makes QML cascade `enabled` to
   descendants — child controls (a sub-CheckBox) become non-interactive
   AND get the theme's disabled rendering. Don't render an "active"
   sub-option for a metric whose master toggle is off — unless the
   sub-option is what makes the metric usable (see `extraContentEnabled`
   above).

This convention applies to **all** rows that may carry `extraContent`,
not just CPU. New child-bearing metrics get it for free by setting
`extraContent`.

### Availability is a separate axis from enabled

`available` (default `true`) is independent of `enabled`/checked. The
checkbox binds `enabled: row.available || row.enabled` — interactive
whenever the metric has a data source OR is already checked. So it stays
toggle-able for an available metric (enable/disable freely) and for a
checked-but-now-unavailable one (uncheck a stale selection); only a metric
that is both unavailable and unchecked is frozen, since enabling it would
render a dead 0% ring. When `available === false` the description dims to
`0.3` (via the `_descriptionOpacity` helper, which avoids a nested ternary
across the two axes) and the `_unavailableLabel` ("not detected") shows. A
metric can flip back to available at runtime (a late-modprobed sensor),
re-enabling the row with no extra wiring.

### Tests

`tests/qml/tst_MetricRow.qml` pins each rule:

- Label rendering per id (`CPU`, `RAM`, `SWAP`, `GPU`, `DISKS`, unknown
  → uppercase fallback).
- Description passthrough, default empty.
- `_checked` mirrors `enabled`, click emits `toggled(true/false)`.
- Disabled dims description, **does not** dim the checkbox.
- `extraContent` null → Loader inactive/invisible; set → active +
  visible + implicitHeight grows.
- Disabled master → `extraLoader.enabled === false` → child CheckBox
  inherits `enabled === false`. Enabled master → child interactive.

## `PartitionRow.qml`

One row of the disk-partition picker, with an `available` axis mirroring
`MetricRow`'s. Kept as its own component (not folded into `MetricRow`) because
a partition is **label-driven** (a free-form volume name, not a catalog metric
id) and its unavailable state is a *remove action*, not a frozen checkbox —
bolting that onto `MetricRow` would break its ISP.

### Public API

| Property / signal | Description |
|---|---|
| `partLabel` | the volume label to render (or the cached last-known label / UUID for a stale row) |
| `available` | `true` → a toggle `CheckBox`; `false` → the greyed "not connected" stale variant |
| `checked` | checkbox state (available variant only) |
| `colorPickerComponent` | platform-injected ColorPicker `Component` for the per-partition color swatch (available variant); absent → no swatch |
| `customColor` | the partition's stored ring color (`""` = none → inherits `inheritedColor`); issue #67 |
| `inheritedColor` | the swatch's "unset" hint — the actual resolved shared ring color (`MetricsBody.sharedRingColor`, injected by the config wrapper), so the preview matches the real ring even when `colorTheme != system` |
| `unit` / `smallSpacing` / `iconSize` | theme tokens injected by the parent |
| `toggled(bool on)` | emitted on checkbox click (available variant) |
| `removeRequested()` | emitted on the trash button (stale variant) |
| `colorPicked(color)` / `colorCleared()` | emitted when the user confirms a color in the swatch / clears the override back to the shared color |

Used by `DiskPartitionPicker` in both the draggable picker (`available: true`,
with the color swatch) and the stale-row `Repeater` (`available: false`, no
swatch). The parent owns the partition id and wires the signals to
`setPartitionEnabled` / `removeStalePartition` / `setPartitionColor` /
`clearPartitionColor` (DIP: the leaf takes a label + color and emits, never
reaches for the id or the config). Test hooks: `_checkBox`, `_colorButton`,
`_clearColorButton`, `_staleLabel`, `_unavailableLabel`, `_removeButton`.
Covered by `tests/qml/tst_PartitionRow.qml`.

## `DiskPartitionPicker.qml`

The disk-partition picker, extracted from `MetricsBody` so that file stays
focused (and under the 500-line cap). A stateless view: it renders the
controller's partition model and forwards every action back through its single
`controller` property (the `MetricsBody`) — toggle, reorder, per-partition
color set/clear, and stale removal. Composition:

- a `DraggableList` of `PartitionRow`s (`available: true`) in ring-nesting order
  (top = outermost); reordering commits `partitionOrder`. The list auto-scopes
  its drag keys, so nesting inside the metrics `DraggableList` doesn't cross-fire.
- a "No partitions detected." hint when the model is empty.
- a `Repeater` of stale `PartitionRow`s (`available: false`) below, for
  configured-but-unplugged filesystems (issue #49).

Each available row carries the per-partition color swatch + clear button
(issue #67); the picker wires them to `controller.setPartitionColor` /
`clearPartitionColor`. Test hooks: `_emptyLabel`, `_partitionList`. Covered by
`tests/qml/tst_DiskPartitionPicker.qml`.

## Metrics-page sub-components (`MetricsRowDelegate`, `MetricSubOptions`, `SensorTempSettings`, `TempRangeSettings`, `TemperatureUnitSettings`)

The Metrics config page splits its per-metric sub-options out of
`MetricsBody.qml` so that file stays under the 500-line cap:

- **`MetricsRowDelegate.qml`** — the `DraggableList` row delegate: a
  `MetricRow` that reads the current row's `metricId` from the Loader parent
  and wires `enabled` / `available` / `description` / `toggled` to its
  `controller` (the `MetricsBody`). It also picks the row's `extraContent`
  from `subOptions` by metric id, and sets `extraContentEnabled: true` for
  `sensorTemp` (the settings are how the metric becomes configurable, so
  they stay editable while the row is off). The hwmon port (issue #164)
  re-enabled the editor on standalone and removed the now-purposeless
  `sensorTempSupported` gate flag.
- **`MetricSubOptions.qml`** — a `QtObject` holding one `Component` per
  metric sub-option (CPU cores toggle, temp-merge toggles, disk-IO split,
  disk-partition picker, sensor-temp settings). Defined once at body scope
  so bindings to the controller survive row destruction/recreation on
  reorder; each component forwards edits back to the controller. With
  issue #164 the bare `cpuTempMergeToggle` / `gpuTempMergeToggle` became
  `cpuTempOptions` / `gpuTempOptions`: a `Column` stacking the merge
  CheckBox above a `TempRangeSettings` bounds editor. The bounds editor
  stays visible regardless of the merge toggle — the range applies to the
  dedicated temp ring AND to the merged half-arc.
- **`SensorTempSettings.qml`** — the `sensorTemp` sub-option (rewritten
  for issue #164): a discoverable sensor picker with live validation,
  plus the ring-label editor and the shared min/max editor
  (`TempRangeSettings`). Stateless: takes `sensorId` / `sensorLabel` /
  `minC` / `maxC` / `tempUnit` as properties and emits
  `sensorIdEdited` / `sensorLabelEdited` / `minCEdited` / `maxCEdited`
  (DIP — the leaf never touches the config). The picker is an **editable
  ComboBox** (`objectName: sensorIdCombo`) backed by the `availableSensors`
  input (`[{id, label}]`): picking an entry commits its sensor id, typing
  stays possible as the free-text fallback for custom or regex ids —
  `sensorId` remains the single source of truth. Validation comes from
  the `sensorResolved` / `sensorLiveValue` inputs: resolved → a live
  reading label (`sensorStatusLabel`, "Currently 42.3 °C",
  tempUnit-formatted); an id set but unresolved → a contextual error
  InlineMessage (`sensorErrorMessage`); empty id → neither. Entering an
  id is what makes the metric available, so the rest of the form (ring
  label + bounds) stays collapsed until one is set. Covered by
  `tests/qml/tst_SensorTempSettings.qml`.
- **`TempRangeSettings.qml`** — the min/max SpinBox row + bounds-hint
  label for a temperature ring's custom bounds (issue #164, section 5),
  extracted from `SensorTempSettings` so the cpuTemp/gpuTemp rows share
  it. Stateless: `minC` / `maxC` / `tempUnit` in, `minCEdited` /
  `maxCEdited` out. The bounds are stored in °C (the ring maps that range
  onto the sweep) but displayed/edited in the user's temperature unit —
  labels, spinbox values and the live reading follow `tempUnit`, resolved
  via `Catalog.resolveTempMode` exactly like the rings (one °F step can
  collapse to the same rounded °C — harmless for a display bound). The
  spinboxes cross-clamp (`min < max` both ways, in °C before conversion)
  inside the schema's outer bounds (minC from -50 °C, maxC to 250 °C).
  Covered by `tests/qml/tst_TempRangeSettings.qml`.
- **`TemperatureUnitSettings.qml`** — the temp-unit radio row (Follow
  system / Celsius / Fahrenheit). Takes `tempUnit`, emits
  `tempUnitEdited`; the radios carry `objectName`s so tests can reach
  them via `findChild` (tests/CLAUDE.md leaf-control rule).

## `DraggableList.qml`

Generic vertical list with drag-to-reorder, deferred commit.

### Public API

| Property / signal | Description |
|---|---|
| `model` | any `ListModel` or JS array |
| `rowHeight` | minimum row height (rows may grow if `rowContent` is taller) |
| `rowSpacing` | gap between rows |
| `rowContent` | `Component` for the row content; the loaded root reads `parent.rowModel` / `parent.rowIndex` (see below) |
| `showHandle` | toggle the move icon on the left |
| `dragKey` | drag-and-drop scope key (default `"row"`), applied to each row's `Drag.keys` and every `DropArea.keys`. **Required when one `DraggableList` is nested inside another's rows** (the disk-partition picker inside the metrics list, `dragKey: "diskPartition"`): an unkeyed `DropArea` accepts *any* drag source (Qt), so two unscoped lists cross-fire — the inner drag floats but never reorders because the outer list's `DropArea`s swallow the drop. |
| `highlightColor` | active-row border + tint (default `"#3daee9"`) — inject via `platforms/plasma/Theme.highlightColor` |
| `backgroundColor` | dragged-row fill (default `"#1e1e1e"`) — inject via `platforms/plasma/Theme.backgroundColor` |
| `smallSpacing` | inner row padding (default `4`) — inject via `platforms/plasma/Theme.smallSpacing` |
| `iconSize` | drag handle icon size (default `16`) — inject via `platforms/plasma/Theme.iconSize` |
| `reordered(int from, int to)` | emitted on drop when the order actually changed |

### Usage

```qml
DraggableList {
    model: orderModel
    rowHeight: theme.unit * 2

    // Theme tokens injected from the parent's platforms/plasma/Theme instance.
    highlightColor: theme.highlightColor
    backgroundColor: theme.backgroundColor
    smallSpacing: theme.smallSpacing
    iconSize: theme.iconSize

    rowContent: Component {
        MetricRow {
            // DraggableList puts the row data on the Loader; read it
            // back via `parent`. See "Row data forwarding" below.
            readonly property string _metricId:
                parent && parent.rowModel ? parent.rowModel.metricId : ""

            metricId: _metricId
            enabled:  page.isEnabled(_metricId)
            // ...
        }
    }

    onReordered: function(from, to) {
        const next = Logic.applyMove(currentArr(), from, to)
        // sync your model + persist
    }
}
```

### How the drag works

Based on Qt 6's [Dynamic View Ordering tutorial](https://doc.qt.io/qt-6/qtquick-tutorials-dynamicview-dynamicview2-example.html).

- The handle is a `MouseArea` on the left strip. It uses Qt's native
  `drag.target: content` to make the row's `content` Rectangle follow
  the cursor along the Y axis — no manual `mapToItem`, no manual
  `_draggedY` bookkeeping. Qt's mouse grab + coordinate handling does
  the heavy lifting.
- `content.Drag.active: handleArea.drag.active` lights up Qt's
  drag-and-drop signalling. Each row carries a `DropArea` that records
  the hovered index in `_dropTarget` via `onEntered`. On release the
  `reordered` signal fires.
- `DropArea.onExited` resets `_dropTarget` to `_dragSource` whenever
  the cursor leaves a row. Without this the "drag away then back to
  origin" case would emit a (src, wrong) reorder — see the
  `SCENARIO_drag_away_then_back_to_origin_no_emit` test.
- Other rows shift visually via a `Translate` transform driven by
  `Logic.computeYShift()`. The shift magnitude is the **source row's**
  vertical extent (height + spacing), so variable-height rows work too
  (see MetricRow's `extraContent`).
- While dragging, `content` is reparented to `root.contentItem` via a
  `State` with `ParentChange` + `AnchorChanges` (the latter undoes
  the four anchors individually — `anchors.fill: undefined` is invalid
  in `AnchorChanges`).

### Row data forwarding (Loader → rowContent)

The `rowContent` Component lives in a different file from
`DraggableList.qml`. QML's implicit context-property propagation
through `Loader` is unreliable across Qt versions / KCM containers —
plain `model.X` inside the loaded item gives empty results. Workaround:
the `Loader` exposes `rowModel` and `rowIndex` as plain properties; the
loaded root reads them via `parent.rowModel` / `parent.rowIndex`.

This is the regression guard behind the
`DraggableListForwarding.test_rowContent_receives_metricId_via_parent_rowModel`
test.

### Drag tests

`tests/qml/tst_DraggableList.qml` exercises:

- Forwarding: `parent.rowModel.metricId` and `parent.rowIndex` arrive
  in the loaded rowContent.
- Drag down (row 0 → row 2), drag up (row 2 → row 0), drag to adjacent
  row — all emit `reordered(src, tgt)` with the right indices.
- No-op drag (no threshold cross) doesn't emit.
- **SCENARIO**: drag row 1 down to row 2 then walk back to row 1 and
  release → `_dropTarget` rewinds to 1 (via `DropArea.onExited`) and no
  reorder fires.

`tests/qml/tst_ReorderCycle.qml` chains a simulated drag with the
same `onReordered` handler `configMetrics` uses (`Logic.applyMove` →
`ListModel.clear + append`) and asserts the final list order.

### Gotchas (preserved across rewrites)

1. **`content`'s State must use individual anchors, not
   `anchors.fill`.** `AnchorChanges` can only undo each of the four
   anchors separately; `anchors.fill: undefined` triggers
   *"Cannot assign to non-existent property 'fill'"* and the whole
   delegate fails to load.
2. **Handle `MouseArea` is a SIBLING of `content`, not a child.**
   When `ParentChange` reparents `content` during a drag, a child
   `MouseArea` would be carried along — its local coordinate frame
   would shift mid-drag, producing chaotic events.
3. **Variable row heights need the per-frame source extent.** The
   `yShift` binding reads `root.itemAtIndex(_dragSource).height +
   rowSpacing` each frame, not a precomputed constant — without this,
   rows with `extraContent` (e.g. CPU's sub-toggle) would shift by the
   wrong amount.

## Platform adapters (`contents/ui/platforms/plasma/`)

Thin Plasma-only adapters that `core/` components consume via
properties — keeps everything under `contents/ui/core/` free of
`org.kde.*` imports (the load-bearing invariant of the
plasma-isolation seam, enforced by the `finish-branch` skill). See
[`docs/plasma-isolation/plan.md`](plasma-isolation/plan.md) for the
broader context.

### `PlaceholderKCM.qml`

`KCM.SimpleKCM` subclass declaring the KDE-bug-484541 `cfg_<key>` +
`cfg_<key>Default` placeholder pair for every `main.xml` entry, once.
Every config page (`configMetrics.qml`, `configAppearance.qml`,
`configAbout.qml`) uses it as its root type and overrides only the
keys it bridges with `property alias` — overriding a base
`property var` with an alias is legal QML, so the per-page blocks
collapse into this single seam. Adding a config key touches this file
plus the owning page's alias; the other pages need nothing.

Guarded by `tests/config-pages-placeholders.test.mjs` (text-level:
base covers every `main.xml` key, every `config.qml` page extends the
base). Full gotcha walkthrough:
[`docs/config-dialog.md`](config-dialog.md) § Gotcha 1.

### `Theme.qml`

Item re-exposing Kirigami theme tokens under a stable surface:

| Property | Source |
|---|---|
| `textColor` | `Kirigami.Theme.textColor` |
| `highlightColor` | `Kirigami.Theme.highlightColor` |
| `backgroundColor` | `Kirigami.Theme.backgroundColor` |
| `unit` | `Kirigami.Units.gridUnit` |
| `smallSpacing` | `Kirigami.Units.smallSpacing` |
| `iconSize` | `Kirigami.Units.iconSizes.small` |
| `isDarkMode` | derived: `bool`, WCAG relative luminance of `backgroundColor` < 0.5 |

`isDarkMode` reacts to Plasma color-scheme switches because
`Kirigami.Theme.backgroundColor` itself reacts; consumers
(`MainContent.qml`'s `ringColor` binding via `ColorThemes.resolveColor`)
re-evaluate without a widget restart.

Instantiated once per top-level file (e.g. `main.qml`,
`configMetrics.qml`) with `id: theme`. Children read `theme.X` and
pass it to leaves as explicit properties — DIP, no scope-chain
trickery through Loaders.

Smoke-tested by `tests/qml/tst_Theme.qml`.

### `ThemedIcon.qml`

One-line wrap of `Kirigami.Icon`. Consumed by `DraggableList.qml` for
the drag handle icon. Standalone equivalent (future) will back this
with `Image { source: "image://theme/..." }`.

Smoke-tested by `tests/qml/tst_ThemedIcon.qml`.

### `ColorPicker.qml`

Two-line wrap of `org.kde.kquickcontrols.ColorButton`. Consumed by
`AppearanceBody.qml` for the "Custom" theme's light + dark color
inputs. Forces `showAlphaChannel: false` (the rings handle alpha via
`arcOpacity`); otherwise a transparent pass-through, so the standard
`color` property and `accepted` signal of `ColorButton` are visible
on the wrapper directly.

This file is the **only** place `org.kde.kquickcontrols` is imported.
The standalone equivalent (future) will back this with a plain
`QQC2.Button` triggering a `QtQuick.Dialogs.ColorDialog`.

### `ConfigStore.qml`

Read-only view onto `Plasmoid.configuration`. Re-exposes every
persisted config key as a typed property so `main.qml` (and any
future reader) consumes `configStore.X` instead of reaching into
`Plasmoid.configuration` directly.

| Property | Type | Source key |
|---|---|---|
| `metricOrder` | `string` | `Plasmoid.configuration.metricOrder` |
| `enabledMetrics` | `string` | `Plasmoid.configuration.enabledMetrics` |
| `enabledPartitions` | `string` | `Plasmoid.configuration.enabledPartitions` (checked disk partitions; empty = aggregate ring on Plasma / `$HOME` FS on standalone) |
| `partitionOrder` | `string` | `Plasmoid.configuration.partitionOrder` (disk partition display order; first = outermost ring; empty = alphabetical) |
| `partitionLabels` | `string` | `Plasmoid.configuration.partitionLabels` (JSON UUID→label cache for the disconnected-partition stale rows; empty = `{}`) |
| `diskPartitionColors` | `string` | `Plasmoid.configuration.diskPartitionColors` (JSON UUID→custom ring color `#rrggbb`; a partition with no entry inherits the shared ring color; empty = `{}`. Issue #67) |
| `showCpuCores` | `bool` | `Plasmoid.configuration.showCpuCores` |
| `mergeCpuTemp` | `bool` | `Plasmoid.configuration.mergeCpuTemp` (hide `cpuTemp` ring, render it as the right half of the `cpu` ring) |
| `mergeGpuTemp` | `bool` | `Plasmoid.configuration.mergeGpuTemp` (same for the GPU pair) |
| `tempUnit` | `string` | `Plasmoid.configuration.tempUnit` (`auto` / `celsius` / `fahrenheit`) |
| `checkForUpdatesEnabled` | `bool` | `Plasmoid.configuration.checkForUpdatesEnabled` — opt-out flag for the periodic GitHub release check |
| `lastUpdateCheck` | `double` | `Plasmoid.configuration.lastUpdateCheck` — Unix ms of the last successful check; `0 = never`, drives the 24h cache TTL |
| `latestKnownVersion` | `string` | `Plasmoid.configuration.latestKnownVersion` — cached tag (e.g. `"v0.4.0"`) from the last fetch |
| `acknowledgedVersion` | `string` | `Plasmoid.configuration.acknowledgedVersion` — the version the user clicked "Got it" on; the badge stays hidden until a newer one appears |
| `localVersion` | `string` | `Plasmoid.metaData.version` — exposed here so `core/UpdateChecker.qml` can compare against the cached remote without importing Plasma |
| `orientation` | `string` | `Plasmoid.configuration.orientation` |
| `ringSize` | `int` | `Plasmoid.configuration.ringSize` — window WIDTH (px) in standalone; drives the autosize and the rings fill it 100% (vertical = N square rings stacked; horizontal = N square rings side-by-side, each `ringSize/N` wide). In Plasma the panel container may still stretch / shrink the widget regardless. Default 180, range 80-800. |
| `fontFamily` | `string` | `Plasmoid.configuration.fontFamily` — `""` = system font |
| `fontWeight` | `int` | `Plasmoid.configuration.fontWeight` — Qt font weight of the centre values (default 300) |
| `fontScalePercent` | `int` | `Plasmoid.configuration.fontScalePercent` — 50–150, default 100 |
| `textOpacity` | `real` | `Plasmoid.configuration.textOpacity` |
| `trackOpacity` | `real` | `Plasmoid.configuration.trackOpacity` |
| `arcOpacity` | `real` | `Plasmoid.configuration.arcOpacity` |
| `animationsEnabled` | `bool` | `Plasmoid.configuration.animationsEnabled` — default `true`; see [Ring → Animation](#animation) |
| `colorTheme` | `string` | `Plasmoid.configuration.colorTheme` |
| `colorMode` | `string` | `Plasmoid.configuration.colorMode` |
| `customColorLight` | `color` | `Plasmoid.configuration.customColorLight` |
| `customColorDark` | `color` | `Plasmoid.configuration.customColorDark` |
| `textColorMode` | `string` | `Plasmoid.configuration.textColorMode` (`system` follows `Kirigami.Theme.textColor`; `custom` picks between the two below) |
| `customTextColorLight` | `color` | `Plasmoid.configuration.customTextColorLight` |
| `customTextColorDark` | `color` | `Plasmoid.configuration.customTextColorDark` |
| `backgroundEnabled` | `bool` | `Plasmoid.configuration.backgroundEnabled` — the halo behind the rings (#170), off by default |
| `backgroundColor` | `color` | `Plasmoid.configuration.backgroundColor` |
| `backgroundOpacity` | `real` | `Plasmoid.configuration.backgroundOpacity` |
| `backgroundSpread` | `int` | `Plasmoid.configuration.backgroundSpread` — % of the ring radius the halo extends past the rings |
| `backgroundEdgeSoftness` | `int` | `Plasmoid.configuration.backgroundEdgeSoftness` — % of the halo's shorter side faded to transparent |

**Implemented as an Item, not a singleton.** `Plasmoid` is a context
property injected by the Plasma shell on the QML root scope, so it
only resolves when accessed from inside the loaded `PlasmoidItem`
tree. A singleton living outside that scope would see `Plasmoid` as
undefined.

**Mostly reads-only by design.** SimpleKCM's `cfg_*` magic is still
the canonical write path for user-editable settings. The single
exception is the update-check group: the widget's runtime path (not
a config dialog) writes `latestKnownVersion` and `lastUpdateCheck`
on a successful GitHub fetch, and `acknowledgedVersion` on "Got it"
clicks. ConfigStore exposes two thin writer functions for that path:

| Function | What it persists |
|---|---|
| `recordUpdateCheck(version, timestampMs)` | the latest GitHub tag + the check timestamp; called by `core/UpdateChecker.qml` after a successful XHR |
| `acknowledgeVersion(version)` | the version the user dismissed via "Got it" in the About page |

Both write through `Plasmoid.configuration.X = …` directly — KConfig
flushes the file lazily, so the cached state survives widget
restarts. A standalone build's adapter would back these writers with
`Qt.labs.settings.setValue(...)` instead.

A standalone build will ship a parallel `ConfigStore.qml` backed by
`Qt.labs.settings`, exposing the same property surface.

Smoke-tested by `tests/config-store.test.mjs` — Node text-level
guard (asserts every persisted config key is declared, readonly,
and bound to the matching `Plasmoid.configuration.X` key). A
QML-runtime test isn't viable: `ConfigStore.qml` transitively
requires the Plasma desktop runtime (`org.kde.plasma.plasmoid`
QML module), which CI doesn't install — see the test file's
preamble for the rationale.

### `MetricsBackend.qml`

Wraps the KSysGuard sensor instances used by the Plasma build.
Mixes two patterns: **statically-bound `Sensors.Sensor` instances**
for universal ksysguard ids (`cpu/all/usage`, `memory/*/usedPercent`,
`disk/all/usedPercent`, `cpu/all/averageTemperature`, `gpu/all/usage`),
and **runtime discovery via `Sensors.SensorTreeModel` + `Instantiator`**
for the multi-arity ids that vary per machine (per-core CPU usage,
per-GPU temperature, per-GPU usage).

**Public surface** (the only thing `main.qml` consumes):

| Member | Description |
|---|---|
| `coreValues` (readonly property var) | array of per-core CPU usage values — length matches the discovered `cpu/cpu*/usage` count, with `\|\| 0` fallback for not-yet-ready sensors |
| `loading` (readonly property bool) | `true` until the universal aggregates (`cpuTotal`, `ramSensor`) have reached `Sensor.Ready` — drives the 100%-fill "warming up" animation in `MainContent` |
| `availableMetrics` (readonly property var) | catalog ids that currently have a live data source. Plasma: each metric whose `Sensor.status === Ready` (gpu/gpuTemp via the `_gpuUsageReady()` / `_gpuTempReady()` instantiator walks). Standalone: cpu/ram/disk always, cpuTemp once `_cpuTempPath` resolves, swap iff `SwapTotal > 0`, gpu/gpuTemp iff NVML reported available, sensorTemp once the configured id resolves to a live hwmon path (#164 — the old hard `false` is gone). Consumed by `MainContent` (drop dead rings) and `MetricsBody` (grey out the picker rows). |
| `metricValue(id)` (function) | latest value for one of the catalog metric ids — universal ids go through `Catalog.valueFromSensorMap`, `gpu` and `gpuTemp` are dispatched to the dynamic-discovery helpers below |
| `metricRawTemp(id)` (function) | latest raw °C reading for ids that expose a temperature sensor (`cpu` via static, `gpu` via discovery); `0` for others |
| `metricTempPercent(id)` (function) | same value mapped to 0–100 via `MetricsCatalog.tempToPercent` with the catalog default bounds. Kept on the public surface but **no longer called by core** — since #164 `MainContent` maps `metricRawTemp(id)` locally with the per-metric configured bounds (`_tempBounds`), which this function doesn't know. |
| `availablePartitions` (readonly property var) | `[{id, label}]` — discovered mounted filesystems for the disk multi-ring picker (Plasma: via the shared `DiskPartitions` adapter; standalone: via `/proc/mounts` + `DiskDiscovery`) |
| `partitionsReady` (readonly property bool) | Plasma only: forwards `DiskPartitions.ready` — false until the incremental `SensorTreeModel` walk settles. The config picker gates its destructive stale-row removal on it (issue #49). |
| `defaultPartitionIds` (readonly property var) | partition ids to show when the user has selected none — `[]` on Plasma (falls back to the `disk/all` aggregate ring); the `$HOME`-bearing filesystem on standalone |
| `partitionValue(id)` (function) | latest 0–100 usage % for one discovered partition (Plasma: a live `disk/<uuid>/usedPercent` sensor; standalone: a **non-blocking** read of the last-good `statvfs` of the partition's representative mountpoint — see the async note below). Requesting an id also subscribes it to refreshes, so only the selected partitions are probed. |
| `partitionDetail(id)` (function) | full per-partition detail for the disk-ring hover tooltip ([#68](https://github.com/manuacl/ring-monitor/issues/68)): `{id, label, mountpoint, fstype, usedPercent, totalBytes, freeBytes, removable}`, same shape on both platforms (assembled by `DiskMetrics.buildPartitionDetail`). `usedPercent` is the same value `partitionValue(id)` returns — the figure the ring is drawn from, never recomputed. Bytes: Plasma reads the `disk/<uuid>/total` + `/free` ksysguard leaves; standalone reads `totalBytes`/`freeBytes` from the same off-GUI-thread `statvfs` cache (`freeBytes` = available, the df "Avail"). `mountpoint`/`fstype`/`removable` come from `MountInfo` (findmnt) on Plasma, `DiskDiscovery` (`/proc/mounts`) on standalone. The tooltip model degrades to percent-only when the byte source hasn't resolved (`totalBytes ≤ 0`). |
| `removablePartitions` (readonly property var) | Plasma only (Phase 2, [#58](https://github.com/manuacl/ring-monitor/issues/58)): `[{id, label}]` of the **currently-mounted removable** filesystems (USB keys, SD cards), sourced from `MountInfo` (findmnt) rather than ksysguard. `MainContent` unions it with the manual selection via `DiskMetrics.resolveDiskRingIds`, so a plugged key auto-shows a ring and an unplugged one self-heals away with no trip through Settings. The per-ring value still flows through `partitionValue(id)` (ksysguard exposes the sensor while mounted; only set/unmount detection froze, which `MountInfo` sidesteps). Absent on standalone until Phase 4 — `MainContent` guards with `\|\| []`. |
| `removableTrackingActive` (property bool) | Plasma only: gate for the `MountInfo` findmnt poll. `main.qml` sets it `true` only while the disk ring is enabled, so a disk-disabled widget spawns no subprocess ([#59](https://github.com/manuacl/ring-monitor/pull/59) review finding 1). Deliberately **not** also gated on `Plasmoid.expanded` — with `preferredRepresentation: fullRepresentation` the rings draw inline on the desktop where `expanded` (a popup signal) is not reliably true, which would break auto-show there. |
| `mountedPartitionIds` (readonly property var) | Plasma only: every currently-mounted UUID (fixed + removable) from the live `MountInfo` findmnt poll (the kernel mount table, so btrfs-subvolume / non-block mounts are included and a still-mounted disk isn't wrongly dropped). `MainContent` gates the manual disk selection on it via `DiskMetrics.resolveDiskRingIds`, so an unmounted partition's ring self-heals away even though ksysguard's tree freezes on unmount and keeps listing the gone UUID ([#58](https://github.com/manuacl/ring-monitor/issues/58)). Empty until the first poll returns (treated as "no data, don't gate"). |
| `mountedAvailablePartitions` (readonly property var) | `availablePartitions` intersected with `mountedPartitionIds` (via `DiskMetrics.filterToMounted`). The config picker uses this instead of the raw list so a partition ksysguard still lists after unmount ([#58](https://github.com/manuacl/ring-monitor/issues/58) — the frozen tree, stale even on a fresh backend) drops from the selectable checkboxes and, if still configured, surfaces as a greyed stale row. Empty `mountedPartitionIds` → passthrough (warm-up). |
| `sensorTempId` (property string) | the user-picked custom temperature sensor id (issue #164). Plasma: a ksysguard sensor id (`lmsensors/.../temp1`). Standalone: a stable hwmon id (`<chip>/temp<N>` — never a `hwmonN` path, see [`HwmonTempDiscovery.js`](logic-modules.md#hwmontempdiscoveryjs)), bound from ConfigStore in `platforms/standalone/Main.qml`. |
| `sensorTempResolved` / `sensorTempValue` (readonly) | whether the configured `sensorTempId` currently resolves to a live reading, and its raw °C (NaN while unresolved). Drives the `sensorTemp` entry of `availableMetrics` on both platforms and the config picker's live validation. |
| `tempSensors` (readonly property var) | `[{id, label}]` of every discovered temperature sensor — the picker's model. Populated only while discovery runs (see the gate below); `[]` otherwise. |
| `tempSensorDiscoveryActive` (property bool, Plasma only) | gate for the `TempSensorDiscovery` child — only `configMetrics.qml` sets it `true` (on its own backend instance), so the panel widget never probes the sensor tree for the picker. The standalone backend has no equivalent gate: it reuses one `HwmonTempSensors` probe with `active: false` and reads only the configured sensor's file per tick. |

The disk-partition discovery on Plasma lives in a separate reusable
adapter, `platforms/plasma/DiskPartitions.qml` (its own
`SensorTreeModel` walk → `[{id, label, sensorId}]`, id = the fs UUID,
label = the volume name). The per-partition `Sensor` instances built
from that list live in a second adapter,
`platforms/plasma/DiskPartitionSensors.qml` — split out of
`MetricsBackend` when the tooltip (#68) grew each partition from one
ksysguard leaf (`usedPercent`) to **three** (`usedPercent` + `total` +
`free` bytes), which would have breached the 500-line cap. It owns the
`Instantiator`, the last-good value cache, and the `partitionValue` /
`partitionDetail` reads; `MetricsBackend` feeds it
`diskPartitions.partitions` + `mountInfo.mounted` and forwards the two
functions so `MainContent` still sees one `metrics` object. The config
dialog
(`configMetrics.qml`) instantiates a **whole `MetricsBackend`** of its
own — the KCM page runs in a separate context from the live widget, so
it can't read the running one — and feeds `MetricsBody.diskPartitions`
from `backend.mountedAvailablePartitions` (the mount-gated list, not the
raw `availablePartitions`, so an unplugged-but-frozen partition isn't
offered as a live checkbox; it sets `removableTrackingActive: true` so the
findmnt poll runs while the dialog is open) and `MetricsBody.availableMetrics`
from `backend.availableMetrics`. (The Plasma backend has no `Timer`; its
`Sensor`s are pushed by ksysguard, so this extra instance is a cheap,
short-lived probe for the duration of the config dialog.)

**Dynamic discovery** (the substantive change vs. the earlier
6-core-hardcoded model): on `Component.onCompleted` and on every
`sensorTree.rowsInserted`/`Removed`/`modelReset`, the backend walks
the tree, collects sensor ids, and feeds them to
`Catalog.classifyDiscoveredIds()` (pure, tested in
`tests/metrics-catalog.test.mjs`). The classified arrays
(`_coreUsageIds`, `_gpuTempIds`, `_gpuUsageIds`) drive three
`Instantiator`s that spawn the matching `Sensors.Sensor` instances.
For GPU temp and GPU usage, helper accessors (`_gpuTempValue`,
`_gpuUsageValue`) iterate the Instantiator children and return the
value of the first `Sensor.Ready` instance — GPU usage prefers the
aggregate `gpu/all/usage` when available and falls back to the first
discovered per-GPU sensor.

The "tick" pattern (`_coreTick`, `_gpuTempTick`, `_gpuUsageTick`) is
the standard QML workaround for binding to a dynamic collection of
properties: each instantiated `Sensor` bumps its tick `onValueChanged`,
and the `coreValues` / `_gpuXValue` readonly bindings declare the
tick as a dependency so they re-evaluate on every tick — yielding
the same animation pipeline as the previous static-binding model
without the hardcoded count assumption.

**Why `availableMetrics` reads the gpu ticks first**: the readiness
helpers `_gpuUsageReady()` and `_gpuTempReady()` walk the
`gpuUsageInstantiator` / `gpuTempInstantiator` delegates directly.
QML tracks only the properties read at initial evaluation of a binding —
a plain `for (i) { inst.objectAt(i).status }` loop does not re-evaluate
when a delegate's `.status` changes after the loop was first set up.
Reading `backend._gpuUsageTick` / `backend._gpuTempTick` as the first
lines in the `availableMetrics` expression makes them tracked
dependencies, so every tick bump (onStatusChanged in the delegate)
triggers a full re-evaluation of the map. The universal sensors'
`.status` reads below need no tick because `Sensor.status` carries a
NOTIFY signal that QML's binding engine tracks directly.

The standalone build ships a parallel
`platforms/standalone/MetricsBackend.qml` exposing the same public
surface, backed by direct kernel reads through the `ProcReader` /
`NvmlReader` C++ helpers instead of ksysguard: `/proc/stat` (CPU
usage + per-core), `/proc/meminfo` (RAM + swap — `SwapTotal`/`SwapFree`,
which covers zram),
`/sys/class/hwmon` + `/sys/class/thermal` (CPU temperature, via
`CpuTempDiscovery.js`), per-filesystem `statvfs` for the disk
multi-ring (`/proc/mounts` + `DiskDiscovery.js`, deduped by device,
the `$HOME` filesystem as the default), and NVML / `libnvidia-ml`
(NVIDIA GPU usage + temperature). It polls on a single `Timer` at 2 Hz (500 ms) to match
the ksysguard daemon's push cadence, where the Plasma adapter relies
on the daemon's own rate. AMD/Intel GPU (sysfs) is a follow-up. Layer detail:
[`../contents/ui/platforms/standalone/CLAUDE.md`](../contents/ui/platforms/standalone/CLAUDE.md).

The disk `statvfs` runs **off the GUI thread** (issue #48): `statvfs(3)`
blocks uninterruptibly on an unresponsive mount (stale NFS/CIFS, hung
autofs, spun-down USB), so `partitionValue(id)` calls the async
`ProcReader.requestStatvfs(mount)` (background read on a detached worker
thread) + `cachedStatvfs(mount)` (last-good, empty → 0% until the first
read lands) rather than the synchronous `statvfs()`. On completion the
helper emits `statvfsReady(mount)` and the backend bumps a dedicated
`_partTick` so the disk rings re-render. Requests are deduped while in
flight (one stuck thread per hung mount, never a pile) and throttled per
mount; the worker is detached rather than pooled so a mount stuck in the
syscall can't block process exit. A hung mount then just holds its
last-good ring value while every other ring keeps updating. The Plasma
adapter is unaffected (it reads cached ksysguard sensor values, which
never block).

Smoke-tested by `tests/metrics-backend.test.mjs` — same pattern as
`tests/config-store.test.mjs`. CI can't run a qmltestrunner test
that loads `org.kde.ksysguard.sensors`; the Node test inspects the
QML source and asserts the public surface + every catalog sensor +
the 6 per-core sensors are declared.

### `TempSensorDiscovery.qml` (Plasma only)

Celsius-sensor discovery behind the sensorTemp picker (issue #164) —
extracted from `MetricsBackend.qml` to keep that adapter under the
500-line cap (same pattern as `DiskIoSampler` / `ProcessSampler`). Two
phases, every decision deferred to the pure
[`TempSensorCatalog.js`](logic-modules.md#tempsensorcatalogjs) module:

1. Walk the `SensorTreeModel`, keep leaf ids whose DisplayRole looks
   like a temperature reading ("Composite (°C)") — the cheap pre-filter
   that drops regex/group nodes and non-temperature leaves without
   probing them.
2. An `Instantiator` of live `Sensors.Sensor` over those candidates;
   `buildTempSensorEntries` keeps the ones reporting Celsius
   (`unit === 1000` — the KSysGuard Unit enum isn't exposed to QML) and
   `Ready`, and shapes the `[{id, label}]` picker list (duplicate names
   disambiguated, stable sort).

Gated by `active` (default `false`): only the config dialog turns
discovery on (`configMetrics.qml` sets `tempSensorDiscoveryActive: true`
on its own `MetricsBackend` instance), so the panel widget never probes
the sensor tree for the picker. Public surface: `active`, `sensors`
(`[]` while gated off). The KSysGuard quirks behind the pre-filter (no
Name/Unit roles on the tree model, regex nodes never going Ready) are
documented in
[`platforms/plasma/CLAUDE.md`](../contents/ui/platforms/plasma/CLAUDE.md)
§ "KSysGuard sensor quirks".

The standalone counterpart is `platforms/standalone/HwmonTempSensors.qml`
(a ProcReader-based probe over `/sys/class/hwmon`, decisions in
[`HwmonTempDiscovery.js`](logic-modules.md#hwmontempdiscoveryjs)) — the
settings dialog owns one with `active` while visible (2 Hz readings for
the picker's live values); the standalone `MetricsBackend` reuses the
same probe with `active: false` to share the enumeration glue and reads
only the configured sensor per tick.

### `MountInfo.qml`

Plasma adapter for the live set of mounted filesystems **with removable
classification** — the data ksysguard does not provide (it exposes only
the volume label + `usedPercent` per UUID, no mountpoint, no removable
flag). It runs `findmnt -P -o UUID,TARGET,LABEL` through
`org.kde.plasma.plasma5support`'s `DataSource` (engine `"executable"`),
parses it with [`MountInfo.js`](logic-modules.md#mountinfojs)'s
`parseMountPairs`, and tags each row with
`DiskMetrics.isRemovableMount(mountpoint)`. `findmnt` (kernel mount
table) is used rather than `lsblk` (block-device view) so the mounted
set is **complete** — it includes btrfs-subvolume and other mounts
lsblk's singular `MOUNTPOINT` can report empty, which the live-mount
self-heal gate relies on (a still-mounted disk absent from the set
would be wrongly dropped).

| Member | Description |
|---|---|
| `mounted` (readonly property var) | `[{uuid, label, mountpoint, removable}]`, one per mounted filesystem with a UUID. `uuid` is ksysguard's `disk/<uuid>` key (lower-cased to match — findmnt prints vfat serials uppercase), so a consumer joins this onto the per-partition sensors to know which are removable / currently mounted. |
| `pollMs` (property int) | re-scan cadence (default 2000) — the unplug-detection latency. |
| `active` (property bool) | when `false` the poll `Timer` is stopped, so no subprocess runs. `MetricsBackend` drives it from `removableTrackingActive` (true only while the disk ring is enabled), so a disk-disabled widget spawns nothing ([#59](https://github.com/manuacl/ring-monitor/pull/59) review finding 1). |

`MetricsBackend` consumes `mounted` (filtered to `removable`) as its
`removablePartitions` surface — see that section for how `MainContent`
unions it into the rendered ring set.

Reading mount state ourselves is also what makes removable rings
**self-heal on unplug** (issue #58): the long-lived ksysguard
`SensorTreeModel` freezes on unmount (no `rowsRemoved`, status stays
`Ready`, a re-walk still lists the gone UUID), but re-running `findmnt`
always reflects reality. Why a subprocess and not a file read: QML
`XMLHttpRequest` on `file:///proc/...` is blocked in plasmashell and
there is no `org.kde.solid` QML import on the target, so the executable
engine is the remaining native path. The command is **bare** (`findmnt`,
no hardcoded directory) — the engine runs it with the session `PATH`, so
pinning an absolute path would only hurt portability (the no-absolute-path
rule); a missing `findmnt` just leaves `mounted` empty (fixed disks, driven
by ksysguard, are unaffected).

Text-guarded by `tests/mount-info.test.mjs` (alongside the pure
`parseMountPairs` tests) — same reason as the other Plasma adapters: its
plasma5support import keeps it out of `qmltestrunner`.

### `RestartPending.qml` / `RestartBanner.qml`

Plasma adapter + config-dialog banner for an update installed while
plasmashell keeps the old widget loaded
([#172](https://github.com/manuacl/ring-monitor/issues/172)). A KDE Store
/ Discover update replaces the package on disk, but the running widget —
and `Plasmoid.metaData.version` — stay on the version loaded at shell
startup (verified live on Plasma 6.7.5, in both the widget and the config
dialog). The config dialog, however, loads the **new** pages from disk, so
settings added by the update show up and do nothing (the #170 report).

`RestartPending.qml` reads the package's own `metadata.json`
(`Qt.resolvedUrl("../../../../metadata.json")`, so it works wherever the
package is installed) through the plasma5support `executable` engine and
compares its `KPlugin.Version` with `Plasmoid.metaData.version`, via
[`RestartPending.js`](logic-modules.md#restartpendingjs).

| Member | Description |
|---|---|
| `restartPending` (readonly bool) | both versions known and different |
| `active` (property bool) | when `false` no subprocess runs |
| `pollMs` (property int) | re-read cadence (default 5 min) |
| `restartPlasma()` (function) | runs `RestartPending.RESTART_COMMAND` — only ever on a user click |

Consumers: `main.qml` feeds `UpdateChecker.restartPending` (the in-widget
badge), and `RestartBanner.qml` — a `Kirigami.InlineMessage` with a
"Restart Plasma" action — is the `header` of `PlaceholderKCM`, so every
config page carries it. Text-guarded by `tests/restart-pending.test.mjs`.

### `ProcessSampler.qml` (one per platform)

The source for the CPU-ring and RAM-ring **process tooltips** (issues
#69/#70): top processes by CPU% or RSS, with load-average and
used/total memory footers. There are **two** —
`platforms/standalone/ProcessSampler.qml` and
`platforms/plasma/ProcessSampler.qml` — each instantiated by its
`MetricsBackend`, which forwards the full surface:

| Property forwarded by `MetricsBackend` | Provides |
|---|---|
| `processSamplingActive` (alias) | Gate: sampling runs only while true. |
| `topProcesses` | Top-20 `[{pid, name, cpuPercent}]` by CPU%, re-ranked each tick. |
| `topMemProcesses` | Top-20 `[{pid, name, rssKb}]` by RSS, re-ranked each tick. |
| `loadAverages` | `[1, 5, 15]`-min load averages for the CPU tooltip footer. |
| `memUsedKb` | MemTotal − MemAvailable in kB (RAM tooltip footer). |
| `memTotalKb` | MemTotal in kB (RAM tooltip footer). |

All six are **properties** (not functions) so tooltip bindings track them
and lists refresh live. Both adapters rank through the shared
[`core/ProcessRanking.js`](logic-modules.md#processrankingjs); CPU% is
**total-normalised** (0-100%, rows sum toward the aggregate ring), not
per-core. Both gate all sampling on `active` so there's **no background
process polling** — a tooltip flips it true on hover.

- **Standalone** owns its own `ProcReader` + 500 ms `Timer`
  (`running: active`). Each tick reads `/proc/stat` (the system-wide
  jiffy denominator), lists `/proc` for pid dirs, reads each
  `/proc/<pid>/stat`, parses via
  [`ProcParser.js`](logic-modules.md#procparserjs). CPU total
  normalisation is intrinsic (process jiffy delta over the system-wide
  delta). The prev snapshot is dropped when `active` flips off so a
  re-open starts fresh (a stale snapshot would yield a bogus first
  delta). RSS is derived directly from `rssPages * pageSize/1024` (no
  delta needed); `pageSize` is cached once via `reader.pageSize()` at
  startup. Memory footer values come from `/proc/meminfo` parsed by
  `MemInfoParser.js` each tick; `memUsedKb = memTotal − memAvailable`
  (MemAvailable is the kernel's reclaimable estimate, not raw MemFree).
  Guard: `tests/standalone-process-sampler.test.mjs`.
- **Plasma** uses `org.kde.ksysguard.process` `ProcessDataModel`
  (`enabled: active`, `flatList`, `enabledAttributes: [name, pid,
  usage, memory]`), reading the raw `Value` role per row. ksysguard's
  `usage` is **per-core** (a thread reads ~100%, total can reach
  `coreCount*100` — confirmed in libksysguard `processes.cpp`), so the
  sampler **divides by `coreCount`** (injected = `coreValues.length`)
  to reach the same total semantics. The `memory` attribute's `Value`
  is already KiB (RSS minus shared). Load averages come from
  `cpu/loadaverages/loadaverage{1,5,15}` sensors; memory footer values
  from `memory/physical/used` and `memory/physical/total` sensors
  (ksysguard reports bytes; divided by 1024 to surface kB, matching the
  standalone unit). Guard: `tests/plasma-process-sampler.test.mjs`.

Both files import a host-only module (`RingMonitor.Standalone` /
`org.kde.ksysguard.*`) absent from the CI container, so they're
text-guarded rather than run under `qmltestrunner`.

### `DiskIoSampler.qml` (one per platform)

The source for the disk-I/O **throughput** ring (issue #77) — distinct
from the disk **usage** % ring. There are **two** —
`platforms/standalone/DiskIoSampler.qml` and
`platforms/plasma/DiskIoSampler.qml` — each instantiated by its
`MetricsBackend`, which forwards the gate (`diskIoSamplingActive`) and a
reactive `io` **property**: `{readBps, writeBps, combinedBps, readPercent,
writePercent, combinedPercent}`. `io` is a property (not a function) so
the ring binding tracks it and refreshes live; the `*Bps` feed the MB/s
label, the `*Percent` the sweep (combined by default, read/write split via
a toggle, wired in the UI PR). Both scale the rate onto the arc through
[`core/DiskIoScale.js`](logic-modules.md#diskioscalejs)'s auto-scaling
rolling peak (per component, so read / write / combined don't share one
ceiling), and both gate sampling on `active` so an off-screen ring costs
nothing (the issue's "sample only while on screen" requirement).

- **Standalone** owns its own `ProcReader` + 500 ms `Timer`
  (`running: active`). Each tick reads `/proc/diskstats`, aggregates
  **whole physical disks** via
  [`DiskStatsParser.js`](logic-modules.md#diskstatsparserjs) (partitions +
  virtual/stacked devices dropped to avoid double-counting), and derives
  read/write byte/s from the **sample delta**. The baseline is dropped
  when `active` flips off (a re-show would otherwise flash a huge stale
  delta), and a transient empty read is skipped rather than seeding a zero
  baseline. Guard: `tests/standalone-disk-io-sampler.test.mjs`.
- **Plasma** reads ksysguard's `disk/all/read` + `disk/all/write` byte/s
  sensors (`enabled: active`), which report the **rate directly** — no
  sample delta, so there's no stale-baseline hazard; the `_reset` just
  zeroes the rates. An unread sensor (`NaN` before the first push) is
  coerced to 0 so the surface matches standalone byte-for-byte. Guard:
  `tests/plasma-disk-io-sampler.test.mjs`.

In both, the per-component peaks are **kept** across an off/on toggle so a
re-shown ring keeps its learned scale instead of re-warming from the floor.
Both import a host-only module absent from the CI container, so they're
text-guarded rather than run under `qmltestrunner`.

### `GpuDetailSensors.qml` (Plasma only)

Tooltip-gated ksysguard sensor child for the GPU ring hover tooltip (issue
#71). Lives beside `MetricsBackend` in `platforms/plasma/` — the
`org.kde.ksysguard.sensors` import keeps it out of `core/`.

**Why a separate file**: the tooltip-only sensors (VRAM bytes,
per-device power, clock, model name) must be subscribed only while the
tooltip is shown; folding them into `MetricsBackend` would push them
permanently. Same split rationale as `DiskPartitionSensors` (three
extra leaves per partition → #68 tooltip) and `ProcessSampler` (process
polling → #69 gate).

**Why aggregate for VRAM, per-device for power/clock/name**: ksysguard
exposes `gpu/all/usedVram` and `gpu/all/totalVram` as aggregate uint64
byte leaves, but has **no** `gpu/all/power`, `gpu/all/coreFrequency`, or
`gpu/all/name` — those three exist only per device (`gpu/gpuN/...`). The
tooltip panel picks the first-Ready device value for each.

| Member | Description |
|---|---|
| `gpuDeviceIds` (property var) | Sorted device bases from `MetricsCatalog.classifyDiscoveredIds()` (e.g. `["gpu/gpu0"]`). Driven by `MetricsBackend._gpuDeviceIds`. |
| `active` (property bool) | Gate: all sensors carry `enabled: active`, so the daemon pushes nothing while false. Set by `MetricsBackend.gpuDetailSamplingActive`, which `MainContent` flips on tooltip hover. |
| `gpuExtra()` (function) | Returns `{model, vramUsedBytes, vramTotalBytes, powerW, clockMhz}`. Every field is `undefined` when its sensor is not yet Ready — `GpuTooltipModel.buildStatRows` skips undefined rows. Reads `_tick` as its first line (reactive dependency tracking). |

Internally: two static `Sensors.Sensor` instances for `gpu/all/usedVram`
+ `gpu/all/totalVram`; an `Instantiator { id: deviceInst }` whose
delegate carries three per-device sensors (`/name`, `/power`,
`/coreFrequency`). All sensors carry `enabled: gpuDetail.active` and
bump `_tick` `onValueChanged` (the standard tick-counter pattern for
`Instantiator`-driven `readonly` bindings — see
`platforms/plasma/CLAUDE.md`).

Guarded by text-level assertions in `tests/metrics-backend.test.mjs`.

### `GpuSampler.qml` (standalone only)

Standalone GPU sampling — extracted from `MetricsBackend` when the 500-line
cap was reached (issue #71 tooltip). Owns the `NvmlReader` C++ helper,
the AMD/Intel sysfs discovery (`GpuDiscovery.js`), and the per-tick sampling
logic. There is no Plasma counterpart; the Plasma `MetricsBackend` handles GPU
directly through ksysguard `Sensors.Sensor` instances.

**Inputs:**

| Property | Role |
|---|---|
| `reader` | The parent MetricsBackend's `ProcReader` (injected; not owned here) |
| `detailActive` | True only while the GPU tooltip is shown; gates detail polling (VRAM/power/clock/model) |

**Public surface** (consumed by MetricsBackend):

| Member | Description |
|---|---|
| `usage` (readonly real) | GPU utilisation 0–100 % from this tick |
| `tempC` (readonly real) | Raw GPU temperature in °C (NaN until resolved) |
| `available` (readonly bool) | True when this tick's read succeeded — NVML available or AMD sysfs busy-read finite (liveness model: disappears ≤1 tick on device removal) |
| `tempAvailable` (readonly bool) | True when this tick's temp read succeeded — covers NVML, AMD hwmon, Intel hwmon, nouveau hwmon |
| `sample()` | Per-tick GPU work; MetricsBackend's 500 ms Timer calls it. Passes `detailActive` to `NvmlReader.sample()` so NVML only returns extended fields when armed |
| `gpuDetail()` | Returns last-good detail snapshot: `{model, usagePercent, vramUsedBytes, vramTotalBytes, tempC, powerW, clockMhz}` — each field is `undefined` when no source was found or all reads failed; never coerces NaN to 0 (MetricsBackend's `_coerceTemp` handles that for the ring surface) |
| `gpuProcesses()` | Returns last-good NVIDIA top-GPU-processes snapshot: `[{pid, name, vramBytes}]` sorted by VRAM descending (up to 20 entries). NVIDIA only; AMD/Intel sysfs → `[]`; empty until NVML reads succeed and `detailActive` is true. Calls C++ `NvmlReader::runningProcesses()` (non-fatal NVML v2 symbols; requires driver ≥ R460) via `dedupeByPid` to collapse per-process compute + graphics duplicates, resolves pid→name from `/proc/<pid>/stat`. |

**Always-on path** (identical semantics to the old MetricsBackend inline block):
NVML (`NvmlReader.sample(detailActive)`) runs first; if `nvml.available` is
false, the AMD/Intel sysfs branch runs (retry gate bounded by
`_gpuMaxResolveAttempts = 60`, ~30 s at 2 Hz). Availability flags use a
**liveness model** (derived from this tick's read success, not path
non-emptiness) so an AMD eGPU hot-unplug causes the ring to disappear within
≤1 tick. The `||`-not-`&&` retry gate keeps both paths open until both resolve
(issue #83).

**Gated detail path** (new in #71): when `detailActive` is true, NVML detail
keys (`model`, `vramUsedBytes`, `vramTotalBytes`, `powerW`, `clockMhz`) are
read from `nvml.*`; AMD sysfs reads `mem_info_vram_used` / `mem_info_vram_total`
(bytes) and `power1_input` (microwatts → divided by 1e6 for watts). All detail
reads use omit-on-failure: a non-finite result never overwrites a last-good
stored value, so `gpuDetail()` returns stable values between ticks. NVIDIA
`gpuProcesses()` also runs gated (requires driver ≥ R460); deduplication via
`GpuTooltipModel.dedupeByPid` ensures each process appears once per tooltip.

Text-guarded by `tests/standalone-metrics-backend.test.mjs` (the "GpuSampler
wires AMD/Intel GPU via GpuDiscovery sysfs" and "NVIDIA GPU via GpuSampler"
test blocks, alongside the MetricsBackend wiring guards).

### `BatterySampler.qml` (one per platform)

The battery-ring source (issue #94). There are **two** —
`platforms/plasma/BatterySampler.qml` (ksysguard, the
`org.kde.ksysguard.sensors` import keeps it out of `core/`) and
`platforms/standalone/BatterySampler.qml` (`/sys/class/power_supply/BAT*`
via the injected `ProcReader` +
[`BatteryStatus.js`](logic-modules.md#batterystatusjs)) — each
instantiated by its `MetricsBackend`. Both feed the shared
[`BatteryAggregate.js`](logic-modules.md#batteryaggregatejs) and expose the
**same** `battery` surface, so `MainContent` renders either unchanged. The
standalone one was extracted (not left inline in `MetricsBackend._sample()`)
to mirror the Plasma shape and keep the at-cap standalone backend lean.

**Plasma — why a `SensorTreeModel` walk**: ksysguard keys batteries by a UDI
tail (`power/<udi>/chargePercentage`), not a fixed `BAT0`/`BAT1` index, and
there is **no** `power/all/chargePercentage` aggregate. So the sampler
enumerates `power/*/chargePercentage` leaves from the tree (re-walked on
`rowsInserted` / `rowsRemoved` / `modelReset`, coalesced through a zero-interval
`Timer`), then spawns **one `Instantiator`** whose per-battery delegate holds the
percent and `design` `Sensor`s (using the delegate's required `modelData`, not
a `parent.modelData` lookup). (One Instantiator, not two zipped by index: two
parallel ones can differ in `count` mid model-change and drop a valid-percent
battery for a frame.)

**Plasma — system vs peripheral**: ksystemstats' power plugin wraps *every*
`Solid::Battery`, which includes wireless mice, keyboards and headsets — so
an unfiltered walk showed a BAT ring at the mouse+keyboard average on a
battery-less desktop. Probed against the live daemon, peripherals report
`capacity`, `design` and `charge` as `0`:

```
power/de-cb-a3-43/name = "Logitech G502"     capacity=0 design=0 charge=0 chargePercentage=58
power/98-fc-86-a2/name = "Logitech G915 TKL" capacity=0 design=0 charge=0 chargePercentage=67
```

so a positive `design` both identifies a system battery and supplies its
capacity weight. The test is **negative** — a peripheral is recognised by its
zeros — which makes the degraded mode safe: a system battery reporting `0`
is skipped rather than mistaken for a peripheral's reading. Classification
waits for the `design` sensor to reach `Ready`, so a desktop never flashes a
ring during warm-up. Sensor ids are matched with an **anchored** pattern
because the tree also surfaces regex matcher nodes (the same reason
`classifyDiscoveredIds` anchors its disk patterns).

**Standalone — cached discovery**: the battery dir set and each battery's
capacity weight (`energy_full`/`charge_full` — design capacity, drifts on a
wear timescale of months) are resolved once (bounded warm-up re-list while
none found, then settles — the CpuTemp/GpuSampler discipline), so the 2 Hz
`sample()` reads only the live `capacity` + `status` files. A battery-less
desktop never re-lists after the warm-up window. `available` is a **scalar**
written only on change, so the backend's `availableMetrics` binding doesn't
get a fresh object every poll and rebuild the ring strip at 2 Hz.

| Member | Description |
|---|---|
| `battery` (readonly property var) | `{ percent: 0–100, charging: bool, available: bool }` from `BatteryAggregate.aggregate()`. `available:false` on a desktop (no discovered batteries) hides the ring via the #52 availability interface. Plasma reads `_tick` first (Instantiator tick-counter pattern); standalone reassigns the object each `sample()`. |
| `available` (readonly bool, standalone) | Change-gated mirror of `battery.available` for the `availableMetrics` map (see above). |
| `sample()` (standalone) | Per-tick work; the backend's 500 ms Timer calls it (same pattern as `GpuSampler`). |

**Charging cue.** Both adapters resolve `charging` to the same thing (a
plugged-in battery, charging **or** full, is charging). `MainContent` passes
it to `Ring.charging`, which draws a monochrome vector bolt (`core/ChargingGlyph.qml`)
centred **above** the centre readout when charging and draws nothing while
discharging; the percentage itself stays vertically fixed across both states
(no layout shift) — see [`battery-ring/spec.md`](battery-ring/spec.md) § 3.4. The earlier opacity dim
was removed: `0.55` is exactly `Ring.qml`'s `arcOpacityFactor` for
subordinate nested arcs, so a discharging battery read as a sub-ring.

The two hosts derive `charging` from different data because ksysguard
exposes **no** charge-state enum and its `chargeRate` sign is unreliable:
ksystemstats reported `-23.5098 W` on a laptop that was charging at
`+23.5 W` in UPower. Plasma therefore subscribes to the `powermanagement`
DataEngine through `plasma5support` and maps its aggregate `Battery.State`
(`Charging` or `FullyCharged` → charging); the engine already ORs
`isPowerSupply()` system batteries and skips peripherals. Standalone reads
sysfs `status` (`Charging` / `Full` → charging).

Text-guarded by `tests/metrics-backend.test.mjs` (Plasma: the single-Instantiator
+ `SensorTreeModel`-walk + tick-counter + `aggregate()` wiring + the
`powermanagement` State charging SCENARIO) and
`tests/standalone-metrics-backend.test.mjs` (standalone: delegation to the
child, the change-gated `available`, cached discovery, sysfs reads); the pure
fold is covered in Node by `tests/battery-aggregate.test.mjs`.

### `CpuTempPath.qml`

`contents/ui/platforms/standalone/CpuTempPath.qml` resolves the CPU
temperature sysfs file for the standalone backend: it walks
`/sys/class/hwmon` and falls back to `/sys/class/thermal` through the
injected `ProcReader`, delegating the "which entry is the CPU" decisions
to `CpuTempDiscovery.js`. Extracted from `MetricsBackend.qml` to stay
under the 500-line cap; stateless, since the caller owns the resolved path
and the bounded warm-up retry.

TODO: flesh out `tests/qml/tst_CpuTempPath.qml` beyond the smoke stub.

## Update-notification flow

A widget-side check against GitHub Releases drives a subtle "new
release" badge on the first ring and a dedicated config page that
surfaces the new version + install methods. Three files share the
flow: the pure semver / cache logic lives in
[`core/UpdateCheck.js`](logic-modules.md#updatecheckjs), the runtime
wiring in `core/UpdateChecker.qml`, the UI in `core/AboutBody.qml`
(rendered by the top-level wrapper `configAbout.qml`).

### `UpdateChecker.qml`

Portable runtime (pure QtQuick — no Plasma imports) that fires
`XMLHttpRequest` to the `api.github.com/repos/manuacl/ring-monitor/releases`
**list** on Component completion, gates the call with a 24h TTL via
`UpdateCheck.shouldRecheck`, picks the newest scope-relevant release via
`UpdateCheck.pickRelevantRelease`, and persists the result through the
injected `configStore` (so a standalone build can back the same
public surface with a different write layer).

| Public surface | What it exposes |
|---|---|
| `localVersion` / `remoteVersion` / `acknowledgedVersion` (readonly) | mirrored from `configStore` — single source of truth |
| `platform` (string) | which build is running — `"plasma"` / `"standalone"`, wired by each adapter. Gates which releases notify (issue #89); empty disables the filter |
| `updateAvailable` (readonly bool) | drives the badge and the AboutBody status block; computed via `UpdateCheck.shouldNotify` (scope-filtered by `platform`) |
| `restartPending` (bool, input) | Plasma only ([#172](https://github.com/manuacl/ring-monitor/issues/172)): an update is installed but plasmashell still runs the old widget. `main.qml` binds it from [`RestartPending.qml`](#restartpendingqml); it lights the same badge as `updateAvailable`. Always `false` on standalone (no hot-update path). |
| `check()` (function) | force a network probe, bypassing the TTL gate |
| `acknowledge()` (function) | persists "Got it" — sets `acknowledgedVersion = remoteVersion` |
| `openStorePage()` (function) | `Qt.openUrlExternally` to the KDE Store entry (where the user-facing changelog lives) |
| `releasesApiUrl` / `storePageUrl` / `cacheTtlMs` (readonly) | overridable knobs (the standalone build could repoint the URLs) |

`platform` makes each build notify only on releases scoped to it (tag
suffix `-p` / `-s`, appended at release time by `version.yml` — see
[issue #89](logic-modules.md#updatecheckjs) and
[releasing.md](releasing.md)). Every adapter sets it: `"plasma"` from
`main.qml` / `configAbout.qml` (and the config-sidebar gate in
`config.qml`), `"standalone"` from the standalone `Main.qml` /
`SettingsOnlyRoot.qml`. Until a release happens to be single-scope,
tags are unsuffixed and every build is notified, as before.

The XHR handler is intentionally silent on failure — a network blip
or a malformed JSON response leaves the cached state untouched and
the user sees nothing wrong. The next TTL cycle retries.

### `AboutBody.qml`

Portable Kirigami `FormLayout` rendering the "Release" / "New
release" config page. Four visible states drive the status block:

1. `checkForUpdatesEnabled === false` → "Update checks are disabled."
2. `remoteVersion === ""` (first run before the XHR lands) → "Checking for updates…"
3. `updateAvailable` → "Update available: vX.Y.Z" + `[Open KDE Store] [Got it]` buttons
4. otherwise → "You are running the latest version."

The wrapper [`configAbout.qml`](#configabout-qml-wrapper) declares the
ConfigCategory twice in `contents/config/config.qml` so the same body
appears at the top of the sidebar (named "New release") when there's
something to notify about, and at the bottom (named "Release") for
ambient discovery the rest of the time. Plasma 6 has no public
"open-at-category" API; the dynamic `visible` toggle on
`ConfigCategory` is the workaround.

Smoke-tested by `tests/qml/tst_AboutBody.qml` — exercises each of
the four states + the action signal wiring (`acknowledgeClicked`,
`openStorePageClicked`, `checkForUpdatesToggled`).

A fifth row, "Start automatically on login", is gated on
`autostartAvailable` (false on the Plasma side, true on standalone).
When visible, the checkbox state mirrors `autostartEnabled` and
emits `autostartToggled(on)` — the standalone wrapper wires that to
the `Autostart` C++ helper, which creates / removes
`~/.config/autostart/dev.manuacl.ringmonitor.desktop`. Plasma users
manage autostart from the panel layout, so the row stays hidden
there.

A sixth row, "Show in application menu", follows the identical gated
pattern (`menuEntryAvailable` / `menuEntryEnabled` /
`menuEntryToggled(on)`). The standalone wrapper wires it to the
`MenuEntry` C++ helper, which creates / removes
`~/.local/share/applications/dev.manuacl.ringmonitor.desktop` — giving
a downloaded AppImage a launcher entry without root or a system-wide
MIME default (issues [#101](https://github.com/manuacl/ring-monitor/issues/101) /
[#102](https://github.com/manuacl/ring-monitor/issues/102)). The
`Exec=` resolution (AppImage path + XDG quoting + the
`env QT_QPA_PLATFORM=xcb` prefix) is shared with `Autostart` via
`standalone/desktop_entry.{h,cpp}`. Plasma users get a menu entry from
the `.plasmoid` install, so the row stays hidden there. Note the
bootstrap limit: the *first* launch still needs `chmod +x` (a browser
download arrives without the executable bit) — the binary can't set its
own `+x` before it runs, so the README documents the manual step.
