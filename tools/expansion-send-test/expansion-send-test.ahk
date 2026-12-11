; tools/expansion-send-test/expansion-send-test.ahk - tests for text
; expansion: which expansions are typed and which pasted, what reaches the
; window, and that the clipboard always comes back.
;
; Not run on its own. expansion-send-test.ps1 writes a scratch folder holding
; a test data\expansions.json, generates data\expansions.gen.ahk from it with
; the real generator, and runs a small script that includes Sidekick's lib
; files, that generated file and this one.
;
; Phase "unit" sends nothing. Phase "live" fires the generated hotstrings by
; typing their abbreviations as synthesised keystrokes, while observer.ahk
; swallows every synthesised keystroke before it can reach a window and logs
; it. No window is shown or focused; the user can keep working. The real
; clipboard is used (a paste cannot be tested otherwise): it is saved at the
; start and put back at the end, and each value the test puts on it is
; marked as not to be recorded by clipboard history.
;
; Results go to results-<phase>.txt as PASS / FAIL / INFO lines.

OnError(T_OnError)
T_OnError(e, *) {
    T_Line("FAIL  unexpected error: " e.Message " (" e.File " line " e.Line ", " e.What ", extra: " e.Extra ")`n" e.Stack)
    ExitApp(9)
}

global T_Phase   := A_Args.Length >= 1 ? A_Args[1] : ""
global T_Results := A_ScriptDir "\results-" T_Phase ".txt"
global T_Fails   := 0
global T_Cases   := []          ; attempts: [name, kind, text, end char, trigger, set aside]
global T_CaseNo  := 0
global T_Saved   := ""
global T_Restore := false

; The texts, one place: expansions.json is written from the same strings by
; the runner, and they are checked against what comes out.
T_LongText() {
    return "• Title: Example composition`n• Calculation: xxx words "
         . "total, minus standard bits & any similar text from previous projects "
         . "for the same end client = xxx words × 0.12 = €xxx"
}
T_QuoteText() {
    return ' He said "a `; b" 100% {braces} back``tick !+^# C:\path\ `;end '
}
T_BigText() {
    big := ""
    Loop 400
        big .= "Line " A_Index ": the quick brown fox jumps over the lazy dog. €×•`n"
    return big
}

T_Main()

T_Main() {
    switch T_Phase, false {
        case "setup": T_SetupPhase()
        case "noop": ExitApp(0)
        case "unit": T_UnitPhase()
        case "live": T_LivePhase()
        default:
            T_Line("FAIL  unknown phase '" T_Phase "'")
            ExitApp(2)
    }
    ExitApp(T_Fails ? 1 : 0)
}

; ---------------------------------------------------------------------------
; Phase "setup": write the test expansions and generate the script from them
; with the real generator. 13 test entries, and 6,000 more so that every
; later phase loads a file the size of a real one (a third of them long).
; ---------------------------------------------------------------------------
T_SetupPhase() {
    global EX_Entries
    EX_Entries := []
    add(t, text, o := "") => EX_Entries.Push(Map("trigger", t, "text", text, "options", o))
    add("qzlong", T_LongText())
    add("qzquote", T_QuoteText())
    add("qzstar", T_LongText(), "*")
    add("qzomit", T_LongText(), "O")
    add("qzshort", "Supervertaler Sidekick")
    add("qzdate", "Dated {date:yyyy} - long enough to be pasted rather than typed")
    add("qzbig", T_BigText())
    Loop 6000
        add("qzs" A_Index, Mod(A_Index, 3) ? "word " A_Index : "A longer stored text, number " A_Index ", to be pasted")
    EX_Save()
    r := EX_Generate()
    T_Check(r["ok"] && r["written"] = 6007 && r["skipped"].Length = 0,
            "setup: 6,007 expansions generated (" r["written"] ")")
}

; ---------------------------------------------------------------------------
; Phase "unit"
; ---------------------------------------------------------------------------
T_UnitPhase() {
    T_Check(!EX_ShouldPaste("Supervertaler"), "typed: a word")
    T_Check(!EX_ShouldPaste(StrRepeat("x", 30)), "typed: 30 characters")
    T_Check(EX_ShouldPaste(StrRepeat("x", 31)), "pasted: 31 characters")
    T_Check(EX_ShouldPaste("a`nb") && EX_ShouldPaste("a`r`nb"), "pasted: anything with a line break, however short")
    T_Check(EX_ShouldPaste(T_LongText()), "pasted: the expansion from the bug report")

    ; The generated file, read back as text.
    gen := FileRead(EX_GenPath(), "UTF-8")
    T_Check(RegExMatch(gen, "m)^:X:qzlong::EX_Insert\(`".*`", false\)$"),
            "generated: a long entry becomes one X line calling EX_Insert")
    T_Check(RegExMatch(gen, "m)^:X\*:qzstar::EX_Insert\(") && RegExMatch(gen, "m)^:XO:qzomit::.*, true\)$"),
            "generated: options are kept, and O tells EX_Insert to leave out the ending character")
    T_Check(RegExMatch(gen, "m)^::qzshort::Supervertaler Sidekick$"),
            "generated: a short entry stays an ordinary typed hotstring")
    T_Check(InStr(gen, "a ```; b") && InStr(gen, "\ ```;end"),
            "generated: a semicolon in a pasted text is escaped, not read as a comment")

    ; An install upgraded from the old generator rewrites its file once.
    T_Check(InStr(gen, EX_GEN_STAMP) && !EX_Stale(), "stamp: a freshly generated file is current")
    old := StrReplace(gen, EX_GEN_STAMP "`r`n", "")
    FileDelete(EX_GenPath()), FileAppend(old, EX_GenPath(), "UTF-8")
    T_Check(EX_Stale(), "stamp: a file from the old generator (no stamp) is rewritten at the next start")
    FileDelete(EX_GenPath()), FileAppend(gen, EX_GenPath(), "UTF-8")
    T_Check(!EX_Stale(), "stamp: and is current again once rewritten")

    ; Scale: 6,000 entries, a third of them long, generated and loaded.
    T_Line("INFO  scale figures are written by the runner (generate + load of 6,000 entries)")

}

; ---------------------------------------------------------------------------
; Phase "live"
; ---------------------------------------------------------------------------
T_LivePhase() {
    global T_Saved, T_Restore

    if !FileExist(A_ScriptDir "\ready.txt") {
        T_Line("ABORT  the observer is not running; nothing was sent")
        ExitApp(2)
    }
    T_Saved := ClipboardAll()
    T_Restore := true
    OnExit(T_PutBackUsersClipboard)
    SendLevel(1)                  ; so these hotstrings see the typed triggers
    ; Warm-up. The first {Text} send of a run came out with its space as an
    ; Alt tap (seen 11 Dec 2026, before any expansion code ran); one throwaway
    ; send first keeps that out of the cases. F23 is no case marker.
    SendEvent("{F23}{Text}x ")
    Sleep(300)

    T_Case("long multi-line text, ended by a space", "paste", "qzlong", " ", T_LongText(), " ")
    T_Case("ended by a full stop", "paste", "qzlong", ".", T_LongText(), ".")
    T_Case("quotes, braces, percent, backtick, semicolon, !+^#", "paste", "qzquote", " ", T_QuoteText(), " ")
    T_Case("option *: no ending character", "paste", "qzstar", "", T_LongText(), "")
    T_Case("option O: ending character swallowed", "paste", "qzomit", " ", T_LongText(), "")
    T_Case("{date} filled in, then pasted", "paste", "qzdate", " ",
           "Dated " FormatTime(, "yyyy") " - long enough to be pasted rather than typed", " ")
    T_Case("20,000 characters, 400 lines", "paste", "qzbig", " ", T_BigText(), " ")
    T_Case("short text is still typed", "type", "qzshort", " ", "Supervertaler Sidekick", " ")

    ; Failure: another program holds the clipboard. Nothing may be pasted;
    ; the text is typed instead and the clipboard is left alone.
    T_Case("clipboard locked by another program: typed instead", "type", "qzlong", " ", T_LongText(), " ", 3500)

    ; Failure: the window never asks for the text.
    FileAppend("", A_ScriptDir "\noread")
    T_Case("window never pastes: gives up, clipboard put back", "late", "qzlong", " ", T_LongText(), " ")
    FileDelete(A_ScriptDir "\noread")

    ; The user's clipboard was empty, or held something that is not text.
    T_Case("an empty clipboard stays empty", "paste", "qzlong", " ", T_LongText(), " ", 0, "empty")
    T_Case("a clipboard holding something other than text gets it back", "paste", "qzlong", " ", T_LongText(), " ", 0, "blob")

    ; SK_ClipRestore gives up, without throwing, when the clipboard stays locked.
    lockFile := A_ScriptDir "\locked.txt"
    try FileDelete(lockFile)
    saved := ClipboardAll()
    pid := T_LockClipboard(4000, lockFile)
    Loop 100 {
        if FileExist(lockFile)
            break
        Sleep(20)
    }
    t0 := A_TickCount
    ok := ""
    try ok := SK_ClipRestore(saved)
    catch as e
        ok := "threw: " e.Message
    T_Check(ok == false && A_TickCount - t0 < 3000,
            "restore: a clipboard locked by another program makes it give up, without an error (" ok ", " (A_TickCount - t0) "ms)")
    ProcessWaitClose(pid, 5)

    ; Someone copies while a paste is waiting for the window: theirs stays.
    FileAppend("", A_ScriptDir "\noread")
    T_Case("someone copies during the paste: their copy is kept", "late", "qzlong", " ", T_LongText(), " ", 0, "text", 600)
    FileDelete(A_ScriptDir "\noread")

    ; Let the observer go, then read what it saw.
    FileAppend("", A_ScriptDir "\done.txt")
    log := A_ScriptDir "\observer-log.txt"
    Loop 100 {
        if FileExist(log)
            break
        Sleep(100)
    }
    Sleep(200)
    if !FileExist(log) {
        T_Line("FAIL  the observer wrote no log")
        return
    }
    T_Analyse(log)
}

; One case: put a known value on the clipboard, mark the case in the observer's
; log with F24, type the abbreviation and its ending character, then check the
; clipboard came back.
;
; The user's own keystrokes and clicks go through the same hotstring
; recogniser, and one landing mid-abbreviation stops it firing, exactly as it
; would in real typing (measured 11 Dec 2026: the misses all had input from
; the user during the 10ms of typing). Such an attempt is set aside and the
; case typed again; an attempt is only judged when nobody else typed during it.
T_Case(name, kind, trigger, typedEnd, text, endOut, lockMs := 0, start := "text", copyAfterMs := 0) {
    global T_Cases, T_CaseNo, T_Saved
    T_CaseNo++
    Loop 5 {
        lockPid := 0
        ; If the user has copied something since the last case, that is now
        ; the clipboard to give back at the end.
        if !T_ClipboardIsOurs()
            T_Saved := ClipboardAll()
        if (start = "empty")
            T_SetClipboardEmpty()
        else if (start = "blob")
            T_SetClipboardBlob()
        else
            T_SetClipboardMarked("SENTINEL " T_CaseNo)
        if lockMs {
            lockFile := A_ScriptDir "\locked.txt"
            try FileDelete(lockFile)
            lockPid := T_LockClipboard(lockMs, lockFile)
            Loop 100 {
                if FileExist(lockFile)
                    break
                Sleep(20)
            }
        }

        attempt := [T_CaseNo ": " name, kind, text, endOut, trigger, false]
        T_Cases.Push(attempt)
        ; Started before typing: once the hotstring fires, its thread runs
        ; first, and a copy started after it would land after the restore
        ; and prove nothing.
        if copyAfterMs
            Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\copy-later.ahk" ' copyAfterMs ' "USER COPY ' T_CaseNo '"')
        t0 := A_TickCount
        SendEvent("{F24}")
        SendEvent("{Text}" trigger typedEnd)
        quiet := A_TimeIdlePhysical >= A_TickCount - t0
        Sleep(kind = "late" ? 2600 : (lockPid ? 2500 : 500))
        if lockPid
            ProcessWaitClose(lockPid, 6)
        Sleep(100)
        ; Something not ours on the clipboard means the user copied during the
        ; case (unless this case staged that itself): judge it again later.
        if (!copyAfterMs && !T_ClipboardIsOurs())
            quiet := false
        if quiet
            break
        attempt[6] := true              ; disturbed: not judged
        T_Line("INFO  " T_CaseNo ": " name " - the user typed or clicked during it; typing it again")
        Sleep(300)
    }

    n := T_CaseNo
    if (start = "empty")
        T_Check(DllCall("CountClipboardFormats") = 0, n ": " name " - clipboard empty again afterwards")
    else if (start = "blob")
        T_Check(T_ClipboardHasBlob(), n ": " name " - the same bytes are back afterwards")
    else {
        now := ""
        try now := A_Clipboard
        want := copyAfterMs ? "USER COPY " n : "SENTINEL " n
        T_Check(now == want, n ": " name " - clipboard afterwards: '" SubStr(now, 1, 30) "', expected '" want "'")
    }
}

; Reads the observer's log and checks each case against what it should have
; produced.
T_Analyse(logPath) {
    global T_Cases
    segs := Map()
    clips := Map()
    for line in StrSplit(FileRead(logPath, "UTF-8"), "`n", "`r") {
        f := StrSplit(line, "`t")
        if (f.Length < 2)
            continue
        seg := Integer(f[2])
        if (f[1] = "K") {
            if !segs.Has(seg)
                segs[seg] := []
            segs[seg].Push(Map("vk", Integer(f[4]), "sc", Integer(f[5]), "up", f[6] = "1", "ctrl", f[7] = "1"))
        } else if (f[1] = "C") {
            if !clips.Has(seg)
                clips[seg] := []
            clips[seg].Push(Map("how", f[3], "excluded", f.Length >= 4 && f[4] = "1",
                                "text", f.Length >= 5 ? T_Unescape(f[5]) : ""))
        }
    }

    for i, c in T_Cases {
        if c[6]
            continue
        name := c[1]
        kind := c[2], text := c[3], endOut := c[4], trigger := c[5]
        ev := segs.Has(i) ? segs[i] : []
        cl := clips.Has(i) ? clips[i] : []

        bs := 0, pasteAt := 0, downs := 0
        for j, e in ev {
            if (e["up"])
                continue
            if (e["vk"] = 0x08)
                bs++
            else if (e["vk"] = 0x56 && e["ctrl"] && !pasteAt)
                pasteAt := j
            if !(e["vk"] >= 0xA0 && e["vk"] <= 0xA5) && !(e["vk"] >= 0x10 && e["vk"] <= 0x12)
                downs++
        }
        ; With "*" the last letter fires the expansion and never reaches the
        ; window, so there is one letter fewer to rub out.
        wantBs := StrLen(trigger) - (endOut = "" && trigger = "qzstar" ? 1 : 0)
        T_Check(bs = wantBs, name " - the abbreviation is rubbed out (" bs " backspaces, " wantBs " expected)")

        if (kind = "type") {
            T_Check(!pasteAt && cl.Length = 0, name " - no paste")
            ; trigger + F24 + backspaces + the text + the ending character
            minDowns := 1 + StrLen(trigger) + bs + StrLen(StrReplace(text, "`r")) + StrLen(endOut)
            T_Check(downs >= minDowns, name " - the text was typed (" downs " keystrokes, at least " minDowns " expected)")
            continue
        }

        T_Check(pasteAt > 0, name " - Ctrl+V sent")
        if (kind = "late") {
            T_Check(cl.Length = 1 && cl[1]["how"] = "noread", name " - the window did not read it (as staged)")
            ; nothing typed in its place: a late paste may still land, and the
            ; text must not then appear twice
            T_Check(downs <= 1 + StrLen(trigger) + bs + 1 + StrLen(endOut), name " - nothing typed instead")
        } else {
            T_Check(cl.Length = 1 && cl[1]["how"] = "read" && cl[1]["text"] == text,
                    name " - the window got exactly the text (" (cl.Length ? StrLen(cl[1]["text"]) : 0) " of " StrLen(text) " characters)")
            T_Check(cl.Length = 1 && cl[1]["excluded"], name " - marked as not to be recorded by clipboard history")
        }

        ; The ending character comes after the paste, and only once.
        after := ""
        for j, e in ev {
            if (j > pasteAt && !e["up"] && e["vk"] != 0x11 && !(e["vk"] >= 0xA0 && e["vk"] <= 0xA5))
                after .= T_KeyChar(e)
        }
        T_Check(after == endOut, name " - ending character after the paste: '" after "', expected '" endOut "'")
    }
}

T_KeyChar(e) {
    if (e["vk"] = 0xE7)
        return Chr(e["sc"])
    if (e["vk"] = 0x20)
        return " "
    if (e["vk"] = 0xBE)
        return "."
    return "{" Format("{:02X}", e["vk"]) "}"
}

; ---------------------------------------------------------------------------
; Clipboard helpers. Every value put on the clipboard here carries the
; "do not record" mark, so the test leaves nothing in Win+V history.
; ---------------------------------------------------------------------------
T_SetClipboardMarked(text) {
    T_ClipWrite(13, SK_GlobalText(text))
}

T_SetClipboardBlob() {
    fmt := DllCall("RegisterClipboardFormat", "Str", "SidekickTestBlob", "UInt")
    h := DllCall("GlobalAlloc", "UInt", 0x0042, "UPtr", 16, "Ptr")
    p := DllCall("GlobalLock", "Ptr", h, "Ptr")
    Loop 16
        NumPut("UChar", A_Index * 7, p, A_Index - 1)
    DllCall("GlobalUnlock", "Ptr", h)
    T_ClipWrite(fmt, h)
}

T_ClipboardHasBlob() {
    fmt := DllCall("RegisterClipboardFormat", "Str", "SidekickTestBlob", "UInt")
    if !DllCall("OpenClipboard", "Ptr", A_ScriptHwnd)
        return false
    ok := false
    h := DllCall("GetClipboardData", "UInt", fmt, "Ptr")
    if h {
        p := DllCall("GlobalLock", "Ptr", h, "Ptr")
        ok := true
        Loop 16
            ok := ok && NumGet(p, A_Index - 1, "UChar") = A_Index * 7
        DllCall("GlobalUnlock", "Ptr", h)
    }
    ok := ok && !DllCall("IsClipboardFormatAvailable", "UInt", 13)
    DllCall("CloseClipboard")
    return ok
}

T_SetClipboardEmpty() {
    if SK_ClipOpen(A_ScriptHwnd) {
        DllCall("EmptyClipboard")
        DllCall("CloseClipboard")
    }
}

T_ClipWrite(fmt, h) {
    if !SK_ClipOpen(A_ScriptHwnd)
        throw Error("could not open the clipboard")
    DllCall("EmptyClipboard")
    DllCall("SetClipboardData", "UInt", fmt, "Ptr", h)
    DllCall("SetClipboardData", "UInt", SK_ExcludeFormat(), "Ptr", SK_GlobalBytes(4))
    DllCall("CloseClipboard")
}

; Another process that opens the clipboard and holds it.
T_LockClipboard(ms, readyFile) {
    script := A_ScriptDir "\lock-clipboard.ahk"
    Run('"' A_AhkPath '" /ErrorStdOut "' script '" ' ms ' "' readyFile '"', , , &pid)
    return pid
}

; Everything the test puts on the clipboard carries the "do not record" mark
; (or is the empty or test-blob state). Anything else came from the user.
T_ClipboardIsOurs() {
    return SK_ClipboardIsExcluded() || DllCall("CountClipboardFormats") = 0
        || DllCall("IsClipboardFormatAvailable", "UInt", DllCall("RegisterClipboardFormat", "Str", "SidekickTestBlob", "UInt"))
}

; Gives the user's clipboard back, unless they have copied something since.
T_PutBackUsersClipboard(*) {
    global T_Saved, T_Restore
    if (T_Restore && T_ClipboardIsOurs()) {
        T_Restore := false
        Loop 20 {
            try {
                A_Clipboard := T_Saved
                break
            }
            Sleep(50)
        }
    }
}

; ---------------------------------------------------------------------------
T_Unescape(s) {
    s := StrReplace(s, "\\", Chr(1))
    s := StrReplace(s, "\r", "`r")
    s := StrReplace(s, "\n", "`n")
    s := StrReplace(s, "\t", "`t")
    return StrReplace(s, Chr(1), "\")
}

StrRepeat(s, n) {
    out := ""
    Loop n
        out .= s
    return out
}

T_Check(ok, name) {
    global T_Fails
    if !ok
        T_Fails++
    T_Line((ok ? "PASS  " : "FAIL  ") name)
}

T_Line(line) {
    global T_Results
    Loop 20 {                   ; a virus scanner can hold the file a moment
        try {
            FileAppend(line "`n", T_Results, "UTF-8")
            return
        }
        Sleep(50)
    }
}
