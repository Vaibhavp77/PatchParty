param([Parameter(Mandatory = $true)][string]$PostgresBin)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$fixture = Join-Path $PSScriptRoot ('.database-' + [guid]::NewGuid().ToString('N'))
$pgData = Join-Path $fixture 'database'
$psql = Join-Path $PostgresBin 'psql.exe'
$pgctl = Join-Path $PostgresBin 'pg_ctl.exe'
$script:databaseChecks = 0
$started = $false
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()

function Db-Assert($condition, [string]$message) {
    if (-not $condition) { throw "DATABASE FAIL: $message" }
    $script:databaseChecks++
    Write-Host "DATABASE PASS: $message"
}
function Literal([string]$text) { return "'" + $text.Replace("'", "''") + "'" }
function Sql([string]$query, [string]$role = 'anon') {
    $ErrorActionPreference = 'Continue'
    $queryFile = Join-Path $fixture 'query.sql'
    [IO.File]::WriteAllText($queryFile, "set role $role; $query", [Text.UTF8Encoding]::new($false))
    $output = & $psql -X -w -h '127.0.0.1' -p $port -U postgres -d postgres -v 'ON_ERROR_STOP=1' -q -A -t -f $queryFile 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw $output }
    return $output.Trim()
}
function Json([string]$query, [string]$role = 'anon') {
    return (Sql $query $role | ConvertFrom-Json)
}
function Must-Fail([string]$query, [string]$pattern, [string]$message, [string]$role = 'anon') {
    $failed = $false
    try { $null = Sql $query $role }
    catch {
        if ($_.Exception.Message -notmatch $pattern) { throw }
        $failed = $true
    }
    Db-Assert $failed $message
}
function Install-Schema {
    $output = & $psql -X -w -h '127.0.0.1' -p $port -U postgres -d postgres -v 'ON_ERROR_STOP=1' -q -f (Join-Path $root 'supabase\setup.sql') 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw $output }
}

try {
    $env:PGCLIENTENCODING = 'UTF8'
    [void][IO.Directory]::CreateDirectory($fixture)
    & (Join-Path $PostgresBin 'initdb.exe') -D $pgData -U postgres --auth-local=trust --auth-host=trust --encoding=UTF8 --no-locale | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Test database initialization failed.' }
    $startup = Start-Process -FilePath $pgctl -ArgumentList "-D `"$pgData`" -l `"$(Join-Path $fixture 'postgres.log')`" -o `"-h 127.0.0.1 -p $port`" -w start" -RedirectStandardOutput (Join-Path $fixture 'startup.out') -RedirectStandardError (Join-Path $fixture 'startup.err') -PassThru
    $startup.WaitForExit()
    if ($startup.ExitCode -ne 0) { throw 'Test database startup failed.' }
    $started = $true
    $null = Sql 'create role anon nologin; create role authenticated nologin; create role service_role nologin;' postgres
    Install-Schema
    Install-Schema
    Db-Assert ($null -eq (Json 'select public.quiz_get_round();').round) 'Fresh project has no invented round or fake results'
    Must-Fail "select public.quiz_set_organizer_password('not-a-real-password-12345');" 'permission denied' 'Anonymous callers cannot configure the organizer password'
    Must-Fail 'select * from quiz_private.players;' 'permission denied' 'Private player data cannot be read directly'
    $null = Sql "select public.quiz_set_organizer_password('local-test-password-not-for-production');" postgres
    Db-Assert ((Json "select public.quiz_admin_login('wrong');").error -match 'not correct') 'Incorrect organizer password is rejected'
    $admin = (Json "select public.quiz_admin_login('local-test-password-not-for-production');").token
    Db-Assert ([bool]$admin) 'Organizer can obtain a server-side session'
    Must-Fail "select public.quiz_admin_set_email(gen_random_uuid(), 'manager@example.com');" 'permission denied' 'Public clients cannot change the email recipient'
    Must-Fail "select public.quiz_admin_set_email('$admin', 'other@example.com');" 'permission denied' 'Even an organizer browser session cannot redirect the saved recipient through the legacy API'
    Must-Fail "select public.quiz_admin_set_email(gen_random_uuid(), 'manager@example.com');" 'session expired' 'Backend recipient configuration still requires organizer authentication' service_role
    Must-Fail "select public.quiz_admin_set_email('$admin', 'invalid');" 'valid recipient' 'Invalid email recipients are rejected' service_role
    $emailConfig = Json "select public.quiz_admin_set_email('$admin', 'manager@example.com');" service_role
    Db-Assert ($emailConfig.email.recipient -eq 'manager@example.com' -and -not $emailConfig.email.enabled) 'Recipient is saved privately without falsely enabling an unconnected email service'
    Must-Fail 'select * from quiz_private.email_settings;' 'permission denied' 'Participants cannot read the manager email address'
    Must-Fail 'select public.quiz_email_claim();' 'permission denied' 'Public callers cannot claim private results for email'
    $null = Sql 'update quiz_private.email_settings set enabled = true where singleton;' postgres
    $source = @(Get-Content (Join-Path $root 'questions.json') -Raw | ConvertFrom-Json)
    $firstQuestions = ConvertTo-Json -InputObject @($source | Select-Object -First 10) -Depth 10 -Compress
    $nextQuestions = ConvertTo-Json -InputObject @($source | Select-Object -Skip 10 -First 10) -Depth 10 -Compress
    Must-Fail "select public.quiz_admin_create_round(gen_random_uuid(), $(Literal $firstQuestions)::jsonb);" 'session expired' 'Creating a shared round requires a valid organizer session'
    $round = (Json "select public.quiz_admin_create_round('$admin', $(Literal $firstQuestions)::jsonb);").id
    $lobby = Json 'select public.quiz_get_round();'
    Db-Assert ($lobby.round.status -eq 'lobby' -and $lobby.round.questions.Count -eq 0) 'Lobby hides questions before the shared start'
    Must-Fail "select public.quiz_join_round('$round', '   ');" 'display name' 'Blank display names are rejected'
    Must-Fail "select public.quiz_join_round('$round', repeat('x', 41));" 'display name' 'Display names stay limited to 40 characters'
    $players = @()
    $players += Json "select public.quiz_join_round('$round', 'Test Pal 01');"
    Db-Assert ([bool]$players[0].memberToken) 'A participant joins with only a display name and receives a resume token'
    $null = Sql "alter table quiz_private.players add column redmond_id text;
      update quiz_private.players set redmond_id = 'REDMOND\sc-legacy-hidden';" postgres
    Must-Fail "select public.quiz_join_round('$round', 'test pal 01');" 'already in this round' 'Duplicate display names are rejected case-insensitively'
    for ($i = 2; $i -le 27; $i++) {
        $name = 'Test Pal {0:00}' -f $i
        $players += Json "select public.quiz_join_round('$round', '$name');"
    }
    Db-Assert ((Json 'select public.quiz_get_round();').round.joined -eq 27) 'All 27 participants can join one shared lobby'
    Must-Fail "select public.quiz_join_round('$round', 'Player 28');" '27 places' 'The shared round enforces its 27-player capacity'
    $token = $players[0].memberToken
    Must-Fail "select public.quiz_save_answer('$token', 'q01', 0);" 'Wait for' 'Answers are rejected before the organizer starts'
    $start = Json "select public.quiz_admin_start_round('$admin', '$round');"
    Db-Assert (([datetimeoffset]$start.endsAt - [datetimeoffset]$start.startsAt).TotalSeconds -eq 150) 'Ten 15-second questions replace the old 180-second round'
    Db-Assert ($null -eq (Json 'select public.quiz_email_claim();' service_role)) 'Automatic delivery cannot claim results before the shared deadline'
    Must-Fail "select public.quiz_admin_queue_email('$admin', '$round');" 'after the shared deadline' 'Manual email cannot bypass the shared deadline either'
    $active = Json "select public.quiz_get_round('$token');"
    Db-Assert ($active.round.questions.Count -eq 10 -and -not ($active.round.questions[0].PSObject.Properties.Name -contains 'answer')) 'Active round returns questions without the database answer key'
    Db-Assert ($active.round.questionSeconds -eq 15 -and $active.player.questionIndex -eq 0 -and
      ([datetimeoffset]$active.player.questionEndsAt - [datetimeoffset]$start.startsAt).TotalSeconds -eq 15) 'The first question has its own exact 15-second server deadline'
    Must-Fail "select public.quiz_admin_create_round('$admin', $(Literal $nextQuestions)::jsonb);" 'round is running' 'Organizer cannot replace questions during an active timer'
    Must-Fail "select public.quiz_save_answer('$token', 'q99999', 0);" 'Invalid answer' 'Unassigned questions cannot be answered'
    Must-Fail "select public.quiz_save_answer('$token', 'q01', 4);" 'Invalid answer' 'Invalid choice indexes are rejected'
    Must-Fail "select public.quiz_leaderboard('$round');" 'session expired' 'Anonymous callers cannot access the leaderboard before the deadline'
    Must-Fail "select public.quiz_leaderboard('$round', '$token');" 'session expired' 'A participant token cannot be used as an organizer token'
    $hidden = Json "select public.quiz_leaderboard('$round', '$admin');"
    Db-Assert (-not $hidden.published -and -not ($hidden.PSObject.Properties.Name -contains 'rows')) 'Leaderboard exposes no scores before the deadline'
    Must-Fail "select public.quiz_my_result('$token');" 'after the shared timer' 'Personal results are also locked before the deadline'
    Must-Fail "select public.quiz_save_answer('$token', 'q02', 0);" 'question is locked' 'Players cannot answer future questions before reaching them'
    Must-Fail "select public.quiz_next_question('$token', 'q01');" 'Select an answer' 'Moving ahead early requires a saved answer'
    Must-Fail "select public.quiz_submit_round('$token');" 'Finish the current questions' 'The old submit endpoint cannot bypass the question sequence'
    $null = Json "select public.quiz_save_answer('$token', 'q01', $($source[0].answer));"
    $moved = Json "select public.quiz_next_question('$token', 'q01');"
    Db-Assert ($moved.player.questionIndex -eq 1 -and
      ([datetimeoffset]$moved.player.questionEndsAt - [datetimeoffset]$moved.serverNow).TotalSeconds -gt 14) 'A saved answer permits moving ahead early with a fresh 15-second timer'
    Must-Fail "select public.quiz_save_answer('$token', 'q01', 1);" 'question is locked' 'Completed questions cannot be changed by an old page or direct request'
    Db-Assert ((Json "select public.quiz_next_question('$token', 'q01');").player.questionIndex -eq 1) 'Retrying the same advance request does not skip another question'
    $resumed = Json "select public.quiz_get_round('$token');"
    Db-Assert ($resumed.player.questionEndsAt -eq $moved.player.questionEndsAt) 'Refreshing preserves the authoritative question deadline'
    foreach ($question in ($source | Select-Object -Skip 1 -First 9)) {
        $null = Json "select public.quiz_save_answer('$token', '$($question.id)', $($question.answer));"
        if ($question.id -ne $source[9].id) { $null = Json "select public.quiz_next_question('$token', '$($question.id)');" }
    }
    Db-Assert (@((Json "select public.quiz_get_round('$token');").player.answers.PSObject.Properties).Count -eq 10) 'Each selected answer is persisted before final submission'
    $second = $players[1].memberToken
    $index = 0
    foreach ($question in ($source | Select-Object -First 10)) {
        $choice = if ($index -lt 2) { ($question.answer + 1) % 4 } else { $question.answer }
        $null = Json "select public.quiz_save_answer('$second', '$($question.id)', $choice);"
        if ($index -lt 9) { $null = Json "select public.quiz_next_question('$second', '$($question.id)');" }
        $index++
    }
    $expiring = $players[2].memberToken
    $null = Sql "update quiz_private.players set question_started_at = clock_timestamp() - interval '16 seconds' where member_token = '$expiring';" postgres
    Must-Fail "select public.quiz_save_answer('$expiring', 'q01', 0);" 'question is locked' 'Expired answers are rejected even without any browser navigation'
    $expired = Json "select public.quiz_get_round('$expiring');"
    Db-Assert ($expired.player.questionIndex -eq 1 -and @($expired.player.answers.PSObject.Properties).Count -eq 0) 'An unanswered question automatically expires without inventing an answer'
    $null = Sql "update quiz_private.players set question_started_at = clock_timestamp() - interval '46 seconds' where member_token = '$expiring';" postgres
    Db-Assert ((Json "select public.quiz_get_round('$expiring');").player.questionIndex -eq 4) 'Inactive tabs catch up across multiple expired questions instead of pausing the clock'
    $null = Sql "update quiz_private.players set question_index = 9, question_started_at = clock_timestamp() - interval '16 seconds' where member_token = '$expiring';" postgres
    Db-Assert ((Json "select public.quiz_get_round('$expiring');").player.questionIndex -eq 10) 'The final question expires into a completed quiz without requiring Finish'
    Must-Fail "select public.quiz_save_answer('$expiring', 'q10', 0);" 'question is locked' 'Final-question expiry cannot be bypassed while the publication window is still open'
    $null = Json "select public.quiz_submit_round('$token');"
    Must-Fail "select public.quiz_save_answer('$token', 'q01', 1);" 'already final' 'An early final submission cannot be changed'
    Db-Assert (-not (Json "select public.quiz_leaderboard('$round', '$admin');").published) 'Early completion does not publish scores ahead of everyone else'
    $null = Sql "with t as materialized (select clock_timestamp() as at) update quiz_private.rounds set starts_at = t.at - interval '151 seconds', ends_at = t.at - interval '1 second' from t where id = '$round';" postgres
    Must-Fail "select public.quiz_save_answer('$second', 'q01', 0);" 'Time is up' 'The database rejects answers after the shared deadline'
    Must-Fail "select public.quiz_join_round('$round', 'Late Arrival');" 'round has ended' 'Joining after the deadline is rejected'
    Must-Fail "select public.quiz_leaderboard('$round');" 'session expired' 'Anonymous callers cannot access results even after the deadline'
    Must-Fail "select public.quiz_leaderboard('$round', gen_random_uuid());" 'session expired' 'A forged organizer token cannot access published scores or IDs'
    $status = Json "select public.quiz_round_status('$round');"
    Db-Assert ($status.published -and @($status.PSObject.Properties.Name | Where-Object { $_ -notin @('roundId', 'endsAt', 'published', 'serverNow') }).Count -eq 0) 'Public finish status reveals no names, scores, or answer records'
    $board = Json "select public.quiz_leaderboard('$round', '$admin');"
    Db-Assert ($board.published -and $board.rows.Count -eq 27) 'The deadline makes all 27 results available only to the organizer'
    Db-Assert (($board.rows | ConvertTo-Json -Depth 10) -notmatch 'redmondId|sc-legacy-hidden') 'Organizer results omit historical workplace identifiers entirely'
    Db-Assert ($board.rows[0].score -eq 10 -and $board.rows[0].name -eq 'Test Pal 01') 'Server scoring ranks a fully correct participant first'
    $autoFinished = $board.rows | Where-Object name -eq 'Test Pal 02'
    Db-Assert ($autoFinished.score -eq 8 -and -not $autoFinished.submitted) 'Saved answers count even if the player never clicks Finish or closes the page'
    $unanswered = $board.rows | Where-Object name -eq 'Test Pal 03'
    Db-Assert ($unanswered.score -eq 0 -and $unanswered.answered -eq 0) 'Unanswered questions score zero'
    Db-Assert (-not ($board.rows[0].PSObject.Properties.Name -contains 'member_token') -and -not ($board.rows[0].PSObject.Properties.Name -contains 'answers')) 'Published leaderboard does not expose participant tokens or individual answer records'
    $mine = Json "select public.quiz_my_result('$token');"
    Db-Assert ($mine.questions.Count -eq 10 -and $mine.answers.q01 -eq $source[0].answer) 'A participant can review their own answers after the deadline'
    Must-Fail 'select public.quiz_my_result(gen_random_uuid());' 'not found' 'An unknown participant token cannot retrieve a review'
    $null = Sql "update quiz_private.players p set
      answers = (select answers from quiz_private.players where member_token = '$token'),
      submitted_at = case p.name
        when 'Test Pal 01' then r.starts_at + interval '39 seconds'
        when 'Test Pal 03' then r.starts_at + interval '51 seconds'
        when 'Test Pal 04' then r.starts_at + interval '51 seconds'
        else null end
      from quiz_private.rounds r where p.round_id = r.id and r.id = '$round'
        and p.name in ('Test Pal 01', 'Test Pal 03', 'Test Pal 04', 'Test Pal 06');
      update quiz_private.players p set
        answers = (select answers - 'q01' from quiz_private.players where member_token = '$token'),
        submitted_at = r.starts_at + interval '10 seconds'
      from quiz_private.rounds r where p.round_id = r.id and r.id = '$round' and p.name = 'Test Pal 05';" postgres
    $ranked = Json "select public.quiz_leaderboard('$round', '$admin');"
    Db-Assert ($ranked.rows[0].name -eq 'Test Pal 01' -and $ranked.rows[0].rank -eq 1 -and $ranked.rows[0].elapsedMs -eq 39000 -and
      $ranked.rows[1].name -eq 'Test Pal 03' -and $ranked.rows[1].rank -eq 2 -and $ranked.rows[1].elapsedMs -eq 51000) 'Equal 10/10 scores rank 39-second submissions ahead of 51-second submissions using server timestamps'
    Db-Assert ($ranked.rows[1].rank -eq $ranked.rows[2].rank -and $ranked.rows[2].name -eq 'Test Pal 04') 'Exact score-and-time ties share a rank and medal'
    $timedOutWinner = $ranked.rows | Where-Object name -eq 'Test Pal 06'
    $fasterLowerScore = $ranked.rows | Where-Object name -eq 'Test Pal 05'
    Db-Assert ($timedOutWinner.score -eq 10 -and $timedOutWinner.rank -eq 3 -and $timedOutWinner.elapsedMs -eq 150000 -and
      -not $timedOutWinner.submitted -and $fasterLowerScore.score -eq 9 -and $fasterLowerScore.rank -eq 4) 'Score outranks speed and unfinished players remain medal-eligible at the full 150 seconds'
    $null = Sql "update quiz_private.players p set submitted_at = r.starts_at + interval '51.001 seconds'
      from quiz_private.rounds r where p.round_id = r.id and r.id = '$round' and p.name = 'Test Pal 04';" postgres
    $precise = Json "select public.quiz_leaderboard('$round', '$admin');"
    Db-Assert ($precise.rows[2].elapsedMs -eq 51001 -and $precise.rows[2].rank -eq 3 -and $precise.rows[1].rank -eq 2) 'Millisecond differences break time ties instead of rounding distinct finishes into one medal'
    $null = Sql "update quiz_private.players p set submitted_at = r.starts_at + interval '51 seconds'
      from quiz_private.rounds r where p.round_id = r.id and r.id = '$round' and p.name = 'Test Pal 04';" postgres
    $emailJob = Json 'select public.quiz_email_claim();' service_role
    Db-Assert ($emailJob.roundId -eq $round -and $emailJob.recipient -eq 'manager@example.com' -and
        $emailJob.board.rows.Count -eq 27 -and $emailJob.questions.Count -eq 10 -and $emailJob.players.Count -eq 27) 'Deadline automatically queues a complete manager report, including unfinished participants and all recorded answers'
    Db-Assert ($emailJob.board.rows[0].elapsedMs -eq 39000 -and $emailJob.board.rows[1].rank -eq 2 -and $emailJob.board.rows[2].rank -eq 2) 'Automatic email uses the same server-ranked times and shared medals as the organizer leaderboard'
    Db-Assert (($emailJob | ConvertTo-Json -Depth 15) -notmatch 'redmondId|sc-legacy-hidden') 'Email jobs contain no workplace identifiers, including historical records'
    Db-Assert ($null -eq (Json 'select public.quiz_email_claim();' service_role)) 'Concurrent scheduler calls cannot claim the same delivery'
    Must-Fail "select public.quiz_email_complete('$round', '$($emailJob.claimToken)', 'sent', 'fake-message');" 'permission denied' 'Participants cannot forge an email-sent status'
    $null = Sql "select public.quiz_email_complete('$round', gen_random_uuid(), 'sent', 'fake-message');" service_role
    Db-Assert ((Json "select public.quiz_admin_status('$admin');").emailDelivery.status -eq 'sending') 'A stale acknowledgement cannot alter the current email claim'
    $null = Sql "select public.quiz_email_complete('$round', '$($emailJob.claimToken)', 'retry', null, 'Temporary provider error');" service_role
    Db-Assert ($null -eq (Json 'select public.quiz_email_claim();' service_role)) 'Temporary email failures respect retry backoff'
    $null = Sql "update quiz_private.email_deliveries set next_attempt_at = clock_timestamp() - interval '1 second' where round_id = '$round';" postgres
    $retryJob = Json 'select public.quiz_email_claim();' service_role
    Db-Assert ($retryJob.roundId -eq $round -and $retryJob.claimToken -ne $emailJob.claimToken) 'Retry retains the same round identity and obtains a fresh claim'
    $null = Sql "select public.quiz_email_complete('$round', '$($retryJob.claimToken)', 'sent', 'test-accepted-message');" service_role
    Db-Assert ((Json "select public.quiz_admin_queue_email('$admin', '$round');").status -eq 'sent' -and
        $null -eq (Json 'select public.quiz_email_claim();' service_role)) 'Accepted results emails cannot be queued or sent twice'
    Must-Fail "select public.quiz_admin_create_round('$admin', $(Literal $firstQuestions)::jsonb);" 'replace all ten' 'A refreshed lobby must replace all ten prior questions'
    $next = Json "select public.quiz_admin_create_round('$admin', $(Literal $nextQuestions)::jsonb);"
    Db-Assert ($next.id -ne $round -and (Json "select public.quiz_leaderboard('$round', '$admin');").rows.Count -eq 27) 'A new lobby preserves the previous organizer-only leaderboard'
    $null = Sql "create function public.quiz_leaderboard(uuid) returns jsonb language sql as 'select jsonb_build_object(''legacy'',true)';
      create function public.quiz_join_round(uuid,text,text) returns jsonb language sql as 'select jsonb_build_object(''legacy'',true)';" postgres
    $legacy = (Sql "insert into quiz_private.rounds(created_at, starts_at, ends_at, questions, question_seconds)
      values (clock_timestamp() - interval '1 day', '2020-01-01 00:00:00+00', '2020-01-01 00:03:00+00', $(Literal $firstQuestions)::jsonb, null) returning id;" postgres)
    $null = Sql "insert into quiz_private.players(round_id, name) values ('$legacy', 'Archived player');" postgres
    Install-Schema
    $legacyBoard = Json "select public.quiz_leaderboard('$legacy', '$admin');"
    Db-Assert ($legacyBoard.durationSeconds -eq 180 -and $legacyBoard.rows[0].elapsedMs -eq 180000 -and
      $null -eq $legacyBoard.questionSeconds) 'Archived three-minute rounds retain their original deadlines and ranking times'
    Db-Assert ((Json "select public.quiz_leaderboard('$round', '$admin');").rows.Count -eq 27) 'Re-running setup preserves existing results and historical registrations'
    Must-Fail "select public.quiz_admin_set_email('$admin', 'other@example.com');" 'permission denied' 'Re-running setup does not reopen browser recipient changes'
    Db-Assert ((Sql "select to_regprocedure('public.quiz_leaderboard(uuid)') is null and to_regprocedure('public.quiz_join_round(uuid,text,text)') is null and to_regprocedure('public.quiz_join_round(uuid,text)') is not null;" postgres) -eq 't') 'Migration removes old public results and workplace-ID join overloads while retaining name-only registration'
    $null = Json "select public.quiz_join_round('$($next.id)', 'On-time player');"
    $null = Json "select public.quiz_admin_start_round('$admin', '$($next.id)');"
    $null = Sql "with t as materialized (select clock_timestamp() as at) update quiz_private.rounds
      set starts_at = t.at - interval '140 seconds', ends_at = t.at + interval '10 seconds' from t where id = '$($next.id)';" postgres
    $lateToken = (Json "select public.quiz_join_round('$($next.id)', 'Late player');").memberToken
    $late = Json "select public.quiz_get_round('$lateToken');"
    Db-Assert ($late.player.questionIndex -eq 0 -and $late.player.questionEndsAt -eq $late.round.endsAt -and
      ([datetimeoffset]$late.player.questionEndsAt - [datetimeoffset]$late.serverNow).TotalSeconds -le 10) 'Late arrivals start their own first question but cannot extend the shared publication deadline'
    $null = Sql "with t as materialized (select clock_timestamp() as at) update quiz_private.rounds
      set starts_at = t.at - interval '151 seconds', ends_at = t.at - interval '1 second' from t where id = '$($next.id)';" postgres
    $newQuestions = @($source | Select-Object -Skip 360)
    $newScoringCorrect = $true
    for ($offset = 0; $offset -lt $newQuestions.Count; $offset += 10) {
        $batch = @($newQuestions | Select-Object -Skip $offset -First 10)
        foreach ($question in $batch) {
            $shift = [int]$question.id.Substring(1) % 4
            $originalOptions = @($question.options)
            $question.options = @(0..3 | ForEach-Object { $originalOptions[($_ - $shift + 4) % 4] })
            $question.answer = ([int]$question.answer + $shift) % 4
        }
        $payload = ConvertTo-Json -InputObject $batch -Depth 10 -Compress
        $batchRound = (Json "select public.quiz_admin_create_round('$admin', $(Literal $payload)::jsonb);").id
        $batchToken = (Json "select public.quiz_join_round('$batchRound', 'Expanded topic tester');").memberToken
        $null = Json "select public.quiz_admin_start_round('$admin', '$batchRound');"
        foreach ($question in $batch) {
            $null = Json "select public.quiz_save_answer('$batchToken', '$($question.id)', $($question.answer));"
            $null = Json "select public.quiz_next_question('$batchToken', '$($question.id)');"
        }
        $null = Sql "with t as materialized (select clock_timestamp() as at) update quiz_private.rounds set starts_at=t.at-interval '151 seconds', ends_at=t.at-interval '1 second' from t where id='$batchRound';" postgres
        $batchBoard = Json "select public.quiz_leaderboard('$batchRound', '$admin');"
        if (-not $batchBoard.published -or $batchBoard.rows[0].score -ne 10) { $newScoringCorrect = $false }
    }
    Db-Assert ($newQuestions.Count -eq 120 -and $newScoringCorrect) 'All 120 new-topic questions validate and score correctly on PostgreSQL with rotated choices'
    $null = Sql "select public.quiz_admin_logout('$admin');"
    Must-Fail "select public.quiz_leaderboard('$round', '$admin');" 'session expired' 'Signing out revokes organizer leaderboard access'
    Must-Fail "select public.quiz_admin_status('$admin');" 'session expired' 'Organizer logout revokes the database session'
    Write-Host "All $script:databaseChecks shared-database checks passed."
} finally {
    if ($started) { & $pgctl -D $pgData -m immediate -w stop | Out-Null }
    if (Test-Path $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
