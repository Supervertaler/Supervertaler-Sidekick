#Requires AutoHotkey v2.0
; ===========================================================================
; lib/update.ahk — says when a newer Sidekick has been released.
;
; An installed Sidekick knows its version from version.txt, which the
; installer build writes beside Sidekick.ahk (tools\build-installer.sh). A
; minute after start-up, and at most once a day, it asks GitHub which release
; is the latest. If that is newer, the tray menu gets a "Get Sidekick ..."
; entry that opens the download page, and a notification says so once.
;
; It never downloads or runs anything: Sidekick runs with administrator
; rights, and an installer fetched and started behind the user's back is not
; a risk worth taking to save them two clicks.
;
; A copy with no version.txt - a git checkout, run as it is - has no version
; to compare, so none of this happens there: no request, no tray entries.
;
; What is sent: one GET to GitHub's public API, with nothing about the user
; or the computer in it. What is kept, under [Update] in settings.ini:
;   Check      0 to switch the check off (the tray menu's tick)
;   LastCheck  when GitHub last answered, so it is asked once a day
;   Latest     the version it named, so the tray entry is there on every
;              start and not only on the one that asked
;
; Every failure is silent: no network, a rate limit, an answer that is not
; what was expected. The user has not asked for anything, so there is nothing
; to tell them; the next start tries again.
; ===========================================================================

global UP_Url     := "https://api.github.com/repos/Supervertaler/Supervertaler-Sidekick/releases/latest"
global UP_Page    := "https://github.com/Supervertaler/Supervertaler-Sidekick/releases/latest"
global UP_Request := ""       ; the request in flight, "" when there is none
global UP_Polls   := 0        ; how often it has been looked at
global UP_Shown   := ""       ; the newer version the tray menu offers, "" if none
global UP_TICK_LABEL  := "Check for a new version at start-up"

; Called once, at start-up. True if this copy checks for updates at all.
UP_Init() {
    global UP_TICK_LABEL
    installed := UP_Installed()
    if (installed = "")
        return false

    A_TrayMenu.Insert("1&")                             ; a line under what follows
    A_TrayMenu.Insert("1&", UP_TICK_LABEL, UP_Toggle)
    UP_ShowTick()

    ; What an earlier start found, so the entry does not come and go.
    known := AI_Ini(SettingsFile(), "Update", "Latest", "")
    if UP_IsNewer(known, installed)
        UP_Offer(known)

    ; Not at once: at sign-in the network is often not up yet.
    if UP_Enabled()
        SetTimer(UP_Start, -60000)
    return true
}

UP_VersionFile() {
    return A_ScriptDir "\version.txt"
}

; This copy's version, or "" when it has none or the file is not a version.
UP_Installed() {
    try text := FileRead(UP_VersionFile(), "UTF-8")
    catch
        return ""
    text := Trim(text, " `t`r`n" Chr(0xFEFF))
    return UP_Parse(text) ? LTrim(text, "vV") : ""
}

; "2026.11.19.4" (or with a v before it) as four numbers; "" for anything else.
UP_Parse(version) {
    if !(version is String) || !RegExMatch(version, "iD)^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})\.(\d{1,9})$", &m)
        return ""
    return [m[1] + 0, m[2] + 0, m[3] + 0, m[4] + 0]
}

; True only when both are versions and the first is the later one. Part by
; part as numbers: 2026.11.1.1 is later than 2026.2.1.1.
UP_IsNewer(candidate, installed) {
    a := UP_Parse(candidate), b := UP_Parse(installed)
    if (!a || !b)
        return false
    Loop 4 {
        if (a[A_Index] != b[A_Index])
            return a[A_Index] > b[A_Index]
    }
    return false
}

; The version GitHub's answer names, without its v, or "" when the answer is
; not what a release looks like. An answer of a megabyte is not one.
UP_LatestFromJson(raw) {
    if (StrLen(raw) = 0 || StrLen(raw) > 1000000)
        return ""
    try data := Jxon_Load(&raw)
    catch
        return ""
    tag := GetKey(data, "tag_name", "")
    return UP_Parse(tag) ? LTrim(tag, "vV") : ""
}

UP_Enabled() {
    return AI_Ini(SettingsFile(), "Update", "Check", "1") != "0"
}

; Whether a day has passed since GitHub last answered. A time that is
; missing, unreadable or in the future - the clock was put back - counts as
; long ago.
UP_Due(last, now) {
    if !RegExMatch(last, "D)^\d{14}$")
        return true
    try hours := DateDiff(now, last, "Hours")
    catch
        return true
    return hours >= 24 || hours < 0
}

; The tray menu's tick, switched. It shows what settings.ini says afterwards,
; so a file that could not be written does not show a change that was not
; made.
UP_Toggle(*) {
    try IniWrite(UP_Enabled() ? "0" : "1", SettingsFile(), "Update", "Check")
    UP_ShowTick()
}

UP_ShowTick() {
    global UP_TICK_LABEL
    try {
        if UP_Enabled()
            A_TrayMenu.Check(UP_TICK_LABEL)
        else
            A_TrayMenu.Uncheck(UP_TICK_LABEL)
    }
}

; Ask GitHub, if the check is on and it has not answered today. Returns at
; once: UP_Poll picks the answer up, so nothing waits on the network.
UP_Start() {
    global UP_Url, UP_Request, UP_Polls
    if (UP_Request != "" || !UP_Enabled())
        return
    if !UP_Due(AI_Ini(SettingsFile(), "Update", "LastCheck", ""), A_Now)
        return
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(15000, 15000, 15000, 30000)
        req.Open("GET", UP_Url, true)                    ; true = asynchronous
        req.SetRequestHeader("User-Agent", "Supervertaler-Sidekick")
        req.SetRequestHeader("Accept", "application/vnd.github+json")
        req.Send()
    } catch
        return
    UP_Request := req
    UP_Polls := 0
    SetTimer(UP_Poll, 250)
}

UP_Poll() {
    global UP_Request, UP_Polls
    if (UP_Request = "") {
        SetTimer(UP_Poll, 0)
        return
    }
    done := false
    try done := UP_Request.WaitForResponse(0)
    catch {
        UP_Stop()                                        ; no network, no such host, timed out
        return
    }
    if !done {
        if (++UP_Polls > 480)                            ; two minutes: give up
            UP_Stop()
        return
    }

    ; The timer is off and the request let go before anything below can
    ; fail, so no way out of here leaves either behind.
    req := UP_Request
    UP_Request := ""
    SetTimer(UP_Poll, 0)
    try {
        if (req.Status != 200)
            return
        raw := AI_ResponseText(req)
    } catch
        return
    latest := UP_LatestFromJson(raw)
    if (latest = "")
        return

    try {
        IniWrite(A_Now, SettingsFile(), "Update", "LastCheck")
        IniWrite(latest, SettingsFile(), "Update", "Latest")
    }
    if UP_IsNewer(latest, UP_Installed()) && UP_Offer(latest)
        try TrayTip("Version " latest " is available. Right-click this icon "
                  . "and choose Get Sidekick " latest ".", "Supervertaler Sidekick")
}

UP_Stop() {
    global UP_Request
    SetTimer(UP_Poll, 0)
    if (UP_Request != "") {
        try UP_Request.Abort()
    }
    UP_Request := ""
}

; Put "Get Sidekick <version>…" at the top of the tray menu. True if it was
; added or changed; false if the menu already offers that version.
UP_Offer(version) {
    global UP_Shown
    if (UP_Shown = version)
        return false
    if (UP_Shown != "") {
        try A_TrayMenu.Delete(UP_Label(UP_Shown))
    }
    A_TrayMenu.Insert("1&", UP_Label(version), UP_OpenPage)
    UP_Shown := version
    return true
}

UP_Label(version) {
    return "Get Sidekick " version "…"
}

; Always the one address above, never one taken from an answer.
UP_OpenPage(*) {
    global UP_Page
    try Run(UP_Page)
}
