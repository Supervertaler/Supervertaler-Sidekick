#Requires AutoHotkey v2.0
#NoTrayIcon
; Copies a text to the clipboard after a delay, as a user pressing Ctrl+C in
; another program would. The text is marked so Win+V history skips it.
;   copy-later.ahk <milliseconds> <text>
OnError((e, *) => ExitApp(9))
Sleep(Integer(A_Args[1]))
text := A_Args[2]
Loop 50 {
    if DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
        break
    Sleep(10)
}
DllCall("EmptyClipboard")
h := DllCall("GlobalAlloc", "UInt", 0x0002, "UPtr", (StrLen(text) + 1) * 2, "Ptr")
StrPut(text, DllCall("GlobalLock", "Ptr", h, "Ptr"), "UTF-16")
DllCall("GlobalUnlock", "Ptr", h)
DllCall("SetClipboardData", "UInt", 13, "Ptr", h)
DllCall("SetClipboardData", "UInt", DllCall("RegisterClipboardFormat", "Str", "ExcludeClipboardContentFromMonitorProcessing", "UInt"),
        "Ptr", DllCall("GlobalAlloc", "UInt", 0x0042, "UPtr", 4, "Ptr"))
DllCall("CloseClipboard")
ExitApp(0)
