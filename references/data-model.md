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
      "executionConditional": false,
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

`condition` explains when the branch applies. `executionConditional` controls the visual certainty of routes inside the already selected branch and must not be inferred merely from a non-empty condition label. If the source names no default and branches are equal, stop at the user-resolution gate before setting `defaultBranchId`.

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
      "mapDisplay": true
    }
  }
}
```

`mapDisplay: false` is correct for narrative-only directions. A user-approved proxy keeps `originalName`/`displayName`, records proxy ID/name/method/confirmation internally, and defaults `resolution.showProxyNotice` to false.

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
      "warnings": []
    }
  }
}
```

Route-cache `conditional` is auditable cache metadata, not the front-end certainty source. The UI builds certainty from itinerary route usages in the current Display Context.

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
