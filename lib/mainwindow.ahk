#Requires AutoHotkey v2.0
; ===========================================================================
; lib/mainwindow.ahk — the backtick window: clipboard and menu side by side.
;
; One screen. The clipboard is on the left and has focus when the window
; opens, because that is what gets used most. The menu is on the right as a
; tree you can open and close, because browsing a category you cannot yet
; name is what a tree is good at and a filtered list is bad at.
;
; Right arrow crosses from the clipboard into the menu; left arrow collapses
; a folder, then walks up, then crosses back. Typing filters both sides at
; once — the palette's idea, kept, but now it narrows two panes instead of
; replacing them.
; ===========================================================================

global MW_Gui       := ""
global MW_Search    := ""
global MW_Clips     := ""
global MW_Tree      := ""
global MW_Status    := ""

global MW_Nodes     := Map()   ; tree item id -> menu entry Map
global MW_Sections  := []      ; top-level heading node ids, in order
global MW_Rebuilding := false  ; true while the tree is being torn down
global MW_Shown     := []      ; clips currently listed, in row order
global MW_Selection := ""      ; text selected when the window opened
global MW_Source    := 0       ; window to paste back into

; The left pane is tabbed: clipboard history and QuickTrans. The menu tree on
; the right stays put, so a translation can be inserted and a menu action run
; without leaving the window.
global MW_Tabs      := ""
global MW_QTSource  := ""      ; editable source text
global MW_QTSrc     := ""      ; source language
global MW_QTTgt     := ""      ; target language
global MW_QTRows    := []      ; jobs in row order
global MW_QTRowCtl  := []      ; the reusable result-row controls
global MW_QTSel     := 1       ; which result row is selected
global MW_QTLabel   := ""
global MW_QTFromLbl := ""
global MW_QTArrow   := ""
global MW_QTSwapBtn := ""
global MW_QTGoBtn   := ""
global MW_QTZoomLbl := ""      ; "Text size" − + above the source box
global MW_QTZoomOut := ""
global MW_QTZoomIn  := ""

; The third tab is one box and nothing else — see lib\scratchpad.ahk for
; what happens to what you type in it.
global MW_Scratch   := ""

; ---------------------------------------------------------------------------
; Text size.
;
; NOT a zoom of the window. The clipboard list, the menu tree, the labels and
; the buttons stay exactly where and what they are; what grows is the text you
; sit and read and write — the note, the source box, the translations. Those
; are what your eyes are on, and a monitor two feet away wants a different
; size from a laptop panel on your knees.
;
; Kept in settings.ini, so the size you like is the size it opens at.
; ---------------------------------------------------------------------------
global MW_OpenTabDDL := ""
global MW_OpenTabLbl := ""

; ---------------------------------------------------------------------------
; Which tab the window opens on.
;
; The QuickTrans and Scratchpad keys say which tab they want and always get
; it. This is for the plain one — the backtick — which until now always landed
; on the clipboard because that is what it was built around. Which tab that
; should be depends on what you are doing this week, so it is a choice, and it
; sits on the tab strip next to the tabs it is about rather than three dialogs
; away in a settings window.
;
; "Last used" is stored as the word rather than a number, so a tab added later
; cannot silently turn into a different meaning.
; ---------------------------------------------------------------------------
MW_OPENTAB_NAMES := ["Clipboard", "QuickTrans", "Scratchpad", "Last used"]
MW_TAB_COUNT := 3

MW_OpenTabPref() {
    global MW_TAB_COUNT
    v := Trim(AI_Ini(SettingsFile(), "Window", "OpenTab", "1"))
    if (v = "last")
        return "last"
    n := QT_Int(v, 1)
    return (n >= 1 && n <= MW_TAB_COUNT) ? n : 1
}

MW_DefaultTab() {
    global MW_TAB_COUNT
    pref := MW_OpenTabPref()
    if (pref != "last")
        return pref
    n := QT_Int(AI_Ini(SettingsFile(), "Window", "LastTab", "1"), 1)
    return (n >= 1 && n <= MW_TAB_COUNT) ? n : 1
}

global MW_TextFont := 0        ; points; 0 until settings.ini has been read

MW_TEXT_MIN := 7
MW_TEXT_MAX := 28
MW_TEXT_DEF := 9

MW_TextSize() {
    global MW_TextFont, MW_TEXT_DEF
    if (MW_TextFont = 0)
        MW_TextFont := MW_ClampText(QT_Int(AI_Ini(SettingsFile(), "Window",
                                                  "TextSize", ""), MW_TEXT_DEF))
    return MW_TextFont
}

MW_ClampText(n) {
    global MW_TEXT_MIN, MW_TEXT_MAX
    if (n < MW_TEXT_MIN)
        return MW_TEXT_MIN
    if (n > MW_TEXT_MAX)
        return MW_TEXT_MAX
    return n
}

; Roughly how tall one line of that text is: 15px at 9pt. Only for the least
; a translation box may be; what a text actually needs is measured, by
; TH_EditHeight in lib	heme.ahk.
MW_TextLineH() {
    return Round(15 * MW_TextSize() / 9)
}

; The controls that carry it. Everything else in the window keeps the 9pt the
; Gui was built with.
MW_ApplyTextFont() {
    global MW_Scratch, MW_QTSource, MW_QTRowCtl
    f := "s" MW_TextSize()
    try MW_Scratch.SetFont(f, "Segoe UI")
    try MW_QTSource.SetFont(f, "Segoe UI")
    for r in MW_QTRowCtl
        try r["box"].SetFont(f, "Segoe UI")
}

; A ceiling only, so a bad engine table cannot spawn controls forever.
MW_QT_MAXROWS := 20


; ---------------------------------------------------------------------------
; tab: 1 = clipboard, 2 = QuickTrans, 3 = Scratchpad, or 0 — the default —
; meaning "whichever tab is configured", which is what the plain shortcut
; passes. The QuickTrans and Scratchpad hotkeys name their tab and so are
; never overridden by the preference.
MW_Show(tab := 0) {
    global MW_Gui, MW_Source, MW_Selection, MW_Search, MW_Tabs

    if (tab = 0)
        tab := MW_DefaultTab()

    try MW_Source := WinGetID("A")
    catch
        MW_Source := 0

    ; The selection is NOT captured here. Doing so cost ~400ms on every open:
    ; clearing the clipboard and sending Ctrl+C means ClipWait sits out its
    ; full timeout whenever nothing is selected, which is the common case —
    ; you usually open this to paste a clip, not to act on a selection.
    ;
    ; Entries that need the selection copy it themselves once focus is back
    ; on the source window, which is what the classic popup always did.
    MW_Selection := ""

    if (MW_Gui = "")
        MW_Build()

    try MW_Search.Value := ""
    MW_RefreshClips()
    MW_RefreshTree()
    MW_ShowOpenTabPref()
    MW_ShowRestored()

    if (tab = 3) {
        MW_Tabs.Value := 3
        MW_SyncScratch()
        MW_FocusScratch()
    } else if (tab = 2) {
        MW_Tabs.Value := 2
        MW_FocusResults()
        MW_MarkFocus("clips")
    } else {
        ; Land on the clipboard, not the search box: the common case is
        ; "paste the thing I copied a minute ago", one keystroke from here.
        MW_Tabs.Value := 1
        MW_FocusClips()
    }
}

; Ctrl+Alt+T: open on the QuickTrans tab with the selection already in the
; source box, translating. This replaces the standalone QuickTrans window —
; keeping the menu tree beside the results was the point of the exercise.
MW_ShowQuickTrans(*) {
    global MW_QTSource, MW_QTRows, MW_QTSel, MW_RenderSig

    win := ""
    try win := WinGetProcessName("A")
    SK_Log("QuickTrans: triggered over " win)

    sel := SK_CopySelection(2)
    SK_Log("QuickTrans: copied " StrLen(sel) " chars")

    MW_Show(2)
    SK_Log("QuickTrans: window shown")

    if (sel != "") {
        MW_QTSource.Value := sel
        ; An exception here would abort the thread and leave the window
        ; sitting there with the text in it and nothing happening — which is
        ; exactly what it has been doing.
        try
            MW_QTTranslate()
        catch Error as err {
            SK_Log("QuickTrans: FAILED " err.Message " @ " err.File ":"
                 . err.Line)
            MW_SetStatus("Could not translate: " err.Message)
        }
        return
    }

    ; Nothing was captured. Leaving the last run on screen is worse than
    ; showing nothing: the window looks like it answered, and the answer
    ; belongs to whatever was selected the time before. Clear it, and say so.
    MW_QTSource.Value := ""
    QT_Abort()
    MW_QTRows := []
    MW_QTSel := 1
    MW_RenderSig := ""
    MW_QTLayout()
    MW_SetStatus("Could not copy the selection. Select some text and try "
               . "again, or type it above and press Ctrl+Enter.")
}

; The Scratchpad hotkey. Deliberately does nothing but open the window on
; the tab with the caret at the end of the note: the whole value of it is the
; gap between pressing the key and typing the first word, so it copies no
; selection, asks no question and waits for nothing.
MW_ShowScratchpad(*) {
    MW_Show(3)
}

MW_Build() {
    global MW_Gui, MW_Search, MW_Clips, MW_Tree, MW_Status
    global MW_Tabs, MW_QTSource, MW_QTSrc, MW_QTTgt
    global MW_QTRowCtl, MW_QTLabel, MW_QTFromLbl, MW_QTArrow
    global MW_QTSwapBtn, MW_QTGoBtn, MW_Scratch
    global MW_QTZoomLbl, MW_QTZoomOut, MW_QTZoomIn
    global MW_OpenTabDDL, MW_OpenTabLbl, MW_OPENTAB_NAMES
    global QT_OnUpdate
    global TH_PAPER, TH_WASH, TH_INK, TH_INK_FAINT, TH_BRAND

    ; The look is supervertaler.com's: see lib\theme.ahk.
    MW_Gui := Gui("+Resize +MinSize720x420", "Supervertaler Sidekick")
    MW_Gui.BackColor := TH_WASH
    MW_Gui.SetFont("s9 c" TH_INK, "Segoe UI")
    TH_Caption(MW_Gui.Hwnd)
    MW_Gui.OnEvent("Close", MW_Hide)
    MW_Gui.OnEvent("Escape", MW_Hide)
    MW_Gui.OnEvent("Size", MW_OnSize)

    MW_Gui.Add("Text", "xm ym+3 w46 c" TH_INK_FAINT, "Search:")
    MW_Search := MW_Gui.Add("Edit", "x+4 yp-3 w800")
    MW_Search.OnEvent("Change", (*) => MW_OnSearch())

    ; No column headings: the tab strip already names the left pane, and a
    ; lone "MENU" label over the tree earned nothing but a row of space.

    ; ---- left pane: two tabs ------------------------------------------
    MW_Tabs := MW_Gui.Add("Tab3", "xm y+10 w540 h430", [])
    TH_TabStrip(MW_Tabs, ["Clipboard", "QuickTrans", "Scratchpad"])
    MW_Tabs.OnEvent("Change", (*) => MW_OnTabChange())

    MW_Tabs.UseTab(1)
    MW_Clips := MW_Gui.Add("ListView", "xp+8 yp+28 w524 h396 -Multi",
                           ["", "When", "Text"])
    MW_Clips.OnEvent("DoubleClick", (*) => MW_RunClip())
    MW_Clips.OnEvent("ItemFocus", (*) => MW_MarkFocus("clips"))
    try MW_Clips.OnNotify(-12, MW_CustomDraw)   ; grey out pasted entries
    TH_ExplorerLook(MW_Clips)

    MW_Tabs.UseTab(2)

    ; Explicit coordinates rather than a chain of xp/yp. Relative positioning
    ; inside a tab control drifts, which is what left a stray box floating
    ; beside the language row.
    tx := 20            ; left edge inside the tab
    ty := 88            ; below the tab strip
    tw := 512

    ; Small purple capitals, as the site labels its sections.
    MW_Gui.SetFont("s8 Bold c" TH_BRAND)
    MW_QTLabel   := MW_Gui.Add("Text", "x" tx " y" ty " w60", "SOURCE")
    MW_Gui.SetFont("s9 Norm c" TH_INK)
    ; The source box is text, so it is one of the controls that follows the
    ; text size rather than the window's.
    MW_Gui.SetFont("s" MW_TextSize())
    MW_QTSource  := MW_Gui.Add("Edit", "x" tx " y" (ty + 18) " w" tw " r3 Multi")
    MW_Gui.SetFont("s9")
    MW_QTSource.OnEvent("Change", (*) => MW_QTLayout())

    ; Text size, for the mouse: the same steps as Ctrl+= and Ctrl+-. On the
    ; Source: line, which is empty past its label at any window width — the
    ; language row below runs out of room first. MW_QTPlaceZoom keeps them
    ; against the source box's right edge.
    MW_Gui.SetFont("s8")
    MW_QTZoomLbl := MW_Gui.Add("Text", "x0 y0 w56 Right cGray", "Text size")
    MW_Gui.SetFont("s10")
    MW_QTZoomOut := MW_Gui.Add("Button", "x0 y0 w24 h20 -Tabstop", "−")
    MW_QTZoomIn  := MW_Gui.Add("Button", "x0 y0 w24 h20 -Tabstop", "+")
    MW_Gui.SetFont("s9")
    MW_QTZoomOut.OnEvent("Click", (*) => MW_QTZoomClick(-1))
    MW_QTZoomIn.OnEvent("Click", (*) => MW_QTZoomClick(1))
    MW_QTPlaceZoom()

    ly := ty + 76       ; the language row
    MW_Gui.SetFont("s8 Bold c" TH_BRAND)
    MW_QTFromLbl := MW_Gui.Add("Text", "x" tx " y" (ly + 5) " w36", "FROM")
    MW_Gui.SetFont("s9 Norm c" TH_INK)
    MW_QTSrc     := MW_Gui.Add("DropDownList", "x" (tx + 40) " y" ly " w118",
                               QT_LangNames())
    MW_QTArrow   := MW_Gui.Add("Text", "x" (tx + 164) " y" (ly + 4) " w14", "→")
    MW_QTTgt     := MW_Gui.Add("DropDownList", "x" (tx + 182) " y" ly " w118",
                               QT_LangNames())
    MW_QTSwapBtn := MW_Gui.Add("Button", "x" (tx + 306) " y" (ly - 1) " w30 h24",
                               "⇄")
    MW_QTSwapBtn.OnEvent("Click", (*) => MW_QTSwap())
    ; The one purple button. It cannot take the keyboard focus (see
    ; TH_PrimaryButton); Ctrl+Enter is its key.
    MW_QTGoBtn   := TH_PrimaryButton(MW_Gui, "x" (tx + 342) " y" (ly - 1) " w96 h24",
                                     "Translate", (*) => MW_QTTranslate())

    ; Results are a stack of full-text fields, not list rows: a translation
    ; cut off at a column edge is no use for judging it against the others.
    ; Rows are created on demand, so adding engines later needs no constant
    ; kept in step with the engine table.
    MW_QTRowCtl := []

    MW_SelectLang(MW_QTSrc, QT_Setting("SourceLang", "Dutch"))
    MW_SelectLang(MW_QTTgt, QT_Setting("TargetLang", "English"))
    ; These dropdowns are the language pair for the whole program - the
    ; searches read it too - so a change here is written through.
    MW_QTSrc.OnEvent("Change", (*) => LP_Set(MW_QTSrc.Text, MW_QTTgt.Text))
    MW_QTTgt.OnEvent("Change", (*) => LP_Set(MW_QTSrc.Text, MW_QTTgt.Text))

    ; ---- tab 3: the scratchpad ----------------------------------------
    ; Explicit coordinates for the same reason as the tab above: xp/yp drift
    ; inside a tab control. MW_OnSize moves it from here on.
    MW_Tabs.UseTab(3)
    MW_Gui.SetFont("s" MW_TextSize())
    MW_Scratch := MW_Gui.Add("Edit", "x" tx " y" ty " w524 h396 "
                           . "Multi WantReturn VScroll")
    MW_Gui.SetFont("s9")

    ; The value goes in BEFORE the handler: setting it fires Change, and a
    ; load is not an edit — it would mark the note dirty and schedule a save
    ; that rewrites the file with what was just read out of it.
    MW_Scratch.Value := SP_Load()
    MW_Scratch.OnEvent("Change", (*) => SP_Touch(MW_Scratch.Value))
    MW_Scratch.OnEvent("Focus", (*) => MW_SetStatus(SP_StatusText()))

    ; ---- the strip's spare space: which tab this window opens on -------
    ; Outside UseTab, so it shows on every tab rather than belonging to one,
    ; and created after the tab control so it draws over the strip instead of
    ; under it. MW_PlaceOpenTab puts it where there is room.
    MW_Tabs.UseTab()
    MW_Gui.SetFont("s8")
    MW_OpenTabLbl := MW_Gui.Add("Text", "x0 y0 w" 54 " cGray", "Opens on:")
    MW_OpenTabDDL := MW_Gui.Add("DropDownList", "x0 y0 w96", MW_OPENTAB_NAMES)
    MW_Gui.SetFont("s9")
    MW_OpenTabDDL.OnEvent("Change", (*) => MW_SaveOpenTab())
    MW_ShowOpenTabPref()

    ; ---- right pane: the menu, outside the tabs ------------------------
    MW_Tabs.UseTab()
    MW_Tree := MW_Gui.Add("TreeView", "x+10 ym+38 w440 h430 -0x2")   ; no dotted lines
    TH_ExplorerLook(MW_Tree)
    MW_Tree.OnEvent("DoubleClick", (*) => MW_RunTree())
    MW_Tree.OnEvent("ItemSelect", (*) => MW_MarkFocus("menu"))

    ; MW_OnSize keeps it on the window's bottom edge.
    MW_Status := MW_Gui.Add("Text", "xm y+440 w1000 c" TH_INK_FAINT, "")

    ; Results land here as each engine replies.
    QT_OnUpdate := MW_RenderTranslations

    MW_Keys()
}

; Create result rows up to the number asked for. New controls must be added
; while tab 2 is the active target, or they would land on the clipboard tab.
MW_QTEnsureSlots(n) {
    global MW_QTRowCtl, MW_Tabs, MW_Gui, MW_QT_MAXROWS
    global TH_PAPER, TH_INK, TH_BRAND

    if (n > MW_QT_MAXROWS)
        n := MW_QT_MAXROWS
    if (MW_QTRowCtl.Length >= n)
        return

    MW_Tabs.UseTab(2)
    while (MW_QTRowCtl.Length < n) {
        i := MW_QTRowCtl.Length + 1
        MW_Gui.SetFont("s9 Bold c" TH_BRAND)
        num := MW_Gui.Add("Text", "x20 y0 w18 Right", i "")
        MW_Gui.SetFont("s9 Norm c" TH_INK)
        eng := MW_Gui.Add("Text", "x42 y0 w104", "")
        ; Which model answered, under the engine name. For OpenRouter the
        ; engine name says nothing at all — it is a gateway, and the model
        ; is the whole of what you chose — and for the rest it still beats
        ; guessing whether that was Haiku or Opus.
        MW_Gui.SetFont("s8")
        mdl := MW_Gui.Add("Text", "x42 y0 w104 cGray", "")
        ; The translation is text; the label beside it is furniture.
        MW_Gui.SetFont("s" MW_TextSize() " Norm")
        ; White, not the grey Windows gives a read-only box: these are for
        ; reading. MW_QTMarkRow tints the selected one.
        box := MW_Gui.Add("Edit", "x156 y0 w300 r2 Multi ReadOnly -VScroll "
                        . "Background" TH_PAPER, "")
        MW_Gui.SetFont("s9 Norm")
        box.OnEvent("Focus", MW_MakeRowFocus(i))
        num.Visible := false
        eng.Visible := false
        mdl.Visible := false
        box.Visible := false
        MW_QTRowCtl.Push(Map("num", num, "eng", eng, "mdl", mdl, "box", box,
                             "bg", TH_PAPER))
    }
    MW_Tabs.UseTab()
}

; Clicking or tabbing into a row makes it the selected one. Focus is the
; single source of truth: the marker follows it rather than tracking a
; separate index that can drift out of step.
MW_MakeRowFocus(i) {
    return (*) => MW_RowFocused(i)
}

MW_RowFocused(i) {
    global MW_QTSel, MW_QTRows
    if (i < 1 || i > MW_QTRows.Length)
        return
    if (MW_QTSel = i)
        return
    MW_QTSel := i
    MW_QTMarkRows()
}

; Just the markers — cheap enough to run on every focus change, unlike a
; full relayout which would move controls under the mouse.
MW_QTMarkRows() {
    global MW_QTRowCtl, MW_QTRows, MW_QTSel
    Loop MW_QTRowCtl.Length {
        if (A_Index > MW_QTRows.Length)
            break
        MW_QTMarkRow(A_Index)
    }
}

; The selected translation: an arrow by its number and a purple wash behind
; its text. "bg" is what the box was last given, so that a pass which changes
; nothing repaints nothing.
MW_QTMarkRow(i) {
    global MW_QTRowCtl, MW_QTSel, TH_PAPER, TH_TINT
    r := MW_QTRowCtl[i]
    r["num"].Value := (i = MW_QTSel ? "▸" : "") i
    want := (i = MW_QTSel) ? TH_TINT : TH_PAPER
    if (r["bg"] != want) {
        r["bg"] := want
        try {
            r["box"].Opt("Background" want)
            r["box"].Redraw()
        }
    }
}

MW_SelectLang(ctrl, name) {
    for i, n in QT_LangNames() {
        if (n = name) {
            ctrl.Choose(i)
            return
        }
    }
    ctrl.Choose(1)
}

; The dropdown shows what settings.ini says. Choose() does not raise Change,
; so this cannot loop back into a save.
MW_ShowOpenTabPref() {
    global MW_OpenTabDDL, MW_TAB_COUNT
    if (MW_OpenTabDDL = "")
        return
    pref := MW_OpenTabPref()
    try MW_OpenTabDDL.Choose(pref = "last" ? MW_TAB_COUNT + 1 : pref)
}

MW_SaveOpenTab() {
    global MW_OpenTabDDL, MW_TAB_COUNT, MW_OPENTAB_NAMES
    n := MW_OpenTabDDL.Value
    if (n < 1 || n > MW_TAB_COUNT + 1)
        return
    try IniWrite(n > MW_TAB_COUNT ? "last" : n, SettingsFile(), "Window",
                 "OpenTab")
    MW_SetStatus(n > MW_TAB_COUNT
        ? "Sidekick will open on whichever tab you were last on."
        : "Sidekick will open on the " MW_OPENTAB_NAMES[n] " tab.")
}

; Right-aligned on the tab strip, in the space the tab labels leave. If the
; window is narrow enough that it would sit on top of them, it is hidden
; rather than overlapped — the tabs matter more than the setting does.
MW_PlaceOpenTab() {
    global MW_Tabs, MW_OpenTabDDL, MW_OpenTabLbl

    if (MW_OpenTabDDL = "")
        return
    try {
        MW_Tabs.GetPos(&tabX, &tabY, &tabW, &tabH)
        ddW  := 96
        lblW := 54
        x := tabX + tabW - ddW - 8

        ; Where the last tab's label ends, asked of the control rather than
        ; guessed: the labels are as wide as their text and the font.
        used := MW_TabsRight()
        if (x - lblW - 8 < tabX + used + 12) {
            MW_OpenTabDDL.Visible := false
            MW_OpenTabLbl.Visible := false
            return
        }

        MW_OpenTabLbl.Move(x - lblW - 6, tabY + 6, lblW)
        MW_OpenTabDDL.Move(x, tabY + 2, ddW)
        MW_OpenTabLbl.Visible := true
        MW_OpenTabDDL.Visible := true
    }
}

; The right edge of the last tab, in the tab control's own coordinates and in
; the units GetPos and Move use: Windows answers in screen pixels.
MW_TabsRight() {
    global MW_Tabs, MW_TAB_COUNT
    rc := Buffer(16, 0)
    ; TCM_GETITEMRECT, and the item index is 0-based.
    if !SendMessage(0x130A, MW_TAB_COUNT - 1, rc.Ptr, MW_Tabs)
        return 99999            ; unknown, so assume there is no room
    return Ceil(NumGet(rc, 8, "Int") * 96 / A_ScreenDPI)
}

MW_ActiveTab() {
    global MW_Tabs
    try return MW_Tabs.Value
    catch
        return 1
}

MW_OnTabChange() {
    global MW_Clips
    if (MW_ActiveTab() = 3) {
        MW_SyncScratch()
        MW_FocusScratch()
        return                  ; its own status line, not the clipboard's
    }
    if (MW_ActiveTab() = 2) {
        MW_QTLayout()
        MW_FocusResults()
    } else {
        try MW_Clips.Focus()
    }
    MW_MarkFocus("clips")
}

; ---------------------------------------------------------------------------
; Clipboard pane
; ---------------------------------------------------------------------------
; Rebuilding 200 rows costs ~37ms, and between two opens the history usually
; has not changed at all. Skip the work when neither the data nor the filter
; has moved.
MW_RefreshClips(force := false) {
    global MW_Clips, MW_Shown, CB_Items, MW_Search, CB_Rev
    static lastRev := -1
    static lastNeedle := "`n(never)"

    needle := ""
    try needle := Trim(MW_Search.Value)

    if (!force && CB_Rev = lastRev && needle == lastNeedle)
        return
    lastRev := CB_Rev
    lastNeedle := needle

    MW_Clips.Opt("-Redraw")
    MW_Clips.Delete()
    MW_Shown := []

    for item in CB_Items {
        text := GetKey(item, "text", "")
        if (text = "")
            continue
        if (needle != "" && !InStr(text, needle, false))
            continue
        MW_Clips.Add(, GetKey(item, "pasted", false) ? "✓" : "",
                       CB_FormatTime(GetKey(item, "time", "")),
                       CB_Preview(text))
        MW_Shown.Push(item)
    }

    MW_Clips.ModifyCol(1, 24)
    MW_Clips.ModifyCol(2, 64)
    MW_FitTextCol()
    MW_Clips.Opt("+Redraw")

    if (MW_Shown.Length > 0)
        MW_Clips.Modify(1, "Select Focus")
}

; The Text column takes whatever width the list has left: its client width,
; which already leaves out the vertical scroll bar when there is one, less the
; two columns before it. In pixels throughout, through the ListView messages,
; so no DPI scaling comes between the measurement and the setting. Until
; 5 Dec 2026 the width was worked out from the control size: inner - 100 on a
; resize, which overran the list by a few pixels whenever the vertical scroll
; bar was showing and so gave it a horizontal one too; and 330 whenever the
; history changed, which left the column narrower than the list after every
; new clip until the next resize. ("AutoHdr" is no use here: it sizes the
; column to the longest clip, not to the space left.)
;
; user32's SendMessage, not AutoHotkey's: this runs in the middle of a layout,
; and AutoHotkey's SendMessage pumps the message queue (see the WM_SETREDRAW
; note in MW_RenderTranslations). To a window of this same thread, user32's
; calls the ListView straight away and pumps nothing.
MW_FitTextCol() {
    global MW_Clips
    lv := MW_Clips.Hwnd
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", lv, "Ptr", rc)
    w := NumGet(rc, 8, "Int")
    w -= DllCall("SendMessage", "Ptr", lv, "UInt", 0x101D, "Ptr", 0, "Ptr", 0, "Ptr")
    w -= DllCall("SendMessage", "Ptr", lv, "UInt", 0x101D, "Ptr", 1, "Ptr", 0, "Ptr")
    if (w > 40)                                 ; 0x101D/E: LVM_GET/SETCOLUMNWIDTH
        DllCall("SendMessage", "Ptr", lv, "UInt", 0x101E, "Ptr", 2, "Ptr", w, "Ptr")
}

; This pane shows a different subset of the same history than the standalone
; clipboard window does, so it draws from its own row list.
MW_CustomDraw(ctrl, lParam) {
    global MW_Shown
    return SK_DrawPastedRows(lParam, MW_Shown)
}

; ---------------------------------------------------------------------------
; QuickTrans tab
; ---------------------------------------------------------------------------
MW_QTTranslate() {
    global MW_QTSource, MW_QTSrc, MW_QTTgt, MW_RenderSig

    text := Trim(MW_QTSource.Value)
    if (text = "") {
        MW_SetStatus("Nothing to translate — select some text, or type it "
                   . "above and press Ctrl+Enter.")
        return
    }

    ; With several LLMs enabled, translating every selection through all of
    ; them costs real money. When auto-fetch is off the free machine
    ; translation runs on its own and the LLMs wait for Ctrl+Shift+Enter.
    groups := (QT_Setting("AutoFetchAI", "1") = "0") ? ["mt"] : ""

    MW_RenderSig := ""                 ; a new run draws from scratch
    n := QT_Start(text, QT_Code(MW_QTSrc.Text), QT_Code(MW_QTTgt.Text), groups)
    SK_Log("QuickTrans: " n " engines started")
    if (n = 0) {
        MW_SetStatus("No engines configured. MyMemory needs no key; add "
                   . "others under Settings → AI providers.")
        return
    }
    MW_RenderTranslations(false)
}

; Bring in the engines that were held back.
MW_QTFetchAI() {
    global MW_QTSource, MW_QTSrc, MW_QTTgt

    text := Trim(MW_QTSource.Value)
    if (text = "")
        return

    n := QT_StartMore(text, QT_Code(MW_QTSrc.Text), QT_Code(MW_QTTgt.Text),
                      ["ai"])
    if (n = 0) {
        MW_SetStatus("No AI engines left to ask.")
        return
    }
    MW_RenderTranslations(false)
}

MW_QTSwap() {
    global MW_QTSrc, MW_QTTgt
    a := MW_QTSrc.Text, b := MW_QTTgt.Text
    MW_SelectLang(MW_QTSrc, b)
    MW_SelectLang(MW_QTTgt, a)
    LP_Set(b, a)
    MW_QTTranslate()
}

; The pair changed somewhere else (the dialog, a swap): show it here, if the
; window has been built. Choose() does not fire Change, so no loop.
MW_ShowLangPair(src, tgt) {
    global MW_QTSrc, MW_QTTgt
    if (MW_QTSrc = "" || MW_QTTgt = "")
        return
    try {
        MW_SelectLang(MW_QTSrc, src)
        MW_SelectLang(MW_QTTgt, tgt)
    }
}

global MW_Rendering        := false
global MW_RenderAgain      := false
global MW_RenderAgainDone  := false
global MW_RenderSig        := ""

; QT_Poll fires every 120ms and lands here, and the layout yields — SendMessage
; does, and so does creating controls. So the next tick interrupts the pass
; before it has finished, and the two fight: MW_Tabs.UseTab is global state, so
; a nested pass resets the tab while the outer one is still adding rows, and
; the rows are built against the wrong tab. They exist, they are just not on
; the tab you are looking at — eight engines answer and nothing appears.
;
; So one pass at a time. A tick that arrives mid-pass is not dropped, it is
; remembered and run at the end, because the last one carries finished=true
; and losing it would leave the window saying "Translating…" forever.
MW_RenderTranslations(finished := false) {
    global MW_Rendering, MW_RenderAgain, MW_RenderAgainDone, MW_RenderSig

    if MW_Rendering {
        MW_RenderAgain := true
        if finished
            MW_RenderAgainDone := true
        return
    }

    ; Skip a pass that would draw exactly what is already on screen. QT_Poll
    ; calls this every 120ms whether or not an engine has answered, and a full
    ; relayout five times a second for the minute the slowest engine takes is
    ; both wasted and visibly restless.
    sig := ""
    for job in QT_Ordered()
        sig .= job["state"] ":" StrLen(job["text"]) ";"
    if (!finished && sig = MW_RenderSig)
        return
    MW_RenderSig := sig

    MW_Rendering := true
    try
        MW_RenderOnce(finished)
    finally
        MW_Rendering := false

    ; A tick that arrived mid-pass is remembered — but it is NOT run here.
    ; Running it here would keep this thread busy until the engines were done,
    ; and this thread is usually the hotkey that opened the window: it would
    ; answer no key and no click for the whole minute. Hand it to a one-shot
    ; timer, which runs on a thread of its own once this one has let go.
    if MW_RenderAgain {
        MW_RenderAgain := false
        pending := MW_RenderAgainDone
        MW_RenderAgainDone := false
        SetTimer(MW_RenderLater.Bind(pending), -60)
    }
}

MW_RenderLater(finished) {
    MW_RenderTranslations(finished)
}

MW_RenderOnce(finished := false) {
    global MW_QTRowCtl, MW_QTRows, MW_QTSel, MW_Gui

    jobs := QT_Ordered()
    MW_QTRows := jobs

    if (MW_QTSel < 1)
        MW_QTSel := 1
    if (MW_QTSel > jobs.Length)
        MW_QTSel := jobs.Length

    MW_Gui.Opt("+OwnDialogs")
    MW_QTLayout()

    if (finished) {
        ; Once there is something to insert, take focus off the source box so
        ; the digits act on the results instead of being typed into it.
        if MW_EditingSource()
            MW_FocusResults()
        held := QT_PendingCount(["ai"])
        MW_SetStatus("Done.  1-9 insert  ·  ↑↓ choose  ·  Enter insert  ·  "
                   . "Ctrl+Enter re-translate  ·  Ctrl+C copy"
                   . (held ? "  ·  Ctrl+Shift+Enter ask " held " AI engine"
                           . (held = 1 ? "" : "s") : "  ·  Esc close"))
    }
    else
        MW_SetStatus("Translating…")

}

; Moving and resizing eight rows one at a time leaves fragments of the old
; layout on screen: nothing erases the background a control has just vacated,
; and a row that shrinks leaves the tail of its previous text behind. So the
; pass runs with painting frozen, and the results area is repainted once at
; the end — the results area only, since redrawing the whole window would
; make the menu tree flicker on every keystroke in the source box.
MW_QTLayout() {
    global MW_Gui

    top := 0
    ; Whatever happens in the body, painting has to come back on — a window
    ; left frozen looks exactly like a hung program.
    ; No WM_SETREDRAW. SendMessage pumps the message queue, and pumping it in
    ; the middle of a layout let QT_Poll's 120ms timer land inside the pass —
    ; which reset MW_Tabs.UseTab while rows were being created, leaving the
    ; rows attached to the wrong tab. Eight engines answered and the window
    ; stayed empty. A minimal copy of this window without these two calls
    ; draws perfectly under the same conditions.
    ;
    ; What they were for was cosmetic: suppressing the fragments a shrinking
    ; row leaves behind. MW_QTRepaint below still erases the results area,
    ; which handles most of that, and a stray fragment is a far smaller
    ; problem than no results at all.
    top := MW_QTLayoutBody()
    MW_QTRepaint(top)
}

; Erase and repaint everything from the top of the results down, children
; included. Without RDW_ERASE the vacated background keeps its old pixels,
; which is the whole problem here.
MW_QTRepaint(top) {
    global MW_Gui, MW_Tabs

    try MW_Tabs.GetPos(&tabX, &tabY, &tabW, &tabH)
    catch
        return
    if (top < tabY)
        top := tabY + 20

    rect := Buffer(16, 0)
    NumPut("Int", tabX + 2,        rect, 0)
    NumPut("Int", top,             rect, 4)
    NumPut("Int", tabX + tabW - 2, rect, 8)
    NumPut("Int", tabY + tabH - 2, rect, 12)

    ; RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN. Deliberately not
    ; RDW_UPDATENOW: this runs on every keystroke in the source box, and
    ; forcing a synchronous repaint each time would make typing stutter.
    ; Marking the area dirty is enough — Windows paints it on the next pass.
    DllCall("RedrawWindow", "Ptr", MW_Gui.Hwnd, "Ptr", rect.Ptr,
            "Ptr", 0, "UInt", 0x0085)
}

; Lay out the whole QuickTrans tab: the source box grows with its text, the
; language row follows it down, and the result rows fill what is left. Each
; translation gets as many lines as it needs so nothing is cut off — which is
; the whole reason these are stacked fields rather than list rows.
; Returns the y the results start at, for the repaint above.
MW_QTLayoutBody() {
    global MW_QTRowCtl, MW_QTRows, MW_QTSel
    global MW_Tabs, MW_QTSource, MW_QTLabel, MW_QTFromLbl, MW_QTArrow
    global MW_QTSrc, MW_QTTgt, MW_QTSwapBtn, MW_QTGoBtn

    ; Make sure there is a row for every engine that reported. Doing it here
    ; means adding an engine needs nothing else changed.
    MW_QTEnsureSlots(MW_QTRows.Length)

    MW_Tabs.GetPos(&tabX, &tabY, &tabW, &tabH)
    left   := tabX + 8
    width  := tabW - 20
    bottom := tabY + tabH - 10
    ; The boxes hold text at the text size, so their heights are measured in
    ; its lines. Everything else on this tab is furniture at 9pt.
    lineH  := MW_TextLineH()

    ; ---- source box, sized to its contents -----------------------------
    ; Width first, then the height that width needs (TH_EditHeight measures
    ; the text as the box will wrap it): never under 3 lines, which is what
    ; it starts at, and past 10 it scrolls.
    srcW := width
    text := ""
    try text := MW_QTSource.Value

    y := tabY + 30
    MW_QTLabel.Move(left, y, 60)
    y += 18
    MW_QTSource.Move(left, y, srcW)
    srcH := TH_EditHeight(MW_QTSource, text, MW_TextSize(), 3, 10)
    MW_QTSource.Move(, , , srcH)
    MW_QTPlaceZoom()
    y += srcH + 10

    ; ---- language row ---------------------------------------------------
    MW_QTFromLbl.Move(left, y + 5, 36)
    MW_QTSrc.Move(left + 40, y, 118)
    MW_QTArrow.Move(left + 164, y + 4, 14)
    MW_QTTgt.Move(left + 182, y, 118)
    MW_QTSwapBtn.Move(left + 306, y - 1, 30, 24)
    MW_QTGoBtn.Move(left + 342, y - 1, 96, 24)
    y += 36

    ; ---- results ---------------------------------------------------------
    resultsTop := y
    boxLeft := left + 130
    boxW    := width - 130
    if (boxW < 120)
        boxW := 120

    Loop MW_QTRowCtl.Length {
        i := A_Index
        r := MW_QTRowCtl[i]

        if (i > MW_QTRows.Length || y > bottom - 24) {
            r["num"].Visible := false
            r["eng"].Visible := false
            r["mdl"].Visible := false
            r["box"].Visible := false
            continue
        }

        job := MW_QTRows[i]
        switch job["state"] {
            case "pending": rowText := "…"
            case "error":   rowText := "(" job["text"] ")"
            default:        rowText := job["text"]
        }

        ; As tall as its text needs at this width, up to 6 lines; past that
        ; the field scrolls.
        r["box"].Move(boxLeft, y, boxW)
        h := TH_EditHeight(r["box"], rowText, MW_TextSize(), 1, 6)
        if (y + h > bottom)
            h := bottom - y
        if (h < lineH + 8)
            h := lineH + 8

        ; A row showing a model name needs room for both label lines, or the
        ; model ends up nearer the next engine than its own and the reader
        ; has to work out which is which.
        model := MW_RowModel(job["engine"])
        if (model != "" && h < 34)
            h := 34

        r["num"].Move(left, y + 2, 18)
        MW_QTMarkRow(i)
        r["eng"].Move(left + 22, y + 2, 104)
        r["eng"].Value := job["engine"]["label"]

        r["mdl"].Move(left + 22, y + 18, 104, 26)
        r["mdl"].Value := model
        r["box"].Move(boxLeft, y, boxW, h)
        r["box"].Value := rowText

        r["num"].Visible := true
        r["eng"].Visible := true
        r["mdl"].Visible := (model != "")
        r["box"].Visible := true

        y += h + 14
    }

    return resultsTop
}

; The model an engine actually used, for the grey line under its name. The
; machine-translation engines have exactly one, so naming it would be noise.
MW_RowModel(engine) {
    id := engine["id"]
    providers := AI_Providers()
    if !providers.Has(id)
        return ""
    return QT_Model(id, providers[id]["default_model"])
}

MW_QTMove(delta) {
    global MW_QTRows, MW_QTSel, MW_QTRowCtl
    if (MW_QTRows.Length = 0)
        return

    target := MW_QTSel + delta
    if (target < 1)
        target := 1
    if (target > MW_QTRows.Length)
        target := MW_QTRows.Length
    if (target = MW_QTSel)
        return

    MW_QTSel := target
    MW_QTMarkRows()

    ; Move the focus ring too, so there is one indicator rather than a marker
    ; on one row and a focus ring stranded on another.
    try MW_QTRowCtl[target]["box"].Focus()
}

; True while the caret is in the source box, so digits and arrows typed there
; reach the text instead of inserting a translation.
MW_EditingSource() {
    global MW_Gui, MW_QTSource
    if (MW_ActiveTab() != 2)
        return false
    try return ControlGetFocus("ahk_id " MW_Gui.Hwnd) = MW_QTSource.Hwnd
    catch
        return false
}

; True while the caret is in the note, so every key that means something to
; this window elsewhere - digits, arrows, Enter, Home/End - is just typing.
MW_EditingScratch() {
    global MW_Gui, MW_Scratch
    if (MW_ActiveTab() != 3)
        return false
    try return ControlGetFocus("ahk_id " MW_Gui.Hwnd) = MW_Scratch.Hwnd
    catch
        return false
}

; The caret is parked after the last character every time, and that is not a
; convenience — an Edit that is given the focus arrives with its whole
; contents SELECTED, so the first character typed would replace the note
; rather than continue it. EM_SETSEL collapses the selection and puts the
; caret where writing carries on from; Ctrl+End would do the same, but not by
; firing keystrokes at a window that may not have settled yet.
MW_FocusScratch() {
    global MW_Scratch
    try {
        MW_Scratch.Focus()
        SendMessage(0x00B1, -1, -1, MW_Scratch)     ; EM_SETSEL(-1, -1)
        SendMessage(0x00B7,  0,  0, MW_Scratch)     ; EM_SCROLLCARET
    }
    MW_SetStatus(SP_StatusText())
}

; The note may have been edited by hand since this window last showed it —
; in Notepad, or by a sync. What is in the box is what gets written back, so
; it has to be the current text before anyone types into it. Runs on every
; arrival at the tab, and costs one FileGetTime when nothing has changed.
MW_SyncScratch() {
    global MW_Scratch
    if !SP_ChangedOnDisk()
        return
    try MW_Scratch.Value := SP_Load()
}

MW_QTInsertRow(n) {
    global MW_QTRows
    if (n < 1 || n > MW_QTRows.Length)
        return
    MW_QTInsert(MW_QTRows[n])
}

MW_QTInsertSelected() {
    global MW_QTRows, MW_QTSel
    if (MW_QTSel < 1 || MW_QTSel > MW_QTRows.Length)
        return
    MW_QTInsert(MW_QTRows[MW_QTSel])
}

; Ctrl+C copies whatever is currently selected — a translation on the
; QuickTrans tab, a clip on the clipboard tab — rather than whatever happens
; to be highlighted inside a control. Anywhere else it falls through to a
; normal copy, so selecting text in the source box and copying still works.
MW_Copy() {
    global MW_QTRows, MW_QTSel, MW_Shown, MW_Clips, MW_Tree

    if (MW_EditingSource() || MW_EditingScratch() || MW_FocusedIs(MW_Tree)) {
        Send("^c")
        return
    }

    if (MW_ActiveTab() = 2) {
        if (MW_QTSel < 1 || MW_QTSel > MW_QTRows.Length)
            return
        job := MW_QTRows[MW_QTSel]
        if (job["state"] != "done") {
            MW_SetStatus("That row has nothing to copy yet.")
            return
        }
        ; A deliberate copy, so let it enter the clipboard history the way any
        ; other Ctrl+C would.
        A_Clipboard := job["text"]
        MW_SetStatus("Copied " job["engine"]["label"] "'s translation.")
        return
    }

    if MW_FocusedIs(MW_Clips) {
        row := MW_Clips.GetNext(0)
        if (row = 0 || row > MW_Shown.Length)
            return
        A_Clipboard := GetKey(MW_Shown[row], "text", "")
        MW_SetStatus("Copied.")
        return
    }

    Send("^c")
}

MW_QTInsert(job) {
    if (job["state"] != "done")
        return
    text := job["text"]
    MW_Hide()
    MW_ReturnToSource()
    SendText(text)
}

; ---------------------------------------------------------------------------
; Menu pane
; ---------------------------------------------------------------------------
; ~196 nodes cost ~25ms to build, and the menu changes far less often than
; the window is opened.
MW_RefreshTree(force := false) {
    global MW_Tree, MW_Nodes, MW_Sections, MW_Rebuilding
    global MW_Search, SidekickData, SK_MenuRev
    static lastRev := -1
    static lastNeedle := "`n(never)"

    needle := ""
    try needle := Trim(MW_Search.Value)

    if (!force && SK_MenuRev = lastRev && needle == lastNeedle)
        return
    lastRev := SK_MenuRev
    lastNeedle := needle

    ; Delete() clears the selection, which fires ItemSelect, which asks for
    ; the section legend — while MW_Sections still holds ids belonging to the
    ; tree being destroyed. Drop the stale ids first and mute the handler for
    ; the duration of the rebuild.
    MW_Rebuilding := true
    MW_Nodes := Map()
    MW_Sections := []

    MW_Tree.Opt("-Redraw")
    MW_Tree.Delete()

    if (needle = "")
        MW_FillTree(AB_WithHelp(PK_WithPacks(SidekickData["menu"])), 0)
    else
        MW_FillFlat(AB_WithHelp(PK_WithPacks(SidekickData["menu"])), needle, "")

    ; A section that collected nothing is not worth a jump slot.
    kept := []
    for id in MW_Sections {
        if MW_Tree.GetChild(id)
            kept.Push(id)
    }
    MW_Sections := kept

    MW_Tree.Opt("+Redraw")
    MW_Rebuilding := false
}

; Full hierarchy, folders closed, when nothing is being searched for.
;
; A heading becomes a real parent holding everything up to the next heading.
; They used to be siblings of the entries beneath them, which left the tree
; one long flat list with a few bold rows in it — nothing to collapse, and
; nowhere to jump to.
MW_FillTree(items, parent) {
    global MW_Tree, MW_Nodes, MW_Sections

    section := 0        ; heading currently collecting entries, 0 = none

    for item in items {
        kind := GetKey(item, "kind", "")

        ; A separator ends the current section. Without this, a section only
        ; ends when the next heading starts, so anything after the LAST
        ; heading gets swallowed into it — which is where "Search everything"
        ; and "Settings" ended up after being moved to the bottom. Every
        ; separator in the data sits at a group boundary, so this is safe.
        if (kind = "separator") {
            section := 0
            continue
        }

        if (kind = "clipboard")
            continue

        ; Chrome that only makes sense in the classic popup: the app title,
        ; and the shortcut to the clipboard window — this window already has
        ; the clipboard in the pane on the left.
        if GetKey(item, "menuonly", false)
            continue

        label := PAL_Tidy(GetKey(item, "label", ""))
        if (label = "")
            continue

        if (kind = "heading") {
            ; Not every heading is a section. The old menu used inert NOP
            ; rows for decoration ("Bracket [number]", voice-command
            ; reminders) and those came through as headings too. The data
            ; distinguishes them by its own convention: a real section title
            ; ends with a colon. Anything else is just a row.
            raw := Trim(GetKey(item, "label", ""))
            if !RegExMatch(raw, "[:：]\s*$") {
                id := MW_Tree.Add(label, section ? section : parent, "Bold")
                MW_Nodes[id] := ""
                continue
            }

            section := MW_Tree.Add(label, parent, "Bold")
            MW_Nodes[section] := ""          ; a container, not runnable
            if (parent = 0)
                MW_Sections.Push(section)    ; for Alt+1-9 and Ctrl+↑/↓
            continue
        }

        target := section ? section : parent

        if (kind = "submenu") {
            id := MW_Tree.Add(label, target)
            MW_Nodes[id] := ""
            MW_FillTree(GetKey(item, "items", []), id)
            continue
        }

        id := MW_Tree.Add(label, target)
        MW_Nodes[id] := item
    }
}

; While filtering, hierarchy gets in the way — show matching leaves flat,
; each labelled with where it came from.
MW_FillFlat(items, needle, path) {
    global MW_Tree, MW_Nodes

    for item in items {
        kind := GetKey(item, "kind", "")
        if (kind = "separator" || kind = "heading" || kind = "clipboard")
            continue
        if GetKey(item, "menuonly", false)
            continue

        label := PAL_Tidy(GetKey(item, "label", ""))

        if (kind = "submenu") {
            child := path = "" ? label : path " > " label
            MW_FillFlat(GetKey(item, "items", []), needle, child)
            continue
        }

        detail := GetKey(item, "value", "")
        if (detail = "")
            detail := GetKey(item, "url", "")
        if (detail = "")
            detail := GetKey(item, "prompt", "")

        if !(InStr(label, needle, false) || InStr(path, needle, false)
             || InStr(detail, needle, false))
            continue

        shown := path = "" ? label : label "   (" path ")"
        id := MW_Tree.Add(shown, 0)
        MW_Nodes[id] := item
    }
}

; ---------------------------------------------------------------------------
MW_OnSearch() {
    MW_RefreshClips()
    MW_RefreshTree()
    MW_UpdateStatus()
}

MW_SetStatus(text) {
    global MW_Status
    try MW_Status.Value := text
}

MW_UpdateStatus() {
    global MW_Status, MW_Shown, CB_Items

    ; No "selection:" readout any more — nothing is copied on open, so there
    ; is nothing to report until an entry actually asks for it.
    try MW_Status.Value := MW_Shown.Length " of " CB_Items.Length " clips"
        . "   ·   ↑↓ move  ·  → menu  ·  ← back  ·  Enter use  ·  Esc close"
}

MW_MarkFocus(which) {
    global MW_Status, MW_Rebuilding

    ; Selection churn during a rebuild is not the user moving around.
    if (MW_Rebuilding)
        return

    ; The hints are different on each side, so show the ones that apply.
    if (which = "menu") {
        legend := MW_SectionLegend()
        try MW_Status.Value := legend != ""
            ? legend "   ·   Ctrl+↑↓ section"
            : "→ open  ·  ← close  ·  Enter use  ·  Esc close"
    } else
        MW_UpdateStatus()
}

MW_FocusClips() {
    global MW_Clips, MW_Shown
    try MW_Clips.Focus()
    if (MW_Shown.Length > 0 && MW_Clips.GetNext(0) = 0)
        MW_Clips.Modify(1, "Select Focus")
    MW_MarkFocus("clips")
    MW_UpdateStatus()
}

MW_FocusTree() {
    global MW_Tree
    try MW_Tree.Focus()
    if !MW_Tree.GetSelection() {
        first := MW_Tree.GetNext(0)
        if first
            MW_Tree.Modify(first, "Select")
    }
    MW_MarkFocus("menu")
}

MW_FocusedIs(ctrl) {
    global MW_Gui
    try return ControlGetFocus("ahk_id " MW_Gui.Hwnd) = ctrl.Hwnd
    catch
        return false
}

; ---------------------------------------------------------------------------
; Keys
;
; Up/Down are passed through to whichever control has focus so the native
; behaviour (and scrolling) is kept; they are only intercepted to hop out of
; the search box. Left/Right do the crossing between panes.
; ---------------------------------------------------------------------------
MW_Keys() {
    global MW_Gui, MW_TEXT_DEF

    ; ---- always ours, wherever the focus is ---------------------------
    HotIfWinActive("ahk_id " MW_Gui.Hwnd)

    Hotkey("Tab",         (*) => MW_TogglePane(), "On")
    Hotkey("^f",          (*) => MW_FocusSearch(), "On")

    ; Tabs
    Hotkey("^Tab",        (*) => MW_NextTab(),  "On")
    Hotkey("^1",          (*) => MW_GoTab(1),   "On")
    Hotkey("^2",          (*) => MW_GoTab(2),   "On")
    Hotkey("^3",          (*) => MW_GoTab(3),   "On")
    ; Scoped to the tab they belong to. Unscoped, Ctrl+Enter from another tab
    ; sent every engine off translating a box nobody could see.
    Hotkey("^Enter",      (*) => MW_OnTab(2, MW_QTTranslate), "On")
    Hotkey("^+Enter",     (*) => MW_OnTab(2, MW_QTFetchAI), "On")
    Hotkey("^c",          (*) => MW_Copy(), "On")

    ; Text size. Ctrl+= and Ctrl+- are where every browser puts it; the
    ; shifted and numpad forms are there because the key is labelled + on
    ; most keyboards and people press what is printed.
    Hotkey("^=",          (*) => MW_TextZoom(1),  "On")
    Hotkey("^+=",         (*) => MW_TextZoom(1),  "On")
    Hotkey("^NumpadAdd",  (*) => MW_TextZoom(1),  "On")
    Hotkey("^-",          (*) => MW_TextZoom(-1), "On")
    Hotkey("^NumpadSub",  (*) => MW_TextZoom(-1), "On")
    Hotkey("^0",          (*) => MW_TextZoomTo(MW_TEXT_DEF), "On")

    Loop 9 {
        n := A_Index
        Hotkey("!" n, MW_MakeSectionJump(n), "On")
    }

    ; ---- keys that are plain typing inside a text box -----------------
    ; These are registered under a condition rather than caught and re-sent.
    ; A hotkey that swallows a key and sends it again puts it back a beat
    ; late: its handler runs on a new thread while the rest of what you typed
    ; is still arriving, so "7 copies" came out "  copies7". Under a
    ; condition the key is not hooked at all while the caret is in the note
    ; or the source box, and Windows delivers it in order like any other.
    HotIf(MW_NavKeys)

    Hotkey("Down",        (*) => MW_Down(),  "On")
    Hotkey("Up",          (*) => MW_Up(),    "On")
    Hotkey("Right",       (*) => MW_Right(), "On")
    Hotkey("Left",        (*) => MW_Left(),  "On")
    Hotkey("Home",        (*) => MW_GoEdge(1),  "On")
    Hotkey("End",         (*) => MW_GoEdge(-1), "On")
    Hotkey("^Down",       (*) => MW_StepSection(1),  "On")
    Hotkey("^Up",         (*) => MW_StepSection(-1), "On")

    ; A digit inserts a translation on the QuickTrans tab; anywhere else it
    ; is a digit.
    Loop 9 {
        d := A_Index
        Hotkey(d "", MW_MakeDigit(d), "On")
    }

    ; ---- Enter --------------------------------------------------------
    ; Runs whatever is selected — except in the note, where a paragraph
    ; break is the only thing it could sensibly mean.
    HotIf(MW_EnterKey)
    Hotkey("Enter",       (*) => MW_Activate(), "On")
    Hotkey("NumpadEnter", (*) => MW_Activate(), "On")

    HotIf()
}

; The conditions above. Both are evaluated on every press of the keys they
; govern, so they stay cheap, and both answer false if anything goes wrong —
; which leaves the key doing what it does everywhere else on the machine.
MW_NavKeys(*) {
    return MW_WindowHasFocus() && !MW_EditingSource() && !MW_EditingScratch()
}

MW_EnterKey(*) {
    return MW_WindowHasFocus() && !MW_EditingScratch()
}

MW_WindowHasFocus() {
    global MW_Gui
    if (MW_Gui = "")
        return false
    try return WinActive("ahk_id " MW_Gui.Hwnd) != 0
    catch
        return false
}

; ---------------------------------------------------------------------------
; Zoom
;
; A control that already exists keeps the font it was made with until it is
; told otherwise — Gui.SetFont only governs the ones made after it. So both
; happen: the boxes on screen are re-fonted one by one, and the Gui's own
; font is left alone so the furniture stays 9pt.
;
; The boxes then have to be re-measured, because a translation is given as
; many lines as it needs and the size of a line has just changed.
; ---------------------------------------------------------------------------
MW_TextZoom(delta) {
    MW_TextZoomTo(MW_TextSize() + delta)
}

MW_TextZoomTo(points) {
    global MW_TextFont, MW_TEXT_MIN, MW_TEXT_MAX

    want := MW_ClampText(points)
    if (want = MW_TextSize()) {
        MW_SetStatus("Text size " want "pt — "
                   . (want = MW_TEXT_MIN ? "as small as it goes."
                    : want = MW_TEXT_MAX ? "as large as it goes."
                                         : "unchanged."))
        return
    }
    MW_TextFont := want

    MW_ApplyTextFont()
    if (MW_ActiveTab() = 2)
        MW_QTLayout()

    try IniWrite(MW_TextFont, SettingsFile(), "Window", "TextSize")
    MW_SetStatus("Text size " MW_TextFont "pt   ·   Ctrl+= bigger  ·  "
               . "Ctrl+- smaller  ·  Ctrl+0 back to " MW_TEXT_DEF "pt")
}

; The − and + buttons. A click hands a button the keyboard focus, and a
; button is the one place in this tab where the digits and Enter mean
; nothing useful, so the focus goes back to the selected translation — or to
; the source box when there are none yet, which is where it would be.
MW_QTZoomClick(delta) {
    global MW_QTRows, MW_QTRowCtl, MW_QTSel, MW_QTSource
    MW_TextZoom(delta)
    if (MW_QTSel >= 1 && MW_QTSel <= MW_QTRows.Length
            && MW_QTSel <= MW_QTRowCtl.Length) {
        try {
            MW_QTRowCtl[MW_QTSel]["box"].Focus()
            return
        }
    }
    try MW_QTSource.Focus()
}

; Right-aligned on the Source: line, read off the source box rather than
; computed a second time, so the layout pass and a window resize cannot
; disagree about where it is.
MW_QTPlaceZoom() {
    global MW_QTSource, MW_QTZoomLbl, MW_QTZoomOut, MW_QTZoomIn
    if (MW_QTZoomIn = "")
        return
    try {
        MW_QTSource.GetPos(&sx, &sy, &sw)
        right := sx + sw
        MW_QTZoomIn.Move(right - 24, sy - 22)
        MW_QTZoomOut.Move(right - 52, sy - 22)
        MW_QTZoomLbl.Move(right - 52 - 6 - 56, sy - 18)
    }
}

MW_OnTab(n, action) {
    if (MW_ActiveTab() = n)
        action()
}

MW_MakeSectionJump(n) {
    return (*) => MW_GoSection(n)
}

MW_MakeDigit(n) {
    return (*) => MW_Digit(n)
}

; A digit only reaches this at all when the caret is not in a text box —
; see MW_NavKeys. On the QuickTrans tab it inserts a translation; anywhere
; else it is the start of something to search for.
MW_Digit(n) {
    global MW_Search
    if (MW_ActiveTab() = 2) {
        MW_QTInsertRow(n)
        return
    }
    ; On the clipboard tab a digit is just typing: send it to the search box.
    try {
        MW_Search.Focus()
        Send(n "")
    }
}

MW_GoTab(n) {
    global MW_Tabs
    try MW_Tabs.Value := n
    MW_OnTabChange()
}

MW_NextTab() {
    MW_GoTab(Mod(MW_ActiveTab(), 3) + 1)
}

; Home/End go to the ends of whichever pane has focus.
MW_GoEdge(where) {
    global MW_Clips, MW_Tree, MW_Shown

    if MW_FocusedIs(MW_Clips) {
        if (MW_Shown.Length = 0)
            return
        row := (where = 1) ? 1 : MW_Shown.Length
        MW_Clips.Modify(0, "-Select")
        MW_Clips.Modify(row, "Select Focus Vis")
        return
    }

    if (where = 1) {
        first := MW_Tree.GetNext(0)
        if first
            MW_Tree.Modify(first, "Select Vis")
        return
    }
    last := 0
    id := 0
    while (id := MW_Tree.GetNext(id, "Full"))
        last := id
    if last
        MW_Tree.Modify(last, "Select Vis")
}

MW_FocusSearch() {
    global MW_Search
    try MW_Search.Focus()
}

MW_Down() {
    global MW_Search, MW_Tree
    if MW_FocusedIs(MW_Search) {
        MW_FocusLeft()
        return
    }
    if (MW_ActiveTab() = 2 && !MW_FocusedIs(MW_Tree) && !MW_EditingSource()) {
        MW_QTMove(1)
        return
    }
    Send("{Down}")          ; our own Send does not retrigger our hotkeys
}

MW_Up() {
    global MW_Search, MW_Clips, MW_Tree
    if MW_FocusedIs(MW_Search)
        return
    ; At the top of either pane, go back up into the search box.
    if (MW_FocusedIs(MW_Clips) && MW_Clips.GetNext(0) = 1) {
        MW_FocusSearch()
        return
    }
    if (MW_FocusedIs(MW_Tree)
        && MW_Tree.GetSelection() = MW_Tree.GetNext(0)) {
        MW_FocusSearch()
        return
    }
    if (MW_ActiveTab() = 2 && !MW_FocusedIs(MW_Tree) && !MW_EditingSource()) {
        MW_QTMove(-1)
        return
    }
    Send("{Up}")
}

MW_Right() {
    global MW_Search, MW_Clips, MW_Tree

    if (MW_FocusedIs(MW_Search)) {
        Send("{Right}")                 ; move the caret, not the pane
        return
    }
    ; Cross into the tree from either pane — but only from outside it. Without
    ; the second test, Right on the QuickTrans tab re-focuses the tree forever
    ; and never reaches the expanding below.
    if (MW_FocusedIs(MW_Clips)
        || (MW_ActiveTab() = 2 && !MW_FocusedIs(MW_Tree))) {
        MW_FocusTree()
        return
    }

    ; In the tree: open a closed folder, or step into an open one.
    id := MW_Tree.GetSelection()
    if !id
        return
    if MW_Tree.GetChild(id) {
        if !MW_Tree.Get(id, "Expanded") {
            MW_Tree.Modify(id, "Expand")
            return
        }
        MW_Tree.Modify(MW_Tree.GetChild(id), "Select")
    }
}

MW_Left() {
    global MW_Search, MW_Clips, MW_Tree

    if (MW_FocusedIs(MW_Search)) {
        Send("{Left}")
        return
    }
    if (MW_FocusedIs(MW_Clips) || (MW_ActiveTab() = 2 && !MW_FocusedIs(MW_Tree)))
        return

    ; In the tree: close, then climb, then cross back to the left pane.
    id := MW_Tree.GetSelection()
    if !id {
        MW_FocusClips()
        return
    }
    if (MW_Tree.GetChild(id) && MW_Tree.Get(id, "Expanded")) {
        MW_Tree.Modify(id, "-Expand")
        return
    }
    parent := MW_Tree.GetParent(id)
    if (parent) {
        MW_Tree.Modify(parent, "Select")
        return
    }
    MW_FocusLeft()
}

; Back to whichever tab is on show, not always the clipboard.
MW_FocusLeft() {
    if (MW_ActiveTab() = 3) {
        MW_FocusScratch()
        return
    }
    if (MW_ActiveTab() = 2) {
        MW_FocusResults()
        MW_MarkFocus("clips")
        return
    }
    MW_FocusClips()
}

; Focus belongs on the results, not the source box. The numbered rows exist
; so 1-9 inserts one, and that cannot work while the digits are being typed
; into the source. The source box is one Tab away when it needs editing.
MW_FocusResults() {
    global MW_QTRowCtl, MW_QTRows, MW_QTSource
    if (MW_QTRows.Length > 0 && MW_QTRowCtl.Length > 0) {
        try {
            MW_QTRowCtl[1]["box"].Focus()
            return
        }
    }
    try MW_QTSource.Focus()
}

MW_TogglePane() {
    global MW_Clips, MW_Tree
    if (MW_FocusedIs(MW_Tree))
        MW_FocusLeft()
    else
        MW_FocusTree()
}

; ---------------------------------------------------------------------------
; Jumping around the menu
;
; Six or seven sections, each holding a dozen or more entries, is too much to
; walk one row at a time. Alt+1-9 lands on a section directly; Ctrl+↑/↓ steps
; between them from wherever you are.
; ---------------------------------------------------------------------------
MW_GoSection(n) {
    global MW_Sections, MW_Tree

    if (n < 1 || n > MW_Sections.Length)
        return
    id := MW_Sections[n]

    MW_FocusTree()
    MW_Tree.Modify(id, "Expand Select Vis")
    MW_ShowSectionHint(n)
}

; Which top-level node the selection sits under.
MW_TopAncestor(id) {
    global MW_Tree
    if !id
        return 0
    while (parent := MW_Tree.GetParent(id))
        id := parent
    return id
}

MW_StepSection(dir) {
    global MW_Sections, MW_Tree

    if (MW_Sections.Length = 0)
        return

    top := MW_TopAncestor(MW_Tree.GetSelection())

    ; Where does that sit in the section list?
    at := 0
    for i, id in MW_Sections {
        if (id = top) {
            at := i
            break
        }
    }

    if (at = 0)
        next := (dir > 0) ? 1 : MW_Sections.Length
    else {
        next := at + dir
        if (next < 1)
            next := MW_Sections.Length          ; wrap
        if (next > MW_Sections.Length)
            next := 1
    }
    MW_GoSection(next)
}

MW_ShowSectionHint(n) {
    global MW_Status, MW_Tree, MW_Sections
    if (n < 1 || n > MW_Sections.Length)
        return
    name := ""
    try name := MW_Tree.GetText(MW_Sections[n])
    catch
        return
    try MW_Status.Value := "Section " n "/" MW_Sections.Length ": " name
        . "   ·   Alt+1-9 jump  ·  Ctrl+↑↓ next section  ·  Esc close"
}

; A list of the sections with their numbers, so the shortcuts are findable.
MW_SectionLegend() {
    global MW_Sections, MW_Tree
    out := ""
    for i, id in MW_Sections {
        if (i > 9)
            break
        ; GetText throws on an id from a tree that has been rebuilt. Skip it
        ; rather than let a status-bar refresh raise an error dialog.
        text := ""
        try text := MW_Tree.GetText(id)
        catch
            continue
        out .= (out = "" ? "" : "   ") "Alt+" i " " text
    }
    return out
}

MW_Activate() {
    global MW_Search, MW_Clips, MW_Tree

    if MW_EditingSource() {
        MW_QTTranslate()
        return
    }
    if MW_FocusedIs(MW_Search) {
        MW_FocusClips()
        return
    }
    if (MW_ActiveTab() = 2 && !MW_FocusedIs(MW_Tree)) {
        MW_QTInsertSelected()
        return
    }
    if MW_FocusedIs(MW_Clips) {
        MW_RunClip()
        return
    }
    MW_RunTree()
}

; ---------------------------------------------------------------------------
; Doing things
; ---------------------------------------------------------------------------
MW_ReturnToSource() {
    global MW_Source
    if (MW_Source && WinExist("ahk_id " MW_Source)) {
        try {
            WinActivate("ahk_id " MW_Source)
            WinWaitActive("ahk_id " MW_Source, , 1)
        }
    }
    Sleep(80)
}

MW_RunClip() {
    global MW_Clips, MW_Shown

    row := MW_Clips.GetNext(0)
    if (row = 0 || row > MW_Shown.Length)
        return
    clip := MW_Shown[row]

    clip["pasted"] := true
    CB_Save()

    MW_Hide()
    MW_ReturnToSource()
    CB_SetClipboard(GetKey(clip, "text", ""))
    Send("^v")
}

MW_RunTree() {
    global MW_Tree, MW_Nodes, MW_Selection

    id := MW_Tree.GetSelection()
    if !id
        return

    ; A folder or heading toggles instead of running.
    if (MW_Tree.GetChild(id) || !MW_Nodes.Has(id) || MW_Nodes[id] = "") {
        if MW_Tree.GetChild(id)
            MW_Tree.Modify(id, MW_Tree.Get(id, "Expanded") ? "-Expand"
                                                           : "Expand")
        return
    }

    item := MW_Nodes[id]
    MW_Hide()
    MW_ReturnToSource()
    ExecuteEntry(item, MW_Selection)
}

MW_Hide(*) {
    global MW_Gui
    ; Whatever is in the note goes to disk now, rather than a second later
    ; when the timer would have got to it.
    SP_FlushNow()
    ; Recorded whether or not "Last used" is the setting, so that choosing it
    ; later means something straight away rather than after one more close.
    try IniWrite(MW_ActiveTab(), SettingsFile(), "Window", "LastTab")
    MW_SaveGeometry()
    try MW_Gui.Hide()
    return true
}

; ---------------------------------------------------------------------------
; Remember where the window was and how big, so resizing it is a decision you
; make once rather than every time it opens.
; ---------------------------------------------------------------------------
MW_ShowRestored() {
    global MW_Gui, MW_Clips

    x := QT_Int(AI_Ini(SettingsFile(), "Window", "X", ""), -99999)
    y := QT_Int(AI_Ini(SettingsFile(), "Window", "Y", ""), -99999)
    w := QT_Int(AI_Ini(SettingsFile(), "Window", "W", ""), 0)
    h := QT_Int(AI_Ini(SettingsFile(), "Window", "H", ""), 0)

    ; The numbers are in the screen pixels of the DPI Sidekick ran at when
    ; they were saved, which is the main monitor's scaling at the time it
    ; started. Started with the laptop panel alone at 250% and later beside
    ; a 125% monitor, the same window is half as many pixels: scale the size
    ; to match, and drop the position, which belongs to a different layout.
    dpi := QT_Int(AI_Ini(SettingsFile(), "Window", "DPI", ""), 0)
    if (dpi > 0 && dpi != A_ScreenDPI) {
        w := Round(w * A_ScreenDPI / dpi), h := Round(h * A_ScreenDPI / dpi)
        x := -99999, y := -99999
    }

    ; Gui.Show scales its arguments by the display's DPI while WinGetPos
    ; reports raw pixels, so saving one and restoring through the other makes
    ; the window grow by the scaling factor every time it is reopened - 25%
    ; a go on a 125% display. Size it hidden first, then place it in the same
    ; raw pixels the geometry was saved in.
    if (w < 400 || h < 300) {
        ; No size saved yet: the default one, read back in raw pixels.
        MW_Gui.Show("Hide w1040 h620")
        rc := Buffer(16, 0)
        DllCall("GetWindowRect", "Ptr", MW_Gui.Hwnd, "Ptr", rc)
        w := NumGet(rc, 8, "Int") - NumGet(rc, 0, "Int")
        h := NumGet(rc, 12, "Int") - NumGet(rc, 4, "Int")
        x := -99999
    } else {
        MW_Gui.Show("Hide")
    }
    if (x = -99999 || y = -99999)
        x := "", y := ""

    ; On the monitor the pointer is on (lib\placement.ahk), which also covers
    ; a saved position from a monitor that is no longer attached, and no
    ; bigger than that monitor.
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    pos := MW_PlaceOnPointerMonitor(x, y, w, h, NumGet(pt, 0, "Int"),
                                    NumGet(pt, 4, "Int"), MW_Monitors())

    ; SetWindowPos rather than WinMove: the window is hidden at this point,
    ; and WinMove does not find hidden windows. 0x14 = no z-order change, no
    ; activation; 0x16 adds "do not move", for when there is nowhere to put it.
    DllCall("SetWindowPos", "Ptr", MW_Gui.Hwnd, "Ptr", 0
          , "Int", pos[1] = "" ? 0 : pos[1], "Int", pos[2] = "" ? 0 : pos[2]
          , "Int", pos[3], "Int", pos[4], "UInt", pos[1] = "" ? 0x16 : 0x14)
    MW_Gui.Show()

    ; Then have the clipboard list draw itself again, whole. The Size event
    ; SetWindowPos raises is an AutoHotkey thread of its own, so it runs
    ; inside Show(), with the window already on screen, and moves the
    ; controls under a window that is being drawn. The list's first paint
    ; was lost in that: it came up blank but for its selected row, with the
    ; text showing only at the right-hand ends, until the mouse passed over
    ; the rows. On the first open after Sidekick started it happened every
    ; time (measured 5 Dec 2026). RedrawWindow without RDW_UPDATENOW only
    ; marks it for repainting, so nothing is pumped here: see the note on
    ; WM_SETREDRAW in MW_RenderTranslations. 0x0485 = invalidate, erase,
    ; the header too (all children), and the frame with its scroll bars.
    DllCall("RedrawWindow", "Ptr", MW_Clips.Hwnd, "Ptr", 0, "Ptr", 0,
            "UInt", 0x0485)
}

MW_SaveGeometry() {
    global MW_Gui
    if (MW_Gui = "")
        return
    try {
        if (WinGetMinMax("ahk_id " MW_Gui.Hwnd) != 0)
            return              ; do not save a maximised or minimised size
        ; WinGetPos, not Gui.GetPos: raw screen pixels, matching WinMove.
        WinGetPos(&x, &y, &w, &h, "ahk_id " MW_Gui.Hwnd)
        if (w < 400 || h < 300)
            return
        ini := SettingsFile()
        IniWrite(x, ini, "Window", "X")
        IniWrite(y, ini, "Window", "Y")
        IniWrite(w, ini, "Window", "W")
        IniWrite(h, ini, "Window", "H")
        IniWrite(A_ScreenDPI, ini, "Window", "DPI")
    }
}

QT_Int(v, default) {
    v := Trim(v "")
    if (v = "" || !RegExMatch(v, "^-?\d+$"))
        return default
    return v + 0
}

MW_OnSize(thisGui, minMax, width, height) {
    global MW_Search, MW_Clips, MW_Tree, MW_Status
    global MW_Tabs, MW_QTSource, MW_Scratch
    if (minMax = -1)
        return

    pad   := 12
    gap   := 10
    total := width - pad * 2 - gap
    if (total < 400)
        total := 400
    leftW  := Round(total * 0.56)
    rightW := total - leftW
    ; The panes run from where they start down to the status line, which
    ; sits on the bottom edge. Until 2026-11-19 the status line stayed where
    ; it was built and the panes stopped 130 short of the bottom whatever was
    ; above them, which left a gap under them and the status line cut in half.
    tabY := 44
    try MW_Tabs.GetPos(, &tabY)
    h := height - tabY - 34
    if (h < 160)
        h := 160

    try {
        MW_Search.Move(, , width - pad * 2 - 50)
        MW_Tabs.Move(, , leftW, h)
        inner := leftW - 16              ; inside the tab control's border

        ; Tab 1
        MW_Clips.Move(, , inner, h - 34)
        MW_FitTextCol()

        ; Tab 2: source box and language row are fixed height, the results
        ; list takes whatever is left.
        MW_QTSource.Move(, , inner - 8)
        MW_QTPlaceZoom()

        ; Tab 3: the note takes the whole tab — the same rectangle as the
        ; clipboard list, taken from it rather than written down twice. It
        ; was built from the QuickTrans tab's first row, which sits lower
        ; than the top of the tab body, and so hung past the bottom of it.
        MW_Clips.GetPos(&clipX, &clipY)
        MW_Scratch.Move(clipX, clipY, inner, h - 34)

        MW_Tree.Move(pad + leftW + gap, , rightW, h)
        MW_Status.Move(, tabY + h + 9, width - pad * 2)
    }

    MW_PlaceOpenTab()

    ; The translations wrap to the width they now have, so their heights
    ; have to follow. On a timer of its own: a drag sends a stream of these,
    ; and each new one restarts the same timer, so it runs once at the end -
    ; and not on this thread, in the middle of whatever it interrupted.
    if (MW_ActiveTab() = 2)
        SetTimer(MW_QTLayout, -60)
}
