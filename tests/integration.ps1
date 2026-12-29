param([switch]$Browser)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $PSScriptRoot ('.runtime-' + [guid]::NewGuid().ToString('N'))
$password = 'Local-Test-Organizer-Only-27'
$process = $null
$smtpJob = $null
$script:smtpPort = 0
$script:checks = 0
$script:session = New-Object Microsoft.PowerShell.Commands.WebRequestSession

function Assert($condition, [string]$message) {
    if (-not $condition) { throw "FAIL: $message" }
    $script:checks++
    Write-Host "PASS: $message"
}
function Free-Port {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $listener.Stop()
    return $port
}
$port = Free-Port
$script:base = "http://127.0.0.1:$port"

function Start-App {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = 'dotnet'
    $info.Arguments = '"' + (Join-Path $root 'bin\Debug\net9.0\PatchParty.dll') + '" --urls ' + $script:base
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.EnvironmentVariables['PATCHPARTY_DATA_DIR'] = $data
    $info.EnvironmentVariables['PATCHPARTY_ORGANIZER_PASSWORD'] = $password
    $info.EnvironmentVariables['PATCHPARTY_TIMEZONE'] = 'India Standard Time'
    $info.EnvironmentVariables['PATCHPARTY_SEED_DATA'] = 'false'
    $info.EnvironmentVariables['WEBSITE_SITE_NAME'] = ''
    $info.EnvironmentVariables['PATCHPARTY_SMTP_HOST'] = $(if ($script:smtpPort) { '127.0.0.1' } else { '' })
    $info.EnvironmentVariables['PATCHPARTY_SMTP_PORT'] = "$script:smtpPort"
    $info.EnvironmentVariables['PATCHPARTY_SMTP_TLS'] = 'false'
    $info.EnvironmentVariables['PATCHPARTY_SMTP_USER'] = ''
    $info.EnvironmentVariables['PATCHPARTY_SMTP_PASSWORD'] = ''
    $info.EnvironmentVariables['PATCHPARTY_MAIL_FROM'] = $(if ($script:smtpPort) { 'quiz@example.test' } else { '' })
    $info.EnvironmentVariables['PATCHPARTY_MANAGER_EMAIL'] = $(if ($script:smtpPort) { 'manager@example.test' } else { '' })
    $info.EnvironmentVariables['Logging__LogLevel__Default'] = 'Warning'
    $script:process = New-Object System.Diagnostics.Process
    $script:process.StartInfo = $info
    [void]$script:process.Start()
    $script:stdout = $script:process.StandardOutput.ReadToEndAsync()
    $script:stderr = $script:process.StandardError.ReadToEndAsync()
    for ($i = 0; $i -lt 100; $i++) {
        try {
            $health = Invoke-RestMethod "$script:base/health"
            if ($health.status -eq 'ready') { return }
        } catch { Start-Sleep -Milliseconds 150 }
        if ($script:process.HasExited) { throw ('Server exited: ' + $script:stderr.GetAwaiter().GetResult()) }
    }
    throw 'Test server did not become ready.'
}
function Stop-App {
    if ($script:process -and -not $script:process.HasExited) {
        $script:process.Kill()
        $script:process.WaitForExit()
    }
}
function Request([string]$path, $body = $null, [switch]$NoHeader) {
    $parameters = @{
        Uri = "$script:base$path"; UseBasicParsing = $true
        WebSession = $script:session
    }
    if ($null -ne $body) {
        $parameters.Method = 'POST'
        $parameters.ContentType = 'application/json'
        $parameters.Body = ConvertTo-Json -InputObject $body -Depth 20 -Compress
        if (-not $NoHeader) { $parameters.Headers = @{ 'X-PatchParty' = '1' } }
    }
    Invoke-WebRequest @parameters
}
function Api([string]$path, $body = $null) {
    $response = Request $path $body
    return ($response.Content | ConvertFrom-Json)
}
function Expect-Status([int]$status, [string]$path, $body = $null, [switch]$NoHeader) {
    try { $null = Request $path $body -NoHeader:$NoHeader; throw "Expected HTTP $status for $path" }
    catch {
        if (-not $_.Exception.Response) { throw }
        Assert ([int]$_.Exception.Response.StatusCode -eq $status) "$path returns HTTP $status"
    }
}
function Correct-Answers($questionList) {
    $answers = @{}
    foreach ($question in $questionList) {
        $source = $script:bank | Where-Object { $_.id -eq $question.id }
        $correctText = $source.options[$source.answer]
        $answers[$question.id] = [array]::IndexOf([object[]]$question.options, [object]$correctText)
    }
    return $answers
}

try {
    if (-not (Test-Path (Join-Path $root 'bin\Debug\net9.0\PatchParty.dll'))) {
        throw 'Run dotnet build before running tests.'
    }
    $script:bank = Get-Content (Join-Path $root 'questions.json') -Raw | ConvertFrom-Json
    & (Join-Path $PSScriptRoot 'question-bank.ps1')
    Start-App
    $landingResponse = Request '/'
    Assert ($landingResponse.StatusCode -eq 200 -and $landingResponse.Content.Contains('Big patch energy.')) 'Landing page is served'
    Assert ($landingResponse.Headers['Content-Security-Policy'] -match "frame-ancestors 'none'") 'Browser security headers are present'
    $first = Api '/api/round'
    Assert ($first.questions.Count -eq 10 -and $first.totalMembers -eq 27) 'Shared round has 10 questions for 27 members'
    Assert (-not ($first.questions[0].PSObject.Properties.Name -contains 'answer')) 'Public questions do not disclose the answer key'
    Expect-Status 401 '/api/admin'
    Expect-Status 401 '/api/admin/report/not-a-round'
    Expect-Status 403 '/api/login' @{ password = $password } -NoHeader
    Expect-Status 401 '/api/login' @{ password = 'not-the-password' }
    $null = Api '/api/login' @{ password = $password }
    $dashboard = Api '/api/admin'
    Assert ($dashboard.roster.Count -eq 27) 'Organizer can access all 27 private invites'
    $members = @($dashboard.roster | ForEach-Object { @{ id = $_.id; name = $_.name } })
    $members[0].name = '=1+1'
    $null = Api '/api/admin/roster' @{ members = $members }
    Expect-Status 400 '/api/admin/roster' @{ members = @($members[0]) }
    Expect-Status 401 '/api/join' @{ code = 'wrong-code' }
    $joined = Api '/api/join' @{ code = $dashboard.roster[0].code }
    Assert ($joined.name -eq '=1+1' -and $null -eq $joined.result) 'Invite identifies a teammate before submission'
    $practice = Api '/api/practice'
    $expectedPracticeAreas = @(
        'Software Update Management', 'OSD', 'Application Management', 'Core Infrastructure',
        'Endpoint Protection', 'Device Compliance', 'MECM Console', 'Client and Content Management'
    )
    Assert (@($expectedPracticeAreas | Where-Object { $_ -notin $practice.questions.category }).Count -eq 0) 'Practice includes all eight expanded MECM topic areas'
    $practiceAnswers = Correct-Answers $practice.questions
    $practiceResult = Api '/api/practice' @{ answers = $practiceAnswers }
    Assert ($practiceResult.score -eq 10) 'Practice is scored correctly despite shuffled option positions'
    $practiceAnswers[$practice.questions[0].id] = ($practiceAnswers[$practice.questions[0].id] + 1) % 4
    $practiceResult = Api '/api/practice' @{ answers = $practiceAnswers }
    Assert ($practiceResult.score -eq 9) 'An incorrect answer lowers the score'
    Assert ((Api '/api/round').submitted -eq 0) 'Practice never changes team submissions'
    $answers = Correct-Answers $first.questions
    Expect-Status 400 '/api/submit' @{ code = $dashboard.roster[0].code; roundId = $first.id; answers = @{}; elapsedSeconds = 12 }
    $invalid = @{} + $answers
    $invalid[$first.questions[0].id] = 4
    Expect-Status 400 '/api/submit' @{ code = $dashboard.roster[0].code; roundId = $first.id; answers = $invalid; elapsedSeconds = 12 }
    $firstSubmit = @{ code = $dashboard.roster[0].code; roundId = $first.id; answers = $answers; elapsedSeconds = 123 }
    $result = Api '/api/submit' $firstSubmit
    Assert ($result.score -eq 10 -and $result.review.Count -eq 10) 'Server scores a real submission and returns explanations'
    $duplicate = Api '/api/submit' $firstSubmit
    Assert ($duplicate.score -eq 10 -and (Api '/api/round').submitted -eq 1) 'Duplicate submission does not double-count'
    $joined = Api '/api/join' @{ code = $dashboard.roster[0].code }
    Assert ($joined.result.score -eq 10) 'Returning teammate sees their saved result'
    $members[0].name = 'Renamed for next round'
    $rename = Api '/api/admin/roster' @{ members = $members }
    Assert $rename.appliesNextRound 'Renaming after a submission preserves historical identities'
    for ($i = 1; $i -lt 27; $i++) {
        $result = Api '/api/submit' @{ code = $dashboard.roster[$i].code; roundId = $first.id; answers = $answers; elapsedSeconds = 120 + $i }
        if ($result.score -ne 10) { throw "Bad score for teammate $i" }
    }
    $completed = Api '/api/admin'
    Assert ($completed.round.submitted -eq 27) 'All 27 teammates can submit exactly once'
    Assert ($completed.rounds[0].emailStatus -match 'Email not configured') 'Missing email settings are reported honestly'
    Expect-Status 400 '/api/admin/email' @{}
    $csv = (Request "/api/admin/report/$($first.id)").Content
    Assert (($csv -split "`n").Count -ge 271 -and $csv.Contains("Selected answer")) 'CSV includes every recorded answer, not just totals'
    Assert ($csv.Contains("'=1+1")) 'CSV protects names that begin with spreadsheet formulas'
    Stop-App
    $script:smtpPort = Free-Port
    $smtpJob = Start-Job -FilePath (Join-Path $PSScriptRoot 'fake-smtp.ps1') -ArgumentList $script:smtpPort, $data
    for ($i = 0; $i -lt 100 -and -not (Test-Path (Join-Path $data 'smtp-ready.txt')); $i++) {
        Start-Sleep -Milliseconds 150
    }
    if (-not (Test-Path (Join-Path $data 'smtp-ready.txt'))) { throw 'Test SMTP server did not start.' }
    Start-App
    $null = Api '/api/login' @{ password = $password }
    for ($i = 0; $i -lt 100; $i++) {
        $emailRound = (Api '/api/admin').rounds[0]
        if ($emailRound.emailSentAt) { break }
        Start-Sleep -Milliseconds 150
    }
    Assert ($null -ne $emailRound.emailSentAt -and $emailRound.emailStatus -eq 'Emailed to manager') 'Completed round automatically sends its manager email'
    $mail = Get-Content (Join-Path $data 'smtp-message.txt') -Raw
    Assert ($mail -match 'RCPT TO:<manager@example.test>') 'Report email uses the configured manager recipient'
    Assert ($mail -match 'Content-Type: text/csv' -and $mail -match 'Content-Transfer-Encoding: base64') 'Report email contains the CSV attachment'
    Assert (Test-Path (Join-Path $data "report-$($first.id).csv")) 'A completed-round CSV is also persisted on disk'
    $null = Wait-Job $smtpJob -Timeout 10
    if ($smtpJob.State -ne 'Completed') { throw 'Test SMTP session did not finish.' }
    $null = Receive-Job $smtpJob
    Remove-Job $smtpJob
    $smtpJob = $null
    $script:smtpPort = 0
    Stop-App
    Start-App
    $null = Api '/api/login' @{ password = $password }
    $next = Api '/api/admin/refresh' @{ roundId = $first.id }
    Assert ($next.id -ne $first.id -and $next.submitted -eq 0) 'Organizer refresh creates a new shared round'
    $overlap = @($next.questions.id | Where-Object { $first.questions.id -contains $_ })
    Assert ($overlap.Count -eq 0) 'Refresh replaces all 10 questions without overlap'
    Expect-Status 409 '/api/submit' $firstSubmit
    Expect-Status 409 '/api/admin/refresh' @{ roundId = $first.id }
    $history = Api '/api/admin'
    Assert ($history.rounds.Count -eq 2 -and $history.rounds[1].submitted -eq 27) 'Old submissions survive refresh in the archive'
    $nextJoin = Api '/api/join' @{ code = $dashboard.roster[0].code }
    Assert ($nextJoin.name -eq 'Renamed for next round') 'Updated names appear in the new round'
    $null = Api '/api/logout' @{}
    Expect-Status 401 '/api/admin'
    Expect-Status 401 '/api/admin/refresh' @{ roundId = $next.id }
    Stop-App
    Start-App
    Assert ((Api '/api/round').id -eq $next.id) 'Current round survives a server restart'
    $null = Api '/api/login' @{ password = $password }
    Assert ((Api '/api/admin').rounds[1].submitted -eq 27) 'Archived results survive a server restart'
    Stop-App
    $statePath = Join-Path $data 'state.json'
    $saved = Get-Content $statePath -Raw | ConvertFrom-Json
    $saved.rounds[-1].week = '2000-01-07'
    $saved | ConvertTo-Json -Depth 50 | Set-Content $statePath -Encoding UTF8
    Start-App
    $rolled = Api '/api/round'
    Assert ($rolled.id -ne $next.id -and $rolled.week -ne '2000-01-07') 'An outdated weekly round rotates automatically on startup'
    $null = Api '/api/login' @{ password = $password }
    Assert ((Api '/api/admin').rounds.Count -eq 3) 'Weekly rollover preserves older rounds'
    if ($Browser) {
        & (Join-Path $PSScriptRoot 'browser.ps1') -BaseUrl $script:base -Password $password
        if (-not $?) { throw 'Browser verification failed.' }
    }
    Stop-App
    $cycleFixture = Get-Content $statePath -Raw | ConvertFrom-Json
    $cycleFixture.rounds = @()
    $cycleFixture.usedQuestionIds = @()
    $cycleFixture | ConvertTo-Json -Depth 50 | Set-Content $statePath -Encoding UTF8
    Start-App
    $null = Api '/api/login' @{ password = $password }
    $cycleMember = (Api '/api/admin').roster[0]
    $cycleRound = Api '/api/round'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $allScoresCorrect = $true
    $noEarlyRepeats = $true
    $cycleCount = [int]($script:bank.Count / 10)
    for ($i = 0; $i -lt $cycleCount; $i++) {
        foreach ($question in $cycleRound.questions) {
            if (-not $seen.Add($question.id)) { $noEarlyRepeats = $false }
        }
        $cycleAnswers = Correct-Answers $cycleRound.questions
        $cycleResult = Api '/api/submit' @{
            code = $cycleMember.code; roundId = $cycleRound.id
            answers = $cycleAnswers; elapsedSeconds = 140
        }
        if ($cycleResult.score -ne 10) { $allScoresCorrect = $false }
        if ($i -lt $cycleCount - 1) {
            $cycleRound = Api '/api/admin/refresh' @{ roundId = $cycleRound.id }
        }
    }
    Assert ($seen.Count -eq $script:bank.Count -and $noEarlyRepeats) "All $($script:bank.Count) questions appear over $cycleCount rounds without an early repeat"
    Assert $allScoresCorrect 'Every expanded-bank question is scored correctly across rotated option positions'
    $recycled = Api '/api/admin/refresh' @{ roundId = $cycleRound.id }
    Assert (@($recycled.questions.id | Where-Object { $_ -in $cycleRound.questions.id }).Count -eq 0) 'Bank recycling still replaces every question from the preceding round'
    Assert ((Api '/api/admin').rounds.Count -eq $cycleCount + 1) 'Expanded-bank rotation retains every completed round'
    Write-Host "`nAll $script:checks integration checks passed."
} finally {
    Stop-App
    if ($smtpJob) {
        Stop-Job $smtpJob
        Remove-Job $smtpJob
    }
    if (Test-Path $data) {
        Remove-Item -LiteralPath $data -Recurse -Force
    }
}
