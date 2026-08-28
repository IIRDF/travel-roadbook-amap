[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$ProjectRoot,

  [string]$HtmlPath
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$root = [System.IO.Path]::GetFullPath($ProjectRoot)
$rootPrefix = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
$errors = [System.Collections.Generic.List[string]]::new()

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
Write-Output "File: $($file.FullName)"
Write-Output "Bytes: $($file.Length)"
Write-Output "Static local dependencies: none"
Write-Output "Embedded data: itinerary, poiCache, routeCache, routeGeometry"
Write-Output "Credentials: embedded for private/local single-file use (values hidden)"
