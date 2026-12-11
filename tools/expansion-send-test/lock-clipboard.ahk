#Requires AutoHotkey v2.0
#NoTrayIcon
; Holds the clipboard open for a while, as a slow or stuck program would.
;   lock-clipboard.ahk <milliseconds> <file to write once it holds it>
OnError((e, *) => ExitApp(9))
ms := Integer(A_Args[1])
if !DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
    ExitApp(3)
FileAppend("locked", A_Args[2], "UTF-8-RAW")
Sleep(ms)
DllCall("CloseClipboard")
ExitApp(0)
