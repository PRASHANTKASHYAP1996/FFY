<#
.SYNOPSIS
  Build a correctly configured, signed Friendify release AAB.

.DESCRIPTION
  `flutter build appbundle --release` succeeds even when none of the required
  --dart-define values are supplied. The result is a signed artifact in which
  voice calling cannot initialise and every legal/support link is dead. This
  script makes that failure impossible by refusing to build until the required
  release configuration is present and well formed, and by verifying afterwards
  that the configuration actually landed in the artifact.

  Secret handling: the Agora App ID is read into memory and passed to the build.
  It is never echoed, logged or written to disk. The Agora App Certificate,
  Razorpay keys and all other server credentials are server-side only and are
  never passed to the client.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\build-release-aab.ps1
#>
[CmdletBinding()]
param(
    # Agora App ID (public client identifier). Defaults to AGORA_APP_ID in
    # functions/.env, which is the same value the deployed backend uses.
    [string]$AgoraAppId,

    [string]$PrivacyUrl = 'https://friendify-ef682.web.app/legal/privacy-policy.html',
    [string]$TermsUrl   = 'https://friendify-ef682.web.app/legal/terms-of-service.html',
    [string]$RefundUrl  = 'https://friendify-ef682.web.app/legal/refund-cancellation-policy.html',
    [string]$SupportUrl = 'https://friendify-ef682.web.app/legal/support-and-account-deletion.html',

    # Optional. The app treats a valid support URL as sufficient, so this stays
    # empty unless a real mailbox exists. Never invent one.
    [string]$SupportEmail = '',

    # 'release' or 'auto'. Release builds must attest with Play Integrity.
    [ValidateSet('release', 'auto')]
    [string]$AppCheckMode = 'release',

    # Razorpay top-up stays OFF unless explicitly requested.
    [switch]$EnableRazorpayTopup,
    # Closed-test builds: new accounts start with the Rs 200 testing balance.
    # Leave off for the public launch (new accounts start at 0).
    [switch]$TestStartingCredits,
    # Lets listeners request withdrawals in the release build.
    [switch]$EnableWithdrawals,

    [switch]$SkipUrlReachability,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $repoRoot

$problems = New-Object System.Collections.Generic.List[string]

function Add-Problem([string]$Message) { $problems.Add($Message) | Out-Null }

Write-Host ''
Write-Host '== Friendify release configuration gate ==' -ForegroundColor Cyan

# ---------------------------------------------------------------- Agora App ID
if ([string]::IsNullOrWhiteSpace($AgoraAppId)) {
    $envPath = Join-Path $repoRoot 'functions\.env'
    if (Test-Path $envPath) {
        foreach ($line in Get-Content $envPath) {
            if ($line -match '^\s*AGORA_APP_ID\s*=\s*(.+?)\s*$') {
                $AgoraAppId = $Matches[1].Trim().Trim('"').Trim("'")
                break
            }
        }
    }
}

if ([string]::IsNullOrWhiteSpace($AgoraAppId)) {
    Add-Problem 'Agora App ID is missing. Pass -AgoraAppId or set AGORA_APP_ID in functions/.env. Without it release builds cannot place calls.'
}
elseif ($AgoraAppId -notmatch '^[0-9a-fA-F]{32}$') {
    Add-Problem 'Agora App ID is not a 32-character hex value (placeholder or malformed). The value itself is not shown.'
}
else {
    $sha = [System.BitConverter]::ToString(
        [System.Security.Cryptography.SHA256]::Create().ComputeHash(
            [System.Text.Encoding]::UTF8.GetBytes($AgoraAppId))).Replace('-', '').ToLower()
    Write-Host ("  Agora App ID      : present, 32-hex, sha256[:16]={0}" -f $sha.Substring(0, 16)) -ForegroundColor Green
}

# ------------------------------------------------------------------- Legal URLs
$urlChecks = @(
    @{ Name = 'FRIENDIFY_PRIVACY_URL'; Value = $PrivacyUrl },
    @{ Name = 'FRIENDIFY_TERMS_URL';   Value = $TermsUrl },
    @{ Name = 'FRIENDIFY_REFUND_URL';  Value = $RefundUrl },
    @{ Name = 'FRIENDIFY_SUPPORT_URL'; Value = $SupportUrl }
)

foreach ($check in $urlChecks) {
    $value = $check.Value
    if ([string]::IsNullOrWhiteSpace($value)) {
        Add-Problem ("{0} is empty." -f $check.Name)
        continue
    }
    if ($value -notmatch '^https://[^/\s]+/') {
        Add-Problem ("{0} must be an absolute https:// URL (got a non-https or malformed value)." -f $check.Name)
        continue
    }
    if ($SkipUrlReachability) {
        Write-Host ("  {0,-22}: {1} (reachability skipped)" -f $check.Name, $value)
        continue
    }
    try {
        $response = Invoke-WebRequest -Uri $value -Method Head -TimeoutSec 25 -UseBasicParsing
        if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 400) {
            Write-Host ("  {0,-22}: HTTP {1}  {2}" -f $check.Name, $response.StatusCode, $value) -ForegroundColor Green
        }
        else {
            Add-Problem ("{0} returned HTTP {1}: {2}" -f $check.Name, $response.StatusCode, $value)
        }
    }
    catch {
        Add-Problem ("{0} is not reachable: {1}" -f $check.Name, $value)
    }
}

if (-not [string]::IsNullOrWhiteSpace($SupportEmail)) {
    if ($SupportEmail -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
        Add-Problem 'FRIENDIFY_SUPPORT_EMAIL is set but is not a valid address. Leave it empty rather than inventing one.'
    }
}

# ------------------------------------------------------------------ Feature flags
$razorpayTopup = 'false'
if ($EnableRazorpayTopup) { $razorpayTopup = 'true' }
$startingCredits = '0'
if ($TestStartingCredits) { $startingCredits = '200' }
$withdrawals = 'false'
if ($EnableWithdrawals) { $withdrawals = 'true' }
Write-Host "Starting balance: Rs $startingCredits; withdrawals: $withdrawals"
Write-Host ("  Razorpay top-up   : {0}" -f $razorpayTopup) -ForegroundColor Green
Write-Host ("  App Check mode    : {0}" -f $AppCheckMode) -ForegroundColor Green

# ------------------------------------------------------------------- Signing
$keyProps = Join-Path $repoRoot 'android\key.properties'
if (-not (Test-Path $keyProps)) {
    Add-Problem 'android/key.properties is missing. The release build would be unsigned.'
}
else {
    foreach ($required in @('storeFile', 'storePassword', 'keyAlias', 'keyPassword')) {
        $hit = Select-String -Path $keyProps -Pattern ("^\s*{0}\s*=\s*\S" -f $required) -Quiet
        if (-not $hit) { Add-Problem ("android/key.properties has no value for '{0}'." -f $required) }
    }
}

if ($problems.Count -gt 0) {
    Write-Host ''
    Write-Host 'Release configuration is incomplete. Build refused:' -ForegroundColor Red
    foreach ($p in $problems) { Write-Host ("  - {0}" -f $p) -ForegroundColor Red }
    Write-Host ''
    exit 1
}

Write-Host '  All required release configuration present.' -ForegroundColor Green

# ------------------------------------------------------------- Analyse and test
Write-Host ''
Write-Host '== Static analysis ==' -ForegroundColor Cyan
flutter analyze
if ($LASTEXITCODE -ne 0) { Write-Host 'flutter analyze failed.' -ForegroundColor Red; exit 1 }

if (-not $SkipTests) {
    Write-Host ''
    Write-Host '== Unit tests ==' -ForegroundColor Cyan
    flutter test
    if ($LASTEXITCODE -ne 0) { Write-Host 'flutter test failed.' -ForegroundColor Red; exit 1 }
}

# ------------------------------------------------------------------------ Build
Write-Host ''
Write-Host '== Building signed release AAB ==' -ForegroundColor Cyan

$defineArgs = @(
    "--dart-define=FRIENDIFY_AGORA_APP_ID=$AgoraAppId",
    "--dart-define=FRIENDIFY_APP_CHECK_MODE=$AppCheckMode",
    "--dart-define=FRIENDIFY_RAZORPAY_TOPUP=$razorpayTopup",
    "--dart-define=FRIENDIFY_STARTING_CREDITS=$startingCredits",
    "--dart-define=FRIENDIFY_WITHDRAWALS=$withdrawals",
    "--dart-define=FRIENDIFY_PRIVACY_URL=$PrivacyUrl",
    "--dart-define=FRIENDIFY_TERMS_URL=$TermsUrl",
    "--dart-define=FRIENDIFY_REFUND_URL=$RefundUrl",
    "--dart-define=FRIENDIFY_SUPPORT_URL=$SupportUrl"
)
if (-not [string]::IsNullOrWhiteSpace($SupportEmail)) {
    $defineArgs += "--dart-define=FRIENDIFY_SUPPORT_EMAIL=$SupportEmail"
}

# Note: the Agora App ID is inside $defineArgs and is deliberately not echoed.
flutter build appbundle --release @defineArgs
if ($LASTEXITCODE -ne 0) { Write-Host 'Release build failed.' -ForegroundColor Red; exit 1 }

$aab = Join-Path $repoRoot 'build\app\outputs\bundle\release\app-release.aab'
if (-not (Test-Path $aab)) { Write-Host 'Build reported success but no AAB was produced.' -ForegroundColor Red; exit 1 }

# ----------------------------------------------------------- Verify the artifact
Write-Host ''
Write-Host '== Verifying built artifact ==' -ForegroundColor Cyan

$agoraSha = [System.BitConverter]::ToString(
    [System.Security.Cryptography.SHA256]::Create().ComputeHash(
        [System.Text.Encoding]::UTF8.GetBytes($AgoraAppId))).Replace('-', '').ToLower()

python (Join-Path $PSScriptRoot 'verify_release_aab.py') $aab `
    --expect-package 'com.powerx.friendify' `
    --expect-url $PrivacyUrl `
    --expect-url $TermsUrl `
    --expect-url $RefundUrl `
    --expect-url $SupportUrl `
    --agora-id-sha256 $agoraSha
if ($LASTEXITCODE -ne 0) { Write-Host 'Artifact verification failed.' -ForegroundColor Red; exit 1 }

$hash = (Get-FileHash -Path $aab -Algorithm SHA256).Hash.ToLower()
$size = (Get-Item $aab).Length
Write-Host ''
Write-Host 'Release AAB ready:' -ForegroundColor Green
Write-Host ("  path   : {0}" -f $aab)
Write-Host ("  size   : {0} bytes" -f $size)
Write-Host ("  sha256 : {0}" -f $hash)
Write-Host ''
