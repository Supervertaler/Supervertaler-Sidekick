#Requires AutoHotkey v2.0
; ===========================================================================
; lib/paste.ahk — put a piece of text into the focused window in one go.
;
; Typing a long text means sending hundreds of separate keystrokes, with
; Shift and AltGr pressed and released around every capital, colon and euro
; sign. Any window that falls behind on that stream can drop keys, reorder
; them, or apply a modifier to the wrong key. On 11 Dec 2026, Windows 11
; Notepad lost the capitals and the colon from "• Title: ...", dropped whole
; words, moved a line break and typed "4" for "€". A paste is one keystroke
; that no window can get wrong.
;
; How the paste stays safe:
;
; - The user's clipboard is saved first and is always put back, on every path,
;   including a failure partway through.
; - The text is offered with *delayed rendering*: the clipboard holds a promise,
;   and Windows asks this script for the text at the moment the window actually
;   reads it. So we know when the paste has happened. A slow window cannot end
;   up pasting the restored old clipboard because we put it back too early,
;   which is what a fixed wait would risk on exactly the windows that need this.
; - The text is marked "ExcludeClipboardContentFromMonitorProcessing", the
;   Windows convention that keeps it out of clipboard history (Win+V), cloud
;   clipboard, Sidekick's own clipboard list and other clipboard managers.
; ===========================================================================

global SK_PasteGui      := ""       ; hidden window that owns our clipboard offer
global SK_PastePending  := ""       ; the text Windows will ask for
global SK_PasteRendered := false    ; true once a window has asked for it

; The registered format that tells clipboard watchers to leave the content alone.
SK_ExcludeFormat() {
    static fmt := DllCall("RegisterClipboardFormat",
                          "Str", "ExcludeClipboardContentFromMonitorProcessing", "UInt")
    return fmt
}

; True when what is on the clipboard now is marked as not to be recorded.
SK_ClipboardIsExcluded() {
    return DllCall("IsClipboardFormatAvailable", "UInt", SK_ExcludeFormat()) != 0
}

; Pastes text into the focused window. Returns:
;   "pasted"  the window took the text
;   "late"    Ctrl+V was sent but no window asked for the text in time; the
;             clipboard has been put back regardless
;   ""        the clipboard could not be used; nothing was sent, and the
;             clipboard is as it was. The caller should type the text instead.
SK_PasteText(text, waitMs := 2000) {
    global SK_PastePending, SK_PasteRendered

    try saved := ClipboardAll()
    catch
        return ""                       ; locked by another program: hands off

    hwnd := SK_PasteWindow()
    if !SK_ClipOpen(hwnd)
        return ""

    ; From here the clipboard is ours to put back, whatever happens. Nothing
    ; is thrown out of here: this runs inside a hotstring, where an error
    ; would be a dialogue in the middle of the user's typing.
    isOpen := true
    sent := false
    result := ""
    try {
        SK_PastePending  := text
        SK_PasteRendered := false
        if DllCall("EmptyClipboard") {
            ; NULL data = delayed rendering: Windows sends WM_RENDERFORMAT
            ; when someone reads CF_UNICODETEXT (or CF_TEXT, derived from it).
            ; Its return value is NULL even on success (it returns the data
            ; handle, and there is none), so success is checked below.
            DllCall("SetClipboardData", "UInt", 13, "Ptr", 0, "Ptr")
            hEx := SK_GlobalBytes(4)
            if (hEx && !DllCall("SetClipboardData", "UInt", SK_ExcludeFormat(), "Ptr", hEx, "Ptr"))
                DllCall("GlobalFree", "Ptr", hEx)
            DllCall("CloseClipboard")
            isOpen := false
            ok := DllCall("IsClipboardFormatAvailable", "UInt", 13)
                && DllCall("GetClipboardOwner", "Ptr") = hwnd

            if ok {
                ; The hotstring's thread starts out uninterruptible; the
                ; window's request for the text has to reach SK_PasteOnRender.
                Critical("Off")
                sent := true
                Send("^v")
                deadline := A_TickCount + waitMs
                while (!SK_PasteRendered && A_TickCount < deadline)
                    Sleep(10)
            }
        }
    }
    if isOpen
        DllCall("CloseClipboard")
    if sent
        result := SK_PasteRendered ? "pasted" : "late"

    ; Put the user's clipboard back, but only over our own offer. If anything
    ; else is on the clipboard now, the user (or a program) has copied since,
    ; and that is not ours to overwrite.
    if (DllCall("GetClipboardOwner", "Ptr") = hwnd)
        SK_ClipRestore(saved)
    else
        SK_PastePending := ""
    return result
}

; The hidden window that owns the clipboard while a paste is on offer. Never
; shown.
SK_PasteWindow() {
    global SK_PasteGui
    if (SK_PasteGui = "") {
        SK_PasteGui := Gui("-Caption +ToolWindow")
        OnMessage(0x0305, SK_PasteOnRender)     ; WM_RENDERFORMAT
        OnMessage(0x0306, SK_PasteOnRender)     ; WM_RENDERALLFORMATS
    }
    return SK_PasteGui.Hwnd
}

; Another program can hold the clipboard open for a moment; try briefly.
SK_ClipOpen(hwnd) {
    Loop 10 {
        if DllCall("OpenClipboard", "Ptr", hwnd)
            return true
        Sleep(15)
    }
    return false
}

; Windows asks for the promised text. WM_RENDERFORMAT arrives with the
; clipboard already open by the reader; WM_RENDERALLFORMATS (our window going
; away while still owning the offer) needs it opened here.
;
; These messages also reach AutoHotkey's own main window, which handles them
; itself, including while the script is exiting and its globals are already
; gone. Anything not for our window is left alone: no return value means
; AutoHotkey carries on as if this function did not exist.
SK_PasteOnRender(wParam, lParam, msg, hwnd) {
    global SK_PasteGui, SK_PastePending, SK_PasteRendered
    if !IsSet(SK_PasteGui) || !(SK_PasteGui is Gui) || hwnd != SK_PasteGui.Hwnd
        return
    if !IsSet(SK_PastePending)
        return
    if (msg = 0x0306) {
        if !DllCall("OpenClipboard", "Ptr", hwnd)
            return 0
        if (DllCall("GetClipboardOwner", "Ptr") != hwnd) {
            DllCall("CloseClipboard")
            return 0
        }
    }
    h := SK_GlobalText(SK_PastePending)
    if (h && !DllCall("SetClipboardData", "UInt", 13, "Ptr", h))
        DllCall("GlobalFree", "Ptr", h)
    if (msg = 0x0306)
        DllCall("CloseClipboard")
    SK_PasteRendered := true
    return 0
}

; Puts the saved clipboard back. AutoHotkey itself keeps trying for up to a
; second (#ClipboardTimeout) when another program holds the clipboard open;
; this tries twice. If it never lets go, our offer stays on the clipboard,
; which is still valid text rather than a broken promise.
SK_ClipRestore(saved) {
    global SK_PastePending
    Loop 2 {
        try {
            A_Clipboard := saved
            SK_PastePending := ""
            return true
        }
    }
    return false
}

SK_GlobalText(text) {
    bytes := (StrLen(text) + 1) * 2
    h := DllCall("GlobalAlloc", "UInt", 0x0002, "UPtr", bytes, "Ptr")    ; GMEM_MOVEABLE
    if !h
        return 0
    p := DllCall("GlobalLock", "Ptr", h, "Ptr")
    StrPut(text, p, "UTF-16")
    DllCall("GlobalUnlock", "Ptr", h)
    return h
}

SK_GlobalBytes(n) {
    h := DllCall("GlobalAlloc", "UInt", 0x0042, "UPtr", n, "Ptr")         ; moveable, zeroed
    return h
}
