[CmdletBinding()]
param(
  [string]$OutputName,

  [ValidateSet("Share", "Audit")]
  [string]$Profile = "Share"
)

# Build one private/local HTML. Share projects only runtime data; Audit preserves full caches.
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$projectRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$projectRootPrefix = $projectRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
$outputDirectory = [System.IO.Path]::Combine($projectRoot, "dist")
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Resolve-RequiredFile {
  param([Parameter(Mandatory = $true)][string]$RelativePath)
  $path = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($projectRoot, $RelativePath))
  if (-not $path.StartsWith($projectRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "构建输入超出项目目录：$RelativePath"
  }
  if (-not [System.IO.File]::Exists($path)) { throw "缺少构建输入：$RelativePath" }
  return $path
}

function Read-ProjectText {
  param([Parameter(Mandatory = $true)][string]$RelativePath)
  return [System.IO.File]::ReadAllText((Resolve-RequiredFile $RelativePath), [System.Text.Encoding]::UTF8)
}

function Read-JsonObject {
  param([Parameter(Mandatory = $true)][string]$RelativePath)
  $raw = Read-ProjectText $RelativePath
  try { $value = $raw | ConvertFrom-Json }
  catch { throw "$RelativePath 不是有效 JSON：$($_.Exception.Message)" }
  return [pscustomobject]@{ Raw = $raw; Value = $value }
}

function ConvertTo-ScriptSafeJson {
  param(
    [Parameter(Mandatory = $true)][string]$Json,
    [Parameter(Mandatory = $true)][string]$SourceName
  )
  try { $null = $Json | ConvertFrom-Json }
  catch { throw "$SourceName 不是有效 JSON：$($_.Exception.Message)" }
  return $Json.Replace("&", "\u0026").Replace("<", "\u003C").Replace(">", "\u003E").Replace([string][char]0x2028, "\u2028").Replace([string][char]0x2029, "\u2029")
}

function ConvertTo-ScriptSafeObjectJson {
  param(
    [Parameter(Mandatory = $true)]$Value,
    [Parameter(Mandatory = $true)][string]$SourceName
  )
  $json = $Value | ConvertTo-Json -Depth 100 -Compress
  return ConvertTo-ScriptSafeJson -Json $json -SourceName $SourceName
}

function ConvertTo-InlineScript {
  param([Parameter(Mandatory = $true)][string]$Script)
  return [regex]::Replace($Script, "</script", "<\/script", "IgnoreCase")
}

function ConvertTo-InlineStyle {
  param([Parameter(Mandatory = $true)][string]$Style)
  return [regex]::Replace($Style, "</style", "<\/style", "IgnoreCase")
}

function Replace-ExactlyOnce {
  param(
    [Parameter(Mandatory = $true)][string]$InputText,
    [Parameter(Mandatory = $true)][string]$Pattern,
    [Parameter(Mandatory = $true)][string]$Replacement,
    [Parameter(Mandatory = $true)][string]$Label
  )
  $options = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline
  $regex = [regex]::new($Pattern, $options)
  $matches = $regex.Matches($InputText)
  if ($matches.Count -ne 1) { throw "index.html 中 $Label 应恰好出现一次，实际为 $($matches.Count) 次" }
  $literalReplacement = $Replacement
  $evaluator = [System.Text.RegularExpressions.MatchEvaluator]{ param($match) return $literalReplacement }
  return $regex.Replace($InputText, $evaluator, 1)
}

function Get-OptionalValue {
  param($Object, [Parameter(Mandatory = $true)][string]$Name)
  if ($null -eq $Object) { return $null }
  $property = $Object.PSObject.Properties[$Name]
  if ($property) { return $property.Value }
  return $null
}

function Has-Property {
  param($Object, [Parameter(Mandatory = $true)][string]$Name)
  return $null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name]
}

function Copy-OptionalValue {
  param($Target, $Source, [Parameter(Mandatory = $true)][string]$Name)
  if (Has-Property $Source $Name) { $Target[$Name] = $Source.PSObject.Properties[$Name].Value }
}

function Select-ActiveWarnings {
  param($Warnings)
  return @(
    @($Warnings) | Where-Object {
      $_ -is [string] -or [string](Get-OptionalValue $_ "status") -ne "resolved"
    } | ForEach-Object {
      if ($_ -is [string]) {
        $_
      }
      else {
        $warning = [ordered]@{}
        foreach ($name in @("code", "status", "message", "severity", "displayInOverview", "requiresUserConfirmation", "condition")) {
          Copy-OptionalValue $warning $_ $name
        }
        $warning
      }
    }
  )
}

function Select-SegmentRuntime {
  param($Segment)
  $result = [ordered]@{}
  foreach ($name in @("id", "mode", "subtype", "fromPoiKey", "toPoiKey", "routeCacheKey", "certainty", "executionConditional", "displayRole", "condition", "sourceText")) {
    Copy-OptionalValue $result $Segment $name
  }
  return $result
}

function Select-ScheduleRuntime {
  param($Item)
  $result = [ordered]@{}
  foreach ($name in @("id", "time", "activity", "certainty", "condition", "poiKeys", "transportMode")) {
    Copy-OptionalValue $result $Item $name
  }
  return $result
}

function Select-AccommodationRuntime {
  param($Accommodation)
  if ($null -eq $Accommodation) { return $null }
  $result = [ordered]@{}
  foreach ($name in @("originalName", "poiKey", "breakfast")) { Copy-OptionalValue $result $Accommodation $name }
  return $result
}

function Select-BranchRuntime {
  param($Branch)
  $result = [ordered]@{}
  foreach ($name in @("id", "shortLabel", "label", "condition", "activationConditional", "executionConditional", "displayRole", "routeSummary", "selfDriveEstimate", "poiKeys")) {
    Copy-OptionalValue $result $Branch $name
  }
  $result["transportSegments"] = @(@(Get-OptionalValue $Branch "transportSegments") | ForEach-Object { Select-SegmentRuntime $_ })
  $result["schedule"] = @(@(Get-OptionalValue $Branch "schedule") | ForEach-Object { Select-ScheduleRuntime $_ })
  return $result
}

function Select-DayRuntime {
  param($Day)
  $result = [ordered]@{}
  foreach ($name in @("id", "dayNumber", "date", "weekday", "title", "routeSummary", "poiKeys", "selfDriveEstimate", "focus", "conditions", "defaultBranchId")) {
    Copy-OptionalValue $result $Day $name
  }
  $result["transportSegments"] = @(@(Get-OptionalValue $Day "transportSegments") | ForEach-Object { Select-SegmentRuntime $_ })
  $result["schedule"] = @(@(Get-OptionalValue $Day "schedule") | ForEach-Object { Select-ScheduleRuntime $_ })
  $result["accommodation"] = Select-AccommodationRuntime (Get-OptionalValue $Day "accommodation")
  $result["warnings"] = @(Select-ActiveWarnings (Get-OptionalValue $Day "warnings"))
  if (Has-Property $Day "branches") {
    $result["branches"] = @(@(Get-OptionalValue $Day "branches") | ForEach-Object { Select-BranchRuntime $_ })
  }
  return $result
}

function Select-ItineraryRuntime {
  param($Itinerary)
  $source = Get-OptionalValue $Itinerary "source"
  $trip = Get-OptionalValue $Itinerary "trip"
  $tripProjection = [ordered]@{}
  foreach ($name in @("id", "title", "shortTitle", "kicker", "description", "browserTitle", "overviewTitle", "mapTitle", "outputFileName", "dateRange", "dayCount", "nightCount", "routeOverview", "overallSelfDriveEstimate", "map")) {
    Copy-OptionalValue $tripProjection $trip $name
  }
  return [ordered]@{
    schemaVersion = Get-OptionalValue $Itinerary "schemaVersion"
    source = [ordered]@{
      fingerprintAlgorithm = Get-OptionalValue $source "fingerprintAlgorithm"
      fingerprint = Get-OptionalValue $source "fingerprint"
    }
    trip = $tripProjection
    days = @(@(Get-OptionalValue $Itinerary "days") | ForEach-Object { Select-DayRuntime $_ })
    warnings = @(Select-ActiveWarnings (Get-OptionalValue $Itinerary "warnings"))
  }
}

function Select-PoiRuntime {
  param($Poi)
  $result = [ordered]@{}
  foreach ($name in @("stableKey", "originalName", "displayName", "displayAddress", "days", "usages", "displayCategory", "routingFacilityCategory", "markerDisplay", "schematicEndpoint", "mapDisplay")) {
    Copy-OptionalValue $result $Poi $name
  }
  $selected = Get-OptionalValue $Poi "selected"
  $selectedProjection = [ordered]@{}
  foreach ($name in @("poiId", "name", "address", "city", "location", "type")) { Copy-OptionalValue $selectedProjection $selected $name }
  $result["selected"] = $selectedProjection
  $resolution = Get-OptionalValue $Poi "resolution"
  if ($null -ne $resolution) {
    $resolutionProjection = [ordered]@{}
    foreach ($name in @("method", "displayAddress", "showProxyNotice", "proxyNotice")) { Copy-OptionalValue $resolutionProjection $resolution $name }
    $result["resolution"] = $resolutionProjection
  }
  $result["warnings"] = @(Select-ActiveWarnings (Get-OptionalValue $Poi "warnings"))
  return $result
}

function Select-PoiCacheRuntime {
  param($PoiCache)
  $items = [ordered]@{}
  $sourceItems = Get-OptionalValue $PoiCache "items"
  foreach ($property in $sourceItems.PSObject.Properties) { $items[$property.Name] = Select-PoiRuntime $property.Value }
  return [ordered]@{ schemaVersion = Get-OptionalValue $PoiCache "schemaVersion"; items = $items }
}

function Select-EndpointRuntime {
  param($Endpoint)
  $result = [ordered]@{}
  foreach ($name in @("poiKey", "poiId", "location")) { Copy-OptionalValue $result $Endpoint $name }
  return $result
}

function Select-RouteRuntime {
  param($Route)
  $result = [ordered]@{}
  foreach ($name in @("stableKey", "segmentId", "mode", "status", "conditional", "applicableDays")) { Copy-OptionalValue $result $Route $name }
  $result["origin"] = Select-EndpointRuntime (Get-OptionalValue $Route "origin")
  $result["destination"] = Select-EndpointRuntime (Get-OptionalValue $Route "destination")
  $result["waypoints"] = @(@(Get-OptionalValue $Route "waypoints") | ForEach-Object { Select-EndpointRuntime $_ })
  $sourceResult = Get-OptionalValue $Route "result"
  $resultProjection = [ordered]@{}
  foreach ($name in @("distanceMeters", "durationSeconds")) { Copy-OptionalValue $resultProjection $sourceResult $name }
  $result["result"] = $resultProjection
  return $result
}

function Select-RouteCacheRuntime {
  param($RouteCache)
  $items = [ordered]@{}
  $sourceItems = Get-OptionalValue $RouteCache "items"
  foreach ($property in $sourceItems.PSObject.Properties) { $items[$property.Name] = Select-RouteRuntime $property.Value }
  return [ordered]@{ schemaVersion = Get-OptionalValue $RouteCache "schemaVersion"; drivingPolicy = Get-OptionalValue $RouteCache "drivingPolicy"; items = $items }
}

function Select-GeometryRuntime {
  param($Geometry)
  $result = [ordered]@{}
  foreach ($name in @("schemaVersion", "geometryCacheVersion", "routeCachePath", "drivingPolicy", "coordinateOrder", "source", "statistics", "missingRouteKeys", "items")) {
    Copy-OptionalValue $result $Geometry $name
  }
  return $result
}

function Get-SafeOutputFileName {
  param([string]$RequestedName, [Parameter(Mandatory = $true)]$Trip, [string]$BuildProfile)
  $name = $RequestedName
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "outputFileName") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "shortTitle") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "title") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = "Travel Roadbook" }
  if (-not $name.EndsWith(".html", [System.StringComparison]::OrdinalIgnoreCase)) {
    if ($name -notmatch '(?i)roadbook$') { $name = "$name Roadbook" }
    $name = "$name.html"
  }
  if ($BuildProfile -eq "Audit" -and [string]::IsNullOrWhiteSpace($RequestedName)) {
    $name = "$([System.IO.Path]::GetFileNameWithoutExtension($name))-Audit.html"
  }
  $name = [regex]::Replace($name, '[<>:"/\\|?*\x00-\x1F]', '_').Trim(' ', '.')
  if ([string]::IsNullOrWhiteSpace($name) -or $name -eq ".html") { throw "无法从 trip 元数据生成安全的输出文件名" }
  if ($name.Length -gt 120) {
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($name)
    $name = "$($stem.Substring(0, [Math]::Min(110, $stem.Length)).Trim()).html"
  }
  return $name
}

$html = Read-ProjectText "index.html"
$styles = ConvertTo-InlineStyle (Read-ProjectText "styles.css")
$config = ConvertTo-InlineScript (Read-ProjectText "config.js")
$app = ConvertTo-InlineScript (Read-ProjectText "app.js")
$itineraryInput = Read-JsonObject "data\itinerary.json"
$poiInput = Read-JsonObject "data\poi-cache.json"
$routeInput = Read-JsonObject "data\route-cache.json"
$geometryInput = Read-JsonObject "data\route-geometry.json"
$trip = Get-OptionalValue $itineraryInput.Value "trip"
if ($null -eq $trip) { throw "data/itinerary.json 缺少 trip 元数据" }
$outputFileName = Get-SafeOutputFileName -RequestedName $OutputName -Trip $trip -BuildProfile $Profile
$outputPath = [System.IO.Path]::Combine($outputDirectory, $outputFileName)

if ($Profile -eq "Share") {
  $itinerary = ConvertTo-ScriptSafeObjectJson (Select-ItineraryRuntime $itineraryInput.Value) "Share itinerary projection"
  $poiCache = ConvertTo-ScriptSafeObjectJson (Select-PoiCacheRuntime $poiInput.Value) "Share POI projection"
  $routeCache = ConvertTo-ScriptSafeObjectJson (Select-RouteCacheRuntime $routeInput.Value) "Share route projection"
  $routeGeometry = ConvertTo-ScriptSafeObjectJson (Select-GeometryRuntime $geometryInput.Value) "Share geometry projection"
}
else {
  $itinerary = ConvertTo-ScriptSafeJson $itineraryInput.Raw "data/itinerary.json"
  $poiCache = ConvertTo-ScriptSafeJson $poiInput.Raw "data/poi-cache.json"
  $routeCache = ConvertTo-ScriptSafeJson $routeInput.Raw "data/route-cache.json"
  $routeGeometry = ConvertTo-ScriptSafeJson $geometryInput.Raw "data/route-geometry.json"
}

$styleBlock = "<style>`r`n$styles`r`n</style>"
$configBlock = "<script>`r`n$config`r`n</script>"
$embeddedDataBlock = @"
<script>
window.ROADBOOK_EMBEDDED_DATA = Object.freeze({
  buildProfile: "$Profile",
  itinerary: $itinerary,
  poiCache: $poiCache,
  routeCache: $routeCache,
  routeGeometry: $routeGeometry
});
</script>
"@
$appBlock = "<script>`r`n$app`r`n</script>"

$html = Replace-ExactlyOnce $html '<link\b(?=[^>]*\brel\s*=\s*["'']stylesheet["''])(?=[^>]*\bhref\s*=\s*["'']styles\.css["''])[^>]*>' $styleBlock "styles.css 引用"
$html = Replace-ExactlyOnce $html '<script\b(?=[^>]*\bsrc\s*=\s*["'']config\.js["''])[^>]*>\s*</script>' $configBlock "config.js 引用"
$html = Replace-ExactlyOnce $html '<script\b(?=[^>]*\bsrc\s*=\s*["'']app\.js["''])[^>]*>\s*</script>' "$embeddedDataBlock`r`n    $appBlock" "app.js 引用"

foreach ($pattern in @('<link\b[^>]*\bhref\s*=\s*["'']styles\.css["'']', '<script\b[^>]*\bsrc\s*=\s*["''](?:config|app)\.js["'']')) {
  if ([regex]::IsMatch($html, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) { throw "生成结果仍包含本地样式或脚本引用：$pattern" }
}
if (-not $html.Contains("window.ROADBOOK_EMBEDDED_DATA = Object.freeze({")) { throw "生成结果缺少 Embedded Data" }

$null = [System.IO.Directory]::CreateDirectory($outputDirectory)
$temporaryPath = "$outputPath.tmp.$([guid]::NewGuid().ToString('N'))"
try {
  [System.IO.File]::WriteAllText($temporaryPath, $html, $utf8NoBom)
  if ([System.IO.File]::Exists($outputPath)) {
    $backupPath = "$outputPath.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
    [System.IO.File]::Replace($temporaryPath, $outputPath, $backupPath, $true)
  }
  else { [System.IO.File]::Move($temporaryPath, $outputPath) }
}
finally {
  if ([System.IO.File]::Exists($temporaryPath)) { [System.IO.File]::Delete($temporaryPath) }
}

$outputFile = [System.IO.FileInfo]::new($outputPath)
$sizeMiB = [Math]::Round($outputFile.Length / 1MB, 2)
Write-Output "BUILD_COMPLETE"
Write-Output "Profile: $Profile"
Write-Output "File: $outputPath"
Write-Output "Bytes: $($outputFile.Length) ($sizeMiB MiB)"
