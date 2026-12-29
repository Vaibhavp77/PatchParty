param(
    [Parameter(Mandatory = $true)][string]$CredentialPath,
    [string]$ProjectRef = 'xymfdrvutluoeosbkgyi',
    [string]$SupabaseCli = 'supabase'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$credentialFile = (Resolve-Path -LiteralPath $CredentialPath).Path
if ($credentialFile.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Keep the encrypted Brevo credential outside the public repository.'
}
if ($ProjectRef -notmatch '^[a-z0-9]{20}$') { throw 'Invalid Supabase project reference.' }
$credential = Import-Clixml -LiteralPath $credentialFile
if ($credential -isnot [pscredential]) { throw 'The file must contain an encrypted PowerShell credential.' }
$sender = $credential.UserName.Trim()
$address = [Net.Mail.MailAddress]::new($sender)
if ($address.Address -ne $sender) { throw 'Use only the verified sender email address.' }
$apiKey = $credential.GetNetworkCredential().Password
if ($apiKey -notmatch '^[A-Za-z0-9_-]{20,1024}$') { throw 'Invalid Brevo API key format.' }
$headers = @{ 'api-key' = $apiKey }
try {
    $account = Invoke-RestMethod 'https://api.brevo.com/v3/account' -Headers $headers
    $senders = Invoke-RestMethod 'https://api.brevo.com/v3/senders' -Headers $headers
} catch { throw 'Brevo could not verify this API key. Check the account and key.' }
if ($null -ne $account.relay -and -not $account.relay.enabled) {
    throw 'Brevo has not enabled transactional sending for this account yet.'
}
if (-not @($senders.senders | Where-Object { $_.email -ieq $sender -and $_.active }).Count) {
    throw 'Verify the sender email in Brevo before connecting it.'
}

function Run-Supabase([string[]]$CliArguments) {
    & $SupabaseCli @CliArguments --workdir $root
    if ($LASTEXITCODE -ne 0) { throw 'Supabase email setup failed; automatic sending has not been enabled.' }
}
$privateDirectory = Join-Path $env:LOCALAPPDATA 'PatchParty'
[void][IO.Directory]::CreateDirectory($privateDirectory)
$suffix = [guid]::NewGuid().ToString('N')
$envFile = Join-Path $privateDirectory "email-$suffix.env"
$sqlFile = Join-Path $privateDirectory "email-$suffix.sql"
$bytes = New-Object byte[] 32
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
$dispatchToken = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
$functionUrl = "https://$ProjectRef.supabase.co/functions/v1/send-results"
try {
    [IO.File]::WriteAllText($envFile, "BREVO_API_KEY=$apiKey`nRESULTS_SENDER_EMAIL=$sender`nRESULTS_DISPATCH_TOKEN=$dispatchToken`n", [Text.UTF8Encoding]::new($false))
    Run-Supabase @('db', 'query', "--remote=$ProjectRef", '--file', (Join-Path $root 'supabase\setup.sql'), '--yes')
    Run-Supabase @('db', 'query', "--remote=$ProjectRef", '--file', (Join-Path $root 'supabase\email-scheduler.sql'), '--yes')
    Run-Supabase @('secrets', 'set', "--remote=$ProjectRef", '--env-file', $envFile, '--yes')
    Run-Supabase @('functions', 'deploy', 'send-results', "--remote=$ProjectRef", '--no-verify-jwt', '--use-api', '--yes')
    $health = Invoke-WebRequest $functionUrl -Method Post -Headers @{ 'X-Dispatch-Token' = $dispatchToken } -Body '{}' -ContentType 'application/json' -TimeoutSec 120 -UseBasicParsing
    if ($health.StatusCode -ne 200) { throw 'The private email worker is not responsive.' }
    [IO.File]::WriteAllText($sqlFile, "select public.quiz_configure_email_scheduler('$functionUrl', '$dispatchToken'); update quiz_private.email_settings set enabled = true where singleton;", [Text.UTF8Encoding]::new($false))
    Run-Supabase @('db', 'query', "--remote=$ProjectRef", '--file', $sqlFile, '--yes')
    Write-Host 'CONNECTED: Verified Brevo sender, private email worker, and one-minute automatic scheduler.'
    Write-Host 'Open Organizer controls to confirm the recipient. Completed archived rounds are not automatically emailed.'
} finally {
    foreach ($file in @($envFile, $sqlFile)) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    $apiKey = $null
    $dispatchToken = $null
    $credential = $null
}
