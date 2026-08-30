[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$ProjectRoot,

  [ValidateSet("Data", "Release")]
  [string]$Stage = "Release"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$root = [System.IO.Path]::GetFullPath($ProjectRoot)
$rootPrefix = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
$errors = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()

function Add-Error { param([string]$Message) $errors.Add($Message) }
function Add-Warning { param([string]$Message) $warnings.Add($Message) }

function Get-Value {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $property = $Object.PSObject.Properties[$Name]
  if ($property) { return $property.Value }
  return $null
}

function Has-Property {
  param($Object, [string]$Name)
  return $null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name]
}

function Get-MapEntry {
  param($Map, [string]$Key)
  if ($null -eq $Map) { return $null }
  $property = $Map.PSObject.Properties[$Key]
  if ($property) { return $property.Value }
  return $null
}

function Read-JsonFile {
  param([string]$RelativePath, [bool]$Required = $true)
  $path = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $RelativePath))
  if (-not $path.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    Add-Error "PATH_ESCAPE：$RelativePath 超出项目目录。"
    return $null
  }
  if (-not [System.IO.File]::Exists($path)) {
    if ($Required) { Add-Error "FILE_MISSING：缺少 $RelativePath。" }
    return $null
  }
  try {
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  }
  catch {
    Add-Error "JSON_INVALID：$RelativePath 不是有效 JSON。"
    return $null
  }
}

function Test-Location {
  param([string]$Location)
  if ([string]::IsNullOrWhiteSpace($Location)) { return $false }
  $parts = $Location.Split(',')
  if ($parts.Count -ne 2) { return $false }
  $longitude = 0.0
  $latitude = 0.0
  if (-not [double]::TryParse($parts[0], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$longitude)) { return $false }
  if (-not [double]::TryParse($parts[1], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$latitude)) { return $false }
  return $longitude -ge -180 -and $longitude -le 180 -and $latitude -ge -90 -and $latitude -le 90
}

function Get-CanonicalLocation {
  param([string]$Location)
  if (-not (Test-Location $Location)) { return "missing" }
  $parts = $Location.Split(',')
  $longitude = [Math]::Round([double]::Parse($parts[0], [Globalization.CultureInfo]::InvariantCulture), 6)
  $latitude = [Math]::Round([double]::Parse($parts[1], [Globalization.CultureInfo]::InvariantCulture), 6)
  return "$($longitude.ToString([Globalization.CultureInfo]::InvariantCulture)),$($latitude.ToString([Globalization.CultureInfo]::InvariantCulture))"
}

function Get-GeometryIdentity {
  param($Route, [int]$Version, [string]$Policy)
  $origin = Get-CanonicalLocation ([string](Get-Value (Get-Value $Route "origin") "location"))
  $destination = Get-CanonicalLocation ([string](Get-Value (Get-Value $Route "destination") "location"))
  $waypoints = @(
    @(Get-Value $Route "waypoints") | ForEach-Object {
      Get-CanonicalLocation ([string](Get-Value $_ "location"))
    }
  )
  $waypointKey = if ($waypoints.Count -gt 0) { $waypoints -join ";" } else { "none" }
  return "v$Version|$Policy|$origin|$destination|$waypointKey"
}

function Test-SourceRefs {
  param($Value)
  $refs = @(Get-Value $Value "sourceRefs")
  if ($refs.Count -eq 0 -or $null -eq $refs[0]) { return $false }
  foreach ($ref in $refs) {
    if ([string]::IsNullOrWhiteSpace([string](Get-Value $ref "path")) -or
        [string]::IsNullOrWhiteSpace([string](Get-Value $ref "lines")) -or
        [string]::IsNullOrWhiteSpace([string](Get-Value $ref "fingerprint"))) {
      return $false
    }
  }
  return $true
}

function Test-WarningActive {
  param($Warning)
  if ($Warning -is [string]) { return $true }
  return [string](Get-Value $Warning "status") -ne "resolved"
}

function Test-UserConfirmedWithActiveApprovalWarning {
  param($Value)
  $confirmation = Get-Value $Value "confirmation"
  if ([string](Get-Value $confirmation "confirmedBy") -ne "user") { return $false }
  foreach ($warning in @(Get-Value $Value "warnings")) {
    $code = [string](Get-Value $warning "code")
    if ((Test-WarningActive $warning) -and $code -match '(?i)(?:REQUIRES_APPROVAL|CONFIRMATION_REQUIRED)$') {
      return $true
    }
  }
  return $false
}

function Test-RouteConstraintEvidence {
  param($Evidence)
  if ([string]::IsNullOrWhiteSpace([string](Get-Value $Evidence "source"))) { return $false }
  $evidenceType = [string](Get-Value $Evidence "type")
  if ($evidenceType -eq "road_name_match") {
    return -not [string]::IsNullOrWhiteSpace([string](Get-Value $Evidence "value"))
  }
  if ($evidenceType -eq "confirmed_waypoint") {
    return -not [string]::IsNullOrWhiteSpace([string](Get-Value $Evidence "poiKey"))
  }
  if ($evidenceType -eq "user_confirmation") {
    return -not [string]::IsNullOrWhiteSpace([string](Get-Value $Evidence "value")) -or
      -not [string]::IsNullOrWhiteSpace([string](Get-Value $Evidence "resolution"))
  }
  return $false
}

function Test-CorridorEvidenceValue {
  param([string]$Value, $Terms)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
  foreach ($term in @($Terms)) {
    $candidate = [string]$term
    if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
    if (
      $Value.IndexOf($candidate, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
      $candidate.IndexOf($Value, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
    ) {
      return $true
    }
  }
  return $false
}

function Get-ExplicitCorridorMentions {
  param($Segment)
  $texts = [System.Collections.Generic.List[string]]::new()
  $sourceText = [string](Get-Value $Segment "sourceText")
  if (-not [string]::IsNullOrWhiteSpace($sourceText)) { $texts.Add($sourceText) }
  foreach ($sourceRef in @(Get-Value $Segment "sourceRefs")) {
    $text = [string](Get-Value $sourceRef "text")
    if (-not [string]::IsNullOrWhiteSpace($text)) { $texts.Add($text) }
  }
  $combined = $texts -join "`n"
  if ([string]::IsNullOrWhiteSpace($combined)) { return @() }
  $mentions = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
  $patterns = @(
    '(?i)(?:经|走|沿|穿越|必须走|途经|via|take|along|through|must\s+use)\s*[:：]?\s*(?<name>[^\r\n，。；;→]{2,80}?(?:公路|道路|景观大道|大道|之路|国道|省道|县道|Road|Highway|Route))',
    '(?i)(?:→|->)\s*(?<name>[^→\r\n]{2,80}?(?:公路|道路|景观大道|大道|之路|国道|省道|县道|Road|Highway|Route)[^→\r\n]{0,30}?)(?=\s*(?:→|->))'
  )
  foreach ($pattern in $patterns) {
    foreach ($match in [regex]::Matches($combined, $pattern)) {
      $name = $match.Groups["name"].Value.Trim()
      if (-not [string]::IsNullOrWhiteSpace($name)) { $null = $mentions.Add($name) }
    }
  }
  return @($mentions)
}

if (-not [System.IO.Directory]::Exists($root)) {
  Write-Output "DATA_VALIDATION_FAILED"
  Write-Output "- PROJECT_MISSING：项目目录不存在。"
  exit 2
}

$itinerary = Read-JsonFile "data\itinerary.json"
$poiCache = Read-JsonFile "data\poi-cache.json"
$routeCache = Read-JsonFile "data\route-cache.json"
$geometry = Read-JsonFile "data\route-geometry.json" ($Stage -eq "Release")

if ($itinerary) {
  $source = Get-Value $itinerary "source"
  $sourceRelativePath = [string](Get-Value $source "path")
  if ([string]::IsNullOrWhiteSpace($sourceRelativePath)) {
    Add-Error "SOURCE_METADATA_MISSING：itinerary.source.path 缺失。"
  }
  else {
    $sourcePath = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $sourceRelativePath.Replace('/', [System.IO.Path]::DirectorySeparatorChar)))
    if (-not $sourcePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or -not [System.IO.File]::Exists($sourcePath)) {
      Add-Error "SOURCE_MISSING：itinerary.source.path 不存在或超出项目目录。"
    }
    else {
      $actualFingerprint = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToUpperInvariant()
      $recordedFingerprint = ([string](Get-Value $source "fingerprint")).ToUpperInvariant()
      if (([string](Get-Value $source "fingerprintAlgorithm")) -ne "SHA-256" -or $recordedFingerprint -ne $actualFingerprint) {
        Add-Error "SOURCE_FINGERPRINT_MISMATCH：Markdown 已变化，缓存必须按来源引用选择性失效。"
      }
      $actualLines = [regex]::Split([System.IO.File]::ReadAllText($sourcePath, [Text.Encoding]::UTF8), "\r\n|\n|\r").Count
      if ([int](Get-Value $source "lineCount") -ne $actualLines) {
        Add-Error "SOURCE_LINE_COUNT_MISMATCH：itinerary.source.lineCount 与 Markdown 不一致。"
      }
    }
  }
}

$days = if ($itinerary) { @(Get-Value $itinerary "days") } else { @() }
if ($days.Count -eq 0 -or $null -eq $days[0]) { Add-Error "NO_PARSED_DAYS：itinerary.days 为空。" }
$dayNumbers = [System.Collections.Generic.HashSet[int]]::new()
$referencedPoiKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$schematicEndpointPoiKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$drivingRouteKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$routeConstraintsByKey = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
$supportedModes = [System.Collections.Generic.HashSet[string]]::new([string[]]@("driving", "walking", "flight", "rail", "scenic"), [System.StringComparer]::Ordinal)
$allowedCertainties = [System.Collections.Generic.HashSet[string]]::new([string[]]@("confirmed", "planned", "conditional", "adaptive", "optional", "fallback", "cancelled", "not_planned", "unresolved"), [System.StringComparer]::Ordinal)

function Test-SegmentCollection {
  param($Segments, [string]$Context)
  foreach ($segment in @($Segments)) {
    if ($null -eq $segment) { continue }
    $segmentId = [string](Get-Value $segment "id")
    $mode = [string](Get-Value $segment "mode")
    if ([string]::IsNullOrWhiteSpace($segmentId)) { Add-Error "SEGMENT_ID_MISSING：$Context 存在无 id 交通段。" }
    if (-not $supportedModes.Contains($mode)) { Add-Error "TRANSPORT_MODE_INVALID：$Context/$segmentId 的 mode=$mode。" }
    if (-not (Has-Property $segment "executionConditional") -or (Get-Value $segment "executionConditional") -isnot [bool]) {
      Add-Error "EXECUTION_SEMANTICS_MISSING：$Context/$segmentId 必须显式设置 executionConditional 布尔值。"
    }
    foreach ($poiField in @("fromPoiKey", "toPoiKey")) {
      $poiKey = [string](Get-Value $segment $poiField)
      if (-not [string]::IsNullOrWhiteSpace($poiKey)) {
        $null = $referencedPoiKeys.Add($poiKey)
        if ($mode -in @("flight", "rail")) { $null = $schematicEndpointPoiKeys.Add($poiKey) }
      }
    }
    $routeKey = [string](Get-Value $segment "routeCacheKey")
    if ($mode -eq "driving") {
      if ([string]::IsNullOrWhiteSpace($routeKey)) { Add-Error "DRIVING_ROUTE_KEY_MISSING：$Context/$segmentId。" }
      else {
        $null = $drivingRouteKeys.Add($routeKey)
        $constraints = Get-Value $segment "routeConstraints"
        $requiredCorridors = @(Get-Value $constraints "requiredCorridors")
        $hasRequiredCorridors = $requiredCorridors.Count -gt 0 -and $null -ne $requiredCorridors[0]
        $explicitCorridorMentions = @(Get-ExplicitCorridorMentions $segment)
        if ($Stage -eq "Release" -and $explicitCorridorMentions.Count -gt 0 -and -not $hasRequiredCorridors) {
          Add-Error "ROUTE_CORRIDOR_UNVERIFIED：$Context/$segmentId 的来源明确指定命名道路，但 routeConstraints.requiredCorridors 缺失。"
        }
        if ($hasRequiredCorridors) {
          foreach ($corridor in $requiredCorridors) {
            $corridorName = if ($corridor -is [string]) { [string]$corridor } else { [string](Get-Value $corridor "name") }
            if ([string]::IsNullOrWhiteSpace($corridorName)) {
              Add-Error "ROUTE_CONSTRAINT_INVALID：$Context/$segmentId 的 requiredCorridors 存在空名称。"
            }
          }
          $routeConstraintsByKey[$routeKey] = $constraints
        }
      }
      if (-not (Test-SourceRefs $segment)) { Add-Error "SOURCE_REFS_MISSING：Driving $Context/$segmentId 缺少可审计 sourceRefs。" }
    }
    elseif (-not [string]::IsNullOrWhiteSpace($routeKey)) {
      Add-Error "NON_DRIVING_HAS_ROUTE_KEY：$Context/$segmentId 不得复用 Driving。"
    }
  }
}

foreach ($day in $days) {
  if ($null -eq $day) { continue }
  $dayNumber = [int](Get-Value $day "dayNumber")
  if ($dayNumber -le 0 -or -not $dayNumbers.Add($dayNumber)) { Add-Error "DAY_NUMBER_INVALID：天序必须为唯一正整数。" }
  if (-not (Test-SourceRefs $day)) { Add-Error "SOURCE_REFS_MISSING：D$dayNumber 缺少 sourceRefs。" }
  foreach ($poiKey in @(Get-Value $day "poiKeys")) {
    if (-not [string]::IsNullOrWhiteSpace([string]$poiKey)) { $null = $referencedPoiKeys.Add([string]$poiKey) }
  }
  Test-SegmentCollection (Get-Value $day "transportSegments") "D$dayNumber"
  foreach ($scheduleItem in @(Get-Value $day "schedule")) {
    if ($null -eq $scheduleItem) { continue }
    $certainty = [string](Get-Value $scheduleItem "certainty")
    if (-not [string]::IsNullOrWhiteSpace($certainty) -and -not $allowedCertainties.Contains($certainty)) {
      Add-Error "CERTAINTY_INVALID：D$dayNumber schedule 使用未知语义 $certainty。"
    }
    foreach ($poiKey in @(Get-Value $scheduleItem "poiKeys")) {
      if (-not [string]::IsNullOrWhiteSpace([string]$poiKey)) { $null = $referencedPoiKeys.Add([string]$poiKey) }
    }
  }

  $branches = @(Get-Value $day "branches")
  if ($branches.Count -gt 0 -and $null -ne $branches[0]) {
    $defaultBranchId = [string](Get-Value $day "defaultBranchId")
    $branchIds = @($branches | ForEach-Object { [string](Get-Value $_ "id") })
    if ([string]::IsNullOrWhiteSpace($defaultBranchId) -or $branchIds -notcontains $defaultBranchId) {
      Add-Error "BRANCH_DEFAULT_UNRESOLVED：D$dayNumber 必须有已确认且存在的 defaultBranchId。"
    }
    foreach ($branch in $branches) {
      $branchId = [string](Get-Value $branch "id")
      if ([string]::IsNullOrWhiteSpace($branchId)) { Add-Error "BRANCH_ID_MISSING：D$dayNumber 存在无 id 分支。" }
      if ((Has-Property $branch "activationConditional") -and (Get-Value $branch "activationConditional") -isnot [bool]) {
        Add-Error "BRANCH_ACTIVATION_SEMANTICS_INVALID：$branchId 的 activationConditional 必须为布尔值。"
      }
      if (-not (Test-SourceRefs $branch)) { Add-Error "SOURCE_REFS_MISSING：$branchId 缺少 sourceRefs。" }
      Test-SegmentCollection (Get-Value $branch "transportSegments") $branchId
      foreach ($poiKey in @(Get-Value $branch "poiKeys")) {
        if (-not [string]::IsNullOrWhiteSpace([string]$poiKey)) { $null = $referencedPoiKeys.Add([string]$poiKey) }
      }
    }
  }
  elseif ($Stage -eq "Release") {
    $alternativeAggregates = @(Get-Value $day "selfDriveAlternatives")
    if ($alternativeAggregates.Count -gt 0 -and $null -ne $alternativeAggregates[0]) {
      Add-Error "MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH：D$dayNumber 存在 selfDriveAlternatives，但没有可选择的 branches。"
    }
    $alternativeDrivingSegments = @(
      @(Get-Value $day "transportSegments") | Where-Object {
        [string](Get-Value $_ "mode") -eq "driving" -and (
          [string](Get-Value $_ "displayRole") -in @("fallback", "alternative") -or
          [string](Get-Value $_ "certainty") -eq "fallback"
        )
      }
    )
    if ($alternativeDrivingSegments.Count -gt 0) {
      Add-Error "MUTUALLY_EXCLUSIVE_ROUTES_REQUIRE_BRANCH：D$dayNumber 把 fallback/alternative Driving 放在普通 Day；改变 Driving connectivity 的方案必须建模为 branches。"
    }
  }
}

$poiItems = if ($poiCache) { Get-Value $poiCache "items" } else { $null }
if ($null -eq $poiItems) { Add-Error "POI_ITEMS_MISSING：poi-cache.items 缺失。" }
foreach ($poiKey in $referencedPoiKeys) {
  $poi = Get-MapEntry $poiItems $poiKey
  if ($null -eq $poi) {
    Add-Error "POI_UNRESOLVED：引用的 POI $poiKey 不存在。"
    continue
  }
  if ([string](Get-Value $poi "stableKey") -ne $poiKey) { Add-Error "POI_STABLE_KEY_MISMATCH：$poiKey。" }
  if (-not (Test-SourceRefs $poi)) { Add-Error "SOURCE_REFS_MISSING：POI $poiKey 缺少 sourceRefs。" }
  $markerDisplay = if (Has-Property $poi "markerDisplay") {
    (Get-Value $poi "markerDisplay") -ne $false
  } elseif (Has-Property $poi "mapDisplay") {
    (Get-Value $poi "mapDisplay") -ne $false
  } else {
    $true
  }
  $requiresCoordinate = $markerDisplay -or (Get-Value $poi "schematicEndpoint") -eq $true -or $schematicEndpointPoiKeys.Contains($poiKey)
  if ($requiresCoordinate) {
    if ([string](Get-Value $poi "status") -ne "confirmed") { Add-Error "POI_UNRESOLVED：$poiKey 未 confirmed。" }
    $selected = Get-Value $poi "selected"
    if ($null -eq $selected -or [string]::IsNullOrWhiteSpace([string](Get-Value $selected "poiId")) -or -not (Test-Location ([string](Get-Value $selected "location")))) {
      Add-Error "POI_LOCATION_INVALID：$poiKey 缺少高德 POI ID 或合法坐标。"
    }
  }
  $displayCategory = [string](Get-Value $poi "displayCategory")
  if (-not [string]::IsNullOrWhiteSpace($displayCategory) -and $displayCategory -notin @("hotel", "airport", "station", "sight", "service", "parking", "stop")) {
    Add-Error "POI_DISPLAY_CATEGORY_INVALID：$poiKey 的 displayCategory=$displayCategory。"
  }
  $routingFacilityCategory = [string](Get-Value $poi "routingFacilityCategory")
  if (-not [string]::IsNullOrWhiteSpace($routingFacilityCategory) -and $routingFacilityCategory -notin @("hotel", "airport", "station", "sight", "service", "parking", "stop", "entrance", "road_anchor")) {
    Add-Error "POI_ROUTING_FACILITY_CATEGORY_INVALID：$poiKey 的 routingFacilityCategory=$routingFacilityCategory。"
  }
  if (Test-UserConfirmedWithActiveApprovalWarning $poi) {
    Add-Error "RESOLVED_CONFIRMATION_WARNING_ACTIVE：POI $poiKey 已由用户确认，但仍有 active approval/confirmation warning。"
  }
}

$routeItems = if ($routeCache) { Get-Value $routeCache "items" } else { $null }
if ($null -eq $routeItems) { Add-Error "ROUTE_ITEMS_MISSING：route-cache.items 缺失。" }
foreach ($routeKey in $drivingRouteKeys) {
  $route = Get-MapEntry $routeItems $routeKey
  if ($null -eq $route) {
    Add-Error "AMAP_DRIVING_FAILED：缺少 route-cache 条目 $routeKey。"
    continue
  }
  if ([string](Get-Value $route "stableKey") -ne $routeKey) { Add-Error "ROUTE_STABLE_KEY_MISMATCH：$routeKey。" }
  if ([string](Get-Value $route "mode") -ne "driving") { Add-Error "ROUTE_MODE_INVALID：$routeKey 不是 driving。" }
  if ([string](Get-Value $route "status") -notin @("route_found", "confirmed")) { Add-Error "AMAP_DRIVING_FAILED：$routeKey 状态未成功。" }
  if (-not (Test-SourceRefs $route)) { Add-Error "SOURCE_REFS_MISSING：Route $routeKey 缺少 sourceRefs。" }
  if (Test-UserConfirmedWithActiveApprovalWarning $route) {
    Add-Error "RESOLVED_CONFIRMATION_WARNING_ACTIVE：Route $routeKey 已由用户确认，但仍有 active approval/confirmation warning。"
  }
  $query = Get-Value $route "query"
  if ([string](Get-Value $query "policy") -ne "LEAST_TIME") { Add-Error "DRIVING_POLICY_INVALID：$routeKey 必须记录 LEAST_TIME。" }
  $result = Get-Value $route "result"
  if ([double](Get-Value $result "distanceMeters") -le 0 -or [double](Get-Value $result "durationSeconds") -le 0) {
    Add-Error "AMAP_DRIVING_FAILED：$routeKey 缺少正数距离或时间。"
  }
  foreach ($endpointName in @("origin", "destination")) {
    $endpoint = Get-Value $route $endpointName
    $endpointPoiKey = [string](Get-Value $endpoint "poiKey")
    $endpointPoi = Get-MapEntry $poiItems $endpointPoiKey
    if ($null -eq $endpointPoi -or [string](Get-Value $endpointPoi "status") -ne "confirmed") {
      Add-Error "DRIVING_ENDPOINT_UNRESOLVED：$routeKey/$endpointName。"
    }
    else {
      $poiLocation = [string](Get-Value (Get-Value $endpointPoi "selected") "location")
      if ((Get-CanonicalLocation $poiLocation) -ne (Get-CanonicalLocation ([string](Get-Value $endpoint "location")))) {
        Add-Error "DRIVING_ENDPOINT_MISMATCH：$routeKey/$endpointName 与 POI cache 不一致。"
      }
    }
  }
  foreach ($waypoint in @(Get-Value $route "waypoints")) {
    $waypointPoiKey = [string](Get-Value $waypoint "poiKey")
    $waypointPoi = Get-MapEntry $poiItems $waypointPoiKey
    if ($null -eq $waypointPoi -or [string](Get-Value $waypointPoi "status") -ne "confirmed") {
      Add-Error "DRIVING_ENDPOINT_UNRESOLVED：$routeKey/waypoint $waypointPoiKey。"
      continue
    }
    $poiLocation = [string](Get-Value (Get-Value $waypointPoi "selected") "location")
    if ((Get-CanonicalLocation $poiLocation) -ne (Get-CanonicalLocation ([string](Get-Value $waypoint "location")))) {
      Add-Error "DRIVING_ENDPOINT_MISMATCH：$routeKey/waypoint $waypointPoiKey 与 POI cache 不一致。"
    }
  }

  if ($routeConstraintsByKey.ContainsKey($routeKey)) {
    $segmentConstraints = $routeConstraintsByKey[$routeKey]
    $cachedConstraints = Get-Value $route "routeConstraints"
    $validationStatus = [string](Get-Value $cachedConstraints "validationStatus")
    $validationEvidence = @(Get-Value $cachedConstraints "validationEvidence")
    $requiredCorridors = @(Get-Value $segmentConstraints "requiredCorridors")
    $cachedCorridors = @(Get-Value $cachedConstraints "requiredCorridors")
    $cachedCorridorNames = @(
      $cachedCorridors | ForEach-Object {
        if ($_ -is [string]) { [string]$_ } else { [string](Get-Value $_ "name") }
      }
    )
    $cachedCorridorTerms = @(
      $cachedCorridors | ForEach-Object {
        if ($_ -is [string]) {
          [string]$_
        }
        else {
          [string](Get-Value $_ "name")
          @(Get-Value $_ "aliases") | ForEach-Object { [string]$_ }
        }
      } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    foreach ($requiredCorridor in $requiredCorridors) {
      $requiredName = if ($requiredCorridor -is [string]) { [string]$requiredCorridor } else { [string](Get-Value $requiredCorridor "name") }
      if (-not ($cachedCorridorNames | Where-Object { $_ -ieq $requiredName })) {
        Add-Error "ROUTE_CORRIDOR_UNVERIFIED：$routeKey 未保存 required corridor '$requiredName'。"
      }
    }
    $waypointPoiKeys = @(
      @(Get-Value $cachedConstraints "waypointPoiKeys") | ForEach-Object { [string]$_ }
    )
    $validEvidence = @($validationEvidence | Where-Object {
      if (-not (Test-RouteConstraintEvidence $_)) { return $false }
      $evidenceType = [string](Get-Value $_ "type")
      if ($evidenceType -eq "road_name_match") {
        return Test-CorridorEvidenceValue ([string](Get-Value $_ "value")) $cachedCorridorTerms
      }
      if ($evidenceType -eq "confirmed_waypoint") {
        return $waypointPoiKeys -contains [string](Get-Value $_ "poiKey")
      }
      return $true
    })
    if ($Stage -eq "Release" -and ($validationStatus -ne "confirmed" -or $validEvidence.Count -eq 0)) {
      Add-Error "ROUTE_CORRIDOR_UNVERIFIED：$routeKey 的命名道路约束没有 confirmed evidence。"
    }
    if ($waypointPoiKeys.Count -gt 0) {
      $routeWaypointPoiKeys = @(
        @(Get-Value $route "waypoints") | ForEach-Object { [string](Get-Value $_ "poiKey") }
      )
      foreach ($waypointPoiKey in $waypointPoiKeys) {
        if ($routeWaypointPoiKeys -notcontains $waypointPoiKey) {
          Add-Error "ROUTE_CORRIDOR_UNVERIFIED：$routeKey 缺少约束声明的 routing anchor $waypointPoiKey。"
        }
      }
      if ($routeKey -match '\|via:none$') {
        Add-Error "ROUTE_STABLE_KEY_MISMATCH：$routeKey 有 routing anchor，但 route key 仍是 via:none。"
      }
    }
  }
}

if ($routeItems) {
  foreach ($property in $routeItems.PSObject.Properties) {
    if (-not $drivingRouteKeys.Contains($property.Name)) {
      Add-Warning "ORPHAN_ROUTE_CACHE：$($property.Name) 当前未被 itinerary display context 使用。"
    }
  }
}

if ($Stage -eq "Release" -and $geometry -and $routeCache) {
  $geometryItems = Get-Value $geometry "items"
  $version = [int](Get-Value $geometry "geometryCacheVersion")
  $policy = [string](Get-Value $geometry "drivingPolicy")
  if ($version -le 0 -or $policy -ne "LEAST_TIME") { Add-Error "GEOMETRY_SCHEMA_INVALID：版本或 policy 不正确。" }
  $missing = @(Get-Value $geometry "missingRouteKeys")
  $statistics = Get-Value $geometry "statistics"
  if ((Get-Value $statistics "complete") -ne $true -or $missing.Count -gt 0) {
    Add-Error "GEOMETRY_INCOMPLETE：statistics.complete 必须为 true 且 missingRouteKeys 为空。"
  }
  foreach ($routeKey in $drivingRouteKeys) {
    $route = Get-MapEntry $routeItems $routeKey
    $item = Get-MapEntry $geometryItems $routeKey
    if ($null -eq $item) {
      Add-Error "GEOMETRY_INCOMPLETE：$routeKey 缺少真实 geometry。"
      continue
    }
    if ([string](Get-Value $item "routeKey") -ne $routeKey -or [string](Get-Value $item "segmentId") -ne [string](Get-Value $route "segmentId")) {
      Add-Error "GEOMETRY_IDENTITY_MISMATCH：$routeKey 的 routeKey/segmentId 不一致。"
    }
    $expectedIdentity = Get-GeometryIdentity $route $version $policy
    if ([string](Get-Value $item "geometryIdentity") -ne $expectedIdentity) {
      Add-Error "GEOMETRY_IDENTITY_MISMATCH：$routeKey 端点、途经点或 policy 已变化。"
    }
    $path = @(Get-Value $item "path")
    if ($path.Count -lt 2 -or [int](Get-Value $item "pointCount") -ne $path.Count) {
      Add-Error "GEOMETRY_PATH_INVALID：$routeKey 的 pointCount/path 不合法。"
      continue
    }
    for ($index = 0; $index -lt $path.Count; $index += 1) {
      $point = @($path[$index])
      if ($point.Count -ne 2 -or -not (Test-Location "$($point[0]),$($point[1])")) {
        Add-Error "GEOMETRY_PATH_INVALID：$routeKey 第 $index 个点不合法。"
        break
      }
      if ($index -gt 0 -and [double]$point[0] -eq [double]$path[$index - 1][0] -and [double]$point[1] -eq [double]$path[$index - 1][1]) {
        Add-Error "GEOMETRY_PATH_INVALID：$routeKey 存在连续重复点。"
        break
      }
    }
    $geometrySource = Get-Value $item "source"
    if ([string](Get-Value $geometrySource "provider") -ne "AMap" -or
        [string](Get-Value $geometrySource "api") -ne "JS API 2.0" -or
        [string](Get-Value $geometrySource "service") -ne "AMap.Driving" -or
        [string](Get-Value $geometrySource "extractedFrom") -ne "routes[0].steps[].path") {
      Add-Error "GEOMETRY_SOURCE_INVALID：$routeKey 不是允许的真实 geometry 来源。"
    }
  }
  $itemCount = if ($geometryItems) { @($geometryItems.PSObject.Properties).Count } else { 0 }
  if ($itemCount -ne $drivingRouteKeys.Count -or [int](Get-Value $statistics "expectedDrivingRoutes") -ne $drivingRouteKeys.Count -or [int](Get-Value $statistics "routesWithGeometry") -ne $drivingRouteKeys.Count) {
    Add-Error "GEOMETRY_INCOMPLETE：expected/routesWith/items 必须等于 $($drivingRouteKeys.Count)。"
  }
}

$statisticsObject = if ($itinerary) { Get-Value $itinerary "statistics" } else { $null }
if ($statisticsObject) {
  if ([int](Get-Value $statisticsObject "unresolvedPoiReferences") -ne 0) { Add-Error "POI_UNRESOLVED：statistics 仍有 unresolvedPoiReferences。" }
  if ([int](Get-Value $statisticsObject "blockedDrivingSegments") -ne 0) { Add-Error "DRIVING_ENDPOINT_UNRESOLVED：statistics 仍有 blockedDrivingSegments。" }
}

if ($errors.Count -gt 0) {
  Write-Output "$($Stage.ToUpperInvariant())_VALIDATION_FAILED"
  foreach ($errorMessage in $errors) { Write-Output "- $errorMessage" }
  if ($warnings.Count -gt 0) {
    Write-Output "Warnings:"
    foreach ($warningMessage in $warnings) { Write-Output "- $warningMessage" }
  }
  exit 2
}

Write-Output "$($Stage.ToUpperInvariant())_VALIDATION_PASSED"
Write-Output "Days: $($days.Count)"
Write-Output "Referenced POIs: $($referencedPoiKeys.Count)"
Write-Output "Driving routes: $($drivingRouteKeys.Count)"
if ($Stage -eq "Release") { Write-Output "Geometry: $($drivingRouteKeys.Count)/$($drivingRouteKeys.Count), complete" }
if ($warnings.Count -gt 0) {
  Write-Output "Warnings:"
  foreach ($warningMessage in $warnings) { Write-Output "- $warningMessage" }
}
