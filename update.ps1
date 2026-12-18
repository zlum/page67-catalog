# Rebuilds the catalogue from Project Gutenberg's offline RDF catalogue and commits it.
#
#   .\update.ps1          download (only if Gutenberg has a newer file), build, check, commit
#   .\update.ps1 -Push    the same, then git push (GitHub Pages serves it a minute later)
#   .\update.ps1 -NoCommit  build and check only; leaves the changes in the working tree
#
# The generator is the app repository's tools/catalog/build_catalog.py (standard-library Python 3).
# The new files are built in a temporary folder and checked before they replace v1/, so a failed or
# suspicious build never leaves the repository half-updated.

param(
    [switch]$Push,
    [switch]$NoCommit,
    [string]$Generator = (Join-Path $PSScriptRoot "..\page67\tools\catalog\build_catalog.py"),
    # Refuse a build whose total book count drops below this share of the current one.
    [double]$MinShare = 0.9
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$url = "https://www.gutenberg.org/cache/epub/feeds/rdf-files.tar.bz2"
$archive = Join-Path $PSScriptRoot "rdf-files.tar.bz2"   # git-ignored; kept for the next run's date check

if (-not (Test-Path $Generator)) { throw "Generator not found: $Generator (pass -Generator <path>)" }
if (git status --porcelain v1) { throw "v1/ has uncommitted changes; commit or discard them first." }

Write-Host "Downloading $url (skipped if not newer than the local copy)..."
$curlArgs = @("-fsSL", "--retry", "3", "-o", "$archive.part", $url)
if (Test-Path $archive) { $curlArgs = @("-z", $archive) + $curlArgs }
& curl.exe @curlArgs
if ($LASTEXITCODE -ne 0) { throw "Download failed (curl exit $LASTEXITCODE)." }
if ((Test-Path "$archive.part") -and (Get-Item "$archive.part").Length -gt 0) {
    Move-Item -Force "$archive.part" $archive
} else {
    Remove-Item -ErrorAction SilentlyContinue "$archive.part"
    Write-Host "Gutenberg's catalogue is not newer than the local copy; rebuilding from it anyway."
}

$build = Join-Path ([IO.Path]::GetTempPath()) "page67-catalog-build"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $build
New-Item -ItemType Directory $build | Out-Null

Write-Host "Building..."
& python $Generator $archive $build
if ($LASTEXITCODE -ne 0) { throw "build_catalog.py failed (exit $LASTEXITCODE)." }

$old = Get-Content -Raw v1\index.json | ConvertFrom-Json
$new = Get-Content -Raw (Join-Path $build "v1\index.json") | ConvertFrom-Json
$oldTotal = ($old.languages | Measure-Object count -Sum).Sum
$newTotal = ($new.languages | Measure-Object count -Sum).Sum
$oldEn = ($old.languages | Where-Object code -eq "en").count
$newEn = ($new.languages | Where-Object code -eq "en").count
Write-Host ("Books: {0} -> {1} (English {2} -> {3}), languages {4} -> {5}" -f `
    $oldTotal, $newTotal, $oldEn, $newEn, @($old.languages).Count, @($new.languages).Count)
if ($newTotal -lt $oldTotal * $MinShare -or $newEn -lt $oldEn * $MinShare) {
    throw "The new catalogue is much smaller than the current one; nothing replaced. Build is in $build"
}

Get-ChildItem v1 -Filter "books-*.json" | Remove-Item
Copy-Item (Join-Path $build "v1\*") v1
Remove-Item -Recurse -Force $build

git add -A v1
$changed = git diff --cached --name-only v1
if (-not ($changed | Where-Object { $_ -ne "v1/index.json" })) {
    # Only the build date moved: the books are the same, so there is nothing worth publishing.
    git reset -q v1
    git checkout -q -- v1
    Write-Host "No book changes since the last update; nothing to commit."
    exit 0
}

if ($NoCommit) {
    git reset -q v1
    Write-Host "Built and checked; changes left uncommitted in v1/."
    git diff --stat v1 | Select-Object -Last 1
    exit 0
}

git commit -q -m "Update the catalogue ($($new.generated))"
if ($LASTEXITCODE -ne 0) { throw "git commit failed." }
git show --stat --oneline HEAD | Select-Object -First 1 -Last 1

if ($Push) {
    git push
    if ($LASTEXITCODE -ne 0) { throw "git push failed." }
} else {
    Write-Host "Committed locally. Run 'git push' (or .\update.ps1 -Push next time) to publish."
}
