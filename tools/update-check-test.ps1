<#
  Offline tests for lib\update.ahk, the check for a newer Sidekick.

      powershell -NoProfile -File tools\update-check-test.ps1 [-Keep]

  Runs tools\update-check-test.ahk phase by phase in 64-bit and 32-bit
  AutoHotkey from a scratch folder: settings.ini and version.txt are the
  scratch folder's, beside the test script, and APPDATA points there too, so
  nothing of the user's is read or written. Nothing here starts Sidekick or
  registers a hotkey.

  The "send" phase asks a fake GitHub served here, on 127.0.0.1, which answers
  with whatever the test tells it to: a release, an error, a page that is not
  JSON, nothing. The real GitHub is never asked.

  This checkout's settings.ini is compared by size and timestamps before and
  after, never opened. (The Sidekick that is running writes it in normal use;
  if that is what changed, run again.)

  Exit code 0 when everything passed.
#>
param(
    [string]$Ahk64 = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    [string]$Ahk32 = 'C:\Program Files\AutoHotkey\v2\AutoHotkey32.exe',
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$script:passed = 0
$script:failed = 0

function Say([string]$line) {
    Write-Host $line
    if ($line.StartsWith('PASS')) { $script:passed++ }
    elseif ($line.StartsWith('FAIL') -or $line.StartsWith('ABORT')) { $script:failed++ }
}
function Check([bool]$ok, [string]$name) { Say ($(if ($ok) { 'PASS  ' } else { 'FAIL  ' }) + $name) }

# --- The user's own settings.ini: size and times only, never opened ---------
$realIni = Join-Path $repo 'settings.ini'
$realVersion = Join-Path $repo 'version.txt'
function Describe([string]$f) {
    if (Test-Path -LiteralPath $f) { $i = Get-Item -LiteralPath $f -Force; '{0}|{1}|{2}' -f $f, $i.Length, $i.LastWriteTimeUtc.Ticks }
    else { "$f|none" }
}
$realBefore = (Describe $realIni) + "`n" + (Describe $realVersion)

# --- The scratch folder ------------------------------------------------------
$root = Join-Path ([IO.Path]::GetTempPath()) ('sk-update-' + [guid]::NewGuid().ToString('N').Substring(0, 12))
$appData = Join-Path $root 'appdata'
$run = Join-Path $root 'run'
foreach ($d in @((Join-Path $appData 'Supervertaler'), (Join-Path $root 'data\settings'), $run)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}
[IO.File]::WriteAllText((Join-Path $appData 'Supervertaler\config.json'),
    (@{ user_data_path = (Join-Path $root 'data') } | ConvertTo-Json), $utf8)
Write-Host "INFO  scratch folder: $root"

$libs = 'jxon', 'sharedkeys', 'data', 'menu_builder', 'ai', 'markdown', 'quicktrans', 'providers', 'update', 'about'
$wrapper = Join-Path $run 'test.ahk'
$lines = @('#Requires AutoHotkey v2.0', '#NoTrayIcon', '#SingleInstance Off', '#Warn All, StdOut', 'OnError(T_OnError)')
$lines += $libs | ForEach-Object { '#Include "' + (Join-Path $repo "lib\$_.ahk") + '"' }
$lines += '#Include "' + (Join-Path $repo 'tools\update-check-test.ahk') + '"'
$lines += @(
    'T_OnError(e, mode) {',
    '    FileAppend("FAIL  error: " e.Message " (" e.What ", line " e.Line ")`n", A_ScriptDir "\results-" (A_Args.Length >= 2 ? A_Args[2] : "") "-" (A_PtrSize * 8) ".txt", "UTF-8")',
    '    ExitApp(3)',
    '}')
[IO.File]::WriteAllText($wrapper, ($lines -join "`r`n"), $utf8)

$exes = @()
foreach ($exe in @($Ahk64, $Ahk32)) {
    if (Test-Path -LiteralPath $exe) { $exes += $exe } else { Write-Host "SKIP  no AutoHotkey at $exe" }
}

function Invoke-Phase([string]$exe, [string]$phase, [int]$timeoutSec = 300) {
    $bits = $(if ($exe -match '32\.exe$') { 32 } else { 64 })
    Remove-Item -LiteralPath (Join-Path $run "results-$phase-$bits.txt") -ErrorAction SilentlyContinue
    foreach ($f in 'settings.ini', 'version.txt') { Remove-Item -LiteralPath (Join-Path $run $f) -ErrorAction SilentlyContinue }
    $saved = $env:APPDATA
    $env:APPDATA = $appData             # for the child only; restored at once
    try {
        $p = Start-Process -FilePath $exe -PassThru -NoNewWindow `
            -ArgumentList '/ErrorStdOut', "`"$wrapper`"", "`"$root`"", $phase `
            -RedirectStandardOutput (Join-Path $run "stdout-$phase-$bits.txt") `
            -RedirectStandardError (Join-Path $run "stderr-$phase-$bits.txt")
    } finally {
        $env:APPDATA = $saved
    }
    if (-not $p.WaitForExit($timeoutSec * 1000)) {
        Stop-Process -Id $p.Id -Force
        Say "FAIL  $phase ($bits-bit): did not finish within $timeoutSec s"
    }
    $results = Join-Path $run "results-$phase-$bits.txt"
    if (Test-Path -LiteralPath $results) {
        foreach ($line in [IO.File]::ReadAllLines($results, $utf8)) {
            if ($line.StartsWith('ABORT')) { Say $line; exit 2 }
            if ($line.StartsWith('PASS') -or $line.StartsWith('FAIL')) { Say ($line.Substring(0, 6) + "[$bits] " + $line.Substring(6)) }
            else { Write-Host ("      [$bits] " + $line) }
        }
    } else {
        Say "FAIL  $phase ($bits-bit): no results"
    }
    # AutoHotkey's warnings about the new files.
    $out = Join-Path $run "stdout-$phase-$bits.txt"
    if (Test-Path -LiteralPath $out) {
        $warn = (Get-Content -LiteralPath $out -Raw) -split '(?=\r?\n[A-Z]:\\)' |
            Where-Object { $_ -match '(\\update|\\about|update-check-test)\.ahk \(\d+\) : ==> (Warning|Error)' -and $_ -notmatch 'same name as a global' }
        if ($warn) { Say "FAIL  $phase ($bits-bit): AutoHotkey warnings in the new files:"; $warn | ForEach-Object { Write-Host $_.Trim() } }
    }
}

# --- The fake GitHub ---------------------------------------------------------
# One request at a time on 127.0.0.1. It answers with fake-body.txt as it is,
# with the status in fake-status.txt.
$fakeServer = {
    param($listener, [string]$logPath, [string]$root)
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $n = 0
    while ($true) {
        try { $client = $listener.AcceptTcpClient() } catch { return }
        try {
            $client.ReceiveTimeout = 5000
            $s = $client.GetStream()
            $data = New-Object IO.MemoryStream
            $buf = New-Object byte[] 8192
            $headEnd = -1
            while ($headEnd -lt 0) {
                $r = $s.Read($buf, 0, $buf.Length)
                if ($r -le 0) { break }
                $data.Write($buf, 0, $r)
                $headEnd = $latin1.GetString($data.ToArray()).IndexOf("`r`n`r`n")
            }
            if ($headEnd -lt 0) { continue }
            $head = $latin1.GetString($data.ToArray(), 0, $headEnd) -split "`r`n"
            $n++
            $agent = ($head | Where-Object { $_ -like 'User-Agent:*' } | Select-Object -First 1)
            [IO.File]::AppendAllText($logPath, "request #$n | $($head[0]) | $agent`r`n", $utf8)
            $out = [IO.File]::ReadAllBytes((Join-Path $root 'fake-body.txt'))
            $status = [IO.File]::ReadAllText((Join-Path $root 'fake-status.txt'), $utf8).Trim()
            $hdr = $latin1.GetBytes("HTTP/1.1 $status X`r`nContent-Type: application/json; charset=utf-8`r`n" +
                "Content-Length: $($out.Length)`r`nConnection: close`r`n`r`n")
            $s.Write($hdr, 0, $hdr.Length)
            if ($out.Length -gt 0) { $s.Write($out, 0, $out.Length) }
            $s.Flush()
        } catch {
            [IO.File]::AppendAllText($logPath, "error: $($_.Exception.Message)`r`n", $utf8)
        } finally {
            $client.Close()
        }
    }
}

function Invoke-SendPhase([string]$exe) {
    $bits = $(if ($exe -match '32\.exe$') { 32 } else { 64 })
    $log = Join-Path $root 'fake-requests.txt'
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    # A port with nothing behind it: opened to find a free one, then closed.
    $dead = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $dead.Start(); $deadPort = $dead.LocalEndpoint.Port; $dead.Stop()
    [IO.File]::WriteAllText((Join-Path $root 'closed-port.txt'), "$deadPort", $utf8)
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    [IO.File]::WriteAllText((Join-Path $root 'fake-port.txt'), "$port", $utf8)
    $ps = [powershell]::Create()
    [void]$ps.AddScript($fakeServer).AddArgument($listener).AddArgument($log).AddArgument($root)
    $handle = $ps.BeginInvoke()
    try {
        Invoke-Phase $exe 'send'
    } finally {
        $listener.Stop()
        [void]$handle.AsyncWaitHandle.WaitOne(5000)
        $ps.Dispose()
    }
    $got = $(if (Test-Path -LiteralPath $log) { [IO.File]::ReadAllLines($log, $utf8) } else { @() })
    $errors = @($got | Where-Object { $_ -like 'error:*' })
    Check ($errors.Count -eq 0) "[$bits] fake GitHub: every request read and answered$(if ($errors) { ' - ' + ($errors -join '; ') })"
    $asked = @($got | Where-Object { $_ -like 'request #*' })
    $plain = @($asked | Where-Object { $_ -match '\| GET /repos/x/releases/latest HTTP/1\.1 \| User-Agent: Supervertaler-Sidekick$' })
    Check ($asked.Count -gt 0 -and $plain.Count -eq $asked.Count) "[$bits] fake GitHub: each request a plain GET naming only the program, nothing of the user's"
    Write-Host "      [$bits] fake GitHub on 127.0.0.1:$port was asked $($asked.Count) times"
}

foreach ($exe in $exes) {
    $bits = $(if ($exe -match '32\.exe$') { 32 } else { 64 })
    Write-Host ''
    Write-Host "=== $bits-bit AutoHotkey ==="
    Invoke-Phase $exe 'unit'
    Invoke-SendPhase $exe
}

$realAfter = (Describe $realIni) + "`n" + (Describe $realVersion)
if ($realAfter -ne $realBefore) {
    Say "ABORT  this checkout's settings.ini or version.txt changed during the run (size and time only):"
    Write-Host "      before: $($realBefore -replace "`n", ' ; ')"
    Write-Host "      after:  $($realAfter -replace "`n", ' ; ')"
}

Write-Host ''
Write-Host "$($script:passed) passed, $($script:failed) failed"
if ($script:failed -eq 0 -and -not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force }
else { Write-Host "Scratch folder kept: $root" }
exit $(if ($script:failed -eq 0) { 0 } else { 1 })
