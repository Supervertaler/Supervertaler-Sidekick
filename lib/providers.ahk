#Requires AutoHotkey v2.0
; ===========================================================================
; lib/providers.ahk — API keys, endpoints and models, without editing an INI.
;
; One row per engine: on/off, its key, and its model. The model box is a combo
; you can type into or pick from, in two tiers, the way Supervertaler for
; Trados does it: the short list below — the few models worth recommending —
; and, with "Show all models" ticked, everything the provider says that key
; can use. A provider's own list runs to dozens of dated snapshots, previews
; and embedding models, which is no help to someone choosing a translator.
;
; Above the engines, one line that is not about QuickTrans: which provider
; and model answer the AI actions on the menu ([AI] in settings.ini), picked
; from the same lists.
;
; Keys are saved in the locked key file (lib\sharedkeys.ahk), never in
; settings.ini. They are masked by default because a window full of API keys
; is awkward to screenshot, and screenshots of this app get shared.
; ===========================================================================

global PR_Gui      := ""
global PR_Rows     := Map()    ; engine id -> Map of that row's controls
global PR_Status   := ""
global PR_Notice := ""        ; the small window with the start-up import's notice, while it is open
global PR_NoticeLink := ""    ; the Help link in it, if it has one
global PR_NoticeSaid := ""    ; what it says (SK_PendingNotice), for SK_NoticeSeen
global PR_TrayLine := ""      ; the tray menu's line for a notice that is waiting, "" when it has none
global PR_TRAY_MOVED   := "Your API keys were moved – read more…"
global PR_TRAY_PROBLEM := "A problem with your API keys – read more…"
global PR_ShowKeys := ""
global PR_Ollama   := ""
global PR_Custom   := ""
global PR_Region   := ""
global PR_AutoAI   := ""
global PR_RawMT    := ""
global PR_AllModels := ""      ; the "Show all models" checkbox
global PR_Fetched  := Map()    ; engine id -> what its provider listed, this visit
global PR_AIUse    := ""       ; "AI menu actions use:" - the provider list
global PR_AIModel  := ""       ; ... and the model box beside it
global PR_AIIds    := []       ; the provider id behind each entry of PR_AIUse
; Notes about a key that can't be read: dark amber, which reads as a warning
; on the light window without shouting.
global PR_NoteColour := "cA0400A"

; ---------------------------------------------------------------------------
; The short list.
;
; Supervertaler for Trados's own, copied from core/src/LlmModels.cs in the
; Supervertaler-Plugin-Core repository on 2026-12-17 (Trados 215), so that the two products
; recommend the same models. It is a copy, not a link — Sidekick runs without
; either plugin installed — so when that list changes, change this one.
; Same order as there; the verdict shows on the status line when a model is
; picked.
; ---------------------------------------------------------------------------
PR_ShortList(id) {
    static lists := Map(
        "anthropic", [
            ["claude-haiku-5-5", "Claude Haiku 5.5 – budget ($0.10/$0.50): "
                . "Anthropic's smallest and fastest, for small mechanical "
                . "requests rather than whole documents"],
            ["claude-sonnet-5-6", "Claude Sonnet 5.6 – recommended: near-Opus "
                . "quality at Sonnet cost ($2/$10 per 1M tokens)"],
            ["claude-opus-5-6", "Claude Opus 5.6 – premium ($4/$20): the top "
                . "choice for hard legal and technical work"],
            ["claude-fable-5-2", "Claude Fable 5.2 – Anthropic's most capable "
                . "($8/$40), at double Opus pricing, for when cost is secondary"]
        ],
        "openai", [
            ["gpt-6.3-astra", "GPT-6.3 Astra – premium ($8/$40 per 1M tokens): "
                . "OpenAI's most capable"],
            ["gpt-6.2-sol", "GPT-6.2 Sol – recommended: OpenAI's balance of "
                . "quality and cost ($2/$10)"],
            ["gpt-6-luna", "GPT-6 Luna – budget ($0.10/$0.50): for "
                . "high-volume work where cost matters most"]
        ],
        "gemini", [
            ["gemini-3.8-flash", "Gemini 3.8 Flash – recommended: strong "
                . "quality at $0.75/$3.75 per 1M tokens ($1.50/$7.50 from "
                . "January 2027)"],
            ["gemini-3.5-flash-lite", "Gemini 3.5 Flash-Lite – budget "
                . "($0.30/$2.50): for high-volume work"],
            ["gemini-4-carbon", "Gemini 4 Carbon – top quality: Google's "
                . "strongest reasoning, $4/$20 per 1M tokens"]
        ],
        "mistral", [
            ["mistral-large", "Mistral Large – flagship, best quality "
                . "($0.70/$2.10)"],
            ["mistral-small-latest", "Mistral Small – fast and cheap "
                . "($0.15/$0.60)"]
        ],
        "deepseek", [
            ["deepseek-v4-pro", "DeepSeek V4 Pro – flagship: strong "
                . "reasoning and multilingual quality"],
            ["deepseek-flash", "DeepSeek Flash (V4.1) – fast and cheap"]
        ],
        "openrouter", [
            ["anthropic/claude-sonnet-5.6", "Claude Sonnet 5.6 – recommended"],
            ["anthropic/claude-opus-5.6", "Claude Opus 5.6 – premium"],
            ["anthropic/claude-fable-5.2", "Claude Fable 5.2 – most capable, "
                . "at double Opus pricing"],
            ["openai/gpt-6.3-astra", "GPT-6.3 Astra – OpenAI's most capable"],
            ["openai/gpt-6.2-sol", "GPT-6.2 Sol – OpenAI's balance of "
                . "quality and cost"],
            ["openai/gpt-6-luna", "GPT-6 Luna – OpenAI's cheapest"],
            ["google/gemini-3.8-flash", "Gemini 3.8 Flash – strong quality at "
                . "low cost"],
            ["google/gemini-4-carbon", "Gemini 4 Carbon – Google's strongest "
                . "reasoning"],
            ["google/gemma-4-31b-it", "Gemma 4 31B – open weights, strong "
                . "multilingual quality"],
            ["google/gemma-4-26b-a4b-it", "Gemma 4 26B MoE – near-31B quality "
                . "for less"],
            ["mistralai/mistral-small-2603", "Mistral Small 4 – very fast and "
                . "cheap"],
            ["deepseek/deepseek-v4-pro", "DeepSeek V4 Pro – flagship"],
            ["deepseek/deepseek-v4.1-flash", "DeepSeek V4.1 Flash – fast and "
                . "cheap"]
        ],
        ; Suggestions only: a local server can run what has been pulled onto
        ; it and nothing else, so its own list is the one that counts there.
        "ollama", [
            ["translategemma:12b", "TranslateGemma 12B – best translation "
                . "quality for its size (12 GB RAM)"],
            ["translategemma:4b", "TranslateGemma 4B – lightweight (6 GB RAM)"],
            ["qwen3:14b", "Qwen 3 14B – general-purpose, 100+ languages "
                . "(10 GB RAM)"],
            ["aya-expanse:8b", "Aya Expanse 8B – strong Dutch (8 GB RAM)"]
        ]
    )
    return lists.Has(id) ? lists[id] : []
}

OpenProviderSettings(*) {
    global PR_Gui

    if (PR_Gui != "") {
        PR_Gui.Show()
        PR_OfferKeyNotice(PR_Gui)
        return
    }
    h := PR_Build()             ; first: it is what creates PR_Gui
    PR_Gui.Show("w700 h" h)
    PR_OfferKeyNotice(PR_Gui)
}

; What the import did or could not do (SK_PendingNotice) is said in a small
; window over the first Sidekick settings window the user opens: this one,
; the Library Editor, Text expansion, Hotkeys or About - or when they choose
; the line in the tray icon's menu (PR_TrayInit). Never at start-up,
; never over the windows one works in (the backtick window, the palette, the
; clipboard, an AI answer), and never over another program: only when the
; window just opened is the one in front. Seen is when the user closes it.
PR_OfferKeyNotice(owner) {
    global PR_Notice, PR_NoticeLink
    try {
        if (PR_Notice != "") {
            alive := false
            try alive := DllCall("IsWindow", "Ptr", PR_Notice.Hwnd)
            if alive
                return
            ; It went with the window it was over, unclosed: not seen yet.
            PR_Notice := "", PR_NoticeLink := ""
        }
        said := SK_PendingNotice()
        if (said = "" || !WinActive("ahk_id " owner.Hwnd))
            return
        PR_BuildKeyNotice(said, owner).Show("AutoSize")
    } catch Error as e {
        SK_Log("The notice about API keys could not be shown: " e.Message)
    }
}

; Builds the window without showing it, and returns the height it needs.
PR_Build() {
    global PR_Gui, PR_Rows, PR_Status, PR_ShowKeys
    global PR_Ollama, PR_Custom, PR_Region, PR_AutoAI, PR_RawMT, PR_AllModels

    PR_Gui := Gui("+Resize +MinSize700x520", "Supervertaler Sidekick — AI providers")
    PR_Gui.SetFont("s9", "Segoe UI")
    PR_Gui.OnEvent("Close", PR_Close)
    PR_Gui.OnEvent("Escape", PR_Close)

    ; One row, and what it has to say goes on the status line: the window
    ; is already close to the height of a laptop screen.
    PR_AddAIChoice()

    PR_Gui.Add("Text", "xm y36 w660",
               "Engines QuickTrans asks for a translation. Leave a model "
               "blank to use the provider's default.")

    ; Column widths, shared by the heading row and every engine row.
    cw := Map("name", 104, "key", 268, "model", 178, "btn", 62)
    y  := 60


    PR_Gui.SetFont("s9 Bold")
    PR_Gui.Add("Text", "xm y" y " w" cw["name"], "Engine")
    PR_Gui.Add("Text", "x+6 yp w" cw["key"], "API key")
    PR_Gui.Add("Text", "x+6 yp w" cw["model"], "Model")
    PR_Gui.SetFont("s9 Norm")
    y += 20

    PR_Rows := Map()
    group := ""

    for e in QT_Engines() {
        if (e["group"] != group) {
            group := e["group"]
            PR_Gui.SetFont("s9 Bold")
            PR_Gui.Add("Text", "xm y" (y + 4) " w300",
                       group = "mt" ? "Machine translation" : "AI models")
            PR_Gui.SetFont("s9 Norm")
            y += 24
        }
        PR_Rows[e["id"]] := PR_AddRow(e, y, cw)
        y += 29
        y := PR_AddNote(PR_Rows[e["id"]], y, cw)
    }

    ; ---- endpoints and other odds and ends -------------------------------
    y += 10
    PR_Gui.SetFont("s9 Bold")
    PR_Gui.Add("Text", "xm y" y " w300", "Endpoints")
    PR_Gui.SetFont("s9 Norm")
    y += 22

    ini := SettingsFile()

    PR_Gui.Add("Text", "xm y" (y + 4) " w" cw["name"], "Ollama")
    PR_Ollama := PR_Gui.Add("Edit", "x+6 y" y " w" (cw["key"] + cw["model"])
                                    . " h22",
                            AI_Ini(ini, "QuickTrans", "ollama_url", ""))
    PR_SetCue(PR_Ollama, "http://localhost:11434/v1")
    y += 26

    PR_Gui.Add("Text", "xm y" (y + 4) " w" cw["name"], "Custom")
    PR_Custom := PR_Gui.Add("Edit", "x+6 y" y " w" (cw["key"] + cw["model"])
                                    . " h22",
                            AI_Ini(ini, "QuickTrans", "custom_url", ""))
    PR_SetCue(PR_Custom, "OpenAI-compatible base URL, e.g. "
                       . "http://127.0.0.1:1234/v1")
    y += 26

    PR_Gui.Add("Text", "xm y" (y + 4) " w" cw["name"], "Azure region")
    PR_Region := PR_Gui.Add("Edit", "x+6 y" y " w" cw["key"] " h22",
                            AI_Ini(ini, "QuickTrans", "microsoft_region", ""))
    PR_SetCue(PR_Region, "global")
    y += 26

    PR_RawMT := PR_Gui.Add("CheckBox", "xm y" y " w520",
                           "Send the custom endpoint raw text only "
                           "(it is an MT proxy, not an LLM)")
    PR_RawMT.Value := (AI_Ini(ini, "QuickTrans", "custom_raw", "1") != "0")
    y += 30

    ; ---- behaviour --------------------------------------------------------
    PR_AutoAI := PR_Gui.Add("CheckBox", "xm y" y " w520",
                            "Ask the AI engines automatically "
                            "(otherwise they wait for Ctrl+Shift+Enter)")
    PR_AutoAI.Value := (AI_Ini(ini, "QuickTrans", "AutoFetchAI", "1") != "0")
    y += 30

    PR_ShowKeys := PR_Gui.Add("CheckBox", "xm y" y " w110", "Show keys")
    PR_ShowKeys.OnEvent("Click", (*) => PR_ToggleKeys())

    ; Where "Fetch all models" was: ticking it does exactly that, and then
    ; shows the result, which is all the button was ever for.
    PR_AllModels := PR_Gui.Add("CheckBox", "x+6 yp w140", "Show all models")
    PR_AllModels.OnEvent("Click", (*) => PR_OnShowAll())
    PR_Tip(PR_AllModels, "Ticked: each list also shows every model its "
                       . "provider has listed for your key. Unticked: only "
                       . "the few worth recommending.")
    PR_Gui.Add("Button", "x+80 yp-4 w90 h26 Default", "Save")
        .OnEvent("Click", (*) => PR_Save())
    PR_Gui.Add("Button", "x+6 yp w80 h26", "Close")
        .OnEvent("Click", (*) => PR_Close())

    ; Three lines: room for a sentence that names the locked key file.
    PR_Status := PR_Gui.Add("Text", "xm y+14 w660 r3",
                            "Each model list starts with the few worth "
                            "recommending. Models, or Show all models, adds "
                            "everything your key can use. Keys are saved on "
                            "this computer only, locked to your Windows "
                            "sign-in.")
    ; ... unless something is wrong with what AI menu actions use.
    said := AI_Ini(SettingsFile(), "AI", "Provider", "anthropic")
    id := PR_AIChosen()
    first := (said != "" && said != id)
        ? "settings.ini names a provider Sidekick doesn't know (" said
        . "), so AI menu actions use " AI_Providers()[id]["label"] "." : ""
    why := PR_AIKeyProblem(id)
    if (why != "")
        first .= (first = "" ? "" : " ") "AI menu actions can't use "
               . AI_Providers()[id]["label"] " yet. " why
    if (first != "")
        PR_Status.Value := first
    return y + 90
}

; The start-up import's notice (SK_Notice) in a small window of its own,
; whole and without scrolling: its heading in bold, every paragraph, the Help
; link under the advice when keys were moved out of a readable file, and OK.
; Built but not shown; PR_OfferKeyNotice shows it. Owned by the window it is
; shown over.
;
; The paragraphs are read-only edit boxes without a border, not text
; controls: a path longer than the window is wide is then wrapped, not cut
; off, and can be selected and copied.
PR_BuildKeyNotice(said, owner := "") {
    global PR_Notice, PR_NoticeLink, PR_NoticeSaid
    width := 460
    PR_NoticeSaid := said
    PR_Notice := Gui((owner = "" ? "" : "+Owner" owner.Hwnd " ") "-MinimizeBox -MaximizeBox", "Supervertaler Sidekick – API keys")
    PR_Notice.SetFont("s9", "Segoe UI")
    PR_Notice.MarginX := 16, PR_Notice.MarginY := 14
    PR_Notice.OnEvent("Close", PR_KeyNoticeDone)
    PR_Notice.OnEvent("Escape", PR_KeyNoticeDone)

    PR_Notice.Add("Text", "xm ym w" width " Hidden", "Xg").GetPos(, , , &lineHeight)
    at := "xm ym"
    if (said["heading"] != "") {
        PR_Notice.SetFont("s9 Bold")
        PR_Notice.Add("Text", at " w" width, said["heading"])
        PR_Notice.SetFont("s9 Norm")
        at := "xm y+10"
    }
    ; A SysLink with no Click handler opens its address in the browser, and
    ; leaves this window open.
    PR_NoticeLink := ""
    for text in said["paragraphs"] {
        box := PR_Notice.Add("Edit", at " w" width " r1 Multi ReadOnly -E0x200 -VScroll -WantReturn -TabStop", text)
        SendMessage(0xD3, 3, 0, box)                                   ; EM_SETMARGINS: level with the heading and the link
        box.Move(, , , SendMessage(0xBA, 0, 0, box) * lineHeight)      ; EM_GETLINECOUNT
        box.GetPos(, &by, , &bh)
        at := "xm y" (by + bh + 10)
        if (said["link"] && A_Index = said["linkAfter"]) {
            PR_NoticeLink := PR_Notice.Add("Link", "xm y" (by + bh + 4) " w" width,
                '<a href="' SK_KeysMovedUrl '">' SK_KeysMovedLinkText '</a>')
            PR_NoticeLink.GetPos(, &ly, , &lh)
            at := "xm y" (ly + lh + 10)
        }
    }
    ok := PR_Notice.Add("Button", "x" (16 + width - 80) " " StrReplace(at, "xm ") " w80 h26 Default", "OK")
    ok.OnEvent("Click", PR_KeyNoticeDone)
    ok.Focus()
    return PR_Notice
}

; OK, Enter, Esc or the close box: the user has closed the notice, so it is
; not shown again, here or in another Supervertaler product.
PR_KeyNoticeDone(*) {
    global PR_Notice, PR_NoticeLink, PR_NoticeSaid
    if (PR_Notice = "")
        return
    try PR_Notice.Destroy()
    said := PR_NoticeSaid
    PR_Notice := "", PR_NoticeLink := "", PR_NoticeSaid := ""
    SK_NoticeSeen(said)
    PR_TrayRefresh()
}

; For someone who never opens a settings window: while a notice is waiting,
; the tray icon's menu starts with a line that opens it. Nothing is stored:
; the line is put there or taken away to match SK_PendingNotice at start-up,
; when the notice is closed, and each time the tray icon is right-clicked
; (so a notice another Supervertaler product has shown, or has just left, is
; accounted for before the menu opens). No balloon, nothing unasked.
PR_TrayInit() {
    PR_TrayRefresh()
    OnMessage(0x404, PR_TrayClicked)                    ; AHK_NOTIFYICON
}

PR_TrayClicked(wParam, lParam, *) {
    if (lParam = 0x204)                                 ; WM_RBUTTONDOWN: the menu opens on button up
        PR_TrayRefresh()
}

PR_TrayRefresh() {
    global PR_TrayLine
    try {
        said := SK_PendingNotice()
        want := (said = "") ? "" : said["moved"] ? PR_TRAY_MOVED : PR_TRAY_PROBLEM
        if (want = PR_TrayLine)
            return
        if (PR_TrayLine != "") {
            try A_TrayMenu.Delete(PR_TrayLine)
            PR_TrayLine := ""
        }
        if (want != "") {
            A_TrayMenu.Insert("1&", want, PR_TrayShow)
            PR_TrayLine := want
        }
    } catch Error as e {
        SK_Log("The tray menu's line about API keys could not be updated: " e.Message)
    }
}

; The user chose the line: the notice window, on its own. Seen is when they
; close it, as everywhere.
PR_TrayShow(*) {
    global PR_Notice, PR_NoticeLink
    try {
        if (PR_Notice != "") {
            alive := false
            try alive := DllCall("IsWindow", "Ptr", PR_Notice.Hwnd)
            if alive {
                PR_Notice.Show()
                return
            }
            PR_Notice := "", PR_NoticeLink := ""
        }
        said := SK_PendingNotice()
        if (said = "") {
            PR_TrayRefresh()                            ; shown elsewhere meanwhile
            return
        }
        PR_BuildKeyNotice(said).Show("AutoSize")
    } catch Error as e {
        SK_Log("The notice about API keys could not be shown: " e.Message)
    }
}

; ---------------------------------------------------------------------------
; "AI menu actions use:" - which provider and model answer the AI prompts on
; the menu. Shows what is in effect: settings.ini's provider, or Claude when
; it names one Sidekick doesn't know, and its model as written there, blank
; or typed by hand. A menu entry that names its own still keeps it.
PR_AddAIChoice() {
    global PR_Gui, PR_AIUse, PR_AIModel, PR_AIIds

    current := AI_ConfiguredProvider()
    PR_AIIds := PR_AIChoices(current)
    labels := []
    for id in PR_AIIds
        labels.Push(AI_Providers()[id]["label"])

    PR_Gui.SetFont("s9 Bold")
    PR_Gui.Add("Text", "xm ym+4", "AI menu actions use:")
    PR_Gui.SetFont("s9 Norm")
    PR_AIUse := PR_Gui.Add("DropDownList", "x+8 ym w160", labels)
    for i, id in PR_AIIds {
        if (id = current)
            PR_AIUse.Choose(i)
    }
    PR_AIUse.OnEvent("Change", (*) => PR_OnAIProvider())

    PR_AIModel := PR_Gui.Add("ComboBox", "x+6 ym w210")
    PR_FillAIModels()
    PR_AIModel.Text := Trim(AI_Ini(SettingsFile(), "AI", "Model", ""))
    PR_AIModel.OnEvent("Change", (*) => PR_Describe(PR_AIChosen(), PR_AIModel))
    PR_ShowDefault()
}

; The providers on offer: the ones that answer with a key. Ollama and the
; custom endpoint usually have none, and AI actions send nothing without one
; (AI_Start), so they are left out - unless settings.ini already names one,
; which is then shown as it is.
PR_AIChoices(current) {
    ids := ["anthropic", "openai", "gemini", "mistral", "deepseek", "openrouter"]
    for id in ids {
        if (id = current)
            return ids
    }
    ids.Push(current)
    return ids
}

PR_AIChosen() {
    global PR_AIUse, PR_AIIds
    return PR_AIIds[PR_AIUse.Value]
}

; Another provider's model would mean nothing to this one, so the box starts
; blank - that provider's default - with that provider's list.
PR_OnAIProvider() {
    global PR_AIModel, PR_Status
    PR_AIModel.Text := ""
    PR_FillAIModels()
    PR_ShowDefault()
    id := PR_AIChosen()
    label := AI_Providers()[id]["label"]
    why := PR_AIKeyProblem(id)
    PR_Status.Value := (why != "")
        ? "AI menu actions can't use " label " yet. " why
        : "Click Save to use " label " for AI menu actions."
}

; Blank means the provider's default, and the empty box says which that is.
; CB_SETCUEBANNER is 0x1703.
PR_ShowDefault() {
    global PR_AIModel
    PR_DefaultCue(PR_AIModel, AI_Providers()[PR_AIChosen()]["default_model"])
}

; The grey "default: ..." an empty model box shows.
PR_DefaultCue(box, model) {
    try SendMessage(0x1703, 0, StrPtr(model = "" ? "" : "default: " model), box)
}

; Why AI menu actions could not use a provider, going by the window as it
; stands - a key pasted but not yet saved counts; "" when they could. Asks
; what AI_Config would: a key, or else the note that the stored one can't be
; read here (M1), or else ChatGptAPI.ini's old OpenAI key.
PR_AIKeyProblem(id) {
    global PR_Rows
    row := PR_Rows.Has(id) ? PR_Rows[id] : Map()
    if (Trim(PR_KeyValue(row)) != "")
        return ""
    if (GetKey(row, "note", "") != "")
        return row["note"]
    if (AI_LegacyKey(id) != "")
        return ""
    return "There is no " SK_Name(id) " key – paste one into the "
         . (row.Has("on") ? row["on"].Text : AI_Providers()[id]["label"])
         . " row below."
}

; [AI] Provider and Model, written when the choice has changed. A switch to a
; provider with no key AI menu actions can use is not saved: every action
; would only stop and say so, so the provider that works now is kept. (A new
; model for the same provider changes nothing about its key.) Returns what to
; add to the status line.
PR_SaveAIChoice(ini) {
    global PR_AIModel
    id := PR_AIChosen()
    model := Trim(PR_AIModel.Text)
    if (id == AI_Ini(ini, "AI", "Provider", "anthropic")
        && model == AI_Ini(ini, "AI", "Model", ""))
        return ""

    p := AI_Providers()[id]
    now := AI_ConfiguredProvider()
    why := PR_AIKeyProblem(id)
    if (why != "" && id != now)
        return " AI menu actions still use " AI_Providers()[now]["label"]
             . ", not " p["label"] ". " why

    ; Model first: choosing a provider blanks the model, so if the second
    ; write fails, the old provider is left with its own default rather than
    ; another provider's model.
    IniWrite(model, ini, "AI", "Model")
    IniWrite(id, ini, "AI", "Provider")
    return " AI menu actions now use " p["label"] ", "
         . (model != "" ? model : "its default model, " p["default_model"]) "."
         . (why != "" ? " " why : "")
}

; One engine's row. Returns the Map of its controls, which also records what
; kind of row it is: whether it has a key field decides how it is read back.
PR_AddRow(e, y, cw) {
    global PR_Gui

    id  := e["id"]
    row := Map()

    row["on"] := PR_Gui.Add("CheckBox", "xm y" (y + 4) " w" cw["name"],
                            e["label"])
    row["on"].Value := (QT_Setting(id, QT_EngineDefault(e)) != "0") ? 1 : 0

    providers := AI_Providers()
    isAI := providers.Has(id)
    ; The keyless engines: MyMemory asks nothing of anyone, Ollama and the
    ; custom endpoint are identified by their URL instead.
    needsKey := (e["key"] != "") || (isAI && providers[id]["needs_key"])

    ; Every Edit gets an explicit height. Left to itself AutoHotkey gives an
    ; Edit three rows, and a column of them then overlaps the rows below —
    ; which, with a masked and an unmasked field stacked, put keys on screen
    ; in plain text.
    if (id = "mymemory") {
        PR_Gui.Add("Text", "x+6 y" (y + 4) " w" cw["key"] " cGray",
                   "free, no key needed")
    } else {
        ; The locked key file, else a plain copy not yet imported.
        found := SK_Find(id)
        key := (found["status"] = "present") ? found["key"] : ""
        ; A key stored but not unlockable here gets M1 under its box
        ; (PR_AddNote), and its empty box is not a removal (PR_Save).
        row["note"] := SK_Note(found, id)
        row["was"] := key                    ; PR_Save saves only a changed key
        ; Two fields, one masked and one not; the checkbox swaps them.
        row["masked"] := PR_Gui.Add("Edit", "x+6 y" y " w" cw["key"]
                                          . " h22 Password", key)
        row["plain"]  := PR_Gui.Add("Edit", "xp yp w" cw["key"] " h22", key)
        row["plain"].Visible := false
        if (row["note"] != "") {
            PR_SetCue(row["masked"], "can't be read – paste it again")
            PR_SetCue(row["plain"], "can't be read – paste it again")
        } else if !needsKey
            PR_SetCue(row["masked"], "optional")
    }

    if (isAI) {
        row["model"] := PR_Gui.Add("ComboBox", "x+6 y" (y - 1) " w"
                                             . cw["model"])
        row["model"].Add(PR_Ids(PR_ShortList(id)))
        row["model"].Text := Trim(QT_Setting(id "_model", ""))
        row["model"].OnEvent("Change", PR_MakeDescribe(id))
        row["default"] := providers[id]["default_model"]
        PR_DefaultCue(row["model"], row["default"])
        btn := PR_Gui.Add("Button", "x+4 y" (y - 1) " w" cw["btn"] " h23", "Models")
        btn.OnEvent("Click", PR_MakeFetch(id))
        PR_Tip(btn, "Ask " providers[id]["label"] " which models this key "
                  . "can use, and add them to the list. Untick Show all "
                  . "models to see only the recommended ones again.")
    }

    return row
}

; A row's note (M1), under its key box and as wide as the key and model
; columns, wrapped to as many lines as it takes. Returns where the next row
; goes.
PR_AddNote(row, y, cw) {
    global PR_Gui
    if (!row.Has("note") || row["note"] = "")
        return y
    note := PR_Gui.Add("Text", "xm+" (cw["name"] + 6) " y" (y - 5) " w"
                             . (cw["key"] + cw["model"] + cw["btn"] + 10) " "
                             . PR_NoteColour, row["note"])
    row["noteCtl"] := note
    note.GetPos(, , , &h)
    return y + h + 2
}

; A tooltip on a control: Windows' own, which the control's window owns, so
; it goes when the window does and there is nothing here to keep or free.
; Returns the tooltip's window, or 0 - a tooltip that could not be made is
; not worth an error.
PR_Tip(ctrl, text) {
    try {
        ; WS_POPUP, TTS_ALWAYSTIP, TTS_NOPREFIX.
        tip := DllCall("CreateWindowEx", "UInt", 0, "Str", "tooltips_class32",
                       "Ptr", 0, "UInt", 0x80000003, "Int", 0, "Int", 0,
                       "Int", 0, "Int", 0, "Ptr", ctrl.Gui.Hwnd, "Ptr", 0,
                       "Ptr", 0, "Ptr", 0, "Ptr")
        if !tip
            return 0
        ; TOOLINFOW: size, flags, owner, id (the control), rect, instance, text.
        info := Buffer(A_PtrSize = 8 ? 72 : 48, 0)
        NumPut("UInt", info.Size, "UInt", 0x11, info)          ; TTF_IDISHWND | TTF_SUBCLASS
        NumPut("Ptr", ctrl.Gui.Hwnd, "Ptr", ctrl.Hwnd, info, 8)
        NumPut("Ptr", StrPtr(text), info, A_PtrSize = 8 ? 48 : 36)
        SendMessage(0x418, 0, 320, tip)                        ; TTM_SETMAXTIPWIDTH: wraps
        if !SendMessage(0x432, 0, info.Ptr, tip) {             ; TTM_ADDTOOLW
            DllCall("DestroyWindow", "Ptr", tip)
            return 0
        }
        return tip
    } catch
        return 0
}

; Grey placeholder text inside an empty field. EM_SETCUEBANNER is 0x1501.
PR_SetCue(ctrl, text) {
    try SendMessage(0x1501, 1, StrPtr(text), ctrl)
}

; ---------------------------------------------------------------------------
PR_ToggleKeys() {
    global PR_Rows, PR_ShowKeys
    show := PR_ShowKeys.Value

    for id, row in PR_Rows {
        if !row.Has("masked")
            continue
        ; Carry whatever was typed across to the field about to be shown.
        if (show) {
            row["plain"].Value := row["masked"].Value
            row["masked"].Visible := false
            row["plain"].Visible := true
        } else {
            row["masked"].Value := row["plain"].Value
            row["plain"].Visible := false
            row["masked"].Visible := true
        }
    }
}

; Whichever of the two key fields is currently in use.
PR_KeyValue(row) {
    global PR_ShowKeys
    if !row.Has("masked")
        return ""
    return PR_ShowKeys.Value ? row["plain"].Value : row["masked"].Value
}

; ---------------------------------------------------------------------------
PR_MakeFetch(id) {
    return (*) => PR_Fetch(id)
}

; The Models button: ask, and show the answer — so it ticks Show all models
; when there is anything beyond the short list, as the Trados plugin's Fetch
; list does. Ticking it in code raises no Click, so this asks one provider,
; not all of them.
PR_Fetch(id) {
    global PR_Rows, PR_Status, PR_AllModels

    row := PR_Rows[id]
    if !row.Has("model")
        return

    ; Ask against whatever is typed in the boxes right now, not what is saved,
    ; so a freshly pasted key or endpoint can be tried before committing.
    PR_ApplyEndpoints()

    p := AI_Providers()[id]
    why := PR_CannotAsk(id)
    if (why != "") {
        PR_Status.Value := why
        return
    }

    PR_Status.Value := "Asking " p["label"] " what it has…"
    r := PR_Ask(id)
    if !r["ok"] {
        PR_Status.Value := p["label"] ": " r["error"]
        return
    }

    extra := PR_ExtraCount(id)
    if (extra > 0 && !PR_AllModels.Value) {
        PR_AllModels.Value := 1
        PR_FillAll()
    } else {
        PR_FillModels(id)
        PR_FillAIModels()
    }

    PR_Status.Value := p["label"] ": " r["models"].Length " models"
        . (extra > 0 ? ", " extra " beyond the short list – shown with Show "
                     . "all models ticked."
                     : ", none beyond the short list.")
        . " Blank uses the default"
        . (row["default"] != "" ? " (" row["default"] ")" : "") "."
}

; Why a row cannot be asked yet, in words; "" when it can.
PR_CannotAsk(id) {
    global PR_Rows
    p := AI_Providers()[id]
    ; An empty box over a key that can't be read here: asking without it
    ; would send no key in place of one that is there.
    if (Trim(PR_KeyValue(PR_Rows[id])) = "" && GetKey(PR_Rows[id], "note", "") != "")
        return PR_Rows[id]["note"]
    if (p["needs_key"] && Trim(PR_KeyValue(PR_Rows[id])) = "")
        return "Enter a key for " p["label"] " first."
    if (p["base"] = "")
        return p["label"] " has no endpoint set."
    return ""
}

; Ask one provider and remember the answer for as long as the window is open.
; Not longer: a list kept across visits would be a list that has gone stale,
; and asking again is one click.
PR_Ask(id) {
    global PR_Rows, PR_Fetched
    r := PR_FetchWithKey(id, Trim(PR_KeyValue(PR_Rows[id])))
    if r["ok"]
        PR_Fetched[id] := r["models"]
    return r
}

; Fill one row's list.
PR_FillModels(id) {
    global PR_Rows
    row := PR_Rows[id]
    if row.Has("model")
        PR_SetItems(row["model"], PR_ModelItems(id))
}

; The model box of AI menu actions gets the same list as its provider's row.
PR_FillAIModels() {
    global PR_AIModel
    if (PR_AIModel != "")
        PR_SetItems(PR_AIModel, PR_ModelItems(PR_AIChosen()))
}

; Replace a model box's list without losing what was typed in it. Not
; redrawn meanwhile, which halves the time: Windows takes about a quarter of
; a millisecond per entry even so, so OpenRouter's few hundred cost a tenth
; of a second a box.
PR_SetItems(box, items) {
    keep := box.Text
    box.Opt("-Redraw")
    try {
        box.Delete()
        if (items.Length > 0)
            box.Add(items)
        box.Text := keep
    } finally
        box.Opt("+Redraw")
}

; A provider's model list: the short list, then — when Show all models is
; ticked and the provider has been asked — whatever else it listed, without
; repeating a model the short list already has.
PR_ModelItems(id) {
    global PR_Fetched, PR_AllModels

    items := PR_Ids(PR_ShortList(id))
    if (PR_AllModels != "" && PR_AllModels.Value && PR_Fetched.Has(id)) {
        seen := Map()
        seen.CaseSense := false
        for m in items
            seen[m] := true
        for m in PR_Fetched[id] {
            if !seen.Has(m) {
                seen[m] := true
                items.Push(m)
            }
        }
    }
    return items
}

PR_FillAll() {
    global PR_Rows
    for id, row in PR_Rows
        PR_FillModels(id)
    PR_FillAIModels()
}

; How many of what a provider listed are not on the short list.
PR_ExtraCount(id) {
    global PR_Fetched
    if !PR_Fetched.Has(id)
        return 0
    short := Map()
    short.CaseSense := false
    for m in PR_Ids(PR_ShortList(id))
        short[m] := true
    n := 0
    for m in PR_Fetched[id] {
        if !short.Has(m)
            n++
    }
    return n
}

PR_Ids(list) {
    out := []
    for m in list
        out.Push(m[1])
    return out
}

; The verdict for a short-list model, on the status line as it is picked.
; Typing fires this too, so a name that is not on the list says nothing.
PR_MakeDescribe(id) {
    return (*) => PR_Describe(id)
}

; box is the row's own model box unless another is given (AI menu actions').
PR_Describe(id, box := "") {
    global PR_Rows, PR_Status
    text := Trim((box != "" ? box : PR_Rows[id]["model"]).Text)
    for m in PR_ShortList(id) {
        if (m[1] = text) {
            PR_Status.Value := m[2]
            return
        }
    }
}

; QT_FetchModels reads the saved key; this variant is handed one, so the
; window can test a key that has not been saved yet.
PR_FetchWithKey(id, key) {
    out := Map("ok", false, "models", [], "error", "")

    url := QT_ModelEndpoint(id)
    if (url = "") {
        out["error"] := "no model list"
        return out
    }

    p := AI_Providers()[id]
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(10000, 10000, 10000, 25000)
        req.Open("GET", url, true)
        if (key != "")
            req.SetRequestHeader(p["auth_header"], p["auth_prefix"] key)
        if (p["version_header"] != "")
            req.SetRequestHeader(p["version_header"], p["version_value"])
        req.Send()
        req.WaitForResponse(25)
        if (req.Status != 200) {
            out["error"] := QT_StatusText(req.Status)
            return out
        }
        raw := AI_ResponseText(req)
        data := Jxon_Load(&raw)
    } catch Error as err {
        ; One line, in words: Show all models reports several engines on the
        ; one status line, and WinHttp's own wording runs to three.
        out["error"] := QT_ErrorText(err)
        return out
    }

    ids := []
    try {
        if (id = "gemini") {
            for m in data["models"] {
                name := StrReplace(m["name"], "models/", "")
                usable := !m.Has("supportedGenerationMethods")
                if !usable {
                    for meth in m["supportedGenerationMethods"] {
                        if (meth = "generateContent")
                            usable := true
                    }
                }
                if usable
                    ids.Push(name)
            }
        } else {
            for m in data["data"] {
                mid := m["id"]
                ; OpenAI lists embeddings, audio and image models too; only
                ; the chat families are any use here.
                if (id = "openai" && !RegExMatch(mid, "^(gpt|o[0-9]|chatgpt)"))
                    continue
                ids.Push(mid)
            }
        }
    } catch Error as err {
        out["error"] := "unexpected reply"
        return out
    }

    out["ok"] := true
    out["models"] := ids
    return out
}

; Show all models. Ticking it asks every engine that can be asked and has not
; been this visit — which is what "Fetch all models" used to do — and then
; shows the lot; unticking it goes back to the short lists. One question at a
; time and each waits for its answer, so a provider that does not answer
; holds the window for up to its 25-second timeout. Engines with no key or no
; endpoint are left out rather than reported as failures.
PR_OnShowAll() {
    global PR_Rows, PR_Status, PR_AllModels, PR_Fetched

    if !PR_AllModels.Value {
        PR_FillAll()
        PR_Status.Value := "Showing the short lists: the few models worth "
                         . "recommending for each engine."
        return
    }

    PR_ApplyEndpoints()
    failed := ""
    for id, row in PR_Rows {
        if !row.Has("model") || PR_Fetched.Has(id) || PR_CannotAsk(id) != ""
            continue
        p := AI_Providers()[id]
        PR_Status.Value := "Asking " p["label"] " what it has…"
        r := PR_Ask(id)
        if !r["ok"]
            failed .= (failed = "" ? "" : "; ") p["label"] ": " r["error"]
    }
    PR_FillAll()

    if (PR_Fetched.Count = 0 && failed = "")
        PR_Status.Value := "No keys entered yet, so there is nothing more "
                         . "to list."
    else
        PR_Status.Value := "Showing every model each engine listed"
                         . (failed != "" ? ", except — " failed : ".")
}

; ---------------------------------------------------------------------------
; The endpoint fields feed AI_Providers(), so write them out and drop the
; cache before anything reads a provider's URL back.
PR_ApplyEndpoints() {
    global PR_Ollama, PR_Custom, PR_Region

    ini := SettingsFile()
    try {
        IniWrite(Trim(PR_Ollama.Value), ini, "QuickTrans", "ollama_url")
        IniWrite(Trim(PR_Custom.Value), ini, "QuickTrans", "custom_url")
        IniWrite(Trim(PR_Region.Value), ini, "QuickTrans", "microsoft_region")
    }
    AI_ProvidersReload()
}

PR_Save() {
    global PR_Rows, PR_Status, PR_AutoAI, PR_RawMT

    ini := SettingsFile()
    notSaved := [], notSavedFirst := [], keyNote := ""

    try {
        PR_ApplyEndpoints()
        IniWrite(PR_AutoAI.Value ? "1" : "0", ini, "QuickTrans", "AutoFetchAI")
        IniWrite(PR_RawMT.Value ? "1" : "0", ini, "QuickTrans", "custom_raw")

        for id, row in PR_Rows {
            IniWrite(row["on"].Value ? "1" : "0", ini, "QuickTrans", id)
            ; Only a key changed in this window is saved: the others are
            ; where they were, and a save that cannot reach the key file
            ; then waits for it once, not once per provider. That also means
            ; a box left empty over a key that can't be read here (M1) is not
            ; a removal: that key was never shown, so every copy of it stays
            ; until a new one is pasted.
            if (row.Has("masked")
                && !(Trim(PR_KeyValue(row)) == Trim(row["was"]))) {
                ; To the locked key file the Supervertaler plugins read too,
                ; so a key pasted here is a key pasted everywhere - and
                ; nowhere else: settings.ini no longer holds keys.
                if SK_KeySet(id, PR_KeyValue(row)) {
                    row["was"] := PR_KeyValue(row)
                    if (row["note"] != "") {          ; replaced: M1 no longer applies
                        row["note"] := ""
                        try row["noteCtl"].Visible := false
                    }
                } else
                    ; A key was in use before only if one was shown here.
                    (Trim(row["was"]) != "" ? notSaved : notSavedFirst).Push(SK_Name(SK_Id(id)))
            }
            if row.Has("model")
                IniWrite(Trim(row["model"].Text), ini, "QuickTrans",
                         id "_model")
        }
        ; After the keys, so that a key pasted for it this visit counts.
        aiSaid := PR_SaveAIChoice(ini)
    } catch Error as err {
        PR_Status.Value := "Could not save: " err.Message
        return
    }

    ; A key that could not be locked is not saved, and is said not to be.
    keyNote := SK_NotSaved(notSaved, notSavedFirst)
    if (keyNote != "")
        keyNote .= " Try again in a moment. Everything else is saved. "

    active := QT_ActiveEngines().Length
    PR_Status.Value := (keyNote != "" ? keyNote : "Saved. ")
                     . active " engine"
                     . (active = 1 ? "" : "s") " will be asked."
                     . aiSaid
}

PR_Close(*) {
    global PR_Gui, PR_Rows, PR_AllModels, PR_Fetched
    global PR_AIUse, PR_AIModel, PR_AIIds
    try PR_Gui.Destroy()
    PR_Gui := ""
    PR_Rows := Map()
    PR_AllModels := ""
    PR_Fetched := Map()
    PR_AIUse := ""
    PR_AIModel := ""
    PR_AIIds := []
    return true
}
