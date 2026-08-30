[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$ProjectRoot,

  [string]$HtmlPath,

  [ValidateSet("Share", "Audit")]
  [string]$Profile
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$root = [System.IO.Path]::GetFullPath($ProjectRoot)
$rootPrefix = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
$errors = [System.Collections.Generic.List[string]]::new()
$detectedProfile = $null
$embeddedObjects = $null

function Get-Value {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $property = $Object.PSObject.Properties[$Name]
  if ($property) { return $property.Value }
  return $null
}

if (-not [System.IO.Directory]::Exists($root)) {
  Write-Output "BUILD_VALIDATION_FAILED"
  Write-Output "- PROJECT_MISSING：项目目录不存在。"
  exit 2
}

$resolvedHtmlPath = $null
if (-not [string]::IsNullOrWhiteSpace($HtmlPath)) {
  $resolvedHtmlPath = if ([System.IO.Path]::IsPathRooted($HtmlPath)) {
    [System.IO.Path]::GetFullPath($HtmlPath)
  } else {
    [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $HtmlPath))
  }
}
else {
  $candidates = @(Get-ChildItem -LiteralPath ([System.IO.Path]::Combine($root, "dist")) -Filter "*.html" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
  if ($candidates.Count -gt 0) { $resolvedHtmlPath = $candidates[0].FullName }
}

if (-not $resolvedHtmlPath -or -not $resolvedHtmlPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or -not [System.IO.File]::Exists($resolvedHtmlPath)) {
  $errors.Add("BUILD_OUTPUT_MISSING：找不到项目内的 dist/*.html。")
}

$html = $null
if ($errors.Count -eq 0) {
  try {
    $bytes = [System.IO.File]::ReadAllBytes($resolvedHtmlPath)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
      $errors.Add("BUILD_ENCODING_INVALID：单文件必须为 UTF-8 no BOM。")
    }
    $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
    $html = $utf8Strict.GetString($bytes)
  }
  catch {
    $errors.Add("BUILD_ENCODING_INVALID：单文件不是有效 UTF-8。")
  }
}

if ($html) {
  $checks = [ordered]@{
    "缺少 HTML doctype" = $html -match '(?is)^\s*<!doctype\s+html>'
    "缺少内联 CSS" = $html -match '(?is)<style\b[^>]*>.*?</style>'
    "缺少 ROADBOOK_CONFIG" = $html.Contains("window.ROADBOOK_CONFIG")
    "缺少 Embedded Data" = $html.Contains("window.ROADBOOK_EMBEDDED_DATA = Object.freeze({")
    "Embedded Data 缺少 itinerary" = $html -match '(?s)ROADBOOK_EMBEDDED_DATA\s*=.*?itinerary\s*:'
    "Embedded Data 缺少 poiCache" = $html -match '(?s)ROADBOOK_EMBEDDED_DATA\s*=.*?poiCache\s*:'
    "Embedded Data 缺少 routeCache" = $html -match '(?s)ROADBOOK_EMBEDDED_DATA\s*=.*?routeCache\s*:'
    "Embedded Data 缺少 routeGeometry" = $html -match '(?s)ROADBOOK_EMBEDDED_DATA\s*=.*?routeGeometry\s*:'
    "缺少 Roadbook 应用逻辑" = $html.Contains("__ROADBOOK_TEST__") -and $html.Contains("RoadbookDev")
  }
  foreach ($entry in $checks.GetEnumerator()) {
    if (-not $entry.Value) { $errors.Add("BUILD_INCOMPLETE：$($entry.Key)。") }
  }

  $forbiddenPatterns = [ordered]@{
    "仍引用 styles.css" = '<link\b[^>]*\bhref\s*=\s*["'']styles\.css["'']'
    "仍引用 app.js/config.js" = '<script\b[^>]*\bsrc\s*=\s*["''](?:app|config)\.js["'']'
    "仍包含站点占位符" = '__SITE_ORIGIN__'
    "仍包含 JS API 占位 Key" = 'YOUR_AMAP_JS_API_KEY|YOUR_AMAP_SECURITY_JS_CODE'
  }
  foreach ($entry in $forbiddenPatterns.GetEnumerator()) {
    if ($html -match $entry.Value) { $errors.Add("STATIC_DEPENDENCY_FOUND：$($entry.Key)。") }
  }

  $embeddedPattern = 'window\.ROADBOOK_EMBEDDED_DATA\s*=\s*Object\.freeze\(\{\s*buildProfile:\s*"(?<profile>Share|Audit)",\s*itinerary:\s*(?<itinerary>.*?),\s*poiCache:\s*(?<poiCache>.*?),\s*routeCache:\s*(?<routeCache>.*?),\s*routeGeometry:\s*(?<routeGeometry>.*?)\s*\}\);\s*</script>'
  $embeddedMatch = [regex]::Match($html, $embeddedPattern, [System.Text.RegularExpressions.RegexOptions]::Singleline)
  if (-not $embeddedMatch.Success) {
    $errors.Add("SHARE_BUILD_PROJECTION_INVALID：无法解析 Embedded Data 或 buildProfile。")
  }
  else {
    $detectedProfile = $embeddedMatch.Groups["profile"].Value
    if (-not [string]::IsNullOrWhiteSpace($Profile) -and $Profile -ne $detectedProfile) {
      $errors.Add("BUILD_PROFILE_MISMATCH：请求验证 $Profile，文件标记为 $detectedProfile。")
    }
    try {
      $embeddedObjects = [pscustomobject]@{
        Itinerary = $embeddedMatch.Groups["itinerary"].Value | ConvertFrom-Json
        PoiCache = $embeddedMatch.Groups["poiCache"].Value | ConvertFrom-Json
        RouteCache = $embeddedMatch.Groups["routeCache"].Value | ConvertFrom-Json
        RouteGeometry = $embeddedMatch.Groups["routeGeometry"].Value | ConvertFrom-Json
      }
    }
    catch {
      $errors.Add("SHARE_BUILD_PROJECTION_INVALID：Embedded Data 不是有效 JSON。")
    }
  }

  if ($embeddedObjects) {
    $itinerary = $embeddedObjects.Itinerary
    $poiCache = $embeddedObjects.PoiCache
    $routeCache = $embeddedObjects.RouteCache
    $routeGeometry = $embeddedObjects.RouteGeometry
    if ($null -eq (Get-Value $itinerary "trip") -or @(Get-Value $itinerary "days").Count -eq 0) {
      $errors.Add("SHARE_BUILD_PROJECTION_INVALID：itinerary 缺少 runtime trip/days。")
    }
    if ([string]::IsNullOrWhiteSpace([string](Get-Value (Get-Value $itinerary "source") "fingerprint"))) {
      $errors.Add("SHARE_BUILD_PROJECTION_INVALID：itinerary.source.fingerprint 缺失，Branch namespace 不稳定。")
    }
    if ($null -eq (Get-Value $poiCache "items") -or $null -eq (Get-Value $routeCache "items")) {
      $errors.Add("SHARE_BUILD_PROJECTION_INVALID：POI/Route runtime items 缺失。")
    }
    $geometryStatistics = Get-Value $routeGeometry "statistics"
    $geometryItems = Get-Value $routeGeometry "items"
    $routeItems = Get-Value $routeCache "items"
    $routeCount = if ($routeItems) { @($routeItems.PSObject.Properties).Count } else { 0 }
    $geometryCount = if ($geometryItems) { @($geometryItems.PSObject.Properties).Count } else { 0 }
    if ((Get-Value $geometryStatistics "complete") -ne $true -or $geometryCount -ne $routeCount) {
      $errors.Add("SHARE_BUILD_PROJECTION_INVALID：geometry 必须完整且与 runtime route key 数量一致。")
    }

    if ($detectedProfile -eq "Share") {
      $embeddedPayload = @(
        $embeddedMatch.Groups["itinerary"].Value,
        $embeddedMatch.Groups["poiCache"].Value,
        $embeddedMatch.Groups["routeCache"].Value,
        $embeddedMatch.Groups["routeGeometry"].Value
      ) -join "`n"
      $auditOnlyProperties = [ordered]@{
        sourceRefs = '"sourceRefs"\s*:'
        candidates = '"candidates"\s*:'
        confirmation = '"confirmation"\s*:'
        manualResolutions = '"manualResolutions"\s*:'
        queryName = '"queryName"\s*:'
        drivingSteps = '"steps"\s*:'
      }
      foreach ($entry in $auditOnlyProperties.GetEnumerator()) {
        if ($embeddedPayload -match $entry.Value) {
          $errors.Add("SHARE_BUILD_PROJECTION_INVALID：Share 仍包含 audit-only 字段 $($entry.Key)。")
        }
      }
    }
  }

  if ([System.Text.Encoding]::UTF8.GetByteCount($html) -lt 100000) {
    $errors.Add("BUILD_TOO_SMALL：单文件体积异常，可能未内联模板或数据。")
  }
}

if ($errors.Count -gt 0) {
  Write-Output "BUILD_VALIDATION_FAILED"
  foreach ($errorMessage in $errors) { Write-Output "- $errorMessage" }
  exit 2
}

$file = [System.IO.FileInfo]::new($resolvedHtmlPath)
Write-Output "BUILD_VALIDATION_PASSED"
Write-Output "Profile: $detectedProfile"
Write-Output "File: $($file.FullName)"
Write-Output "Bytes: $($file.Length)"
Write-Output "Static local dependencies: none"
Write-Output "Embedded data: itinerary, poiCache, routeCache, routeGeometry"
Write-Output "Credentials: embedded for private/local single-file use (values hidden)"
