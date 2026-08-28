[CmdletBinding()]
param(
  [string]$OutputName
)

# Keep build output deterministic, private-use ready, and safe to replace atomically.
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
  if (-not [System.IO.File]::Exists($path)) {
    throw "缺少构建输入：$RelativePath"
  }
  return $path
}

function Read-ProjectText {
  param([Parameter(Mandatory = $true)][string]$RelativePath)

  $path = Resolve-RequiredFile -RelativePath $RelativePath
  return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

function ConvertTo-ScriptSafeJson {
  param(
    [Parameter(Mandatory = $true)][string]$Json,
    [Parameter(Mandatory = $true)][string]$SourceName
  )

  try {
    $null = $Json | ConvertFrom-Json
  }
  catch {
    throw "$SourceName 不是有效 JSON：$($_.Exception.Message)"
  }

  # JSON 自身负责引号和反斜杠；这里额外避开 HTML raw-text 结束标记及 JS 行分隔符。
  return $Json.Replace("&", "\u0026").Replace("<", "\u003C").Replace(">", "\u003E").Replace([string][char]0x2028, "\u2028").Replace([string][char]0x2029, "\u2029")
}

function ConvertTo-InlineScript {
  param([Parameter(Mandatory = $true)][string]$Script)

  return [System.Text.RegularExpressions.Regex]::Replace(
    $Script,
    "</script",
    "<\/script",
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
  )
}

function ConvertTo-InlineStyle {
  param([Parameter(Mandatory = $true)][string]$Style)

  return [System.Text.RegularExpressions.Regex]::Replace(
    $Style,
    "</style",
    "<\/style",
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
  )
}

function Replace-ExactlyOnce {
  param(
    [Parameter(Mandatory = $true)][string]$InputText,
    [Parameter(Mandatory = $true)][string]$Pattern,
    [Parameter(Mandatory = $true)][string]$Replacement,
    [Parameter(Mandatory = $true)][string]$Label
  )

  $options = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline
  $regex = [System.Text.RegularExpressions.Regex]::new($Pattern, $options)
  $matches = $regex.Matches($InputText)
  if ($matches.Count -ne 1) {
    throw "index.html 中 $Label 应恰好出现一次，实际为 $($matches.Count) 次"
  }
  $literalReplacement = $Replacement
  $replacementEvaluator = [System.Text.RegularExpressions.MatchEvaluator]{
    param($match)
    return $literalReplacement
  }
  return $regex.Replace($InputText, $replacementEvaluator, 1)
}

function Get-OptionalValue {
  param($Object, [Parameter(Mandatory = $true)][string]$Name)

  if ($null -eq $Object) { return $null }
  $property = $Object.PSObject.Properties[$Name]
  if ($property) { return $property.Value }
  return $null
}

function Get-SafeOutputFileName {
  param(
    [string]$RequestedName,
    [Parameter(Mandatory = $true)]$Trip
  )

  $name = $RequestedName
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "outputFileName") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "shortTitle") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = [string](Get-OptionalValue $Trip "title") }
  if ([string]::IsNullOrWhiteSpace($name)) { $name = "Travel Roadbook" }

  if (-not $name.EndsWith(".html", [System.StringComparison]::OrdinalIgnoreCase)) {
    if ($name -notmatch '(?i)roadbook$') { $name = "$name Roadbook" }
    $name = "$name.html"
  }
  $name = [System.Text.RegularExpressions.Regex]::Replace($name, '[<>:"/\\|?*\x00-\x1F]', '_').Trim(' ', '.')
  if ([string]::IsNullOrWhiteSpace($name) -or $name -eq ".html") {
    throw "无法从 trip 元数据生成安全的输出文件名"
  }
  if ($name.Length -gt 120) {
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($name)
    $name = "$($stem.Substring(0, [Math]::Min(110, $stem.Length)).Trim()).html"
  }
  return $name
}

$html = Read-ProjectText -RelativePath "index.html"
$styles = ConvertTo-InlineStyle -Style (Read-ProjectText -RelativePath "styles.css")
$config = ConvertTo-InlineScript -Script (Read-ProjectText -RelativePath "config.js")
$app = ConvertTo-InlineScript -Script (Read-ProjectText -RelativePath "app.js")

$itineraryRaw = Read-ProjectText -RelativePath "data\itinerary.json"
try {
  $itineraryObject = $itineraryRaw | ConvertFrom-Json
}
catch {
  throw "data/itinerary.json 不是有效 JSON：$($_.Exception.Message)"
}
$trip = Get-OptionalValue $itineraryObject "trip"
if ($null -eq $trip) { throw "data/itinerary.json 缺少 trip 元数据" }
$outputFileName = Get-SafeOutputFileName -RequestedName $OutputName -Trip $trip
$outputPath = [System.IO.Path]::Combine($outputDirectory, $outputFileName)

$itinerary = ConvertTo-ScriptSafeJson -Json $itineraryRaw -SourceName "data/itinerary.json"
$poiCache = ConvertTo-ScriptSafeJson -Json (Read-ProjectText -RelativePath "data\poi-cache.json") -SourceName "data/poi-cache.json"
$routeCache = ConvertTo-ScriptSafeJson -Json (Read-ProjectText -RelativePath "data\route-cache.json") -SourceName "data/route-cache.json"
$routeGeometry = ConvertTo-ScriptSafeJson -Json (Read-ProjectText -RelativePath "data\route-geometry.json") -SourceName "data/route-geometry.json"

$styleBlock = "<style>`r`n$styles`r`n</style>"
$configBlock = "<script>`r`n$config`r`n</script>"
$embeddedDataBlock = @"
<script>
window.ROADBOOK_EMBEDDED_DATA = Object.freeze({
  itinerary: $itinerary,
  poiCache: $poiCache,
  routeCache: $routeCache,
  routeGeometry: $routeGeometry
});
</script>
"@
$appBlock = "<script>`r`n$app`r`n</script>"

$html = Replace-ExactlyOnce -InputText $html -Pattern '<link\b(?=[^>]*\brel\s*=\s*["'']stylesheet["''])(?=[^>]*\bhref\s*=\s*["'']styles\.css["''])[^>]*>' -Replacement $styleBlock -Label "styles.css 引用"
$html = Replace-ExactlyOnce -InputText $html -Pattern '<script\b(?=[^>]*\bsrc\s*=\s*["'']config\.js["''])[^>]*>\s*</script>' -Replacement $configBlock -Label "config.js 引用"
$html = Replace-ExactlyOnce -InputText $html -Pattern '<script\b(?=[^>]*\bsrc\s*=\s*["'']app\.js["''])[^>]*>\s*</script>' -Replacement "$embeddedDataBlock`r`n    $appBlock" -Label "app.js 引用"

$forbiddenReferences = @(
  '<link\b[^>]*\bhref\s*=\s*["'']styles\.css["'']',
  '<script\b[^>]*\bsrc\s*=\s*["''](?:config|app)\.js["'']'
)
foreach ($pattern in $forbiddenReferences) {
  if ([System.Text.RegularExpressions.Regex]::IsMatch($html, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
    throw "生成结果仍包含本地样式或脚本引用：$pattern"
  }
}
if (-not $html.Contains("window.ROADBOOK_EMBEDDED_DATA = Object.freeze({")) {
  throw "生成结果缺少 Embedded Data"
}

$null = [System.IO.Directory]::CreateDirectory($outputDirectory)
$temporaryPath = "$outputPath.tmp.$([System.Guid]::NewGuid().ToString('N'))"
try {
  [System.IO.File]::WriteAllText($temporaryPath, $html, $utf8NoBom)
  if ([System.IO.File]::Exists($outputPath)) {
    $backupPath = "$outputPath.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
    [System.IO.File]::Replace($temporaryPath, $outputPath, $backupPath, $true)
  }
  else {
    [System.IO.File]::Move($temporaryPath, $outputPath)
  }
}
finally {
  if ([System.IO.File]::Exists($temporaryPath)) { [System.IO.File]::Delete($temporaryPath) }
}

$outputFile = [System.IO.FileInfo]::new($outputPath)
$sizeMiB = [Math]::Round($outputFile.Length / 1MB, 2)
Write-Host "已生成：$outputPath"
Write-Host "大小：$($outputFile.Length) bytes ($sizeMiB MiB)"
