; tools/update-check-test.ahk — offline tests for lib\update.ahk, the check
; for a newer Sidekick.
;
; Not run on its own. tools\update-check-test.ps1 writes a small script in a
; scratch folder that includes Sidekick's lib files and this one, and runs one
; phase of it at a time, in 64-bit and 32-bit AutoHotkey. settings.ini and
; version.txt are the scratch folder's, beside that script. The "send" phase
; asks a fake GitHub the runner serves on 127.0.0.1, never the real one.
;
; Results go to run\results-<phase>-<bits>.txt as PASS / FAIL / INFO lines.

global T_Root    := A_Args.Length >= 1 ? A_Args[1] : ""
global T_Phase   := A_Args.Length >= 2 ? A_Args[2] : ""
global T_Results := A_ScriptDir "\results-" T_Phase "-" (A_PtrSize * 8) ".txt"
global T_Fails   := 0

T_Main()

T_Main() {
    DirCreate(A_ScriptDir "\data")
    ok := T_Root != "" && StrLen(T_Root) > 10 && InStr(SettingsFile(), T_Root "\") = 1
       && InStr(UP_VersionFile(), T_Root "\") = 1
    if !ok {
        T_Line("ABORT  not in the scratch folder: " SettingsFile() " | " UP_VersionFile())
        ExitApp(2)
    }
    switch T_Phase, false {
        case "unit": T_UnitPhase()
        case "send": T_SendPhase()
        default:
            T_Line("FAIL  unknown phase '" T_Phase "'")
            ExitApp(2)
    }
    ExitApp(T_Fails ? 1 : 0)
}

; ---------------------------------------------------------------------------
; Phase "unit": everything that needs no network.
; ---------------------------------------------------------------------------
T_UnitPhase() {
    global UP_Shown, UP_TICK_LABEL

    ; Versions.
    for good in ["2026.11.19.4", "v2026.11.19.4", "V1.2.3.4", "0.0.0.0"]
        T_Check(UP_Parse(good) is Array, "parse: a version - " good)
    for bad in ["", "2026.11.19", "1.2.3.4.5", "a.b.c.d", "2026.11.19.4-beta", " 2026.11.19.4", "2026.11.19.4`n",
                "v", "1..2.3", "1234567890.1.1.1", "latest"]
        T_Check(UP_Parse(bad) = "", "parse: not a version - '" T_Esc(bad) "'")
    T_Check(UP_Parse(20261119) = "" && UP_Parse([1, 2, 3, 4]) = "", "parse: a number or a list is not a version")

    T_Check(UP_IsNewer("2026.11.29.1", "2026.11.19.4"), "newer: a later day")
    T_Check(UP_IsNewer("v2026.11.19.5", "2026.11.19.4"), "newer: a later build of the same day, with a v")
    T_Check(UP_IsNewer("2026.11.19.10", "2026.11.19.9"), "newer: 10 is after 9 - numbers, not text")
    T_Check(UP_IsNewer("2026.12.1.1", "2026.11.30.9") && UP_IsNewer("2027.1.1.1", "2026.12.31.9"), "newer: a later month, a later year")
    T_Check(!UP_IsNewer("2026.2.1.1", "2026.11.1.1"), "newer: February is not after November")
    T_Check(!UP_IsNewer("2026.11.19.4", "2026.11.19.4"), "newer: the same version is not newer")
    T_Check(!UP_IsNewer("2026.10.18.1", "2026.11.19.4"), "newer: an older one is not newer")
    T_Check(!UP_IsNewer("", "2026.11.19.4") && !UP_IsNewer("2026.11.29.1", "") && !UP_IsNewer("junk", "junk"),
        "newer: nothing is newer than, or newer for, something that is not a version")

    ; GitHub's answer.
    T_Eq(UP_LatestFromJson('{"tag_name":"v2026.11.29.1","html_url":"https://example.invalid/x","body":"notes"}'), "2026.11.29.1",
        "answer: a release - its version, without the v")
    for bad in ["", "   ", "not json", "<html><body>502</body></html>", "[]", "[1,2]", '"v2026.11.29.1"', "{}",
                '{"message":"API rate limit exceeded"}', '{"tag_name":20261129}', '{"tag_name":["v2026.11.29.1"]}',
                '{"tag_name":"nightly"}', '{"tag_name":"v2026.11.29.1', '{"name":"v2026.11.29.1"}']
        T_Eq(UP_LatestFromJson(bad), "", "answer: not a release - " T_Esc(SubStr(bad, 1, 40)))
    big := '{"tag_name":"v2026.11.29.1","body":"' T_Repeat("x", 1100000) '"}'
    t0 := A_TickCount
    T_Check(UP_LatestFromJson(big) = "" && A_TickCount - t0 < 1000, "answer: over a megabyte is not read at all", (A_TickCount - t0) " ms")
    notes := '{"body":"' T_Repeat("release notes ", 20000) '","tag_name":"v2026.11.29.1"}'
    t0 := A_TickCount
    T_Eq(UP_LatestFromJson(notes), "2026.11.29.1", "answer: 280 KB of release notes, still read")
    T_Info("answer: 280 KB parsed in " (A_TickCount - t0) " ms")

    ; Once a day.
    now := "20261129120000"
    T_Check(UP_Due("", now) && UP_Due("yesterday", now) && UP_Due("2026112912", now), "due: never asked, or a time that is not one")
    T_Check(!UP_Due("20261129110000", now) && !UP_Due("20261128120100", now), "due: not within 24 hours of the last answer")
    T_Check(UP_Due("20261128120000", now) && UP_Due("20260101000000", now), "due: a day on, or long ago")
    T_Check(UP_Due("20261201120000", now), "due: a last answer in the future - the clock was put back")
    T_Check(UP_Due("20261399999999", now), "due: fourteen digits that are no date")

    ; This copy's version.
    try FileDelete(UP_VersionFile())
    T_Eq(UP_Installed(), "", "installed: no version.txt - a git checkout - has no version")
    before := T_TrayCount()
    T_Check(UP_Init() = false && T_TrayCount() = before, "init: and so no check, and nothing in the tray menu")
    for text in ["", "junk", "2026.11.19", "2026.11.19.4 beta"] {
        T_WriteText(UP_VersionFile(), text)
        T_Eq(UP_Installed(), "", "installed: version.txt that is not a version - '" text "'")
    }
    T_WriteText(UP_VersionFile(), Chr(0xFEFF) "2026.11.19.4`r`n")
    T_Eq(UP_Installed(), "2026.11.19.4", "installed: read, with a byte-order mark and a line end")
    T_WriteText(UP_VersionFile(), "2026.11.19.4`r`n")
    T_Eq(UP_Installed(), "2026.11.19.4", "installed: as the installer build writes it")

    ; An installed copy: the tick in the tray menu, and the off switch.
    T_Check(UP_Init() = true && T_TrayCount() = before + 2, "init: an installed copy gets the tick and a line under it", T_TrayCount() - before)
    T_Check(UP_Enabled(), "switch: on unless said otherwise")
    UP_Toggle()
    T_Check(!UP_Enabled() && IniRead(SettingsFile(), "Update", "Check", "") = "0", "switch: unticked, and settings.ini says 0")
    UP_Toggle()
    T_Check(UP_Enabled() && IniRead(SettingsFile(), "Update", "Check", "") = "1", "switch: ticked again")

    ; The offer.
    T_Check(UP_Shown = "" && UP_Offer("2026.12.1.1") && UP_Shown = "2026.12.1.1" && T_TrayCount() = before + 3, "offer: a newer version gets a tray entry")
    T_Check(!UP_Offer("2026.12.1.1") && T_TrayCount() = before + 3, "offer: the same one again adds nothing")
    T_Check(UP_Offer("2026.12.2.1") && UP_Shown = "2026.12.2.1" && T_TrayCount() = before + 3, "offer: a still newer one replaces it")
}

; ---------------------------------------------------------------------------
; Phase "send": the whole check, against a fake GitHub on 127.0.0.1 that
; answers with fake-body.txt and the status in fake-status.txt.
; ---------------------------------------------------------------------------
T_SendPhase() {
    global UP_Url, UP_Page, UP_Request, UP_Shown
    fake := "http://127.0.0.1:" Trim(FileRead(T_Root "\fake-port.txt")) "/repos/x/releases/latest"
    closed := "http://127.0.0.1:" Trim(FileRead(T_Root "\closed-port.txt")) "/"
    UP_Url := fake
    page := UP_Page
    ini := SettingsFile()
    T_WriteText(UP_VersionFile(), "2026.11.19.4`r`n")

    ; What an earlier start found is offered at once, before anything is asked.
    IniWrite("2026.11.25.1", ini, "Update", "Latest")
    T_Check(UP_Init() && UP_Shown = "2026.11.25.1" && UP_Request = "", "start: a version found on an earlier day is offered at once")
    SetTimer(UP_Start, 0)                    ; the start-up check itself: the tests ask when they mean to

    newer := '{"tag_name":"v2026.11.29.1","html_url":"https://example.invalid/not-this","body":"notes"}'
    T_Ask(newer)
    T_Check(UP_Shown = "2026.11.29.1" && UP_Request = "", "ask: a newer release - offered", UP_Shown)
    T_Check(RegExMatch(IniRead(ini, "Update", "LastCheck", ""), "^\d{14}$") && IniRead(ini, "Update", "Latest", "") = "2026.11.29.1",
        "ask: when it answered and what it said are kept")
    T_Eq(UP_Page, page, "ask: the page to open is still Sidekick's own, not the address in the answer")

    UP_Start()
    T_Check(UP_Request = "" && T_Asked() = 1, "ask: asked again the same day - nothing is sent", T_Asked())

    UP_Shown := ""
    T_Forget()
    T_Ask('{"tag_name":"v2026.11.19.4"}')
    T_Check(UP_Shown = "" && IniRead(ini, "Update", "LastCheck", "") != "", "ask: the release is this very version - nothing offered, the answer noted")
    T_Forget()
    T_Ask('{"tag_name":"v2026.10.18.1"}')
    T_Check(UP_Shown = "", "ask: the release is older - nothing offered")

    ; Failures: nothing offered, nothing noted, so the next start asks again.
    T_Forget()
    T_Ask(newer, 403)
    T_Check(UP_Shown = "" && UP_Request = "" && IniRead(ini, "Update", "LastCheck", "") = "", "fail: a rate limit (403) - ignored, whatever its body says")
    T_Ask(newer, 500)
    T_Check(UP_Shown = "" && IniRead(ini, "Update", "LastCheck", "") = "", "fail: a server error (500)")
    T_Ask("<html><body>Bad gateway</body></html>")
    T_Check(UP_Shown = "" && UP_Request = "" && IniRead(ini, "Update", "LastCheck", "") = "", "fail: 200 with a page that is not JSON")
    T_Ask("")
    T_Check(UP_Shown = "" && UP_Request = "" && IniRead(ini, "Update", "LastCheck", "") = "", "fail: 200 with nothing in it")
    T_Ask('{"tag_name":"nightly"}')
    T_Check(UP_Shown = "" && IniRead(ini, "Update", "LastCheck", "") = "", "fail: a release whose name is not a version")

    asked := T_Asked()
    UP_Url := closed
    t0 := A_TickCount
    UP_Start()
    T_Wait()
    T_Check(UP_Shown = "" && UP_Request = "" && IniRead(ini, "Update", "LastCheck", "") = "",
        "fail: nothing listening - no network - given up quietly", (A_TickCount - t0) " ms")
    T_Info("fail: no network took " (A_TickCount - t0) " ms to give up, without blocking")
    UP_Url := "this is not an address"
    UP_Start()
    T_Wait()
    T_Check(UP_Request = "", "fail: an address that is not one")
    UP_Url := fake

    ; Switched off: nothing is sent.
    IniWrite("0", ini, "Update", "Check")
    UP_Start()
    T_Check(UP_Request = "" && T_Asked() = asked, "off: with the check switched off nothing is sent")
    IniWrite("1", ini, "Update", "Check")

    ; And after all that it still works.
    T_Ask(newer)
    T_Check(UP_Shown = "2026.11.29.1", "ask: after every failure, a good answer is still acted on")
    T_Eq(T_Asked(), asked + 1, "the fake GitHub was asked once per check and no more")
}

T_Ask(body, status := 200) {
    T_WriteText(T_Root "\fake-body.txt", body)
    T_WriteText(T_Root "\fake-status.txt", status "")
    UP_Start()
    T_Wait()
}

T_Wait() {
    global UP_Request
    deadline := A_TickCount + 60000
    while (UP_Request != "" && A_TickCount < deadline)
        Sleep(50)
    if (UP_Request != "")
        T_Check(false, "a check finishes within a minute")
}

T_Forget() {
    try IniDelete(SettingsFile(), "Update", "LastCheck")
}

T_Asked() {
    log := T_Root "\fake-requests.txt"
    if !FileExist(log)
        return 0
    StrReplace(FileRead(log, "UTF-8"), "request #", , , &n)
    return n
}

T_TrayCount() {
    return DllCall("GetMenuItemCount", "Ptr", A_TrayMenu.Handle, "Int")
}

T_Repeat(s, n) {
    out := ""
    VarSetStrCapacity(&out, StrLen(s) * n)
    Loop n
        out .= s
    return out
}

T_WriteText(path, text) {
    try FileDelete(path)
    FileAppend(text, path, "UTF-8-RAW")
}

T_Esc(s) {
    return StrReplace(StrReplace(s, "`r", "\r"), "`n", "\n")
}

T_Line(s) {
    FileAppend(s "`n", T_Results, "UTF-8")
}

T_Check(cond, name, detail := "") {
    global T_Fails
    if !cond
        T_Fails++
    T_Line((cond ? "PASS  " : "FAIL  ") name (detail != "" && !cond ? "  -- " detail : ""))
}

T_Eq(actual, expected, name) {
    T_Check(actual == expected, name, "got: " T_Esc(actual "") " | expected: " T_Esc(expected ""))
}

T_Info(s) => T_Line("INFO  " s)
