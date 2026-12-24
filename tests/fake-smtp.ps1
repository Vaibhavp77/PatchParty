param([int]$Port, [string]$Directory)
$ErrorActionPreference = 'Stop'
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$client = $null
try {
    $listener.Start()
    [IO.File]::WriteAllText((Join-Path $Directory 'smtp-ready.txt'), 'ready')
    $client = $listener.AcceptTcpClient()
    $stream = $client.GetStream()
    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::ASCII)
    $writer = New-Object IO.StreamWriter($stream, [Text.Encoding]::ASCII)
    $writer.NewLine = "`r`n"
    $writer.AutoFlush = $true
    $writer.WriteLine('220 localhost PatchParty test SMTP')
    $envelope = New-Object Text.StringBuilder
    while ($null -ne ($line = $reader.ReadLine())) {
        [void]$envelope.AppendLine($line)
        if ($line -match '^(EHLO|HELO) ') { $writer.WriteLine('250 localhost') }
        elseif ($line -match '^(MAIL FROM|RCPT TO):') { $writer.WriteLine('250 Accepted') }
        elseif ($line -eq 'DATA') {
            $writer.WriteLine('354 End with a single dot')
            $message = New-Object Text.StringBuilder
            while ($null -ne ($data = $reader.ReadLine()) -and $data -ne '.') {
                if ($data.StartsWith('..')) { $data = $data.Substring(1) }
                [void]$message.AppendLine($data)
            }
            [IO.File]::WriteAllText((Join-Path $Directory 'smtp-message.txt'), $envelope.ToString() + $message.ToString())
            $writer.WriteLine('250 Message received')
        }
        elseif ($line -eq 'QUIT') { $writer.WriteLine('221 Bye'); break }
        elseif ($line -eq 'RSET') { $writer.WriteLine('250 Reset') }
        else { $writer.WriteLine('502 Not implemented') }
    }
} finally {
    if ($client) { $client.Dispose() }
    $listener.Stop()
}
