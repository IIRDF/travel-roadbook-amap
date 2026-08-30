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

function Find-ChromiumBrowser {
  # Chrome reliably supports --dump-dom on current Windows builds; Edge remains the fallback.
  foreach ($command in @("chrome.exe", "chrome", "msedge.exe", "msedge")) {
    $found = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and [System.IO.File]::Exists($found.Source)) { return $found.Source }
  }
  $programFiles = [Environment]::GetFolderPath("ProgramFiles")
  $programFilesX86 = [Environment]::GetFolderPath("ProgramFilesX86")
  $localAppData = [Environment]::GetFolderPath("LocalApplicationData")
  return @(
    [System.IO.Path]::Combine($programFiles, "Google", "Chrome", "Application", "chrome.exe"),
    [System.IO.Path]::Combine($programFilesX86, "Google", "Chrome", "Application", "chrome.exe"),
    [System.IO.Path]::Combine($localAppData, "Google", "Chrome", "Application", "chrome.exe"),
    [System.IO.Path]::Combine($programFiles, "Microsoft", "Edge", "Application", "msedge.exe"),
    [System.IO.Path]::Combine($programFilesX86, "Microsoft", "Edge", "Application", "msedge.exe"),
    [System.IO.Path]::Combine($localAppData, "Microsoft", "Edge", "Application", "msedge.exe")
  ) | Where-Object { [System.IO.File]::Exists($_) } | Select-Object -First 1
}

function Invoke-RuntimeBrowserTest {
  param([string]$HtmlPath)
  $browser = Find-ChromiumBrowser
  if (-not $browser) { throw "CHROMIUM_UNAVAILABLE：synthetic runtime self-test 需要 Edge 或 Chrome。" }
  $dumpPath = [System.IO.Path]::Combine($testRoot, "runtime-dump.html")
  $errorPath = [System.IO.Path]::Combine($testRoot, "runtime-browser.log")
  $profilePath = [System.IO.Path]::Combine($testRoot, "runtime-browser-profile")
  $null = [System.IO.Directory]::CreateDirectory($profilePath)
  $uri = [System.Uri]::new([System.IO.Path]::GetFullPath($HtmlPath)).AbsoluteUri
  $arguments = @(
    "--headless=new",
    "--no-sandbox",
    "--disable-gpu",
    "--disable-software-rasterizer",
    "--disable-extensions",
    "--no-first-run",
    "--no-default-browser-check",
    "--user-data-dir=$profilePath",
    "--virtual-time-budget=5000",
    "--dump-dom",
    $uri
  )
  $process = Start-Process -FilePath $browser -ArgumentList $arguments -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput $dumpPath -RedirectStandardError $errorPath
  if (-not [System.IO.File]::Exists($dumpPath) -or ([System.IO.FileInfo]::new($dumpPath)).Length -eq 0) {
    throw "BROWSER_QA_FAILED：synthetic runtime browser exited $($process.ExitCode)。"
  }
  $dump = [System.IO.File]::ReadAllText($dumpPath, [System.Text.Encoding]::UTF8)
  $match = [regex]::Match($dump, 'data-runtime-result="([^"]+)"')
  if (-not $match.Success) { throw "BROWSER_QA_FAILED：runtime harness 没有返回结果。" }
  $decoded = [System.Uri]::UnescapeDataString($match.Groups[1].Value)
  return $decoded | ConvertFrom-Json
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
      steps = @([ordered]@{ instruction = "Synthetic audit-only driving step"; road = "Example Road" })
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

### D3 | 2000-01-03 | Schematic Branch Day

- Default Air: fly between two fictional airports.
- Rail: take a train between two fictional stations.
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
  $sourceRefD3 = [ordered]@{ path = $source.path; lines = "L13-L16"; text = "Synthetic D3 schematic branches"; fingerprint = $fingerprint }

  $p1 = New-Endpoint "example-port" "SELFTEST-POI-1" "110.000000,30.000000"
  $p2 = New-Endpoint "example-ridge" "SELFTEST-POI-2" "110.500000,30.400000"
  $p3 = New-Endpoint "example-garden" "SELFTEST-POI-3" "111.000000,30.700000"
  $p4 = New-Endpoint "example-museum" "SELFTEST-POI-4" "110.800000,30.900000"
  $p5 = New-Endpoint "example-airport-west" "SELFTEST-POI-5" "109.900000,30.100000"
  $p6 = New-Endpoint "example-airport-east" "SELFTEST-POI-6" "112.100000,31.200000"
  $p7 = New-Endpoint "example-station-north" "SELFTEST-POI-7" "110.200000,31.100000"
  $p8 = New-Endpoint "example-station-south" "SELFTEST-POI-8" "111.700000,29.800000"
  $r1 = "driving|SELFTEST-POI-1|SELFTEST-POI-2|via:none"
  $r2 = "driving|SELFTEST-POI-2|SELFTEST-POI-3|via:none"
  $r3 = "driving|SELFTEST-POI-2|SELFTEST-POI-4|via:none"

  $segment1 = [ordered]@{ id = "D1-drive-01"; mode = "driving"; fromPoiKey = $p1.poiKey; toPoiKey = $p2.poiKey; routeCacheKey = $r1; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD1) }
  $segment2A = [ordered]@{ id = "D2A-drive-01"; mode = "driving"; fromPoiKey = $p2.poiKey; toPoiKey = $p3.poiKey; routeCacheKey = $r2; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD2) }
  $segment2BNormal = [ordered]@{ id = "D2B-drive-00"; mode = "driving"; fromPoiKey = $p1.poiKey; toPoiKey = $p2.poiKey; routeCacheKey = $r1; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD2) }
  $segment2B = [ordered]@{ id = "D2B-drive-01"; mode = "driving"; fromPoiKey = $p2.poiKey; toPoiKey = $p4.poiKey; routeCacheKey = $r3; certainty = "conditional"; executionConditional = $true; displayRole = "alternative"; condition = "Example Garden closed"; sourceRefs = @($sourceRefD2) }
  $flightSegment = [ordered]@{ id = "D3A-flight-01"; mode = "flight"; fromPoiKey = $p5.poiKey; toPoiKey = $p6.poiKey; certainty = "planned"; executionConditional = $false; displayRole = "primary" }
  $railSegment = [ordered]@{ id = "D3B-rail-01"; mode = "rail"; fromPoiKey = $p7.poiKey; toPoiKey = $p8.poiKey; certainty = "planned"; executionConditional = $false; displayRole = "alternative" }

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
      dateRange = [ordered]@{ start = "2000-01-01"; end = "2000-01-03" }
      dayCount = 3
      nightCount = 2
      routeOverview = @("Example Port", "Example Ridge", "Example Garden or Museum", "Air or Rail")
      overallSelfDriveEstimate = [ordered]@{ primary = [ordered]@{ label = "计划"; distanceMeters = 220000; durationSeconds = 10800; distanceText = "约220公里"; pureDrivingTimeText = "约3小时" } }
    }
    days = @(
      [ordered]@{
        id = "D1"; dayNumber = 1; date = "2000-01-01"; weekday = "Day One"; title = "Example Port to Example Ridge"; sourceRefs = @($sourceRefD1); routeSummary = "Example Port → Example Ridge"; poiKeys = @($p1.poiKey, $p2.poiKey); selfDriveEstimate = [ordered]@{ distanceMeters = 100000; durationSeconds = 5400; distanceText = "约100公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @($segment1); schedule = @([ordered]@{ time = "08:00"; activity = "Synthetic drive"; certainty = "planned"; poiKeys = @($p1.poiKey, $p2.poiKey); transportMode = "driving" }); accommodation = $null; focus = @("Template self-test"); warnings = @()
      },
      [ordered]@{
        id = "D2"; dayNumber = 2; date = "2000-01-02"; weekday = "Day Two"; title = "Generic branch day"; sourceRefs = @($sourceRefD2); routeSummary = "Select a fictional branch"; poiKeys = @($p2.poiKey, $p3.poiKey, $p4.poiKey); selfDriveEstimate = [ordered]@{ distanceMeters = 120000; durationSeconds = 5400; distanceText = "约120公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @(); schedule = @(); defaultBranchId = "D2-A"; branches = @(
          [ordered]@{ id = "D2-A"; shortLabel = "A"; label = "Example Garden"; condition = "Default synthetic branch"; activationConditional = $false; displayRole = "primary"; routeSummary = "Example Ridge → Example Garden"; selfDriveEstimate = [ordered]@{ distanceMeters = 120000; durationSeconds = 5400; distanceText = "约120公里"; pureDrivingTimeText = "约1小时30分" }; transportSegments = @($segment2A); schedule = @([ordered]@{ time = "09:00"; activity = "Synthetic branch A"; certainty = "planned"; poiKeys = @($p2.poiKey, $p3.poiKey); transportMode = "driving" }); poiKeys = @($p2.poiKey, $p3.poiKey); sourceRefs = @($sourceRefD2) },
          [ordered]@{ id = "D2-B"; shortLabel = "B"; label = "Example Museum"; condition = "Example Garden closed"; activationConditional = $true; displayRole = "fallback"; routeSummary = "Example Port → Example Ridge → Example Museum"; selfDriveEstimate = [ordered]@{ distanceMeters = 190000; durationSeconds = 9600; distanceText = "约190公里"; pureDrivingTimeText = "约2小时40分" }; transportSegments = @($segment2BNormal, $segment2B); schedule = @([ordered]@{ time = "09:00"; activity = "Synthetic branch B"; certainty = "fallback"; condition = "Example Garden closed"; poiKeys = @($p1.poiKey, $p2.poiKey, $p4.poiKey); transportMode = "driving" }); poiKeys = @($p1.poiKey, $p2.poiKey, $p4.poiKey); sourceRefs = @($sourceRefD2) }
        ); accommodation = $null; focus = @("Generic branch test"); warnings = @()
      },
      [ordered]@{
        id = "D3"; dayNumber = 3; date = "2000-01-03"; weekday = "Day Three"; title = "Schematic branch day"; sourceRefs = @($sourceRefD3); routeSummary = "Select air or rail"; poiKeys = @($p5.poiKey, $p6.poiKey, $p7.poiKey, $p8.poiKey); selfDriveEstimate = $null; transportSegments = @(); schedule = @(); defaultBranchId = "D3-AIR"; branches = @(
          [ordered]@{ id = "D3-AIR"; shortLabel = "Air"; label = "Synthetic flight"; condition = "Default"; activationConditional = $false; displayRole = "primary"; routeSummary = "Airport West → Airport East"; selfDriveEstimate = $null; transportSegments = @($flightSegment); schedule = @([ordered]@{ time = "10:00"; activity = "Synthetic flight"; certainty = "planned"; poiKeys = @($p5.poiKey, $p6.poiKey); transportMode = "flight" }); poiKeys = @($p5.poiKey, $p6.poiKey); sourceRefs = @($sourceRefD3) },
          [ordered]@{ id = "D3-RAIL"; shortLabel = "Rail"; label = "Synthetic rail"; condition = "Rail alternative"; activationConditional = $true; displayRole = "alternative"; routeSummary = "Station North → Station South"; selfDriveEstimate = $null; transportSegments = @($railSegment); schedule = @([ordered]@{ time = "10:00"; activity = "Synthetic rail"; certainty = "fallback"; poiKeys = @($p7.poiKey, $p8.poiKey); transportMode = "rail" }); poiKeys = @($p7.poiKey, $p8.poiKey); sourceRefs = @($sourceRefD3) }
        ); accommodation = $null; focus = @("Branch-aware schematic test"); warnings = @()
      }
    )
    statistics = [ordered]@{ parsedDays = 3; unresolvedPoiReferences = 0; blockedDrivingSegments = 0 }
    warnings = @()
    manualResolutions = @()
  }

  $poiItems = [ordered]@{}
  foreach ($definition in @(
      @($p1, "Example Port", "airport_complex", $sourceRefD1, @(1, 2), "airport", "airport", $true, $false, "飞机场"),
      @($p2, "Example Ridge Lodge", "hotel", $sourceRefD1, @(1, 2), "hotel", "hotel", $true, $false, "宾馆酒店"),
      @($p3, "Example Garden", "attraction", $sourceRefD2, @(2), "sight", "sight", $true, $false, "旅游景点"),
      @($p4, "Example Museum", "attraction", $sourceRefD2, @(2), "sight", "parking", $true, $false, "停车场"),
      @($p5, "Example Airport West", "flight_origin", $sourceRefD3, @(3), "airport", "airport", $false, $true, "飞机场"),
      @($p6, "Example Airport East", "flight_destination", $sourceRefD3, @(3), "airport", "airport", $false, $true, "飞机场"),
      @($p7, "Example Station North", "rail_origin", $sourceRefD3, @(3), "station", "station", $false, $true, "火车站"),
      @($p8, "Example Station South", "rail_destination", $sourceRefD3, @(3), "station", "station", $false, $true, "火车站")
    )) {
    $endpoint = $definition[0]
    $poiItems[$endpoint.poiKey] = [ordered]@{
      stableKey = $endpoint.poiKey; originalName = $definition[1]; displayName = $definition[1]; queryName = $definition[1]; days = @($definition[4]); usages = @($definition[2]); sourceRefs = @($definition[3]); status = "confirmed"; source = "synthetic self-test"; selected = [ordered]@{ poiId = $endpoint.poiId; name = "$($definition[1]) Routing Facility"; address = "Synthetic fixture only"; city = "Synthetic"; location = $endpoint.location; type = $definition[9]; alias = "" }; candidates = @([ordered]@{ poiId = "$($endpoint.poiId)-CANDIDATE"; name = "Audit-only candidate" }); warnings = @(); confirmation = $null; resolution = $null; displayCategory = $definition[5]; routingFacilityCategory = $definition[6]; markerDisplay = $definition[7]; schematicEndpoint = $definition[8]; mapDisplay = $definition[7]
    }
  }
  $poiItems[$p4.poiKey]["resolution"] = [ordered]@{ method = "user_approved_nearby_routing_proxy"; showProxyNotice = $false; proxyName = "Audit-only proxy metadata" }
  $poiCache = [ordered]@{ schemaVersion = 2; source = $source; status = "synthetic_fixture"; statistics = [ordered]@{ total = 8; confirmed = 8; needsConfirmation = 0 }; items = $poiItems }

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
  $config = @'
window.ROADBOOK_CONFIG = Object.freeze({ amap: Object.freeze({ jsApiKey: "self-test-js-key", securityJsCode: "self-test-security-code", version: "2.0" }) });
(() => {
  class Overlay {
    constructor(options = {}) { this.options = { ...options }; this.visible = true; this.path = options.path || []; }
    setMap(map) { this.map = map; }
    show() { this.visible = true; }
    hide() { this.visible = false; }
    setOptions(options) { Object.assign(this.options, options); }
    setPath(path) { this.path = path; }
    on() {}
    setzIndex(value) { this.options.zIndex = value; }
  }
  class MapMock {
    constructor(id, options = {}) { this.zoom = options.zoom || 5; this.center = options.center || [110, 30]; }
    on() {}
    addControl() {}
    removeControl() {}
    resize() {}
    setMapStyle() {}
    setFitView() {}
    getZoom() { return this.zoom; }
    getCenter() { return { getLng: () => this.center[0], getLat: () => this.center[1] }; }
    setZoomAndCenter(zoom, center) { this.zoom = zoom; this.center = center; }
    setZoom(zoom) { this.zoom = zoom; }
    panTo(center) { this.center = center; }
  }
  class InfoWindowMock { on() {}; setContent() {}; open() {}; close() {} }
  window.AMap = {
    Map: MapMock,
    Marker: Overlay,
    Polyline: Overlay,
    InfoWindow: InfoWindowMock,
    Pixel: class { constructor(x, y) { this.x = x; this.y = y; } },
    Scale: class {},
    ToolBar: class {},
  };
})();
'@
  [System.IO.File]::WriteAllText([System.IO.Path]::Combine($testRoot, "config.js"), $config, $utf8NoBom)

  # Test A: an ordinary Day may not carry a mutually exclusive fallback road.
  $rSkip = "driving|$($p1.poiId)|$($p3.poiId)|via:none"
  $middleSegment = [ordered]@{ id = "D1-drive-02"; mode = "driving"; fromPoiKey = $p2.poiKey; toPoiKey = $p3.poiKey; routeCacheKey = $r2; certainty = "planned"; executionConditional = $false; displayRole = "primary"; sourceRefs = @($sourceRefD1) }
  $fallbackSegment = [ordered]@{ id = "D1-drive-fallback"; mode = "driving"; fromPoiKey = $p1.poiKey; toPoiKey = $p3.poiKey; routeCacheKey = $rSkip; certainty = "fallback"; executionConditional = $true; displayRole = "fallback"; sourceRefs = @($sourceRefD1) }
  $routeItems[$rSkip] = New-Route $rSkip "D1-drive-fallback" $p1 $p3 1 130000 6000 $sourceRefD1
  $geometryItems[$rSkip] = New-GeometryItem $rSkip "D1-drive-fallback" $p1 $p3 @(@(110.0, 30.0), @(110.5, 30.35), @(111.0, 30.7))
  $routeGeometry.statistics.expectedDrivingRoutes = 4
  $routeGeometry.statistics.routesWithGeometry = 4
  $routeGeometry.statistics.totalPoints = 12
  $itinerary.days[0].transportSegments = @($segment1, $middleSegment, $fallbackSegment)
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-cache.json")) $routeCache
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-geometry.json")) $routeGeometry
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH"

  $itinerary.days[0].transportSegments = @()
  $itinerary.days[0]["defaultBranchId"] = "D1-VIA"
  $itinerary.days[0]["branches"] = @(
    [ordered]@{ id = "D1-VIA"; shortLabel = "Via"; label = "Via middle stop"; condition = "Default synthetic route"; activationConditional = $false; displayRole = "primary"; routeSummary = "Example Port → Example Ridge → Example Garden"; selfDriveEstimate = [ordered]@{ distanceMeters = 220000; durationSeconds = 10800; distanceText = "约220公里"; pureDrivingTimeText = "约3小时" }; transportSegments = @($segment1, $middleSegment); schedule = @(); poiKeys = @($p1.poiKey, $p2.poiKey, $p3.poiKey); sourceRefs = @($sourceRefD1) },
    [ordered]@{ id = "D1-DIRECT"; shortLabel = "Direct"; label = "Skip middle stop"; condition = "Synthetic fallback"; activationConditional = $true; displayRole = "fallback"; routeSummary = "Example Port → Example Garden"; selfDriveEstimate = [ordered]@{ distanceMeters = 130000; durationSeconds = 6000; distanceText = "约130公里"; pureDrivingTimeText = "约1小时40分" }; transportSegments = @($fallbackSegment); schedule = @(); poiKeys = @($p1.poiKey, $p3.poiKey); sourceRefs = @($sourceRefD1) }
  )
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Invoke-PowerShellScript ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release")

  $itinerary.days[0].transportSegments = @($segment1)
  $itinerary.days[0].Remove("defaultBranchId")
  $itinerary.days[0].Remove("branches")
  $routeItems.Remove($rSkip)
  $geometryItems.Remove($rSkip)
  $routeGeometry.statistics.expectedDrivingRoutes = 3
  $routeGeometry.statistics.routesWithGeometry = 3
  $routeGeometry.statistics.totalPoints = 9
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-cache.json")) $routeCache
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-geometry.json")) $routeGeometry

  $itinerary.days[0]["selfDriveAlternatives"] = @([ordered]@{ label = "Synthetic aggregate without Branch" })
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH"
  $itinerary.days[0].Remove("selfDriveAlternatives")
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary

  # Test C: a required named corridor fails closed until auditable evidence exists.
  $originalSegmentSourceRefs = $segment1.sourceRefs
  $segment1.sourceRefs = @([ordered]@{ path = $source.path; lines = "L3-L6"; text = "Example Port → Example Scenic Road → Example Ridge"; fingerprint = $fingerprint })
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "ROUTE_CORRIDOR_UNVERIFIED"
  $segment1.sourceRefs = $originalSegmentSourceRefs
  $segment1["routeConstraints"] = [ordered]@{
    requiredCorridors = @([ordered]@{ name = "Example Scenic Road"; aliases = @() })
    waypointPoiKeys = @()
    validationStatus = "unverified"
    validationEvidence = @()
  }
  $routeItems[$r1]["routeConstraints"] = [ordered]@{
    requiredCorridors = @([ordered]@{ name = "Example Scenic Road"; aliases = @() })
    waypointPoiKeys = @()
    validationStatus = "unverified"
    validationEvidence = @()
  }
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "itinerary.json")) $itinerary
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-cache.json")) $routeCache
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "ROUTE_CORRIDOR_UNVERIFIED"
  $routeItems[$r1]["routeConstraints"]["validationStatus"] = "confirmed"
  $routeItems[$r1]["routeConstraints"]["validationEvidence"] = @([ordered]@{ type = "road_name_match"; value = "Example Scenic Road"; source = "synthetic self-test evidence" })
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "route-cache.json")) $routeCache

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

  # Test F: confirmation and an active approval warning are contradictory.
  $poiItems[$p4.poiKey]["confirmation"] = [ordered]@{ confirmedBy = "user"; confirmedAt = "2000-01-01T00:00:00Z" }
  $poiItems[$p4.poiKey]["warnings"] = @([ordered]@{ code = "ROUTING_PROXY_REQUIRES_APPROVAL"; status = "active"; message = "Synthetic stale approval warning" })
  Write-Json ([System.IO.Path]::Combine($testRoot, "data", "poi-cache.json")) $poiCache
  Invoke-PowerShellScriptExpectFailure ([System.IO.Path]::Combine($PSScriptRoot, "validate-data.ps1")) @("-ProjectRoot", $testRoot, "-Stage", "Release") "RESOLVED_CONFIRMATION_WARNING_ACTIVE"
  $poiItems[$p4.poiKey]["warnings"][0]["status"] = "resolved"
  $poiItems[$p4.poiKey]["warnings"][0]["resolvedAt"] = "2000-01-01T00:00:00Z"
  $poiItems[$p4.poiKey]["warnings"][0]["resolution"] = "Synthetic user confirmation"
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

  # Tests B, D, E, and G run the real shared app.js against a minimal in-browser AMap mock.
  $runtimeHarness = @'
<script>
document.addEventListener("DOMContentLoaded", () => {
  const startedAt = Date.now();
  const timer = window.setInterval(() => {
    if (!window.__ROADBOOK_TEST__) {
      if (Date.now() - startedAt > 4000) {
        window.clearInterval(timer);
        document.documentElement.dataset.runtimeResult = encodeURIComponent(JSON.stringify({ error: "test API timeout" }));
      }
      return;
    }
    window.clearInterval(timer);
    try {
      const api = window.__ROADBOOK_TEST__;
      api.selectDay(2);
       api.setDayBranch(2, "D2-B");
       const branchB = api.getSnapshot();
       api.selectDay(3);
       api.setDayBranch(3, "D3-AIR");
       const air = api.getSnapshot();
      api.setDayBranch(3, "D3-RAIL");
      const rail = api.getSnapshot();
      document.documentElement.dataset.runtimeResult = encodeURIComponent(JSON.stringify({
        branchB: {
          routeCount: branchB.displayedRouteCount,
          certainties: branchB.visibleRouteVisualCertainties,
        },
        air: {
          modes: air.visibleSchematicModes,
          markerCount: air.displayedPoiCount,
        },
        rail: {
          modes: rail.visibleSchematicModes,
          markerCount: rail.displayedPoiCount,
        },
        sightCategory: rail.poiCategories["example-museum"],
        coordinatePoiCount: rail.coordinatePoiCount,
        markerCount: rail.markerCount,
      }));
    } catch (error) {
      document.documentElement.dataset.runtimeResult = encodeURIComponent(JSON.stringify({ error: String(error && error.message || error) }));
    }
  }, 25);
});
</script>
'@
  $indexPath = [System.IO.Path]::Combine($testRoot, "index.html")
  $indexText = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)
  if (-not $indexText.Contains("</body>")) { throw "Synthetic index.html lacks </body>." }
  [System.IO.File]::WriteAllText($indexPath, $indexText.Replace("</body>", "$runtimeHarness`n  </body>"), $utf8NoBom)

  Invoke-PowerShellScript ([System.IO.Path]::Combine($testRoot, "build-single.ps1")) @("-Profile", "Share")
  $sharePath = [System.IO.Path]::Combine($testRoot, "dist", "Synthetic Roadbook.html")
  Invoke-PowerShellScript ([System.IO.Path]::Combine($PSScriptRoot, "validate-build.ps1")) @("-ProjectRoot", $testRoot, "-HtmlPath", $sharePath, "-Profile", "Share")
  Invoke-PowerShellScript ([System.IO.Path]::Combine($testRoot, "build-single.ps1")) @("-Profile", "Audit")
  $auditPath = [System.IO.Path]::Combine($testRoot, "dist", "Synthetic Roadbook-Audit.html")
  Invoke-PowerShellScript ([System.IO.Path]::Combine($PSScriptRoot, "validate-build.ps1")) @("-ProjectRoot", $testRoot, "-HtmlPath", $auditPath, "-Profile", "Audit")

  $shareText = [System.IO.File]::ReadAllText($sharePath, [System.Text.Encoding]::UTF8)
  $auditText = [System.IO.File]::ReadAllText($auditPath, [System.Text.Encoding]::UTF8)
  foreach ($auditField in @('"sourceRefs"', '"candidates"', '"confirmation"', '"manualResolutions"', '"steps"')) {
    if ($shareText.Contains($auditField)) { throw "SHARE_BUILD_PROJECTION_INVALID：Share contains $auditField" }
    if (-not $auditText.Contains($auditField)) { throw "Audit profile omitted $auditField" }
  }
  $shareBytes = ([System.IO.FileInfo]::new($sharePath)).Length
  $auditBytes = ([System.IO.FileInfo]::new($auditPath)).Length
  if ($shareBytes -ge $auditBytes) { throw "SHARE_BUILD_PROJECTION_INVALID：Share is not smaller than Audit." }

  $runtime = Invoke-RuntimeBrowserTest $sharePath
  $auditRuntime = Invoke-RuntimeBrowserTest $auditPath
  if ($runtime.PSObject.Properties["error"]) { throw "BROWSER_QA_FAILED：$($runtime.error)" }
  if ($auditRuntime.PSObject.Properties["error"]) { throw "BROWSER_QA_FAILED：$($auditRuntime.error)" }
  if (($runtime | ConvertTo-Json -Depth 20 -Compress) -ne ($auditRuntime | ConvertTo-Json -Depth 20 -Compress)) {
    throw "SHARE_BUILD_PROJECTION_INVALID：Share/Audit runtime snapshots differ."
  }
  if ([int]$runtime.branchB.routeCount -ne 2) { throw "Runtime Test B failed: Branch B route count." }
  if ([string]$runtime.branchB.certainties.'D1-drive-01' -ne "normal") { throw "Runtime Test B failed: Branch activation weakened a required segment." }
  if ([string]$runtime.branchB.certainties.'D2B-drive-01' -ne "conditional") { throw "Runtime Test B failed: segment execution condition was lost." }
  if (@($runtime.air.modes).Count -ne 1 -or [string]@($runtime.air.modes)[0] -ne "flight" -or [int]$runtime.air.markerCount -ne 0) { throw "Runtime Tests D/E failed: flight schematic or hidden markers." }
  if (@($runtime.rail.modes).Count -ne 1 -or [string]@($runtime.rail.modes)[0] -ne "rail" -or [int]$runtime.rail.markerCount -ne 0) { throw "Runtime Test E failed: Branch-aware rail schematic." }
  if ([string]$runtime.sightCategory -ne "sight") { throw "Runtime Test G failed: routing parking overrode sight Marker." }

  Write-Output "SELF_TEST_PASSED"
  Write-Output "Synthetic tests A-H: passed"
  Write-Output "Synthetic days: 3; branches: 4; driving routes: 3; geometry: 3/3"
  Write-Output "Selected Branch certainty: normal=1, conditional=1"
  Write-Output "Branch-aware schematics: flight=1/rail=0, then flight=0/rail=1; hidden endpoint markers=0"
  Write-Output "Marker semantic: sight retained over parking routing facility"
  Write-Output "Share bytes: $shareBytes"
  Write-Output "Audit bytes: $auditBytes"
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
