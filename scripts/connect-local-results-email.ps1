param(
    [Parameter(Mandatory = $true)][string]$DenoPath,
    [string]$CredentialPath = (Join-Path $env:LOCALAPPDATA 'PatchParty\brevo.credential.xml'),
    [string]$ProjectRef = 'xymfdrvutluoeosbkgyi',
    [string]$SupabaseCli = 'supabase',
    [ValidateSet('Brevo', 'Outlook')][string]$Transport = 'Brevo',
    [string]$SenderEmail
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ($ProjectRef -notmatch '^[a-z0-9]{20}$') { throw 'Invalid Supabase project reference.' }
$credentialFile = $CredentialPath
if ($Transport -eq 'Brevo') {
    $credentialFile = (Resolve-Path -LiteralPath $CredentialPath).Path
    if ($credentialFile.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Keep encrypted credentials outside the public repository.'
    }
} elseif (-not $SenderEmail -or [Net.Mail.MailAddress]::new($SenderEmail).Address -ne $SenderEmail) {
    throw 'Provide the exact email address of the configured Outlook account.'
}
$DenoPath = (Resolve-Path -LiteralPath $DenoPath).Path
$private = Join-Path $env:LOCALAPPDATA 'PatchParty'
[void][IO.Directory]::CreateDirectory($private)
$tools = Join-Path $private 'tools'
[void][IO.Directory]::CreateDirectory($tools)
$installedDeno = Join-Path $tools 'deno.exe'
if ($DenoPath -ine $installedDeno) {
    if (-not (Test-Path -LiteralPath $installedDeno) -or
        (Get-FileHash -LiteralPath $DenoPath).Hash -ne (Get-FileHash -LiteralPath $installedDeno).Hash) {
        Copy-Item -LiteralPath $DenoPath -Destination $installedDeno
    }
}
$DenoPath = $installedDeno
$serviceFile = Join-Path $private 'results-service.credential.xml'
$worker = Join-Path $PSScriptRoot 'run-results-email.ps1'
$taskName = "PatchParty-Results-$ProjectRef"
$oldTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($oldTask -and -not @($oldTask.Actions | Where-Object { $_.Arguments.Contains($worker) }).Count) {
    throw 'An unrelated scheduled task already uses this name.'
}
try {
    $raw = & $SupabaseCli projects api-keys "--remote=$ProjectRef" --reveal --output json --workdir $root
    if ($LASTEXITCODE -ne 0) { throw 'Could not obtain backend service access.' }
    $keys = ($raw -join "`n") | ConvertFrom-Json
    $serviceKey = @($keys | Where-Object { $_.name -eq 'service_role' })[0].api_key
    if (-not $serviceKey) { throw 'The backend service key is unavailable.' }
    [pscredential]::new("https://$ProjectRef.supabase.co", (ConvertTo-SecureString $serviceKey -AsPlainText -Force)) |
        Export-Clixml -LiteralPath $serviceFile
} finally {
    $raw = $null
    $keys = $null
    $serviceKey = $null
}
& $worker -DenoPath $DenoPath -CredentialPath $credentialFile -ServiceCredentialPath $serviceFile -Transport $Transport -SenderEmail $SenderEmail -CheckOnly
if ($LASTEXITCODE -ne 0) {
    throw 'Sender verification failed. Check the local status file and selected transport. Sending remains unchanged.'
}
& $SupabaseCli db query "--remote=$ProjectRef" --file (Join-Path $root 'supabase\setup.sql') --yes --workdir $root
if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the results queue.' }
$hostPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -DenoPath "{1}" -CredentialPath "{2}" -ServiceCredentialPath "{3}"' -f $worker, $DenoPath, $credentialFile, $serviceFile
$arguments += " -Transport $Transport"
if ($Transport -eq 'Outlook') { $arguments += ' -SenderEmail "' + $SenderEmail + '"' }
$action = New-ScheduledTaskAction -Execute $hostPath -Argument $arguments -WorkingDirectory $root
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$triggers = @(
    (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)),
    (New-ScheduledTaskTrigger -AtLogOn -User $user)
)
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$task = New-ScheduledTask -Action $action -Trigger $triggers -Principal $principal -Settings $settings -Description 'Send private Patch Party results while this user is signed in. Brevo IP restrictions remain enabled.'
$null = Register-ScheduledTask -TaskName $taskName -InputObject $task -Force
$sqlFile = Join-Path $private ("local-email-" + [guid]::NewGuid().ToString('N') + '.sql')
try {
    $sql = @'
begin;
do $$
begin
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'patchparty-results-email';
  end if;
  if not exists (select 1 from quiz_private.email_settings where singleton and recipient is not null) then
    raise exception 'Save the organizer recipient before enabling email.';
  end if;
end;
$$;
update quiz_private.email_settings set enabled = true where singleton;
commit;
'@
    [IO.File]::WriteAllText($sqlFile, $sql, [Text.UTF8Encoding]::new($false))
    & $SupabaseCli db query "--remote=$ProjectRef" --file $sqlFile --yes --workdir $root
    if ($LASTEXITCODE -ne 0) { throw 'Could not enable the private local results sender.' }
} finally {
    if (Test-Path -LiteralPath $sqlFile) { Remove-Item -LiteralPath $sqlFile }
}
Start-ScheduledTask -TaskName $taskName
Write-Output "CONNECTED: $taskName"
Write-Output "Transport: $Transport. Runs every minute while this PC is online and you are signed in."
