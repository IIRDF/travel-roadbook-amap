[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$ProjectRoot,

  [string]$RouteCachePath = "data\route-cache.json",

  [string]$OutputPath = "data\route-geometry.json",

  [string]$ConfigPath,

  [string]$BrowserPath,

  [ValidateSet("Headless", "HiddenWindow")]
  [string]$BrowserMode = "Headless",

  [ValidateRange(1, 60)]
  [int]$TimeoutMinutes = 15,

  [ValidateRange(0, 10000)]
  [int]$RouteLimit = 0
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$root = [System.IO.Path]::GetFullPath($ProjectRoot)
$rootPrefix = $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
$skillRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, ".."))
$capturePagePath = [System.IO.Path]::Combine($skillRoot, "assets", "geometry-capture.html")
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Get-Value {
  param($Object, [string]$Name)
  if ($null -eq $Object) { return $null }
  $property = $Object.PSObject.Properties[$Name]
  if ($property) { return $property.Value }
  return $null
}

function Resolve-InputPath {
  param([string]$Path)
  if ([System.IO.Path]::IsPathRooted($Path)) { return [System.IO.Path]::GetFullPath($Path) }
  return [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $Path))
}

function Resolve-ProjectOutputPath {
  param([string]$Path)
  $resolved = Resolve-InputPath $Path
  if (-not $resolved.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "OUTPUT_PATH_OUTSIDE_PROJECT：geometry 输出必须位于 ProjectRoot 内。"
  }
  return $resolved
}

function Test-PlaceholderValue {
  param([string]$Value)
  return [string]::IsNullOrWhiteSpace($Value) -or $Value -match '(?i)YOUR_|PLACEHOLDER|REPLACE|请填|替换|示例|EXAMPLE|xxx'
}

function Read-AmapConfig {
  param([string]$RequestedPath)
  $resolvedPath = $null
  if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
    $resolvedPath = Resolve-InputPath $RequestedPath
  }
  else {
    $candidate = [System.IO.Path]::Combine($root, "config.js")
    if ([System.IO.File]::Exists($candidate)) { $resolvedPath = $candidate }
  }

  if ($resolvedPath -and [System.IO.File]::Exists($resolvedPath)) {
    $text = [System.IO.File]::ReadAllText($resolvedPath, [System.Text.Encoding]::UTF8)
    $keyMatch = [regex]::Match($text, 'jsApiKey\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
    $securityMatch = [regex]::Match($text, 'securityJsCode\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
    $versionMatch = [regex]::Match($text, 'version\s*:\s*["'']([^"'']+)["'']', 'IgnoreCase')
    if (-not $keyMatch.Success -or -not $securityMatch.Success -or
        (Test-PlaceholderValue $keyMatch.Groups[1].Value) -or
        (Test-PlaceholderValue $securityMatch.Groups[1].Value)) {
      throw "AMAP_JS_CONFIG_MISSING：config.js 缺少有效 JS API Key 或 securityJsCode。"
    }
    return [ordered]@{
      jsApiKey = $keyMatch.Groups[1].Value
      securityJsCode = $securityMatch.Groups[1].Value
      version = if ($versionMatch.Success) { $versionMatch.Groups[1].Value } else { "2.0" }
    }
  }

  if ((Test-PlaceholderValue $env:AMAP_JS_API_KEY) -or (Test-PlaceholderValue $env:AMAP_JS_SECURITY_CODE)) {
    throw "AMAP_JS_CONFIG_MISSING：没有有效 config.js 或环境变量。"
  }
  return [ordered]@{
    jsApiKey = $env:AMAP_JS_API_KEY
    securityJsCode = $env:AMAP_JS_SECURITY_CODE
    version = "2.0"
  }
}

function Find-ChromiumBrowser {
  param([string]$RequestedPath)
  if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
    $resolved = [System.IO.Path]::GetFullPath($RequestedPath)
    if ([System.IO.File]::Exists($resolved)) { return $resolved }
    throw "CHROMIUM_UNAVAILABLE：指定浏览器不存在。"
  }
  foreach ($command in @("msedge.exe", "chrome.exe", "msedge", "chrome")) {
    $found = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and [System.IO.File]::Exists($found.Source)) { return $found.Source }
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
  $foundPath = $candidates | Where-Object { [System.IO.File]::Exists($_) } | Select-Object -First 1
  if (-not $foundPath) { throw "CHROMIUM_UNAVAILABLE：需要 Microsoft Edge 或 Google Chrome。" }
  return $foundPath
}

function Read-HttpRequest {
  param([System.Net.Sockets.TcpClient]$Client)
  $stream = $Client.GetStream()
  $headerBytes = [System.Collections.Generic.List[byte]]::new()
  $window = [System.Collections.Generic.Queue[byte]]::new()
  while ($true) {
    $value = $stream.ReadByte()
    if ($value -lt 0) { throw "HTTP request 在 header 完成前关闭" }
    $byte = [byte]$value
    $headerBytes.Add($byte)
    $window.Enqueue($byte)
    if ($window.Count -gt 4) { $null = $window.Dequeue() }
    if ($window.Count -eq 4) {
      $tail = $window.ToArray()
      if ($tail[0] -eq 13 -and $tail[1] -eq 10 -and $tail[2] -eq 13 -and $tail[3] -eq 10) { break }
    }
    if ($headerBytes.Count -gt 65536) { throw "HTTP header 过大" }
  }
  $headerText = [System.Text.Encoding]::ASCII.GetString($headerBytes.ToArray())
  $lines = $headerText -split "`r`n"
  $requestParts = $lines[0].Split(' ')
  if ($requestParts.Count -lt 2) { throw "HTTP request line 无效" }
  $headers = @{}
  for ($index = 1; $index -lt $lines.Count; $index += 1) {
    $separator = $lines[$index].IndexOf(':')
    if ($separator -gt 0) {
      $headers[$lines[$index].Substring(0, $separator).Trim().ToLowerInvariant()] = $lines[$index].Substring($separator + 1).Trim()
    }
  }
  $contentLength = 0
  if ($headers.ContainsKey("content-length")) { $contentLength = [int]$headers["content-length"] }
  if ($contentLength -lt 0 -or $contentLength -gt 64MB) { throw "HTTP body 大小无效" }
  $bodyBytes = [byte[]]::new($contentLength)
  $offset = 0
  while ($offset -lt $contentLength) {
    $read = $stream.Read($bodyBytes, $offset, $contentLength - $offset)
    if ($read -le 0) { throw "HTTP body 未完整接收" }
    $offset += $read
  }
  return [pscustomobject]@{
    Method = $requestParts[0].ToUpperInvariant()
    Target = $requestParts[1].Split('?')[0]
    Body = [System.Text.Encoding]::UTF8.GetString($bodyBytes)
    Stream = $stream
  }
}

function Send-HttpResponse {
  param(
    [System.IO.Stream]$Stream,
    [int]$StatusCode,
    [string]$StatusText,
    [string]$ContentType,
    [byte[]]$Body
  )
  $header = "HTTP/1.1 $StatusCode $StatusText`r`nContent-Type: $ContentType`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $headerData = [System.Text.Encoding]::ASCII.GetBytes($header)
  $Stream.Write($headerData, 0, $headerData.Length)
  if ($Body.Length -gt 0) { $Stream.Write($Body, 0, $Body.Length) }
  $Stream.Flush()
}

function Get-TextBytes { param([string]$Text) return [System.Text.Encoding]::UTF8.GetBytes($Text) }

if (-not [System.IO.Directory]::Exists($root)) { throw "PROJECT_MISSING：$root" }
if (-not [System.IO.File]::Exists($capturePagePath)) { throw "Skill 缺少 geometry-capture.html。" }
$routeCacheFile = Resolve-InputPath $RouteCachePath
$outputFile = Resolve-ProjectOutputPath $OutputPath
if (-not [System.IO.File]::Exists($routeCacheFile)) { throw "ROUTE_CACHE_MISSING：$routeCacheFile" }

try {
  $routeCache = [System.IO.File]::ReadAllText($routeCacheFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
}
catch {
  throw "ROUTE_CACHE_INVALID：route-cache.json 不是有效 JSON。"
}
$routeItems = Get-Value $routeCache "items"
if ($null -eq $routeItems) { throw "ROUTE_CACHE_INVALID：items 缺失。" }

$routes = @(
  $routeItems.PSObject.Properties |
    Sort-Object Name |
    ForEach-Object {
      $route = $_.Value
      if ([string](Get-Value $route "mode") -ne "driving") { return }
      $origin = Get-Value $route "origin"
      $destination = Get-Value $route "destination"
      if ([string]::IsNullOrWhiteSpace([string](Get-Value $origin "location")) -or
          [string]::IsNullOrWhiteSpace([string](Get-Value $destination "location"))) {
        throw "DRIVING_ENDPOINT_UNRESOLVED：$($_.Name)"
      }
      [ordered]@{
        routeKey = $_.Name
        segmentId = [string](Get-Value $route "segmentId")
        origin = [ordered]@{
          poiId = [string](Get-Value $origin "poiId")
          location = [string](Get-Value $origin "location")
        }
        destination = [ordered]@{
          poiId = [string](Get-Value $destination "poiId")
          location = [string](Get-Value $destination "location")
        }
        waypoints = @(
          @(Get-Value $route "waypoints") | ForEach-Object {
            [ordered]@{
              poiId = [string](Get-Value $_ "poiId")
              location = [string](Get-Value $_ "location")
            }
          }
        )
      }
    }
)
if ($RouteLimit -gt 0) { $routes = @($routes | Select-Object -First $RouteLimit) }
if ($routes.Count -eq 0) { throw "ROUTE_CACHE_INVALID：没有可采集的 driving route。" }

$config = Read-AmapConfig $ConfigPath
$browserExecutable = Find-ChromiumBrowser $BrowserPath
$captureHtml = [System.IO.File]::ReadAllText($capturePagePath, [System.Text.Encoding]::UTF8)
$bootstrap = [ordered]@{
  config = $config
  schemaVersion = 1
  geometryCacheVersion = 1
  drivingPolicy = "LEAST_TIME"
  maxConcurrentRoutes = 2
  minRouteStartIntervalMs = 850
  retryCount = 2
  routes = $routes
}
$bootstrapJson = $bootstrap | ConvertTo-Json -Depth 20 -Compress

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$browserProcess = $null
$capturedResult = $null
$profileRoot = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "travel-roadbook-amap-geometry-$([Guid]::NewGuid().ToString('N'))")
$null = [System.IO.Directory]::CreateDirectory($profileRoot)

try {
  $listener.Start()
  $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
  $captureUrl = "http://127.0.0.1:$port/"
  $arguments = @(
    "--disable-gpu",
    "--disable-extensions",
    "--disable-default-apps",
    "--no-first-run",
    "--no-default-browser-check",
    "--window-size=1280,900",
    "--user-data-dir=`"$profileRoot`""
  )
  if ($BrowserMode -eq "Headless") { $arguments += "--headless=new" }
  $arguments += $captureUrl
  $browserProcess = Start-Process -FilePath $browserExecutable -ArgumentList $arguments -PassThru -WindowStyle Hidden

  Write-Output "GEOMETRY_CAPTURE_STARTED"
  Write-Output "Browser: $([System.IO.Path]::GetFileName($browserExecutable)) ($BrowserMode)"
  Write-Output "Routes: $($routes.Count); concurrency 2; minimum start interval 850ms"
  Write-Output "AMap configuration: loaded (values hidden)"

  $deadline = [DateTime]::UtcNow.AddMinutes($TimeoutMinutes)
  while ($null -eq $capturedResult) {
    if ([DateTime]::UtcNow -gt $deadline) { throw "GEOMETRY_CAPTURE_TIMEOUT：超过 $TimeoutMinutes 分钟。" }
    if ($browserProcess.HasExited) { throw "GEOMETRY_CAPTURE_BROWSER_EXITED：浏览器在提交结果前退出。" }
    if (-not $listener.Pending()) {
      Start-Sleep -Milliseconds 40
      continue
    }

    $client = $listener.AcceptTcpClient()
    try {
      $client.ReceiveTimeout = 30000
      $client.SendTimeout = 30000
      try {
        $request = Read-HttpRequest $client
      }
      catch {
        # Chromium may open and immediately close speculative loopback sockets.
        # They are not HTTP requests and must not abort the capture transaction.
        if ($_.Exception.Message -like "HTTP request 在 header 完成前关闭*") { continue }
        throw
      }
      if ($request.Method -eq "GET" -and $request.Target -eq "/") {
        Send-HttpResponse $request.Stream 200 "OK" "text/html; charset=utf-8" (Get-TextBytes $captureHtml)
      }
      elseif ($request.Method -eq "GET" -and $request.Target -eq "/bootstrap.json") {
        Send-HttpResponse $request.Stream 200 "OK" "application/json; charset=utf-8" (Get-TextBytes $bootstrapJson)
      }
      elseif ($request.Method -eq "POST" -and $request.Target -eq "/result") {
        try {
          $capturedResult = $request.Body | ConvertFrom-Json
          Send-HttpResponse $request.Stream 200 "OK" "application/json; charset=utf-8" (Get-TextBytes '{"ok":true}')
        }
        catch {
          Send-HttpResponse $request.Stream 400 "Bad Request" "application/json; charset=utf-8" (Get-TextBytes '{"ok":false}')
          throw "GEOMETRY_RESULT_INVALID：浏览器返回的 JSON 无效。"
        }
      }
      else {
        Send-HttpResponse $request.Stream 404 "Not Found" "text/plain; charset=utf-8" ([byte[]]::new(0))
      }
    }
    finally {
      $client.Dispose()
    }
  }

  $fatalError = [string](Get-Value $capturedResult "fatalError")
  if (-not [string]::IsNullOrWhiteSpace($fatalError)) { throw "AMAP_DRIVING_FAILED：$fatalError" }
  $statistics = Get-Value $capturedResult "statistics"
  $missingRouteKeys = @(Get-Value $capturedResult "missingRouteKeys")
  $geometryItems = Get-Value $capturedResult "items"
  $itemCount = if ($geometryItems) { @($geometryItems.PSObject.Properties).Count } else { 0 }
  $complete = (Get-Value $statistics "complete") -eq $true -and
    [int](Get-Value $statistics "expectedDrivingRoutes") -eq $routes.Count -and
    [int](Get-Value $statistics "routesWithGeometry") -eq $routes.Count -and
    $itemCount -eq $routes.Count -and
    $missingRouteKeys.Count -eq 0
  if (-not $complete) {
    Write-Output "BUILD_BLOCKED_GEOMETRY_INCOMPLETE"
    Write-Output "Captured: $itemCount/$($routes.Count)"
    foreach ($missingKey in $missingRouteKeys) { Write-Output "- $missingKey" }
    exit 3
  }

  foreach ($route in $routes) {
    $itemProperty = $geometryItems.PSObject.Properties[[string]$route.routeKey]
    $item = if ($itemProperty) { $itemProperty.Value } else { $null }
    $path = @(Get-Value $item "path")
    if ($null -eq $item -or $path.Count -lt 2 -or [int](Get-Value $item "pointCount") -ne $path.Count) {
      throw "GEOMETRY_RESULT_INVALID：$($route.routeKey) 的 path/pointCount 不合法。"
    }
  }

  $outputDirectory = [System.IO.Path]::GetDirectoryName($outputFile)
  $null = [System.IO.Directory]::CreateDirectory($outputDirectory)
  $outputJson = $capturedResult | ConvertTo-Json -Depth 100
  $temporaryFile = "$outputFile.tmp.$([Guid]::NewGuid().ToString('N'))"
  [System.IO.File]::WriteAllText($temporaryFile, "$outputJson`n", $utf8NoBom)
  try {
    if ([System.IO.File]::Exists($outputFile)) {
      $backupFile = "$outputFile.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
      [System.IO.File]::Replace($temporaryFile, $outputFile, $backupFile, $true)
    }
    else {
      [System.IO.File]::Move($temporaryFile, $outputFile)
    }
  }
  finally {
    if ([System.IO.File]::Exists($temporaryFile)) { [System.IO.File]::Delete($temporaryFile) }
  }

  Write-Output "GEOMETRY_CAPTURE_COMPLETE"
  Write-Output "Geometry: $itemCount/$($routes.Count); missing 0"
  Write-Output "Output: $outputFile"
}
finally {
  try { $listener.Stop() } catch {}
  if ($browserProcess -and -not $browserProcess.HasExited) {
    try { Stop-Process -Id $browserProcess.Id -Force -ErrorAction SilentlyContinue } catch {}
  }
  if ($browserProcess) {
    try { $null = $browserProcess.WaitForExit(3000) } catch {}
  }
  $temporaryRootPrefix = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
  $resolvedProfileRoot = [System.IO.Path]::GetFullPath($profileRoot)
  if ($resolvedProfileRoot.StartsWith($temporaryRootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and
      [System.IO.Directory]::Exists($resolvedProfileRoot)) {
    for ($cleanupAttempt = 1; $cleanupAttempt -le 20; $cleanupAttempt += 1) {
      Remove-Item -LiteralPath $resolvedProfileRoot -Recurse -Force -ErrorAction SilentlyContinue
      if (-not [System.IO.Directory]::Exists($resolvedProfileRoot)) { break }
      Start-Sleep -Milliseconds 250
    }
    if ([System.IO.Directory]::Exists($resolvedProfileRoot)) {
      Write-Warning "临时浏览器 profile 未能完全清理：$resolvedProfileRoot"
    }
  }
}
