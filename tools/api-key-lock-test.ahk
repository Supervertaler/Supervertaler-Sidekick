; tools/api-key-lock-test.ahk — offline tests for step 2 of "API keys locked
; to the computer" (lib\sharedkeys.ahk; Plugin Core,
; docs/design/api-key-protection.md).
;
; Not run on its own. tools\api-key-lock-test.ps1 points APPDATA - and with it
; the data root (config.json) and the locked key file - at a scratch folder,
; writes a small script there that includes Sidekick's lib files and this one,
; and runs one phase of it at a time, in 64-bit and 32-bit AutoHotkey. The
; phases between them check against Plugin Core itself, hold files open, take
; away the right to read one, deliver a file in the middle of an import, and
; kill Sidekick half-way. Nothing here starts Sidekick, registers a hotkey or
; shows a window.
;
; Results go to run\results-<phase><tag>-<bits>.txt as PASS / FAIL / INFO
; lines. They never contain a key: keys are compared, not printed.

global T_Root    := A_Args.Length >= 1 ? A_Args[1] : ""
global T_Phase   := A_Args.Length >= 2 ? A_Args[2] : ""
global T_Tag     := A_Args.Length >= 3 ? A_Args[3] : ""
global T_Results := A_ScriptDir "\results-" T_Phase T_Tag "-" (A_PtrSize * 8) ".txt"
global T_Fails   := 0
global T_Dash    := Chr(0x2013)

; The test keys. Made up, in the shapes the providers use; the runner checks
; that none of them turns up anywhere but the plain files.
global K1  := "sk-ant-test-K1-PROJ-001"
global K2  := "sk-ant-test-K2-PROJ-001"
global O1  := "sk-test-O1-PROJ-001"
global O2  := "sk-test-O2-PROJ-001"
global DL  := "deepl-test-Acme-PROJ-001:fx"
global GT  := "gt-test-Acme-PROJ-001"
global GEM := "AIza-test-Acme-PROJ-001"
global MI  := "mistral-test-Acme-PROJ-001"
global UNI := "sk-test-Acm" Chr(0xE9) "-" Chr(0xDC) "ber-PROJ-001"
global KEY_OLD := "sk-ant-test-Old-PROJ-001"
global KEY_ELSE := "sk-ant-test-Elsewhere-PROJ-001"
global KEY_LEGACY := "sk-test-Legacy-PROJ-001"
global KEY_ACME := "sk-test-AcmeServer-PROJ-001"
global KEY_WB  := "sk-test-Workbench-PROJ-001"
global KEY_CU  := "sk-test-CustomEndpoint-PROJ-001"

T_Main()

T_Main() {
    global T_Fails
    DirCreate(A_ScriptDir "\data")          ; for SK_Log's sidekick.log
    T_Guard()
    switch T_Phase, false {
        case "unit":          T_Unit()
        case "cross-lock":    T_CrossLock()
        case "cross-read":    T_CrossRead()
        case "render":        T_Render()
        case "messages":      T_Messages()
        case "notices":       T_Notices()
        case "note-show":     T_NoteShow()
        case "note-seen":     T_NoteSeen()
        case "note-own":      T_NoteOwn()
        case "note-import":   T_NoteImport()
        case "note-race":     T_NoteRace()
        case "plain-render":  T_PlainRender()
        case "held-setup":    T_HeldSetup()
        case "held-locked":   T_HeldLocked()
        case "after-held":    T_AfterHeld()
        case "held-plain":    T_HeldPlain()
        case "acl-setup":     T_AclSetup()
        case "acl":           T_Acl()
        case "after-acl":     T_AfterAcl()
        case "arrive-import": T_ArriveImport()
        case "arrive-deliver": T_ArriveDeliver()
        case "after-arrive":  T_AfterArrive()
        case "race":          T_Race()
        case "kill-loop":     T_KillLoop()
        default:
            T_Line("FAIL  unknown phase '" T_Phase "'")
            ExitApp(2)
    }
    ExitApp(T_Fails ? 1 : 0)
}

; Before anything else: every file Sidekick writes must be in the scratch
; folder, never the user's own. Stops the run otherwise.
T_Guard() {
    plain := SK_File(), locked := SK_LockedFile()
    ok := T_Root != "" && StrLen(T_Root) > 10
       && InStr(plain, T_Root "\") = 1 && InStr(locked, T_Root "\") = 1
       && InStr(A_ScriptDir "\", T_Root "\") = 1 && InStr(SettingsFile(), T_Root "\") = 1
    if !ok {
        T_Line("ABORT  key files not redirected to the scratch folder: plain=" plain " locked=" locked)
        ExitApp(2)
    }
    if (T_Phase = "unit")
        T_Line("INFO  " (A_PtrSize * 8) "-bit AutoHotkey " A_AhkVersion "; plain " plain "; locked " locked)
}

; ---------------------------------------------------------------------------
; Phase "unit": everything that needs no other process.
; ---------------------------------------------------------------------------
T_Unit() {
    FileAppend(T_KeyList(), T_Root "\keys.txt", "UTF-8")
    T_Contract()
    T_RoundTrip()
    T_ReadOrder()
    T_Unreadable()
    T_Tampered()
    T_Damaged()
    T_ParseStrict()
    T_Missing()
    T_StateTable()
    T_ImportNotices()
    T_Invalid()
    T_TwoSpellings()
    T_ReadBack()
    T_DeleteFails()
    T_SaveBesidePlain()
    T_Own()
    T_Legacy()
    T_Unknown()
    T_NoBlankKey()
    T_Window()
    T_NoticeFits()
    T_Kept()
    T_Tray()
    T_Sweep()
    T_Timing()
}

T_KeyList() {
    out := ""
    for k in [K1, K2, O1, O2, DL, GT, GEM, MI, UNI, KEY_OLD, KEY_ELSE, KEY_LEGACY, KEY_ACME, KEY_WB, KEY_CU]
        out .= k "`n"
    return out
}

; The contract every product keeps: the key's UTF-8 bytes, no terminating
; zero; CryptProtectData, current user, no entropy; base64 on one line.
T_Contract() {
    blob := SK_Lock(K1)
    T_Check(RegExMatch(blob, "^[A-Za-z0-9+/]+={0,2}$"), "contract: standard base64, padded, on one line")
    T_Check(SubStr(blob, 1, 28) == "AQAAANCMnd8BFdERjHoAwE/Cl+sB", "contract: a Windows DPAPI blob")
    T_Check(SK_Unlock(blob, &k, &e) && k == K1, "contract: unlocks to the same key")
    u := SK_Lock(UNI)
    T_Check(SK_Unlock(u, &k, &e) && k == UNI, "contract: a key that is not plain ASCII round-trips")
    T_Eq(T_RawUnlockSize(u), StrPut(UNI, "UTF-8") - 1, "contract: exactly the key's UTF-8 bytes, no terminating zero")
    T_Eq(SK_Lock(""), "", "contract: nothing locked for an empty key")
    T_Check(!SK_Unlock("not base64 at all!", &k, &e) && e = 0, "contract: not base64 is refused, with no Windows code")
    T_Check(!SK_Unlock(T_LockWithEntropy(K1), &k, &e) && e != 0 && k = "", "contract: a value locked with an entropy is refused, with Windows' code")
    T_Info(Format("Windows refuses another account's value with 0x{:08X}", e))
    T_Check(!SK_Unlock(T_Flip(blob), &k, &e) && e != 0, "contract: a flipped byte is refused")
}

; A save writes the locked file and nothing else.
T_RoundTrip() {
    T_Reset()
    T_Check(SK_KeySet("anthropic", K1), "round trip: the save succeeds")
    T_Check(T_LockedUnlocks("claude", K1), "round trip: in the locked file, locked, under the plugins' id")
    T_Check(!FileExist(SK_File()), "round trip: no plain api-keys.json is created")
    T_Eq(T_Count(T_Dir(SK_File()) "\*"), 0, "round trip: nothing at all is written in the data folder")
    T_Eq(IniRead(SettingsFile(), "Keys", "anthropic", ""), "", "round trip: nothing is written to settings.ini [Keys]")
    raw := T_Bytes(SK_LockedFile())
    T_Check(NumGet(raw, 0, "UChar") = 0x7B, "round trip: the locked file has no byte-order mark")
    text := T_Text(SK_LockedFile())
    T_Check(!InStr(text, K1, true), "round trip: the key's text is not in the locked file")
    T_Check(InStr(text, "`r`n") && InStr(text, '"_comment": "Supervertaler API keys, locked by Windows'), "round trip: CRLF, and the comment saying what the file is")
    T_Eq(T_Count(T_Dir(SK_LockedFile()) "\*.tmp"), 0, "round trip: no temporary file left")
    T_Same(SK_Key("anthropic"), K1, "round trip: read from the locked file")
    T_Eq(SK_Find("anthropic")["status"], "present", "round trip: present")
    T_Eq(SK_Problem(SK_Find("anthropic"), "anthropic"), "", "round trip: nothing to say")

    before := T_Bytes(SK_LockedFile())
    T_Check(SK_KeySet("anthropic", K1), "round trip: saving the same key again succeeds")
    T_Check(T_SameBytes(before, T_Bytes(SK_LockedFile())), "round trip: and writes nothing")

    T_Check(SK_KeySet("custom", KEY_CU), "round trip: the custom endpoint's key")
    T_Check(T_LockedUnlocks("custom_openai", KEY_CU) && InStr(T_Text(SK_LockedFile()), '"custom_openai"', true),
        "round trip: is stored under custom_openai, the id Plugin Core would rename it to")
    T_Same(SK_Key("custom"), KEY_CU, "round trip: and reads back as Sidekick's custom")

    T_Check(SK_KeySet("anthropic", ""), "removal: succeeds")
    T_Check(!T_LockedRaw().Has("claude"), "removal: gone from the locked file")
    T_Eq(SK_Find("anthropic")["status"], "absent", "removal: absent")
    T_Check(!FileExist(SK_File()), "removal: still no plain file")
}

; Step 2: the locked file when this account can unlock its key, else a plain
; file still there, else Sidekick's own copy.
T_ReadOrder() {
    T_Reset()
    T_WritePlain(Map("claude", K1))
    T_WriteLocked(Map("claude", SK_Lock(K2)))
    T_Same(SK_Key("anthropic"), K2, "read order: the locked file decides when it has a readable key")
    T_WriteLocked(Map("openai", SK_Lock(O1)))
    T_Same(SK_Key("anthropic"), K1, "read order: else a plain file that is still there")
    T_WriteLocked(Map("claude", T_LockWithEntropy(K2)))
    T_Same(SK_Key("anthropic"), K1, "read order: also when the locked entry can't be unlocked")
    T_WriteLocked(Map("claude", ""))
    T_Same(SK_Key("anthropic"), K1, "read order: and when it is blank")
    T_WritePlain(Map("anthropic", K1))
    T_Same(SK_Key("anthropic"), K1, "read order: a plain file may say anthropic for claude")
    FileDelete(SK_File())
    FileDelete(SK_LockedFile())
    IniWrite(KEY_OLD, SettingsFile(), "Keys", "anthropic")
    T_Same(SK_Key("anthropic"), KEY_OLD, "read order: else settings.ini [Keys], until it is imported")
    T_WriteLocked(Map("claude", T_LockWithEntropy(K2)))
    T_Eq(SK_Find("anthropic")["status"], "unreadable", "read order: a locked key that can't be read ends the search")
    T_Same(SK_Key("anthropic"), "", "read order: and settings.ini's older copy is not handed out")
    T_WriteLocked(Map("Anthropic", SK_Lock(K2)))
    T_Same(SK_Key("anthropic"), K2, "read order: a locked entry spelt Anthropic is the claude key, as Plugin Core reads it")
}

; A key locked under another account, made for real: locked with an entropy,
; so the contract's call without one is refused.
T_Unreadable() {
    T_Reset()
    elsewhere := T_LockWithEntropy(KEY_ELSE)
    T_WriteLocked(Map("claude", elsewhere, "openai", SK_Lock(O1)))
    before := T_Bytes(SK_LockedFile())

    found := SK_Find("anthropic")
    T_Eq(found["status"], "unreadable", "unreadable: reported as such, not absent")
    T_Eq(found["why"], "refused", "unreadable: Windows refused the entry")
    T_Same(SK_KeyFor("anthropic", &problem), "", "unreadable: no key handed out")
    T_Eq(problem, T_M2("Anthropic"), "unreadable: M2 when an action needs it")
    T_Eq(SK_Note(found, "anthropic"), T_M1("Anthropic"), "unreadable: M1 under the key box")
    logged := T_LogText()
    T_Check(InStr(logged, "claude key cannot be unlocked") && InStr(logged, "Windows error 0x"), "unreadable: Windows' code is logged")
    T_Check(T_SameBytes(before, T_Bytes(SK_LockedFile())), "unreadable: reading changes nothing")

    T_Check(SK_KeySet("openai", O2), "unreadable: another provider's key saved")
    T_Check(T_LockedRaw()["claude"] == elsewhere, "unreadable: the entry is kept through another save")
    T_Check(SK_KeySet("anthropic", ""), "unreadable: an empty save - the box left empty - succeeds")
    T_Check(T_LockedRaw()["claude"] == elsewhere, "unreadable: and keeps the entry")
    T_Eq(SK_Find("anthropic")["status"], "unreadable", "unreadable: still reported")
    T_Check(SK_KeySet("anthropic", K2), "unreadable: a new key saved")
    T_Check(T_LockedUnlocks("claude", K2), "unreadable: the new key replaced it")
    T_Same(SK_Key("anthropic"), K2, "unreadable: and reads from the locked file")
}

; A flipped byte, or a value that is not base64: unreadable, never absent. A
; blank value is no key.
T_Tampered() {
    T_Reset()
    T_WriteLocked(Map("claude", T_Flip(SK_Lock(K1)), "openai", "not base64 at all!", "gemini", ""))
    T_Eq(SK_Find("anthropic")["status"], "unreadable", "tampered: a flipped byte is unreadable")
    T_Eq(SK_Find("openai")["status"], "unreadable", "tampered: not base64 is unreadable")
    T_Check(InStr(T_LogText(), "openai key cannot be unlocked by this Windows account (not base64)"), "tampered: said so in the log")
    T_Eq(SK_Find("gemini")["status"], "absent", "tampered: a blank value is no key")
}

; A truncated locked file: every lookup that reaches it is unreadable; the
; next write copies it aside byte for byte, then replaces it.
T_Damaged() {
    T_Reset()
    SK_KeySet("anthropic", K1)
    full := T_Text(SK_LockedFile())
    T_WriteText(SK_LockedFile(), SubStr(full, 1, StrLen(full) - 20))
    path := SK_LockedFile()

    found := SK_Find("anthropic")
    T_Eq(found["status"] "/" found["why"], "unreadable/damaged", "damaged: every key in it unreadable")
    T_Eq(SK_Problem(found, "anthropic"), "Can't use your Anthropic key " T_Dash " the file holding your locked API keys is damaged: "
        . path ". Paste the key in again in Settings " Chr(0x2192) " AI providers.", "damaged: M2 names the file")
    T_Eq(SK_Note(found, "anthropic"), "Your Anthropic key can't be read " T_Dash " the file holding your locked API keys is damaged: "
        . path ". Paste the key in again; the damaged file will be set aside, not deleted.", "damaged: M1 names the file")

    IniWrite(KEY_OLD, SettingsFile(), "Keys", "gemini")
    r := SK_ImportOwn()
    T_Check(r["failed"] && r["notice"] = "" && T_Asides().Length = 0, "damaged: Sidekick's own copies are not imported past it, and it is not touched")
    T_Eq(IniRead(SettingsFile(), "Keys", "gemini", ""), KEY_OLD, "damaged: settings.ini keeps its key meanwhile")
    IniDelete(SettingsFile(), "Keys")

    T_WritePlain(Map("claude", K1, "openai", O1))
    damaged := T_Bytes(path)
    r := SK_ImportPlain()
    asides := T_Asides()
    T_Eq(asides.Length, 1, "damaged: the import sets it aside")
    if (asides.Length = 1) {
        T_Check(RegExMatch(asides[1], "\\api-keys\.locked\.damaged-\d{8}-\d{6}\.json$"), "damaged: as api-keys.locked.damaged-<stamp>.json")
        T_Check(T_SameBytes(damaged, T_Bytes(asides[1])), "damaged: byte for byte")
        T_Eq(r["notice"], T_A(2) " " T_M6(asides[1]), "damaged: the notice that keys were moved, then M6 naming the copy")
    }
    T_Check(r["imported"] = 2 && !r["failed"] && !FileExist(SK_File()), "damaged: both plain keys locked afresh, the plain file removed")
    T_Check(T_LockedUnlocks("claude", K1) && T_LockedUnlocks("openai", O1), "damaged: the new file holds them")

    T_WriteText(path, "{ garbage")
    T_Check(SK_KeySet("gemini", GEM), "damaged: a save over a damaged file succeeds")
    T_Eq(T_Asides().Length, 2, "damaged: and sets it aside too, beside the first (never deleted)")
    T_Check(T_LockedUnlocks("gemini", GEM), "damaged: the save is in the new file")
}

; The locked file must be read strictly: truncated or garbled means damaged.
T_ParseStrict() {
    good := Map(
        "", 0, "  `r`n ", 0, "{}", 0, "{ }", 0,
        '{"_comment":"x","claude":"AQ"}', 1,
        '{"a":{"b":[1,2,{"c":null}]},"claude":"AQ","n":-1.5e3,"t":true,"f":false,"z":null,"e":[]}', 1,
        '{"tr\u0061dos:x":"A\/Q","deepl":"B"}', 2,
        "{`r`n  `"claude`": `"AQ`"`r`n}`r`n", 1)
    for text, n in good {
        ok := SK_ParseLocked(text, &entries)
        T_Check(ok && entries.Count = n, "strict: valid " T_Show(text) " -> " n " entr" (n = 1 ? "y" : "ies"))
    }
    SK_ParseLocked('{"tr\u0061dos:x":"A\/Q"}', &entries)
    T_Check(entries.Has("trados:x") && entries["trados:x"] == "A/Q", "strict: escapes undone in ids and values")
    SK_ParseLocked('{"\ud83d\ude00 Acme":"x"}', &entries)
    T_Check(entries.Has(Chr(0x1F600) " Acme"), "strict: a \u pair beyond U+FFFF, as Python writes it")
    SK_ParseLocked('{"Claude":"AQ"}', &entries)
    T_Check(entries.Has("claude"), "strict: ids are case-insensitive")
    SK_ParseLocked('{"custom":"AQ","X.AI":"B","Trados:custom:Acme":"C"}', &entries)
    T_Check(entries.Has("custom_openai") && entries.Has("grok") && InStr(SK_RenderLocked(entries), '"Trados:custom:Acme"', true),
        "strict: a second name for a provider becomes the first; any other id is kept as spelt")

    SK_ParseObject('{"a":"1","b":null,"c":5,"d":{"x":"y"},"e":[],"a":"2","A":"3","f":true}', &pairs)
    shape := ""
    for p in pairs
        shape .= p[1] ":" p[2] ":" p[3] " "
    T_Eq(shape, "a:string:2 b:null: c:other: d:other: e:other: A:string:3 f:other: ",
        "strict: an object's own entries with their kinds; a name twice keeps its first place and last value")

    bad := ['{"claude": "AQ",', '{"claude": "AQ"', '{"claude": "AQ"} x', '["claude"]', '"claude"',
            '{"claude": AQ}', '{"claude" "AQ"}', '{claude: "AQ"}', "{'claude': 'AQ'}", '{"claude": "A',
            '{"claude": "AQ",}', '{"a":"b"}}', '{"a":[1,2}', '{"a":"b`nc"}', '{"a":"\q"}',
            '{"claude": "AQ"}' Chr(0) "}", "garbage", "{"]
    for text in bad
        T_Check(!SK_ParseLocked(text, &entries), "strict: damaged " T_Show(text))

    ; What a power cut can leave: a file of zero bytes' worth of zeros.
    zeros := Buffer(64, 0)
    T_Check(!SK_ParseLocked(SK_Decode(zeros), &entries), "strict: damaged - a file full of zero bytes")

    ; A byte-order mark is allowed, as core allows it.
    bom := Buffer(3 + 2)
    NumPut("UChar", 0xEF, "UChar", 0xBB, "UChar", 0xBF, "UChar", 0x7B, "UChar", 0x7D, bom)
    T_Check(SK_ParseLocked(SK_Decode(bom), &entries), "strict: a UTF-8 byte-order mark is fine")
}

T_Missing() {
    T_Reset()
    T_Eq(SK_Find("anthropic")["status"], "absent", "missing: no file at all is absent")
    r := SK_ImportPlain()
    T_Check(r["imported"] = 0 && !r["failed"] && r["notice"] = "", "missing: an import with no plain file does nothing, and is no failure")
    r := SK_ImportOwn()
    T_Check(r["imported"] = 0 && !r["failed"] && r["notice"] = "", "missing: nor does one with nothing in settings.ini")
    T_Eq(SK_ImportKeys(), "", "missing: the whole start-up import has nothing to say")
    T_Check(!FileExist(SK_LockedFile()), "missing: and creates no locked file")
    T_Check(SK_KeySet("anthropic", ""), "missing: removing a key from no files succeeds")
    T_Check(!FileExist(SK_LockedFile()) && !FileExist(SK_File()), "missing: and leaves no empty file behind")
    T_Eq(SK_NoKey("anthropic"), "No API key set for Anthropic. Add one in Settings " Chr(0x2192) " AI providers.", "missing: the sentence for no key at all, as the plugins say it")

    cfg := EnvGet("APPDATA") "\Supervertaler\config.json"
    FileMove(cfg, cfg ".off")
    try {
        T_Eq(SK_File(), "", "missing: no data root")
        T_Check(SK_KeySet("anthropic", K1), "missing: a save without a data root still locks the key")
        T_Same(SK_Key("anthropic"), K1, "missing: which is read without a data root")
        T_Check(SK_ImportPlain()["notice"] = "", "missing: the import has nothing to do")
    } finally {
        FileMove(cfg ".off", cfg)
    }
}

; Every combination of plain file and locked file: what a read gives before,
; what the import does, what a read gives after, and a second import.
T_StateTable() {
    wrong := 0, rows := 0
    for plainIs in ["absent", "K1", "K2", "empty", "damaged"] {
        for lockedIs in ["absent", "K1", "K2", "unreadable", "damaged"] {
            T_Reset()
            switch plainIs {
                case "K1":      T_WritePlain(Map("claude", K1))
                case "K2":      T_WritePlain(Map("claude", K2))
                case "empty":   T_WriteText(SK_File(), "{}")
                case "damaged": T_WriteText(SK_File(), '{"claude": "sk-ant-')
            }
            switch lockedIs {
                case "K1":         T_WriteLocked(Map("claude", SK_Lock(K1)))
                case "K2":         T_WriteLocked(Map("claude", SK_Lock(K2)))
                case "unreadable": T_WriteLocked(Map("claude", T_LockWithEntropy(KEY_ELSE)))
                case "damaged":    T_WriteText(SK_LockedFile(), "{ damaged")
            }
            plainKey := (plainIs = "K1") ? K1 : (plainIs = "K2") ? K2 : ""
            lockedKey := (lockedIs = "K1") ? K1 : (lockedIs = "K2") ? K2 : ""
            lockedOnly := (lockedKey != "") ? "present" : (lockedIs = "absent") ? "absent" : "unreadable"
            plainBytes := T_Bytes(SK_File())
            where := "plain " plainIs ", locked " lockedIs ": "
            rows++

            ; A read before the import.
            found := SK_Find("anthropic")
            wantKey := (lockedKey != "") ? lockedKey : plainKey
            ok := (wantKey != "") ? (found["status"] = "present" && found["key"] == wantKey) : (found["status"] = lockedOnly)
            wrong += T_Row(ok, where "a read before the import")

            ; The import.
            r := SK_ImportPlain()
            if (plainIs = "absent") {
                ok := !r["failed"] && r["notice"] = "" && r["imported"] = 0
            } else if (plainKey != "") {
                want := T_A(1, (lockedKey != "" && !(lockedKey == plainKey)) ? " It replaced the Anthropic key saved on this computer with the one from the file." : "")
                if (lockedIs = "damaged")
                    want .= " " T_M6(T_Asides().Length ? T_Asides()[1] : "?")
                ok := !r["failed"] && r["imported"] = 1 && r["notice"] == want
                   && !FileExist(SK_File()) && T_LockedUnlocks("claude", plainKey)
            } else if (plainIs = "empty") {
                ok := !r["failed"] && r["notice"] = "" && !FileExist(SK_File())
            } else {
                ok := r["failed"] && T_SameBytes(plainBytes, T_Bytes(SK_File()))
                   && r["notice"] == T_C(0, SK_File())
            }
            wrong += T_Row(ok, where "the import (" r["notice"] ")")

            ; A read after it.
            found := SK_Find("anthropic")
            wantKey := (plainKey != "") ? plainKey : lockedKey
            ok := (wantKey != "") ? (found["status"] = "present" && found["key"] == wantKey) : (found["status"] = lockedOnly)
            wrong += T_Row(ok, where "a read after the import")

            ; The next start.
            before := T_Bytes(SK_LockedFile())
            r := SK_ImportPlain()
            ok := (plainIs = "damaged") ? r["failed"] : (!r["failed"] && r["notice"] = "")
            wrong += T_Row(ok && T_SameBytes(before, T_Bytes(SK_LockedFile())), where "a second import changes nothing")
        }
    }
    T_Check(wrong = 0, "state table: " rows " combinations of plain file and locked file - read, import, read, import again")
}

; Counted only when wrong, so the table is one line when it passes.
T_Row(ok, name) {
    if !ok
        T_Check(false, "state table: " name)
    return ok ? 0 : 1
}

; What the import says, word for word.
T_ImportNotices() {
    T_Reset()
    T_WritePlain(Map("_comment", "x", "claude", K1, "openai", O1, "deepl", DL, "google", GT, "blank", "  ", "nothing", ""))
    r := SK_ImportPlain()
    T_Eq(r["notice"], T_A(4),
        "import: four keys moved - the comment and the blanks are not keys")
    T_Check(r["imported"] = 4 && !r["failed"] && !FileExist(SK_File()), "import: four locked, the plain file deleted")
    T_Check(T_LockedUnlocks("claude", K1) && T_LockedUnlocks("openai", O1) && T_LockedUnlocks("deepl", DL) && T_LockedUnlocks("google", GT), "import: each one unlocks to its key")
    T_Check(InStr(T_LogText(), T_A(4) " [file: " SK_File() "; keys moved: 4]"), "import: logged, with the file and the count the notice leaves out")
    T_Check(!InStr(r["notice"], SK_File()) && !InStr(r["notice"], "http") && !InStr(r["notice"], "see Help"), "import: no path, no address and no 'see Help' in the notice that keys were moved")
    T_Eq(r["heading"], "New: your API keys are now stored more safely.", "import: the heading on its own, for a bold line")
    T_Check(r["paragraphs"].Length = 2 && r["paragraphs"][2] == T_Advice(false) && r["link"], "import: two paragraphs - what happened, then the advice - and the Help link")
    T_Eq(T_Count(T_Dir(SK_File()) "\*"), 0, "import: nothing is left in the data folder's settings")

    T_WritePlain(Map("openai", O2))
    T_Eq(SK_ImportPlain()["notice"], T_A(1, " It replaced the OpenAI key saved on this computer with the one from the file."), "import: one key, singular throughout, and the saved key it replaced")

    T_Check(T_LockedUnlocks("openai", O2) && T_LockedUnlocks("claude", K1), "import: the file's key won, the others stay")

    T_WritePlain(Map("openai", O2))
    T_Eq(SK_ImportPlain()["notice"], T_A(1), "import: the same key again is not a replacement")

    T_WritePlain(Map("openai", O1, "anthropic", K2, "gemini", GEM))
    T_Eq(SK_ImportPlain()["notice"], T_A(3, " It replaced the Anthropic and OpenAI keys saved on this computer with the ones from the file."),
        "import: each replaced provider is named, not the new one")

    T_WriteLocked(Map("claude", T_LockWithEntropy(KEY_ELSE)))
    T_WritePlain(Map("claude", K1))
    T_Eq(SK_ImportPlain()["notice"], T_A(1), "import: an entry this account could not unlock was no key the user had here")
    T_Check(T_LockedUnlocks("claude", K1), "import: it is replaced all the same")

    for text in ["", "  `r`n", "{}", '{"_comment": "nothing here"}', '{"claude": "", "openai": null}'] {
        before := T_Bytes(SK_LockedFile())
        T_WriteText(SK_File(), text)
        r := SK_ImportPlain()
        T_Check(!r["failed"] && r["notice"] = "" && !FileExist(SK_File()) && T_SameBytes(before, T_Bytes(SK_LockedFile())),
            "import: a plain file with no keys " T_Show(text) " is deleted without a notice, and removes nothing")
    }

    ; The company-key and hand-typed routes: a file dropped in later, in
    ; UTF-8 with a byte-order mark, a trailing space in the key.
    T_WriteText(SK_File(), Chr(0xFEFF) '{ "anthropic" : "  ' K2 '  " }')
    r := SK_ImportPlain()
    T_Check(!r["failed"] && T_LockedUnlocks("claude", K2) && !FileExist(SK_File()), "import: a key file dropped in later, typed by hand, is locked (trimmed) and removed")

    T_Reset()
    T_WritePlain(Map("claude", K1))
    IniWrite(K1, SettingsFile(), "Keys", "anthropic")
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
    said := SK_ImportKeys()
    T_Eq(said, T_A(2, "", "shared sidekick"), "start-up: the plain file and Sidekick's own copies in ONE notice, with one count - the key that was in both is one key")
    pending := SK_PendingNotice()
    T_Check(pending["notice"] == said && pending["link"] && pending["linkAfter"] = 2 && !pending["failed"] && pending["paragraphs"].Length = 2 && pending["moved"],
        "start-up: waiting in parts for a settings window, the link under the advice")
    T_Eq(SK_ImportKeys(), said, "start-up: not seen yet, so it is still there, though there is nothing left to import")
    SK_NoticeSeen(SK_PendingNotice())
    T_Check(SK_PendingNotice() = "" && SK_ImportKeys() = "" && !FileExist(SK_MovedNoteFile()), "start-up: once seen, there is nothing to say and no note")
}

; A file that is not a valid key file is never deleted.
T_Invalid() {
    T_Reset()
    cut := '{`r`n  "claude": "' K1 '",`r`n  "openai": "' O1 '",`r`n  "deepl": "deepl-te'
    T_WriteText(SK_File(), cut)
    before := T_Bytes(SK_File())
    T_Same(SK_Key("anthropic"), K1, "invalid file: a key in a file cut short is still read")
    r := SK_ImportPlain()
    T_Check(r["failed"] && T_SameBytes(before, T_Bytes(SK_File())), "invalid file: cut short - left byte for byte, and reported")
    T_Eq(r["notice"], T_C(2, SK_File()),
        "invalid file: the notice says what was done with it")
    T_Check(r["imported"] = 2 && T_LockedUnlocks("claude", K1) && T_LockedUnlocks("openai", O1) && !T_LockedRaw().Has("deepl"),
        "invalid file: the keys that can be made out are locked, since that only adds")
    r := SK_ImportPlain()
    T_Check(r["failed"] && T_SameBytes(before, T_Bytes(SK_File())), "invalid file: and it is still there at the next start")

    cases := Map(
        "a comma too many", '{"claude": "' K2 '",}',
        "a settings file put there by mistake", '{"claude": "' K2 '", "window": {"x": 1}, "debug": true}',
        "a number where a key should be", '{"claude": "' K2 '", "openai": 12345}')
    for what, text in cases {
        T_Reset()
        T_WriteText(SK_File(), text)
        before := T_Bytes(SK_File())
        r := SK_ImportPlain()
        T_Check(r["failed"] && T_SameBytes(before, T_Bytes(SK_File())) && T_LockedUnlocks("claude", K2)
            && r["notice"] == T_C(1, SK_File()) && r["link"],
            "invalid file: " what " - kept, its one key locked, reported")
    }
    for what, text in Map("not JSON at all", "these are my keys", "a list", '["a", "b"]', "zero bytes of zeros", Chr(1) Chr(1) Chr(1)) {
        T_Reset()
        T_WriteLocked(Map("claude", SK_Lock(K1)))
        lockedBefore := T_Bytes(SK_LockedFile())
        T_WriteText(SK_File(), text)
        before := T_Bytes(SK_File())
        r := SK_ImportPlain()
        T_Check(r["failed"] && r["imported"] = 0 && T_SameBytes(before, T_Bytes(SK_File())) && T_SameBytes(lockedBefore, T_Bytes(SK_LockedFile()))
            && r["notice"] == T_C(0, SK_File()) && !r["link"] && r["paragraphs"].Length = 1,
            "invalid file: " what " - kept, nothing locked, the locked file untouched")
    }
}

; Two names for one provider with two different keys: neither is locked and
; the file stays.
T_TwoSpellings() {
    T_Reset()
    T_WriteLocked(Map("claude", SK_Lock(KEY_OLD)))
    T_WriteText(SK_File(), '{"anthropic": "' K1 '", "openai": "' O1 '", "claude": "' K2 '"}')
    before := T_Bytes(SK_File())
    r := SK_ImportPlain()
    T_Check(r["failed"] && T_SameBytes(before, T_Bytes(SK_File())), "two spellings: the file is kept, byte for byte, and reported")
    T_Eq(r["notice"], T_D(1, SK_File(), 'Anthropic (written as "anthropic" and "claude")'),
        "two spellings: named, with what to do")
    T_Check(T_LockedUnlocks("claude", KEY_OLD), "two spellings: neither is locked - the key used before is still the one in use")
    T_Same(SK_Key("anthropic"), KEY_OLD, "two spellings: and still read")
    T_Check(T_LockedUnlocks("openai", O1), "two spellings: the other key in the file is locked")

    T_Reset()
    T_WriteText(SK_File(), '{"Claude": "' K1 '", "claude": "' K2 '", "xai": "x1-test-PROJ-001", "grok": "x2-test-PROJ-001"}')
    r := SK_ImportPlain()
    T_Eq(r["notice"], T_D(0, SK_File(), 'Anthropic (written as "Claude" and "claude"); xAI (written as "xai" and "grok")'),
        "two spellings: the same name in another case, and two providers at once")
    T_Check(r["failed"] && FileExist(SK_File()) && !FileExist(SK_LockedFile()) && !r["link"], "two spellings: nothing locked, nothing deleted, and so no advice and no link")

    T_Reset()
    T_WriteText(SK_File(), '{"anthropic": "' K1 '", "claude": " ' K1 ' ", "CLAUDE": ""}')
    r := SK_ImportPlain()
    T_Check(!r["failed"] && r["notice"] == T_A(1) && !FileExist(SK_File()) && T_LockedUnlocks("claude", K1),
        "two spellings: the same key under two names is no clash, and an empty value is no key")
}

; The check between locking and deleting, on its own.
T_ReadBack() {
    T_Reset()
    keys := SK_NewMap()
    keys["claude"] := K1, keys["openai"] := O1
    T_Eq(SK_ReadBackProblem(keys), "the Anthropic key did not read back from the locked key file", "read back: no locked file at all")
    T_WriteLocked(Map("claude", SK_Lock(K1), "openai", SK_Lock(O1)))
    T_Eq(SK_ReadBackProblem(keys), "", "read back: every key back as it went in")
    T_WriteLocked(Map("CLAUDE", SK_Lock(K1), "OpenAI", SK_Lock(O1)))
    T_Eq(SK_ReadBackProblem(keys), "", "read back: ids spelt in another case are the same ids")
    T_WriteLocked(Map("claude", SK_Lock(K1)))
    T_Eq(SK_ReadBackProblem(keys), "the OpenAI key did not read back from the locked key file", "read back: an entry missing")
    T_WriteLocked(Map("claude", SK_Lock(K2), "openai", SK_Lock(O1)))
    T_Eq(SK_ReadBackProblem(keys), "the Anthropic key did not read back from the locked key file", "read back: another key")
    T_WriteLocked(Map("claude", SK_Lock(K1 "x"), "openai", SK_Lock(O1)))
    T_Check(SK_ReadBackProblem(keys) != "", "read back: one character more is another key")
    T_WriteLocked(Map("claude", SK_Lock(StrUpper(K1)), "openai", SK_Lock(O1)))
    T_Check(SK_ReadBackProblem(keys) != "", "read back: the same letters in another case are another key")
    T_WriteLocked(Map("claude", T_LockWithEntropy(K1), "openai", SK_Lock(O1)))
    T_Check(SK_ReadBackProblem(keys) != "", "read back: one this account cannot unlock")
    T_WriteLocked(Map("claude", T_Flip(SK_Lock(K1)), "openai", SK_Lock(O1)))
    T_Check(SK_ReadBackProblem(keys) != "", "read back: one with a flipped byte")
    T_WriteText(SK_LockedFile(), '{"claude": "AQAA')
    T_Eq(SK_ReadBackProblem(keys), "the locked key file could not be read back", "read back: a half-written file")
}

; A plain file that cannot be deleted or changed (read-only, as a company
; might hand one out) loses nothing.
T_DeleteFails() {
    T_Reset()
    T_WriteLocked(Map("claude", SK_Lock(KEY_OLD)))
    T_WritePlain(Map("claude", K1, "openai", O1))
    FileSetAttrib("+R", SK_File())
    before := T_Bytes(SK_File())
    try {
        r := SK_ImportPlain()
        T_Check(r["failed"] && r["imported"] = 2 && T_SameBytes(before, T_Bytes(SK_File())), "delete fails: reported, the file is still there, untouched")
        T_Eq(r["notice"], T_B(2, SK_File(), "Access is denied", " It replaced the Anthropic key saved on this computer with the one from the file."), "delete fails: the notice says so, and what to do")
        T_Check(r["heading"] == "The old API key file could not be removed." && r["link"], "delete fails: a heading that names the problem, and the link, since the keys were moved")
        T_Check(T_LockedUnlocks("claude", K1) && T_LockedUnlocks("openai", O1), "delete fails: the keys are locked all the same")
        lockedBefore := T_Bytes(SK_LockedFile())
        r := SK_ImportPlain()
        T_Check(r["failed"] && !InStr(r["notice"], "It replaced") && T_SameBytes(lockedBefore, T_Bytes(SK_LockedFile())),
            "delete fails: the next start tries again, writes nothing, and names no replacement")

        ; Saving past a plain file that cannot be changed.
        T_Check(SK_KeySet("gemini", GEM) && T_LockedUnlocks("gemini", GEM), "read-only plain file: a key it does not mention saves as usual")
        T_Check(SK_KeySet("anthropic", K1), "read-only plain file: the same key again saves")
        lockedBefore := T_Bytes(SK_LockedFile())
        T_Check(!SK_KeySet("anthropic", K2), "read-only plain file: a different key for a provider it holds is refused - the next start would put the file's key back")
        T_Check(!SK_KeySet("anthropic", ""), "read-only plain file: so is removing that provider's key")
        T_Check(T_SameBytes(lockedBefore, T_Bytes(SK_LockedFile())) && T_SameBytes(before, T_Bytes(SK_File())), "read-only plain file: a refused save changes nothing")
        T_Same(SK_Key("anthropic"), K1, "read-only plain file: the key that worked still works")
        T_Check(InStr(T_LogText(), "holds another key for it and could not be changed"), "read-only plain file: and the log says why")
    } finally {
        FileSetAttrib("-R", SK_File())
    }
    r := SK_ImportPlain()
    T_Check(!r["failed"] && !FileExist(SK_File()), "delete fails: once it can be deleted, the next start removes it")
}

; A save beside a plain file that is still there: lock first, then take the
; key out of the plain file, in place.
T_SaveBesidePlain() {
    T_Reset()
    T_WritePlain(Map("_comment", "mine", "claude", K1, "openai", O1, "DeepL", DL))
    T_Check(SK_KeySet("anthropic", K2), "save beside a plain file: succeeds")
    T_Check(T_LockedUnlocks("claude", K2), "save beside a plain file: the new key is locked")
    plain := T_PlainRaw()
    T_Check(!plain.Has("claude") && plain["openai"] == O1 && plain["deepl"] == DL, "save beside a plain file: its key is taken out of the plain file, the others stay")
    T_Check(!InStr(T_Text(SK_File()), K2, true) && !InStr(T_Text(SK_File()), K1, true), "save beside a plain file: no key is ever added to the plain file")
    T_Check(SK_ParseObject(T_Text(SK_File()), &pairs) && pairs.Length = 3, "save beside a plain file: what is left is a valid key file")
    T_Eq(T_Count(T_Dir(SK_File()) "\*"), 1, "save beside a plain file: no temporary file, no second file in the data folder")
    T_Same(SK_Key("anthropic"), K2, "save beside a plain file: the saved key is read")
    T_Same(SK_Key("openai"), O1, "save beside a plain file: the others are still read from the plain file")

    before := T_Bytes(SK_File())
    T_Check(SK_KeySet("gemini", GEM), "save beside a plain file: a key the file does not hold")
    T_Check(T_SameBytes(before, T_Bytes(SK_File())), "save beside a plain file: leaves it alone")

    T_Check(SK_KeySet("openai", ""), "removal beside a plain file: succeeds")
    T_Eq(SK_Find("openai")["status"], "absent", "removal beside a plain file: gone from both, not read back from the plain file")
    T_Check(SK_KeySet("deepl", DL), "save beside a plain file: the last key")
    left := T_Text(SK_File())
    T_Check(SK_ParseObject(left, &pairs) && pairs.Length = 1 && pairs[1][1] == "_comment", "save beside a plain file: with no key left it is still valid JSON")
    r := SK_ImportPlain()
    T_Check(!r["failed"] && r["notice"] = "" && !FileExist(SK_File()), "save beside a plain file: and the next start removes it without a word")
    T_Check(T_LockedUnlocks("claude", K2) && T_LockedUnlocks("deepl", DL) && T_LockedUnlocks("gemini", GEM), "save beside a plain file: every saved key is in the locked file")

    ; Shorter contents over longer ones, in place: no stale bytes after it.
    T_Reset()
    long := Map("claude", K1)
    Loop 30
        long["provider" A_Index] := "sk-test-long-" A_Index "-PROJ-001"
    T_WriteText(SK_File(), Jxon_Dump(long, 2) Format("{:2000}", ""))      ; and a long tail of blanks
    T_Check(SK_KeySet("anthropic", K2), "in place: a save beside a long plain file")
    text := T_Text(SK_File())
    T_Check(SK_ParseObject(text, &pairs) && pairs.Length = 31 && SubStr(text, -3) == "}`r`n", "in place: the file is cut to its new length, valid, nothing stale after it")
}

; Sidekick's own old copy: settings.ini [Keys].
T_Own() {
    ini := SettingsFile()
    T_Reset()
    IniWrite(K1, ini, "Keys", "anthropic")
    IniWrite(" " DL " ", ini, "Keys", "deepl")
    IniWrite(KEY_CU, ini, "Keys", "custom")
    IniWrite("", ini, "Keys", "openai")
    IniWrite("^!t", ini, "Hotkeys", "QuickTrans")
    r := SK_ImportOwn()
    T_Check(!r["failed"] && r["imported"] = 3, "own copies: three keys in settings.ini [Keys] are locked")
    T_Check(T_LockedUnlocks("claude", K1) && T_LockedUnlocks("deepl", DL) && T_LockedUnlocks("custom_openai", KEY_CU), "own copies: each under the shared id, trimmed")
    T_Eq(IniRead(ini, "Keys", "anthropic", "?") IniRead(ini, "Keys", "deepl", "?") IniRead(ini, "Keys", "custom", "?"), "", "own copies: and blanked in settings.ini")
    T_Eq(IniRead(ini, "Hotkeys", "QuickTrans", ""), "^!t", "own copies: the rest of settings.ini is as it was")
    T_Eq(r["notice"], T_A(3, "", "sidekick"),
        "own copies: the notice")
    for k in [K1, DL, KEY_CU]
        T_Check(!InStr(T_Text(ini), k, true), "own copies: no key text left in settings.ini")
    T_Same(SK_Key("anthropic"), K1, "own copies: the key is read from the locked file")
    T_Same(SK_Key("custom"), KEY_CU, "own copies: the custom endpoint's key too")
    r := SK_ImportOwn()
    T_Check(!r["failed"] && r["notice"] = "" && r["imported"] = 0, "own copies: the next start has nothing to do")

    ; Never over a key a shared file already holds.
    T_Reset()
    T_WriteLocked(Map("claude", SK_Lock(K2), "gemini", T_LockWithEntropy(KEY_ELSE)))
    T_WritePlain(Map("openai", O2))
    IniWrite(K1, ini, "Keys", "anthropic")
    IniWrite(GEM, ini, "Keys", "gemini")
    IniWrite(O1, ini, "Keys", "openai")
    r := SK_ImportOwn()
    T_Check(T_LockedUnlocks("claude", K2), "own copies: a key the locked file already holds is not overwritten")
    T_Eq(IniRead(ini, "Keys", "anthropic", "?"), "", "own copies: and the older copy in settings.ini is blanked - the locked one is the one in use")
    T_Eq(IniRead(ini, "Keys", "gemini", ""), GEM, "own copies: a copy whose locked entry can't be unlocked is kept")
    T_Eq(SK_Find("gemini")["status"], "unreadable", "own copies: and that key is still reported as unreadable, not swapped for the older copy")
    T_Check(!T_LockedRaw().Has("openai") && IniRead(ini, "Keys", "openai", "") == O1, "own copies: a key the plain file holds is left to the plain file's import, and kept meanwhile")
    T_Eq(r["notice"], T_A(1, "", "sidekick"),
        "own copies: the notice counts what was taken out of settings.ini")
    T_Check(!r["failed"], "own copies: none of that is a failure")

    ; Two names for one provider in [Keys].
    T_Reset()
    IniWrite(K1, ini, "Keys", "anthropic")
    IniWrite(K2, ini, "Keys", "claude")
    IniWrite(O1, ini, "Keys", "openai")
    r := SK_ImportOwn()
    T_Check(r["failed"] && !T_LockedRaw().Has("claude") && IniRead(ini, "Keys", "anthropic", "") == K1 && IniRead(ini, "Keys", "claude", "") == K2,
        "own copies: two different keys for one provider - neither locked, both kept")
    T_Eq(r["notice"], T_A(1, "", "sidekick") " Sidekick's settings hold two different keys for the same provider. The file " ini ' holds two different keys for Anthropic (written as "anthropic" and "claude"), so they have been left where they are and neither has been moved. Take out the one you do not use.',
        "own copies: and named")
    T_Check(T_LockedUnlocks("openai", O1) && IniRead(ini, "Keys", "openai", "?") = "", "own copies: the other key is imported")
    T_Same(SK_Key("anthropic"), K1, "own copies: the key Sidekick used is still read from settings.ini")

    ; The plain file's import fails (two spellings), so its key is used from
    ; the plain file but is not locked: the own copies of it stay.
    T_Reset()
    T_WriteText(SK_File(), '{"anthropic": "' K1 '", "claude": "' K2 '", "openai": "' O1 '"}')
    T_WriteText(SK_LockedFile(), "")
    hold := FileOpen(SK_LockedFile(), "r -rwd")
    IniWrite(K1, ini, "Keys", "anthropic")
    IniWrite(O1, ini, "Keys", "openai")
    T_WriteText(A_ScriptDir "\ChatGptAPI.ini", "[ChatGptAPI]`r`nAPI_Key=" O1 "`r`n")
    iniBefore := T_Bytes(ini), legacyBefore := T_Bytes(A_ScriptDir "\ChatGptAPI.ini")
    try {
        T_Eq(SK_Find("openai")["status"], "present", "import fails: the key is present to use, read from the plain file")
        said := SK_ImportKeys()
    } finally
        hold.Close()
    T_Check(InStr(said, "Your API keys could not be moved to safer storage.") = 1, "import fails: said so")
    T_Check(T_SameBytes(iniBefore, T_Bytes(ini)) && T_SameBytes(legacyBefore, T_Bytes(A_ScriptDir "\ChatGptAPI.ini")),
        "import fails: settings.ini [Keys] and ChatGptAPI.ini stay as they were, byte for byte")
    said := SK_ImportKeys()
    T_Check(T_LockedUnlocks("openai", O1) && IniRead(ini, "Keys", "openai", "?") = "" && !FileExist(A_ScriptDir "\ChatGptAPI.ini"),
        "import fails: once the OpenAI key reads back from the locked file itself, its own copies go")
    T_Check(!T_LockedRaw().Has("claude") && IniRead(ini, "Keys", "anthropic", "") == K1,
        "import fails: the Anthropic key, which the plain file's clash kept from being locked, keeps its copy in settings.ini")

    ; A save blanks the old copy, so a removed key cannot come back from it.
    T_Reset()
    IniWrite(K1, ini, "Keys", "anthropic")
    T_Check(SK_KeySet("anthropic", K2), "own copies: a save")
    T_Eq(IniRead(ini, "Keys", "anthropic", "?"), "", "own copies: blanks settings.ini's old copy")
    IniWrite(O1, ini, "Keys", "openai")
    T_Same(SK_Key("openai"), O1, "own copies: a key only in settings.ini is read")
    T_Check(SK_KeySet("openai", ""), "own copies: removing it")
    T_Eq(SK_Find("openai")["status"], "absent", "own copies: removes it there too - it does not come back")
}

; The OpenAI key the old OpenAI-only script kept in ChatGptAPI.ini.
T_Legacy() {
    ini := SettingsFile()
    legacy := A_ScriptDir "\ChatGptAPI.ini"
    T_Reset()
    T_WriteText(legacy, "; the old script's key`r`n[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`n")
    r := SK_ImportOwn()
    T_Check(!r["failed"] && r["imported"] = 1 && T_LockedUnlocks("openai", KEY_LEGACY), "legacy: ChatGptAPI.ini's key is locked as the OpenAI key")
    T_Check(!FileExist(legacy), "legacy: and the file is deleted")
    T_Eq(r["notice"], T_A(1, "", "sidekick"), "legacy: the notice that the key was moved")
    T_Same(SK_Key("openai"), KEY_LEGACY, "legacy: the key is read from the locked file")

    T_Reset()
    T_WriteLocked(Map("openai", SK_Lock(O1)))
    T_WriteText(legacy, "[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`n")
    r := SK_ImportOwn()
    T_Check(T_LockedUnlocks("openai", O1) && !FileExist(legacy), "legacy: an OpenAI key already locked is not overwritten; the old file goes")

    T_Reset()
    IniWrite(O2, ini, "Keys", "openai")
    T_WriteText(legacy, "[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`n")
    r := SK_ImportOwn()
    T_Check(T_LockedUnlocks("openai", O2) && !FileExist(legacy) && IniRead(ini, "Keys", "openai", "?") = "",
        "legacy: settings.ini's OpenAI key comes first, as it always did; both copies go")

    T_Reset()
    T_WriteText(legacy, "[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`nModel=gpt-4`r`n[Window]`r`nX=10`r`n")
    r := SK_ImportOwn()
    T_Check(T_LockedUnlocks("openai", KEY_LEGACY) && FileExist(legacy), "legacy: a file that holds more than the key is not deleted")
    T_Check(IniRead(legacy, "ChatGptAPI", "API_Key", "?") = "" && IniRead(legacy, "ChatGptAPI", "Model", "") = "gpt-4" && IniRead(legacy, "Window", "X", "") = "10",
        "legacy: only its key is blanked")
    T_Check(!InStr(T_Text(legacy), KEY_LEGACY, true), "legacy: no key text left in it")

    T_Reset()
    T_WriteLocked(Map("openai", T_LockWithEntropy(KEY_ELSE)))
    T_WriteText(legacy, "[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`n")
    before := T_Bytes(legacy)
    r := SK_ImportOwn()
    T_Check(T_SameBytes(before, T_Bytes(legacy)), "legacy: kept while the locked OpenAI key can't be unlocked")

    T_Reset()
    T_WriteText(legacy, "[ChatGptAPI]`r`nAPI_Key=`r`n")
    r := SK_ImportOwn()
    T_Check(!FileExist(legacy) && r["notice"] = "" && !FileExist(SK_LockedFile()), "legacy: a file with no key in it is removed without a word")
}

; Entries Sidekick does not know survive its writes.
T_Unknown() {
    T_Reset()
    acme := "trados:custom_openai:Acme server"
    T_WriteLocked(Map(acme, SK_Lock(KEY_ACME), "workbench:custom_openai:PROJ-001", SK_Lock(KEY_WB), "deepl", SK_Lock(DL)))
    T_WritePlain(Map("grok", "xai-test-PROJ-001", "openai", O2))
    before := T_LockedRaw()
    T_Check(SK_KeySet("openai", O1), "unknown: a save")
    after := T_LockedRaw()
    kept := true
    for id, blob in before
        kept := kept && after.Has(id) && after[id] == blob
    T_Check(kept, "unknown: every entry Sidekick does not know is kept, unchanged")
    T_Check(InStr(T_Text(SK_LockedFile()), '"' acme '"', true), "unknown: ids kept as spelt")
    T_Check(T_PlainRaw().Has("grok") && !T_PlainRaw().Has("openai"), "unknown: and in a plain file still there")
    T_Same(SK_Key(acme), KEY_ACME, "unknown: a private id is looked up as given")
    T_Eq(SK_Name(acme), "Acme server", "unknown: and named by its profile")
}

; Nothing goes to a provider in place of a key that can't be read.
T_NoBlankKey() {
    T_Reset()
    T_WriteLocked(Map("claude", T_LockWithEntropy(K1), "openai", T_LockWithEntropy(O1), "deepl", T_LockWithEntropy(DL)))
    IniWrite(KEY_LEGACY, A_ScriptDir "\ChatGptAPI.ini", "ChatGptAPI", "API_Key")
    IniWrite(KEY_OLD, SettingsFile(), "Keys", "anthropic")
    AI_ProvidersReload()

    IniWrite("anthropic", SettingsFile(), "AI", "Provider")
    cfg := AI_Config()
    T_Same(cfg["key"], "", "AI action: no key for Anthropic, not settings.ini's older one")
    T_Eq(cfg["keyproblem"], T_M2("Anthropic"), "AI action: M2 instead of a request")

    IniWrite("openai", SettingsFile(), "AI", "Provider")
    cfg := AI_Config()
    T_Same(cfg["key"], "", "AI action: no fall-back to ChatGptAPI.ini past an OpenAI key that can't be read")
    T_Eq(cfg["keyproblem"], T_M2("OpenAI"), "AI action: M2 for OpenAI")

    T_WriteLocked(Map("claude", T_LockWithEntropy(K1), "deepl", T_LockWithEntropy(DL)))
    cfg := AI_Config()
    T_Same(cfg["key"], KEY_LEGACY, "AI action: control - with no OpenAI key at all, ChatGptAPI.ini still works until it is imported")
    T_Eq(cfg["keyproblem"], "", "AI action: control - nothing to say")

    active := Map()
    for e in QT_ActiveEngines()
        active[e["id"]] := e
    T_Check(active.Has("deepl"), "QuickTrans: an engine whose key can't be read stays in, to say so")
    T_Check(!active.Has("microsoft"), "QuickTrans: an engine with no key at all is left out, as before")
    try {
        QT_BuildRequest(active["deepl"], "Acme", "en", "nl")
        T_Check(false, "QuickTrans: no DeepL request is built")
    } catch Error as err {
        T_Eq(err.Message, T_M2("DeepL"), "QuickTrans: no DeepL request; its row says M2")
    }

    ollama := T_Engine("ollama")
    T_WriteText(SK_LockedFile(), "{ damaged")
    r := QT_BuildRequest(ollama, "Acme", "en", "nl")
    T_Check(!r["headers"].Has("Authorization"), "QuickTrans: Ollama needs no key, so a damaged key file does not stop it")
    T_WriteLocked(Map("ollama", T_LockWithEntropy("ollama-test-PROJ-001")))
    try {
        QT_BuildRequest(ollama, "Acme", "en", "nl")
        T_Check(false, "QuickTrans: no Ollama request without its stored key")
    } catch Error as err {
        T_Eq(err.Message, T_M2("Ollama"), "QuickTrans: but its own key that can't be read does")
    }
    try FileDelete(A_ScriptDir "\ChatGptAPI.ini")
}

; The providers window, built but never shown: M1 under the box, nothing over
; it, Models refuses, Save keeps the key, a pasted key replaces it, a save
; that fails is shown as one.
T_Window() {
    T_Reset()
    elsewhere := T_LockWithEntropy(K1)
    T_WriteLocked(Map("claude", elsewhere, "openai", SK_Lock(O1)))
    IniWrite(KEY_OLD, SettingsFile(), "Keys", "anthropic")
    AI_ProvidersReload()

    PR_Build()
    row := PR_Rows["anthropic"]
    T_Eq(row["note"], T_M1("Anthropic"), "window: M1 for the key that can't be read")
    T_Check(row.Has("noteCtl") && row["noteCtl"].Text == T_M1("Anthropic"), "window: shown, in full")
    row["masked"].GetPos(, &ky, , &kh)
    row["noteCtl"].GetPos(, &ny, , &nh)
    PR_Rows["openai"]["on"].GetPos(, &oy)
    T_Check(ny >= ky + kh, "window: under the key box")
    T_Check(nh > 20 && oy >= ny + nh, "window: wrapped, with the next row below it, not over it")
    T_Eq(PR_KeyValue(row), "", "window: the box is empty - settings.ini's older key is not shown")
    T_Eq(GetKey(PR_Rows["openai"], "note", ""), "", "window: no note for a key that reads")
    T_Eq(PR_CannotAsk("anthropic"), T_M1("Anthropic"), "window: Models asks nothing, and says why")
    quiet := true
    for hwnd, ctl in PR_Gui
        quiet := quiet && ctl.Type != "Link" && !InStr(ctl.Text, "stored more safely")
    T_Check(quiet, "window: the providers window itself no longer holds the import's notice")
    ; The notice window, built as PR_OfferKeyNotice builds it, but not shown.
    SK_RememberMoved(["claude", "gemini"], [], "", "shared")
    said := SK_PendingNotice()
    PR_BuildKeyNotice(said, PR_Gui)
    T_NoticeShown(said, "notice window")
    T_Check(DllCall("GetWindow", "Ptr", PR_Notice.Hwnd, "UInt", 4, "Ptr") = PR_Gui.Hwnd, "notice window: owned by the window it is shown over")
    T_Check(FileExist(SK_MovedNoteFile()) != "", "notice window: while it is open the note is still there")
    PR_KeyNoticeDone()
    T_Check(PR_Notice = "" && SK_PendingNotice() = "" && !FileExist(SK_MovedNoteFile()),
        "notice window: OK, Enter, Esc or the close box closes it, and only then has the notice been seen")
    PR_KeyNoticeDone()
    T_Check(PR_Notice = "", "notice window: closing twice does nothing")

    ; Never over another program: this window is not the one in front (it
    ; is not even on screen), so nothing is shown and nothing is lost.
    SK_RememberMoved(["claude"], [], "", "shared")
    PR_OfferKeyNotice(PR_Gui)
    T_Check(PR_Notice = "" && FileExist(SK_MovedNoteFile()) != "", "notice window: not offered over a window that is not in front; the note stays")

    ; The window it is over goes, and the notice with it, unclosed: not seen.
    under := Gui(, "a settings window")
    PR_BuildKeyNotice(SK_PendingNotice(), under)
    hwnd := PR_Notice.Hwnd
    under.Destroy()
    T_Check(!DllCall("IsWindow", "Ptr", hwnd) && FileExist(SK_MovedNoteFile()) != "" && SK_PendingNotice() != "",
        "notice window: when the window under it closes it goes too, and has not been seen")
    PR_OfferKeyNotice(PR_Gui)
    T_Check(PR_Notice = "", "notice window: and the next settings window can offer it again")
    SK_NoticeSeen(SK_PendingNotice())

    PR_Save()
    T_Check(InStr(PR_Status.Value, "Saved. ", true) = 1, "window: Save")
    T_Check(T_LockedRaw()["claude"] == elsewhere, "window: Save with the box empty keeps the locked entry")
    T_Eq(IniRead(SettingsFile(), "Keys", "anthropic", ""), KEY_OLD, "window: and leaves settings.ini's copy alone")
    T_Check(T_LockedUnlocks("openai", O1), "window: the keys that read are saved as before")
    T_Check(!FileExist(SK_File()), "window: no plain api-keys.json is created")

    row["masked"].Value := K2
    PR_Rows["deepl"]["masked"].Value := DL
    PR_Save()
    T_Check(T_LockedUnlocks("claude", K2) && T_LockedUnlocks("deepl", DL), "window: pasted keys are locked")
    T_Check(!row["noteCtl"].Visible && row["note"] = "", "window: and the note goes")
    T_Eq(IniRead(SettingsFile(), "Keys", "anthropic", "?") IniRead(SettingsFile(), "Keys", "deepl", ""), "", "window: Save writes no key to settings.ini, and blanks the old copy")
    for k in [K2, DL, O1]
        T_Check(!InStr(T_Text(SettingsFile()), k, true), "window: no key text in settings.ini after Save")
    T_Check(!FileExist(SK_File()), "window: still no plain api-keys.json")

    ; A save that cannot be written: the locked file is held, as another
    ; program might hold it. Each key waits a second for it. One key that
    ; replaces a key in use, and one for a provider that had none.
    PR_Rows["gemini"]["masked"].Value := GEM
    PR_Rows["anthropic"]["masked"].Value := K1
    before := T_Bytes(SK_LockedFile())
    hold := FileOpen(SK_LockedFile(), "r -rwd")
    try
        PR_Save()
    finally
        hold.Close()
    T_Check(InStr(PR_Status.Value, "Your Anthropic key could not be saved, so the key used before is still in use. Your Gemini key could not be saved. Try again in a moment. Everything else is saved. ", true) = 1,
        "window: a save that fails is shown as a failed save, naming the two keys that were changed and no other", PR_Status.Value)
    T_Check(!InStr(PR_Status.Value, K1, true) && !InStr(PR_Status.Value, GEM, true), "window: and no part of a key")
    T_Check(T_SameBytes(before, T_Bytes(SK_LockedFile())) && !FileExist(SK_File()) && IniRead(SettingsFile(), "Keys", "gemini", "") = "",
        "window: and nothing was written anywhere - not the locked file, not a plain file, not settings.ini")
    T_Same(SK_Key("anthropic"), K2, "window: the keys that worked still work")
    PR_Save()
    T_Check(InStr(PR_Status.Value, "Saved. ", true) = 1 && T_LockedUnlocks("gemini", GEM) && T_LockedUnlocks("claude", K1), "window: Save again, once the file is free, saves them")

    ; The sentence itself, the same in every Supervertaler product.
    T_Eq(SK_NotSaved([], []), "", "not saved: nothing to say when every key was saved")
    T_Eq(SK_NotSaved(["Anthropic"], []), "Your Anthropic key could not be saved, so the key used before is still in use.", "not saved: one key that was in use")
    T_Eq(SK_NotSaved(["OpenAI", "Anthropic"], []), "Your Anthropic and OpenAI keys could not be saved, so the keys used before are still in use.", "not saved: two, in alphabetical order")
    T_Eq(SK_NotSaved(["OpenAI", "DeepL", "Anthropic"], []), "Your Anthropic, DeepL and OpenAI keys could not be saved, so the keys used before are still in use.", "not saved: three, with a comma and one and")
    T_Eq(SK_NotSaved([], ["Gemini"]), "Your Gemini key could not be saved.", "not saved: a first key - no key was in use before, so that half is not said")
    T_Eq(SK_NotSaved([], ["Mistral", "Gemini"]), "Your Gemini and Mistral keys could not be saved.", "not saved: two first keys")
    PR_Close()

    ; With nothing wrong, the status line says where keys are kept.
    IniWrite("anthropic", SettingsFile(), "AI", "Provider")
    PR_Build()
    T_Check(InStr(PR_Status.Value, "Keys are saved on this computer only, locked to your Windows sign-in."), "window: the line saying where keys are kept (M3)", PR_Status.Value)
    PR_Close()
}

; Temporary files left by a killed write are swept once old; a fresh one is
; somebody's write in progress and stays. Beside the plain file too, where a
; product not yet updated leaves them: they hold plain keys.
T_Sweep() {
    T_Reset()
    SK_KeySet("anthropic", K1)
    old := SK_LockedFile() ".0123456789abcdef0123456789abcdef.tmp"
    fresh := SK_LockedFile() ".fedcba9876543210fedcba9876543210.tmp"
    FileAppend("x", old)
    FileSetTime(DateAdd(A_Now, -10, "Minutes"), old, "M")
    FileAppend("y", fresh)
    SK_KeySet("openai", O1)
    T_Check(!FileExist(old), "sweep: an abandoned temporary file is removed")
    T_Check(FileExist(fresh), "sweep: a fresh one is left alone")
    T_Check(T_LockedUnlocks("claude", K1), "sweep: the real file is intact")
    FileDelete(fresh)

    stale := SK_File() ".0123456789abcdef0123456789abcdef.tmp"
    FileAppend('{"claude": "' K2 '"}', stale)
    FileSetTime(DateAdd(A_Now, -10, "Minutes"), stale, "M")
    SK_ImportPlain()
    T_Check(!FileExist(stale), "sweep: the import removes an abandoned temporary file beside the plain file, which held a plain key")
}

; What it costs, for the hand-off: at today's size and at 100 times it.
T_Timing() {
    for n in [15, 1500] {
        T_Reset()
        entries := Map(), plain := Map()
        Loop n {
            id := (A_Index = 1) ? "claude" : "provider" A_Index
            key := "sk-test-" A_Index "-" StrReplace(Format("{:100}", ""), " ", "k")
            entries[id] := SK_Lock(key)
            plain[id] := key
        }
        T_WriteLocked(entries)
        t := T_Clock(), runs := (n > 100) ? 5 : 50
        Loop runs
            SK_Key("anthropic")
        perLookup := (T_Clock() - t) / runs
        t := T_Clock()
        Loop runs
            SK_ImportKeys()
        perStart := (T_Clock() - t) / runs
        FileDelete(SK_LockedFile())
        T_WritePlain(plain)
        t := T_Clock()
        r := SK_ImportPlain()
        perImport := T_Clock() - t
        T_Check(r["imported"] = n && !r["failed"] && !FileExist(SK_File()), "timing: an import of " n " keys locks them all and removes the file")
        t := T_Clock()
        SK_KeySet("anthropic", K1)
        perSave := T_Clock() - t
        T_Info(Format("{} entries: a lookup {:.2f} ms; a start with nothing to import {:.2f} ms; an import of all of them {:.0f} ms; a save {:.1f} ms", n, perLookup, perStart, perImport, perSave))
    }
    t := T_Clock(), blob := SK_Lock(K1)
    Loop 200
        SK_Unlock(blob, &k, &e)
    T_Info(Format("one unlock {:.2f} ms", (T_Clock() - t) / 200))
    T_Reset()
}

; The notice window that is built now (PR_Notice): the heading in bold, each
; paragraph whole in a box of its own, the link a real link to the Help page
; directly under the advice, then OK - in that order from the top, nothing
; over anything else, nothing cut off, no scroll bar.
T_NoticeShown(said, name) {
    heading := "", boxes := [], link := "", ok := ""
    for hwnd, ctl in PR_Notice {
        if (ctl.Type = "Text" && ctl.Visible && ctl.Text == said["heading"])
            heading := ctl
        else if (ctl.Type = "Edit")
            boxes.Push(ctl)
        else if (ctl.Type = "Link")
            link := ctl
        else if (ctl.Type = "Button")
            ok := ctl
    }
    T_Check(said["heading"] = "" || (heading != "" && T_IsBold(heading)), name ": its heading is shown, in bold")
    whole := (boxes.Length = said["paragraphs"].Length)
    bottom := 0
    if (heading != "") {
        heading.GetPos(, &y, , &h)
        bottom := y + h
    }
    lineHeight := 0
    for hwnd, ctl in PR_Notice
        if (ctl.Type = "Text" && !ctl.Visible)
            ctl.GetPos(, , , &lineHeight)
    linkPlaced := !said["link"]
    if whole {
        for box in boxes {
            box.GetPos(, &y, , &h)
            lines := SendMessage(0xBA, 0, 0, box)                       ; EM_GETLINECOUNT
            style := ControlGetStyle(box)
            whole := whole && StrReplace(box.Value, "`r") == said["paragraphs"][A_Index]
                  && (style & 0x800) && !(style & 0x200000)             ; read-only, no scroll bar
                  && h >= lines * lineHeight && y >= bottom
            bottom := y + h
            if (said["link"] && link != "" && A_Index = said["linkAfter"]) {
                link.GetPos(, &ly, , &lh)
                linkPlaced := ly >= bottom && ly - bottom <= 10 && InStr(said["paragraphs"][A_Index], "at the provider.")
                bottom := ly + lh
            }
        }
    }
    T_Check(whole, name ": every paragraph is there, whole, in order, with room for all its lines and no scroll bar")
    if said["link"] {
        T_Check(link != "" && link.Text == '<a href="https://docs.supervertaler.com/api-keys#your-keys-were-moved">Why, and how to do it</a>',
            name ": the link is a real link, with the Help page's address")
        T_Check(linkPlaced, name ": the link is directly under the advice, before whatever comes next")
    } else
        T_Check(link = "", name ": no link")
    okFine := false
    if (ok != "") {
        ok.GetPos(, &y)
        okFine := ok.Text = "OK" && y >= bottom && (ControlGetStyle(ok) & 0x1)   ; BS_DEFPUSHBUTTON: Enter presses it
    }
    T_Check(okFine, name ": OK is under everything, and is the button Enter presses")
}

T_IsBold(ctl) {
    font := SendMessage(0x31, 0, 0, ctl)                ; WM_GETFONT
    lf := Buffer(92, 0)
    DllCall("GetObjectW", "Ptr", font, "Int", 92, "Ptr", lf)
    return NumGet(lf, 16, "Int") >= 700                 ; LOGFONT.lfWeight
}

; The longest notice there can be, in its own window, whole: it must fit the
; height of every screen here.
T_NoticeFits() {
    T_Reset()
    long := "C:\Users\Acme Translations\SynologyDrive\Supervertaler\settings\api-keys.json"
    clash := 'Anthropic (written as "anthropic" and "claude"); xAI (written as "xai" and "grok")'
    parts := [SK_Part(true, "Your API key file holds two different keys for the same provider.",
                  "The file " long " holds two different keys for " clash ", so it has been left where it is and neither has been moved. Take out the one you do not use."
                  . " The other 12 keys in it are now kept on this computer, encrypted and locked to your Windows sign-in."
                  . " It replaced the Anthropic, DeepL, Gemini and OpenAI keys saved on this computer with the ones from the file.", SK_Advice(["shared"], 12)),
              SK_MovedPart(["sidekick"], 12, ""),
              SK_Part(true, "Sidekick's settings hold two different keys for the same provider.", "The file " long " holds two different keys for " clash ", so they have been left where they are and neither has been moved. Take out the one you do not use."),
              SK_NotMovedPart(long, "the Anthropic key did not read back from the locked key file")]
    longest := SK_Notice(parts, [long ".damaged-20261229-214134.json", long ".damaged-20261229-214135.json"])
    usual := SK_Notice([SK_MovedPart(["shared"], 8, "")], [])
    T_Eq(longest["linkAfter"], 2, "longest notice: one link, under the first advice")
    lowest := 100000
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, , &top, , &bot)
        lowest := Min(lowest, bot - top)
    }
    scale := A_ScreenDPI / 96
    owner := Gui(, "owner")
    for which, said in Map("longest notice", longest, "usual notice", usual) {
        PR_BuildKeyNotice(said, owner)
        T_NoticeShown(said, which)
        PR_Notice.Show("Hide AutoSize")
        DetectHiddenWindows(true)
        WinGetPos(, , &ow, &oh, PR_Notice.Hwnd)
        DetectHiddenWindows(false)
        T_Info(which " (" StrLen(said["notice"]) " characters, " said["paragraphs"].Length " paragraphs): its window is " ow " x " oh " px at " A_ScreenDPI
            . " dpi, which is " Round(ow / scale) " x " Round(oh / scale) " at 100%; the lowest screen's work area is " lowest " px, " Round(lowest / scale) " at 100%")
        T_Check(oh <= lowest, which ": its window fits the height of every screen on this computer, without scrolling")
        ; At 125% on a 1200-pixel-high screen the work area is 1140 px (912 at
        ; 100%), measured there earlier; that screen may not be connected now.
        T_Check(oh / scale <= 912, which ": and fits a screen 912 px high at 100% - the 1200-pixel screen at 125%")
        PR_KeyNoticeDone()
    }
    owner.Destroy()
}

; "Your keys were moved" can only be said by the start that moved them, so it
; is kept until the user has closed the notice: in a note beside the locked
; file, which every Supervertaler product reads and writes. Problems are
; found again at each start and are kept nowhere.
T_Kept() {
    note := SK_MovedNoteFile()
    replacedA := " It replaced the Anthropic key saved on this computer with the one from the file."
    T_Reset()
    T_Check(T_Dir(note) = T_Dir(SK_LockedFile()) && SubStr(note, -20) = "\api-keys.moved.json", "note: api-keys.moved.json, beside the locked file")
    T_WriteLocked(Map("claude", SK_Lock(K2)))
    T_WritePlain(Map("claude", K1, "openai", O1))
    first := SK_ImportKeys()
    T_Eq(first, T_A(2, replacedA), "note: the start that moved the keys has the notice")
    text := FileExist(note) ? FileRead(note, "UTF-8-RAW") : ""
    T_Check(InStr(text, '{"_comment":"Supervertaler: API keys were moved to the locked key file and the user has not been told yet. Provider ids and place names only, never a key. Removed once a product has shown the notice.",', true) = 1
         && InStr(text, '"providers":["claude","openai"],"replaced":["claude"],"places":["shared"],"damaged":null}', true),
        "note: the fields Plugin Core writes - provider ids, the ids whose saved key was replaced, where they were kept, no damaged file")
    T_Check(text != "" && !InStr(text, K1, true) && !InStr(text, O1, true) && !InStr(text, K2, true) && Ord(text) = 0x7B, "note: no key in it, and no byte-order mark")
    T_Eq(T_Count(T_Dir(note) "\*.tmp"), 0, "note: no temporary file left beside it")
    T_Restart()                                         ; Sidekick is closed, never having shown it
    T_Eq(SK_ImportKeys(), first, "note: the next start, with nothing to import, still has the notice, word for word")

    ; Another start moves more, from Sidekick's own settings: one notice.
    T_Restart()
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
    IniWrite(K1, SettingsFile(), "Keys", "anthropic")
    T_Eq(SK_ImportKeys(), T_A(3, replacedA, "shared sidekick"), "note: what a later start moves joins it - one notice, one count of providers")
    T_Check(InStr(FileRead(note, "UTF-8-RAW"), '"replaced":["claude"]', true), "note: and what was replaced earlier is still in it")
    T_Restart()
    T_Check(InStr(FileRead(note, "UTF-8-RAW"), '"places":["sidekick","shared"]', true), "note: and so is where they were kept - the shared file, and now Sidekick's own folder")
    T_Eq(SK_ImportKeys(), T_A(3, replacedA, "shared sidekick"), "note: after a restart the notice is the same, word for word - where the keys were is in the note")

    ; A problem found at a start stands beside it and is not kept.
    T_WriteText(SK_File(), "these are my keys")
    T_Restart()
    T_Eq(SK_ImportKeys(), T_A(3, replacedA, "shared sidekick") " " T_C(0, SK_File()), "note: a problem at a later start comes after it, in the same notice")
    pending := SK_PendingNotice()
    T_Check(pending["heading"] == "New: your API keys are now stored more safely." && pending["failed"] && pending["link"] && pending["linkAfter"] = 2,
        "note: the first heading is the heading; the problem's heading is a paragraph, after the link")
    SK_NoticeSeen(pending)
    T_Check(!FileExist(note) && SK_PendingNotice() = "", "note: seen - the note is gone, and the problem is not shown twice in one session")
    T_Restart()
    T_Eq(SK_ImportKeys(), T_C(0, SK_File()), "note: the problem is found again at the next start, the moved keys are not mentioned again")
    T_Check(!FileExist(note), "note: a problem alone writes no note")

    ; Another product moves keys while a notice about a problem is on screen:
    ; closing that notice does not take the other's note with it, unseen.
    pending := SK_PendingNotice()
    SK_RememberMoved(["mistral"], [], "", "shared")
    SK_NoticeSeen(pending)
    T_Check(FileExist(note) != "" && SK_PendingNotice()["notice"] == T_A(1), "note: one written after the notice on screen was made is not removed by closing that notice")
    ; Another product shows it first: Sidekick has nothing left to say.
    FileDelete(note)
    T_Eq(SK_PendingNotice(), "", "note: shown by another product meanwhile (the note is gone) - Sidekick does not show it again")
    FileDelete(SK_File())

    ; Only Sidekick's own copies: the words for Sidekick's folder, also after
    ; a restart and in any other product.
    T_Reset()
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
    T_Eq(SK_ImportKeys(), T_A(1, "", "sidekick"), "note: Sidekick's own copies alone - 'in Sidekick's own folder'")
    T_Check(InStr(FileRead(note, "UTF-8-RAW"), '"providers":["gemini"],"replaced":[],"places":["sidekick"],"damaged":null}', true), "note: and they are in the same note, with the place")
    T_Restart()
    T_Eq(SK_ImportKeys(), T_A(1, "", "sidekick"), "note: and after a restart it still says 'in Sidekick's own folder'")
    T_Eq(SK_PendingNotice()["notice"], "New: your API key is now stored more safely. Until now it was also kept as readable text in Sidekick's own folder. It is now kept only on this computer, encrypted and locked to your Windows sign-in. Your key was moved and the old copy was removed. Nothing changes in how you work. If that folder has ever been synced, shared or copied to another computer or a cloud service, the old copy may still exist there, so it is worth replacing that key at the provider.",
        "note: one key from Sidekick's folder, to the letter")

    ; The note cannot be written (something else has its name): the notice
    ; is there for this session, and seen is seen.
    T_Reset()
    DirCreate(note)
    try {
        T_WritePlain(Map("claude", K1))
        said := SK_ImportKeys()
        T_Check(said == T_A(1) && !FileExist(SK_File()) && T_LockedUnlocks("claude", K1), "note: it cannot be written - the keys are moved all the same, and the notice is there for this session")
        T_Check(InStr(T_LogText(), "could not be kept for later"), "note: and the log says it could not be kept")
        SK_NoticeSeen(SK_PendingNotice())
        T_Eq(SK_PendingNotice(), "", "note: seen in that session, it is not shown again")
    } finally
        DirDelete(note)

    ; Seen, but the note cannot be removed: shown once more, not lost.
    T_Reset()
    T_WritePlain(Map("claude", K1))
    said := SK_ImportKeys()
    FileSetAttrib("+R", note)
    try {
        SK_NoticeSeen(SK_PendingNotice())
        T_Check(SK_PendingNotice()["notice"] == said && InStr(T_LogText(), "will be shown once more"), "note: it cannot be removed - shown once more, and logged")
    } finally
        FileSetAttrib("-R", note)
    SK_NoticeSeen(SK_PendingNotice())
    T_Check(!FileExist(note), "note: and removed the next time")

    ; A note that is nonsense: no notice, no error, and the next move
    ; replaces it.
    T_Reset()
    for junk in ["nonsense", "{", "[1,2]", '{"providers": "claude"}', '{"providers": [1, {"a": 2}, "  "], "replaced": 3}', '{"providers": []}', ""] {
        T_WriteText(note, junk)
        T_Eq(SK_PendingNotice(), "", "note: nonsense in it " T_Show(junk) " is no notice and no error")
    }
    T_WritePlain(Map("claude", K1))
    T_Eq(SK_ImportKeys(), T_A(1), "note: and the next move writes a good one over it")

    ; A note as Plugin Core writes it, spaces and all.
    T_Reset()
    T_WriteText(note, '{"_comment": "x", "providers": ["claude", "openai", "Claude"], "replaced": ["claude"], "damaged": null}')
    T_Eq(SK_PendingNotice()["notice"], T_A(2, replacedA), "note: one written elsewhere is read - each provider once, whatever its case")
    aside := "C:\\Users\\Acme\\AppData\\Roaming\\Supervertaler\\api-keys.locked.json.damaged-20261229-214134.json"
    T_WriteText(note, '{"providers": ["deepl"], "replaced": [], "damaged": "' aside '"}')
    T_Eq(SK_PendingNotice()["notice"], T_A(1) " " T_M6(StrReplace(aside, "\\", "\")), "note: a damaged locked file set aside on the way is named last")
    SK_NoticeSeen(SK_PendingNotice())
    T_Places()
}

; Where the keys were kept is in the note, and the words follow from the set
; of places - the same whoever shows the notice, and whenever.
T_Places() {
    note := SK_MovedNoteFile()
    T_Reset()
    three := '"providers": ["claude", "openai", "gemini"], "replaced": []'
    for places in ["shared", "data", "shared data", "sidekick", "memoq", "shared sidekick", "data sidekick", "data memoq", "shared memoq",
                   "sidekick memoq", "memoq sidekick data", "shared data sidekick memoq"] {
        for n, ids in Map(3, three, 1, '"providers": ["deepl"], "replaced": []') {
            T_WriteText(note, '{' ids ', "places": ["' StrReplace(places, " ", '", "') '"], "damaged": null}')
            said := SK_PendingNotice()
            T_Eq(said["notice"], T_A(n, "", places), "places: " places ", " n (n = 1 ? " key" : " keys"))
            if (places = "memoq")
                T_Check(said["paragraphs"].Length = 1 && !said["link"] && said["linkAfter"] = 0, "places: memoQ's settings only, " n " - one paragraph, no advice, no link")
            else
                T_Check(said["paragraphs"].Length = 2 && said["link"] && said["linkAfter"] = 2, "places: " places ", " n " - the advice, and the link under it")
        }
    }
    ; To the letter, apart from the helper above.
    T_WriteText(note, '{' three ', "places": ["memoq"], "damaged": null}')
    said := SK_PendingNotice()
    T_Eq(said["notice"], "New: your API keys are now stored more safely. Until now they were also kept as readable text in the settings of Supervertaler for memoQ on this computer. They are now kept only on this computer, encrypted and locked to your Windows sign-in. Your 3 keys were moved and the old copies were removed. Nothing changes in how you work.",
        "places: memoQ's settings only, to the letter - nothing about replacing keys")
    PR_BuildKeyNotice(said)
    T_NoticeShown(said, "notice without advice")
    PR_KeyNoticeDone()
    T_WriteText(note, '{' three ', "places": ["sidekick", "data", "memoq"], "damaged": null}')
    T_Eq(SK_PendingNotice()["notice"], "New: your API keys are now stored more safely. Until now they were also kept as readable text in your Supervertaler data folder, in Sidekick's own folder and in the settings of Supervertaler for memoQ on this computer. They are now kept only on this computer, encrypted and locked to your Windows sign-in. Your 3 keys were moved and the old copies were removed. Nothing changes in how you work. If either folder has ever been synced, shared or copied to another computer or a cloud service, the old copies may still exist there, so it is worth replacing those keys at the provider.",
        "places: all three, to the letter")
    T_WriteText(note, '{' three ', "places": ["memoq", "sidekick"], "damaged": null}')
    T_Check(InStr(SK_PendingNotice()["notice"], "in Sidekick's own folder and in the settings of Supervertaler for memoQ on this computer. ", true)
         && InStr(SK_PendingNotice()["notice"], " If Sidekick's own folder has ever been synced,", true), "places: Sidekick's folder and memoQ's settings - 'If Sidekick's own folder…'")

    ; No places, none this build knows, other spellings.
    for places, where in Map('', "shared", ', "places": []', "shared", ', "places": "sidekick"', "shared", ', "places": ["attic", 7, " "]', "shared",
                             ', "places": ["SideKick", "sidekick", "MEMOQ"]', "sidekick memoq", ', "places": ["attic", "sidekick"]', "sidekick") {
        T_WriteText(note, '{' three places ', "damaged": null}')
        T_Eq(SK_PendingNotice()["notice"], T_A(3, "", where), "places: a note with " (places = "" ? "no places" : SubStr(places, 3)) " reads as " where)
    }

    ; Adding: a note without places was about the shared file; a place this
    ; build does not know goes back as it was.
    T_WriteText(note, '{' three '}')
    SK_RememberMoved(["gemini", "deepl"], [], "", "sidekick")
    text := FileRead(note, "UTF-8-RAW")
    T_Check(InStr(text, '"providers":["gemini","deepl","claude","openai"],"replaced":[],"places":["sidekick","shared"],"damaged":null}', true), "places: added to a note without places - it was about the shared file, and each provider is there once")
    T_WriteText(note, '{' three ', "places": ["Attic", "memoq", "cellar"], "damaged": null}')
    SK_RememberMoved(["claude"], [], "", "sidekick")
    text := FileRead(note, "UTF-8-RAW")
    T_Check(InStr(text, '"places":["sidekick","memoq","Attic","cellar"]', true), "places: a place this build does not know is written back unchanged")
    T_Eq(SK_PendingNotice()["notice"], T_A(3, "", "sidekick memoq"), "places: and is left out of the words")
    SK_RememberMoved(["claude"], [], "", "sidekick")
    SK_RememberMoved(["claude"], [], "", "shared")
    T_Check(InStr(FileRead(note, "UTF-8-RAW"), '"places":["shared","sidekick","memoq","Attic","cellar"]', true), "places: each place once, however often it is added")
    T_Check(!FileExist(SK_LockedFile()), "hold: the locked file made for the hold is removed again, still empty")
    T_Eq(T_Count(T_Dir(note) "\*.tmp"), 0, "hold: no temporary file left")

    ; The note is added to while the locked file is held: with another
    ; holder, the add waits its turn, and is written all the same.
    T_Reset()
    T_Check(SK_KeySet("openai", O1), "hold: set-up - a locked file")
    before := FileRead(SK_LockedFile(), "RAW")
    held := FileOpen(SK_LockedFile(), "r -rwd")
    t := A_TickCount
    SK_RememberMoved(["claude"], [], "", "sidekick")
    waited := A_TickCount - t
    held.Close()
    T_Check(waited >= 500, "hold: with the locked file held elsewhere, adding to the note waits for it (" waited " ms)")
    T_Eq(SK_PendingNotice()["notice"], T_A(1, "", "sidekick"), "hold: and when it cannot be had, the note is written all the same")
    t := A_TickCount
    SK_RememberMoved(["gemini"], [], "", "sidekick")
    T_Check(A_TickCount - t < 400, "hold: with nobody else holding it, no wait (" (A_TickCount - t) " ms)")
    after := FileRead(SK_LockedFile(), "RAW")
    T_Check(before.Size = after.Size && DllCall("msvcrt\memcmp", "Ptr", before, "Ptr", after, "UPtr", before.Size, "Cdecl Int") = 0 && T_LockedUnlocks("openai", O1),
        "hold: the locked file itself is not changed by it")
    SK_NoticeSeen(SK_PendingNotice())
}

; The tray menu's line while a notice is waiting. The menu is never opened
; here, and the line is never chosen with a notice waiting: that would put a
; window on screen.
T_Tray() {
    T_Reset()
    PR_TrayRefresh()
    T_Check(PR_TrayLine = "" && !T_InTray(PR_TRAY_MOVED) && !T_InTray(PR_TRAY_PROBLEM), "tray: nothing waiting, no line")
    SK_RememberMoved(["claude"], [], "", "shared")
    PR_TrayClicked(0, 0x202)
    T_Check(PR_TrayLine = "", "tray: a left click does not look")
    PR_TrayClicked(0, 0x204)
    T_Check(PR_TrayLine == "Your API keys were moved – read more…" && T_InTray(PR_TrayLine), "tray: keys moved (by any product) - the line is there when the icon is right-clicked")
    PR_TrayRefresh()
    T_Check(T_InTray(PR_TRAY_MOVED), "tray: asked again, it is still one line")
    PR_BuildKeyNotice(SK_PendingNotice())
    T_Check(!DllCall("GetWindow", "Ptr", PR_Notice.Hwnd, "UInt", 4, "Ptr"), "tray: the notice window it opens stands on its own")
    T_NoticeShown(PR_NoticeSaid, "tray notice")
    T_Check(T_InTray(PR_TRAY_MOVED), "tray: the line stays while the notice is open")
    PR_KeyNoticeDone()
    T_Check(PR_TrayLine = "" && !T_InTray(PR_TRAY_MOVED) && !FileExist(SK_MovedNoteFile()), "tray: closed - seen, and the line is gone")

    ; A problem only: its own words.
    T_WriteText(SK_File(), "these are my keys")
    SK_ImportKeys()
    PR_TrayRefresh()
    T_Check(PR_TrayLine == "A problem with your API keys – read more…" && T_InTray(PR_TrayLine), "tray: a problem alone has a line of its own")
    SK_RememberMoved(["openai"], [], "", "shared")
    PR_TrayRefresh()
    T_Check(PR_TrayLine == PR_TRAY_MOVED && T_InTray(PR_TRAY_MOVED) && !T_InTray(PR_TRAY_PROBLEM), "tray: keys moved as well - one line, for the moved keys")
    FileDelete(SK_File())

    ; Another product showed it meanwhile: choosing the line shows nothing.
    SK_NoticeSeen(SK_PendingNotice())
    T_Check(T_InTray(PR_TRAY_MOVED), "tray: (the line is still there, the menu not having been opened since)")
    PR_TrayShow()
    T_Check(PR_Notice = "" && PR_TrayLine = "" && !T_InTray(PR_TRAY_MOVED), "tray: chosen after another product showed the notice - no window, and the line goes")
}

T_InTray(label) {
    try {
        A_TrayMenu.Rename(label, label)
        return true
    } catch
        return false
}

; ---------------------------------------------------------------------------
; Phases run between Plugin Core steps (the runner does those).
; ---------------------------------------------------------------------------

; Sidekick locks; core then reads them.
T_CrossLock() {
    T_Reset()
    T_Check(SK_KeySet("anthropic", K1) && SK_KeySet("openai", UNI) && SK_KeySet("deepl", DL) && SK_KeySet("google", GT) && SK_KeySet("custom", KEY_CU),
        "cross: Sidekick saves five keys, one not plain ASCII, one for its custom endpoint")
}

; Core has locked gemini and a Trados profile key; Sidekick reads them, and its
; own save keeps core's entries.
T_CrossRead() {
    acme := "trados:custom_openai:Acme & <PROJ-001>'s server"
    T_Same(SK_Key("gemini"), GEM, "cross: Sidekick reads a key core locked")
    T_Same(SK_Key("anthropic"), K1, "cross: and its own, after core rewrote the file")
    T_Same(SK_Key("openai"), UNI, "cross: the key that is not plain ASCII too")
    T_Same(SK_Key("custom"), KEY_CU, "cross: and its custom endpoint's key, which core keeps as custom_openai")
    T_Check(T_LockedUnlocks(acme, KEY_ACME), "cross: and core's Trados profile key, under its private id")
    before := T_LockedRaw()[acme]
    T_Check(SK_KeySet("mistral", MI), "cross: Sidekick saves another")
    T_Check(T_LockedRaw()[acme] == before, "cross: core's private entry survives Sidekick's rewrite")
    T_Check(!FileExist(SK_File()), "cross: neither product has made a plain file")
}

; Re-renders the locked file core wrote, for the runner to compare byte for
; byte with core's own.
T_Render() {
    if !SK_ParseLocked(T_Text(SK_LockedFile()), &entries) {
        T_Check(false, "render: core's file parses")
        return
    }
    out := SK_RenderLocked(entries)
    f := FileOpen(T_Root "\sidekick-render.json", "w", "UTF-8-RAW")
    f.Write(out)
    f.Close()
    T_Check(true, "render: " entries.Count " entries written for comparison")
}

; Sidekick's sentences for a key that can't be read and for a damaged file,
; for the runner to compare with core's.
T_Messages() {
    T_Reset()
    ids := ["anthropic", "openai", "gemini", "mistral", "deepseek", "openrouter"]
    m := Map()
    for id in ids
        m[SK_Id(id)] := T_LockWithEntropy("sk-test-" id "-PROJ-001")
    T_WriteLocked(m)
    out := ""
    for id in ids {
        found := SK_Find(id)
        out .= "refused`t" SK_Id(id) "`tM1`t" SK_Note(found, id) "`n"
        out .= "refused`t" SK_Id(id) "`tM2`t" SK_Problem(found, id) "`n"
    }
    T_WriteText(SK_LockedFile(), "{ damaged")
    for id in ids {
        found := SK_Find(id)
        out .= "damaged`t" SK_Id(id) "`tM1`t" SK_Note(found, id) "`n"
        out .= "damaged`t" SK_Id(id) "`tM2`t" SK_Problem(found, id) "`n"
    }
    T_Reset()
    for id in ids
        out .= "none`t" SK_Id(id) "`tM2`t" SK_NoKey(id) "`n"
    FileAppend(out, T_Root "\sidekick-messages.txt", "UTF-8-RAW")
    T_Check(StrSplit(Trim(out, "`n"), "`n").Length = 30, "messages: 30 sentences written for comparison")

    ; The name each provider goes by in a sentence about its key, and how
    ; several are joined, for comparison with core's ProviderName(s).
    out := "", all := []
    for id in ["anthropic", "claude", "openai", "gemini", "grok", "xai", "mistral", "deepseek", "openrouter", "custom", "custom_openai",
               "ollama", "deepl", "google", "microsoft", "trados:custom_openai:Acme server"] {
        out .= id "`t" SK_Name(SK_Id(id)) "`n"
        all.Push(SK_Name(SK_Id(id)))
    }
    out .= "*1`t" SK_NameList([SK_Name("openai")], &n) "`n"
    out .= "*2`t" SK_NameList([SK_Name("openai"), SK_Name("claude")], &n) "`n"
    out .= "*all`t" SK_NameList(all, &n) "`n"
    FileAppend(out, T_Root "\sidekick-names.txt", "UTF-8-RAW")
}

; The runner has put a plain file (and perhaps a locked one) in place, the
; same ones it gave core. Sidekick imports and writes down what it said and
; what the locked file then unlocks to, for the runner to compare.
T_Notices() {
    r := SK_ImportPlain()
    T_WriteTold(r, "notice`t" r["notice"] "`nfailed`t" r["failed"] "`nimported`t" r["imported"] "`nplain`t" (FileExist(SK_File()) ? 1 : 0) "`n")
    T_Check(true, "notices: an import, written down for comparison")
}

T_WriteTold(r, out) {
    out .= "heading`t" r["heading"] "`nlinktext`t" (r["link"] ? SK_KeysMovedLinkText : "") "`nlinkurl`t" (r["link"] ? SK_KeysMovedUrl : "")
         . "`nlinkafter`t" r["linkAfter"] "`n"
    for text in r["paragraphs"]
        out .= "paragraph" A_Index "`t" text "`n"
    FileAppend(out, T_Root "\sidekick-notice.txt", "UTF-8-RAW")
}

; The shared note, between this process and Plugin Core in the runner.
; note-show: what Sidekick would show now, written down; nothing changes.
T_NoteShow() {
    said := SK_PendingNotice()
    if (said != "")
        T_WriteTold(said, "notice`t" said["notice"] "`nfailed`t" said["failed"] "`nimported`t" SK_MovedNote()["providers"].Length "`n")
    T_Check(true, "note: what Sidekick would show, written down for comparison")
}

; note-seen: the user closes Sidekick's notice.
T_NoteSeen() {
    said := SK_PendingNotice()
    T_Check(said != "" && said["moved"], "note: Sidekick has the notice to show")
    SK_NoticeSeen(said)
}

; note-own: Sidekick moves a key out of its own settings.
T_NoteOwn() {
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
    SK_ImportKeys()
    T_Check(T_LockedUnlocks("gemini", GEM) && IniRead(SettingsFile(), "Keys", "gemini", "?") = "", "note: Sidekick's own copy of a key is moved")
}

; note-import: a start of Sidekick, with whatever the runner has put in the
; plain file and in settings.ini.
T_NoteImport() {
    SK_ImportKeys()
    T_Check(true, "note: Sidekick starts and imports what is there")
}

; note-race: this Sidekick adds thirty providers to the note, one at a time,
; while other Sidekicks and Plugin Core do the same.
T_NoteRace() {
    FileAppend("ready", T_Root "\race.ready" T_Tag)
    t := A_TickCount
    while !FileExist(T_Root "\race.go") && A_TickCount - t < 15000
        Sleep(1)
    Loop 30
        SK_RememberMoved(["race-sk" T_Tag "-" A_Index], [], "", T_Tag = "c" ? "shared" : "sidekick")
    T_Check(SK_MovedUnsaved = "", "note race: every one of this Sidekick's 30 additions was written")
}

; The runner has put a plain file in place; Sidekick saves beside it, as core
; did beside the same file, for the runner to compare what is left.
T_PlainRender() {
    T_Check(SK_KeySet("anthropic", K2), "plain file: Sidekick saves beside it")
}

T_HeldSetup() {
    T_Reset()
    T_Check(SK_KeySet("openai", O1), "held: set-up - one key locked")
    T_WritePlain(Map("claude", K1, "deepl", DL))
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
}

; The runner holds the locked file the whole time: nothing can be locked.
T_HeldLocked() {
    path := SK_LockedFile()
    plainBefore := T_Bytes(SK_File())

    t := A_TickCount
    r := SK_ImportPlain()
    waited := A_TickCount - t
    T_Check(r["failed"] && r["imported"] = 0, "locked file can't be written: the import reports it")
    T_Eq(r["notice"], T_E(SK_File(), "the locked key file could not be written"), "locked file can't be written: said so, with the reason")
    T_Check(waited >= 900, "locked file can't be written: after waiting out a writer for about a second (" waited " ms)")
    T_Check(T_SameBytes(plainBefore, T_Bytes(SK_File())), "locked file can't be written: the plain file stays, byte for byte")
    T_Same(SK_Key("anthropic"), K1, "locked file can't be written: its key is still read from it")
    T_Same(SK_Key("deepl"), DL, "locked file can't be written: every one of them")

    found := SK_Find("openai")
    T_Eq(found["status"] "/" found["why"], "unreadable/unavailable", "locked file can't be written: a key only it holds is unreadable just now, not absent")
    T_Eq(SK_Problem(found, "openai"), "Can't use your OpenAI key " T_Dash " the file holding your locked API keys could not be opened: "
        . path ". Try again in a moment.", "locked file can't be written: M2 says so")
    T_Eq(SK_Note(found, "openai"), "Your OpenAI key can't be read just now " T_Dash " the file holding your locked API keys could not be opened: "
        . path ".", "locked file can't be written: M1 says so")

    T_Check(!SK_KeySet("anthropic", K2), "locked file can't be written: a save is reported as failed")
    T_Check(T_SameBytes(plainBefore, T_Bytes(SK_File())), "locked file can't be written: and has taken nothing out of the plain file")
    T_Same(SK_Key("anthropic"), K1, "locked file can't be written: the key that worked still works")
    T_Check(!SK_KeySet("mistral", MI), "locked file can't be written: a new key is not saved either")
    T_Check(!SK_KeySet("deepl", ""), "locked file can't be written: nor is a removal")
    T_Same(SK_Key("deepl"), DL, "locked file can't be written: the key that was to go is still there, as reported")

    r := SK_ImportOwn()
    T_Check(r["failed"], "locked file can't be written: Sidekick's own copies are not imported")
    T_Eq(IniRead(SettingsFile(), "Keys", "gemini", ""), GEM, "locked file can't be written: settings.ini keeps its key")
    T_Same(SK_Key("gemini"), GEM, "locked file can't be written: and it is still read from there")
    T_Eq(T_Count(T_Dir(SK_File()) "\*"), 1, "locked file can't be written: nothing new in the data folder")
}

T_AfterHeld() {
    said := SK_ImportKeys()
    T_Eq(said, T_A(3, "", "shared sidekick"), "locked file can't be written: the next start finishes both imports")
    T_Check(T_LockedUnlocks("claude", K1) && T_LockedUnlocks("deepl", DL) && T_LockedUnlocks("gemini", GEM) && T_LockedUnlocks("openai", O1), "locked file can't be written: every key is locked now")
    T_Check(!FileExist(SK_File()) && IniRead(SettingsFile(), "Keys", "gemini", "?") = "", "locked file can't be written: and the plain copies are gone")
    T_WritePlain(Map("mistral", MI))
}

; The runner holds the plain file the whole time.
T_HeldPlain() {
    before := T_Bytes(SK_LockedFile())
    r := SK_ImportPlain()
    T_Check(r["failed"] && T_SameBytes(before, T_Bytes(SK_LockedFile())), "plain file in use: the import reports it and changes nothing")
    T_Eq(r["notice"], T_E(SK_File(), "the file could not be opened: The process cannot access the file because it is being used by another process"), "plain file in use: said so, with Windows' reason")
    T_Same(SK_Key("anthropic"), K1, "plain file in use: a key the locked file holds is read all the same")
    found := SK_Find("mistral")
    T_Eq(found["status"] "/" found["why"], "unreadable/plain", "plain file in use: a key it may hold is unreadable just now, not absent")
    T_Eq(SK_Problem(found, "mistral"), "Can't use your Mistral key " T_Dash " the API key file " SK_File()
        . " could not be read (another program has it open, or you have no permission to read it). Try again in a moment.", "plain file in use: M2 names the file")
    T_Eq(SK_Note(found, "mistral"), "Your Mistral key can't be read just now " T_Dash " the API key file " SK_File()
        . " could not be read (another program has it open, or you have no permission to read it).", "plain file in use: M1 names the file")
    T_Check(!SK_KeySet("mistral", "mistral-test-Other-PROJ-001"), "plain file in use: a save that cannot see what the file holds is refused")
    T_Check(T_SameBytes(before, T_Bytes(SK_LockedFile())), "plain file in use: and locks nothing")
}

; The locked file can be written but not read back: the runner has taken away
; the right to read files in its folder.
T_AclSetup() {
    T_Reset()
    T_WritePlain(Map("claude", K1))
    T_Check(FileExist(SK_File()) != "", "read-back fails: set-up - a plain file with one key")
}

T_Acl() {
    plainBefore := T_Bytes(SK_File())
    r := SK_ImportPlain()
    T_Check(FileExist(SK_LockedFile()) != "", "read-back fails: the locked file was written")
    T_Check(r["failed"] && r["imported"] = 0, "read-back fails: the import does not take the write's word for it")
    T_Eq(r["notice"], T_E(SK_File(), "the locked key file could not be read back"), "read-back fails: said so")
    T_Check(T_SameBytes(plainBefore, T_Bytes(SK_File())), "read-back fails: the plain file is left, byte for byte")
    T_Same(SK_Key("anthropic"), K1, "read-back fails: and its key is still read from it")
    ; The plain file's key is still "present" to use - read from the plain
    ; file - but nothing is locked, so Sidekick's own copies of it stay.
    IniWrite(GEM, SettingsFile(), "Keys", "gemini")
    IniWrite(K1, SettingsFile(), "Keys", "anthropic")
    T_WriteText(A_ScriptDir "\ChatGptAPI.ini", "[ChatGptAPI]`r`nAPI_Key=" KEY_LEGACY "`r`n")
    iniBefore := T_Bytes(SettingsFile()), legacyBefore := T_Bytes(A_ScriptDir "\ChatGptAPI.ini")
    T_Eq(SK_Find("anthropic")["status"], "present", "read-back fails: the key is present to use, by way of the plain file")
    said := SK_ImportKeys()
    T_Check(InStr(said, "Your API keys could not be moved to safer storage.") = 1 && SK_PendingNotice()["failed"] && !SK_PendingNotice()["link"] && !FileExist(SK_MovedNoteFile()), "read-back fails: the whole start-up import says it failed, with no advice and no link")
    r := SK_ImportOwn()
    T_Check(r["failed"], "read-back fails: Sidekick's own copies are not imported")
    T_Check(T_SameBytes(iniBefore, T_Bytes(SettingsFile())), "read-back fails: settings.ini [Keys] is as it was, byte for byte - a key read by fallback is not a locked key")
    T_Check(T_SameBytes(legacyBefore, T_Bytes(A_ScriptDir "\ChatGptAPI.ini")), "read-back fails: ChatGptAPI.ini is as it was, byte for byte")
    T_Check(T_SameBytes(plainBefore, T_Bytes(SK_File())), "read-back fails: and so is the plain file, after a second try")
    T_Eq(IniRead(SettingsFile(), "Keys", "gemini", ""), GEM, "read-back fails: settings.ini's key is not blanked either")
    T_Same(SK_Key("gemini"), GEM, "read-back fails: and is still read")
}

T_AfterAcl() {
    r := SK_ImportPlain()
    T_Check(!r["failed"] && !FileExist(SK_File()) && T_LockedUnlocks("claude", K1), "read-back fails: once the file can be read, the next start finishes")
    SK_ImportOwn()
    T_Check(T_LockedUnlocks("gemini", GEM) && IniRead(SettingsFile(), "Keys", "gemini", "?") = "", "read-back fails: settings.ini's key too")
    T_Check(IniRead(SettingsFile(), "Keys", "anthropic", "?") = "" && !FileExist(A_ScriptDir "\ChatGptAPI.ini") && T_LockedUnlocks("openai", KEY_LEGACY),
        "read-back fails: and now that each key reads back from the locked file itself, the own copies go")
}

; A sync tool delivers a new api-keys.json while the first is being imported.
; The runner holds the locked file so that this import waits in the middle,
; with the plain file held; T_ArriveDeliver then renames a new file over the
; plain file's name.
T_ArriveImport() {
    r := SK_ImportPlain()
    T_Check(!r["failed"] && r["imported"] = 1, "delivered meanwhile: the import of the first file succeeds")
    T_Eq(r["notice"], T_A(1), "delivered meanwhile: the notice for the file that was read")
    T_Check(T_LockedUnlocks("claude", K1), "delivered meanwhile: its key is locked")
    T_Check(FileExist(SK_File()) != "" && T_PlainHas("claude", K2) && T_PlainHas("openai", O1), "delivered meanwhile: the file that arrived is still there, whole - it was never read, so it was not deleted")
    T_Check(InStr(T_LogText(), "Another api-keys.json arrived while the previous one was being locked; it is locked at the next start."), "delivered meanwhile: noted in the log")
}

T_ArriveDeliver() {
    temp := T_Dir(SK_File()) "\..\delivered.json"
    T_WriteText(temp, Jxon_Dump(Map("claude", K2, "openai", O1), 2))
    t := A_TickCount
    while !FileExist(T_Root "\arrive.go") && A_TickCount - t < 15000
        Sleep(5)
    err := SK_RenameReplacing(temp, SK_File())
    FileAppend(err, T_Root "\arrive.done")
    T_Check(err = 0, "delivered meanwhile: a new file renamed over the plain file's name while it is held (Windows error " err ")")
}

T_AfterArrive() {
    r := SK_ImportPlain()
    T_Eq(r["notice"], T_A(2, " It replaced the Anthropic key saved on this computer with the one from the file."), "delivered meanwhile: the next start locks the file that arrived")
    T_Check(T_LockedUnlocks("claude", K2) && T_LockedUnlocks("openai", O1) && !FileExist(SK_File()), "delivered meanwhile: and removes it")
}

; Several products start at the same moment and all try the import, while
; saving keys of their own.
T_Race() {
    FileAppend("ready", T_Root "\race.ready" T_Tag)
    t := A_TickCount
    while !FileExist(T_Root "\race.go") && A_TickCount - t < 15000
        Sleep(1)
    said := SK_ImportKeys()
    ok := 0
    Loop 15
        ok += SK_KeySet("race-sk" T_Tag "-" A_Index, "sk-race" T_Tag "-" A_Index "-PROJ-001")
    T_Eq(ok, 15, "race: every one of this Sidekick's 15 saves reports success")
    T_Check(!InStr(said, "could not"), "race: its import reports no failure (" said ")")
}

; Imports and saves for ever; the runner kills it part-way, again and again.
; "Another product" delivers each plain file in one step, from outside the
; data folder's settings, so a kill never leaves one half-written by the test
; itself.
T_KillLoop() {
    FileAppend("ready", T_Root "\kill.ready")
    temp := T_Root "\kill-deliver.json"
    Loop {
        n := Mod(A_Index, 1000)
        T_WriteText(temp, '{"claude": "sk-ant-test-Kill-' n '-PROJ-001", "openai": "sk-test-KillO-' n '-PROJ-001"}')
        SK_RenameReplacing(temp, SK_File())
        SK_KeySet("openai", "sk-test-KillS-" n "-PROJ-001")
        SK_ImportKeys()
    }
}

; ---------------------------------------------------------------------------
; Helpers
; ---------------------------------------------------------------------------

T_M1(name) => "Your " name " key can't be read on this computer " T_Dash " it was saved under another Windows sign-in, "
            . "or your Windows password was reset. Paste the key in again; nothing else is affected."
T_M2(name) => "Can't use your " name " key " T_Dash " it can't be read on this computer (saved under another Windows sign-in, "
            . "or your Windows password was reset). Paste it in again in Settings " Chr(0x2192) " AI providers."
; The import's notices as one string: heading, paragraphs, a space between.
; where: the places the keys were kept, as the note names them, with spaces
; between. The words per combination are written out here, from Plugin
; Core's hand-over note, not built the way the product builds them.
T_Where(where) {
    d := (InStr(" " where " ", " shared ") || InStr(" " where " ", " data ")) ? "D" : ""
    return d (InStr(where, "sidekick") ? "S" : "") (InStr(where, "memoq") ? "M" : "")
}
T_Advice(one, where := "shared") {
    folder := Map("D", "your data folder", "S", "that folder", "M", "", "DS", "either folder", "DM", "your data folder",
                  "SM", "Sidekick's own folder", "DSM", "either folder")[T_Where(where)]
    if (folder = "")
        return ""
    return "If " folder " has ever been synced, shared or copied to another computer or a cloud service, "
         . (where = "shared" ? "the old file" : one ? "the old copy" : "the old copies") " may still exist there"
         . ", so it is worth replacing " (one ? "that key" : "those keys") " at the provider."
}
T_A(n, said := "", where := "shared") {
    place := Map("D", "in your Supervertaler data folder", "S", "in Sidekick's own folder", "M", "in the settings of Supervertaler for memoQ on this computer",
                 "DS", "in your Supervertaler data folder and in Sidekick's own folder",
                 "DM", "in your Supervertaler data folder and in the settings of Supervertaler for memoQ on this computer",
                 "SM", "in Sidekick's own folder and in the settings of Supervertaler for memoQ on this computer",
                 "DSM", "in your Supervertaler data folder, in Sidekick's own folder and in the settings of Supervertaler for memoQ on this computer")[T_Where(where)]
    gone := where = "shared" ? "the old file was removed" : n = 1 ? "the old copy was removed" : "the old copies were removed"
    advice := T_Advice(n = 1, where)
    return (n = 1 ? "New: your API key is now stored more safely. Until now it was also kept as readable text " place ". It is now kept only on this computer, encrypted and locked to your Windows sign-in. Your key was moved"
                  : "New: your API keys are now stored more safely. Until now they were also kept as readable text " place ". They are now kept only on this computer, encrypted and locked to your Windows sign-in. Your " n " keys were moved")
         . " and " gone ". Nothing changes in how you work." said (advice = "" ? "" : " " advice)
}
T_B(n, path, why, said := "") {
    return "The old API key file could not be removed. "
         . (n = 1 ? "Your key is now kept on this computer, encrypted and locked to your Windows sign-in, and is used from there. The old file, which holds it as readable text, "
                  : "Your " n " keys are now kept on this computer, encrypted and locked to your Windows sign-in, and are used from there. The old file, which holds them as readable text, ")
         . "could not be removed (" why "): " path ". Supervertaler tries again at its next start; you can also delete the file yourself." said " " T_Advice(n = 1)
}
T_C(n, path) {
    return "Your API key file could not be read completely. The file " path " is not a valid API key file, so it has been left where it is. "
         . (n = 0 ? "Correct it, or delete it if you no longer need it."
                  : "The " (n = 1 ? "key" : n " keys") " found in it " (n = 1 ? "is" : "are") " now kept on this computer, encrypted and locked to your Windows sign-in. Check the file, then delete it. " T_Advice(n = 1))
}
T_D(n, path, clash) {
    return "Your API key file holds two different keys for the same provider. The file " path " holds two different keys for " clash
         . ", so it has been left where it is and neither has been moved. Take out the one you do not use."
         . (n = 0 ? "" : " The other " (n = 1 ? "key" : n " keys") " in it " (n = 1 ? "is" : "are") " now kept on this computer, encrypted and locked to your Windows sign-in. " T_Advice(n = 1))
}
T_E(path, why) => "Your API keys could not be moved to safer storage. They are still kept as readable text in " path
            . " and are still used from there, so nothing changes for now. Supervertaler tries again at its next start. Reason: " why "."
T_M6(path) => "The file holding your locked API keys was damaged and has been set aside as " path ". Please paste your keys in again."

T_Engine(id) {
    for e in QT_Engines()
        if (e["id"] = id)
            return e
}

; Back to nothing: no key files, a settings.ini with the debug log on. Locked
; files and set-aside copies are moved to scan\, where the runner checks that
; no key text is in any of them.
; Sidekick is closed and started again: what a session knows is gone.
T_Restart() {
    global SK_ImportProblems, SK_MovedUnsaved
    SK_ImportProblems := "", SK_MovedUnsaved := ""
}

T_Reset() {
    global SK_Debug
    static n := 0
    T_Restart()
    try DirDelete(SK_MovedNoteFile())
    Loop Files, T_Dir(SK_File()) "\*" {
        try FileSetAttrib("-R", A_LoopFileFullPath)
        FileDelete(A_LoopFileFullPath)
    }
    DirCreate(T_Root "\scan")
    Loop Files, T_Dir(SK_LockedFile()) "\api-keys*"
        FileMove(A_LoopFileFullPath, T_Root "\scan\" T_Phase T_Tag "-" (A_PtrSize * 8) "-" (++n) "-" A_LoopFileName)
    try FileDelete(SettingsFile())
    try FileDelete(A_ScriptDir "\ChatGptAPI.ini")
    IniWrite("1", SettingsFile(), "Sidekick", "Debug")
    SK_Debug := 1
}

; A virus scanner may have the file open for a moment after the last line.
T_Line(s) {
    global T_Results
    Loop 100 {
        try {
            FileAppend(s "`n", T_Results, "UTF-8")
            return
        }
        Sleep(20)
    }
    ExitApp(4)
}

T_Check(cond, name, detail := "") {
    global T_Fails
    if !cond
        T_Fails++
    T_Line((cond ? "PASS  " : "FAIL  ") name (detail != "" && !cond ? "  -- " detail : ""))
}

; For sentences, counts and states - never for keys.
T_Eq(actual, expected, name) {
    T_Check(actual == expected, name, "got: " actual " | expected: " expected)
}

; For keys: says whether they match, never what they are.
T_Same(actual, expected, name) {
    T_Check(actual == expected, name, actual = "" ? "got none" : "got a different key")
}

T_Info(s) => T_Line("INFO  " s)

; Short, printable form of a test string (no keys in these).
T_Show(s) {
    s := StrReplace(StrReplace(StrReplace(s, "`r", "\r"), "`n", "\n"), Chr(0), "\0")
    return "[" (StrLen(s) > 40 ? SubStr(s, 1, 40) "..." : s) "]"
}

T_Dir(path) {
    SplitPath(path, , &dir)
    return dir
}

T_Count(pattern) {
    n := 0
    Loop Files, pattern
        n++
    return n
}

T_Asides() {
    out := []
    Loop Files, T_Dir(SK_LockedFile()) "\api-keys.locked.damaged-*.json"
        out.Push(A_LoopFileFullPath)
    return out
}

T_Bytes(path) => FileExist(path) ? FileRead(path, "RAW") : Buffer(0)
T_Text(path) => SK_Decode(T_Bytes(path))

T_SameBytes(a, b) {
    return a.Size = b.Size && (a.Size = 0 || DllCall("msvcrt\memcmp", "Ptr", a, "Ptr", b, "UPtr", a.Size, "CDecl Int") = 0)
}

T_WriteText(path, text) {
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write(text)
    f.Close()
}

T_WritePlain(m) => T_WriteText(SK_File(), Jxon_Dump(m, 2))
T_WriteLocked(m) => T_WriteText(SK_LockedFile(), SK_RenderLocked(m))

; The plain file as it stands, ids as spelt but looked up without case.
T_PlainRaw() {
    out := SK_NewMap()
    text := T_Text(SK_File())
    try {
        for id, value in Jxon_Load(&text)
            out[id] := value
    }
    return out
}

T_PlainHas(id, key) {
    m := T_PlainRaw()
    return m.Has(id) && m[id] == key
}

T_LockedRaw() => SK_ParseLocked(T_Text(SK_LockedFile()), &e) ? e : SK_NewMap()

T_LockedUnlocks(id, key) {
    m := T_LockedRaw()
    return m.Has(id) && SK_Unlock(m[id], &k, &e) && k == key
}

T_LogText() => T_Text(DataFile("sidekick.log"))

T_Clock() {
    static freq := 0
    if !freq
        DllCall("QueryPerformanceFrequency", "Int64*", &freq)
    DllCall("QueryPerformanceCounter", "Int64*", &now := 0)
    return now * 1000 / freq
}

; A key locked the way no product locks one - with an entropy - so the
; contract's call refuses it, as it would one from another Windows account.
T_LockWithEntropy(key) {
    size := StrPut(key, "UTF-8") - 1
    plain := Buffer(size + 1)
    StrPut(key, plain, "UTF-8")
    entropy := Buffer(8)
    StrPut("PROJ-001", entropy, 8, "CP0")
    out := SK_Blob()
    DllCall("crypt32\CryptProtectData", "Ptr", SK_Blob(plain.Ptr, size), "Ptr", 0, "Ptr", SK_Blob(entropy.Ptr, 8),
            "Ptr", 0, "Ptr", 0, "UInt", 0x1, "Ptr", out, "Int")
    p := NumGet(out, A_PtrSize, "Ptr")
    try return SK_Base64(p, NumGet(out, 0, "UInt"))
    finally DllCall("LocalFree", "Ptr", p, "Ptr")
}

T_Binary(b64, &size) {
    DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 0x1, "Ptr", 0, "UInt*", &size := 0, "Ptr", 0, "Ptr", 0)
    bin := Buffer(size)
    DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 0x1, "Ptr", bin, "UInt*", &size, "Ptr", 0, "Ptr", 0)
    return bin
}

; The same blob with one byte in the middle flipped.
T_Flip(b64) {
    bin := T_Binary(b64, &size)
    NumPut("UChar", NumGet(bin, size // 2, "UChar") ^ 0xFF, bin, size // 2)
    return SK_Base64(bin.Ptr, size)
}

; How many bytes the raw Windows call unlocks a value to.
T_RawUnlockSize(b64) {
    bin := T_Binary(b64, &size)
    out := SK_Blob()
    if !DllCall("crypt32\CryptUnprotectData", "Ptr", SK_Blob(bin.Ptr, size), "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0x1, "Ptr", out, "Int")
        return -1
    n := NumGet(out, 0, "UInt")
    DllCall("LocalFree", "Ptr", NumGet(out, A_PtrSize, "Ptr"), "Ptr")
    return n
}
