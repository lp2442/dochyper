$ErrorActionPreference = "Stop"
$paths = @(
  "/api/v1/news",
  "/api/v1/smart-wallets",
  "/api/v1/meme-signals",
  "/api/v1/ai-signals",
  "/api/v1/usage"
)

foreach ($path in $paths) {
  $temporary = Join-Path $env:TEMP ("ghypurr-boundary-" + [guid]::NewGuid().ToString("N") + ".json")
  try {
    $status = & curl.exe `
      --silent `
      --show-error `
      --output $temporary `
      --write-out "%{http_code}" `
      "https://ghypurr.com$path"
    $body = Get-Content -LiteralPath $temporary -Raw
    if ($status -ne "401" -or $body -notmatch "invalid_api_key") {
      throw "Expected the unauthenticated boundary to return 401 invalid_api_key for $path; received $status."
    }
    Write-Host "$status $path"
  } finally {
    Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
  }
}

Write-Host "Public API authentication-boundary smoke test passed."
