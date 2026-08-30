# Stable Roadbook UI specification

Read this only when maintaining the template or performing detailed UI QA. Ordinary runs reuse `assets/template/` unchanged.

## Visual system

The page is a travel magazine / road handbook, not an admin dashboard. Preserve the semantic palette:

```text
paper, paper-deep
surface, surface-muted
ink, ink-soft, ink-faint
pine, pine-deep, pine-soft
amber, blue, violet
```

The route outline is warm white `#fffdf8`.

## Desktop layout

Default layout:

```text
Roadbook | draggable separator | AMap
```

- Roadbook defaults to roughly 390–470px.
- The separator is pointer-draggable, supports Left/Right, Home/End, and double-click reset.
- Width persists in localStorage.
- Toolbar modes are Roadbook / Split / Map.
- `Esc`, when no popup is open, restores Split.
- Roadbook-only may expand readable content to a larger centered measure.

The font menu has four Roadbook-only scales:

```text
small   90%
normal 100%
large  115%
xlarge 130%
```

Do not scale the AMap canvas or AMap controls with Roadbook text.

## Day navigation and header

- Generate Overview and D1…Dn from `trip.dayCount` / `days`; never hardcode a final day.
- The header's kicker, title, date range, stats, overview heading, map context, and browser metadata are data-driven.
- Without a primary aggregate, show only duration/day statistics instead of inventing mileage.
- With branches, label trip totals “主方案” only when the data declares a primary/default scenario; never assume an “A line.”
- On narrow screens the day rail scrolls horizontally, hides the scrollbar, shows left/right edge fades, and scrolls the current Day into view.

## Timeline

Use the three-column structure:

```text
Time | Axis | Content
```

Time uses tabular numerals and `white-space: nowrap`; ranges such as `07:20—07:30` stay on one line. Do not use negative-margin dot positioning or Day-specific offsets.

## Container queries

Both panels use `container-type: inline-size`. Component adaptation follows actual Roadbook/Map panel width after desktop dragging, not only the browser window width.

## Mobile

Mobile retains Roadbook / Split / Map modes and defaults to Split.

```text
Roadbook ≈ 38%
Map      ≈ 62%
```

In mobile Split:

- show only the day navigation in the Roadbook header;
- hide kicker, title, date range, and trip stats;
- restore the full header in Roadbook-only mode;
- keep one app-level 44×44 settings control outside the map DOM;
- the settings popover contains view mode and four text sizes;
- hide the desktop map context card and legend;
- keep map style, fit view, AMap Scale, and gesture zoom;
- hide AMap `+/-` ToolBar.

Use `env(safe-area-inset-*)` on all four sides. Coarse-pointer controls target approximately 40–44px and retain `touch-action` behavior suitable for buttons versus the separator.

## Map styles and controls

Keep:

```text
normal  → 标准
fresh   → 草色青
macaron → 马卡龙 (default)
```

Apply style changes with `map.setMapStyle()`. Do not reconstruct Map, Marker, Polyline, or geometry. Persist preference.

## Driving route visuals

One real Driving route creates exactly one `AMap.Polyline`, using native outline and direction properties.

| Context | Certainty | Weight | Opacity | Border | zIndex |
|---|---|---:|---:|---:|---:|
| Overview | normal | 3 | 0.52 | 1 | 72 |
| Overview | conditional | 3 | 0.34 | 1 | 70 |
| Selected | normal | 7 | 0.96 | 2 | 92 |
| Selected | conditional | 7 | 0.78 | 2 | 88 |

- `isOutline: true`, `outlineColor: #fffdf8`.
- Overview uses `showDir: false`.
- Selected Day uses `showDir: true`.
- Direction comes only from real geometry order; no arrow Marker, bearing calculation, canvas arrows, or duplicate outline/main Polylines.
- Selected visibility and certainty come from current Display Context / Route Usage Registry.

Flight is a blue dashed geodesic schematic. Rail is a violet dotted/dashed schematic. Both must be described as schematic rather than real geometry.

The coordinate registry includes confirmed POIs that may anchor a schematic without becoming a Marker. The Marker registry includes only `markerDisplay` POIs. Selected Branch schematic visibility comes from that Branch's Display Context; do not scan and show every Branch's Flight/Rail segments at once.

## Markers

Categories:

```text
hotel, airport, station, sight, service, parking, stop
```

Use inline SVG, not emoji, icon fonts, CDN icons, or external images. Lucide-derived paths retain the ISC attribution comment.

Marker category resolution is `displayCategory` → explicit itinerary usage → AMap type → conservative fallback. `routingFacilityCategory` never overrides `displayCategory`; one itinerary place still produces at most one Marker.

Marker root remains 44×50; internal shell is 34×34; AMap anchor is `bottom-center`. Scale only the internal visual:

```text
normal      1.00
active      ≈1.06
highlighted ≈1.16 + halo + zIndex 300
```

Root dimensions must not change, or the anchor jumps.

Recommended z-index layers:

| Category | Overview | Active |
|---|---:|---:|
| stop/service/parking | 110 | 160 |
| sight | 120 | 170 |
| airport | 125 | 175 |
| station | 128 | 178 |
| hotel | 130 | 180 |

Highlighted is 300.

Overview minimum zoom:

```text
airport 4, sight 5, hotel 6, station 7,
service 8, parking 8, stop 8
```

Update on `zoomend`, not high-frequency `zoomchange`. A selected Day shows all of its displayed POIs regardless of overview zoom threshold.

Marker click highlights, pans/zooms, and opens an InfoWindow with original display name, category, address, Day, and the first active material warning. Missing warning status means active; `status: resolved` is filtered. Approved routing proxies keep the original title; proxy notice is opt-in. When routing facility and display semantics differ, the existing InfoWindow may add one short “车辆导航点” line without changing the title or adding an `≈` badge.

## Legend and status

Desktop legend contains only:

```text
Driving road
Flight schematic
Rail schematic
```

The route status card follows:

- Loading/Preparing: persistent.
- Warning/Failed: persistent and retryable where appropriate.
- Complete: visible about 1500ms, then fades.

Protect timers with a sequence/token so an old Day's completion timer cannot hide a new Day's loading state.
