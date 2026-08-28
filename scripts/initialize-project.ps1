[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$InputMarkdown,

  [Parameter(Mandatory = $true)]
  [string]$OutputDirectory,

  [ValidateSet("New", "Update")]
  [string]$ProjectMode = "New",

  [string]$ConfigPath,

  [Parameter(Mandatory = $true)]
  [switch]$McpCapabilitiesPassed,

  [Parameter(Mandatory = $true)]
  [switch]$LocalPreflightPassed
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

if (-not $McpCapabilitiesPassed -or -not $LocalPreflightPassed) {
  Write-Output "INITIALIZATION_BLOCKED_PRECHECK"
  Write-Output "Phase 0A 与 Phase 0B 必须都通过后才能写入 Roadbook 项目。"
  exit 2
}

$skillRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, ".."))
$templateRoot = [System.IO.Path]::Combine($skillRoot, "assets", "template")
$sourcePath = [System.IO.Path]::GetFullPath($InputMarkdown)
$targetRoot = [System.IO.Path]::GetFullPath($OutputDirectory)
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Test-PlaceholderValue {
  param([string]$Value)
  return [string]::IsNullOrWhiteSpace($Value) -or $Value -match '(?i)YOUR_|PLACEHOLDER|REPLACE|请填|替换|示例|EXAMPLE|xxx'
}

if (-not [System.IO.File]::Exists($sourcePath)) { throw "INPUT_MARKDOWN_MISSING：$sourcePath" }
if (-not [System.IO.Directory]::Exists($templateRoot)) { throw "Skill template 不存在：$templateRoot" }

$templateFiles = @(
  "index.html",
  "styles.css",
  "app.js",
  "serve.ps1",
  "build-single.ps1",
  "config.example.js",
  ".gitignore"
)
foreach ($relativePath in $templateFiles) {
  if (-not [System.IO.File]::Exists([System.IO.Path]::Combine($templateRoot, $relativePath))) {
    throw "Skill template 缺少：$relativePath"
  }
}

$targetExists = [System.IO.Directory]::Exists($targetRoot)
if ($ProjectMode -eq "New" -and $targetExists) {
  $existing = @(Get-ChildItem -LiteralPath $targetRoot -Force)
  if ($existing.Count -gt 0) { throw "TARGET_NOT_EMPTY：新建模式不会覆盖非空目录。" }
}
if ($ProjectMode -eq "Update") {
  $markerPath = [System.IO.Path]::Combine($targetRoot, ".roadbook-project.json")
  if (-not $targetExists -or -not [System.IO.File]::Exists($markerPath)) {
    throw "TARGET_NOT_ROADBOOK：更新模式只允许本 Skill 创建的项目。"
  }
}

$configSourcePath = $null
if (-not [string]::IsNullOrWhiteSpace($ConfigPath)) {
  $configSourcePath = [System.IO.Path]::GetFullPath($ConfigPath)
  if (-not [System.IO.File]::Exists($configSourcePath)) { throw "指定的 config.js 不存在。" }
  $configText = [System.IO.File]::ReadAllText($configSourcePath, [System.Text.Encoding]::UTF8)
  $keyMatch = [regex]::Match($configText, 'jsApiKey\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
  $securityMatch = [regex]::Match($configText, 'securityJsCode\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
  if (
    -not $keyMatch.Success -or
    -not $securityMatch.Success -or
    (Test-PlaceholderValue $keyMatch.Groups[1].Value) -or
    (Test-PlaceholderValue $securityMatch.Groups[1].Value)
  ) {
    throw "AMAP_JS_CONFIG_MISSING：指定的 config.js 缺少有效 Web端 Key 或 securityJsCode。"
  }
}

$configFromEnvironment = $false
if (-not $configSourcePath) {
  if ([string]::IsNullOrWhiteSpace($env:AMAP_JS_API_KEY) -or [string]::IsNullOrWhiteSpace($env:AMAP_JS_SECURITY_CODE)) {
    if ($ProjectMode -ne "Update" -or -not [System.IO.File]::Exists([System.IO.Path]::Combine($targetRoot, "config.js"))) {
      throw "AMAP_JS_CONFIG_MISSING：没有可复制的 config.js，也没有完整环境变量。"
    }
  }
  else {
    if ((Test-PlaceholderValue $env:AMAP_JS_API_KEY) -or (Test-PlaceholderValue $env:AMAP_JS_SECURITY_CODE)) {
      throw "AMAP_JS_CONFIG_MISSING：环境变量仍是占位值。"
    }
    $configFromEnvironment = $true
  }
}

$sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToUpperInvariant()
$sourceText = [System.IO.File]::ReadAllText($sourcePath, [System.Text.Encoding]::UTF8)
$sourceLineCount = [System.Text.RegularExpressions.Regex]::Split($sourceText, "\r\n|\n|\r").Count
$sourceFileName = [System.IO.Path]::GetFileName($sourcePath)

if ($ProjectMode -eq "Update") {
  $existingSourcePath = [System.IO.Path]::Combine($targetRoot, "input", $sourceFileName)
  if ([System.IO.File]::Exists($existingSourcePath)) {
    $existingHash = (Get-FileHash -LiteralPath $existingSourcePath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($existingHash -ne $sourceHash -and $existingSourcePath -ne $sourcePath) {
      throw "SOURCE_CONFLICT：目标项目已有同名但内容不同的 Markdown；请先明确哪一份是唯一事实来源。"
    }
  }
}

# 所有只读检查至此结束；以下是本脚本第一次写入。
$null = [System.IO.Directory]::CreateDirectory($targetRoot)
$inputDirectory = [System.IO.Path]::Combine($targetRoot, "input")
$dataDirectory = [System.IO.Path]::Combine($targetRoot, "data")
$null = [System.IO.Directory]::CreateDirectory($inputDirectory)
$null = [System.IO.Directory]::CreateDirectory($dataDirectory)

if ($ProjectMode -eq "Update") {
  $backupRoot = [System.IO.Path]::Combine(
    $targetRoot,
    ".roadbook-backup",
    (Get-Date -Format "yyyyMMdd-HHmmss")
  )
  $null = [System.IO.Directory]::CreateDirectory($backupRoot)
  foreach ($relativePath in $templateFiles) {
    $existingTemplateFile = [System.IO.Path]::Combine($targetRoot, $relativePath)
    if ([System.IO.File]::Exists($existingTemplateFile)) {
      [System.IO.File]::Copy($existingTemplateFile, [System.IO.Path]::Combine($backupRoot, $relativePath), $true)
    }
  }
}

foreach ($relativePath in $templateFiles) {
  [System.IO.File]::Copy(
    [System.IO.Path]::Combine($templateRoot, $relativePath),
    [System.IO.Path]::Combine($targetRoot, $relativePath),
    $true
  )
}

$targetSourcePath = [System.IO.Path]::Combine($inputDirectory, $sourceFileName)
if ($targetSourcePath -ne $sourcePath) {
  [System.IO.File]::Copy($sourcePath, $targetSourcePath, $true)
}

$targetConfigPath = [System.IO.Path]::Combine($targetRoot, "config.js")
if ($configSourcePath) {
  [System.IO.File]::Copy($configSourcePath, $targetConfigPath, $true)
}
elseif ($configFromEnvironment) {
  $jsApiKeyJson = $env:AMAP_JS_API_KEY | ConvertTo-Json -Compress
  $securityCodeJson = $env:AMAP_JS_SECURITY_CODE | ConvertTo-Json -Compress
  $configText = @"
window.ROADBOOK_CONFIG = Object.freeze({
  amap: Object.freeze({
    jsApiKey: $jsApiKeyJson,
    securityJsCode: $securityCodeJson,
    version: "2.0",
  }),
});
"@
  [System.IO.File]::WriteAllText($targetConfigPath, $configText, $utf8NoBom)
}

$marker = [ordered]@{
  schemaVersion = 1
  generator = "travel-roadbook-amap"
  templateVersion = 1
  createdAt = (Get-Date).ToUniversalTime().ToString("o")
  source = [ordered]@{
    path = "input/$sourceFileName"
    fingerprintAlgorithm = "SHA-256"
    fingerprint = $sourceHash
    lineCount = $sourceLineCount
    role = "single_source_of_truth"
  }
}
$markerJson = $marker | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText(
  [System.IO.Path]::Combine($targetRoot, ".roadbook-project.json"),
  "$markerJson`n",
  $utf8NoBom
)

Write-Output "PROJECT_INITIALIZED"
Write-Output "Project: $targetRoot"
Write-Output "Source: input/$sourceFileName ($sourceLineCount lines, SHA-256 recorded)"
Write-Output "Config: ready (values hidden)"
Write-Output "Next: parse the Markdown into auditable data/*.json; do not alter the source plan."
