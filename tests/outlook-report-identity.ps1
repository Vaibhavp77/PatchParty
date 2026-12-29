$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\outlook-report-identity.ps1')
$round = '11111111-1111-4111-8111-111111111111'
$checks = 0
function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:checks++
    Write-Output "PASS: $Message"
}
function Message([string]$Address, [string]$Type = 'SMTP', [string]$Id = $round) {
    $properties = [pscustomobject]@{ ReportId = $Id }
    $properties | Add-Member ScriptMethod Find { param($Name)
        if ($Name -eq 'PatchPartyReportId' -and $this.ReportId) {
            return [pscustomobject]@{ Value = $this.ReportId }
        }
    }
    $entry = [pscustomobject]@{ Type = $Type; Address = $Address; PrimarySmtpAddress = $Address }
    $entry | Add-Member ScriptMethod GetExchangeUser {
        return [pscustomobject]@{ PrimarySmtpAddress = $this.PrimarySmtpAddress }
    }
    return [pscustomobject]@{
        UserProperties = $properties
        Recipients = @([pscustomobject]@{ Type = 1; AddressEntry = $entry })
    }
}
$same = Message 'organizer@example.com'
Assert (Test-OutlookReportIdentity $same $round 'organizer@example.com') 'The same report and SMTP recipient are a duplicate'
Assert (Test-OutlookReportIdentity $same $round 'ORGANIZER@example.com') 'Recipient comparison is case-insensitive'
Assert (-not (Test-OutlookReportIdentity $same $round 'different@example.com')) 'Sending to another address does not block the organizer copy'
Assert (-not (Test-OutlookReportIdentity $same '22222222-2222-4222-8222-222222222222' 'organizer@example.com')) 'A different round is not a duplicate'
Assert (Test-OutlookReportIdentity (Message 'organizer@example.com' 'EX') $round 'organizer@example.com') 'Exchange recipients use their primary SMTP address'
Assert (-not (Test-OutlookReportIdentity (Message 'different@example.com' 'EX') $round 'organizer@example.com')) 'An Exchange report sent elsewhere is not a duplicate'
Assert (-not (Test-OutlookReportIdentity (Message 'organizer@example.com' 'SMTP' '') $round 'organizer@example.com')) 'Unmarked messages are never mistaken for a report'
$multiple = Message 'organizer@example.com'
$multiple.Recipients += [pscustomobject]@{ Type = 1; AddressEntry = $same.Recipients[0].AddressEntry }
Assert (-not (Test-OutlookReportIdentity $multiple $round 'organizer@example.com')) 'A different recipient envelope is not reused'
$unresolved = Message ''
$failed = $false
try { $null = Test-OutlookReportIdentity $unresolved $round 'organizer@example.com' } catch { $failed = $true }
Assert $failed 'An unreadable existing destination stops sending instead of risking duplicate mail'
Write-Output "All $checks Outlook report identity checks passed."
