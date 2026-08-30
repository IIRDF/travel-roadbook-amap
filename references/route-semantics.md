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

Use `via:none` when there are no waypoints. IDs and waypoint order are part of identity; modes never share keys. Adding, removing, or reordering a routing anchor changes this key and invalidates only the affected route-cache and geometry item. Never let a waypoint route reuse `via:none`.

## AMap Driving request

The default policy is `LEAST_TIME`. Record it in top-level route-cache metadata, every query, and geometry identity. Change policy only when the source or user explicitly requests it.

Call the official AMap MCP Driving capability with confirmed AMap coordinates:

```text
origin      confirmed AMap location
destination confirmed AMap location
waypoints   ordered confirmed AMap locations, only when the plan requires them
```

Store distance, duration, steps, request metadata, and the exact sourceRefs. MCP may return no usable geometry; this is expected and is not permission to draw a straight line. Static geometry comes later from JS API 2.0.

## Required named corridors

Create `routeConstraints.requiredCorridors` only when the Markdown explicitly requires a road, for example “via,” “take,” “along,” “cross,” or “must use” a named road. A scenic description that happens to mention a road is not a constraint.

Validate at the lowest cost first:

1. Inspect AMap Driving `steps` for an exact required name or a reliable declared alias. On a match, record `validationStatus: confirmed` and `road_name_match` evidence sourced from AMap Driving steps.
2. If steps cannot prove it, use official AMap text search, detail, and when necessary around search to resolve a real junction, entrance, service node, or road attraction on the required corridor. Record it as a routing anchor with `routingAnchor: true`, `markerDisplay: false`, official coordinates, resolution evidence, and a stable POI key.
3. Re-request Driving as origin → ordered anchor waypoint(s) → destination. Update the `via:` route key, then invalidate and recapture only that route's geometry.
4. If names are ambiguous, no reliable anchor exists, or the provider result still cannot prove the corridor, add `ROUTE_CORRIDOR_CONFIRMATION_REQUIRED` to the single user-resolution gate. A user confirmation is auditable evidence but must not be fabricated.

Release fails closed with `ROUTE_CORRIDOR_UNVERIFIED` until every required corridor has confirmed evidence. Do not infer that two differently named roads are equivalent.

## Schedule facts versus routing metrics

Use AMap results for:

- planned self-driving distance;
- pure driving duration;
- day/branch/default-trip route aggregates.

Keep source-plan time boxes—departure, meals, visits, rest, bookings—as itinerary facts. When pure-driving duration makes the schedule look infeasible, add a warning; do not silently shift activities.

Do not sum mutually exclusive branches. Whole-trip totals use the confirmed default/primary branch and expose alternatives separately.

## Branch activation versus segment execution

A Branch uses `activationConditional` to say when that whole option should be selected. A segment uses `executionConditional` to say whether that particular road remains conditional after the Branch has already been selected. A Branch condition never automatically weakens all roads inside it.

For compatibility, read `branch.activationConditional ?? branch.executionConditional ?? false`; write only `activationConditional` in new data.

## Segment `executionConditional`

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

At runtime, the template scans `day.transportSegments` and every `branch.transportSegments` to create a registry keyed by `routeCacheKey`. Each usage retains:

```js
{
  routeKey,
  dayNumber,
  branchId,
  segmentId,
  segmentExecutionConditional,
  branchActivationConditional,
  displayRole,
  branchDisplayRole,
  isDefaultBranch
}
```

This registry answers visual certainty. It must not use `route.applicableDays` to decide what the selected Day shows.

In a Selected Day/Branch, certainty uses only `segmentExecutionConditional`. In Overview, a route may be weakened when all of its usages are segment-conditional, belong only to activation-conditional/non-default/fallback alternatives, or otherwise have no unconditional primary usage. A shared route used normally by any primary/default context remains normal in Overview.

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
  markerPoiKeys,
  routeKeys,
  schematicKeys
}
```

For a normal Day, fields come from the Day. For a branch Day, they come from the selected branch plus shared accommodation where appropriate. Roadbook rendering, metrics, Marker visibility, route visibility, status, and fit view all consume this same context.

Never add Day-number exceptions such as `if (day === 10)` or a route-series name exception. A route not directly referenced by the current Display Context is hidden, even if route-cache lists the day in `applicableDays`.

## When alternatives require Branches

If an optional/fallback/alternative changes Driving connectivity or the Day's route-key set, each mutually exclusive route must be its own Branch. This includes skipping a middle stop, taking a weather road, choosing A/B/C destinations, changing transport mode, or going directly to the endpoint. Optional activity with no new Driving edge may remain a conditional schedule item.

Release blocks an ordinary Day that contains fallback/alternative Driving or `selfDriveAlternatives` without Branch choices using `MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH`.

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

Flight/Rail schematic visibility follows the same Display Context. The schematic registry stores segmentId, dayNumber, branchId, and mode. A Selected Branch shows only its own Flight/Rail segments; Overview may show all. Schematics use confirmed coordinate endpoints but never call or impersonate Driving.
