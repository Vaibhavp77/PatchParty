param(
    [Parameter(Mandatory = $true)][string]$BaseUrl,
    [Parameter(Mandatory = $true)][string]$Password,
    [string]$ScreenshotDirectory = $env:PATCHPARTY_SCREENSHOT_DIR,
    [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
if (-not (Test-Path $chrome)) { $chrome = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' }
if (-not (Test-Path $chrome)) { throw 'Chrome or Edge is required for browser tests.' }
$profile = Join-Path $PSScriptRoot ('.browser-' + [guid]::NewGuid().ToString('N'))
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$listener.Start()
$debugPort = $listener.LocalEndpoint.Port
$listener.Stop()
$browserProcess = $null
$script:socket = $null
$script:commandId = 0
$script:browserErrors = @()
$script:browserChecks = 0

function Browser-Assert($condition, [string]$message) {
    if (-not $condition) { throw "BROWSER FAIL: $message" }
    $script:browserChecks++
    Write-Host "BROWSER PASS: $message"
}
function Cdp([string]$method, $parameters = @{}) {
    $script:commandId++
    $id = $script:commandId
    $payload = @{ id = $id; method = $method; params = $parameters } | ConvertTo-Json -Depth 50 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
    $timeout = New-Object System.Threading.CancellationTokenSource
    $timeout.CancelAfter(30000)
    try {
        $null = $script:socket.SendAsync([ArraySegment[byte]]::new($bytes), [Net.WebSockets.WebSocketMessageType]::Text, $true, $timeout.Token).GetAwaiter().GetResult()
        do {
            $stream = New-Object IO.MemoryStream
            do {
                $buffer = New-Object byte[] 65536
                $received = $script:socket.ReceiveAsync([ArraySegment[byte]]::new($buffer), $timeout.Token).GetAwaiter().GetResult()
                if ($received.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) { throw 'Browser connection closed.' }
                $stream.Write($buffer, 0, $received.Count)
            } while (-not $received.EndOfMessage)
            $message = [Text.Encoding]::UTF8.GetString($stream.ToArray()) | ConvertFrom-Json
            $stream.Dispose()
            if ($message.method -eq 'Runtime.exceptionThrown') {
                $script:browserErrors += ($message.params.exceptionDetails | ConvertTo-Json -Depth 10 -Compress)
            }
        } while ($message.id -ne $id)
        if ($message.error) { throw ($message.error | ConvertTo-Json -Compress) }
        return $message.result
    } finally { $timeout.Dispose() }
}
function Js([string]$expression) {
    $response = Cdp 'Runtime.evaluate' @{ expression = $expression; returnByValue = $true; awaitPromise = $true; userGesture = $true; replMode = $true }
    if ($response.exceptionDetails) { throw ($response.exceptionDetails | ConvertTo-Json -Depth 20 -Compress) }
    return $response.result.value
}
function Wait-Js([string]$expression, [int]$seconds = 15) {
    $until = [DateTime]::UtcNow.AddSeconds($seconds)
    while ([DateTime]::UtcNow -lt $until) {
        if (Js $expression) { return }
        Start-Sleep -Milliseconds 150
    }
    throw "Browser timed out waiting for: $expression"
}
function Screenshot([string]$name) {
    $capture = Cdp 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $true }
    Browser-Assert ($capture.data.Length -gt 1000) "$name screenshot renders"
    if ($ScreenshotDirectory) {
        [void][IO.Directory]::CreateDirectory($ScreenshotDirectory)
        [IO.File]::WriteAllBytes((Join-Path $ScreenshotDirectory "$name.png"), [Convert]::FromBase64String($capture.data))
    }
}

if ($LibraryOnly) { return }

try {
    $arguments = "--headless=new --disable-gpu --no-first-run --no-default-browser-check --disable-extensions --remote-debugging-address=127.0.0.1 --remote-debugging-port=$debugPort --user-data-dir=`"$profile`" about:blank"
    $browserProcess = Start-Process -FilePath $chrome -ArgumentList $arguments -PassThru
    $targets = $null
    for ($i = 0; $i -lt 100; $i++) {
        try { $targets = Invoke-RestMethod "http://127.0.0.1:$debugPort/json"; break }
        catch { Start-Sleep -Milliseconds 150 }
    }
    if (-not $targets) { throw 'Headless browser did not become ready.' }
    $target = $targets | Where-Object { $_.type -eq 'page' } | Select-Object -First 1
    $script:socket = New-Object Net.WebSockets.ClientWebSocket
    $null = $script:socket.ConnectAsync([Uri]$target.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    $null = Cdp 'Page.enable'
    $null = Cdp 'Runtime.enable'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Cdp 'Page.navigate' @{ url = $BaseUrl }
    Wait-Js "document.readyState === 'complete' && document.querySelector('#submitted-count').textContent !== '—'"
    Browser-Assert (Js "document.querySelector('h1').textContent.includes('Big patch energy.')") 'Designed landing page loads live data'
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'Desktop layout has no horizontal overflow'
    $null = Js "document.querySelector('#submitted-count').textContent"
    Screenshot 'patchparty-desktop'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 390; height = 844; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'Mobile landing page has no horizontal overflow'
    Screenshot 'patchparty-mobile'
    $null = Js "document.querySelector('#practice-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open && document.querySelectorAll('.answer-option').length === 4"
    Browser-Assert (Js "document.querySelector('#quiz-mode').textContent.includes('NOT RECORDED')") 'Practice is visibly separate from recorded play'
    Browser-Assert (Js "document.querySelector('#quiz-dialog').scrollWidth <= document.querySelector('#quiz-dialog').clientWidth") 'Mobile quiz fits its dialog'
    $null = Js "document.querySelector('#quiz-next').click()"
    Browser-Assert (Js "document.querySelector('#quiz-error').textContent.includes('Pick your best guess')") 'Quiz requests an answer before proceeding'
    for ($i = 0; $i -lt 10; $i++) {
        $null = Js "document.querySelector('.answer-option input').click(); document.querySelector('#quiz-next').click()"
    }
    Wait-Js "!document.querySelector('#quiz-results').hidden"
    Browser-Assert (Js "document.querySelectorAll('.review-item').length === 10") 'Completing the quiz displays all 10 explanations'
    Browser-Assert (Js "document.querySelector('.result-status').textContent.includes('not recorded')") 'Practice results confirm no recording'
    $null = Js "document.querySelector('.review-item summary').click()"
    Browser-Assert (Js "document.querySelector('.review-item').open") 'Answer explanations expand'
    $null = Js "document.querySelector('#results-done').click(); document.querySelector('#organizer-open').click()"
    Wait-Js "document.querySelector('#login-dialog').open"
    $passwordJson = ConvertTo-Json -InputObject $Password -Compress
    $null = Js "document.querySelector('#organizer-password').value = $passwordJson; document.querySelector('#login-form').requestSubmit(document.querySelector('#login-form button[type=submit]'))"
    Wait-Js "document.querySelector('#admin-dialog').open && document.querySelectorAll('.roster-row').length === 27"
    Browser-Assert (Js "document.querySelectorAll('.roster-row').length === 27") 'Organizer sign-in opens the full crew roster'
    Browser-Assert (Js "document.querySelector('#admin-dialog').scrollWidth <= document.querySelector('#admin-dialog').clientWidth") 'Mobile organizer view has no horizontal overflow'
    $null = Js "document.querySelector('#roster-list input').value = '<img src=x onerror=alert(1)> Test Pal'; document.querySelector('#save-roster').click()"
    Wait-Js "document.querySelector('#save-roster').disabled === false && document.querySelector('#roster-list input').value.includes('Test Pal')"
    Browser-Assert (Js "document.querySelectorAll('#roster-list img').length === 0") 'Names containing HTML render as text'
    $null = Js "document.querySelector('#reports-tab').click()"
    Browser-Assert (Js "!document.querySelector('#reports-panel').hidden && document.querySelectorAll('.round-report').length >= 3") 'Organizer sees current and archived report downloads'
    $null = Js "window.browserInvite = (await (await fetch('/api/admin')).json()).roster[0].code; document.querySelector('[data-close=admin-dialog]').click(); document.querySelector('#join-open').click()"
    Wait-Js "document.querySelector('#join-dialog').open"
    $null = Js "document.querySelector('#invite-code').value = window.browserInvite; document.querySelector('#join-form').requestSubmit(document.querySelector('#join-form button[type=submit]'))"
    Wait-Js "document.querySelector('#quiz-dialog').open && document.querySelector('#quiz-mode').textContent.includes('HEY')"
    $null = Js "document.querySelector('.answer-option input').click()"
    Browser-Assert (Js "JSON.parse(sessionStorage.getItem('patchparty-draft')).answers !== undefined") 'Recorded-round draft is saved within the tab'
    $null = Js "window.oldRoundId = (await (await fetch('/api/round')).json()).id; await fetch('/api/admin/refresh', {method:'POST', headers:{'Content-Type':'application/json','X-PatchParty':'1'}, body:JSON.stringify({roundId:window.oldRoundId})})"
    Wait-Js "!document.querySelector('#quiz-dialog').open" 12
    Browser-Assert (Js "sessionStorage.getItem('patchparty-draft') === null") 'Shared refresh clears stale drafts in an already-open browser'
    Browser-Assert (Js "document.querySelector('#toast').textContent.includes('Fresh questions')") 'Shared refresh notifies the participant'
    $null = Js "document.querySelector('#join-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open && document.querySelector('#answers-count').textContent === '0 of 10 answered'"
    for ($i = 0; $i -lt 10; $i++) {
        $null = Js "document.querySelector('.answer-option input').click(); document.querySelector('#quiz-next').click()"
    }
    Wait-Js "!document.querySelector('#quiz-results').hidden && document.querySelector('.result-status').textContent.includes('Answers saved')"
    Browser-Assert (Js "(await (await fetch('/api/round')).json()).submitted === 1") 'Real browser submission persists on the server'
    Browser-Assert (Js "sessionStorage.getItem('patchparty-draft') === null") 'Successful submission clears the draft'
    $null = Js "document.querySelector('#results-done').click(); document.querySelector('#join-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open && !document.querySelector('#quiz-results').hidden"
    Browser-Assert (Js "document.querySelector('.result-status').textContent.includes('Answers saved')") 'A returning participant sees the saved result, not a second attempt'
    $null = Js "document.querySelector('#results-done').click(); document.querySelector('#organizer-open').click()"
    Wait-Js "document.querySelector('#admin-dialog').open"
    $null = Js "document.querySelector('#refresh-round').click()"
    Wait-Js "document.querySelector('#confirm-dialog').open"
    Browser-Assert (Js "document.querySelector('#confirm-dialog').textContent.includes('In-progress answers will be cleared')") 'Refresh asks for explicit confirmation'
    $null = Js "document.querySelector('#confirm-refresh').click()"
    Wait-Js "!document.querySelector('#confirm-dialog').open && document.querySelector('#admin-summary').textContent.includes('0 of 27')"
    Browser-Assert (Js "(await (await fetch('/api/round')).json()).submitted === 0") 'Organizer refresh button starts a new round'
    $null = Js "document.querySelector('#logout').click()"
    Wait-Js "!document.querySelector('#admin-dialog').open"
    Browser-Assert (Js "(await fetch('/api/admin')).status === 401") 'Organizer sign-out revokes dashboard access'
    Browser-Assert ($script:browserErrors.Count -eq 0) ('No uncaught JavaScript errors: ' + ($script:browserErrors -join ', '))
    Write-Host "All $script:browserChecks browser checks passed."
} finally {
    if ($script:socket -and $script:socket.State -eq [Net.WebSockets.WebSocketState]::Open) {
        try {
            $script:commandId++
            $close = [Text.Encoding]::UTF8.GetBytes((@{ id = $script:commandId; method = 'Browser.close' } | ConvertTo-Json -Compress))
            $null = $script:socket.SendAsync([ArraySegment[byte]]::new($close), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
        } catch { }
        $script:socket.Dispose()
    }
    if ($browserProcess -and -not $browserProcess.HasExited) {
        if (-not $browserProcess.WaitForExit(5000)) { Stop-Process -Id $browserProcess.Id -Force }
    }
    if (Test-Path $profile) {
        Start-Sleep -Milliseconds 500
        Remove-Item -LiteralPath $profile -Recurse -Force
    }
}
