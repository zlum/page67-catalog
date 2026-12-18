# Rebuilds the catalogue from Project Gutenberg's offline RDF catalogue and commits it.
#
#   .\update.ps1          download (only if Gutenberg has a newer file), build, check, commit
#   .\update.ps1 -Push    the same, then git push (GitHub Pages serves it a minute later)
#   .\update.ps1 -NoCommit  build and check only; leaves the changes in the working tree
#
# The generator is the app repository's tools/catalog/build_catalog.py (standard-library Python 3).
# The new files are built in a temporary folder and checked by check_catalog.py (readable by the app,
# not much smaller in total or in any language of 100+ books) before they replace v1/, so a failed or
# suspicious build never touches the repository. Should copying them into v1/ itself fail,
# 'git checkout -- v1' restores the last commit.

param(
    [switch]$Push,
    [switch]$NoCommit,
    [string]$Generator = (Join-Path $PSScriptRoot "..\page67\tools\catalog\build_catalog.py"),
    # Refuse a build whose total, or any language of 100+ books, drops below this share of the current count.
    [double]$MinShare = 0.9
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$url = "https://www.gutenberg.org/cache/epub/feeds/rdf-files.tar.bz2"
$archive = Join-Path $PSScriptRoot "rdf-files.tar.bz2"   # git-ignored; kept for the next run's date check

if (-not (Test-Path $Generator)) { throw "Generator not found: $Generator (pass -Generator <path>)" }
if (git status --porcelain v1) { throw "v1/ has uncommitted changes; commit or discard them first." }
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) { throw "Files are staged for commit; commit or unstage them first so they don't go into the catalogue commit." }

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

$newV1 = Join-Path $build "v1"
& python (Join-Path $PSScriptRoot "check_catalog.py") $newV1 v1 $MinShare.ToString([Globalization.CultureInfo]::InvariantCulture)
if ($LASTEXITCODE -ne 0) {
    throw "The new catalogue failed the checks above; nothing replaced. Build is in $build"
}
$new = Get-Content -Raw (Join-Path $newV1 "index.json") | ConvertFrom-Json

# Copy over the old files first, then delete only the languages the build no longer has.
Copy-Item (Join-Path $newV1 "*") v1 -Force
$built = @(Get-ChildItem $newV1 -Filter "books-*.json" | ForEach-Object Name)
Get-ChildItem v1 -Filter "books-*.json" | Where-Object { $built -notcontains $_.Name } | Remove-Item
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

# Only v1/: even a file staged meanwhile stays out of the catalogue commit.
git commit -q -m "Update the catalogue ($($new.generated))" -- v1
if ($LASTEXITCODE -ne 0) { throw "git commit failed." }
git show --stat --oneline HEAD | Select-Object -First 1 -Last 1

if ($Push) {
    git push
    if ($LASTEXITCODE -ne 0) { throw "git push failed." }
} else {
    Write-Host "Committed locally. Run 'git push' (or .\update.ps1 -Push next time) to publish."
}
