param([switch]$Serve, [int]$Port)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ($Serve) {
    $server = [Net.HttpListener]::new()
    $server.Prefixes.Add("http://127.0.0.1:$Port/")
    $server.Start()
    try {
        while ($server.IsListening) {
            $context = $server.GetContext()
            $relative = $context.Request.Url.AbsolutePath -replace '^/PatchParty/', ''
            if ($relative -eq '') { $relative = 'index.html' }
            $allowed = @('index.html', 'leaderboard.html', 'finish.html', 'styles.css', 'finish.css', 'leaderboard-medals.css', 'party-lounge.css', 'party-lounge.js', 'page-experience.css', 'page-experience.js', 'shared-api.js', 'shared-quiz.js', 'leaderboard.js', 'finish.js', 'celebration.js', 'supabase-config.js', 'questions.json', 'wwwroot/styles.css', 'wwwroot/favicon.svg', 'assets/thank-you/thank-you-dog.jpg')
            if ($context.Request.Url.AbsolutePath.StartsWith('/PatchParty/') -and $relative -in $allowed) {
                $file = Join-Path $root ($relative.Replace('/', '\'))
                $context.Response.ContentType = switch ([IO.Path]::GetExtension($file)) {
                    '.html' { 'text/html; charset=utf-8' }
                    '.css' { 'text/css' }
                    '.js' { 'text/javascript' }
                    '.json' { 'application/json' }
                    '.svg' { 'image/svg+xml' }
                    '.jpg' { 'image/jpeg' }
                }
                $bytes = [IO.File]::ReadAllBytes($file)
                $context.Response.ContentLength64 = $bytes.Length
                $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
            } else { $context.Response.StatusCode = 404 }
            $context.Response.Close()
        }
    } finally { $server.Close() }
    return
}
. (Join-Path $PSScriptRoot 'browser.ps1') -BaseUrl 'unused' -Password 'unused' -LibraryOnly
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$listener.Start()
$Port = $listener.LocalEndpoint.Port
$listener.Stop()
$hostProcess = $null
$serverLog = Join-Path $PSScriptRoot ('.server-' + [guid]::NewGuid().ToString('N'))
function Assert-QuizScreen([string]$message) {
    Browser-Assert (Js "(() => { const dialog=document.querySelector('#quiz-dialog'); const controls=[document.querySelector('#quiz-title'),document.querySelector('.timer'),document.querySelector('#quiz-next'),...document.querySelectorAll('.answer-option')]; return dialog.scrollHeight <= dialog.clientHeight+1 && controls.every(e=>{const r=e.getBoundingClientRect();return r.top>=0 && r.bottom<=innerHeight && r.left>=0 && r.right<=innerWidth}) })()") $message
}
try {
    $hostProcess = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList "-NoProfile -File `"$PSCommandPath`" -Serve -Port $Port" -RedirectStandardOutput "$serverLog.out" -RedirectStandardError "$serverLog.err" -PassThru
    $base = "http://127.0.0.1:$Port/PatchParty/"
    for ($i = 0; $i -lt 100; $i++) {
        try { $null = Invoke-WebRequest $base; break } catch { Start-Sleep -Milliseconds 100 }
    }
    $browserProcess = Start-Process -FilePath $chrome -ArgumentList "--headless=new --disable-gpu --no-first-run --no-default-browser-check --disable-extensions --remote-debugging-address=127.0.0.1 --remote-debugging-port=$debugPort --user-data-dir=`"$profile`" about:blank" -PassThru
    $targets = $null
    for ($i = 0; $i -lt 100; $i++) {
        try { $targets = Invoke-RestMethod "http://127.0.0.1:$debugPort/json"; break } catch { Start-Sleep -Milliseconds 150 }
    }
    if (-not $targets) { throw 'Browser did not start.' }
    $target = $targets | Where-Object type -eq 'page' | Select-Object -First 1
    $script:socket = [Net.WebSockets.ClientWebSocket]::new()
    $script:socket.ConnectAsync([uri]$target.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
    $null = Cdp 'Page.enable'
    $null = Cdp 'Runtime.enable'
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'no-preference' }) }
    $unconfigured = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = "Object.defineProperty(window, 'PATCHPARTY_CONFIG', {get: () => ({}), set: () => {}});" }
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#practice-open')?.disabled === false"
    Browser-Assert (Js "document.querySelector('#site-status').textContent.includes('no shared results are being collected yet')") 'Missing Supabase connection is clearly disclosed'
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'Desktop landing fits a project-hosted subpath'
    Browser-Assert (Js "document.querySelectorAll('.corner-buddy').length === 2 && getComputedStyle(document.querySelector('.corner-buddies')).position==='fixed' && [...document.querySelectorAll('.corner-buddy')].every(e=>getComputedStyle(e.querySelector('.buddy-dancer')).animationName==='buddy-hangout')") 'Two tiny robot cats hang out with friendly bounces in one fixed corner scene'
    Browser-Assert (Js "(()=>{const scene=document.querySelector('.corner-buddies'),r=scene.getBoundingClientRect();return r.top>=0 && r.top<15 && document.documentElement.clientWidth-r.right<=15 && r.width<=110 && r.height<=70 && !scene.textContent.trim() && !scene.querySelector('.buddy-caption,.buddy-steam,.buddy-handle') && getComputedStyle(scene.querySelector('.corner-buddy-left')).getPropertyValue('--buddy-color').trim()==='#3ca9ed' && getComputedStyle(scene.querySelector('.corner-buddy-right')).getPropertyValue('--buddy-color').trim()==='#f06b77'})()") 'The blue and red cats are tiny at top-right with no captions, chai, or thought bubbles'
    $null = Js "window.buddyMoods=new Set(); for(let i=0;i<4;i++){document.querySelector('.corner-buddy').click();window.buddyMoods.add(document.querySelector('.corner-buddy').dataset.mood)}"
    Browser-Assert (Js "['smile','wow','wink','laugh'].every(mood=>window.buddyMoods.has(mood))") 'Clicking a robot cat cycles smiling, surprised, winking and laughing reactions'
    $null = Js "window.oldBuddyMood=document.querySelector('.corner-buddy-right').dataset.mood;document.activeElement?.blur()"
    Wait-Js "document.querySelector('.corner-buddy-right').dataset.mood !== window.oldBuddyMood" 8
    Browser-Assert (Js "document.querySelector('.corner-buddy-right').dataset.mood !== window.oldBuddyMood") 'Corner characters also change their reactions automatically while idle'
    Browser-Assert (Js "document.querySelectorAll('.buddy-ear').length===0 && document.querySelectorAll('.buddy-eye-white').length===4 && document.querySelectorAll('circle.buddy-badge').length===2") 'Reference-inspired round robot cats replace pointed ears with big white eyes and round collar bells'
    Wait-Js "document.querySelector('.corner-buddies').dataset.action==='giggle'" 6
    Browser-Assert (Js "[...document.querySelectorAll('.corner-buddy')].every(e=>['laugh','smile'].includes(e.dataset.mood) && getComputedStyle(e.querySelector('.buddy-dancer')).animationName==='buddy-giggle') && ![...document.styleSheets].flatMap(s=>[...s.cssRules]).some(r=>r.name?.startsWith('buddy-spar'))") 'The scene shares smiles and giggles instead of fighting or lunging at each other'
    Wait-Js "document.querySelector('.corner-buddies').dataset.action==='laugh'" 6
    Browser-Assert (Js "[...document.querySelectorAll('.corner-buddy')].every(e=>e.dataset.mood==='laugh' && getComputedStyle(e.querySelector('.buddy-tears')).display!=='none' && getComputedStyle(e.querySelector('.buddy-dancer')).animationName==='buddy-laugh-bounce' && getComputedStyle(e.querySelector('.buddy-foot')).animationName==='buddy-foot-tap')") 'Both buddies laugh standing up with happy tears, gentle bounces and foot taps'
    Browser-Assert (Js "(()=>{const scene=document.querySelector('.corner-buddies'),original=scene.dataset.action,dancers=[...scene.querySelectorAll('.buddy-dancer')];let upright=true;for(const action of ['hangout','giggle','laugh','cheer']){scene.dataset.action=action;const animations=dancers.map(e=>e.getAnimations()[0]);animations.forEach(a=>a.pause());for(const t of [0,150,300,450,600,900,1800]){animations.forEach(a=>a.currentTime=t);upright&&=dancers.every(e=>{const m=new DOMMatrix(getComputedStyle(e).transform),r=e.getBoundingClientRect();return Math.abs(m.b)<.001 && Math.abs(m.c)<.001 && m.a>0 && m.d>0 && r.left>=0 && r.right<=document.documentElement.clientWidth && r.top>=0})}animations.forEach(a=>a.play())}scene.dataset.action=original;return upright})()") 'Every activity keeps both bodies fully upright and inside the screen with no sideways or upside-down poses'
    Screenshot 'round-buddies-upright-laugh'
    Wait-Js "document.querySelector('.corner-buddies').dataset.action==='cheer'" 6
    Browser-Assert (Js "(()=>{const dancers=[...document.querySelectorAll('.buddy-dancer')],animations=dancers.map(e=>e.getAnimations()[0]);animations.forEach(a=>a.pause());animations.forEach(a=>a.currentTime=450);const airborne=dancers.every(e=>getComputedStyle(e).animationName==='buddy-jump' && new DOMMatrix(getComputedStyle(e).transform).f<=-20);animations.forEach(a=>a.currentTime=900);const landed=dancers.every(e=>Math.abs(new DOMMatrix(getComputedStyle(e).transform).f)<.01);animations.forEach(a=>a.play());return airborne && landed && [...document.querySelectorAll('.buddy-shadow')].every(e=>getComputedStyle(e).animationName==='buddy-jump-shadow')})()") 'Both buddies make visible upright jumps, land back on their feet and have responsive ground shadows'
    Wait-Js "document.querySelector('.corner-buddies').dataset.action==='hangout'" 6
    Browser-Assert (Js "document.querySelector('#bank-count').textContent === '480' && document.querySelectorAll('.topic-tags > button').length === 15") 'Expanded bank and all 15 interactive topic chips are visible'
    $null = Js "document.querySelector('[data-topic-note]').click()"
    Browser-Assert (Js "document.querySelector('#topic-note').textContent.includes('Software updates') && document.querySelector('[data-topic-note]').getAttribute('aria-pressed') === 'true'") 'Topic chips reveal their own playful descriptions'
    $null = Js "for(let i=0;i<3;i++) document.querySelector('#hype-boost').click()"
    Browser-Assert (Js "document.querySelector('#hype-meter').getAttribute('aria-valuenow') === '100' && document.querySelector('#hype-note').textContent.includes('Maximum Friday') && document.querySelector('#joined-count').textContent === '\u2014'") 'The interactive hype meter changes only just-for-fun energy, not player statistics'
    Wait-Js "document.querySelector('.celebration-burst') === null"
    Browser-Assert (Js "document.querySelector('.party-cloud') !== null && !performance.getEntriesByType('resource').some(resource => resource.name.includes('/memes/'))") 'The meme cloud uses original local content without external meme services'
    Screenshot 'friday-energy-desktop'
    Browser-Assert (Js "document.querySelector('.party-cast, .party-name, #party-cast-buttons, #party-person') === null && !document.body.textContent.includes('Meet the comedy cast')") 'No roster, name chips, or individual name-list panels are rendered'
    $null = Js "window.referenceNames=['Rameshwar','Cheran','Ansari','Shrikant','Dhanashri','Praveen','Prachi','Aradhana','Shruti','Shefali','Raja','Shivam','Keyur','Anuj','Ravuri','Yogesh','John','Deepak','Vaibhav','Surabhi','Rahul','Rohit','Rishabh','Piyush','Nagesh','Sudheendra']; window.seenReferences=new Set(); for(let i=0;i<26;i++){ document.querySelector('#party-next').click(); const line=document.querySelector('#party-crew-joke').textContent; window.seenReferences.add(window.referenceNames.find(name=>line.startsWith(name))); }"
    Browser-Assert (Js "window.seenReferences.size === 26 && !window.seenReferences.has(undefined) && !document.querySelector('#party-team-slide').hidden && document.querySelectorAll('#party-team-slide p').length === 1") 'All 26 references supply one-at-a-time jokes without exposing a team list'
    $null = Js "window.oldCloud=document.querySelector('#party-crew-joke').textContent; document.querySelector('#party-cloud-next').click(); window.cloudSlid=document.querySelector('#party-cloud-content').getAnimations().some(a=>a.playState==='running')"
    Browser-Assert (Js "document.querySelector('#party-crew-joke').textContent !== window.oldCloud && window.cloudSlid") 'Another cloud slides in a fresh teammate joke'
    Browser-Assert (Js "document.querySelector('#party-console').open && document.querySelector('#party-manager-dialogue').lang === 'hi-Latn' && document.querySelectorAll('#party-manager-dialogue article').length === 2 && parseFloat(getComputedStyle(document.querySelector('#party-console')).width) <= 350 && document.querySelector('#party-console').getBoundingClientRect().height < 340 && getComputedStyle(document.querySelector('#party-console')).animationName === 'manager-dance'") 'The Hindi manager window is genuinely compact and gently dances'
    Browser-Assert (Js "getComputedStyle(document.querySelector('#party-console')).position === 'static' && document.querySelector('.hero').contains(document.querySelector('#party-console'))") 'The tiny code window belongs to the home hero, not a full-width fixed or sticky overlay'
    $null = Js "window.consoleBeforeScroll=document.querySelector('#party-console').getBoundingClientRect().top; window.scrollBy(0,200)"
    Browser-Assert (Js "scrollY > 0 && Math.abs(window.consoleBeforeScroll - document.querySelector('#party-console').getBoundingClientRect().top - scrollY) < 15") 'The dancing window still scrolls away normally'
    $null = Js "window.scrollTo(0,0); window.oldManagerLines = [...document.querySelectorAll('#party-manager-dialogue p')].map(e => e.textContent); window.oldManagerPart=document.querySelector('#party-manager-part').textContent; document.querySelector('#party-manager-next').click()"
    Browser-Assert (Js "[...document.querySelectorAll('#party-manager-dialogue p')].every((e,i) => e.textContent !== window.oldManagerLines[i]) && document.querySelector('#party-manager-part').textContent !== window.oldManagerPart && document.querySelector('#party-announcement').lang === 'hi-Latn'") 'The small window advances connected Hindi replies in readable two-line parts'
    $null = Js "document.querySelector('#party-console summary').click()"
    Browser-Assert (Js "!document.querySelector('#party-console').open") 'The inline comedy window can be collapsed'
    $null = Js "window.memeLanguages = new Set(); for (let i=0;i<8;i++){document.querySelector('#party-meme-next').click(); window.memeLanguages.add(document.querySelector('#party-meme-punch').lang)}"
    Browser-Assert (Js "['en','hi','hi-Latn'].every(lang => window.memeLanguages.has(lang))") 'Meme controls cycle through English, Hindi and Hinglish'
    $null = Js "for (let i=0;i<8 && document.querySelector('#party-meme-punch').lang !== 'hi';i++) document.querySelector('#party-meme-next').click()"
    Screenshot 'team-hindi-meme'
    $null = Js "document.querySelector('#party-manager-pause').click(); document.querySelector('#party-chai').click()"
    Browser-Assert (Js "document.querySelector('#party-pause').getAttribute('aria-pressed') === 'true' && document.querySelector('#party-manager-pause').getAttribute('aria-pressed') === 'true' && getComputedStyle(document.querySelector('#party-console')).animationPlayState === 'paused' && document.querySelector('#party-cloud-content').getAnimations().length === 0 && document.querySelector('#party-chai-status').textContent.includes('Virtual chai #1') && !document.querySelector('.celebration-burst')") 'Pause synchronizes the window and clouds, stops the dance and slides, and preserves manual interactions'
    Browser-Assert (Js "[...document.querySelectorAll('.corner-buddy .buddy-dancer, .corner-buddy .buddy-arm')].every(e=>getComputedStyle(e).animationPlayState==='paused')") 'The existing pause control also stops both mascots dancing'
    $null = Cdp 'Page.reload'
    Wait-Js "document.querySelector('#practice-open')?.disabled === false"
    Browser-Assert (Js "document.querySelector('#party-pause').getAttribute('aria-pressed') === 'true' && !document.querySelector('#party-console').open") 'Pause and minimize preferences survive a page reload'
    $null = Js "document.querySelector('#party-pause').click()"
    $null = Js "window.autoplayManagerLine=document.querySelector('#party-keyur-joke').textContent; document.activeElement?.blur()"
    Wait-Js "document.querySelector('#party-keyur-joke').textContent !== window.autoplayManagerLine" 12
    Browser-Assert (Js "document.querySelector('#party-keyur-joke').textContent !== window.autoplayManagerLine") 'Compact manager replies rotate automatically while idle'
    $null = Js "document.querySelector('#practice-open').click()"
    Wait-Js "document.querySelectorAll('.answer-option').length === 4"
    Browser-Assert (Js "document.querySelector('#quiz-mode').textContent.includes('NOT ON THE LEADERBOARD')") 'Practice remains available without a backend'
    Browser-Assert (Js "getComputedStyle(document.querySelector('.corner-buddies')).display==='none'") 'Opening the quiz hides both mascots so no question or answer is covered'
    $null = Js "window.quizLayoutOriginal={title:document.querySelector('#quiz-title').textContent,category:document.querySelector('#question-category').textContent,options:[...document.querySelectorAll('.answer-option > span:nth-of-type(2)')].map(e=>e.textContent)}; window.quizLayoutBank=await (await fetch('./questions.json')).json(); window.showLayoutQuestion=q=>{document.querySelector('#quiz-title').textContent=q.prompt;document.querySelector('#question-category').textContent=q.category;document.querySelectorAll('.answer-option > span:nth-of-type(2)').forEach((e,i)=>e.textContent=q.options[i])}; window.showLayoutQuestion(window.quizLayoutBank.find(q=>q.id==='q324'))"
    foreach ($size in @(@{ width=320; height=568 }, @{ width=390; height=664 }, @{ width=667; height=375 }, @{ width=1366; height=768 }, @{ width=1440; height=900 })) {
        $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width=$size.width; height=$size.height; deviceScaleFactor=1; mobile=($size.width -lt 1000) }
        Wait-Js "(()=>{const r=document.querySelector('#quiz-dialog').getBoundingClientRect();return r.width>=innerWidth*.9 && r.height>=innerHeight*.9})()"
        Browser-Assert (Js "(()=>{const r=document.querySelector('#quiz-dialog').getBoundingClientRect();return r.width>=innerWidth*.9 && r.height>=innerHeight*.9})()") "The enlarged quiz uses at least 90% of the window width and height at $($size.width)x$($size.height)"
        Assert-QuizScreen "Longest real question, all four answers, timer and Next fit without scrolling at $($size.width)x$($size.height)"
        if ($size.width -eq 320) { Screenshot 'quiz-single-screen-small-mobile' }
        if ($size.width -eq 667) { Screenshot 'quiz-single-screen-landscape' }
        if ($size.width -eq 1440) { Screenshot 'quiz-large-window-desktop' }
        $failures = Js "window.quizLayoutBank.filter(q=>{window.showLayoutQuestion(q);const dialog=document.querySelector('#quiz-dialog');const controls=[document.querySelector('#quiz-title'),document.querySelector('.timer'),document.querySelector('#quiz-next'),...document.querySelectorAll('.answer-option')];return dialog.scrollHeight>dialog.clientHeight+1 || controls.some(e=>{const r=e.getBoundingClientRect();return r.top<0 || r.bottom>innerHeight || r.left<0 || r.right>innerWidth})}).map(q=>q.id).join(',')"
        Browser-Assert ($failures -eq '') "All 480 real questions fit with every answer, timer and Next at $($size.width)x$($size.height); overflow IDs: $failures"
        $null = Js "window.showLayoutQuestion(window.quizLayoutBank.find(q=>q.id==='q324'))"
    }
    $null = Js "document.querySelector('#quiz-title').textContent=window.quizLayoutOriginal.title; document.querySelector('#question-category').textContent=window.quizLayoutOriginal.category; document.querySelectorAll('.answer-option > span:nth-of-type(2)').forEach((e,i)=>e.textContent=window.quizLayoutOriginal.options[i])"
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width=1440; height=1150; deviceScaleFactor=1; mobile=$false }
    $null = Js "document.querySelector('#quiz-next').click()"
    Browser-Assert (Js "document.querySelector('#quiz-error').textContent.includes('Select an answer')") 'Missing answers show a helpful prompt'
    for ($i = 0; $i -lt 10; $i++) {
        $null = Js "document.querySelector('.answer-option input').click(); document.querySelector('#quiz-next').click()"
    }
    Wait-Js "!document.querySelector('#quiz-results').hidden"
    Browser-Assert (Js "document.querySelector('#quiz-dialog > .celebration-burst')?.getAttribute('aria-hidden') === 'true' && getComputedStyle(document.querySelector('.celebration-burst')).pointerEvents === 'none'") 'Practice celebration is visible in the modal without blocking controls'
    Browser-Assert (Js "document.querySelectorAll('.review-item').length === 10") 'Practice supplies ten answer explanations'
    Wait-Js "document.querySelector('.celebration-burst') === null"
    $null = Js "document.querySelector('#practice-done').click()"
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'reduce' }) }
    Browser-Assert (Js "window.PatchPartyCelebrate(); document.querySelector('.celebration-burst') === null") 'Reduced-motion preference suppresses confetti'
    Wait-Js "document.querySelector('#party-pause').disabled && document.querySelector('#party-manager-pause').disabled"
    Browser-Assert (Js "getComputedStyle(document.querySelector('#party-console')).animationName === 'none' && getComputedStyle(document.querySelector('.party-cloud-drift')).animationName === 'none'") 'Reduced motion stops both the dancing manager window and drifting cloud'
    Browser-Assert (Js "[...document.querySelectorAll('.corner-buddy .buddy-dancer, .corner-buddy .buddy-arm')].every(e=>getComputedStyle(e).animationName==='none')") 'Reduced-motion preference keeps both corner characters still'
    $null = Js "window.stillMeme=document.querySelector('#party-meme-punch').textContent; document.querySelector('#party-meme-next').click()"
    Browser-Assert (Js "document.querySelector('#party-meme-punch').textContent !== window.stillMeme && document.querySelector('#party-cloud-content').getAnimations().length === 0") 'Reduced-motion users can still change jokes without a sliding animation'
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'no-preference' }) }
    Wait-Js "!document.querySelector('#party-pause').disabled"
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 390; height = 844; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'Playful mobile overview has no horizontal overflow'
    Browser-Assert (Js "(()=>{const r=document.querySelector('.corner-buddies').getBoundingClientRect(),h=document.querySelector('.site-header .brand').getBoundingClientRect();return r.width<=110 && r.left>=0 && r.right<=innerWidth && r.top<15 && r.bottom<=h.top && [...document.querySelectorAll('.corner-buddy')].every(e=>e.getBoundingClientRect().width<=50)})()") 'Mobile robot cats stay tiny at top-right without covering the header'
    $null = Js "window.scrollTo(0,400)"
    Browser-Assert (Js "document.querySelector('.corner-buddies').getBoundingClientRect().top===8") 'The laughing pair stays fixed at the top when the page scrolls'
    $null = Js "window.scrollTo(0,0)"
    Screenshot 'friday-energy-mobile'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 320; height = 750; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth && document.querySelector('.round-summary').scrollWidth <= document.querySelector('.round-summary').clientWidth") 'Session details fit a narrow mobile viewport'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Cdp 'Page.removeScriptToEvaluateOnNewDocument' @{ identifier = $unconfigured.identifier }
    $injection = Get-Content (Join-Path $PSScriptRoot 'shared-fixture.js') -Raw
    $null = Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $injection }
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#play-open')?.disabled === false"
    $null = Js "document.querySelector('#play-open').click()"
    Wait-Js "document.querySelector('#join-dialog').open"
    Browser-Assert (Js "document.querySelectorAll('#join-form input').length === 1 && !document.body.textContent.includes('REDMOND') && document.querySelector('#player-redmond-id') === null") 'Joining asks only for a display name with no workplace ID field or copy'
    $null = Js "document.querySelector('#join-form').requestSubmit(document.querySelector('#join-form button[type=submit]'))"
    Browser-Assert (Js "!document.querySelector('#player-name').checkValidity() && document.querySelector('#join-dialog').open && !window.fixtureCalls.includes('quiz_join_round')") 'A display name is still required'
    $null = Js "document.querySelector('#player-name').value = '<img src=x onerror=alert(1)> Pal'; document.querySelector('#join-form').requestSubmit(document.querySelector('#join-form button[type=submit]'))"
    Wait-Js "document.querySelector('#round-note').textContent.includes('registered')"
    Browser-Assert (Js "localStorage.getItem('patchparty-member:11111111-1111-4111-8111-111111111111') !== null") 'Joining stores the participant resume capability'
    Browser-Assert (Js "document.querySelectorAll('#round-note img').length === 0") 'Lobby displays names as text'
    Browser-Assert (Js "Object.keys(window.fixtureJoin).sort().join(',') === 'p_name,p_round_id' && [...document.querySelectorAll('[data-organizer-only]')].every(e => e.hidden)") 'Name-only registration sends no workplace ID and keeps leaderboard links hidden for participants'
    $null = Js "document.querySelector('#organizer-open').click(); document.querySelector('#organizer-password').value = 'browser-only-fixture'; document.querySelector('#organizer-form').requestSubmit(document.querySelector('#organizer-form button[type=submit]'))"
    Wait-Js "!document.querySelector('#organizer-controls').hidden"
    Browser-Assert (Js "[...document.querySelectorAll('[data-organizer-only]')].every(e => !e.hidden)") 'Verified organizer login reveals leaderboard links'
    Browser-Assert (Js "document.querySelector('#results-email, #results-email-form, #results-email-status, #email-results') === null && !document.querySelector('#organizer-dialog').textContent.toLowerCase().includes('email')") 'Organizer controls contain no email button, recipient prompt, or delivery-status text'
    Browser-Assert (Js "JSON.parse(localStorage.getItem('test-shared-state')).emailRecipient === 'manager@example.com' && !window.fixtureCalls.includes('quiz_admin_set_email') && !window.fixtureCalls.includes('quiz_admin_queue_email')") 'Removing the organizer email UI leaves the saved recipient unchanged and sends no manual email request'
    $null = Js "document.querySelector('#start-round').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open"
    Browser-Assert (Js "var r=document.querySelector('#quiz-next').getBoundingClientRect(); document.querySelector('#quiz-dialog').contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2)) && getComputedStyle(document.querySelector('#party-console')).position === 'static'") 'The manager window stays behind quiz dialogs and cannot cover the controls'
    Browser-Assert (Js "/^0:1[0-5]$/.test(document.querySelector('#quiz-timer').textContent) && document.querySelector('#timer-caption').textContent === 'this question'") 'Organizer start opens a 15-second question countdown instead of a three-minute timer'
    Assert-QuizScreen 'Live desktop quiz shows the question, every answer, timer and Next without scrolling'
    Browser-Assert (Js "document.querySelector('#quiz-back').hidden && [...document.querySelectorAll('.question-dot')].every(e => e.disabled)") 'Live questions cannot be revisited or skipped through navigation dots'
    $null = Js "sessionStorage.removeItem('patchparty-organizer')"
    $null = Js "document.querySelector('.answer-option input').click()"
    Browser-Assert (Js "document.querySelector('#quiz-next').disabled && document.querySelector('#answer-options').disabled") 'Navigation waits until the selected answer is saved'
    Wait-Js "!document.querySelector('#quiz-next').disabled"
    Browser-Assert (Js "JSON.parse(localStorage.getItem('test-shared-state')).answers.q01 === 0") 'Answer selection reaches shared storage immediately'
    for ($i = 0; $i -lt 10; $i++) {
        if ($i -gt 0) {
            $null = Js "document.querySelector('.answer-option input').click()"
            Wait-Js "!document.querySelector('#quiz-next').disabled"
        }
        $null = Js "document.querySelector('#quiz-next').click()"
        if ($i -lt 9) {
            $number = '{0:00}' -f ($i + 2)
            Wait-Js "document.querySelector('#quiz-question-number').textContent.includes('QUESTION $number') && !document.querySelector('#quiz-next').disabled"
        }
    }
    Wait-Js "location.pathname.endsWith('finish.html') && document.querySelector('#finish-countdown')?.textContent.includes(':')"
    Browser-Assert (Js "document.querySelector('[data-party-lounge], #party-console, #party-cloud') === null && !document.body.textContent.includes('MEME DEPARTMENT') && document.querySelectorAll('[data-worry]').length === 4") 'The waiting page has its own interactive design, not the home-only comedy panels'
    $null = Js "window.chillDeadline=JSON.parse(localStorage.getItem('test-shared-state')).endsAt; document.querySelectorAll('[data-worry]').forEach(button=>button.click())"
    Browser-Assert (Js "[...document.querySelectorAll('[data-worry]')].every(button=>button.disabled) && document.querySelector('#chill-status').textContent.includes('off duty') && JSON.parse(localStorage.getItem('test-shared-state')).endsAt === window.chillDeadline") 'Popping worries releases them locally without changing the saved round deadline'
    $null = Js "document.querySelector('#chill-reset').click()"
    Browser-Assert (Js "[...document.querySelectorAll('[data-worry]')].every(button=>!button.disabled && button.getAttribute('aria-pressed')==='false')") 'The decompression lab can be reset and played again'
    Browser-Assert (Js "!document.querySelector('#finish-waiting').hidden && document.querySelector('#finish-thanks').hidden && document.querySelector('#thank-you-image').getAttribute('src') === null && document.querySelectorAll('#board-rows, #answer-options').length === 0") 'Playful waiting screen keeps scores, review, and the thank-you image hidden'
    Browser-Assert (Js "document.querySelector('.celebration-burst') === null") 'No celebration happens before the shared deadline'
    $null = Js "window.firstThought = document.querySelector('#finish-banter').textContent; document.querySelector('#finish-next-thought').click()"
    Browser-Assert (Js "document.querySelector('#finish-banter').textContent !== window.firstThought && document.querySelector('#finish-thanks').hidden") 'Random-thought button changes the joke without revealing completion'
    $null = Js "document.querySelector('#finish-motion').click()"
    Browser-Assert (Js "document.querySelector('#finish-motion').getAttribute('aria-pressed') === 'true' && getComputedStyle(document.querySelector('.chai-sticker')).animationName === 'none'") 'Pause control stops sticker animations'
    $null = Js "document.querySelector('#finish-motion').click()"
    Browser-Assert (Js "getComputedStyle(document.querySelector('.chai-sticker')).animationName !== 'none'") 'Sticker animations can be resumed'
    Screenshot 'chaos-countdown-desktop'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 320; height = 750; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth && document.querySelector('#finish-next-thought').getBoundingClientRect().width <= innerWidth") 'Sticker countdown and joke control fit narrow mobile screens'
    Screenshot 'chaos-countdown-mobile'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Cdp 'Page.reload'
    Wait-Js "document.querySelector('#finish-countdown')?.textContent.includes(':')"
    Browser-Assert (Js "document.querySelector('#finish-thanks').hidden") 'Reloading retains the waiting screen and server deadline gate'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.endsAt = new Date(Date.now() + 25000).toISOString(); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelector('#finish-clock-card').classList.contains('is-urgent')"
    Browser-Assert (Js "document.querySelector('#finish-clock-caption').textContent.includes('Chai committee')") 'Final thirty seconds get a playful countdown cue'
    $null = Js "window.realDateNow = Date.now; Date.now = () => window.realDateNow() + 600000"
    Wait-Js "document.querySelector('#finish-countdown').textContent === '0:00'"
    Browser-Assert (Js "document.querySelector('#finish-thanks').hidden") 'A fast browser clock cannot bypass the server publication gate'
    $null = Js "Date.now = window.realDateNow"
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.endsAt = new Date(Date.now() - 1000).toISOString(); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "!document.querySelector('#finish-thanks').hidden && document.querySelector('#thank-you-image').complete && document.querySelector('#thank-you-image').naturalWidth === 736"
    Browser-Assert (Js "document.querySelector('#finish-waiting').hidden && document.querySelector('#finish-title').textContent.includes('valuable time') && document.querySelectorAll('#board-rows').length === 0") 'Server deadline displays a thank-you and the exact supplied picture, not automatic scores'
    Screenshot 'team-thank-you'
    Browser-Assert (Js "document.querySelector('#finish-leaderboard').hidden && !window.fixtureCalls.includes('quiz_leaderboard') && !document.querySelector('[data-party-lounge], #party-cloud')") 'The distinct thank-you design neither repeats the home lounge nor requests private results'
    $null = Js "document.querySelector('#break-stamp').click()"
    Browser-Assert (Js "document.querySelector('#break-pass').classList.contains('is-stamped') && !document.querySelector('#break-stamp-mark').hidden && document.querySelector('#break-stamp').disabled && document.querySelector('#break-pass-note').textContent.includes('No scores revealed')") 'The published thank-you page lets participants stamp their unofficial break pass'
    $null = Js "document.querySelector('#finish-encore').click()"
    Browser-Assert (Js "document.querySelector('.celebration-burst') !== null && document.querySelector('#finish-encore-note').textContent.includes('Confetti deployed')") 'Thank-you encore button deploys a non-blocking celebration'
    Wait-Js "document.querySelector('.celebration-burst') === null"
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'reduce' }) }
    $null = Js "document.querySelector('#finish-encore').click()"
    Browser-Assert (Js "document.querySelector('.celebration-burst') === null && getComputedStyle(document.querySelector('.sticker-legend')).animationName === 'none' && document.querySelector('#finish-encore-note').textContent.includes('stays chill')") 'Reduced motion keeps stickers and encore still without removing the fun'
    Browser-Assert (Js "getComputedStyle(document.querySelector('#break-stamp-mark')).animationName === 'none' && document.querySelector('[data-party-lounge], #party-console') === null") 'Reduced motion keeps the new break pass still without adding the home-only widgets'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 320; height = 750; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth && document.querySelector('#finish-encore').getBoundingClientRect().width <= innerWidth") 'Thank-you stickers, badges, and encore fit a narrow mobile screen'
    Browser-Assert (Js "document.querySelector('.thanks-speech').getBoundingClientRect().top >= document.querySelector('.thank-you-picture figcaption').getBoundingClientRect().bottom") 'Mobile speech sticker stays clear of the picture caption'
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'no-preference' }) }
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Cdp 'Page.navigate' @{ url = ($base + 'leaderboard.html?round=11111111-1111-4111-8111-111111111111') }
    Wait-Js "document.readyState === 'complete' && document.querySelector('#board-status')?.textContent.includes('view or download')"
    Browser-Assert (Js "!document.querySelector('#board-access').hidden && document.querySelector('#board-published').hidden && !window.fixtureCalls.includes('quiz_leaderboard')") 'Direct leaderboard links require organizer sign-in without fetching results'
    Screenshot 'organizer-backstage-desktop'
    $null = Js "sessionStorage.setItem('patchparty-organizer', '99999999-9999-4999-8999-999999999999')"
    $null = Cdp 'Page.reload'
    Wait-Js "document.querySelector('#board-login-error')?.textContent.includes('session expired')"
    Browser-Assert (Js "document.querySelector('#board-published').hidden && document.querySelectorAll('#board-rows tr').length === 0") 'A forged browser token cannot display results'
    $null = Js "document.querySelector('#board-password').value = 'wrong'; document.querySelector('#board-login-form').requestSubmit(document.querySelector('#board-login-form button'))"
    Wait-Js "document.querySelector('#board-login-error').textContent.includes('not correct')"
    Browser-Assert (Js "document.querySelector('#board-published').hidden") 'An incorrect organizer password does not unlock the leaderboard'
    $null = Js "document.querySelector('#board-password').value = 'browser-only-fixture'; document.querySelector('#board-login-form').requestSubmit(document.querySelector('#board-login-form button'))"
    Wait-Js "!document.querySelector('#board-published')?.hidden && document.querySelector('#board-rows')?.children.length === 3"
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr').length === 3") 'Shared deadline reveals every returned participant'
    Browser-Assert (Js "!document.body.textContent.includes('REDMOND') && document.querySelectorAll('.board-table thead th').length === 6") 'Organizer leaderboard does not display workplace ID columns or historical identifiers'
    Browser-Assert (Js "document.querySelector('.celebration-burst') !== null") 'Published team results trigger a brief celebration'
    Browser-Assert (Js "document.querySelector('[data-party-lounge], #party-console, #party-cloud') === null && document.querySelector('#board-search') !== null") 'The leaderboard has its own results explorer, with no home-page comedy panels'
    $null = Js "window.searchName=document.querySelectorAll('#board-rows th')[1].textContent; document.querySelector('#board-search').value=window.searchName.toUpperCase(); document.querySelector('#board-search').dispatchEvent(new Event('input'))"
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr:not([hidden])').length === 1 && document.querySelector('#board-rows tr:not([hidden]) th').textContent === window.searchName && document.querySelectorAll('.winner-card').length === 3") 'Organizer search is case-insensitive and filters rows without changing the podium'
    $null = Js "document.querySelector('#board-search').value='no such participant'; document.querySelector('#board-search').dispatchEvent(new Event('input'))"
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr:not([hidden])').length === 0 && !document.querySelector('#board-search-empty').hidden") 'An unmatched search has a clear empty state, not fictional results'
    $null = Js "document.querySelector('#board-search').value=''; document.querySelector('#board-search').dispatchEvent(new Event('input')); document.querySelector('#board-density').click()"
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr:not([hidden])').length === 3 && document.querySelector('#board-table-wrap').classList.contains('is-compact') && document.querySelector('#board-density').getAttribute('aria-pressed') === 'true'") 'Clearing search restores every rank and the row-density control changes the view'
    $null = Js "document.querySelector('#board-density').click()"
    Browser-Assert (Js "document.querySelector('#board-rows').textContent.includes('<img src=x') && document.querySelectorAll('#board-rows img').length === 0") 'Published display names cannot create HTML'
    Browser-Assert (Js "document.querySelectorAll('.winner-card').length === 3 && document.querySelector('.winner-card.medal-gold').textContent.includes('39s') && document.querySelector('.winner-card.medal-silver').textContent.includes('51s') && document.querySelector('.winner-card.medal-bronze').textContent.includes('20s')") 'Organizer podium shows gold, silver and bronze in server score-first and time-second order'
    Browser-Assert (Js "document.querySelector('#winner-podium').textContent.includes('<img src=x') && document.querySelectorAll('#winner-podium img').length === 0 && document.querySelectorAll('#board-rows .time-cell').length === 3") 'Podium escapes names and leaderboard includes each server-measured time'
    Browser-Assert (Js "getComputedStyle(document.querySelector('.medal-emblem')).animationName === 'medal-glow'") 'Winner medals have a lively glow'
    $null = Js "document.querySelector('#medal-motion').click()"
    Browser-Assert (Js "getComputedStyle(document.querySelector('.medal-emblem')).animationName === 'none' && document.querySelector('#medal-motion').getAttribute('aria-pressed') === 'true'") 'Organizer can pause the looping medal glow'
    $null = Js "document.querySelector('#medal-motion').click(); window.originalMedal = document.querySelector('.medal-emblem'); window.originalPolls = window.fixtureCalls.filter(x => x === 'quiz_leaderboard').length"
    Wait-Js "window.fixtureCalls.filter(x => x === 'quiz_leaderboard').length > window.originalPolls"
    Browser-Assert (Js "document.querySelector('.medal-emblem') === window.originalMedal") 'Organizer authentication polling does not recreate medals or restart their animations'
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'reduce' }) }
    Wait-Js "document.querySelector('#medal-motion').hidden"
    Browser-Assert (Js "getComputedStyle(document.querySelector('.medal-emblem')).animationName === 'none'") 'Reduced-motion preference makes medals still'
    $null = Cdp 'Emulation.setEmulatedMedia' @{ features = @(@{ name = 'prefers-reduced-motion'; value = 'no-preference' }) }
    Screenshot 'winner-medals-desktop'
    Wait-Js "!document.querySelector('#my-review').hidden"
    Browser-Assert (Js "document.querySelectorAll('#my-review .review-item').length === 10") 'Participant gets their own post-deadline answer review'
    $null = Js "document.querySelector('#board-search').value='___no_matching_name___'; document.querySelector('#board-search').dispatchEvent(new Event('input')); window.csvBlob = null; window.URL.createObjectURL = b => { window.csvBlob = b; return 'blob:fixture'; }; HTMLAnchorElement.prototype.click = function(){}; document.querySelector('#download-board').click()"
    Browser-Assert (Js "(await window.csvBlob.text()).includes(`"'\u003dSpreadsheet Pal`")") 'Leaderboard CSV neutralizes spreadsheet formulas'
    Browser-Assert (Js "!(await window.csvBlob.text()).includes('REDMOND') && !(await window.csvBlob.text()).includes('sc-legacy-hidden')") 'Organizer CSV excludes historical workplace IDs as well as the removed column'
    Browser-Assert (Js "(await window.csvBlob.text()).includes('Medal') && (await window.csvBlob.text()).includes('Time taken') && (await window.csvBlob.text()).includes('Gold') && (await window.csvBlob.text()).includes('39s')") 'Leaderboard CSV preserves medal awards and time taken'
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr:not([hidden])').length === 0 && (await window.csvBlob.text()).includes('Bronze Pal') && (await window.csvBlob.text()).includes('Spreadsheet Pal') && (await window.csvBlob.text()).includes('39s')") 'Even a search hiding every row still exports the complete authorized round'
    $null = Js "document.querySelector('#board-search').value=''; document.querySelector('#board-search').dispatchEvent(new Event('input'))"
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 320; height = 844; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'Mobile leaderboard has no page overflow'
    Screenshot 'shared-leaderboard-mobile'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.rows = [{rank:1,name:'Gold Pal',score:10,total:10,answered:10,submitted:true,elapsedMs:39000},{rank:2,name:'Silver One',score:10,total:10,answered:10,submitted:true,elapsedMs:51000},{rank:2,name:'Silver Two',score:10,total:10,answered:10,submitted:true,elapsedMs:51000},{rank:3,name:'Bronze Timeout',score:10,total:10,answered:10,submitted:false,elapsedMs:180000}]; localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelectorAll('.medal-silver .winner-people li').length === 2"
    Browser-Assert (Js "document.querySelector('.winner-card.medal-silver').getAttribute('aria-label') === 'Shared Silver medal' && document.querySelector('.winner-card.medal-bronze').textContent.includes('180s') && document.documentElement.scrollWidth <= innerWidth") 'Exact ties share a medal card and unfinished players retain a full-time medal on mobile'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.rows[2].rank = 3; s.rows[2].elapsedMs = 51001; s.rows[3].rank = 4; localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelector('.winner-card.medal-bronze').textContent.includes('51.001s')"
    Browser-Assert (Js "!document.querySelector('#winner-podium').textContent.includes('Bronze Timeout') && document.querySelectorAll('#board-rows tr').length === 4") 'Millisecond differences stay visible and fourth place remains in the full leaderboard but not the podium'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.rows = s.rows.slice(0,1); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelectorAll('.winner-card').length === 1"
    Browser-Assert (Js "document.querySelectorAll('.winner-card.medal-silver, .winner-card.medal-bronze').length === 0") 'A smaller round never fabricates silver or bronze winners'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.rows = []; localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelector('#board-winners').hidden"
    Browser-Assert (Js "document.querySelectorAll('.winner-card').length === 0 && document.querySelector('#board-rows').textContent.includes('No participants')") 'An empty round shows no fictional winners'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); delete s.rows; localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelectorAll('.winner-card').length === 3"
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.adminValid = false; localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "!document.querySelector('#board-access').hidden && document.querySelectorAll('#board-rows tr').length === 0"
    Browser-Assert (Js "document.querySelector('#board-published').hidden && document.querySelector('#my-review').hidden && document.querySelector('#winner-podium').children.length === 0 && document.querySelector('#board-search').value === '' && document.querySelector('#board-filter-count').textContent === ''") 'Revoked organizer access clears results, winners, search state, and private review'
    $null = Js "document.querySelector('#board-password').value = 'browser-only-fixture'; document.querySelector('#board-login-form').requestSubmit(document.querySelector('#board-login-form button'))"
    Wait-Js "!document.querySelector('#board-published').hidden"
    $null = Js "document.querySelector('#board-logout').click()"
    Wait-Js "!document.querySelector('#board-access').hidden && JSON.parse(localStorage.getItem('test-shared-state')).adminValid === false"
    Browser-Assert (Js "document.querySelectorAll('#board-rows tr').length === 0 && document.querySelector('#winner-podium').children.length === 0 && sessionStorage.getItem('patchparty-organizer') === null") 'Organizer logout clears results and winners, removes the browser token, and revokes the server session'
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#edition')?.textContent.includes('COMPLETE')"
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.endsAt = new Date(Date.now() + 2500).toISOString(); s.submittedAt = null; s.questionIndex = 0; s.questionStartedAt = new Date().toISOString(); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    $null = Cdp 'Page.reload'
    Wait-Js "document.querySelector('#play-open')?.textContent.includes('Continue')"
    $null = Js "document.querySelector('#play-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open"
    Browser-Assert (Js "document.querySelector('#quiz-dialog').scrollWidth <= document.querySelector('#quiz-dialog').clientWidth") 'Mobile shared quiz fits its dialog'
    Wait-Js "location.pathname.endsWith('finish.html') && document.querySelector('#finish-thanks')?.hidden === false"
    Browser-Assert (Js "document.documentElement.scrollWidth <= innerWidth") 'An unfinished quiz reaches the same thank-you at expiry and fits on mobile'
    Screenshot 'team-thank-you-mobile'
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#edition')?.textContent.includes('COMPLETE')"
    $null = Js "var s=JSON.parse(localStorage.getItem('test-shared-state')); s.emailEnabled=true; localStorage.setItem('test-shared-state',JSON.stringify(s)); document.querySelector('#organizer-open').click(); document.querySelector('#organizer-password').value='browser-only-fixture'; document.querySelector('#organizer-form').requestSubmit(document.querySelector('#organizer-form button'))"
    Wait-Js "!document.querySelector('#organizer-controls').hidden"
    Browser-Assert (Js "document.querySelector('#results-email-status, #email-results') === null && !document.querySelector('#organizer-dialog').textContent.toLowerCase().includes('email') && document.querySelector('#organizer-dialog').scrollWidth <= document.querySelector('#organizer-dialog').clientWidth") 'Completed-round organizer controls remain email-free and fit on mobile even with the sender enabled'
    Browser-Assert (Js "!document.querySelector('#new-round').disabled && document.querySelector('#start-round').disabled && JSON.parse(localStorage.getItem('test-shared-state')).emailRecipient === 'manager@example.com' && !window.fixtureCalls.includes('quiz_admin_queue_email')") 'Completed rounds keep new-lobby controls without changing email settings or triggering manual delivery'
    Screenshot 'organizer-controls-mobile'
    $null = Cdp 'Page.navigate' @{ url = ($base + 'finish.html') }
    Wait-Js "document.querySelector('#finish-error')?.textContent.includes('Open this page from your quiz round')"
    Browser-Assert (Js "document.querySelector('#finish-thanks').hidden && !document.querySelector('#thank-you-image').hasAttribute('src')") 'A missing round never fabricates completion or displays the meme'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    $null = Js "localStorage.setItem('test-shared-state', JSON.stringify({phase:'active', joined:true, name:'Timer Pal', answers:{}, questionIndex:0, startsAt:new Date().toISOString(), questionStartedAt:new Date().toISOString(), endsAt:new Date(Date.now()+150000).toISOString()})); sessionStorage.removeItem('patchparty-organizer')"
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#play-open')?.textContent.includes('Continue')"
    $null = Js "document.querySelector('#play-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open"
    $null = Js "window.initialQuestionDeadline = JSON.parse(localStorage.getItem('test-shared-state')).questionStartedAt"
    Wait-Js "document.querySelector('#quiz-question-number').textContent.includes('QUESTION 02')" 20
    Browser-Assert (Js "JSON.parse(localStorage.getItem('test-shared-state')).answers.q01 === undefined && document.querySelector('#answers-count').textContent === '0 of 10 answered'") 'An actual 15-second timeout advances automatically with no invented answer'
    Wait-Js "!document.querySelector('#quiz-next').disabled"
    $null = Js "document.querySelector('.answer-option input').click()"
    Wait-Js "!document.querySelector('#quiz-next').disabled"
    $null = Js "document.querySelector('#quiz-next').click()"
    Wait-Js "document.querySelector('#quiz-question-number').textContent.includes('QUESTION 03') && !document.querySelector('#quiz-next').disabled"
    Browser-Assert (Js "Number(document.querySelector('#quiz-timer').textContent.split(':')[1]) >= 14 && JSON.parse(localStorage.getItem('test-shared-state')).answers.q02 === 0") 'Players can advance early after a saved answer and receive a fresh question timer'
    $deadline = Js "JSON.parse(localStorage.getItem('test-shared-state')).questionStartedAt"
    $null = Cdp 'Page.reload'
    Wait-Js "document.querySelector('#play-open')?.textContent.includes('Continue')"
    $null = Js "document.querySelector('#play-open').click()"
    Wait-Js "document.querySelector('#quiz-dialog').open && document.querySelector('#quiz-question-number').textContent.includes('QUESTION 03')"
    Browser-Assert ((Js "JSON.parse(localStorage.getItem('test-shared-state')).questionStartedAt") -eq $deadline) 'Reload resumes the current question without resetting its timer'
    Screenshot 'question-timer-desktop'
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 320; height = 750; deviceScaleFactor = 1; mobile = $true }
    Browser-Assert (Js "document.querySelector('#quiz-dialog').scrollWidth <= document.querySelector('#quiz-dialog').clientWidth && document.querySelector('.timer').getBoundingClientRect().right <= innerWidth") 'The question timer and quiz controls fit a narrow mobile screen'
    Assert-QuizScreen 'Live mobile question, every answer, timer and Next are visible together without scrolling'
    Screenshot 'question-timer-mobile'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.questionStartedAt = new Date(Date.now()-31000).toISOString(); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "document.querySelector('#quiz-question-number').textContent.includes('QUESTION 05')"
    Browser-Assert (Js "document.querySelector('#answers-count').textContent === '1 of 10 answered'") 'Resuming after multiple deadlines skips expired questions while retaining saved answers'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.questionIndex = 9; s.questionStartedAt = new Date(Date.now()-14000).toISOString(); localStorage.setItem('test-shared-state', JSON.stringify(s))"
    Wait-Js "location.pathname.endsWith('finish.html') && document.readyState === 'complete' && document.querySelector('#finish-countdown')?.textContent.includes(':')"
    Browser-Assert (Js "!document.querySelector('#finish-waiting').hidden && document.querySelector('#finish-thanks').hidden") 'Final-question timeout ends the quiz but keeps results behind the publication gate'
    $null = Js "var s = JSON.parse(localStorage.getItem('test-shared-state')); s.endsAt = new Date(Date.now()-1000).toISOString(); localStorage.setItem('test-shared-state',JSON.stringify(s)); localStorage.removeItem('patchparty-comedy-mini-console')"
    $null = Cdp 'Page.navigate' @{ url = $base }
    Wait-Js "document.querySelector('#edition')?.textContent.includes('COMPLETE')"
    Browser-Assert (Js "document.querySelector('#party-console').open && getComputedStyle(document.querySelector('#party-console')).position === 'static' && document.querySelector('.hero').contains(document.querySelector('#party-console')) && document.documentElement.scrollWidth <= innerWidth && document.querySelector('[data-party-lounge]').scrollWidth <= document.querySelector('[data-party-lounge]').clientWidth && !document.querySelector('.party-name')") 'Mobile keeps the compact window in the home hero and the cloud fits without a name list'
    $null = Js "document.querySelector('#party-console summary').click()"
    Browser-Assert (Js "!document.querySelector('#party-console').open && document.querySelector('#party-console').getBoundingClientRect().height < 90") 'Collapsing the mobile window releases its page space'
    $null = Js "document.querySelector('#party-console summary').click()"
    Browser-Assert (Js "document.querySelector('#party-console').open && document.querySelector('#party-console').getBoundingClientRect().left >= 0 && document.querySelector('#party-console').getBoundingClientRect().right <= innerWidth && document.querySelector('#party-console').getBoundingClientRect().height < 340") 'The dancing Hindi window stays small and fully inside a 320px mobile viewport'
    Screenshot 'team-comedy-mobile'
    $null = Js "document.querySelector('#organizer-open').click(); document.querySelector('#organizer-password').value='browser-only-fixture'; document.querySelector('#organizer-form').requestSubmit(document.querySelector('#organizer-form button[type=submit]'))"
    Wait-Js "!document.querySelector('#organizer-controls').hidden && !document.querySelector('#new-round').disabled"
    $null = Js "window.beforeRebootJoke=document.querySelector('#party-crew-joke').textContent; window.beforeRebootScene=document.querySelector('#party-manager-dialogue').textContent; document.querySelector('#new-round').click()"
    Wait-Js "document.querySelector('#party-lobby-status').textContent.includes('Fresh lobby') && document.querySelector('#edition').textContent === 'LOBBY OPEN'"
    Browser-Assert (Js "document.querySelector('#party-crew-joke').textContent !== window.beforeRebootJoke && document.querySelector('#party-manager-dialogue').textContent !== window.beforeRebootScene && document.querySelector('#joined-count').textContent === '0' && window.fixtureCalls.includes('quiz_admin_create_round')") 'An organizer lobby refresh deploys a fresh Hindi scene and teammate joke without inventing registered players'
    $null = Js "document.querySelector('[data-close=organizer-dialog]').click()"
    $null = Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1440; height = 1150; deviceScaleFactor = 1; mobile = $false }
    Screenshot 'team-comedy-desktop'
    Browser-Assert ($script:browserErrors.Count -eq 0) ('No uncaught JavaScript errors: ' + ($script:browserErrors -join ', '))
    Write-Host "All $script:browserChecks shared-browser checks passed."
} catch {
    if ($script:socket -and $script:socket.State -eq [Net.WebSockets.WebSocketState]::Open) {
        Write-Host (Js "JSON.stringify({url:location.href,hidden:document.hidden,status:document.querySelector('#board-status')?.textContent,state:localStorage.getItem('test-shared-state'),calls:window.fixtureCalls,now:Date.now(),ready:document.readyState,errors:document.querySelector('#quiz-error')?.textContent,viewport:innerWidth,pageWidth:document.documentElement.scrollWidth})")
        Write-Host ($script:browserErrors -join "`n")
    }
    throw
} finally {
    if ($script:socket) {
        if ($script:socket.State -eq [Net.WebSockets.WebSocketState]::Open) { try { $null = Cdp 'Browser.close' } catch {} }
        $script:socket.Dispose()
    }
    if ($browserProcess -and -not $browserProcess.HasExited) { Stop-Process -Id $browserProcess.Id -ErrorAction SilentlyContinue }
    if ($hostProcess -and -not $hostProcess.HasExited) { Stop-Process -Id $hostProcess.Id -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 500
    if (Test-Path $profile) { Remove-Item -LiteralPath $profile -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($file in @("$serverLog.out", "$serverLog.err")) { if (Test-Path $file) { Remove-Item -LiteralPath $file -Force } }
}
