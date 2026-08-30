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

### `RESOLVED_CONFIRMATION_WARNING_ACTIVE`

An object records `confirmation.confirmedBy: user` but still carries a matching active `*_REQUIRES_APPROVAL` or `*_CONFIRMATION_REQUIRED` warning. Mark that warning `resolved` with audit metadata or remove it from active warnings. This blocks Release because the UI would otherwise ask for a decision already made.

## Routes and geometry

### `MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH`

An ordinary Day contains fallback/alternative Driving or `selfDriveAlternatives` that changes its route-key set, so primary and mutually exclusive roads would render together. Convert every exclusive path into a generic Branch, resolve `defaultBranchId`, and keep non-driving optional items outside Branches when connectivity is unchanged. This blocks Release.

### `ROUTE_CORRIDOR_CONFIRMATION_REQUIRED`

Markdown explicitly requires a named road, but AMap Driving steps do not prove the name and official AMap POI searches have not produced an unambiguous routing anchor. Add this item to the one grouped user-resolution gate; do not assert road equivalence or guess a waypoint. This blocks dependent route confirmation but is normally resolved before Release validation.

### `ROUTE_CORRIDOR_UNVERIFIED`

A required named corridor lacks `validationStatus: confirmed` plus valid steps, confirmed-waypoint, or user-confirmation evidence. Verify the existing steps, add an official AMap routing anchor and rebuild the affected route key/geometry, or obtain explicit user confirmation. This blocks Release.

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

### `SHARE_BUILD_PROJECTION_INVALID`

The Share single file is missing a field consumed by the shared runtime, has incomplete geometry, or still embeds audit-only payload such as candidates, sourceRefs, confirmations, manual resolutions, or Driving steps. Fix the runtime projection and rebuild; do not fork a separate Share app or remove required POIs/routes/geometry. This blocks Share Release.

### `BROWSER_QA_FAILED`

The page built but a required desktop/mobile/branch/route interaction failed. Report viewport, exact invariant, and observable state. Do not call the Roadbook finished.

## Degraded viewing versus release

The left Roadbook may remain readable when AMap is temporarily unavailable, and the UI may show a warning. That graceful degradation does not authorize release with guessed Markers, straight lines, estimated geometry, false route times, or unresolved POIs. “Readable content” and “finished Roadbook” are different statuses.
