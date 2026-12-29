param(
    [Parameter(Mandatory = $true)][string]$DenoPath,
    [string]$CredentialPath = (Join-Path $env:LOCALAPPDATA 'PatchParty\brevo.credential.xml'),
    [string]$ServiceCredentialPath = (Join-Path $env:LOCALAPPDATA 'PatchParty\results-service.credential.xml'),
    [string]$StatusPath = (Join-Path $env:LOCALAPPDATA 'PatchParty\results-email-status.json'),
    [ValidateSet('Brevo', 'Outlook')][string]$Transport = 'Brevo',
    [string]$SenderEmail,
    [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
$status = 'configuration-error'
try {
    $service = Import-Clixml -LiteralPath $ServiceCredentialPath
    if ($service -isnot [pscredential]) {
        throw 'Encrypted credentials are required.'
    }
    $serviceUrl = $service.UserName.TrimEnd('/')
    if ($serviceUrl -notmatch '^https://[a-z0-9]{20}\.supabase\.co$') {
        throw 'Invalid private service URL.'
    }
    $inputData = @{
        checkOnly = [bool]$CheckOnly
        options = @{
            serviceUrl = $serviceUrl
            serviceKey = $service.GetNetworkCredential().Password
        }
    }
    $allowed = ([uri]$serviceUrl).Host + ':443'
    $permissions = @("--allow-net=$allowed")
    if ($Transport -eq 'Outlook') {
        if (-not $SenderEmail -or [Net.Mail.MailAddress]::new($SenderEmail).Address -ne $SenderEmail) {
            throw 'A configured Outlook sender account is required.'
        }
        $inputData.options.senderEmail = $SenderEmail
        $inputData.powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $inputData.outlookScript = Join-Path $PSScriptRoot 'send-outlook-email.ps1'
        $worker = Join-Path $PSScriptRoot 'outlook-results-worker.ts'
        $permissions += "--allow-run=$($inputData.powerShellPath)"
    } else {
        $mail = Import-Clixml -LiteralPath $CredentialPath
        if ($mail -isnot [pscredential]) { throw 'An encrypted Brevo credential is required.' }
        $inputData.options.senderEmail = $mail.UserName.Trim()
        $inputData.options.emailKey = $mail.GetNetworkCredential().Password
        $worker = Join-Path $PSScriptRoot 'local-results-worker.ts'
        $permissions = @("--allow-net=api.brevo.com:443,$allowed")
    }
    $payload = $inputData | ConvertTo-Json -Depth 4 -Compress
    $output = $payload | & $DenoPath run --quiet @permissions $worker 2>$null
    $workerExit = $LASTEXITCODE
    $result = ($output -join "`n") | ConvertFrom-Json
    if ($result.status -match '^[a-z-]{1,60}$') { $status = $result.status }
    if ($workerExit -ne 0 -and $status -in @('ready', 'idle', 'sent')) { $status = 'dispatch-error' }
} catch {
    $status = 'configuration-error'
} finally {
    $payload = $null
    $inputData = $null
    $mail = $null
    $service = $null
}
$record = @{
    checkedAt = [DateTimeOffset]::UtcNow.ToString('o')
    status = $status
    checkOnly = [bool]$CheckOnly
    transport = $Transport
} | ConvertTo-Json
[IO.File]::WriteAllText($StatusPath, $record, [Text.UTF8Encoding]::new($false))
Write-Output "Results email worker: $status"
if ($status -notin @('ready', 'idle', 'sent')) { exit 1 }
