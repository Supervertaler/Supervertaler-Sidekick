<#
  Offline tests for step 2 of "API keys locked to the computer" in Sidekick
  (lib\sharedkeys.ahk; Plugin Core, docs/design/api-key-protection.md).

      powershell -NoProfile -File tools\api-key-lock-test.ps1 [-CoreDll <path>] [-Lib <folder>] [-Keep]

  Runs tools\api-key-lock-test.ahk phase by phase in 64-bit and 32-bit
  AutoHotkey, with APPDATA pointed at a scratch folder, so that the data root
  (config.json), the locked key file, settings.ini and ChatGptAPI.ini are all
  the scratch folder's. Nothing here starts Sidekick, registers a hotkey or
  shows a window.

  -CoreDll is a build of Plugin Core at step 2 - Supervertaler.Core.dll, or
  the test program Supervertaler.Core.Tests.exe, which has core compiled in.
  It is copied to the scratch folder and loaded from there, so the original
  is neither locked nor changed. With it, Sidekick is checked against core
  itself: each reads what the other locked, the same sentences, the same
  files byte for byte, the same import of the same plain file, and both
  importing and saving at the same moment. Without it those checks are
  skipped, and said to be.

  -Lib runs the tests against another copy of Sidekick's lib folder: for
  checking that a deliberately broken copy makes a test fail.

  The user's own key files - the plain one in the real data folder, the locked
  one in the real %APPDATA%, and anything named api-keys* beside them - are
  compared by name, size and timestamps before and after every phase, never
  opened. Any change stops the run as a failure. (If a Supervertaler product
  saved a key meanwhile, run again.)

  Never prints a key. Exit code 0 when everything passed.
#>
param(
    [string]$CoreDll = '',
    [string]$Lib = '',
    [string]$Ahk64 = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    [string]$Ahk32 = 'C:\Program Files\AutoHotkey\v2\AutoHotkey32.exe',
    [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (-not $Lib) { $Lib = Join-Path $repo 'lib' }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:passed = 0
$script:failed = 0

function Say([string]$line) {
    Write-Host $line
    if ($line.StartsWith('PASS')) { $script:passed++ }
    elseif ($line.StartsWith('FAIL') -or $line.StartsWith('ABORT')) { $script:failed++ }
}
function Check([bool]$ok, [string]$name) { Say ($(if ($ok) { 'PASS  ' } else { 'FAIL  ' }) + $name) }

# --- The user's own key files: name, size and times only, never opened ------
$realAppData = [Environment]::GetFolderPath('ApplicationData')     # not the variable this script changes
$realFolders = @(Join-Path $realAppData 'Supervertaler')
$realConfig = Join-Path $realAppData 'Supervertaler\config.json'
if (Test-Path -LiteralPath $realConfig) {
    try {
        $realRoot = (Get-Content -LiteralPath $realConfig -Raw -Encoding UTF8 | ConvertFrom-Json).user_data_path
        if ($realRoot) { $realFolders += (Join-Path $realRoot 'settings') }
    } catch { }
}
function Get-RealKeyFiles {
    $lines = foreach ($folder in $realFolders) {
        if (Test-Path -LiteralPath $folder) {
            Get-ChildItem -LiteralPath $folder -Filter 'api-keys*' -Force | Sort-Object Name | ForEach-Object {
                '{0}|{1}|{2}|{3}' -f $_.FullName, $_.Length, $_.CreationTimeUtc.Ticks, $_.LastWriteTimeUtc.Ticks }
        } else { "$folder|no folder" }
    }
    ($lines -join "`n")
}
$realBefore = Get-RealKeyFiles
Write-Host "INFO  watching the user's key files in: $($realFolders -join '; ')"
function Assert-RealUntouched([string]$after) {
    $now = Get-RealKeyFiles
    if ($now -ne $realBefore) {
        Say "ABORT  the user's own key files changed during $after (names, sizes and times only):"
        Write-Host "      before: $realBefore"
        Write-Host "      after:  $now"
        exit 1
    }
}

# --- The scratch folder: APPDATA, data root, and where the tests run --------
$root = Join-Path ([IO.Path]::GetTempPath()) ('sk-keylock-' + [guid]::NewGuid().ToString('N').Substring(0, 12))
$appData = Join-Path $root 'appdata'
$dataRoot = Join-Path $root 'data'
$run = Join-Path $root 'run'
foreach ($d in @((Join-Path $appData 'Supervertaler'), (Join-Path $dataRoot 'settings'), $run)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}
$configPath = Join-Path $appData 'Supervertaler\config.json'
[IO.File]::WriteAllText($configPath, (@{ user_data_path = $dataRoot } | ConvertTo-Json), $utf8)
$plainPath = Join-Path $dataRoot 'settings\api-keys.json'
$lockedPath = Join-Path $appData 'Supervertaler\api-keys.locked.json'
if ($plainPath.StartsWith($realAppData) -or $lockedPath -eq (Join-Path $realAppData 'Supervertaler\api-keys.locked.json')) {
    Say 'ABORT  the scratch paths are not scratch'; exit 2
}
Write-Host "INFO  scratch folder: $root"
Write-Host "INFO  Sidekick's lib: $Lib"

# A small script that includes Sidekick's lib files and the tests, and nothing
# that registers a hotkey. Warnings go to stdout, never a dialog; an error
# ends the phase as a failure.
$libs = 'jxon', 'sharedkeys', 'data', 'menu_builder', 'ai', 'markdown', 'quicktrans', 'providers'
$wrapper = Join-Path $run 'test.ahk'
$lines = @('#Requires AutoHotkey v2.0', '#NoTrayIcon', '#SingleInstance Off', '#Warn All, StdOut', 'OnError(T_OnError)')
$lines += $libs | ForEach-Object { '#Include "' + (Join-Path $Lib "$_.ahk") + '"' }
$lines += '#Include "' + (Join-Path $repo 'tools\api-key-lock-test.ahk') + '"'
$lines += @(
    'T_OnError(e, mode) {',
    '    FileAppend("FAIL  error: " e.Message " (" e.What ", line " e.Line ")`n", A_ScriptDir "\results-" (A_Args.Length >= 2 ? A_Args[2] : "") (A_Args.Length >= 3 ? A_Args[3] : "") "-" (A_PtrSize * 8) ".txt", "UTF-8")',
    '    ExitApp(3)',
    '}')
[IO.File]::WriteAllText($wrapper, ($lines -join "`r`n"), $utf8)

$exes = @()
foreach ($exe in @($Ahk64, $Ahk32)) {
    if (Test-Path -LiteralPath $exe) { $exes += $exe } else { Write-Host "SKIP  no AutoHotkey at $exe" }
}

function Start-Phase([string]$exe, [string]$phase, [string]$tag = '') {
    $bits = $(if ($exe -match '32\.exe$') { 32 } else { 64 })
    Remove-Item -LiteralPath (Join-Path $run "results-$phase$tag-$bits.txt") -ErrorAction SilentlyContinue
    $saved = $env:APPDATA
    $env:APPDATA = $appData             # for the child only; restored at once
    try {
        $phaseArgs = @('/ErrorStdOut', "`"$wrapper`"", "`"$root`"", $phase)
        if ($tag) { $phaseArgs += $tag }
        $p = Start-Process -FilePath $exe -PassThru -NoNewWindow -ArgumentList $phaseArgs `
            -RedirectStandardOutput (Join-Path $run "stdout-$phase$tag-$bits.txt") `
            -RedirectStandardError (Join-Path $run "stderr-$phase$tag-$bits.txt")
    } finally {
        $env:APPDATA = $saved
    }
    $p | Add-Member -NotePropertyName Phase -NotePropertyValue "$phase$tag"
    $p | Add-Member -NotePropertyName Bits -NotePropertyValue $bits
    $p
}

function Wait-Phase($p, [int]$timeoutSec = 300, [switch]$Killed) {
    if (-not $p.WaitForExit($timeoutSec * 1000)) {
        Stop-Process -Id $p.Id -Force
        Say "FAIL  $($p.Phase) ($($p.Bits)-bit): did not finish within $timeoutSec s"
    }
    $results = Join-Path $run "results-$($p.Phase)-$($p.Bits).txt"
    if (Test-Path -LiteralPath $results) {
        foreach ($line in [IO.File]::ReadAllLines($results, $utf8)) {
            if ($line.StartsWith('ABORT')) { Say $line; exit 2 }
            if ($line.StartsWith('PASS') -or $line.StartsWith('FAIL')) { Say ($line.Substring(0, 6) + "[$($p.Bits)] " + $line.Substring(6)) }
            else { Write-Host ("      [$($p.Bits)] " + $line) }
        }
    } elseif (-not $Killed) {
        Say "FAIL  $($p.Phase) ($($p.Bits)-bit): no results"
    }
    # Warnings about the files this change touched, other than a local that
    # shares a global's name (Sidekick's code had those before).
    $out = Join-Path $run "stdout-$($p.Phase)-$($p.Bits).txt"
    if (Test-Path -LiteralPath $out) {
        $text = Get-Content -LiteralPath $out -Raw
        if ($text) {
            $warn = $text -split '(?=\r?\n[A-Z]:\\)' |
                Where-Object { $_ -match '(sharedkeys|providers|quicktrans|\\ai)\.ahk \(\d+\) : ==> Warning' -and $_ -notmatch 'same name as a global' }
            if ($warn) { Say "FAIL  $($p.Phase) ($($p.Bits)-bit): AutoHotkey warnings in the changed files:"; $warn | ForEach-Object { Write-Host $_.Trim() } }
        }
    }
    Assert-RealUntouched "$($p.Phase) ($($p.Bits)-bit)"
}

function Invoke-Phase([string]$exe, [string]$phase) { Wait-Phase (Start-Phase $exe $phase) }

function Wait-File([string]$path, [int]$ms = 15000) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-Path -LiteralPath $path) -and $clock.ElapsedMilliseconds -lt $ms) { Start-Sleep -Milliseconds 5 }
    Test-Path -LiteralPath $path
}

# Plain files are deleted; locked files and set-aside copies go to scan\, for
# the check at the end that no key text is in any of them.
$script:cleared = 0
function Clear-KeyFiles {
    Get-ChildItem -LiteralPath (Split-Path $plainPath) -Force | ForEach-Object {
        $_.IsReadOnly = $false
        Remove-Item -LiteralPath $_.FullName -Force
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'scan') | Out-Null
    Get-ChildItem -LiteralPath (Split-Path $lockedPath) -Filter 'api-keys*' | ForEach-Object {
        $script:cleared++
        Move-Item -LiteralPath $_.FullName -Destination (Join-Path $root "scan\runner-$($script:cleared)-$($_.Name)")
    }
    Remove-Item -LiteralPath (Join-Path $run 'settings.ini'), (Join-Path $run 'ChatGptAPI.ini') -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText((Join-Path $run 'settings.ini'), "[Sidekick]`r`nDebug=1`r`n", [Text.Encoding]::Unicode)
}

Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.Web.Extensions
$json = New-Object System.Web.Script.Serialization.JavaScriptSerializer

# The locked file as id -> key, unlocked; $null when it is not there or not
# whole. Never printed.
function Read-Locked {
    if (-not (Test-Path -LiteralPath $lockedPath)) { return $null }
    try {
        $m = $json.DeserializeObject([IO.File]::ReadAllText($lockedPath, $utf8))
        $out = @{}
        foreach ($id in @($m.Keys)) {
            if ($id.StartsWith('_')) { continue }
            $out[$id] = $utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($m[$id]), $null, 'CurrentUser'))
        }
        $out
    } catch { $null }
}

# Both maps the same: the same ids (case ignored) with the same keys.
function Same-Keys($a, $b) {
    if ($null -eq $a -and $null -eq $b) { return $true }
    if ($null -eq $a -or $null -eq $b -or $a.Count -ne $b.Count) { return $false }
    foreach ($id in $a.Keys) {
        $other = $b.Keys | Where-Object { $_ -ieq $id } | Select-Object -First 1
        if (-not $other -or $a[$id] -cne $b[$other]) { return $false }
    }
    $true
}

function Lock-Key([string]$key) {
    [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect($utf8.GetBytes($key), $null, 'CurrentUser'))
}

# Writes a locked file holding these keys (id -> key), as any product would.
function Write-Locked($keys) {
    $m = [ordered]@{}
    foreach ($id in $keys.Keys) { $m[$id] = Lock-Key $keys[$id] }
    [IO.File]::WriteAllText($lockedPath, ($m | ConvertTo-Json), $utf8)
}

# --- Plugin Core, redirected the same way before anything touches it --------
$store = $null
if ($CoreDll) {
    $coreCopy = Join-Path $root ('core\' + (Split-Path -Leaf $CoreDll))
    New-Item -ItemType Directory -Force -Path (Split-Path $coreCopy) | Out-Null
    Copy-Item -LiteralPath (Resolve-Path -LiteralPath $CoreDll).Path -Destination $coreCopy
    $asm = [Reflection.Assembly]::LoadFrom($coreCopy)
    $store = $asm.GetType('Supervertaler.Core.ApiKeyStore', $true)
    $dpapi = $asm.GetType('Supervertaler.Core.DpapiSecret', $true)
    $paths = $asm.GetType('Supervertaler.Core.SupervertalerPaths', $true)
    $paths::Set($dataRoot)
    $store.GetMethod('RedirectLockedFile', [Reflection.BindingFlags]'NonPublic, Static').Invoke($null, [object[]]@([string]$lockedPath)) | Out-Null
    if ($store::FilePath -ne $plainPath -or $store::LockedFilePath -ne $lockedPath) {
        Say "ABORT  Plugin Core's key files are not redirected: $($store::FilePath) / $($store::LockedFilePath)"; exit 2
    }
    if (-not $store.GetMethod('ImportPlainFile')) { Say 'ABORT  -CoreDll is not a step-2 build of Plugin Core (no ImportPlainFile)'; exit 2 }
    $coreLog = Join-Path $root 'core.log'
    $store::Log = [Action[string]] { param($m) [IO.File]::AppendAllText($coreLog, $m + "`r`n", $utf8) }
    Write-Host "INFO  Plugin Core: a copy of $CoreDll, redirected to the scratch folder"
} else {
    Write-Host 'SKIP  no -CoreDll: the checks against Plugin Core are not run'
}

$K1 = 'sk-ant-test-K1-PROJ-001'
$K2 = 'sk-ant-test-K2-PROJ-001'
$O1 = 'sk-test-O1-PROJ-001'
$O2 = 'sk-test-O2-PROJ-001'
$UNI = 'sk-test-Acm' + [char]0xE9 + '-' + [char]0xDC + 'ber-PROJ-001'
$DL = 'deepl-test-Acme-PROJ-001:fx'
$GT = 'gt-test-Acme-PROJ-001'
$GEM = 'AIza-test-Acme-PROJ-001'
$MI = 'mistral-test-Acme-PROJ-001'
$KeyAcme = 'sk-test-AcmeServer-PROJ-001'
$KeyCu = 'sk-test-CustomEndpoint-PROJ-001'
$DS = 'deepseek-test-PROJ-001'
$place = 'Settings ' + [char]0x2192 + ' AI providers'

function Lock-WithEntropy([string]$key) {
    [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect(
        $utf8.GetBytes($key), $utf8.GetBytes('PROJ-001'), 'CurrentUser'))
}

# An exception as its type, code and message. A parser may quote the text it
# stopped at, so anything shaped like a key is masked (the scratch folder's
# name, which looks like one, is shortened first) and the message cut short.
# What Plugin Core says (an import's result, or its pending notice) and what
# Sidekick says in a phase, in one shape, to compare word for word: heading,
# each paragraph, link text, address, and the paragraph the link follows
# (counted from 1; 0 for no link).
function Get-CoreTold($r) {
    if ($null -eq $r) { return $null }
    $after = if ($r.GetType().GetProperty('LinkAfterParagraph')) { [int]$r.LinkAfterParagraph + 1 } else { -1 }
    @{ Notice = [string]$r.Notice; Failed = [bool]$r.Failed; Imported = [int]$r.Imported; LinkAfter = $after
       Parts = (@([string]$r.Heading) + @($r.Paragraphs) + @([string]$r.LinkText, [string]$r.LinkUrl)) -join "`n" }
}

function Get-SidekickTold([string]$exe, [string]$phase) {
    $mine = Join-Path $root 'sidekick-notice.txt'
    Remove-Item -LiteralPath $mine -ErrorAction SilentlyContinue
    Invoke-Phase $exe $phase
    if (-not (Test-Path -LiteralPath $mine)) { return $null }
    $got = @{}
    foreach ($l in [IO.File]::ReadAllLines($mine, $utf8)) { $f = $l.Split("`t", 2); $got[$f[0]] = $f[1] }
    Remove-Item -LiteralPath $mine -ErrorAction SilentlyContinue
    $paras = @($got.Keys | Where-Object { $_ -like 'paragraph*' } | Sort-Object { [int]$_.Substring(9) } | ForEach-Object { $got[$_] })
    @{ Notice = [string]$got['notice']; Failed = ($got['failed'] -eq '1'); Imported = [int]$got['imported']; LinkAfter = [int]$got['linkafter']
       Parts = (@([string]$got['heading']) + $paras + @([string]$got['linktext'], [string]$got['linkurl'])) -join "`n" }
}

function Same-Told($a, $b) {
    ($null -ne $a) -and ($null -ne $b) -and ($a.Notice -ceq $b.Notice) -and ($a.Parts -ceq $b.Parts) -and
    ($a.Imported -eq $b.Imported) -and ($a.Failed -eq $b.Failed) -and ($a.LinkAfter -lt 0 -or $b.LinkAfter -lt 0 -or $a.LinkAfter -eq $b.LinkAfter)
}

function Get-Why($e) {
    while ($e -is [Management.Automation.MethodInvocationException] -and $e.InnerException) { $e = $e.InnerException }
    $msg = (($e.Message.Replace($root, '<scratch>') -creplace 'sk-[\w-]*', 'sk-...') -replace '\s+', ' ').Trim()
    if ($msg.Length -gt 200) { $msg = $msg.Substring(0, 200) + '...' }
    '{0} (0x{1:X8}): {2}' -f $e.GetType().FullName, $e.HResult, $msg
}

# What the files hold after a kill. The locked file: 'missing', or 'whole' -
# valid, every entry unlocking to a key the kill loop writes. The plain file:
# 'missing' or 'whole' - a valid key file. Anything else is described.
function Get-KillState([string]$path, [bool]$locked) {
    if (-not (Test-Path -LiteralPath $path)) { return 'missing' }
    try { $bytes = [IO.File]::ReadAllBytes($path) }
    catch { return "other (could not be read: $(Get-Why $_.Exception))" }
    $other = "other ($($bytes.Length) bytes"
    if ($bytes.Length -gt 0 -and @($bytes -ne 0).Count -eq 0) { return "$other, all zero bytes)" }
    try {
        $text = $utf8.GetString($bytes)
        if ($text.Trim().Length -eq 0) { return $(if ($locked) { "$other, blank)" } else { 'whole' }) }
        $m = $json.DeserializeObject($text)
        if (-not ($m -is [Collections.Generic.Dictionary[string,object]])) { return "$other, not a JSON object)" }
        foreach ($id in @($m.Keys)) {
            if ($id.StartsWith('_')) { continue }
            $key = $m[$id]
            if ($locked) { $key = $utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($key), $null, 'CurrentUser')) }
            if ($key -cnotmatch '^sk-(ant-)?test-Kill[OS]?-\d+-PROJ-001$') { return "$other, its $id entry is not one the kill loop writes)" }
        }
    } catch { return "$other, $(Get-Why $_.Exception))" }
    'whole'
}

# Whether a file holds a usable Anthropic key after a kill.
function Test-HasClaude([string]$path, [bool]$locked) {
    try {
        $m = $json.DeserializeObject([IO.File]::ReadAllText($path, $utf8))
        $key = $m['claude']
        if ($locked) { $key = $utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($key), $null, 'CurrentUser')) }
        $key -cmatch '^sk-ant-test-Kill-\d+-PROJ-001$'
    } catch { $false }
}

foreach ($exe in $exes) {
    $bits = $(if ($exe -match '32\.exe$') { 32 } else { 64 })
    Write-Host ''
    Write-Host "=== $bits-bit AutoHotkey ==="

    Invoke-Phase $exe 'unit'

    if ($store) {
        # Each reads what the other locked.
        Invoke-Phase $exe 'cross-lock'
        Check ($store::Get('claude') -ceq $K1) "[$bits] core: reads the Anthropic key Sidekick locked"
        Check ($store::Get('openai') -ceq $UNI) "[$bits] core: and the one that is not plain ASCII"
        Check (($store::Get('deepl') -ceq $DL) -and ($store::Get('google') -ceq $GT)) "[$bits] core: and the DeepL and Google keys"
        Check ($store::Get('custom_openai') -ceq $KeyCu) "[$bits] core: and the custom endpoint's key, under custom_openai"
        $acmeId = $store::PrivateId('trados', 'custom_openai', "Acme & <PROJ-001>'s server")
        Check ($store::Set('gemini', $GEM) -and $store::Set($acmeId, $KeyAcme)) "[$bits] core: locks a Gemini key and a Trados profile key"
        Invoke-Phase $exe 'cross-read'
        Check ($store::Get('mistral') -ceq $MI) "[$bits] core: reads the key Sidekick saved after core's"
        Check ($store::Get($acmeId) -ceq $KeyAcme) "[$bits] core: its own profile key survived Sidekick's rewrite"

        # The same locked file, byte for byte: core writes it, Sidekick re-renders it.
        Check ($store::Set('deepseek', $DS)) "[$bits] core: rewrites the locked file"
        $coreBytes = [IO.File]::ReadAllBytes($lockedPath)
        Invoke-Phase $exe 'render'
        $skPath = Join-Path $root 'sidekick-render.json'
        $same = (Test-Path -LiteralPath $skPath) -and ([Convert]::ToBase64String([IO.File]::ReadAllBytes($skPath)) -ceq [Convert]::ToBase64String($coreBytes))
        Check $same "[$bits] format: Sidekick writes the locked file byte for byte as core does ($($coreBytes.Length) bytes, ids with & < > ' escaped as core escapes them)"
        Remove-Item -LiteralPath $skPath -ErrorAction SilentlyContinue

        # The same sentences as core, word for word.
        Invoke-Phase $exe 'messages'
        $mine = Join-Path $root 'sidekick-messages.txt'
        $lines = $(if (Test-Path -LiteralPath $mine) { [IO.File]::ReadAllLines($mine, $utf8) } else { @() })
        Remove-Item -LiteralPath $mine -ErrorAction SilentlyContinue
        $states = @{}
        foreach ($l in $lines) { $f = $l.Split("`t"); if ($f.Count -eq 4) { $states["$($f[0])|$($f[1])|$($f[2])"] = $f[3] } }
        $ids = 'claude', 'openai', 'gemini', 'mistral', 'deepseek', 'openrouter'
        $entries = [ordered]@{}
        foreach ($id in $ids) { $entries[$id] = Lock-WithEntropy "sk-test-$id-PROJ-001" }
        Clear-KeyFiles
        [IO.File]::WriteAllText($lockedPath, ($entries | ConvertTo-Json), $utf8)
        $same = $states.Count -eq 30
        foreach ($id in $ids) {
            $same = $same -and $states["refused|$id|M1"] -ceq $store::UnreadableKeyNote($id) -and $states["refused|$id|M2"] -ceq $store::MissingKeyMessage($id, $place)
        }
        [IO.File]::WriteAllText($lockedPath, '{ damaged', $utf8)
        foreach ($id in $ids) {
            $same = $same -and $states["damaged|$id|M1"] -ceq $store::UnreadableKeyNote($id) -and $states["damaged|$id|M2"] -ceq $store::MissingKeyMessage($id, $place)
        }
        Clear-KeyFiles
        foreach ($id in $ids) { $same = $same -and $states["none|$id|M2"] -ceq $store::MissingKeyMessage($id, $place) }

        # The provider names used in every sentence about a key, and how
        # several are joined, against core's ProviderName and ProviderNames.
        $mine = Join-Path $root 'sidekick-names.txt'
        $names = [ordered]@{}
        if (Test-Path -LiteralPath $mine) { foreach ($l in [IO.File]::ReadAllLines($mine, $utf8)) { $f = $l.Split("`t", 2); $names[$f[0]] = $f[1] } }
        Remove-Item -LiteralPath $mine -ErrorAction SilentlyContinue
        if ($store.GetMethod('ProviderName')) {
            $given = @($names.Keys | Where-Object { -not $_.StartsWith('*') })
            $differ = @($given | Where-Object { $names[$_] -cne $store::ProviderName($_) })
            $lists = ($names['*1'] -ceq $store::ProviderNames([string[]]@('openai'))) -and
                     ($names['*2'] -ceq $store::ProviderNames([string[]]@('openai', 'claude'))) -and
                     ($names['*all'] -ceq $store::ProviderNames([string[]]$given))
            Check ($given.Count -eq 16 -and $differ.Count -eq 0 -and $lists) "[$bits] names: every provider is named as core names it ($($given.Count) ids), and several are joined as core joins them$(if ($differ) { ' - differ: ' + ($differ -join ', ') })"
        } else { Write-Host "SKIP  [$bits] names: this build of Plugin Core has no ProviderName" }
        Check $same "[$bits] messages: M1 and M2 for a key locked elsewhere and for a damaged file, and the sentence for no key at all, word for word as core says them (6 providers)"

        # The same import of the same plain file: what is said, what is left,
        # what the locked file then holds.
        $cut = "{`r`n  `"claude`": `"$K1`",`r`n  `"openai`": `"$O1`",`r`n  `"deepl`": `"deepl-te"
        $scenes = @(
            @{ Name = 'two keys, nothing locked yet (M4)'; Plain = "{`"claude`": `"$K1`", `"openai`": `"$O1`"}"; Locked = $null },
            @{ Name = 'a key over a different one already locked (M4 and which was replaced)'; Plain = "{`"Anthropic`": `" $K2 `"}"; Locked = @{ claude = $K1; openai = $O1 } },
            @{ Name = 'three keys, two of them replacing'; Plain = "{`"openai`": `"$O2`", `"claude`": `"$K2`", `"gemini`": `"$GEM`"}"; Locked = @{ claude = $K1; openai = $O1 } },
            @{ Name = 'two spellings of one provider with different keys'; Plain = "{`"anthropic`": `"$K1`", `"openai`": `"$O1`", `"claude`": `"$K2`"}"; Locked = @{ claude = $K2 } },
            @{ Name = 'a file cut short'; Plain = $cut; Locked = $null },
            @{ Name = 'a settings file put there by mistake'; Plain = "{`"claude`": `"$K2`", `"window`": {`"x`": 1}, `"debug`": true}"; Locked = $null },
            @{ Name = 'not a key file at all'; Plain = 'these are my keys'; Locked = @{ claude = $K1 } },
            @{ Name = 'a file with no keys'; Plain = "{`"_comment`": `"nothing here`", `"claude`": `"`"}"; Locked = @{ claude = $K1 } },
            @{ Name = 'one key (singular throughout)'; Plain = "{`"claude`": `"$K1`"}"; Locked = $null },
            @{ Name = 'two spellings and no other key (no advice, no link)'; Plain = "{`"anthropic`": `"$K1`", `"claude`": `"$K2`"}"; Locked = $null },
            @{ Name = 'a read-only file with two keys'; Plain = "{`"claude`": `"$K2`", `"openai`": `"$O1`"}"; Locked = $null; ReadOnly = $true },
            @{ Name = 'a read-only file, which cannot be deleted'; Plain = "{`"claude`": `"$K2`"}"; Locked = @{ claude = $K1 }; ReadOnly = $true }
        )
        foreach ($scene in $scenes) {
            $told = @{}
            foreach ($who in 'core', 'sidekick') {
                Clear-KeyFiles
                if ($scene.Locked) { Write-Locked $scene.Locked }
                [IO.File]::WriteAllText($plainPath, $scene.Plain, $utf8)
                if ($scene.ReadOnly) { (Get-Item -LiteralPath $plainPath).IsReadOnly = $true }
                if ($who -eq 'core') {
                    $r = $store::ImportPlainFile()
                    $told[$who] = Get-CoreTold $r
                } else {
                    $told[$who] = Get-SidekickTold $exe 'notices'
                }
                $told[$who].PlainLeft = Test-Path -LiteralPath $plainPath
                $told[$who].Keys = Read-Locked
            }
            $same = ($told.core.Notice -ceq $told.sidekick.Notice) -and ($told.core.Failed -eq $told.sidekick.Failed) -and
                    ($told.core.Imported -eq $told.sidekick.Imported) -and ($told.core.PlainLeft -eq $told.sidekick.PlainLeft) -and
                    (Same-Told $told.core $told.sidekick) -and
                    (Same-Keys $told.core.Keys $told.sidekick.Keys)
            Check $same "[$bits] import, as core does it: $($scene.Name) - the same heading, paragraphs, link and place for the link word for word, the same outcome, the same keys locked"
            if (-not $same) {
                Write-Host "      core:     failed=$($told.core.Failed) imported=$($told.core.Imported) plain left=$($told.core.PlainLeft) | $($told.core.Notice)"
                Write-Host "      sidekick: failed=$($told.sidekick.Failed) imported=$($told.sidekick.Imported) plain left=$($told.sidekick.PlainLeft) | $($told.sidekick.Notice)"
                Write-Host "      core parts:     $($told.core.Parts -replace "`n", ' || ')"
                Write-Host "      sidekick parts: $($told.sidekick.Parts -replace "`n", ' || ')"
            }
        }
        Clear-KeyFiles

        # The note that keeps "your keys were moved" until a product has shown
        # it: one file for Plugin Core and Sidekick, read and written by both.
        if ($store.GetMethod('PendingMovedNotice')) {
            $notePath = Join-Path (Split-Path $lockedPath) 'api-keys.moved.json'
            $two = "{`"claude`": `"$K2`", `"openai`": `"$O1`"}"

            # Core moves the keys; Sidekick shows the notice; core then has none.
            Write-Locked @{ claude = $K1 }
            [IO.File]::WriteAllText($plainPath, $two, $utf8)
            $r = $store::ImportPlainFile()
            $coreNote = if (Test-Path -LiteralPath $notePath) { $json.DeserializeObject([IO.File]::ReadAllText($notePath, $utf8)) } else { $null }
            $core = Get-CoreTold ($store::PendingMovedNotice())
            $mine = Get-SidekickTold $exe 'note-show'
            Check ((-not $r.Failed) -and (Same-Told $core $mine) -and $core.Imported -eq 2 -and $core.Notice.Contains('It replaced the Anthropic key')) "[$bits] note: core moves two keys - Sidekick would show the notice core has kept, word for word, link and all"
            Invoke-Phase $exe 'note-seen'
            Check ((-not (Test-Path -LiteralPath $notePath)) -and ($null -eq $store::PendingMovedNotice())) "[$bits] note: closed in Sidekick, it is gone - core has nothing left to show"
            Clear-KeyFiles

            # Sidekick moves the keys; core shows the notice; Sidekick then has none.
            Write-Locked @{ claude = $K1 }
            [IO.File]::WriteAllText($plainPath, $two, $utf8)
            $said = Get-SidekickTold $exe 'notices'
            $skNote = if (Test-Path -LiteralPath $notePath) { $json.DeserializeObject([IO.File]::ReadAllText($notePath, $utf8)) } else { $null }
            $core = Get-CoreTold ($store::PendingMovedNotice())
            Check ((Same-Told $core $said) -and $core.Imported -eq 2) "[$bits] note: Sidekick moves two keys - core's pending notice is what Sidekick said, word for word"
            $sameNote = ($null -ne $coreNote) -and ($null -ne $skNote) -and
                        ((@($coreNote.Keys | Sort-Object) -join ',') -ceq (@($skNote.Keys | Sort-Object) -join ',')) -and
                        ((@($coreNote['providers'] | Sort-Object) -join ',') -ceq (@($skNote['providers'] | Sort-Object) -join ',')) -and
                        ((@($coreNote['replaced']) -join ',') -ceq (@($skNote['replaced']) -join ',')) -and
                        ((@($coreNote['places']) -join ',') -ceq 'shared') -and ((@($skNote['places']) -join ',') -ceq 'shared') -and
                        ($coreNote['_comment'] -ceq $skNote['_comment']) -and ($null -eq $coreNote['damaged']) -and ($null -eq $skNote['damaged'])
            Check $sameNote "[$bits] note: the file Sidekick writes has the fields and values of the one core writes for the same move"
            $store::MovedNoticeSeen()
            Check ((-not (Test-Path -LiteralPath $notePath)) -and ($null -eq (Get-SidekickTold $exe 'note-show'))) "[$bits] note: shown by core, it is gone - Sidekick has nothing left to show"
            Clear-KeyFiles

            # One after the other, before anyone has seen it: one notice, one count.
            [IO.File]::WriteAllText($plainPath, "{`"claude`": `"$K1`"}", $utf8)
            [void]$store::ImportPlainFile()
            [IO.File]::WriteAllText($plainPath, "{`"openai`": `"$O1`", `"deepl`": `"$DL`"}", $utf8)
            $said = Get-SidekickTold $exe 'notices'
            $core = Get-CoreTold ($store::PendingMovedNotice())
            $mine = Get-SidekickTold $exe 'note-show'
            Check ((Same-Told $core $mine) -and $core.Imported -eq 3 -and $said.Imported -eq 2) "[$bits] note: core moves one key, then Sidekick two - both show one notice for three"
            [IO.File]::WriteAllText($plainPath, "{`"gemini`": `"$GEM`", `"claude`": `"$K1`"}", $utf8)
            [void]$store::ImportPlainFile()
            $core = Get-CoreTold ($store::PendingMovedNotice())
            $mine = Get-SidekickTold $exe 'note-show'
            Check ((Same-Told $core $mine) -and $core.Imported -eq 4) "[$bits] note: core moves one more and one again - one notice for four, each provider once"
            Clear-KeyFiles

            # Sidekick's own copies join the same note; core counts them.
            [IO.File]::WriteAllText($plainPath, "{`"claude`": `"$K1`"}", $utf8)
            [void]$store::ImportPlainFile()
            Invoke-Phase $exe 'note-own'
            $core = Get-CoreTold ($store::PendingMovedNotice())
            $mine = Get-SidekickTold $exe 'note-show'
            Check ((Same-Told $core $mine) -and $core.Imported -eq 2) "[$bits] note: a key moved out of Sidekick's own settings joins it - core shows one notice for two"
            $store::MovedNoticeSeen()
            Clear-KeyFiles

            # Where the keys were kept: every combination of places, one key and
            # three, written by core and shown by both; then with Sidekick
            # writing the parts that are its own (the shared file, its own
            # folder) into a note core began, and both showing that.
            if ($store.GetMethod('RememberMovedFrom')) {
                $keyPlace = $asm.GetType('Supervertaler.Core.KeyPlace', $true)
                $tokens = 'shared', 'data', 'sidekick', 'memoq'
                $placeOf = @{ data = 'DataFolderSettings'; sidekick = 'SidekickFolder'; memoq = 'MemoQSettings' }
                $testKeys = [ordered]@{ claude = $K1; openai = $O1; gemini = $GEM }
                $iniName = @{ claude = 'anthropic'; openai = 'openai'; gemini = 'gemini' }
                foreach ($mask in 1..15) {
                    $set = @(0..3 | Where-Object { $mask -band (1 -shl $_) } | ForEach-Object { $tokens[$_] })
                    $name = $set -join ' + '
                    $sameCore = $true; $sameMine = $true; $why = @()
                    foreach ($n in 1, 3) {
                        $ids = @($testKeys.Keys)[0..($n - 1)]
                        $plain = '{' + (($ids | ForEach-Object { "`"$_`": `"$($testKeys[$_])`"" }) -join ', ') + '}'

                        # Core writes the whole note.
                        Clear-KeyFiles
                        foreach ($t in $set) {
                            if ($t -eq 'shared') { [IO.File]::WriteAllText($plainPath, $plain, $utf8); [void]$store::ImportPlainFile() }
                            else { $store::RememberMovedFrom([Enum]::Parse($keyPlace, $placeOf[$t]), [string[]]$ids) }
                        }
                        $core = Get-CoreTold ($store::PendingMovedNotice())
                        $mine = Get-SidekickTold $exe 'note-show'
                        $ok = (Same-Told $core $mine) -and $core.Imported -eq $n -and $core.LinkAfter -ge 0 -and
                              (($name -ceq 'memoq') -eq ($core.LinkAfter -eq 0)) -and (($name -ceq 'memoq') -eq ($mine.LinkAfter -eq 0))
                        if (-not $ok) { $sameCore = $false; $why += "core wrote, $n`: core: $($core.Notice) || sidekick: $($mine.Notice)" }

                        # Sidekick writes its own parts, after core's.
                        if ($set -contains 'shared' -or $set -contains 'sidekick') {
                            Clear-KeyFiles
                            foreach ($t in $set) {
                                if ($placeOf[$t] -and $t -ne 'sidekick') { $store::RememberMovedFrom([Enum]::Parse($keyPlace, $placeOf[$t]), [string[]]$ids) }
                            }
                            if ($set -contains 'shared') { [IO.File]::WriteAllText($plainPath, $plain, $utf8) }
                            if ($set -contains 'sidekick') {
                                $ini = "[Sidekick]`r`nDebug=1`r`n[Keys]`r`n" + (($ids | ForEach-Object { "$($iniName[$_])=$($testKeys[$_])`r`n" }) -join '')
                                [IO.File]::WriteAllText((Join-Path $run 'settings.ini'), $ini, [Text.Encoding]::Unicode)
                            }
                            Invoke-Phase $exe 'note-import'
                            $written = if (Test-Path -LiteralPath $notePath) { $json.DeserializeObject([IO.File]::ReadAllText($notePath, $utf8)) } else { @{} }
                            $core = Get-CoreTold ($store::PendingMovedNotice())
                            $mine = Get-SidekickTold $exe 'note-show'
                            $ok = (Same-Told $core $mine) -and $core.Imported -eq $n -and
                                  ((@($written['places'] | Sort-Object) -join ',') -ceq (@($set | Sort-Object) -join ',')) -and
                                  (-not (Test-Path -LiteralPath $plainPath))
                            if (-not $ok) { $sameMine = $false; $why += "sidekick wrote, $n`: places in the note: $(@($written['places']) -join ',') || core: $($core.Notice) || sidekick: $($mine.Notice)" }
                        }
                    }
                    Check $sameCore "[$bits] places: $name - a note core wrote reads the same in Sidekick as in core, word for word, for one key and for three"
                    if ($set -contains 'shared' -or $set -contains 'sidekick') {
                        Check $sameMine "[$bits] places: $name - with Sidekick's own part written by Sidekick, the note names those places and core says what Sidekick says"
                    }
                    $why | ForEach-Object { Write-Host "      $_" }
                }
                $store::MovedNoticeSeen()
                Clear-KeyFiles
            } else { Write-Host "SKIP  [$bits] places: this build of Plugin Core has no RememberMovedFrom" }
        } else { Write-Host "SKIP  [$bits] note: this build of Plugin Core has no PendingMovedNotice" }

        # A save beside a plain file: what is left of the plain file, byte for byte.
        $beside = "{`r`n  `"_comment`": `"mine`",`r`n  `"claude`": `"$K1`",`r`n  `"DeepL`": `"$DL`",`r`n  `"openai`": `"$O1`"`r`n}`r`n"
        [IO.File]::WriteAllText($plainPath, $beside, $utf8)
        $coreSaved = $store::Set('claude', $K2)
        $coreLeft = [Convert]::ToBase64String([IO.File]::ReadAllBytes($plainPath))
        Clear-KeyFiles
        [IO.File]::WriteAllText($plainPath, $beside, $utf8)
        Invoke-Phase $exe 'plain-render'
        $skLeft = [Convert]::ToBase64String([IO.File]::ReadAllBytes($plainPath))
        Check ($coreSaved -and $coreLeft -ceq $skLeft) "[$bits] format: after a save beside a plain file, what Sidekick leaves of it is byte for byte what core leaves"
        Check (@(Get-ChildItem -LiteralPath (Split-Path $plainPath) -Force).Count -eq 1) "[$bits] format: and neither has made a temporary file in the data folder"
        Clear-KeyFiles
    }

    # Several products start at the same moment: three Sidekicks, and core if
    # there is one, all importing the same plain file and saving keys of
    # their own.
    $raceKeys = [ordered]@{}
    1..15 | ForEach-Object { $raceKeys["race-plain-$_"] = "sk-test-RacePlain-$_-PROJ-001" }
    Get-ChildItem -LiteralPath $root -Filter 'race.*' | Remove-Item -Force
    $racers = foreach ($tag in 'a', 'b', 'c') { Start-Phase $exe 'race' $tag }
    $allReady = $true
    foreach ($tag in 'a', 'b', 'c') { $allReady = (Wait-File (Join-Path $root "race.ready$tag")) -and $allReady }
    [IO.File]::WriteAllText($plainPath, ($raceKeys | ConvertTo-Json), $utf8)
    [IO.File]::WriteAllText((Join-Path $root 'race.go'), 'go')
    $coreOk = 0; $coreImport = $null
    if ($store) {
        $coreImport = $store::ImportPlainFile()
        1..15 | ForEach-Object { if ($store::Set("race-core-$_", "core-race-$_-PROJ-001")) { $coreOk++ } }
    }
    foreach ($p in $racers) { Wait-Phase $p }
    $locked = Read-Locked
    $lost = 0
    if ($null -eq $locked) { $lost = 999 } else {
        foreach ($id in $raceKeys.Keys) { if ($locked[$id] -cne $raceKeys[$id]) { $lost++ } }
        foreach ($tag in 'a', 'b', 'c') { 1..15 | ForEach-Object { if ($locked["race-sk$tag-$_"] -cne "sk-race$tag-$_-PROJ-001") { $lost++ } } }
        if ($store) { 1..15 | ForEach-Object { if ($locked["race-core-$_"] -cne "core-race-$_-PROJ-001") { $lost++ } } }
    }
    $with = $(if ($store) { 'three Sidekicks and core' } else { 'three Sidekicks' })
    $count = $(if ($store) { 75 } else { 60 })
    Check ($allReady -and $lost -eq 0) "[$bits] race: $with starting at the same moment, each importing the same 15-key plain file and saving 15 keys of its own - all $count keys locked, none lost"
    Check (-not (Test-Path -LiteralPath $plainPath)) "[$bits] race: the plain file is gone, and deleted once"
    if ($store) { Check ($coreOk -eq 15 -and -not $coreImport.Failed) "[$bits] race: core's own import and its 15 saves all succeeded" }
    Check (@(Get-ChildItem -LiteralPath (Split-Path $plainPath) -Force).Count -eq 0) "[$bits] race: nothing is left in the data folder"
    Get-ChildItem -LiteralPath $root -Filter 'race.*' | Remove-Item -Force
    Clear-KeyFiles

    # Several products add to the note at the same moment: three Sidekicks,
    # thirty providers each, one at a time, and core the same if there is one.
    # Each addition is a read, an add and a write of the whole note, so
    # without the hold on the locked file most of them would be lost.
    $raceNotePath = Join-Path (Split-Path $lockedPath) 'api-keys.moved.json'
    $racers = foreach ($tag in 'a', 'b', 'c') { Start-Phase $exe 'note-race' $tag }
    $allReady = $true
    foreach ($tag in 'a', 'b', 'c') { $allReady = (Wait-File (Join-Path $root "race.ready$tag")) -and $allReady }
    [IO.File]::WriteAllText((Join-Path $root 'race.go'), 'go')
    $adders = @('a', 'b', 'c' | ForEach-Object { "race-sk$_" })
    if ($store -and $store.GetMethod('RememberMovedFrom')) {
        $memoQ = [Enum]::Parse($asm.GetType('Supervertaler.Core.KeyPlace', $true), 'MemoQSettings')
        1..30 | ForEach-Object { $store::RememberMovedFrom($memoQ, [string[]]@("race-core-$_")) }
        $adders += 'race-core'
    }
    foreach ($p in $racers) { Wait-Phase $p }
    $raceNote = if (Test-Path -LiteralPath $raceNotePath) { $json.DeserializeObject([IO.File]::ReadAllText($raceNotePath, $utf8)) } else { @{} }
    $have = @{}
    foreach ($id in @($raceNote['providers'])) { $have[[string]$id] = $true }
    $lost = 0
    foreach ($adder in $adders) { 1..30 | ForEach-Object { if (-not $have.ContainsKey("$adder-$_")) { $lost++ } } }
    $wantPlaces = $(if ($adders.Count -eq 4) { 'memoq,shared,sidekick' } else { 'shared,sidekick' })
    Check ($allReady -and $lost -eq 0 -and $have.Count -eq 30 * $adders.Count) "[$bits] note race: $($adders.Count) products adding 30 providers each to the note at the same moment - all $(30 * $adders.Count) are in it, none lost ($lost lost)"
    Check ((@($raceNote['places'] | Sort-Object) -join ',') -ceq $wantPlaces) "[$bits] note race: and every place they named ($wantPlaces)"
    Check (@(Get-ChildItem -LiteralPath (Split-Path $lockedPath) -Filter '*.tmp').Count -eq 0 -and -not (Test-Path -LiteralPath $lockedPath)) "[$bits] note race: no temporary file left, and no empty locked file"
    if ($store -and $store.GetMethod('MovedNoticeSeen')) { $store::MovedNoticeSeen() }
    Get-ChildItem -LiteralPath $root -Filter 'race.*' | Remove-Item -Force
    Clear-KeyFiles

    # Another process holds the locked file, then the plain file.
    Invoke-Phase $exe 'held-setup'
    $held = [IO.File]::Open($lockedPath, 'Open', 'Read', 'None')
    try { Invoke-Phase $exe 'held-locked' } finally { $held.Dispose() }
    Invoke-Phase $exe 'after-held'
    $held = [IO.File]::Open($plainPath, 'Open', 'Read', 'None')
    try { Invoke-Phase $exe 'held-plain' } finally { $held.Dispose() }
    Clear-KeyFiles

    # The locked file can be written but not read back: files made in its
    # folder from now on refuse this account the right to read them.
    # config.json, which is already there, keeps its own rights.
    Invoke-Phase $exe 'acl-setup'
    $lockedDir = New-Object IO.DirectoryInfo (Split-Path $lockedPath)
    $denied = $false
    try {
        $cfgInfo = New-Object IO.FileInfo $configPath
        $cfgAcl = $cfgInfo.GetAccessControl('Access')
        $cfgAcl.SetAccessRuleProtection($true, $true)
        $cfgInfo.SetAccessControl($cfgAcl)
        $deny = New-Object Security.AccessControl.FileSystemAccessRule(
            [Security.Principal.WindowsIdentity]::GetCurrent().User, 'ReadData', 'ObjectInherit', 'InheritOnly', 'Deny')
        $dirAcl = $lockedDir.GetAccessControl('Access')
        $dirAcl.AddAccessRule($deny)
        $lockedDir.SetAccessControl($dirAcl)
        $denied = $true
    } catch { Write-Host "SKIP  [$bits] read-back fails: the scratch folder's access rights could not be changed ($(Get-Why $_.Exception))" }
    if ($denied) {
        try { Invoke-Phase $exe 'acl' }
        finally {
            $dirAcl = $lockedDir.GetAccessControl('Access')
            $dirAcl.RemoveAccessRule($deny) | Out-Null
            $lockedDir.SetAccessControl($dirAcl)
        }
        Invoke-Phase $exe 'after-acl'
    }
    Clear-KeyFiles

    # A sync tool delivers a new api-keys.json in the middle of an import.
    # The locked file is held here, so the import waits with the plain file
    # held; a second Sidekick then renames a new file over the plain file's
    # name, and only then is the locked file let go.
    Get-ChildItem -LiteralPath $root -Filter 'arrive.*' | Remove-Item -Force
    [IO.File]::WriteAllText($plainPath, "{`"claude`": `"$K1`"}", $utf8)
    [IO.File]::WriteAllBytes($lockedPath, (New-Object byte[] 0))
    $held = [IO.File]::Open($lockedPath, 'Open', 'Read', 'None')
    $inTime = $false
    try {
        $deliver = Start-Phase $exe 'arrive-deliver'
        Wait-File (Join-Path $dataRoot 'delivered.json') | Out-Null
        $import = Start-Phase $exe 'arrive-import'
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $importing = $false
        while (-not $importing -and $clock.ElapsedMilliseconds -lt 10000) {
            try { ([IO.File]::Open($plainPath, 'Open', 'Read', 'ReadWrite, Delete')).Dispose(); Start-Sleep -Milliseconds 5 }
            catch [IO.IOException] { $importing = $true }
        }
        $clock.Restart()
        [IO.File]::WriteAllText((Join-Path $root 'arrive.go'), 'go')
        $delivered = Wait-File (Join-Path $root 'arrive.done') 5000
        $inTime = $importing -and $delivered -and $clock.ElapsedMilliseconds -lt 700
    } finally { $held.Dispose() }
    Wait-Phase $deliver
    Wait-Phase $import
    if (-not $inTime) { Write-Host "      [$bits] the new file was not delivered while the import was waiting; the two results above say nothing about that case - run again" }
    Check $inTime "[$bits] delivered meanwhile: the new file arrived while the import held the first one"
    Invoke-Phase $exe 'after-arrive'
    Get-ChildItem -LiteralPath $root -Filter 'arrive.*' | Remove-Item -Force
    Clear-KeyFiles

    # Killed part-way through imports and saves, twenty times. After every
    # kill: the locked file is whole or still missing; the plain file is a
    # valid key file or gone; no other file is in the data folder; and once
    # there has been a key, there is always one to use - in the locked file
    # or, not yet imported, in the plain one. If a kill leaves anything
    # else, every kill is listed and the files are kept.
    $good = 0; $kills = @(); $hadKey = $false
    foreach ($n in 1..20) {
        Remove-Item -LiteralPath (Join-Path $root 'kill.ready') -ErrorAction SilentlyContinue
        $p = Start-Phase $exe 'kill-loop'
        $ready = Wait-File (Join-Path $root 'kill.ready')
        $clock = [Diagnostics.Stopwatch]::StartNew()
        Start-Sleep -Milliseconds (Get-Random -Minimum 5 -Maximum 250)
        $byItself = $p.HasExited
        if (-not $byItself) { Stop-Process -Id $p.Id -Force }
        $ms = $clock.ElapsedMilliseconds
        $p.WaitForExit()
        Wait-Phase $p -timeoutSec 5 -Killed
        Start-Sleep -Milliseconds 50
        $lockedState = Get-KillState $lockedPath $true
        $plainState = Get-KillState $plainPath $false
        $others = @(Get-ChildItem -LiteralPath (Split-Path $plainPath) -Force | Where-Object { $_.Name -ne 'api-keys.json' } | ForEach-Object { $_.Name })
        $hasKey = (Test-HasClaude $lockedPath $true) -or (Test-HasClaude $plainPath $false)
        $ok = (-not $byItself) -and ($lockedState -in 'whole', 'missing') -and ($plainState -in 'whole', 'missing') -and
              ($others.Count -eq 0) -and ($hasKey -or -not $hadKey)
        if ($ok) { $good++ }
        else {
            $evidence = Join-Path $root "kill-evidence\$bits-$n"
            New-Item -ItemType Directory -Force -Path $evidence | Out-Null
            foreach ($f in $plainPath, $lockedPath) { if (Test-Path -LiteralPath $f) { Copy-Item -LiteralPath $f -Destination $evidence -ErrorAction SilentlyContinue } }
        }
        $kills += "kill $n $(if ($ok) { 'fine' } else { 'NOT FINE' }): $(if ($byItself) { "Sidekick had stopped by itself (exit code $($p.ExitCode))" } else { "killed $ms ms after it was ready" }); " +
            "locked: $lockedState; plain: $plainState; a usable Anthropic key: $hasKey (before this kill: $hadKey); other files in the data folder: $($others -join ', ')"
        $hadKey = $hadKey -or $hasKey
    }
    Check ($good -eq 20) "[$bits] kill: Sidekick killed part-way through imports and saves 20 times - both files whole, a usable key and no stray file every time"
    if ($good -ne 20) {
        $kills | ForEach-Object { Write-Host "      [$bits] $_" }
        Write-Host "      [$bits] the files are kept in $(Join-Path $root 'kill-evidence')"
    }
    Clear-KeyFiles
    Get-ChildItem -LiteralPath (Split-Path $lockedPath) -Filter '*.tmp' | Remove-Item -Force
}

# --- No key text anywhere but the files meant to hold it in plain ------------
$keys = @()
$keyList = Join-Path $root 'keys.txt'
if (Test-Path -LiteralPath $keyList) { $keys += [IO.File]::ReadAllLines($keyList, $utf8) | Where-Object { $_ } }
$keys += $DS, 'sk-race', 'core-race-', 'sk-ant-test-Kill-', 'sk-test-Kill', 'sk-test-RacePlain-', 'sk-test-long-'
$plainOnPurpose = @((Join-Path $run 'settings.ini'), (Join-Path $run 'ChatGptAPI.ini'), $keyList, $wrapper,
    (Join-Path $root 'kill-deliver.json'), (Join-Path $dataRoot 'delivered.json'))
$leaks = @()
Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $plainOnPurpose -notcontains $_.FullName -and $_.Name -notlike 'stdout-*' -and $_.Name -notlike 'api-keys.json' -and
    $_.DirectoryName -ne (Join-Path $root 'core') -and $_.FullName -notlike (Join-Path $root 'kill-evidence\*')
} | ForEach-Object {
    $bytes = [IO.File]::ReadAllBytes($_.FullName)
    $asText8 = [Text.Encoding]::UTF8.GetString($bytes)
    $asText16 = [Text.Encoding]::Unicode.GetString($bytes)
    foreach ($needle in $keys) {
        if ($asText8.Contains($needle) -or $asText16.Contains($needle)) { $leaks += "$($_.FullName.Substring($root.Length + 1))" ; break }
    }
}
$checked = (Get-ChildItem -LiteralPath $root -Recurse -File).Count
Check ($keys.Count -gt 10 -and $leaks.Count -eq 0) "no key text (UTF-8 or UTF-16) in any log, locked file, set-aside copy or result - $($keys.Count) keys, $checked files$(if ($leaks) { ': ' + ($leaks -join ', ') })"

Assert-RealUntouched 'the whole run'
Write-Host ''
Write-Host "$($script:passed) passed, $($script:failed) failed"
if ($script:failed -eq 0 -and -not $Keep) {
    # The copy of Plugin Core stays loaded until this process ends, so it
    # cannot go with the rest; it holds no keys.
    Get-ChildItem -LiteralPath $root -Force | Where-Object { $_.Name -ne 'core' } | Remove-Item -Recurse -Force
    try { Remove-Item -LiteralPath $root -Recurse -Force } catch { Write-Host "INFO  left behind (in use until this run ends): $root\core" }
}
else { Write-Host "Scratch folder kept: $root" }
exit $(if ($script:failed -eq 0) { 0 } else { 1 })
