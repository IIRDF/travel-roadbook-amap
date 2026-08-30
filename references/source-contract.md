# Markdown source contract

The input Markdown is the travel plan's single source of truth. Map providers enrich geography; they do not become itinerary authors.

## Accepted input

A suitable source is a finished or nearly finished multi-day plan with enough structure to identify:

- dates or ordered day numbers;
- a D1…Dn, Day 1…n, or equivalent per-day structure;
- each day's title and principal activities;
- travel relationships and transport modes;
- accommodation where the plan contains it;
- explicit options, fallbacks, weather/booking conditions, adaptive stops, cancellations, and not-planned items.

A city list, wish list, or duration note is not sufficient. Report `SOURCE_NOT_FINAL` rather than researching or inventing the missing plan.

## Complete source audit before generation

Read the whole Markdown before parsing or querying. Produce a compact audit containing:

```text
dayCount
dateRange
accommodations
drivingDays
branches
conditionalItems
adaptiveItems
optionalItems
cancelledOrNotPlanned
unresolvedLocations
```

Do not generate the project while reading piecemeal. The audit is the guard against losing late-document constraints, return flights, booking rules, and cross-day branches.

## Forbidden transformations

Do not:

- add a destination to improve the map;
- delete or merge days;
- reorder visits;
- change hotels or transport modes;
- convert a candidate POI into a confirmed itinerary fact;
- rewrite schedule times to match AMap pure-driving duration;
- turn a scenic shuttle or walking connection into Driving;
- silently resolve a branch default that the source leaves equal.

AMap may add only POI identity, address, AMap coordinates/ID/type, driving distance, driving duration, steps, and real geometry. When AMap exposes a conflict with the schedule, preserve the schedule and add a warning.

## Source fingerprint

Record the exact copied Markdown in every top-level cache:

```json
{
  "source": {
    "path": "input/finished-plan.md",
    "fingerprintAlgorithm": "SHA-256",
    "fingerprint": "<uppercase or lowercase hex, used consistently>",
    "lineCount": 123,
    "role": "single_source_of_truth"
  }
}
```

Compute the hash from the raw UTF-8 file bytes. Do not normalize or rewrite the Markdown before hashing.

## Source references

Every Day, branch, POI, driving segment, route entry, warning, proxy, and manual resolution keeps at least one reference:

```json
{
  "sourceRefs": [
    {
      "path": "input/finished-plan.md",
      "lines": "L100-L112",
      "text": "A short exact source excerpt",
      "fingerprint": "<same source fingerprint>"
    }
  ]
}
```

Keep excerpts short enough to audit. Line ranges refer to the fingerprinted copy, not a later edited file.

## Certainty vocabulary

Use explicit semantics instead of flattening everything into prose:

- `confirmed`: explicitly fixed or already confirmed by the user;
- `planned`: part of the intended plan without a special condition;
- `conditional`: executed only if a stated condition becomes true;
- `adaptive`: the route/activity is planned, but exact stop, duration, or timing adapts on site;
- `optional`: may be skipped without activating a fallback;
- `fallback`: substitutes for another unavailable option;
- `cancelled`: explicitly removed from the plan;
- `not_planned`: deliberately excluded;
- `unresolved`: cannot yet be represented without a user decision.

Do not confuse these examples:

```text
Road is definitely driven; exact roadside stop adapts on site
→ route executionConditional = false
→ stop certainty = adaptive

Drive only if the hotel shuttle does not work
→ driving executionConditional = true

Drive only if reservation succeeds and the road is open
→ driving executionConditional = true
```

## Derive a Branch from Driving connectivity

Do not model mutually exclusive roads as sibling segments on an ordinary Day. An optional, fallback, or alternative becomes a Branch whenever selecting it changes that Day's Driving route-key set or connectivity.

```text
Via A → B → C
versus skip B → A → C
→ Branch

Clear weather uses road X
versus rain uses road Y
→ Branch

Attraction A / attraction B / cancel both
→ Branch when the choice changes Driving segments
```

An optional nearby walk or adaptive stop remains an ordinary schedule item when it creates no Driving route and leaves the route-key set unchanged. The decision test is the road graph, not the presence of words such as “optional.” Preserve the source condition and do not invent a default Branch; resolve an unspecified default at the single user-resolution gate.

## Cache invalidation

On a rerun, compare the current SHA-256 and each entry's `sourceRefs`:

- reuse a confirmed POI only when original text, use, geographic context, and referenced source remain equivalent;
- invalidate routes whose endpoint, waypoint, mode, policy, or referenced text changed;
- invalidate geometry when its identity changes;
- preserve unaffected confirmations and routes instead of clearing the whole cache.

Never report a stale cache hit when its source reference no longer matches.
