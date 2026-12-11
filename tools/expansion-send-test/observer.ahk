#Requires AutoHotkey v2.0
#Warn All, OutputDebug
#SingleInstance Off
; tools/expansion-send-test/observer.ahk - the safety net and the witness for
; expansion-send-test.ps1. Not run on its own.
;
; Installs a raw low-level keyboard hook and SWALLOWS every injected
; (synthesised) keystroke while it runs, so nothing the test sends ever
; reaches a real window: no window is shown, no focus is taken, and whatever
; the user is typing in goes untouched. Physical keystrokes pass straight
; through.
;
; Every swallowed keystroke is logged. When a Ctrl+V goes past, it plays the
; part of a window pasting: a moment later it reads the clipboard, as a real
; window would, and logs what it got and whether the content was marked as
; not to be recorded. If a file called "noread" exists beside the log, it
; plays a window that never pastes.
;
;   observer.ahk <log file> <ready file> <done file> <max seconds>
;
; Started BEFORE the driver: the hook installed last is called first, and the
; driver's hotstrings must see their own typed triggers before this hook
; swallows them. Exits when the done file appears, or after max seconds.

OnError(O_OnError)
O_OnError(e, *) {
    try FileAppend("observer: " e.Message " (line " e.Line ")`n", A_ScriptDir "\errors.txt", "UTF-8")
    ExitApp(9)
}

global O_Log     := A_Args.Length >= 1 ? A_Args[1] : ""
global O_Ready   := A_Args.Length >= 2 ? A_Args[2] : ""
global O_Done    := A_Args.Length >= 3 ? A_Args[3] : ""
global O_Seconds := A_Args.Length >= 4 ? Integer(A_Args[4]) : 30
global O_Lines   := []
global O_Ctrl    := false
global O_Seg     := 0
global O_Freq    := 0
global O_Hook    := 0
global O_Cb      := 0
global O_NoRead  := ""

if (O_Log = "" || O_Ready = "" || O_Done = "")
    ExitApp(2)
SplitPath(O_Log, , &dir)
O_NoRead := dir "\noread"

DllCall("QueryPerformanceFrequency", "Int64*", &O_Freq)
O_Cb := CallbackCreate(O_Proc, "Fast", 3)
O_Hook := DllCall("SetWindowsHookEx", "Int", 13, "Ptr", O_Cb,
                  "Ptr", DllCall("GetModuleHandle", "Ptr", 0, "Ptr"), "UInt", 0, "Ptr")
if !O_Hook
    ExitApp(3)
OnExit(O_Finish)
FileAppend("ready", O_Ready, "UTF-8-RAW")
SetTimer(() => ExitApp(0), -O_Seconds * 1000)
SetTimer(O_CheckDone, 100)
Persistent()

O_CheckDone() {
    global O_Done
    if FileExist(O_Done)
        ExitApp(0)
}

; Keep this short: a hook that answers slowly is skipped by Windows, and a
; skipped hook would let a test keystroke through to the user's window.
O_Proc(nCode, wParam, lParam) {
    global O_Lines, O_Ctrl, O_Seg
    if (nCode >= 0) {
        flags := NumGet(lParam, 8, "UInt")
        if (flags & 0x10) {                         ; LLKHF_INJECTED
            vk := NumGet(lParam, 0, "UInt")
            sc := NumGet(lParam, 4, "UInt")
            up := (wParam = 0x101 || wParam = 0x105) ? 1 : 0
            DllCall("QueryPerformanceCounter", "Int64*", &t := 0)
            if (vk = 0x11 || vk = 0xA2 || vk = 0xA3)
                O_Ctrl := !up
            if (vk = 0x87 && !up)                   ; F24: the driver's case marker
                O_Seg++
            O_Lines.Push("K`t" O_Seg "`t" t "`t" vk "`t" sc "`t" up "`t" (O_Ctrl ? 1 : 0))
            if (vk = 0x56 && !up && O_Ctrl)         ; Ctrl+V: paste, a moment later
                SetTimer(O_ReadClip.Bind(O_Seg), -15)
            return 1                                ; swallow it
        }
    }
    return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

O_ReadClip(seg) {
    global O_Lines, O_NoRead
    if FileExist(O_NoRead) {
        O_Lines.Push("C`t" seg "`tnoread`t`t")
        return
    }
    excluded := DllCall("IsClipboardFormatAvailable", "UInt",
        DllCall("RegisterClipboardFormat", "Str", "ExcludeClipboardContentFromMonitorProcessing", "UInt"))
    text := ""
    try text := A_Clipboard
    O_Lines.Push("C`t" seg "`tread`t" (excluded ? 1 : 0) "`t" O_Escape(text))
}

O_Escape(s) {
    s := StrReplace(s, "\", "\\")
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    return StrReplace(s, "`t", "\t")
}

O_Finish(*) {
    global O_Hook, O_Lines, O_Freq, O_Log
    if O_Hook
        DllCall("UnhookWindowsHookEx", "Ptr", O_Hook)
    O_Hook := 0
    out := "F`t" O_Freq "`n"
    for l in O_Lines
        out .= l "`n"
    try FileDelete(O_Log)
    FileAppend(out, O_Log, "UTF-8-RAW")
}
