# Failure modes

Use stable codes, explain the concrete cause, identify the next required action, and never report success while a release condition is false.

## Phase 0

### `PRECHECK_FAILED`

One or more MCP/local prerequisites are missing. List all detected failures in one response, state that no Roadbook file changed, and stop. The user may later ask for configuration help.

### `SOURCE_NOT_FINAL`

The Markdown lacks a usable multi-day itinerary or is only a wish list/draft. Ask the user to finish or supply the plan; do not fill it in under this Skill.

## POI resolution

### `POI_UNRESOLVED`

AMap did not yield a reliable location. Preserve candidates/warnings and block dependent routes. Do not use another source or a guessed coordinate.

### `POI_CONFIRMATION_REQUIRED`

Multiple plausible entrances, parking facilities, same-name POIs, or routing proxies require the user's decision. Present all pending items together. Continue only after explicit confirmation.

### `DRIVING_ENDPOINT_UNRESOLVED`

A Driving segment lacks a confirmed AMap-reachable origin/destination/waypoint. Resolve the POI or obtain a user-approved proxy; do not plan the route meanwhile.

## Routes and geometry

### `AMAP_DRIVING_FAILED`

Official AMap Driving failed or returned no usable route metrics. Record the affected segment and service error, allow a bounded retry, then stop the dependent release path. Do not estimate distance/time.

### `GEOMETRY_INCOMPLETE`

One or more Driving keys have no valid `steps[].path` item, identity mismatch, or invalid point data. List missing keys/segment IDs and rerun the harvester after fixing the cause.

### `BUILD_BLOCKED_GEOMETRY_INCOMPLETE`

The harvester processed the request but did not reach complete key-set coverage. It intentionally did not overwrite the static cache. No fake or partial release is allowed.

## Build and QA

### `DATA_VALIDATION_FAILED` / `RELEASE_VALIDATION_FAILED`

Structured caches violate the source, semantic, endpoint, branch, policy, or geometry contract. Fix only the affected records and rerun validation.

### `BUILD_FAILED`

JSON, template inlining, output naming, escaping, or atomic write failed. Preserve the previous built file/backup, fix the input, and rebuild.

### `BROWSER_QA_FAILED`

The page built but a required desktop/mobile/branch/route interaction failed. Report viewport, exact invariant, and observable state. Do not call the Roadbook finished.

## Degraded viewing versus release

The left Roadbook may remain readable when AMap is temporarily unavailable, and the UI may show a warning. That graceful degradation does not authorize release with guessed Markers, straight lines, estimated geometry, false route times, or unresolved POIs. “Readable content” and “finished Roadbook” are different statuses.
