param([Parameter(Mandatory = $true)][string]$SenderEmail)
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'outlook-report-identity.ps1')
$result = @{ status = 'unavailable' }
$temporaryFiles = [Collections.Generic.List[string]]::new()
$outlook = $null
$stage = 'profile'
try {
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $outlook = New-Object -ComObject Outlook.Application
    $session = $outlook.Session
    $account = $null
    foreach ($candidate in $session.Accounts) {
        if ($candidate.SmtpAddress -ieq $SenderEmail) { $account = $candidate; break }
    }
    if (-not $account) {
        $result = @{ status = 'account-unavailable' }
    } elseif ($session.Offline) {
        $result = @{ status = 'offline' }
    } elseif ($null -eq $payload) {
        $result = @{ status = 'ready' }
    } else {
        $stage = 'envelope'
        $reportId = [string]$payload.headers.idempotencyKey
        if ($reportId -notmatch '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' -or
            @($payload.to).Count -ne 1 -or $payload.sender.email -ine $SenderEmail) {
            throw 'Invalid report envelope.'
        }
        $recipient = [string]$payload.to[0].email
        if ([Net.Mail.MailAddress]::new($recipient).Address -ne $recipient) {
            throw 'Invalid recipient.'
        }
        $subject = [string]$payload.subject
        $filter = "[Subject] = '" + $subject.Replace("'", "''") + "'"
        $store = $account.DeliveryStore
        $alreadySubmitted = $false
        $stage = 'duplicate-check'
        foreach ($folderId in @(5, 4)) {
            $folder = $store.GetDefaultFolder($folderId)
            foreach ($item in $folder.Items.Restrict($filter)) {
                if (Test-OutlookReportIdentity $item $reportId $recipient) { $alreadySubmitted = $true; break }
            }
            if ($alreadySubmitted) { break }
        }
        if (-not $alreadySubmitted) {
            $stage = 'draft-check'
            $message = $null
            $drafts = $store.GetDefaultFolder(16)
            foreach ($item in $drafts.Items.Restrict($filter)) {
                if (Test-OutlookReportIdentity $item $reportId $recipient) { $message = $item; break }
            }
            if (-not $message) {
                $stage = 'compose'
                $message = $outlook.CreateItem(0)
                $message.SendUsingAccount = $account
                $message.To = $recipient
                $message.Subject = $subject
                $message.BodyFormat = 2
                $message.HTMLBody = [string]$payload.htmlContent
                $marker = $message.UserProperties.Add('PatchPartyReportId', 1)
                $marker.Value = $reportId
                $private = Join-Path $env:LOCALAPPDATA 'PatchParty'
                [void][IO.Directory]::CreateDirectory($private)
                $stage = 'attachment'
                foreach ($attachment in @($payload.attachment)) {
                    if ($attachment.name -notmatch '^patch-party-results-[a-f0-9]{8}\.csv$') {
                        throw 'Unexpected report attachment.'
                    }
                    $path = Join-Path $private ("outlook-report-" + [guid]::NewGuid().ToString('N') + '.csv')
                    $temporaryFiles.Add($path)
                    [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($attachment.content))
                    $attached = $message.Attachments.Add($path)
                    $attached.DisplayName = [string]$attachment.name
                }
                $stage = 'resolve-recipient'
                if (-not $message.Recipients.ResolveAll()) { throw 'Outlook could not resolve the recipient.' }
                $stage = 'save'
                $null = $message.Save()
            }
            $stage = 'send'
            $null = $message.Send()
        }
        $result = @{ status = 'accepted'; messageId = "outlook:$reportId" }
    }
} catch {
    $result = @{ status = 'outlook-error'; stage = $stage; errorCode = $_.Exception.HResult }
} finally {
    foreach ($path in $temporaryFiles) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
    }
    if ($outlook) { $null = [Runtime.InteropServices.Marshal]::ReleaseComObject($outlook) }
}
[Console]::Out.WriteLine(($result | ConvertTo-Json -Compress))
