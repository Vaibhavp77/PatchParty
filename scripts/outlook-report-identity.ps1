function Test-OutlookReportIdentity($Message, [string]$ReportId, [string]$Recipient) {
    $marker = $Message.UserProperties.Find('PatchPartyReportId')
    if (-not $marker -or $marker.Value -ne $ReportId -or $Message.Recipients.Count -ne 1) {
        return $false
    }
    foreach ($target in $Message.Recipients) {
        if ($target.Type -ne 1) { return $false }
        $entry = $target.AddressEntry
        $smtp = $null
        if ($entry.Type -eq 'EX') {
            $user = $entry.GetExchangeUser()
            if ($user) { $smtp = $user.PrimarySmtpAddress }
            if (-not $smtp) {
                $smtp = $entry.PropertyAccessor.GetProperty('http://schemas.microsoft.com/mapi/proptag/0x39FE001E')
            }
        } else {
            $smtp = $entry.Address
        }
        if (-not $smtp) { throw 'Could not verify an existing report recipient.' }
        return [string]::Equals($smtp.Trim(), $Recipient.Trim(), [StringComparison]::OrdinalIgnoreCase)
    }
    return $false
}
