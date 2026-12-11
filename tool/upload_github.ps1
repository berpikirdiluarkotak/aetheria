param(
    [Parameter(Mandatory = $false)]
    [string]$RepoUrl,
    [string]$Tag = "v1.0.0"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git tidak ditemukan di PATH."
}

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    $RepoUrl = Read-Host "Masukkan URL repository GitHub Anda (contoh: https://github.com/username/aetheria.git)"
}

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    throw "URL repository GitHub wajib diisi."
}

$RepoUrl = $RepoUrl.Trim()

if (-not (Test-Path (Join-Path $Root ".git"))) {
    git init -b main
}

$existingName = (git config user.name 2>$null)
$existingEmail = (git config user.email 2>$null)
if ([string]::IsNullOrWhiteSpace($existingName)) {
    git config user.name "Aetheria Builder"
}
if ([string]::IsNullOrWhiteSpace($existingEmail)) {
    git config user.email "builder@aetheria.local"
}

git checkout -B main
git add -A

$pending = git status --porcelain
if (-not [string]::IsNullOrWhiteSpace($pending)) {
    git commit -m "Aetheria v1.0.0 multi-platform build ready"
}

$remotes = git remote
if ($remotes -contains "origin") {
    git remote set-url origin $RepoUrl
} else {
    git remote add origin $RepoUrl
}

Write-Output "Mengunggah branch main ke $RepoUrl ..."
git push -u origin main

if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($Tag)) {
    $hasTag = (git tag -l $Tag)
    if ([string]::IsNullOrWhiteSpace($hasTag)) {
        git tag $Tag
    } else {
        git tag -f $Tag
    }
    Write-Output "Memicu build release multi-OS lewat tag $Tag ..."
    git push origin $Tag --force
}

$webBase = $RepoUrl -replace '\.git$', ''
Write-Output ""
Write-Output "Selesai! Pantau proses compile semua device (Android, Windows .exe, Linux .deb, macOS .dmg, iOS .ipa, Web) di:"
Write-Output "$webBase/actions"
Write-Output "Setelah selesai, file installer siap unduh muncul di halaman Artifacts dan:"
Write-Output "$webBase/releases"
