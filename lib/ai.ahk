#Requires AutoHotkey v2.0
; ===========================================================================
; lib/ai.ahk — provider-agnostic AI requests.
;
; Replaces the old OpenAI-only ProcessRequest(). Two things changed:
;
;   * The provider is configuration, not code. Claude is the default; OpenAI
;     still works. Adding another vendor means one entry in AI_Providers().
;
;   * Requests no longer block. The old code called WaitForResponse(), which
;     froze every hotkey in the script until the API replied — on a long
;     translation that meant a dead keyboard for half a minute. This opens the
;     request asynchronously and polls on a timer, so the app stays live.
;
; Prompts are data: see the "ai" entry kind in lib/menu_builder.ahk.
; ===========================================================================

global AI_Request     := ""      ; live COM object, "" when idle
global AI_Busy        := false
global AI_LastPrompt  := ""      ; for Retry
global AI_LastOptions := ""
global AI_Window      := ""
global AI_Output      := ""      ; the answer box, a rich edit control
global AI_Answer      := Map("raw", "", "text", "", "rtf", "",   ; what it shows
                             "parts", [], "answer", false)
global AI_Status      := ""
global AI_BtnRetry    := ""
global AI_BtnCopy     := ""
global AI_BtnInsert   := ""

; ---------------------------------------------------------------------------
; Providers.
;
; Each entry describes how to talk to one vendor. The request and response
; shapes differ enough between them that a fully generic JSON-path config
; would be harder to read than two small builder functions, so the shape
; lives in AI_BuildBody() / AI_ExtractText() keyed on the provider name.
; ---------------------------------------------------------------------------
global AI_ProviderCache := ""

; Every OpenAI-compatible service — Mistral, DeepSeek, OpenRouter, Ollama and
; whatever a user points the custom entry at — differs only in where it lives.
; One shape, several base URLs.
AI_OpenAIShaped(label, base, defaultModel, needsKey := true) {
    base := RTrim(Trim(base), "/")
    return Map(
        "label",          label,
        "base",           base,
        "url",            base "/chat/completions",
        "models_url",     base "/models",
        "auth_header",    "Authorization",
        "auth_prefix",    "Bearer ",
        "version_header", "",
        "version_value",  "",
        "default_model",  defaultModel,
        "needs_key",      needsKey
    )
}

AI_Providers() {
    global AI_ProviderCache
    if (AI_ProviderCache != "")
        return AI_ProviderCache

    ini := SettingsFile()

    ; Ollama and the custom entry are wherever the user put them. Ollama has
    ; a conventional home, so it gets a default; a custom endpoint does not,
    ; and stays switched off until someone fills one in.
    ollama := Trim(AI_Ini(ini, "QuickTrans", "ollama_url", ""))
    if (ollama = "")
        ollama := "http://localhost:11434/v1"
    custom := Trim(AI_Ini(ini, "QuickTrans", "custom_url", ""))

    providers := Map(
        "anthropic", Map(
            "label",        "Claude (Anthropic)",
            "base",         "https://api.anthropic.com/v1",
            "url",          "https://api.anthropic.com/v1/messages",
            "models_url",   "https://api.anthropic.com/v1/models",
            "auth_header",  "x-api-key",
            "auth_prefix",  "",
            "version_header", "anthropic-version",
            "version_value",  "2023-06-01",
            "default_model", "claude-sonnet-5-6",
            "needs_key",    true
        ),
        "openai", AI_OpenAIShaped("OpenAI",
                                  "https://api.openai.com/v1", "gpt-6.2-sol"),
        ; Gemini names the model in the URL rather than the body, so its entry
        ; carries a {model} placeholder that the caller fills in.
        "gemini", Map(
            "label",        "Gemini",
            "base",         "https://generativelanguage.googleapis.com/v1beta",
            "url",          "https://generativelanguage.googleapis.com/v1beta/"
                          . "models/{model}:generateContent",
            "models_url",   "https://generativelanguage.googleapis.com/v1beta/"
                          . "models",
            "auth_header",  "x-goog-api-key",
            "auth_prefix",  "",
            "version_header", "",
            "version_value",  "",
            "default_model", "gemini-3.8-flash",
            "needs_key",    true
        ),
        "mistral",    AI_OpenAIShaped("Mistral",
                                      "https://api.mistral.ai/v1",
                                      "mistral-small-latest"),
        "deepseek",   AI_OpenAIShaped("DeepSeek",
                                      "https://api.deepseek.com/v1",
                                      "deepseek-flash"),
        "openrouter", AI_OpenAIShaped("OpenRouter",
                                      "https://openrouter.ai/api/v1",
                                      "anthropic/claude-sonnet-5.6"),
        ; Local models need no key, so the endpoint is the only gate.
        "ollama",     AI_OpenAIShaped("Ollama (local)", ollama,
                                      "llama3.1", false),
        "custom",     AI_OpenAIShaped("Custom (OpenAI-compatible)", custom,
                                      "", false)
    )

    AI_ProviderCache := providers
    return providers
}

; Called after settings change, so a new endpoint takes effect without a
; reload.
AI_ProvidersReload() {
    global AI_ProviderCache
    AI_ProviderCache := ""
}

SettingsFile() {
    return A_ScriptDir "\settings.ini"
}

; ---------------------------------------------------------------------------
; Retired and withdrawn models.
;
; A model its provider has shut down, or now routes elsewhere, goes to the
; provider's named replacement, so a model saved long ago gets an answer
; instead of an error. The same table as Supervertaler for Trados's
; (LlmModels.RetiredModels in Plugin Core, 215, 17 Dec 2026); a copy, as the
; short list is, so change it when that one changes. Models that were only
; superseded and still answer are not here, nor is Gemini 3.5 Flash: Google
; routes it to 3.6 Flash, but the plugins send 3.5 a low thinking level that
; 3.6 has none of (core 5a1d7ed, Michael 17 Dec). A local Ollama or a custom
; endpoint names its models as it likes and is never touched.
;
; The free Qwen 3.8 27B that OpenRouter withdrew has no replacement: moving it
; to the paid route of the same model would cost money nobody agreed to
; (Michael, 17 Dec 2026). A request for it fails, saying to choose another.
; ---------------------------------------------------------------------------
AI_RetiredModels() {
    static m := 0
    if !IsObject(m) {
        m := Map()
        m.CaseSense := false
        m.Set(
            "gemini-2.5-pro", "gemini-3.8-flash",
            "gemini-2.5-flash", "gemini-3.5-flash-lite",
            "gemini-4-argon", "gemini-4-carbon",
            "gemini-3.7-flash", "gemini-3.8-flash",
            "gemini-3-flash-preview", "gemini-3.6-flash",
            "google/gemini-2.5-pro", "google/gemini-3.8-flash",
            "google/gemini-2.5-flash", "google/gemini-3.5-flash-lite",
            "google/gemini-4-argon", "google/gemini-4-carbon",
            "gpt-5", "gpt-6.2-sol",
            "gpt-5-mini", "gpt-6.1-terra",
            "o4-mini", "gpt-5.6-terra",
            "gpt-4.1", "gpt-6-luna",
            "gpt-4.1-mini", "gpt-6-luna",
            "gpt-4o", "gpt-6-luna",
            "gpt-4o-mini", "gpt-6-luna",
            "claude-sonnet-4-5", "claude-sonnet-5-6",
            "claude-sonnet-4-5-20250929", "claude-sonnet-5-6",
            "claude-opus-4-5", "claude-opus-5-6",
            "claude-opus-4-5-20251101", "claude-opus-5-6",
            "deepseek-v4-flash", "deepseek-flash",
            "mistral-large-latest", "mistral-large")
    }
    return m
}

; The model to send: the replacement of a retired one, else the model as given.
AI_CurrentModel(provider, model) {
    if (model = "" || provider = "ollama" || provider = "custom")
        return model
    r := AI_RetiredModels()
    t := Trim(model)
    return r.Has(t) ? r[t] : model
}

; Why a withdrawn model can't be used and what to do, or "" when it can.
AI_WithdrawnNotice(provider, model) {
    if (provider = "ollama" || provider = "custom")
        return ""
    if (Trim(model) = "qwen/qwen3.8-27b:free")
        return "OpenRouter has withdrawn the free Qwen 3.8 27B model "
             . "(qwen/qwen3.8-27b:free). It is no longer available: choose "
             . "another model under Settings, AI providers."
    return ""
}

; ---------------------------------------------------------------------------
; Configuration. Keys live in settings.ini, which is gitignored — they never
; enter the repository.
; ---------------------------------------------------------------------------
AI_Config() {
    cfg := Map()
    ini := SettingsFile()

    cfg["provider"]  := AI_ConfiguredProvider()
    cfg["model"]     := AI_Ini(ini, "AI", "Model", "")
    cfg["maxtokens"] := AI_Ini(ini, "AI", "MaxTokens", "16000")
    cfg["effort"]    := AI_Ini(ini, "AI", "Effort", "medium")

    providers := AI_Providers()
    if (cfg["model"] = "")
        cfg["model"] := providers[cfg["provider"]]["default_model"]

    ; The shared key file, then the locked one, then settings.ini. A key that
    ; is there but can't be unlocked on this computer comes back as "", with
    ; the sentence to show instead in keyproblem.
    cfg["key"] := SK_KeyFor(cfg["provider"], &problem)
    cfg["keyproblem"] := problem

    ; Fall back to the old ChatGptAPI.ini so an existing install keeps working
    ; without the user having to move their key by hand - but not past a key
    ; that can't be read: the old one would only be refused by the provider.
    if (cfg["key"] = "" && problem = "")
        cfg["key"] := AI_LegacyKey(cfg["provider"])

    return cfg
}

; Which provider AI actions use: settings.ini's, unless it names one Sidekick
; doesn't know, and then Claude. The providers window shows the same choice.
AI_ConfiguredProvider() {
    p := AI_Ini(SettingsFile(), "AI", "Provider", "anthropic")
    return AI_Providers().Has(p) ? p : "anthropic"
}

; The OpenAI key the old OpenAI-only script kept in ChatGptAPI.ini; "" for
; every other provider.
AI_LegacyKey(provider) {
    if (provider != "openai")
        return ""
    return AI_Ini(A_ScriptDir "\ChatGptAPI.ini", "ChatGptAPI", "API_Key", "")
}

AI_Ini(file, section, key, default) {
    try
        return IniRead(file, section, key, default)
    catch
        return default
}

; ---------------------------------------------------------------------------
; Public entry point. Called by "ai" menu entries.
;
; opts may carry: system, model, provider, maxtokens, effort, selection.
; ---------------------------------------------------------------------------
AI_Ask(promptText, opts := "") {
    global AI_Busy, AI_LastPrompt, AI_LastOptions

    if !(opts is Map)
        opts := Map()

    if (AI_Busy) {
        if (MsgBox("A request is already running.`n`nCancel it and start "
                   "this one?", "Supervertaler Sidekick AI", "YesNo Icon?") != "Yes")
            return
        AI_Abort()
    }

    ; Let the menu close and focus return to the underlying window before we
    ; send Ctrl+C, otherwise the copy lands on the menu instead of the text.
    Sleep(150)

    selection := ""
    if (GetKey(opts, "selection", "yes") != "no") {
        ; The palette captures the selection when it opens, since by the time
        ; the user has typed a query the focus has long since moved. It hands
        ; the text over in opts["text"] rather than making us copy again.
        selection := GetKey(opts, "text", "")
        if (selection = "")
            selection := SK_CopySelection(2)
        if (selection = "") {
            MsgBox("Select some text first.", "Supervertaler Sidekick AI", "Icon! T2")
            return
        }
    }

    full := promptText
    if (selection != "")
        full .= "`n`n" selection

    AI_LastPrompt  := full
    AI_LastOptions := opts

    AI_ShowWindow()
    AI_SetStatus("Thinking…")
    AI_ShowAnswer("")
    AI_EnableButtons(false)
    AI_Start(full, opts)
}

AI_Retry(*) {
    global AI_LastPrompt, AI_LastOptions
    if (AI_LastPrompt = "")
        return
    AI_SetStatus("Retrying…")
    AI_ShowAnswer("")
    AI_EnableButtons(false)
    AI_Start(AI_LastPrompt, AI_LastOptions)
}

; ---------------------------------------------------------------------------
AI_Start(promptText, opts) {
    global AI_Request, AI_Busy

    cfg := AI_Config()

    provider := GetKey(opts, "provider", cfg["provider"])
    providers := AI_Providers()
    if !providers.Has(provider)
        provider := cfg["provider"]
    p := providers[provider]

    model := GetKey(opts, "model", "")
    if (model = "")
        model := (provider = cfg["provider"]) ? cfg["model"] : p["default_model"]
    model := AI_CurrentModel(provider, model)
    withdrawn := AI_WithdrawnNotice(provider, model)
    if (withdrawn != "") {
        AI_Fail(withdrawn)
        return
    }

    key := cfg["key"]
    problem := cfg["keyproblem"]
    if (provider != cfg["provider"])
        key := SK_KeyFor(provider, &problem)

    ; Never a request without a key - least of all in place of one that is
    ; stored but can't be read on this computer (problem says so).
    if (key = "") {
        AI_Fail(problem != "" ? problem
              : "No API key for " p["label"] ".`n`n"
              . "Add one to settings.ini:`n`n"
              . "[Keys]`n" provider "=your-key-here")
        return
    }

    body := AI_BuildBody(provider, model, promptText, AI_SendOptions(opts), cfg)

    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(30000, 30000, 30000, 180000)
        ; Gemini puts the model in the path; the others carry it in the body.
        req.Open("POST", StrReplace(p["url"], "{model}", model), true)          ; true = asynchronous
        req.SetRequestHeader("Content-Type", "application/json; charset=utf-8")
        req.SetRequestHeader(p["auth_header"], p["auth_prefix"] key)
        if (p["version_header"] != "")
            req.SetRequestHeader(p["version_header"], p["version_value"])
        req.Send(body)
    } catch Error as err {
        AI_Fail("Could not send the request:`n`n" err.Message)
        return
    }

    AI_Request := req
    AI_Busy := true
    SetTimer(AI_Poll, 120)
}

; ---------------------------------------------------------------------------
; What every menu action is told besides its own prompt: to mark the text
; that is meant to be pasted, so that Insert types that and not the "Here is
; a cleaned-up version:" around it, and so that each alternative gets a key.
; ---------------------------------------------------------------------------
AI_InsertNote() {
    return "Your reply is shown in a small window, from which the user pastes "
         . "text back into the document they are working on. Put each piece "
         . "of text that is meant to be pasted - the corrected, rewritten or "
         . "translated text itself, and each alternative version when you "
         . "offer several - between <insert> and </insert>, the best one "
         . "first. Inside the tags goes only the text to paste: no quotation "
         . "marks around it, no label, no comment. When nothing in the reply "
         . "is meant to be pasted - an explanation, an answer to a question - "
         . "use no tags."
}

; The options a request is built from: the entry's own, with the note above
; added to its system prompt. A copy - Retry sends the entry's options again,
; and must not find the note already in them.
AI_SendOptions(opts) {
    out := (opts is Map) ? opts.Clone() : Map()
    system := GetKey(out, "system", "")
    out["system"] := (system = "" ? "" : system "`n`n") AI_InsertNote()
    return out
}

; The <insert> tags taken out of an answer. A Map with:
;   "clean"  the answer without the tags - what Copy hands on
;   "shown"  the same with [1], [2] ... before each marked piece
;   "parts"  the marked pieces as plain text, at most nine: one per digit key
; A tag without its partner is dropped and marks nothing. Found with InStr,
; not a regular expression: an answer can be long, and this stays one pass.
AI_Parts(md) {
    static open := "<insert>", close := "</insert>"
    parts := [], clean := "", shown := "", pos := 1
    while (parts.Length < 9 && (from := InStr(md, open, false, pos))) {
        to := InStr(md, close, false, from + StrLen(open))
        if !to
            break
        before := AI_DropTags(SubStr(md, pos, from - pos))
        inner := Trim(AI_DropTags(SubStr(md, from + StrLen(open), to - from - StrLen(open))), " `t`r`n")
        plain := (inner = "") ? "" : Trim(MD_Render(inner)["text"], " `t`r`n")
        clean .= before inner
        shown .= before
        if (plain != "") {
            parts.Push(plain)
            shown .= "**[" parts.Length "]**" (InStr(inner, "`n") ? "`n" : " ")
        }
        shown .= inner
        pos := to + StrLen(close)
    }
    rest := AI_DropTags(SubStr(md, pos))
    return Map("clean", clean rest, "shown", shown rest, "parts", parts)
}

AI_DropTags(s) {
    return StrReplace(StrReplace(s, "</insert>", "", false), "<insert>", "", false)
}

; ---------------------------------------------------------------------------
; Poll the in-flight request. This is what keeps the script responsive: the
; timer returns immediately if the reply has not arrived yet, so every other
; hotkey keeps working while Claude thinks.
; ---------------------------------------------------------------------------
AI_Poll() {
    global AI_Request

    if (AI_Request = "") {
        SetTimer(AI_Poll, 0)
        return
    }

    done := false
    try {
        done := AI_Request.WaitForResponse(0)
    } catch Error as err {
        SetTimer(AI_Poll, 0)
        AI_Cleanup()
        AI_Fail("The request failed:`n`n" err.Message)
        return
    }

    if !done
        return

    SetTimer(AI_Poll, 0)
    AI_Finish()
}

AI_Finish() {
    global AI_Request

    req := AI_Request
    if (req = "")
        return

    try {
        status := req.Status
        raw    := AI_ResponseText(req)
    } catch Error as err {
        AI_Cleanup()
        AI_Fail("Could not read the reply:`n`n" err.Message)
        return
    }

    AI_Cleanup()

    if (status != 200) {
        AI_Fail("The API returned status " status ".`n`n" raw)
        return
    }

    provider := AI_ActiveProvider()
    text := AI_ExtractText(provider, raw)

    if (Trim(text, " `t`r`n") = "") {
        AI_Fail("The reply contained no text.`n`n" raw)
        return
    }

    AI_ShowAnswer(text, true)
    AI_SetStatus(AI_DoneStatus())
    AI_EnableButtons(true)
    try AI_Window.Flash()
}

; "Done.", and which keys insert what.
AI_DoneStatus() {
    global AI_Answer
    n := AI_Answer["parts"].Length
    if (n = 0)
        return "Done.  Enter inserts the whole answer."
    if (n = 1)
        return "Done.  Enter or 1 inserts the marked text."
    return "Done.  Enter inserts [1]; 1–" n " insert that one."
}

AI_ActiveProvider() {
    global AI_LastOptions
    cfg := AI_Config()
    p := GetKey(AI_LastOptions, "provider", cfg["provider"])
    return AI_Providers().Has(p) ? p : cfg["provider"]
}

; ---------------------------------------------------------------------------
; Request bodies.
; ---------------------------------------------------------------------------
AI_BuildBody(provider, model, promptText, opts, cfg) {
    system := GetKey(opts, "system", "")
    maxTokens := GetKey(opts, "maxtokens", cfg["maxtokens"]) + 0

    if (provider = "anthropic") {
        payload := Map()
        payload["model"] := model
        payload["max_tokens"] := maxTokens
        if (system != "")
            payload["system"] := system
        payload["messages"] := [Map("role", "user", "content", promptText)]

        effort := GetKey(opts, "effort", cfg["effort"])
        if (effort != "")
            payload["output_config"] := Map("effort", effort)

        return Jxon_Dump(payload)
    }

    if (provider = "gemini") {
        parts := []
        if (system != "")
            parts.Push(Map("text", system))
        parts.Push(Map("text", promptText))
        payload := Map()
        payload["contents"] := [Map("parts", parts)]
        payload["generationConfig"] := Map("maxOutputTokens", maxTokens)
        return Jxon_Dump(payload)
    }

    ; OpenAI-shaped: the system prompt is a message, not a field.
    messages := []
    if (system != "")
        messages.Push(Map("role", "system", "content", system))
    messages.Push(Map("role", "user", "content", promptText))

    payload := Map()
    payload["model"] := model
    payload["messages"] := messages
    return Jxon_Dump(payload)
}

; ---------------------------------------------------------------------------
; Response parsing.
; ---------------------------------------------------------------------------
AI_ExtractText(provider, raw) {
    try {
        data := Jxon_Load(&raw)
    } catch {
        return ""
    }

    if (provider = "anthropic") {
        ; content is an array of blocks; take the text ones and join them.
        if !(data is Map) || !data.Has("content")
            return ""
        out := ""
        for block in data["content"] {
            if (block is Map && GetKey(block, "type", "") = "text")
                out .= (out = "" ? "" : "`n") . GetKey(block, "text", "")
        }
        return out
    }

    if (provider = "gemini") {
        try {
            out := ""
            for part in data["candidates"][1]["content"]["parts"] {
                if (part is Map && part.Has("text"))
                    out .= (out = "" ? "" : "`n") part["text"]
            }
            return out
        } catch
            return ""
    }

    ; OpenAI-shaped
    try
        return data["choices"][1]["message"]["content"]
    catch
        return ""
}

; Read the response body as UTF-8. WinHttp hands back a SafeArray of bytes;
; reading .ResponseText instead would mis-decode accented characters.
AI_ResponseText(req) {
    arr := req.ResponseBody
    pData := NumGet(ComObjValue(arr) + 8 + A_PtrSize, "Ptr")
    length := arr.MaxIndex() + 1
    return StrGet(pData, length, "UTF-8")
}

; ---------------------------------------------------------------------------
AI_Abort() {
    global AI_Request
    SetTimer(AI_Poll, 0)
    if (AI_Request != "") {
        try AI_Request.Abort()
    }
    AI_Cleanup()
}

AI_Cleanup() {
    global AI_Request, AI_Busy
    AI_Request := ""
    AI_Busy := false
}

; An error is shown as it is - the provider's reply may have a * or a # in it
; that means nothing.
AI_Fail(message) {
    AI_ShowWindow()
    AI_SetStatus("Failed.")
    AI_ShowAnswer(message)
    AI_EnableButtons(true)
    try AI_BtnInsert.Enabled := 0          ; nobody wants an error typed into their document
}

; ---------------------------------------------------------------------------
; Response window.
; ---------------------------------------------------------------------------
AI_ShowWindow() {
    global AI_Window

    if (AI_Window != "") {
        AI_Window.Show()
        return
    }

    AI_BuildWindow()
    AI_Keys()
    AI_Window.Show("w730 h480")
}

AI_BuildWindow() {
    global AI_Window, AI_Output, AI_Status
    global AI_BtnRetry, AI_BtnCopy, AI_BtnInsert

    AI_Window := Gui("+Resize +MinSize520x300", "Supervertaler Sidekick AI")
    AI_Window.SetFont("s11", "Calibri")
    AI_Window.OnEvent("Close", AI_HideWindow)
    AI_Window.OnEvent("Escape", AI_HideWindow)
    AI_Window.OnEvent("Size", AI_OnSize)
    AI_Window.OnEvent("ContextMenu", AI_AnswerMenu)

    AI_Status := AI_Window.Add("Text", "xm ym w700", "")
    AI_Output := AI_AddAnswerBox(AI_Window, "xm y+6 w700 h380")

    AI_BtnCopy := AI_Window.Add("Button", "xm y+8 w110", "Copy")
    AI_BtnCopy.OnEvent("Click", AI_Copy)

    AI_BtnInsert := AI_Window.Add("Button", "x+8 w150", "Insert && close")
    AI_BtnInsert.OnEvent("Click", AI_Insert)

    AI_BtnRetry := AI_Window.Add("Button", "x+8 w110", "Retry")
    AI_BtnRetry.OnEvent("Click", AI_Retry)

    AI_Window.Add("Button", "x+8 w110", "Close").OnEvent("Click", AI_HideWindow)
}

; Keys in the answer window. Enter is Insert & close; a digit inserts the
; piece of the answer with that number, when the answer has marked pieces.
AI_Keys() {
    HotIf(AI_DigitKeys)
    Loop 9 {
        Hotkey(A_Index "", AI_MakePartKey(A_Index), "On")
        Hotkey("Numpad" A_Index, AI_MakePartKey(A_Index), "On")
    }
    HotIf(AI_EnterKey)
    Hotkey("Enter", AI_Insert, "On")
    Hotkey("NumpadEnter", AI_Insert, "On")
    HotIf()
}

AI_MakePartKey(n) {
    return (*) => AI_InsertText(AI_PartText(n))
}

AI_DigitKeys(*) {
    global AI_Answer
    return AI_WindowActive() && AI_Answer["parts"].Length > 0
}

; Not while a button has the focus: there Enter presses that button.
AI_EnterKey(*) {
    global AI_Window
    if !AI_WindowActive()
        return false
    try {
        ctrl := GuiCtrlFromHwnd(ControlGetFocus("ahk_id " AI_Window.Hwnd))
        return !(ctrl && ctrl.Type = "Button")
    } catch
        return true
}

AI_WindowActive() {
    global AI_Window
    if !(AI_Window is Gui)
        return false
    try return WinActive("ahk_id " AI_Window.Hwnd) != 0
    catch
        return false
}

; The answer box: a rich edit control (Msftedit.dll, part of Windows) -
; read-only, wrapping, scrolling. It shows the RTF lib\markdown.ahk makes,
; and Ctrl+C copies what is selected as RTF and as text, the way Word does.
AI_AddAnswerBox(gui, options) {
    static loaded := DllCall("LoadLibrary", "Str", "Msftedit.dll", "Ptr")
    ; ES_MULTILINE ES_AUTOVSCROLL ES_READONLY WS_VSCROLL WS_TABSTOP. No edge:
    ; this control draws only the old sunken kind, and the white is enough.
    box := gui.Add("Custom", "ClassRICHEDIT50W " options " +0x210844")
    SendMessage(0xD3, 3, 0x00080008, box)      ; EM_SETMARGINS: 8 pixels left and right
    return box
}

; Show text in the answer box: Markdown formatted, or - a message, an
; error - as it is. AI_Answer keeps what Copy and Insert hand on.
AI_ShowAnswer(text, markdown := false) {
    global AI_Answer, AI_Output
    parts := [], shown := text
    if markdown {
        found := AI_Parts(text)
        text := found["clean"], shown := found["shown"], parts := found["parts"]
    }
    room := AI_TableRoom()
    AI_Answer := markdown ? MD_Render(text, room) : MD_RenderPlain(text)
    AI_Answer["raw"] := text
    AI_Answer["parts"] := parts
    AI_Answer["answer"] := markdown            ; a message or an error is never inserted
    SendMessage(0xB, 0, 0, AI_Output)                  ; WM_SETREDRAW off: one repaint, however long
    ; With marked pieces the box shows their numbers too; Copy does not.
    if (parts.Length && AI_PutRtf(AI_Output, MD_Render(shown, room)["rtf"])) {
        SendMessage(0xB, 1, 0, AI_Output)
        DllCall("InvalidateRect", "Ptr", AI_Output.Hwnd, "Ptr", 0, "Int", 1)
        return
    }
    AI_Answer["parts"] := []                   ; no numbers on show, so no keys for them
    ; RTF the box can't read in full would show part of the answer, and
    ; Copy would hand on the same; the text as it is shows all of it. (The
    ; box also turns down RTF with no characters in it - an empty answer -
    ; and has cleared itself, which is all there is to do.)
    if !AI_PutRtf(AI_Output, AI_Answer["rtf"]) && Trim(AI_Answer["text"], " `t`n") != "" {
        AI_Answer["rtf"] := MD_RenderPlain(AI_Answer["text"])["rtf"]
        AI_PutRtf(AI_Output, AI_Answer["rtf"])
    }
    SendMessage(0xB, 1, 0, AI_Output)
    DllCall("InvalidateRect", "Ptr", AI_Output.Hwnd, "Ptr", 0, "Int", 1)
}

; Replace what a rich edit control shows with RTF. False if it could not
; read all of it, or there was no text in it.
AI_PutRtf(box, rtf) {
    data := Buffer(StrPut(rtf, "CP0"))                 ; all ASCII: MD_Esc saw to that
    StrPut(rtf, data, "CP0")
    settings := Buffer(8, 0)                           ; SETTEXTEX: replace everything, CP_ACP
    return SendMessage(0x461, settings.Ptr, data.Ptr, box) = 1    ; EM_SETTEXTEX
}

; How wide a table in the answer may be, in twips: the box's width less its
; margins and a scroll bar, which appears once the answer is long.
AI_TableRoom() {
    global AI_Output
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", AI_Output.Hwnd, "Ptr", rc)
    px := NumGet(rc, 8, "Int") - 16 - SysGet(2) - 4    ; SM_CXVSCROLL
    return px > 100 ? Round(px * 1440 / A_ScreenDPI) : 0
}

; Right-click in the answer box, which has no menu of its own.
AI_AnswerMenu(thisGui, ctrl, item, isRightClick, x, y) {
    global AI_Output, AI_Answer
    if (ctrl != AI_Output)
        return
    m := Menu()
    m.Add("Copy", (*) => SendMessage(0x301, 0, 0, AI_Output))           ; WM_COPY: the selection, as the box copies it
    if !AI_HasSelection()
        m.Disable("Copy")
    m.Add("Select all", (*) => SendMessage(0xB1, 0, -1, AI_Output))     ; EM_SETSEL
    m.Add()
    m.Add("Copy as Markdown", AI_CopyMarkdown)
    if (AI_Answer["raw"] = "")
        m.Disable("Copy as Markdown")
    m.Show(x, y)
}

AI_HasSelection() {
    global AI_Output
    range := Buffer(8, 0)
    SendMessage(0x434, 0, range.Ptr, AI_Output)        ; EM_EXGETSEL
    return NumGet(range, 0, "Int") != NumGet(range, 4, "Int")
}

; The answer exactly as the AI wrote it, marks and all.
AI_CopyMarkdown(*) {
    global AI_Answer
    A_Clipboard := AI_Answer["raw"]
}

AI_SetStatus(text) {
    global AI_Status
    try AI_Status.Value := text
}

AI_EnableButtons(on) {
    global AI_BtnRetry, AI_BtnCopy, AI_BtnInsert
    state := on ? 1 : 0
    try {
        AI_BtnRetry.Enabled := state
        AI_BtnCopy.Enabled := state
        AI_BtnInsert.Enabled := state
    }
}

; The whole answer, as plain text and as RTF: Word pastes it formatted,
; everything else gets the text without the Markdown marks.
AI_Copy(*) {
    global AI_Answer, AI_BtnCopy
    A_Clipboard := AI_ClipData(AI_Answer["text"], AI_Answer["rtf"])
    AI_BtnCopy.Text := "Copied"
    SetTimer(() => AI_ResetCopyLabel(), -1500)
}

; Text and RTF in the layout a ClipboardAll holds - a 4-byte format, a 4-byte
; size, the data; again for the next format; then a 4-byte 0 - so that
; AutoHotkey puts both on the clipboard at once.
AI_ClipData(text, rtf) {
    static CF_RTF := DllCall("RegisterClipboardFormat", "Str", "Rich Text Format", "UInt")
    text := StrReplace(text, "`n", "`r`n")
    textSize := StrPut(text, "UTF-16")
    rtfSize := StrPut(rtf, "CP0")
    data := Buffer(8 + textSize + 8 + rtfSize + 4, 0)
    NumPut("UInt", 13, "UInt", textSize, data)                     ; CF_UNICODETEXT
    StrPut(text, data.Ptr + 8, "UTF-16")
    NumPut("UInt", CF_RTF, "UInt", rtfSize, data, 8 + textSize)
    StrPut(rtf, data.Ptr + 16 + textSize, "CP0")
    return ClipboardAll(data)
}

AI_ResetCopyLabel() {
    global AI_BtnCopy
    try AI_BtnCopy.Text := "Copy"
}

; Put the answer back where the text came from - as plain text, typed.
AI_Insert(*) {
    AI_InsertText(AI_InsertDefault())
}

; What Insert & close and Enter type: what is selected in the answer, or
; else the first marked piece, or else all of it.
AI_InsertDefault() {
    global AI_Answer
    if ((selected := AI_SelectedText()) != "")
        return selected
    return AI_Answer["parts"].Length ? AI_Answer["parts"][1] : AI_Answer["text"]
}

AI_PartText(n) {
    global AI_Answer
    return n <= AI_Answer["parts"].Length ? AI_Answer["parts"][n] : ""
}

AI_SelectedText() {
    global AI_Output
    range := Buffer(8, 0)
    SendMessage(0x434, 0, range.Ptr, AI_Output)        ; EM_EXGETSEL
    count := NumGet(range, 4, "Int") - NumGet(range, 0, "Int")
    if (count <= 0)
        return ""
    buf := Buffer((count + 1) * 2, 0)
    SendMessage(0x43E, 0, buf.Ptr, AI_Output)          ; EM_GETSELTEXT
    return Trim(StrReplace(StrGet(buf, "UTF-16"), "`r", "`n"), " `t`n")
}

AI_InsertText(text) {
    global AI_Answer, AI_Busy
    if (AI_Busy || !AI_Answer["answer"] || text = "")
        return
    AI_HideWindow()
    Sleep(120)                 ; let focus return to the original window
    SendText(text)
}

AI_HideWindow(*) {
    global AI_Window, AI_Busy
    if (AI_Busy)
        AI_Abort()
    try AI_Window.Hide()
    return true
}

; The answer takes what the window gains; the buttons stay under it.
AI_OnSize(thisGui, minMax, width, height) {
    global AI_Output, AI_Status
    if (minMax = -1)
        return
    w := width - 24
    h := height - 100
    if (h < 80)
        h := 80
    try {
        AI_Status.Move(, , w)
        AI_Output.Move(, , w, h)
        AI_Output.GetPos(, &top)
        for ctrl in thisGui {
            if (ctrl.Type = "Button")
                ctrl.Move(, top + h + 8)
        }
    }
}
