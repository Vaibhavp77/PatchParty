$ErrorActionPreference = 'Stop'
$bankPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'questions.json'
$questions = @(Get-Content $bankPath -Raw | ConvertFrom-Json)
$areas = @(
    'Software Update Management', 'OSD', 'Application Management', 'Core Infrastructure',
    'Endpoint Protection', 'Device Compliance', 'MECM Console', 'Client and Content Management'
)
if ($questions.Count -lt 480) {
    throw "Expected at least 480 questions across the expanded topics; found $($questions.Count)."
}
if (@($questions.id | Sort-Object -Unique).Count -ne $questions.Count) {
    throw 'Question IDs must be unique.'
}
$prompts = @($questions | ForEach-Object { $_.prompt.Trim().ToLowerInvariant() })
if (@($prompts | Sort-Object -Unique).Count -ne $questions.Count) {
    throw 'Question prompts must be unique.'
}
foreach ($question in $questions) {
    if ($question.id -notmatch '^q[0-9]+$' -or
        [string]::IsNullOrWhiteSpace($question.category) -or
        [string]::IsNullOrWhiteSpace($question.prompt) -or $question.prompt.Length -gt 200 -or
        [string]::IsNullOrWhiteSpace($question.explanation) -or
        $question.options.Count -ne 4 -or
        @($question.options | Sort-Object -Unique).Count -ne 4 -or
        @($question.options | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0 -or
        ($question.answer -isnot [int] -and $question.answer -isnot [long]) -or
        $question.answer -lt 0 -or $question.answer -gt 3) {
        throw "Invalid or overly long question: $($question.id)"
    }
}
foreach ($area in $areas) {
    $count = @($questions | Where-Object { $_.category -eq $area }).Count
    if ($count -lt 35) { throw "Expected at least 35 questions covering $area; found $count." }
    Write-Host "BANK PASS: $area has $count questions"
}
foreach ($area in @('BitLocker Management', 'ClientFX', 'Task Sequences', 'Microsoft 365 Apps', 'Third-party Applications', 'Co-management', 'Reporting and Monitoring')) {
    $minimum = if ($area -in @('Co-management', 'Reporting and Monitoring')) { 10 } else { 20 }
    $count = @($questions | Where-Object category -eq $area).Count
    if ($count -lt $minimum) { throw "Expected at least $minimum questions covering $area; found $count." }
    Write-Host "BANK PASS: $area has $count questions"
}
Write-Host "BANK PASS: $($questions.Count) unique, concise questions with four distinct choices and valid answer keys"
