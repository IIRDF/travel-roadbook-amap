# Transport, route, and display semantics

## Keep transport modes honest

Only `driving` may call AMap Driving.

- `walking`: itinerary semantics and POI connection; never substitute a Driving path.
- `flight`: blue dashed geodesic schematic between confirmed airport endpoints.
- `rail`: violet dotted/dashed schematic between confirmed station endpoints.
- `scenic`: hotel shuttle, park shuttle, sightseeing vehicle, or other operated service; never present a public-road Driving route as its real operating line.

Taxi or ride-hailing is still `driving` with a subtype such as `taxi` when the plan truly uses a road vehicle. Metro is `rail` with subtype `metro`.

## Stable Driving route key

After endpoints and waypoints are confirmed, build:

```text
driving|<origin AMap POI ID>|<destination AMap POI ID>|via:<ordered waypoint POI IDs>
```

Use `via:none` when there are no waypoints. IDs and waypoint order are part of identity; modes never share keys.

## AMap Driving request

The default policy is `LEAST_TIME`. Record it in top-level route-cache metadata, every query, and geometry identity. Change policy only when the source or user explicitly requests it.

Call the official AMap MCP Driving capability with confirmed AMap coordinates:

```text
origin      confirmed AMap location
destination confirmed AMap location
waypoints   ordered confirmed AMap locations, only when the plan requires them
```

Store distance, duration, steps, request metadata, and the exact sourceRefs. MCP may return no usable geometry; this is expected and is not permission to draw a straight line. Static geometry comes later from JS API 2.0.

## Schedule facts versus routing metrics

Use AMap results for:

- planned self-driving distance;
- pure driving duration;
- day/branch/default-trip route aggregates.

Keep source-plan time boxes—departure, meals, visits, rest, bookings—as itinerary facts. When pure-driving duration makes the schedule look infeasible, add a warning; do not silently shift activities.

Do not sum mutually exclusive branches. Whole-trip totals use the confirmed default/primary branch and expose alternatives separately.

## `executionConditional`

Every driving usage has an explicit boolean:

```json
{
  "routeCacheKey": "...",
  "dayNumber": 4,
  "branchId": null,
  "segmentId": "D4-drive-01",
  "executionConditional": false,
  "displayRole": "primary"
}
```

`executionConditional` answers: “Will this road segment execute only if an external condition becomes true?” It does not describe adaptive stopping, an optional photo point, or the mere existence of a branch label.

Route-cache `conditional` remains useful audit metadata, but it is not authoritative for the current UI.

## Route Usage Registry

At runtime, the template scans `day.transportSegments` and every `branch.transportSegments` to create a registry keyed by `routeCacheKey`. Each usage retains dayNumber, branchId, segmentId, executionConditional, and displayRole.

This registry answers visual certainty. It must not use `route.applicableDays` to decide what the selected Day shows.

## Day Display Context

The selected Day has exactly one shared display context:

```js
{
  day,
  branch,
  routeSummary,
  selfDriveEstimate,
  schedule,
  transportSegments,
  poiKeys,
  routeKeys
}
```

For a normal Day, fields come from the Day. For a branch Day, they come from the selected branch plus shared accommodation where appropriate. Roadbook rendering, metrics, Marker visibility, route visibility, status, and fit view all consume this same context.

Never add Day-number exceptions such as `if (day === 10)` or a route-series name exception. A route not directly referenced by the current Display Context is hidden, even if route-cache lists the day in `applicableDays`.

## Branch behavior

Branches are generic and may appear on any Day. The source or user resolves `defaultBranchId`; localStorage remembers later UI selection using a fingerprint-namespaced map.

Switching a branch must synchronously update:

- selector and current condition;
- routeSummary;
- self-driving distance and pure-driving duration;
- schedule and road list;
- displayed POIs and Marker states;
- visible Driving Polylines and certainty styling;
- route-status counts;
- fit view.

It must not reconstruct the AMap instance, recreate every Marker, or issue a Driving request when complete static geometry exists.
