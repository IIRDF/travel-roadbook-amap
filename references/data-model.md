# Generic Roadbook data model

Use JSON that is readable, deterministic, and auditable. The examples below are structural; they are not trip fixtures and contain no real POI IDs or geometry.

## Itinerary

```json
{
  "schemaVersion": 2,
  "source": {
    "path": "input/finished-plan.md",
    "fingerprintAlgorithm": "SHA-256",
    "fingerprint": "...",
    "lineCount": 0,
    "role": "single_source_of_truth"
  },
  "trip": {
    "id": "stable-trip-slug",
    "title": "Full travel-plan title",
    "shortTitle": "Short Roadbook title",
    "kicker": "TRAVEL · ROADBOOK",
    "description": "Data-driven page description",
    "browserTitle": "Short title Roadbook",
    "overviewTitle": "Journey overview heading",
    "mapTitle": "Map context title",
    "outputFileName": "Short title Roadbook.html",
    "dateRange": { "start": "YYYY-MM-DD", "end": "YYYY-MM-DD" },
    "dayCount": 0,
    "nightCount": 0,
    "routeOverview": [],
    "overallSelfDriveEstimate": {
      "primary": {
        "label": "计划",
        "distanceMeters": 0,
        "durationSeconds": 0,
        "distanceText": "...",
        "pureDrivingTimeText": "..."
      },
      "alternatives": []
    }
  },
  "transportModeDefinitions": {},
  "days": [],
  "statistics": {
    "parsedDays": 0,
    "unresolvedPoiReferences": 0,
    "blockedDrivingSegments": 0
  },
  "warnings": [],
  "manualResolutions": []
}
```

Do not require `trip.map.initialCenter`; the template derives a neutral initial view from confirmed POIs. If supplied, it must also derive from confirmed AMap coordinates.

## Day and transport segment

```json
{
  "id": "D4",
  "dayNumber": 4,
  "date": "YYYY-MM-DD",
  "weekday": "...",
  "title": "...",
  "sourceRefs": [],
  "routeSummary": "...",
  "poiKeys": [],
  "selfDriveEstimate": {},
  "transportSegments": [
    {
      "id": "D4-drive-01",
      "mode": "driving",
      "subtype": null,
      "fromPoiKey": "...",
      "toPoiKey": "...",
      "routeCacheKey": "driving|originPoiId|destinationPoiId|via:none",
      "certainty": "planned",
      "executionConditional": false,
      "displayRole": "primary",
      "condition": null,
      "routeConstraints": {
        "requiredCorridors": [],
        "waypointPoiKeys": [],
        "validationStatus": "not_required",
        "validationEvidence": []
      },
      "sourceRefs": []
    }
  ],
  "schedule": [],
  "accommodation": null,
  "focus": [],
  "warnings": []
}
```

Supported modes are `driving`, `walking`, `flight`, `rail`, and `scenic`. A subtype may express `taxi`, `metro`, `hotel_shuttle`, `park_shuttle`, or `sightseeing_vehicle`. Only `driving` has a `routeCacheKey`.

## Generic branches

Any Day may have two or more branches:

```json
{
  "dayNumber": 4,
  "defaultBranchId": "D4-A",
  "branches": [
    {
      "id": "D4-A",
      "shortLabel": "A",
      "label": "Clear-weather route",
      "condition": "...",
      "activationConditional": false,
      "displayRole": "primary",
      "routeSummary": "...",
      "selfDriveEstimate": {},
      "transportSegments": [],
      "schedule": [],
      "poiKeys": [],
      "sourceRefs": []
    }
  ]
}
```

`condition` explains when the Branch applies, and `activationConditional` states whether selecting the Branch depends on that condition. It does **not** make every segment inside the selected Branch conditional. Each segment keeps its own `executionConditional`.

Existing generated projects may still contain `branch.executionConditional`. Runtime compatibility reads:

```text
branch.activationConditional
?? branch.executionConditional
?? false
```

New data must write `activationConditional`, not the legacy field. If the source names no default and branches are equal, stop at the user-resolution gate before setting `defaultBranchId`.

Whenever an option changes the Day's Driving connectivity or route-key set, represent each mutually exclusive path as a Branch. Do not keep an `alternative`/`fallback` road beside the primary roads on an ordinary Day. A non-driving optional activity that leaves connectivity unchanged does not require a Branch.

Branch localStorage is a fingerprint-namespaced object mapping day numbers to branch IDs. The template never stores a key tied to one fixed day number.

## POI cache

```json
{
  "schemaVersion": 2,
  "source": {},
  "status": "resolved",
  "statistics": {},
  "items": {
    "stable-poi-key": {
      "stableKey": "stable-poi-key",
      "originalName": "Name from Markdown",
      "displayName": "Name from Markdown",
      "queryName": "Context-rich AMap query",
      "days": [4],
      "usages": ["visitor_center"],
      "sourceRefs": [],
      "status": "confirmed",
      "source": "official AMap MCP text search + detail",
      "selected": {
        "poiId": "...",
        "name": "AMap POI name",
        "address": "...",
        "city": "...",
        "location": "longitude,latitude",
        "type": "...",
        "alias": "..."
      },
      "candidates": [],
      "warnings": [],
      "confirmation": null,
      "resolution": null,
      "displayCategory": "sight",
      "routingFacilityCategory": "parking",
      "markerDisplay": true,
      "schematicEndpoint": false,
      "mapDisplay": true
    }
  }
}
```

`displayCategory` is the user's itinerary meaning and drives Marker style. `routingFacilityCategory` describes the actual vehicle endpoint and never overrides the Marker. A single sight routed to a parking facility therefore remains one `sight` Marker, not two overlapping Markers.

`markerDisplay` controls Marker creation. `schematicEndpoint` says the confirmed coordinate may anchor a Flight/Rail schematic even when `markerDisplay` is false. `mapDisplay` remains a backward-compatible fallback for old data; new data should prefer the two explicit fields. Narrative-only directions may set both to false. A user-approved proxy keeps `originalName`/`displayName`, records proxy ID/name/method/confirmation internally, and defaults `resolution.showProxyNotice` to false.

## Route cache

```json
{
  "schemaVersion": 2,
  "source": {},
  "drivingPolicy": "LEAST_TIME",
  "status": "routes_cached",
  "statistics": {},
  "scenarioAggregates": {},
  "items": {
    "driving|originPoiId|destinationPoiId|via:none": {
      "stableKey": "driving|originPoiId|destinationPoiId|via:none",
      "segmentId": "D4-drive-01",
      "relatedSegmentIds": ["D4-drive-01"],
      "applicableDays": [4],
      "mode": "driving",
      "status": "route_found",
      "conditional": false,
      "condition": null,
      "routeSeries": "d4-main",
      "seriesOrder": 1,
      "sourceRefs": [],
      "origin": { "poiKey": "...", "poiId": "...", "location": "longitude,latitude" },
      "destination": { "poiKey": "...", "poiId": "...", "location": "longitude,latitude" },
      "waypoints": [],
      "query": {
        "provider": "official AMap MCP",
        "tool": "driving capability name",
        "policy": "LEAST_TIME",
        "queriedAt": "ISO-8601"
      },
      "result": {
        "distanceMeters": 1,
        "durationSeconds": 1,
        "steps": []
      },
      "routeConstraints": {
        "requiredCorridors": [
          { "name": "Named scenic road", "aliases": [] }
        ],
        "waypointPoiKeys": [],
        "validationStatus": "confirmed",
        "validationEvidence": [
          {
            "type": "road_name_match",
            "value": "Named scenic road",
            "source": "AMap Driving steps"
          }
        ]
      },
      "warnings": []
    }
  }
}
```

Route-cache `conditional` is auditable cache metadata, not the front-end certainty source. The UI builds certainty from itinerary route usages in the current Display Context.

Use `routeConstraints` only when the Markdown explicitly requires a named road/corridor. Evidence types are `road_name_match`, `confirmed_waypoint`, or `user_confirmation`, each with a source. A routing anchor is an official AMap POI with real coordinates, `routingAnchor: true`, and normally `markerDisplay: false`; adding it to `waypoints` changes both the route key and geometry identity.

## Warning lifecycle

Warnings default to active when old data has no `status`. Once the matching user resolution is recorded, keep audit history but mark the warning resolved:

```json
{
  "code": "ROUTING_PROXY_REQUIRES_APPROVAL",
  "status": "resolved",
  "message": "...",
  "resolvedAt": "ISO-8601",
  "resolution": "User confirmed the routing proxy"
}
```

Share projection and UI retain only active, user-visible warnings. Audit data may retain both active and resolved warnings.

## Route geometry

```json
{
  "schemaVersion": 1,
  "geometryCacheVersion": 1,
  "routeCachePath": "data/route-cache.json",
  "drivingPolicy": "LEAST_TIME",
  "coordinateOrder": "longitude,latitude",
  "source": {
    "provider": "AMap",
    "api": "JS API 2.0",
    "service": "AMap.Driving",
    "extractedFrom": "routes[0].steps[].path",
    "noFallbackGeometry": true
  },
  "generatedAt": "ISO-8601",
  "statistics": {
    "expectedDrivingRoutes": 0,
    "routesWithGeometry": 0,
    "missingRoutes": 0,
    "totalPoints": 0,
    "complete": true
  },
  "missingRouteKeys": [],
  "items": {}
}
```

Each item repeats routeKey, segmentId, geometry identity, cache version, policy, endpoints, waypoints, capturedAt, source, pointCount, and normalized path. `scripts/validate-data.ps1 -Stage Release` enforces identity and full key-set equality.
