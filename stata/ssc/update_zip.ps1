# Build the SSC zip for unicefdata from stata/unicefdata.pkg.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File stata/ssc/update_zip.ps1
#
# Writes stata/ssc/unicefData_<XYZ>.zip (XYZ from the pkg's "v X.Y.Z" line):
# one entry per "f" or "F" line of the pkg, flat (no folders), as SSC expects.
# Stops if a listed file is missing, if two listed files share a name, or if
# stata/ has uncommitted changes (build from a clean checkout of the release
# commit; -AllowDirty overrides this for a trial build).
# .gitignore excludes stata/ssc/*.zip: the zip is not committed.

[CmdletBinding()]
param([switch]$AllowDirty)

$ErrorActionPreference = 'Stop'
$sscDir   = $PSScriptRoot
$stataDir = Split-Path -Parent $sscDir
$pkgFile  = Join-Path $stataDir 'unicefdata.pkg'
$lines    = Get-Content -LiteralPath $pkgFile -Encoding UTF8

# Version from the "v X.Y.Z" line
$vline = $lines | Where-Object { $_ -match '^v\s+\d+\.\d+\.\d+\s*$' } | Select-Object -First 1
if (-not $vline) { throw "No 'v X.Y.Z' line in $pkgFile" }
$parts   = ($vline -replace '^v\s+', '').Trim().Split('.')
$version = $parts -join '.'
$zipFile = Join-Path $sscDir ('unicefData_' + ($parts -join '') + '.zip')

# Clean tree under stata/ (tracked changes and untracked, not ignored, files)
if (-not $AllowDirty) {
    $dirty = & git -C $stataDir status --porcelain -- . 2>$null
    if ($LASTEXITCODE -ne 0) { throw "git status failed in $stataDir" }
    if ($dirty) { throw "stata/ has uncommitted changes; commit them or use -AllowDirty:`n$($dirty -join "`n")" }
}

# Files: both "f" and "F" lines are package files
$files = @($lines | Where-Object { $_ -match '^[fF]\s+\S' } |
           ForEach-Object { ($_ -replace '^[fF]\s+', '').Trim() })
if ($files.Count -eq 0) { throw "No f/F lines in $pkgFile" }

$missing = @($files | Where-Object { -not (Test-Path -LiteralPath (Join-Path $stataDir $_) -PathType Leaf) })
if ($missing.Count -gt 0) { throw "Listed in the pkg but not found:`n$($missing -join "`n")" }

$dups = @($files | ForEach-Object { Split-Path -Leaf $_ } | Group-Object | Where-Object { $_.Count -gt 1 })
if ($dups.Count -gt 0) { throw "Two listed files share a name (the zip is flat): $($dups.Name -join ', ')" }

# Copy flat into a temporary folder, then zip it
$temp = Join-Path ([IO.Path]::GetTempPath()) ('unicefdata_ssc_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    foreach ($f in $files) {
        Copy-Item -LiteralPath (Join-Path $stataDir $f) -Destination (Join-Path $temp (Split-Path -Leaf $f))
    }
    if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force }
    Compress-Archive -Path (Join-Path $temp '*') -DestinationPath $zipFile
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}

# Verify: one flat entry per listed file
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($zipFile)
try {
    $names = @($zip.Entries | ForEach-Object { $_.FullName })
}
finally {
    $zip.Dispose()
}
$nested = @($names | Where-Object { $_ -match '[\\/]' })
if ($names.Count -ne $files.Count -or $nested.Count -gt 0) {
    throw "Zip check failed: $($names.Count) entries for $($files.Count) files; nested: $($nested -join ', ')"
}

$hash = (Get-FileHash -LiteralPath $zipFile -Algorithm SHA256).Hash.ToLower()
Write-Host "unicefdata $version : $($files.Count) files"
Write-Host "Zip: $zipFile"
Write-Host "SHA256: $hash"
