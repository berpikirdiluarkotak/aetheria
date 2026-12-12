$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$Version = "1.0.4"
$Dist = Join-Path $Root "dist"
$AndroidDist = Join-Path $Dist "android"
$WinWebDist = Join-Path $Dist "windows-webapp"
$WebDist = Join-Path $Dist "web-pwa"

New-Item -ItemType Directory -Force -Path $AndroidDist, $WinWebDist, $WebDist | Out-Null

# 1. Android APKs & AAB
$ApkMap = @{
    "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"   = "Aetheria-v$Version-android-arm64-v8a.apk"
    "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk" = "Aetheria-v$Version-android-armeabi-v7a.apk"
    "build\app\outputs\flutter-apk\app-x86_64-release.apk"      = "Aetheria-v$Version-android-x86_64.apk"
    "build\app\outputs\flutter-apk\app-release.apk"             = "Aetheria-v$Version-android-universal.apk"
    "build\app\outputs\bundle\release\app-release.aab"          = "Aetheria-v$Version-android-playstore.aab"
}
foreach ($src in $ApkMap.Keys) {
    $fullSrc = Join-Path $Root $src
    if (Test-Path $fullSrc) {
        Copy-Item $fullSrc (Join-Path $AndroidDist $ApkMap[$src]) -Force
    }
}

# 2. Web / PWA Archive
if (Test-Path (Join-Path $Root "build\web\flutter_bootstrap.js")) {
    $WebZip = Join-Path $WebDist "Aetheria-v$Version-web-pwa.zip"
    if (Test-Path $WebZip) { Remove-Item $WebZip -Force }
    Compress-Archive -Path (Join-Path $Root "build\web\*") -DestinationPath $WebZip -Force

    # 3. Standalone Windows WebApp Launcher (compiled native PE x64 via dart compile exe)
    $WinWebExe = Join-Path $WinWebDist "Aetheria-WebApp.exe"
    & "C:\src\flutter\bin\dart.bat" compile exe "tool\serve_localhost.dart" -o $WinWebExe
    if ($LASTEXITCODE -ne 0) {
        throw "dart compile exe failed with exit code $LASTEXITCODE"
    }

    $WinWebAssets = Join-Path $WinWebDist "web"
    if (Test-Path $WinWebAssets) { Remove-Item $WinWebAssets -Recurse -Force }
    Copy-Item (Join-Path $Root "build\web") $WinWebAssets -Recurse -Force

    $WinWebZip = Join-Path $Dist "Aetheria-v$Version-windows-webapp-portable.zip"
    if (Test-Path $WinWebZip) { Remove-Item $WinWebZip -Force }
    Compress-Archive -Path (Join-Path $WinWebDist "*") -DestinationPath $WinWebZip -Force
}

# 4. Native Windows Release (when Visual Studio C++ build exists)
$WinNativeExe = Join-Path $Root "build\windows\x64\runner\Release\aetheria.exe"
if (Test-Path $WinNativeExe) {
    $WinNativeDist = Join-Path $Dist "windows-native"
    New-Item -ItemType Directory -Force -Path $WinNativeDist | Out-Null
    Copy-Item (Join-Path $Root "build\windows\x64\runner\Release\*") $WinNativeDist -Recurse -Force
    $WinNativeZip = Join-Path $Dist "Aetheria-v$Version-windows-x64-native-portable.zip"
    if (Test-Path $WinNativeZip) { Remove-Item $WinNativeZip -Force }
    Compress-Archive -Path (Join-Path $WinNativeDist "*") -DestinationPath $WinNativeZip -Force
    if (Get-Command iscc -ErrorAction SilentlyContinue) {
        & iscc (Join-Path $Root "packaging\windows\aetheria.iss")
    }
}

# 5. SHA-256 Checksums
$ChecksumsPath = Join-Path $Dist "CHECKSUMS-SHA256.txt"
$Lines = @()
Get-ChildItem $Dist -Recurse -File | Where-Object {
    $_.Extension -in @('.apk', '.aab', '.zip', '.exe', '.deb', '.dmg', '.ipa')
} | Sort-Object FullName | ForEach-Object {
    $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $rel = $_.FullName.Substring($Dist.Length + 1).Replace('\', '/')
    $sizeMb = [math]::Round($_.Length / 1MB, 2)
    $Lines += "$hash  $rel  ($sizeMb MB)"
}
$Lines | Set-Content -Path $ChecksumsPath -Encoding UTF8
Write-Output "Packaged artifacts:"
$Lines | ForEach-Object { Write-Output $_ }
