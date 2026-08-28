[CmdletBinding()]
param(
  [switch]$KeepOutput
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$skillRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, ".."))
$templateRoot = [System.IO.Path]::Combine($skillRoot, "assets", "template")
$testRoot = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "travel-roadbook-amap-selftest-$([Guid]::NewGuid().ToString('N'))")
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Write-Json {
  param([string]$Path, $Value)
  $json = $Value | ConvertTo-Json -Depth 50
  [System.IO.File]::WriteAllText($Path, "$json`n", $utf8NoBom)
}

function Invoke-PowerShellScript {
  param([string]$ScriptPath, [string[]]$Arguments)
  $engine = (Get-Process -Id $PID).Path
  & $engine -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments
  if ($LASTEXITCODE -ne 0) { throw "Self-test child script failed ($LASTEXITCODE): $ScriptPath" }
}

function Invoke-PowerShellScriptExpectFailure {
  param(
    [string]$ScriptPath,
    [string[]]$Arguments,
    [string]$ExpectedToken
  )
  $engine = (Get-Process -Id $PID).Path
  $childOutput = @(& $engine -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments 2>&1)
  $childExitCode = $LASTEXITCODE
  $childText = $childOutput | Out-String
  if ($childExitCode -eq 0) { throw "Self-test expected a failure but validation passed: $ExpectedToken" }
  if ($childText -notmatch [regex]::Escape($ExpectedToken)) {
    throw "Self-test failure did not contain the expected token: $ExpectedToken"
  }
  Write-Output "EXPECTED_FAILURE_CONFIRMED: $ExpectedToken"
}

function New-Endpoint {
  param([string]$PoiKey, [string]$PoiId, [string]$Location)
  return [ordered]@{ poiKey = $PoiKey; poiId = $PoiId; location = $Location }
}

function New-Route {
  param(
    [string]$Key,
    [string]$SegmentId,
    $Origin,
    $Destination,
    [int]$Day,
    [int]$Distance,
    [int]$Duration,
    $SourceRef
  )
  return [ordered]@{
    stableKey = $Key
    segmentId = $SegmentId
    relatedSegmentIds = @($SegmentId)
    applicableDays = @($Day)
    mode = "driving"
    status = "route_found"
    conditional = $false
    condition = $null
    routeSeries = "d$Day-main"
    seriesOrder = 1
    sourceRefs = @($SourceRef)
    origin = $Origin
    destination = $Destination
    waypoints = @()
    query = [ordered]@{
      provider = "synthetic self-test"
      tool = "synthetic"
      policy = "LEAST_TIME"
      queriedAt = "2000-01-01T00:00:00Z"
    }
    result = [ordered]@{
      distanceMeters = $Distance
      durationSeconds = $Duration
      steps = @()
    }
    warnings = @()
  }
}

function New-GeometryItem {
  param(
    [string]$Key,
    [string]$SegmentId,
    $Origin,
    $Destination,
    [array]$Path
  )
  $originParts = ([string]$Origin.location).Split(',')
  $destinationParts = ([string]$Destination.location).Split(',')
  $originLocation = "{0},{1}" -f (
    [Math]::Round([double]::Parse($originParts[0], [Globalization.CultureInfo]::InvariantCulture), 6).ToString([Globalization.CultureInfo]::InvariantCulture)
  ), (
    [Math]::Round([double]::Parse($originParts[1], [Globalization.CultureInfo]::InvariantCulture), 6).ToString([Globalization.CultureInfo]::InvariantCulture)
  )
  $destinationLocation = "{0},{1}" -f (
    [Math]::Round([double]::Parse($destinationParts[0], [Globalization.CultureInfo]::InvariantCulture), 6).ToString([Globalization.CultureInfo]::InvariantCulture)
  ), (
    [Math]::Round([double]::Parse($destinationParts[1], [Globalization.CultureInfo]::InvariantCulture), 6).ToString([Globalization.CultureInfo]::InvariantCulture)
  )
  return [ordered]@{
    routeKey = $Key
    segmentId = $SegmentId
    geometryIdentity = "v1|LEAST_TIME|$originLocation|$destinationLocation|none"
    geometryCacheVersion = 1
    drivingPolicy = "LEAST_TIME"
    origin = [ordered]@{ poiId = $Origin.poiId; location = $Origin.location }
    destination = [ordered]@{ poiId = $Destination.poiId; location = $Destination.location }
    waypoints = @()
    capturedAt = "2000-01-01T00:00:00Z"
    source = [ordered]@{
      provider = "AMap"
      api = "JS API 2.0"
      service = "AMap.Driving"
      extractedFrom = "routes[0].steps[].path"
    }
    pointCount = $Path.Count
    path = $Path
  }
}

try {
  $null = [System.IO.Directory]::CreateDirectory($testRoot)
  $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($testRoot, "input"))
  $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::Combine($testRoot, "data"))
  foreach ($file in Get-ChildItem -LiteralPath $templateRoot -File -Force) {
    [System.IO.File]::Copy($file.FullName, [System.IO.Path]::Combine($testRoot, $file.Name), $true)
  }

  $markdown = @"
# Synthetic Roadbook Self-Test

### D1 | 2000-01-01 | Example Port to Example Ridge

- Drive from Example Port to Example Ridge.
- Stay at Example Ridge Lodge.

### D2 | 2000-01-02 | Branch Day

- Default A: drive to Example Garden.
- B: if the garden is closed, drive to Example Museum.
"@
  $sourcePath = [System.IO.Path]::Combine($testRoot, "input", "synthetic-trip.md")
  [System.IO.File]::WriteAllText($sourcePath, $markdown, $utf8NoBom)
  $fingerprint = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToUpperInvariant()
  $lineCount = [regex]::Split($markdown, "\r\n|\n|\r").Count
  $source = [ordered]@{
    path = "input/synthetic-trip.md"
    fingerprintAlgorithm = "SHA-256"
    fingerprint = $fingerprint
    lineCount = $lineCount
    role = "single_source_of_truth"
  }
  $sourceRefD1 = [ordered]@{ path = $source.path; lines = "L3-L6"; text = "Synthetic D1"; fingerprint = $fingerprint }
  $sourceRefD2 = [ordered]@{ path = $source.path; lines = "L8-L11"; text = "Synthetic D2 branches"; fingerprint = $fingerprint }

  $p1 = New-Endpoint "example-port" "SELFTEST-POI-1" "110.000000,30.000000"
  $p2 = New-Endpoint "example-ridge" "SELFTEST-POI-2" "110.500000,30.400000"
  $p3 = New-Endpoint "example-garden" "SELFTEST-POI-3" "111.000000,30.700000"
  $p4 = New-Endpoint "example-museum" "SELFTEST-POI-4" "110.800000,30.900000"
  $r1 = "driving|SELFTEST-POI-1|SELFTEST-POI-2|via:none"
  $r2 = "driving|SELFTEST-POI-2|SELFTEST-POI-3|via:none"
  $r3 = "driving|SELFTEST-POI-2|SELFTEST-POI-4|via:none"

  $segment1 = [ordered]@{ id = "D1-drive-01"; mode = "driving"; fromPoiKey = $p1.poiKey; toPoiKey = $p2.poiKey; routeCacheKey = $r1; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD1) }
  $segment2A = [ordered]@{ id = "D2A-drive-01"; mode = "driving"; fromPoiKey = $p2.poiKey; toPoiKey = $p3.poiKey; routeCacheKey = $r2; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD2) }
  $segment2B = [ordered]@{ id = "D2B-drive-01"; mode = "driving"; fromPoiKey = $p2.poiKey; toPoiKey = $p4.poiKey; routeCacheKey = $r3; certainty = "conditional"; executionConditional = $true; displayRole = "alternative"; condition = "Example Garden closed"; sourceRefs = @($sourceRefD2) }

  $itinerary = [ordered]@{
    schemaVersion = 2
    source = $source
    generatedAt = "2000-01-01T00:00:00Z"
    status = "synthetic_fixture"
    trip = [ordered]@{
      id = "synthetic-roadbook-self-test"
      title = "Synthetic Two-Day Roadbook Self-Test"
      shortTitle = "Synthetic"
      kicker = "SYNTHETIC · ROADBOOK"
      description = "Fictional data used only to test the reusable template."
      browserTitle = "Synthetic Roadbook"
      overviewTitle = "Synthetic journey overview"
      mapTitle = "Synthetic route"
      outputFileName = "Synthetic Roadbook.html"
      dateRange = [ordered]@{ start = "2000-01-01"; end = "2000-01-02" }
      dayCount = 2
      nightCount = 1
      routeOverview = @("Example Port", "Example Ridge", "Example Garden or Museum")
      overallSelfDriveEstimate = [ordered]@{ primary = [ordered]@{ label = "计划"; distanceMeters = 220000; durationSeconds = 10800; distanceText = "约220公里"; pureDrivingTimeText = "约3小时" } }
    }
    days = @(
      [ordered]@{
        id = "D1"; dayNumber = 1; date = "2000-01-01"; weekday = "Day One"; title = "Example Port to Example Ridge"; sourceRefs = @($sourceRefD1); routeSummary = "Example Port → Example Ridge"; poiKeys = @($p1.poiKey, $p2.poiKey); selfDriveEstimate = [ordered]@{ distanceMeters = 100000; durationSeconds = 5400; distanceText = "约100公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @($segment1); schedule = @([ordered]@{ time = "08:00"; activity = "Synthetic drive"; certainty = "planned"; poiKeys = @($p1.poiKey, $p2.poiKey); transportMode = "driving" }); accommodation = $null; focus = @("Template self-test"); warnings = @()
      },
      [ordered]@{
        id = "D2"; dayNumber = 2; date = "2000-01-02"; weekday = "Day Two"; title = "Generic branch day"; sourceRefs = @($sourceRefD2); routeSummary = "Select a fictional branch"; poiKeys = @($p2.poiKey, $p3.poiKey, $p4.poiKey); selfDriveEstimate = [ordered]@{ distanceMeters = 120000; durationSeconds = 5400; distanceText = "约120公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @(); schedule = @(); defaultBranchId = "D2-A"; branches = @(
          [ordered]@{ id = "D2-A"; shortLabel = "A"; label = "Example Garden"; condition = "Default synthetic branch"; executionConditional = $false; routeSummary = "Example Ridge → Example Garden"; selfDriveEstimate = [ordered]@{ distanceMeters = 120000; durationSeconds = 5400; distanceText = "约120公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @($segment2A); schedule = @([ordered]@{ time = "09:00"; activity = "Synthetic branch A"; certainty = "planned"; poiKeys = @($p2.poiKey, $p3.poiKey); transportMode = "driving" }); poiKeys = @($p2.poiKey, $p3.poiKey); sourceRefs = @($sourceRefD2) },
          [ordered]@{ id = "D2-B"; shortLabel = "B"; label = "Example Museum"; condition = "Example Garden closed"; executionConditional = $true; routeSummary = "Example Ridge → Example Museum"; selfDriveEstimate = [ordered]@{ distanceMeters = 90000; durationSeconds = 4200; distanceText = "约90公里"; pureDrivingTimeText = "约1小时10分" }; transportSegments = @($segment2B); schedule = @([ordered]@{ time = "09:00"; activity = "Synthetic branch B"; certainty = "fallback"; condition = "Example Garden closed"; poiKeys = @($p2.poiKey, $p4.poiKey); transportMode = "driving" }); poiKeys = @($p2.poiKey, $p4.poiKey); sourceRefs = @($sourceRefD2) }
        ); accommodation = $null; focus = @("Generic branch test"); warnings = @()
      }
    )
    statistics = [ordered]@{ parsedDays = 2; unresolvedPoiReferences = 0; blockedDrivingSegments = 0 }
    warnings = @()
    manualResolutions = @()
  }

  $poiItems = [ordered]@{}
  foreach ($definition in @(
      @($p1, "Example Port", "airport", $sourceRefD1),
      @($p2, "Example Ridge Lodge", "hotel", $sourceRefD1),
      @($p3, "Example Garden", "sight", $sourceRefD2),
      @($p4, "Example Museum", "sight", $sourceRefD2)
    )) {
    $endpoint = $definition[0]
    $poiItems[$endpoint.poiKey] = [ordered]@{
      stableKey = $endpoint.poiKey; originalName = $definition[1]; displayName = $definition[1]; queryName = $definition[1]; days = @(1, 2); usages = @($definition[2]); sourceRefs = @($definition[3]); status = "confirmed"; source = "synthetic self-test"; selected = [ordered]@{ poiId = $endpoint.poiId; name = $definition[1]; address = "Synthetic fixture only"; city = "Synthetic"; location = $endpoint.location; type = $definition[2]; alias = "" }; candidates = @(); warnings = @(); confirmation = $null; resolution = $null; mapDisplay = $true
    }
  }
  $poiCache = [ordered]@{ schemaVersion = 2; source = $source; status = "synthetic_fixture"; statistics = [ordered]@{ total = 4; confirmed = 4; needsConfirmation = 0 }; items = $poiItems }

  $routeItems = [ordered]@{}
  $routeItems[$r1] = New-Route $r1 "D1-drive-01" $p1 $p2 1 100000 5400 $sourceRefD1
  $routeItems[$r2] = New-Route $r2 "D2A-drive-01" $p2 $p3 2 120000 5400 $sourceRefD2
  $routeItems[$r3] = New-Route $r3 "D2B-drive-01" $p2 $p4 2 90000 4200 $sourceRefD2
  $routeCache = [ordered]@{ schemaVersion = 2; source = $source; drivingPolicy = "LEAST_TIME"; status = "synthetic_fixture"; statistics = [ordered]@{ successfulDrivingRoutes = 3; blockedDrivingSegments = 0 }; scenarioAggregates = [ordered]@{}; items = $routeItems; warnings = @() }

  $geometryItems = [ordered]@{}
  $geometryItems[$r1] = New-GeometryItem $r1 "D1-drive-01" $p1 $p2 @(@(110.0, 30.0), @(110.25, 30.2), @(110.5, 30.4))
  $geometryItems[$r2] = New-GeometryItem $r2 "D2A-drive-01" $p2 $p3 @(@(110.5, 30.4), @(110.75, 30.55), @(111.0, 30.7))
  $geometryItems[$r3] = New-GeometryItem $r3 "D2B-drive-01" $p2 $p4 @(@(110.5, 30.4), @(110.65, 30.65), @(110.8, 30.9))
  $routeGeometry = [ordered]@{ schemaVersion = 1; geometryCacheVersion = 1; routeCachePath = "data/route-cache.json"; drivingPolicy = "LEAST_TIME"; coordinateOrder = "longitude,latitude"; source = [ordered]@{ provider = "AMap"; api = "JS API 2.0"; service = "AMap.Driving"; extractedFrom = "routes[0].steps[].path"; noFallbackGeometry = $true }; generatedAt = "2000-01-01T00:00:00Z"; statistics = [ordered]@{ expectedDrivingRoutes = 3; routesWithGeometry = 3; missingRoutes = 0; totalPoints = 9; complete = $true }; missingRouteKeys = @(); items = $geometryItems }

  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "poi-cache.json")) $poiCache
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-cache.json")) $routeCache
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-geometry.json")) $routeGeometry
  $config = 'window.ROADBOOK_CONFIG = Object.freeze({ amap: Object.freeze({ jsApiKey: "self-test-js-key", securityJsCode: "self-test-security-code", version: "2.0" }) });'
  [System.IO.File]::WriteAllText([System.IO.Path]::Combine($testRoot, "config.js"), $config, $utf8NoBom)

  $segment2B["executionConditional"] = "unknown"
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "EXECUTION_SEMANTICS_MISSING"
  $segment2B["executionConditional"] = $true
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary

  $poiItems[$p4.poiKey]["status"] = "needs_confirmation"
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "poi-cache.json")) $poiCache
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "POI_UNRESOLVED"
  $poiItems[$p4.poiKey]["status"] = "confirmed"
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "poi-cache.json")) $poiCache

  $routeGeometry["statistics"]["complete"] = $false
  $routeGeometry["statistics"]["missingRoutes"] = 1
  $routeGeometry["missingRouteKeys"] = @($r3)
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-geometry.json")) $routeGeometry
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "GEOMETRY_INCOMPLETE"
  $routeGeometry["statistics"]["complete"] = $true
  $routeGeometry["statistics"]["missingRoutes"] = 0
  $routeGeometry["missingRouteKeys"] = @()
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-geometry.json")) $routeGeometry

  Invoke-PowerShellScript ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release")
  Invoke-PowerShellScript ([System.IO.Path]::Combine($testRoot, "build-single.ps1")) @()
  Invoke-PowerShellScript ([System.IO.Path]::Combine($PSScriptRoot, "validate-build.ps1")) @("-ProjectRoot", $testRoot)

  Write-Output "SELF_TEST_PASSED"
  Write-Output "Synthetic days: 2; branches: 2; driving routes: 3; geometry: 3/3"
  if ($KeepOutput) { Write-Output "Output kept at: $testRoot" }
}
finally {
  if (-not $KeepOutput -and [System.IO.Directory]::Exists($testRoot)) {
    $temporaryPrefix = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    $resolvedTestRoot = [System.IO.Path]::GetFullPath($testRoot)
    if ($resolvedTestRoot.StartsWith($temporaryPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
      Remove-Item -LiteralPath $resolvedTestRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}
