# Validation and browser QA

Validation is a release workflow, not a final glance.

## Data release gate

Run after POIs, routes, and geometry are complete:

```powershell
& <skill>/scripts/validate-data.ps1 `
  -ProjectRoot <roadbook-project> `
  -Stage Release
```

It verifies:

- Markdown SHA-256 and line count still match;
- parsed Days and sourceRefs;
- every driving usage has explicit `executionConditional`;
- branch defaults are resolved and valid;
- ordinary Days do not contain mutually exclusive fallback/alternative Driving or `selfDriveAlternatives` without Branches;
- Branch `activationConditional` is separate from segment execution semantics (legacy Branch fields remain readable);
- all referenced POIs exist and displayed POIs are confirmed AMap results;
- Flight/Rail schematic endpoints have confirmed AMap coordinates even when `markerDisplay` is false;
- explicit `displayCategory` values are valid and are not replaced by routing-facility type;
- non-driving segments have no Driving route key;
- every Driving key has a successful `LEAST_TIME` cache entry and confirmed matching endpoints;
- required named corridors have confirmed steps/waypoint/user evidence and any routing-anchor waypoints change the route key;
- user-confirmed objects have no matching active approval/confirmation warnings;
- route distance/duration are positive;
- route-geometry key set, identities, policies, point counts, coordinates, sources, and completeness all match.

`-Stage Data` may be used before geometry capture to inspect the data/route model, but it is not a release pass.

## Single-file build

In the target project, the default private-sharing build is:

```powershell
.\build-single.ps1 -Profile Share
```

For a full development/audit payload:

```powershell
.\build-single.ps1 -Profile Audit
```

The builder validates JSON, inlines CSS/app/config/four data objects, escapes HTML raw-text terminators and U+2028/U+2029, writes UTF-8 no BOM, derives a safe filename from trip metadata, and uses an atomic replace with recoverable timestamped backup. Share projects the exact runtime fields referenced by `app.js`, removes candidates, confirmations, sourceRefs, manual resolutions, Driving steps, resolved warnings, and other query/audit metadata, and compresses JSON without reducing geometry precision. Audit preserves the complete caches. Both Profiles use the same `app.js`.

Then run:

```powershell
& <skill>/scripts/validate-build.ps1 -ProjectRoot <roadbook-project> -Profile Share
```

Run the equivalent command with `-Profile Audit` for the Audit output. Validation reads build metadata, requires embedded itinerary, poiCache, routeCache, complete routeGeometry, application APIs, and no required local `styles.css`, `app.js`, or `config.js` references. Share additionally fails with `SHARE_BUILD_PROJECTION_INVALID` when runtime data is missing or audit-only payload remains. A private single file intentionally embeds the JS API configuration; the validator never prints it.

## Browser QA widths

Actually inspect core behavior at:

```text
320, 360, 390, 430, 768, 1024, 1440, 1920
```

Use a local HTTP preview for development and the final single file for the file-mode check when the browser surface permits it. Reload after code/build changes. Screenshots are evidence, not a substitute for state assertions.

### Mobile checklist

- 38/62 Split.
- Compact header contains only day navigation.
- Day navigation swipes horizontally with no visible scrollbar and correct edge fades.
- One app-level mobile settings button remains reachable in all three modes.
- Roadbook-only restores full header; Map-only hides Roadbook.
- Safe-area padding works in portrait and landscape.
- Map context and legend are hidden.
- AMap Scale remains; AMap `+/-` toolbar is hidden.
- Text scale affects Roadbook only.

### Desktop checklist

- Separator drag, keyboard, double-click reset, and persisted width.
- Roadbook/Split/Map modes and `Esc` restore.
- Four text sizes.
- Three map styles without Map reconstruction.
- Fit View, Marker click, highlight, and InfoWindow.
- Container-query adaptation after changing panel width.

### Route checklist

Overview:

- thin roads;
- no direction arrows;
- conditional roads are visually weaker;
- zoom-based Marker density.

Selected Day:

- only current Display Context routeKeys and POI keys;
- thick warm-white outlined roads;
- native direction arrows;
- route-status count matches visible current routes;
- static geometry means no new Driving request.
- Selected certainty uses segment `executionConditional`, not Branch activation condition.
- Flight/Rail schematics belong only to the selected Branch; `markerDisplay: false` endpoints may still anchor them.

### Branch checklist

For every branch on every branch Day, switch through all options and assert that routeSummary, metrics, schedule, POIs, Marker set, route keys, certainty, status, and fit view change together. Rapid switching must not reinitialize the Map or let a stale status timer win.

## Diagnostic API

`window.__ROADBOOK_TEST__.getSnapshot()` includes at least:

```text
dataReady, dataSource, mapReady
selectedDay, selectedBranch, selectedBranchByDay
displayedRouteCount, displayedRouteKeys
displayedPoiCount, displayedPoiKeys
poiCount, poiCountsByCategory
routeCount, visibleDrivingRouteCount
conditionalVisibleDrivingRouteCount
drivingRoutesWithDirectionCount
routeGeometryItemCount, routeStates, geometrySources
drivingRequestCount
desktopView, mobileView, sidebarWidth, textSize, mapStyle
mapZoom, routeStatusState, routeStatusVisible, isMobileLayout
```

The control API uses `setDayBranch(dayNumber, branchId)`, never a Day-specific method.

`window.RoadbookDev.getGeometryStatus()` must report complete static coverage and `drivingRequestCount: 0` on a clean final first load.

## Genericity and secret scan

Before release, scan the entire Skill or generated project as appropriate:

- no Golden Reference destination names, day-specific branch APIs, POI IDs, route keys, source fingerprint, coordinates, or geometry in the Skill;
- no real `jsApiKey`, `securityJsCode`, or MCP Web Service Key in the Skill;
- no `YOUR_*` placeholder in a final build;
- no Node/npm/Vite/React dependency;
- no final runtime dependency on the reference repository or GitHub.

## Non-destructive dry run

For template changes, use an isolated temporary project. A small explicitly synthetic fixture may test schemas and build mechanics. To compare against a Golden Reference, copy its existing confirmed data only into the temporary output; never package that data in the Skill and never modify the reference project. Remove verified temporary output when the test ends.

Separately test `capture-geometry.ps1` with `-RouteLimit 1`, an isolated output path, and a known confirmed temporary route. Final production capture must omit `-RouteLimit`.
