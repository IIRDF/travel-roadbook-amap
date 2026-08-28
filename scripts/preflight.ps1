[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$InputMarkdown,

  [Parameter(Mandatory = $true)]
  [string]$OutputDirectory,

  [ValidateSet("New", "Update")]
  [string]$ProjectMode = "New",

  [string]$ConfigPath,

  [ValidateRange(3, 60)]
  [int]$NetworkTimeoutSeconds = 12
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$checks = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

function Add-Check {
  param(
    [string]$Name,
    [bool]$Passed,
    [string]$Detail,
    [string]$Failure
  )

  $checks.Add([pscustomobject]@{
      Name = $Name
      Passed = $Passed
      Detail = $Detail
    })
  if (-not $Passed -and -not [string]::IsNullOrWhiteSpace($Failure)) {
    $failures.Add($Failure)
  }
}

function Resolve-AbsolutePath {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
  if ([System.IO.Path]::IsPathRooted($Path)) {
    return [System.IO.Path]::GetFullPath($Path)
  }
  return [System.IO.Path]::GetFullPath([System.IO.Path]::Combine((Get-Location).Path, $Path))
}

function Test-PlaceholderValue {
  param([string]$Value)
  return (
    [string]::IsNullOrWhiteSpace($Value) -or
    $Value -match '(?i)YOUR_|PLACEHOLDER|REPLACE|请填|替换|示例|EXAMPLE|xxx|^\.+$'
  )
}

function Find-ChromiumBrowser {
  $commands = @("msedge.exe", "chrome.exe", "msedge", "chrome")
  foreach ($command in $commands) {
    $resolved = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($resolved -and [System.IO.File]::Exists($resolved.Source)) { return $resolved.Source }
  }

  $programFiles = [Environment]::GetFolderPath("ProgramFiles")
  $programFilesX86 = [Environment]::GetFolderPath("ProgramFilesX86")
  $localAppData = [Environment]::GetFolderPath("LocalApplicationData")
  $candidates = @(
    [System.IO.Path]::Combine($programFiles, "Microsoft", "Edge", "Application", "msedge.exe"),
    [System.IO.Path]::Combine($programFilesX86, "Microsoft", "Edge", "Application", "msedge.exe"),
    [System.IO.Path]::Combine($programFiles, "Google", "Chrome", "Application", "chrome.exe"),
    [System.IO.Path]::Combine($programFilesX86, "Google", "Chrome", "Application", "chrome.exe"),
    [System.IO.Path]::Combine($localAppData, "Microsoft", "Edge", "Application", "msedge.exe"),
    [System.IO.Path]::Combine($localAppData, "Google", "Chrome", "Application", "chrome.exe")
  )
  return $candidates | Where-Object { [System.IO.File]::Exists($_) } | Select-Object -First 1
}

$inputPath = Resolve-AbsolutePath -Path $InputMarkdown
$outputPath = Resolve-AbsolutePath -Path $OutputDirectory

$inputExists = $inputPath -and [System.IO.File]::Exists($inputPath)
Add-Check -Name "旅行 Markdown" -Passed $inputExists -Detail $(if ($inputExists) { "文件存在" } else { "文件不存在" }) -Failure "INPUT_MARKDOWN_MISSING：指定的旅行计划 Markdown 不存在。"

$markdownText = $null
$lineCount = 0
if ($inputExists) {
  try {
    $bytes = [System.IO.File]::ReadAllBytes($inputPath)
    $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
    $markdownText = $utf8Strict.GetString($bytes)
    $lineCount = [System.Text.RegularExpressions.Regex]::Split($markdownText, "\r\n|\n|\r").Count
    $readable = -not [string]::IsNullOrWhiteSpace($markdownText)
    Add-Check -Name "UTF-8 与非空" -Passed $readable -Detail $(if ($readable) { "$lineCount 行，可按 UTF-8 读取" } else { "文件为空" }) -Failure "INPUT_MARKDOWN_EMPTY：旅行计划为空或无法作为 UTF-8 文本读取。"
  }
  catch {
    Add-Check -Name "UTF-8 与非空" -Passed $false -Detail "UTF-8 解码失败" -Failure "INPUT_MARKDOWN_NOT_UTF8：旅行计划不是有效 UTF-8。"
  }
}

if (-not [string]::IsNullOrWhiteSpace($markdownText)) {
  $dayNumbers = [System.Collections.Generic.HashSet[int]]::new()
  $matches = [System.Text.RegularExpressions.Regex]::Matches(
    $markdownText,
    '(?im)(?:^|\|)\s*(?:#{1,6}\s*)?(?:D(?:ay)?\s*0*(\d+)|第\s*0*(\d+)\s*天)(?=\s|[|｜:：—\-]|$)'
  )
  foreach ($match in $matches) {
    $raw = if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }
    $number = 0
    if ([int]::TryParse($raw, [ref]$number)) { $null = $dayNumbers.Add($number) }
  }
  $multiDay = $dayNumbers.Count -ge 2
  Add-Check -Name "多日结构" -Passed $multiDay -Detail $(if ($multiDay) { "识别到 $($dayNumbers.Count) 个不同天序" } else { "未识别到至少两个不同天序" }) -Failure "SOURCE_NOT_FINAL：当前文件还不是可用于 Roadbook 转换的完整多日旅行计划。"
}

$powerShellReady = $PSVersionTable.PSVersion.Major -ge 5
Add-Check -Name "PowerShell" -Passed $powerShellReady -Detail $PSVersionTable.PSVersion.ToString() -Failure "POWERSHELL_UNAVAILABLE：需要 PowerShell 5.1 或更高版本。"

$dotNetReady = $null -ne [Environment]::Version
Add-Check -Name ".NET" -Passed $dotNetReady -Detail $(if ($dotNetReady) { [Environment]::Version.ToString() } else { "不可用" }) -Failure "DOTNET_UNAVAILABLE：需要可用的 .NET 运行时。"

$browserPath = Find-ChromiumBrowser
$browserReady = -not [string]::IsNullOrWhiteSpace($browserPath)
$browserName = if ($browserReady) { [System.IO.Path]::GetFileName($browserPath) } else { "未找到" }
Add-Check -Name "Chromium 浏览器" -Passed $browserReady -Detail $browserName -Failure "CHROMIUM_UNAVAILABLE：需要 Microsoft Edge 或 Google Chrome 自动采集真实 Driving geometry。"

$resolvedConfigPath = Resolve-AbsolutePath -Path $ConfigPath
if (-not $resolvedConfigPath) {
  $candidate = [System.IO.Path]::Combine((Get-Location).Path, "config.js")
  if ([System.IO.File]::Exists($candidate)) { $resolvedConfigPath = $candidate }
}

$configReady = $false
$configSource = "未提供"
if ($resolvedConfigPath -and [System.IO.File]::Exists($resolvedConfigPath)) {
  try {
    $configText = [System.IO.File]::ReadAllText($resolvedConfigPath, [System.Text.Encoding]::UTF8)
    $keyMatch = [regex]::Match($configText, 'jsApiKey\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
    $securityMatch = [regex]::Match($configText, 'securityJsCode\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
    $configReady = $keyMatch.Success -and $securityMatch.Success -and
      -not (Test-PlaceholderValue $keyMatch.Groups[1].Value) -and
      -not (Test-PlaceholderValue $securityMatch.Groups[1].Value)
    $configSource = "config.js（值已隐藏）"
  }
  catch {
    $configReady = $false
    $configSource = "config.js 无法读取"
  }
}
elseif (-not (Test-PlaceholderValue $env:AMAP_JS_API_KEY) -and -not (Test-PlaceholderValue $env:AMAP_JS_SECURITY_CODE)) {
  $configReady = $true
  $configSource = "环境变量（值已隐藏）"
}
Add-Check -Name "高德 JS API 配置" -Passed $configReady -Detail $configSource -Failure "AMAP_JS_CONFIG_MISSING：需要 Web端（JS API）Key 与 securityJsCode；不得使用占位值。"

$networkReady = $false
$networkDetail = "不可访问"
try {
  $handler = [System.Net.Http.HttpClientHandler]::new()
  $handler.AllowAutoRedirect = $true
  $client = [System.Net.Http.HttpClient]::new($handler)
  $client.Timeout = [TimeSpan]::FromSeconds($NetworkTimeoutSeconds)
  try {
    $response = $client.GetAsync("https://webapi.amap.com/").GetAwaiter().GetResult()
    $networkReady = $null -ne $response
    $networkDetail = if ($networkReady) { "webapi.amap.com 可达" } else { "无 HTTP 响应" }
    if ($response) { $response.Dispose() }
  }
  finally {
    $client.Dispose()
    $handler.Dispose()
  }
}
catch {
  $networkDetail = "webapi.amap.com 连接失败"
}
Add-Check -Name "高德 JS API 网络" -Passed $networkReady -Detail $networkDetail -Failure "AMAP_JS_NETWORK_UNAVAILABLE：当前环境无法访问 webapi.amap.com。"

$targetReady = $true
$targetDetail = "目标目录尚不存在"
if ([System.IO.Directory]::Exists($outputPath)) {
  $children = @(Get-ChildItem -LiteralPath $outputPath -Force -ErrorAction Stop)
  if ($ProjectMode -eq "New") {
    $targetReady = $children.Count -eq 0
    $targetDetail = if ($targetReady) { "现有空目录，可新建" } else { "现有目录非空" }
  }
  else {
    $marker = [System.IO.Path]::Combine($outputPath, ".roadbook-project.json")
    $targetReady = [System.IO.File]::Exists($marker)
    $targetDetail = if ($targetReady) { "已识别 Roadbook 项目，可更新" } else { "缺少 Roadbook 项目标记" }
  }
}
elseif ($ProjectMode -eq "Update") {
  $targetReady = $false
  $targetDetail = "更新目标不存在"
}
Add-Check -Name "目标目录" -Passed $targetReady -Detail $targetDetail -Failure $(if ($ProjectMode -eq "Update") { "TARGET_NOT_ROADBOOK：更新模式只允许已由本 Skill 创建的 Roadbook 项目。" } else { "TARGET_NOT_EMPTY：新建模式不会覆盖非空目录，请选择其他路径或明确使用更新模式。" })

if ($failures.Count -gt 0) {
  Write-Output "PRECHECK_FAILED"
  Write-Output ""
  Write-Output "缺失或不满足："
  foreach ($failure in $failures) { Write-Output "- $failure" }
  Write-Output ""
  Write-Output "没有创建或修改任何 Roadbook 文件。"
  exit 2
}

Write-Output "PRECHECK_PASSED"
Write-Output ""
foreach ($check in $checks) {
  Write-Output ("{0,-24} {1}  {2}" -f $check.Name, "✓", $check.Detail)
}
Write-Output "MCP capability preflight  需由 Agent 层另行确认四项能力与轻量查询"
Write-Output "Source lines             $lineCount"
Write-Output "Project mode             $ProjectMode"
