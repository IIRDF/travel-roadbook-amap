# AMap POI resolution workflow

Use only the connected official AMap MCP capabilities. Tool names may change; capability and result provenance matter more than a literal server identifier.

## Build a resolution inventory first

From the fully parsed Markdown, enumerate every location that must become a Marker, a Driving endpoint/waypoint, or a Flight/Rail schematic endpoint. Assign a stable key derived from role, original name, day/context, and—when needed—facility type. Do not use an array index as identity.

Keep narrative-only phrases out of the resolution queue, for example:

```text
toward the old town
free time in the city
stop at a legal roadside area
rest at a service area if needed
```

Unless the source identifies a concrete facility, preserve the prose and set `markerDisplay: false` and `schematicEndpoint: false` rather than inventing a Marker. `mapDisplay` remains only a backward-compatible fallback for old projects.

Flight/Rail endpoints are not narrative-only when the map must draw a schematic. Resolve their real AMap terminal/station coordinates even when the design hides their Marker:

```json
{
  "displayCategory": "airport",
  "markerDisplay": false,
  "schematicEndpoint": true,
  "selected": { "poiId": "...", "location": "longitude,latitude" }
}
```

These coordinates anchor a geodesic/dashed schematic; they are not evidence of a real flight or rail geometry and must never trigger Driving.

## Query sequence

For each uncached location:

1. **Text search** with the original role and itinerary context.
2. **Detail** for every plausible candidate needed to compare POI ID, full address, city/district, location, type, and alias.
3. **Around search** only when text/detail cannot distinguish the actual entrance, visitor center, parking area, hotel, wharf, or transfer point.

Use context-rich queries. “Scenic area visitor center” is not equivalent to the scenic area's central POI. Driving endpoints should be the confirmed place a vehicle can actually reach.

Useful context includes:

- day and travel direction;
- preceding and following confirmed locations;
- whether the source means the attraction, entrance, visitor center, parking, hotel, station, airport terminal, wharf, or transfer center;
- transport mode and whether the point is a Driving endpoint;
- city, district, nearby landmark, and source wording.

## Evidence threshold

Mark `confirmed` only when evidence is sufficient. Preserve:

- the exact query;
- all material candidate IDs and addresses;
- why the selected result matches the itinerary;
- official AMap source and query timestamp;
- sourceRefs and confirmation, when human confirmation was needed.

No longitude or latitude may come from memory, another map provider, a web search result, manual interpolation, a city's center, or an inferred position. If AMap cannot resolve it, use `unresolved` and stop the dependent route.

## Batch the user-resolution gate

Finish candidate collection before interrupting the user. Present one grouped decision list:

```text
1. Source wording and usage
   Candidate A — AMap name, address, type, reason
   Candidate B — AMap name, address, type, reason

2. ...
```

Group same-name sites, entrances, parking choices, unlisted hotels, proxy candidates, and branch defaults. Do not query one item, ask once, then repeat.

Until the user replies:

- keep `status: needs_confirmation` or `unresolved`;
- preserve candidates;
- do not create a dependent Driving route;
- do not call a candidate `selected`/`confirmed`.

After the user confirms a candidate, proxy, Branch default, or road corridor, mark the matching `*_REQUIRES_APPROVAL` / `*_CONFIRMATION_REQUIRED` warning as `resolved` with resolution metadata, or remove it from the active warning collection. Old warnings without `status` are treated as active. Do not leave a confirmed object with a stale active approval warning.

## Routing proxy

Use a proxy only when the exact itinerary place has no reliable AMap POI and the user explicitly approves a nearby candidate for routing.

Store both identities:

```json
{
  "originalName": "Source-plan hotel name",
  "displayName": "Source-plan hotel name",
  "selected": {
    "poiId": "approved proxy POI ID",
    "name": "AMap proxy POI name",
    "location": "longitude,latitude"
  },
  "confirmation": {
    "confirmedBy": "user",
    "confirmedAt": "ISO-8601",
    "evidence": "User approved this routing proxy"
  },
  "resolution": {
    "method": "user_approved_nearby_routing_proxy",
    "proxyPoiId": "...",
    "proxyName": "...",
    "preserveInItineraryText": true,
    "doNotReplaceItineraryFact": true,
    "showProxyNotice": false
  }
}
```

The Roadbook title and accommodation name remain the source-plan name. A visible `≈` badge or proxy note is opt-in through `showProxyNotice: true`, not the default.

## Display versus routing classification

Choose Marker category in this order:

```text
explicit displayCategory
↓
explicit itinerary usage
↓
AMap POI type
↓
conservative fallback
```

- `hotel`: actual accommodation.
- `airport`: actual airport/flight endpoint; not an airport rental counter or parking structure.
- `station`: actual railway or metro station; not a tourist bus center.
- `service`: visitor service, information, or transfer center.
- `parking`: explicit parking facility/area.
- `sight`: attraction, scenic area, viewpoint, museum, or visitor area.
- `stop`: entrance, rental return, road node, ordinary route point, or other precise stop.

Do not classify only because a broad keyword occurs in the name.

`displayCategory` answers what the place means in the user's itinerary and is authoritative for the single visible Marker. `routingFacilityCategory` answers what facility AMap actually routes the vehicle to, including `parking`, `service`, `entrance`, `road_anchor`, `airport`, or `station`.

A sight that uses a visitor-center parking POI remains:

```json
{
  "displayCategory": "sight",
  "routingFacilityCategory": "parking"
}
```

Do not create overlapping sight + parking Markers. A place that is itself a parking facility uses `parking` for both fields. A routing anchor normally uses `markerDisplay: false`, `routingAnchor: true`, and verified AMap coordinates.

## Cache reuse

Reuse a confirmed POI only when original wording, usage, geographic context, and source reference remain equivalent. A changed hotel name, entrance role, travel direction, or Driving use invalidates the affected entry even when the stable key happens to be similar.
