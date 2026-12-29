#Requires AutoHotkey v2.0
; ===========================================================================
; lib/about.ahk — Help, and About with the version number.
;
; Both are on the menu, in a Help section at the end, and in the tray menu.
; Like the language packs, the Help section is added when a view builds the
; menu and is never written into data\menu.json: everyone's menu is their
; own file, which an update does not touch, so an entry shipped in the
; starter menu would reach new installs only.
;
; The version is the one the installer build stamped in version.txt (see
; lib\update.ahk). A copy run from a git checkout has none, so About works
; out the number an installer built from it now would get, the way
; tools\build-installer.sh does: the date of the last commit, then which
; commit of that day. It asks git only when About is opened, never at
; start-up, and says "development copy" either way.
; ===========================================================================

global AB_HELP_URL  := "https://docs.supervertaler.com/sidekick/"
global AB_NEWS_URL  := "https://supervertaler.com/changelog/sidekick/"
global AB_Gui       := ""

; Called once, at start-up, before UP_Init so that the update entries end up
; above these in the tray menu. The two actions the Help section calls are
; registered with the other built-in ones (RegisterBuiltInActions), before
; the menu is first built.
AB_Init() {
    A_TrayMenu.Insert("1&")                             ; a line under what follows
    A_TrayMenu.Insert("1&", "About Supervertaler Sidekick…", AB_Show)
    A_TrayMenu.Insert("1&", "Sidekick help", AB_OpenHelp)
}

; The menu with a Help section after everything else. Returns a new array;
; the original is never touched.
AB_WithHelp(menu) {
    out := []
    for e in menu
        out.Push(e)
    out.Push(Map("kind", "submenu", "label", "Help", "items", [
        Map("kind", "action", "label", "Sidekick help (opens in your browser)", "func", "OpenHelp"),
        Map("kind", "action", "label", "About Supervertaler Sidekick…", "func", "OpenAbout")
    ]))
    return out
}

AB_OpenHelp(*) {
    global AB_HELP_URL
    try Run(AB_HELP_URL)
}

AB_OpenNews(*) {
    global AB_NEWS_URL
    try Run(AB_NEWS_URL)
}

; "Version 2026.11.29.6", with what kind of copy this is when it is not an
; installed one.
AB_VersionLine() {
    installed := UP_Installed()
    if (installed != "")
        return "Version " installed
    fromGit := AB_GitVersion(A_ScriptDir)
    if (fromGit != "")
        return "Version " fromGit " – development copy, run from the source"
    return "Development copy, run from the source"
}

; The version an installer built from this folder's last commit would get,
; or "" when the folder is not a git checkout, git is not installed, or its
; answer is not what was expected.
AB_GitVersion(dir) {
    if !FileExist(dir "\.git")
        return ""
    tmp := A_Temp "\sidekick-version-" A_TickCount ".txt"
    text := ""
    try {
        ; The commit dates, newest first, one a line. Hidden: no console
        ; window flashes up.
        RunWait(A_ComSpec ' /c "git -C "' dir '" log --format=%cd --date=format:%Y.%m.%d > "' tmp '" 2>nul"', , "Hide")
        text := FileRead(tmp, "UTF-8")
    } catch
        text := ""
    try FileDelete(tmp)                                  ; whether or not git wrote to it
    return AB_VersionFromLog(text)
}

; Commit dates as "2026.11.03" lines, newest first, made into "2026.11.3.2":
; the newest date without its leading zeros, then how many commits it has.
AB_VersionFromLog(text) {
    day := "", version := "", count := 0
    Loop Parse text, "`n", "`r " {
        if (A_LoopField = "")
            continue
        if (day = "") {
            if !RegExMatch(A_LoopField, "D)^(\d{4})\.(\d{2})\.(\d{2})$", &m)
                return ""
            day := A_LoopField
            version := (m[1] + 0) "." (m[2] + 0) "." (m[3] + 0)
        }
        if (A_LoopField = day)
            count++
    }
    return (day = "") ? "" : version "." count
}

AB_Show(*) {
    global AB_Gui, UP_Shown
    if (AB_Gui != "") {
        try AB_Gui.Destroy()
        AB_Gui := ""
    }
    AB_Gui := Gui("-MinimizeBox -MaximizeBox", "About Supervertaler Sidekick")
    AB_Gui.OnEvent("Close", AB_Close)
    AB_Gui.OnEvent("Escape", AB_Close)
    AB_Gui.SetFont("s12 Bold", "Segoe UI")
    AB_Gui.Add("Text", "xm ym w460", "Supervertaler Sidekick")
    AB_Gui.SetFont("s9 Norm")
    AB_Gui.Add("Text", "xm y+2 w460", "The system-wide toolbox for translators.")
    AB_Gui.Add("Text", "xm y+12 w460", AB_VersionLine())
    if (UP_Shown != "")
        AB_Gui.Add("Text", "xm y+4 w460", "Version " UP_Shown " is available.")
    ; An Edit, so that the folder can be selected and copied.
    AB_Gui.Add("Text", "xm y+12 w460", "It runs from, and keeps your content in:")
    folder := AB_Gui.Add("Edit", "xm y+4 w460 r1 ReadOnly", A_ScriptDir)
    AB_Gui.Add("Text", "xm y+12 w460", "On AutoHotkey " A_AhkVersion ".  By Michael Beijer – supervertaler.com")

    AB_Gui.Add("Button", "xm y+16 w100", "Help").OnEvent("Click", AB_OpenHelp)
    AB_Gui.Add("Button", "x+8 w100", "What's new").OnEvent("Click", AB_OpenNews)
    if (UP_Shown != "")
        AB_Gui.Add("Button", "x+8 w150", "Get version " UP_Shown).OnEvent("Click", UP_OpenPage)
    close := AB_Gui.Add("Button", "x+8 w90 Default", "Close")
    close.OnEvent("Click", AB_Close)
    AB_Gui.Show()
    close.Focus()
    PR_OfferKeyNotice(AB_Gui)
    SendMessage(0xB1, 0, 0, folder)                      ; EM_SETSEL: a long path shows from its start
    SendMessage(0xB7, 0, 0, folder)                      ; EM_SCROLLCARET
}

AB_Close(*) {
    global AB_Gui
    try AB_Gui.Destroy()
    AB_Gui := ""
}
