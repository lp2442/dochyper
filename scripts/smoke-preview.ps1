param(
  [int]$Port = 3333
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$mint = (Resolve-Path (Join-Path $root "node_modules/.bin/mint.cmd")).Path
$stdout = Join-Path $env:TEMP "ghypurr-mint-preview.out.log"
$stderr = Join-Path $env:TEMP "ghypurr-mint-preview.err.log"
Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue

$process = Start-Process `
  -FilePath $mint `
  -ArgumentList @("dev", "--port", "$Port") `
  -WorkingDirectory $root `
  -WindowStyle Hidden `
  -RedirectStandardOutput $stdout `
  -RedirectStandardError $stderr `
  -PassThru

try {
  $base = "http://localhost:$Port"
  $ready = $false
  for ($attempt = 0; $attempt -lt 60; $attempt++) {
    Start-Sleep -Seconds 1
    if ($process.HasExited) { break }
    $status = & curl.exe --silent --output NUL --write-out "%{http_code}" "$base/"
    if ($status -eq "200") {
      $ready = $true
      break
    }
  }
  if (-not $ready) {
    if (Test-Path $stdout) { Get-Content -LiteralPath $stdout -Tail 80 }
    if (Test-Path $stderr) { Get-Content -LiteralPath $stderr -Tail 80 }
    throw "Mintlify preview did not become ready."
  }

  $paths = @(
    "/",
    "/getting-started/quickstart",
    "/guides/smart-money",
    "/guides/copy-trade",
    "/guides/smart-wallet-copy-trading",
    "/developers/overview",
    "/developers/api-keys"
  )
  foreach ($path in $paths) {
    $status = & curl.exe --silent --location --output NUL --write-out "%{http_code}" "$base$path"
    if ([int]$status -ge 400) { throw "Preview returned $status for $path" }
    Write-Host "$status $path"
  }

  Write-Host "Mintlify preview smoke test passed."
} finally {
  if (-not $process.HasExited) {
    Stop-Process -Id $process.Id -Force
  }
  Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {
      $_.Name -eq "node.exe" -and
      $_.CommandLine -like "*$root*" -and
      $_.CommandLine -match "mint"
    } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
