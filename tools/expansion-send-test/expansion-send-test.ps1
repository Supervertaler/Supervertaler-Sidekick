<#
  Tests for text expansion in Sidekick: long and multi-line expansions are
  pasted in one go, short ones typed, and the clipboard always comes back.

      powershell -NoProfile -ExecutionPolicy Bypass -File tools\expansion-send-test\expansion-send-test.ps1 [-Live] [-Keep]

  Runs in a scratch folder: data\expansions.json there holds test entries
  (and 6,000 filler entries, so the generated script is a real size), and
  data\expansions.gen.ahk is generated from it by the real generator. Nothing
  of the user's data folder is read or written.

  Without -Live, only the phases that send nothing and leave the clipboard
  alone run: generating, loading, and checking the generated file.

  -Live adds the phase that pastes. Run it when you are not copying and
  pasting yourself: it borrows the real clipboard for about 25 seconds.

  The "live" phase fires the generated hotstrings by typing their
  abbreviations as synthesised keystrokes. observer.ahk, started first,
  swallows every synthesised keystroke before it reaches any window, and logs
  it, so nothing is typed anywhere, no window is shown and focus never moves.
  The user's own typing passes through untouched. The clipboard is the real
  one: it is saved first and put back at the end, every value the test puts
  on it is marked so Win+V history skips it, and the running Sidekick's
  clipboard list is paused for the run (data\capture.paused).

  Exit code 0 when everything passed.
#>
param(
    [string]$Ahk = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    [string]$LiveSidekick = 'C:\Users\mbeijer\Desktop\Dev\Sv\Supervertaler-Sidekick',
    [switch]$Live,
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$repo = Split-Path -Parent (Split-Path -Parent $here)
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$scratch = Join-Path $env:TEMP ("sidekick-expansion-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $scratch 'data') | Out-Null
$failed = 0

$wrapper = @"
#Requires AutoHotkey v2.0
#Warn All, OutputDebug
#SingleInstance Off
#NoTrayIcon
#Include "$repo\lib\jxon.ahk"
#Include "$repo\lib\data.ahk"
#Include "$repo\lib\paste.ahk"
#Include "$repo\lib\expander.ahk"
#Include *i data\expansions.gen.ahk
#Include "$here\expansion-send-test.ahk"
"@
[IO.File]::WriteAllText((Join-Path $scratch 'test.ahk'), $wrapper, $utf8)
Copy-Item (Join-Path $here 'lock-clipboard.ahk'), (Join-Path $here 'copy-later.ahk') $scratch

function Run-Phase([string]$phase, [int]$timeoutMs = 120000) {
    $p = Start-Process $Ahk -ArgumentList '/ErrorStdOut', "`"$scratch\test.ahk`"", $phase -PassThru `
        -RedirectStandardError "$scratch\stderr-$phase.txt"
    if (-not $p.WaitForExit($timeoutMs)) { $p.Kill(); Write-Host "FAIL  phase $phase timed out"; $script:failed++ }
    $err = Get-Content "$scratch\stderr-$phase.txt" -Raw -ErrorAction SilentlyContinue
    if ($err) { Write-Host "FAIL  phase ${phase}: $err"; $script:failed++ }
    $res = "$scratch\results-$phase.txt"
    if (Test-Path $res) {
        foreach ($l in Get-Content $res -Encoding UTF8) {
            Write-Host $l
            if ($l.StartsWith('FAIL') -or $l.StartsWith('ABORT')) { $script:failed++ }
        }
    } elseif ($phase -ne 'noop') { Write-Host "FAIL  phase $phase wrote no results"; $script:failed++ }
}

$pause = Join-Path $LiveSidekick 'data\capture.paused'
$pausedByUs = $false
try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Run-Phase 'setup'
    Write-Host ("INFO  generate 6,007 expansions: {0} ms" -f $sw.ElapsedMilliseconds)
    $gen = Join-Path $scratch 'data\expansions.gen.ahk'
    Write-Host ("INFO  generated file: {0:N0} KB" -f ((Get-Item $gen).Length / 1KB))

    $sw.Restart(); Run-Phase 'noop'
    Write-Host ("INFO  start and exit with 6,007 expansions loaded: {0} ms" -f $sw.ElapsedMilliseconds)

    Run-Phase 'unit'

    if (-not $Live) {
        Write-Host 'INFO  live phase not run (add -Live; it borrows the clipboard for about 25 seconds)'
    } else {
        # The live phase: pause the running Sidekick's clipboard list, start the
        # observer, wait until its hook is in, then fire the hotstrings.
        if ((Test-Path (Join-Path $LiveSidekick 'data')) -and -not (Test-Path $pause)) {
            [IO.File]::WriteAllText($pause, (Get-Date -Format 'yyyyMMddHHmmss'), $utf8)
            $pausedByUs = $true
        }
        $obs = Start-Process $Ahk -ArgumentList '/ErrorStdOut', "`"$here\observer.ahk`"",
            "`"$scratch\observer-log.txt`"", "`"$scratch\ready.txt`"", "`"$scratch\done.txt`"", '60' -PassThru
        $t = 0
        while (-not (Test-Path "$scratch\ready.txt") -and $t -lt 100) { Start-Sleep -Milliseconds 50; $t++ }
        if (Test-Path "$scratch\ready.txt") {
            Run-Phase 'live'
        } else {
            Write-Host 'ABORT  the observer did not start; nothing was sent'; $failed++
        }
        [IO.File]::WriteAllText("$scratch\done.txt", "done", $utf8)
        if (-not $obs.WaitForExit(15000)) { $obs.Kill() }
        if (Test-Path "$scratch\errors.txt") { Get-Content "$scratch\errors.txt" | % { Write-Host "FAIL  $_" }; $failed++ }
    }
}
finally {
    if ($pausedByUs) { Remove-Item $pause -ErrorAction SilentlyContinue }
    if ($Keep) { Write-Host "Kept: $scratch" } else { Remove-Item $scratch -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($failed) { Write-Host "$failed failed"; exit 1 } else { Write-Host 'All passed'; exit 0 }
