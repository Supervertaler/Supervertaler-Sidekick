#!/bin/bash
# A double tap of Ctrl counts only when it was made on the keyboard. Programs that press
# their own shortcuts must not set it off: SuperVoice handing over to a dictation tool
# confirmed the segment in Trados.
#
#   bash tools/double-tap-test.sh [git revision]     (default: the working copy)
#
# Sends Ctrl alone, twice, for a fraction of a second. Leave the keyboard alone meanwhile.
# The other half, that a real double tap still works, takes real fingers.
cd "$(dirname "$0")/.." || exit 1
AHK="/c/Program Files/AutoHotkey/v2/AutoHotkey64.exe"
D="$(mktemp -d)"; trap 'rm -rf "$D"' EXIT
if [ -n "$1" ]; then git show "$1:lib/hotkeys.ahk"; else cat lib/hotkeys.ahk; fi | tr -d '\r' > "$D/src"
{
  cat <<'A'
#Requires AutoHotkey v2.0
#SingleInstance Force
global HK_DOUBLE_TAP_MS := 400, fired := 0
A
  awk '/^HK_DoubleTapOf\(key\)/,/^}/; /^HK_HotkeyName\(key\)/,/^}/; /^HK_BindDoubleTap\(/,/^}/' "$D/src"
  cat <<'A'
Count() {
    global fired += 1
}
Tap(vk) {
    DllCall("keybd_event", "UChar", vk, "UChar", 0, "UInt", 0, "Ptr", 0)
    Sleep 20
    DllCall("keybd_event", "UChar", vk, "UChar", 0, "UInt", 2, "Ptr", 0)
    Sleep 60
}
HK_BindDoubleTap("Ctrl", Count)
Sleep 500
Tap(0x11), Tap(0x11)
Sleep 200
FileAppend(fired " " A_TimeIdleKeyboard, A_ScriptDir "\result.txt")
ExitApp
A
} > "$D/t.ahk"
MSYS_NO_PATHCONV=1 timeout 15 "$AHK" /ErrorStdOut "$(cygpath -w "$D/t.ahk")" 2>&1
read -r fired idle < <(cat "$D/result.txt" 2>/dev/null; echo)
[ -n "$fired" ] || { echo "FAIL the test script did not run"; exit 1; }
[ "$idle" -ge 900 ] || { echo "UNSURE the keyboard was used during the test ($idle ms ago); run it again"; exit 2; }
if [ "$fired" = 0 ]; then echo "PASS two Ctrl taps sent by a program do nothing"; else echo "FAIL two Ctrl taps sent by a program counted as a double tap"; exit 1; fi
