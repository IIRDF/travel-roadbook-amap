# Real Driving geometry workflow

Static real geometry is a release requirement, not an optional manual follow-up.

## Source and extraction

The only default geometry source is:

```text
AMap JS API 2.0
→ AMap.Driving
→ routes[0].steps[].path
```

Distance and duration continue to come from MCP route-cache results. Geometry does not overwrite itinerary facts or routing metrics.

## Automated harvester

Run after every Driving endpoint and route-cache entry is confirmed:

```powershell
& <skill>/scripts/capture-geometry.ps1 -ProjectRoot <roadbook-project>
```

The script uses only PowerShell/.NET and an installed Edge/Chrome:

```text
PowerShell TcpListener on 127.0.0.1:<free-port>
↓
serve assets/geometry-capture.html + in-memory bootstrap JSON
↓
launch isolated temporary Chromium profile (headless by default)
↓
load AMap JS API 2.0 and AMap.Driving
↓
request at most 2 routes concurrently, starts ≥850ms apart
↓
extract and normalize steps[].path
↓
POST one result to the loopback listener
↓
PowerShell verifies completeness
↓
atomic write data/route-geometry.json
```

No Node, npm, Playwright package, Vite, browser extension, file URL, or cloud build service is required. The page is served from loopback to avoid `file://` restrictions. Keys are held in memory and never printed.

If headless Chromium is incompatible with a local AMap setup, retry with `-BrowserMode HiddenWindow`; this still uses an isolated hidden browser process. Do not weaken geometry validation.

## Request scheduling and failure

Defaults:

```text
MAX_CONCURRENT_ROUTES = 2
MIN_ROUTE_START_INTERVAL_MS = 850
retryCount = 2 with incremental backoff
policy = LEAST_TIME
```

`-RouteLimit` exists only for a creator/self-test of the harvester. Never use it for a final build.

The browser posts failures and missing keys. If even one route is missing, the script reports `BUILD_BLOCKED_GEOMETRY_INCOMPLETE` and does not overwrite the output cache. It never creates an origin-to-destination fallback line.

## Normalization

For every path:

- coordinate order is longitude, latitude;
- values are finite and within world coordinate ranges;
- coordinates are rounded to a reasonable six-decimal precision;
- consecutive duplicates are removed;
- at least two points remain;
- `pointCount` exactly equals path length.

## Geometry identity

The cache identity is:

```text
v<geometryCacheVersion>
|<Driving policy>
|<canonical origin location>
|<canonical destination location>
|<ordered canonical waypoints or none>
```

Changing any endpoint, waypoint, order, policy, or geometry cache version invalidates the old item. POI IDs and normalized endpoint locations are also repeated in each item for audit.

## Release gate

The following must all be true:

```text
expectedDrivingRoutes == number of itinerary driving route keys
routesWithGeometry == expectedDrivingRoutes
items.count == expectedDrivingRoutes
missingRoutes == 0
missingRouteKeys == []
statistics.complete == true
every geometryIdentity matches route-cache
every source == AMap / JS API 2.0 / AMap.Driving / routes[0].steps[].path
```

Run:

```powershell
& <skill>/scripts/validate-data.ps1 -ProjectRoot <roadbook-project> -Stage Release
```

## Runtime priority

The Roadbook retains this recovery order:

1. static `data/route-geometry.json` or embedded equivalent;
2. valid fingerprint/identity-matched localStorage cache;
3. online `AMap.Driving`补齐.

Because Release requires a complete static cache, a healthy first open has `drivingRequestCount = 0` and every geometry source is `static`.

The template also preserves:

```js
window.RoadbookDev.getGeometryStatus()
window.RoadbookDev.exportRouteGeometry()
window.RoadbookDev.downloadRouteGeometry()
```

These diagnostics do not replace automated capture or the release gate.
