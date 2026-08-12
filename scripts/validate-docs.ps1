param(
  [switch]$CheckExternalLinks
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$errors = [System.Collections.Generic.List[string]]::new()

function Add-ValidationError([string]$Message) {
  $errors.Add($Message)
}

function Read-Json([string]$Path) {
  try {
    return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
  } catch {
    Add-ValidationError "Invalid JSON: $Path ($($_.Exception.Message))"
    return $null
  }
}

function Relative-Path([string]$Path) {
  return $Path.Substring($root.Length).TrimStart([char[]]@("\", "/"))
}

$configPath = Join-Path $root "docs.json"
$openApiPath = Join-Path $root "openapi/ghypurr-v1.json"
$config = Read-Json $configPath
$openApi = Read-Json $openApiPath

if ($config) {
  foreach ($required in @("theme", "name", "colors", "navigation")) {
    if (-not $config.PSObject.Properties.Name.Contains($required)) {
      Add-ValidationError "docs.json is missing required property: $required"
    }
  }
  if ($config.api.playground.display -ne "simple") {
    Add-ValidationError "API playground must remain simple (non-interactive)."
  }
  if ($config.api.playground.proxy -ne $false) {
    Add-ValidationError "API playground proxy must remain disabled."
  }
  if ($config.seo.metatags.canonical -ne "https://docs.ghypurr.com") {
    Add-ValidationError "Canonical URL must be https://docs.ghypurr.com."
  }
}

if ($openApi) {
  if ($openApi.openapi -ne "3.1.0") {
    Add-ValidationError "OpenAPI version must be 3.1.0."
  }
  $expectedPaths = @(
    "/api/v1/news",
    "/api/v1/smart-wallets",
    "/api/v1/meme-signals",
    "/api/v1/ai-signals",
    "/api/v1/usage"
  )
  $actualPaths = @($openApi.paths.PSObject.Properties.Name)
  foreach ($path in $expectedPaths) {
    if ($path -notin $actualPaths) {
      Add-ValidationError "OpenAPI is missing public path: $path"
    }
  }
  foreach ($path in $actualPaths) {
    if ($path -notin $expectedPaths) {
      Add-ValidationError "OpenAPI exposes an unapproved path: $path"
    }
    $operations = @($openApi.paths.$path.PSObject.Properties.Name)
    if ($operations.Count -ne 1 -or $operations[0] -ne "get") {
      Add-ValidationError "Only GET may be documented for $path."
    }
  }

  $refs = [regex]::Matches(
    (Get-Content -LiteralPath $openApiPath -Raw),
    '"\$ref"\s*:\s*"#/(.*?)"'
  )
  foreach ($match in $refs) {
    $cursor = $openApi
    foreach ($part in ($match.Groups[1].Value -split "/")) {
      $decoded = $part.Replace("~1", "/").Replace("~0", "~")
      $property = $cursor.PSObject.Properties[$decoded]
      if (-not $property) {
        Add-ValidationError "Unresolved OpenAPI reference: #/$($match.Groups[1].Value)"
        break
      }
      $cursor = $property.Value
    }
  }
}

$pageFiles = Get-ChildItem -LiteralPath $root -Recurse -File -Filter *.mdx |
  Where-Object { $_.FullName -notmatch '[\\/](node_modules|\.git|\.mintlify|\.cache)([\\/]|$)' }
$pageSlugs = @{}
foreach ($file in $pageFiles) {
  $relative = (Relative-Path $file.FullName).Replace("\", "/")
  $pageSlugs[$relative.Substring(0, $relative.Length - 4)] = $true
}

function Collect-NavigationPages($Node) {
  $result = [System.Collections.Generic.List[string]]::new()
  if ($null -eq $Node) { return $result }
  if ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
    foreach ($item in $Node) {
      foreach ($page in (Collect-NavigationPages $item)) { $result.Add($page) }
    }
    return $result
  }
  if ($Node -is [pscustomobject]) {
    foreach ($property in $Node.PSObject.Properties) {
      if ($property.Name -eq "pages") {
        foreach ($item in $property.Value) {
          if ($item -is [string] -and $item -notmatch '^GET ') {
            $result.Add($item)
          } elseif ($item -isnot [string]) {
            foreach ($page in (Collect-NavigationPages $item)) { $result.Add($page) }
          }
        }
      } else {
        foreach ($page in (Collect-NavigationPages $property.Value)) { $result.Add($page) }
      }
    }
  }
  return $result
}

if ($config) {
  $navPages = @(Collect-NavigationPages $config.navigation | Sort-Object -Unique)
  foreach ($page in $navPages) {
    if (-not $pageSlugs.ContainsKey($page)) {
      Add-ValidationError "Navigation references missing page: $page"
    }
  }
  foreach ($page in $pageSlugs.Keys) {
    if ($page -notin $navPages) {
      Add-ValidationError "MDX page is missing from navigation: $page"
    }
  }
}

$allTextFiles = Get-ChildItem -LiteralPath $root -Recurse -File |
  Where-Object {
    $_.FullName -notmatch '[\\/](node_modules|\.git|\.mintlify|\.cache)([\\/]|$)' -and
    $_.Extension -in @(".md", ".mdx", ".json") -and
    $_.Name -ne "package-lock.json"
  }
$allText = ($allTextFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"

$secretPatterns = @(
  '-----BEGIN (?:OPENSSH|RSA|EC|PRIVATE) PRIVATE KEY-----',
  '(?i)\b(?:seed phrase|mnemonic)\s*[:=]\s*\S+',
  '(?i)\b(?:api[_ -]?key|authorization)\s*[:=]\s*(?!YOUR_API_KEY|Bearer YOUR_API_KEY)[A-Za-z0-9_\-]{24,}',
  '(?i)\b0x[a-f0-9]{64}\b'
)
foreach ($pattern in $secretPatterns) {
  if ($allText -match $pattern) {
    Add-ValidationError "Possible secret or private-key material matched: $pattern"
  }
}

$forbiddenPublicTerms = @(
  "KMS",
  "wrapping manifest",
  "tenant runner",
  "private scoring formula",
  "system prompt",
  "broker RSA",
  "vault master key"
)
foreach ($term in $forbiddenPublicTerms) {
  if ($allText -match [regex]::Escape($term)) {
    Add-ValidationError "Proprietary implementation term found in public docs: $term"
  }
}

foreach ($file in $pageFiles) {
  $content = Get-Content -LiteralPath $file.FullName -Raw
  $relative = Relative-Path $file.FullName
  if ($content -notmatch '^---\r?\n[\s\S]*?\r?\n---') {
    Add-ValidationError "Missing MDX frontmatter: $relative"
  }
  $links = [regex]::Matches($content, '\[[^\]]+\]\((/[^)#?]+)')
  foreach ($link in $links) {
    $slug = $link.Groups[1].Value.TrimStart("/")
    if (-not $pageSlugs.ContainsKey($slug)) {
      Add-ValidationError "Broken internal link in ${relative}: /$slug"
    }
  }
}

$unexpectedExtensions = Get-ChildItem -LiteralPath $root -Recurse -File |
  Where-Object {
    $_.FullName -notmatch '[\\/](node_modules|\.git|\.mintlify|\.cache)([\\/]|$)' -and
    $_.Name -ne ".gitignore" -and
    $_.Extension -notin @(".md", ".mdx", ".json", ".png", ".yml", ".yaml", ".ps1")
  }
foreach ($file in $unexpectedExtensions) {
  Add-ValidationError "Unexpected file type in docs-only branch: $(Relative-Path $file.FullName)"
}

if ($CheckExternalLinks) {
  $urls = [regex]::Matches($allText, 'https://ghypurr\.com[A-Za-z0-9/_?&=.-]*') |
    ForEach-Object { $_.Value.TrimEnd(".", ",", ";") } |
    Sort-Object -Unique
  foreach ($url in $urls) {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) { $curl = Get-Command curl -ErrorAction SilentlyContinue }
    if (-not $curl) {
      Add-ValidationError "curl is required for external link validation."
      break
    }
    $sink = if ([System.Environment]::OSVersion.Platform -eq "Win32NT") { "NUL" } else { "/dev/null" }
    $status = & $curl.Source --location --silent --show-error --output $sink --write-out "%{http_code}" --head $url
    if ($LASTEXITCODE -ne 0) {
      Add-ValidationError "External link request failed: $url"
    } elseif ([int]$status -ge 400 -and [int]$status -notin @(401, 403, 405)) {
      Add-ValidationError "External link returned $status`: $url"
    }
  }
}

if ($errors.Count -gt 0) {
  $errors | ForEach-Object { Write-Error $_ }
  exit 1
}

Write-Host "Docs validation passed: $($pageFiles.Count) MDX pages, 5 approved GET endpoints, no secret or proprietary-boundary matches."
