; lib/sharedkeys.ahk — the API keys Sidekick shares with Supervertaler for
; Trados and Supervertaler for memoQ (Trados #108), as step 2 of "API keys
; locked to the computer" keeps them (Plugin Core,
; docs/design/api-key-protection.md): locked to the Windows account, outside
; the data folder.
;
;   * The locked file, %APPDATA%\Supervertaler\api-keys.locked.json: one entry
;     per provider, each value locked by Windows to this Windows account
;     (DPAPI), in the user's profile. A copy of it opens for no other account
;     and on no other computer. Every save goes here and nowhere else.
;   * The plain file, <data root>\settings\api-keys.json: keys in clear text,
;     in a data folder that is synced, backed up and copied whole. Sidekick
;     never creates it and never writes a key into it. It is only something
;     to import: left by an earlier version, written by a product not yet
;     updated, handed out by a company, or typed by hand.
;   * Sidekick's own old copies, settings.ini [Keys] and the legacy
;     ChatGptAPI.ini: imported the same way, then blanked and deleted.
;
; The data root is where the other products keep everything, found the way
; they find it: %AppData%\Supervertaler\config.json -> "user_data_path".
;
; Step 2, the same in every product:
;
;   * A read takes the locked file's key when this account can unlock one,
;     else the key in a plain file that is still there, else Sidekick's own
;     copy - so a key whose import has not happened yet, or failed, still
;     works.
;   * A key the locked file holds but this account cannot unlock is reported
;     by name - M1 under its box in the providers window, M2 when an action
;     needs it. It is never shown as an empty box that a Save would clear,
;     never sent to a provider blank, and never replaced by an older copy
;     from settings.ini that the provider would turn down.
;   * A save holds the plain file (when there is one), locks the key, and then
;     takes that key out of the plain file, so the next import cannot put an
;     older one back. If the key cannot be locked, nothing has changed and the
;     save is reported as failed.
;   * At start-up SK_ImportKeys locks every key in the plain file, reads each
;     one back from the locked file, and only then deletes the plain file -
;     the file it read, through the handle it read it with. Then the same for
;     Sidekick's own copies.
;   * Always the plain file first, then the locked file: one order everywhere
;     means no two products wait on each other. Each is opened sharing only
;     delete, so the file itself is the lock; a second product waits up to a
;     second.
;
; Nothing is cached: a lookup reads the files and unlocks one key, well under
; a millisecond, and a cache would go stale when another product changes a
; key.
;
; Provider ids are the plugins': Sidekick's "anthropic" is stored as "claude"
; and its "custom" as "custom_openai", which is what Plugin Core calls them
; and renames them to whenever it rewrites the file. Everything else -
; openai, gemini, mistral, deepseek, openrouter - is the same word.
; Machine-translation keys (google, microsoft, deepl, modernmt) are stored
; under their own names.

; Where a missing or unreadable key is entered, as the messages name it.
global SK_Place := "Settings → AI providers"

; What this start's import could not do, until the user has been shown it:
; "" or Map("parts", [...], "setAsides", [...]). Found again at every start,
; so it is kept nowhere else.
global SK_ImportProblems := ""
; "Your keys were moved" is kept in a note beside the locked file, shared with
; the other Supervertaler products (SK_MovedNoteFile). This is a note that
; could not be written: kept for this session, so that it is at least shown
; before Sidekick closes.
global SK_MovedUnsaved := ""
; The places a note can name, as Plugin Core writes them (its KeyPlace): the
; shared api-keys.json; a product's settings in the data folder; Sidekick's
; own folder; memoQ's settings on this computer. A closed list: the notice has
; fixed words for each.
global SK_Places := ["shared", "data", "sidekick", "memoq"]
; The Help link under a notice that keys were moved: the one place for each.
global SK_KeysMovedUrl := "https://docs.supervertaler.com/api-keys#your-keys-were-moved"
global SK_KeysMovedLinkText := "Why, and how to do it"

; Path of the shared file, or "" when there is no data root to find.
SK_File() {
    cfg := EnvGet("APPDATA") "\Supervertaler\config.json"
    if !FileExist(cfg)
        return ""
    try {
        raw := FileRead(cfg, "UTF-8")
        data := Jxon_Load(&raw)
        root := (data is Map && data.Has("user_data_path")) ? Trim(data["user_data_path"]) : ""
    } catch {
        return ""
    }
    if (root = "")
        return ""
    return RTrim(root, "\") "\settings\api-keys.json"
}

; Path of the locked file, beside config.json in the roaming part of the
; profile - where Windows keeps the key that unlocks it, so a roaming profile
; carries both. "" when there is no %APPDATA%.
SK_LockedFile() {
    appData := EnvGet("APPDATA")
    return (appData = "") ? "" : RTrim(appData, "\") "\Supervertaler\api-keys.locked.json"
}

; A provider's id as every product stores it: lower case, and the plugins'
; word where there are two for one provider.
SK_Canonical(id) {
    static alias := Map("anthropic", "claude", "xai", "grok", "x.ai", "grok", "custom", "custom_openai")
    k := StrLower(Trim(id, " `t`r`n"))
    return alias.Has(k) ? alias[k] : k
}

; The id as stored and looked up. One with a colon is a product's private key
; ("trados:custom_openai:Acme server"): kept as given, and in the locked file
; only.
SK_Id(id) {
    return InStr(id, ":") ? id : SK_Canonical(id)
}

; The name a user knows a provider by, as the plugins name it in the same
; sentences; for a private id, the profile's own name.
SK_Name(id) {
    static names := Map("claude", "Anthropic", "openai", "OpenAI", "gemini", "Gemini",
        "grok", "xAI", "mistral", "Mistral", "deepseek", "DeepSeek",
        "openrouter", "OpenRouter", "custom_openai", "Custom OpenAI", "ollama", "Ollama",
        "deepl", "DeepL", "google", "Google Translate",
        "microsoft", "Microsoft Translator", "modernmt", "ModernMT")
    if InStr(id, ":") {
        parts := StrSplit(id, ":", , 3)
        return (parts.Length = 3) ? parts[3] : id
    }
    k := SK_Canonical(id)
    return names.Has(k) ? names[k] : k
}

; ---------------------------------------------------------------------------
; Reading
; ---------------------------------------------------------------------------

; A file's bytes, read in one go and let go of at once. why is "" when read,
; "missing" when there is no such file, "unavailable" when it could not be
; opened even after waiting out a writer.
;
; Critical from open to close: a save started by a click or a timer while
; this thread sat between the two would wait a second for a file its own
; script holds, and then fail.
SK_ReadBytes(path, &why) {
    why := "missing"
    if (path = "" || !FileExist(path))
        return ""
    wasCritical := A_IsCritical
    Critical
    try {
        f := SK_Open(path, "r", &why)
        if !f
            return ""
        try
            return SK_ReadAll(f)
        finally
            f.Close()
    } catch {
        why := "unavailable"
        return ""
    } finally {
        Critical(wasCritical)
    }
}

; The plain file as id -> key, canonical ids; empty when there is none. False
; when a file is there but could not be read. Read forgivingly, as Plugin Core
; reads it, so a file typed by hand still gives up its keys.
SK_TryLoadPlain(&keys) {
    keys := SK_NewMap()
    raw := SK_ReadBytes(SK_File(), &why)
    if (why = "missing")
        return true
    if (why != "")
        return false
    keys := SK_ParsePlain(SK_Decode(raw))
    return true
}

; Every "id": "value" pair in a text, whatever surrounds it. Ids starting
; with "_" (the comment) are left out.
SK_ParsePlain(text) {
    keys := SK_NewMap()
    pos := 1
    while (pos := RegExMatch(text, '"([^"\\]++)"\s*+:\s*+"((?:[^"\\]++|\\.)*+)"', &m, pos)) {
        pos += m.Len
        if (SubStr(m[1], 1, 1) != "_")
            keys[SK_Canonical(m[1])] := StrReplace(StrReplace(m[2], '\"', '"'), "\\", "\")
    }
    return keys
}

; What a lookup found, as a Map:
;   status  "present", "absent" or "unreadable"
;   key     when present
;   why     when unreadable: "refused" (Windows would not unlock the entry),
;           "damaged" (the locked file is not valid JSON), "unavailable"
;           (it could not be opened, even after waiting out a writer) or
;           "plain" (a plain file is there but could not be opened)
;   file    when unreadable: the file's path, for the messages
; Never throws: if something unforeseen does, "unreadable" is the honest
; answer, since "none set" would send the user to paste a key that is there.
SK_Find(id) {
    k := SK_Id(id)
    path := SK_LockedFile()
    try {
        if (Trim(k) = "")
            return Map("status", "absent")
        plainPath := InStr(k, ":") ? "" : SK_File()

        ; Asked before the locked file is read. With no plain file now, a key
        ; that is not in the locked file either is not there, and one read
        ; settles it. With one, see the second pass below.
        plainThere := plainPath != "" && FileExist(plainPath) != ""
        plainUnread := false

        Loop 2 {
            ; The locked file decides whenever this account can unlock its key.
            read := SK_ReadLocked(path)
            blob := (read["why"] = "" && read["map"].Has(k)) ? Trim(read["map"][k]) : ""
            entry := (blob != "")
            err := 0
            if (entry && SK_Unlock(blob, &key, &err)) {
                if (Trim(key) != "")
                    return Map("status", "present", "key", Trim(key))
                entry := false              ; unlocks to nothing: no key
            }

            if (A_Index = 1 && plainThere) {
                ; Otherwise a plain file that is still there: one the import
                ; has not taken yet, or could not.
                plainUnread := !SK_TryLoadPlain(&plain)
                if (plain.Has(k) && Trim(plain[k]) != "")
                    return Map("status", "present", "key", Trim(plain[k]))

                ; Not there - but the two files were read at different
                ; moments. Another product's import may have locked the key
                ; and deleted the plain file in between. It writes the locked
                ; file first, so one more look at that settles it either way.
                continue
            }

            if (read["why"] != "") {
                ; The locked file itself cannot be read. A key still in
                ; Sidekick's own settings.ini was never confirmed locked - the
                ; import blanks it once it is - so it is the working key.
                own := Trim(AI_Ini(SettingsFile(), "Keys", id, ""))
                if (own != "")
                    return Map("status", "present", "key", own)
                return Map("status", "unreadable", "why", read["why"], "file", path)
            }
            if entry {
                SK_Log("api-keys.locked.json: the " k " key cannot be unlocked by this Windows account ("
                     . (err ? Format("Windows error 0x{:08X}", err) : "not base64") ").")
                return Map("status", "unreadable", "why", "refused", "file", path)
            }
            ; A plain file that is there but could not be opened may well hold
            ; this key, so it is "cannot be read", naming the file.
            if plainUnread {
                SK_Log("api-keys.json could not be opened, so whether it holds a " k " key is not known.")
                return Map("status", "unreadable", "why", "plain", "file", plainPath)
            }
            break
        }
    } catch Error as e {
        SK_Log("API key lookup failed: " e.Message)
        return Map("status", "unreadable", "why", "unavailable", "file", path)
    }

    ; Sidekick's own copy, until the import has locked it and blanked it.
    own := Trim(AI_Ini(SettingsFile(), "Keys", id, ""))
    return (own != "") ? Map("status", "present", "key", own) : Map("status", "absent")
}

; The key for a Sidekick provider id, or "" when there is none this computer
; can use.
SK_Key(id) {
    return SK_KeyFor(id, &problem)
}

; SK_Key, plus why not: when a key is stored but cannot be unlocked here,
; returns "" and sets problem to the sentence to show instead of calling the
; provider (M2). When there simply is none, problem is "" and the caller says
; so (SK_NoKey).
SK_KeyFor(id, &problem) {
    found := SK_Find(id)
    problem := SK_Problem(found, id)
    return (found["status"] = "present") ? found["key"] : ""
}

; The sentence for a key that no store has at all, as the plugins say it.
SK_NoKey(id) {
    global SK_Place
    return "No API key set for " SK_Name(id) ". Add one in " SK_Place "."
}

; M2 - the sentence for an action that needs a key it cannot unlock; "" when
; the key is not unreadable. Worded as the plugins word it.
SK_Problem(found, id) {
    global SK_Place
    if (found["status"] != "unreadable")
        return ""
    name := SK_Name(id)
    switch found["why"] {
        case "damaged":
            return "Can't use your " name " key – the file holding your locked API keys is damaged: "
                 . found["file"] ". Paste the key in again in " SK_Place "."
        case "unavailable":
            return "Can't use your " name " key – the file holding your locked API keys could not be opened: "
                 . found["file"] ". Try again in a moment."
        case "plain":
            return "Can't use your " name " key – the API key file " found["file"]
                 . " could not be read (another program has it open, or you have no permission to read it). Try again in a moment."
        default:
            return "Can't use your " name " key – it can't be read on this computer (saved under another Windows sign-in, "
                 . "or your Windows password was reset). Paste it in again in " SK_Place "."
    }
}

; M1 - the note under a key box whose key cannot be unlocked here; "" when it
; can, or none is stored. The box itself stays empty, and the stored key is
; kept until a new one is pasted.
SK_Note(found, id) {
    if (found["status"] != "unreadable")
        return ""
    name := SK_Name(id)
    switch found["why"] {
        case "damaged":
            return "Your " name " key can't be read – the file holding your locked API keys is damaged: "
                 . found["file"] ". Paste the key in again; the damaged file will be set aside, not deleted."
        case "unavailable":
            return "Your " name " key can't be read just now – the file holding your locked API keys could not be opened: "
                 . found["file"] "."
        case "plain":
            return "Your " name " key can't be read just now – the API key file " found["file"]
                 . " could not be read (another program has it open, or you have no permission to read it)."
        default:
            return "Your " name " key can't be read on this computer – it was saved under another Windows sign-in, "
                 . "or your Windows password was reset. Paste the key in again; nothing else is affected."
    }
}

; M6.
SK_DamagedNotice(setAside) {
    return "The file holding your locked API keys was damaged and has been set aside as " setAside
         . ". Please paste your keys in again."
}

; The locked file's entries, still locked, as Map("map", entries, "why", ...).
; A file that is not valid JSON is "damaged"; one that cannot be opened after
; waiting out a writer is "unavailable". Either way every key in it counts as
; unreadable, not absent.
SK_ReadLocked(path) {
    raw := SK_ReadBytes(path, &why)
    if (why = "missing")
        return Map("map", SK_NewMap(), "why", "")
    if (why != "") {
        SK_Log("api-keys.locked.json could not be opened.")
        return Map("map", SK_NewMap(), "why", "unavailable")
    }
    if SK_ParseLocked(SK_Decode(raw), &entries)
        return Map("map", entries, "why", "")
    SK_Log("api-keys.locked.json is damaged (not valid JSON): every key in it counts as unreadable until the next save sets it aside.")
    return Map("map", SK_NewMap(), "why", "damaged")
}

; ---------------------------------------------------------------------------
; Saving
; ---------------------------------------------------------------------------

; Saves one key (an empty key removes it) in the locked file - and nowhere
; else. Returns false only when the save did not take, and then nothing has
; changed: the key that worked before still works. The caller shows it as a
; failed save.
;
; A key already stored with this exact value needs no write, and that is a
; success: the providers window saves every box on Save, touched or not.
;
; An empty save never removes a key this account cannot unlock: the user
; never saw it - its box was empty - so it stays until a new key replaces it.
;
; Sidekick's own old copy in settings.ini [Keys] is blanked once the locked
; file has the key: left there, a removed key would come back from it.
SK_KeySet(id, key) {
    k := SK_Id(id)
    if (Trim(k) = "")
        return false
    key := Trim(key, " `t`r`n")

    ; Critical: a second save in this script (a second click on Save, a timer)
    ; would otherwise interrupt this one while it holds a file, then wait
    ; itself for the file this thread cannot let go of until it resumes.
    wasCritical := A_IsCritical
    Critical
    try {
        if !SK_SetShared(k, key)
            return false
        return SK_ClearOwn(id, key)
    } catch Error as e {
        SK_Log("The " k " key was not saved: " e.Message)
        return false
    } finally {
        Critical(wasCritical)
    }
}

; The shared half of SK_KeySet, in Plugin Core's order. A plain file that is
; still there - its import has not happened yet or failed, or a product not
; yet updated wrote it - is held while the key is locked, and the saved key
; is then taken out of it: left in, the next start's import would lock the
; older key over the one just saved. The locked file is written first, so a
; save that fails leaves the plain file untouched and its key still read.
SK_SetShared(k, key) {
    plainPath := InStr(k, ":") ? "" : SK_File()
    if (plainPath = "")
        return SK_SetLocked(k, key)

    st := {held: false, locked: false}
    plain := SK_UpdatePlain(plainPath, TakeOut)

    if st.held {
        if (st.locked && plain < 0)
            SK_Log("The " k " key is saved, but the older one could not be taken out of api-keys.json. "
                 . "Save it again, or the next start puts the older one back.")
        return st.locked && plain >= 0
    }

    if (plain < 0) {
        ; The plain file is there but cannot be changed: read-only (a key file
        ; a company handed out), or in use. If it has nothing else to say
        ; about this key, the save can go past it. If it holds another key
        ; for this provider, the next start's import would put that one back
        ; over this save, so the save is refused; nothing has changed.
        if (SK_TryLoadPlain(&there) && (!there.Has(k) || (key != "" && Trim(there[k]) == key)))
            return SK_SetLocked(k, key)
        SK_Log("The " k " key was not saved: " plainPath " holds another key for it and could not be changed"
             . " (read-only, or in use). Delete that file, or take the key out of it, and save again.")
        return false
    }

    return SK_SetLocked(k, key)             ; no plain file: the ordinary case

    TakeOut(keys) {
        st.held := true
        st.locked := SK_SetLocked(k, key)
        if (!st.locked || !keys.Has(k))
            return false
        keys.Delete(k)
        return true
    }
}

; The locked half: true when the locked file now says what was asked.
SK_SetLocked(k, key) {
    out := {refused: false}
    written := SK_Update(SK_LockedFile(), LockOne, &setAside)
    if out.refused
        SK_Log("Windows would not lock the " k " key.")
    return written >= 0 && !out.refused

    LockOne(entries) {
        out.refused := false
        readable := entries.Has(k) && SK_Unlock(entries[k], &current, &err)
        if (key = "") {
            if !readable
                return false            ; an unreadable entry is kept
            entries.Delete(k)
            return true
        }
        if (readable && current == key)
            return false
        blob := SK_Lock(key)
        if (blob = "") {
            out.refused := true
            return false
        }
        entries[k] := blob
        return true
    }
}

; Blanks settings.ini's own copy of a key that has just been saved. False
; only for a removal that could not blank it: the key would still be read
; from there. A new key is saved whether or not the old copy could be
; blanked, since the locked file is read first; the next start blanks it.
SK_ClearOwn(id, key) {
    ini := SettingsFile()
    if (Trim(AI_Ini(ini, "Keys", id, "")) = "")
        return true
    try {
        IniWrite("", ini, "Keys", id)
        return true
    } catch {
        SK_Log("settings.ini could not be changed, so its old copy of the " SK_Id(id) " key is still there.")
        return key != ""
    }
}

; One read-modify-write of a plain file that is already there, through one
; handle that shares only delete. Never creates the file: with none there,
; mutate is not called. Returns 1 written, 0 nothing needed writing (or no
; file), -1 the file is there but could not be changed.
;
; Changed in place, never by a temporary file renamed over it: the data
; folder may be synced, a temporary copy would be one more file of unlocked
; keys for a sync tool to upload, and a rename could land on a file that same
; tool has just delivered, which nobody has read.
SK_UpdatePlain(path, mutate) {
    h := SK_OpenHeld(path, 0xC0000000, &err)        ; GENERIC_READ | GENERIC_WRITE
    if !h {
        if (err = 2 || err = 3 || !FileExist(path))
            return 0
        SK_Log("api-keys.json could not be opened to change it (" SK_WinMessage(err) ").")
        return -1
    }
    try {
        raw := SK_HandleRead(h)
        keys := SK_ParsePlain(SK_Decode(raw))
        if !mutate(keys)
            return 0
        text := SK_RenderPlain(keys)
        bytes := Buffer(StrPut(text, "UTF-8"))
        size := StrPut(text, bytes, "UTF-8") - 1
        SK_WriteInPlace(h, bytes, size, raw.Size)
        return 1
    } catch Error as e {
        SK_Log("api-keys.json not changed: " e.Message)
        return -1
    } finally {
        DllCall("CloseHandle", "Ptr", h)
    }
}

; Replaces the contents of an open file without making another file and
; without ever emptying this one. The new text goes over the old in a single
; write, padded with spaces to the old length when it is shorter, and only
; then is the file cut to size. Killed between the two, it is the new keys
; followed by blanks, which is still a valid key file; killed before the
; write, the old file.
SK_WriteInPlace(h, bytes, size, oldSize) {
    all := bytes, n := size
    if (size < oldSize) {
        all := Buffer(oldSize, 0x20), n := oldSize
        DllCall("RtlMoveMemory", "Ptr", all, "Ptr", bytes, "UPtr", size)
    }
    if (!DllCall("SetFilePointerEx", "Ptr", h, "Int64", 0, "Ptr", 0, "UInt", 0, "Int")
        || !DllCall("WriteFile", "Ptr", h, "Ptr", all, "UInt", n, "UInt*", &wrote := 0, "Ptr", 0, "Int")
        || wrote != n)
        throw OSError()
    DllCall("FlushFileBuffers", "Ptr", h)
    if (n != size) {
        if (!DllCall("SetFilePointerEx", "Ptr", h, "Int64", size, "Ptr", 0, "UInt", 0, "Int")
            || !DllCall("SetEndOfFile", "Ptr", h, "Int"))
            throw OSError()
        DllCall("FlushFileBuffers", "Ptr", h)
    }
}

; What is left of a plain file after a save has taken its key out, byte for
; byte as Plugin Core writes it. Written only over a plain file that was
; already there. Valid JSON also with no key left, or the import would not
; take it for a key file and would leave it lying there.
SK_RenderPlain(keys) {
    ids := SK_SortedIds(keys)
    out := "{`r`n  `"_comment`": `"API keys waiting to be locked to this computer by Supervertaler for Trados, "
         . "Supervertaler for memoQ or Supervertaler Sidekick at its next start.`"" (ids.Length ? "," : "") "`r`n"
    for i, id in ids
        out .= '  "' SK_EscapePlain(id) '": "' SK_EscapePlain(keys[id]) '"' (i < ids.Length ? "," : "") "`r`n"
    return out "}`r`n"
}

SK_EscapePlain(s) {
    return StrReplace(StrReplace(s, "\", "\\"), '"', '\"')
}

; ---------------------------------------------------------------------------
; The start-up import
; ---------------------------------------------------------------------------

; Everything Sidekick does about keys when it starts: the shared plain file,
; then its own old copies. Whatever there is to tell the user is logged and
; waits (SK_PendingNotice) for a Sidekick settings window - never at start-up.
; Nothing here may stop Sidekick starting.
;
; Cost: with no plain file and nothing in settings.ini [Keys], a failed open
; and one read of an .ini section. Otherwise one lock or unlock per key, a
; fraction of a millisecond each. Up to about two seconds when another
; product holds one of the files at that moment.
SK_ImportKeys() {
    global SK_ImportProblems
    none := Map("parts", [], "setAside", "", "movedIds", [], "failed", false)
    p := none, o := none
    try p := SK_ImportPlain()
    catch Error as e
        SK_Log("API keys not imported: " e.Message)
    try o := SK_ImportOwn()
    catch Error as e
        SK_Log("API keys not imported: " e.Message)

    ; What was moved is in the shared note by now (SK_RememberMoved), which
    ; also holds a damaged locked file set aside on the way. What could not
    ; be done is this session's to tell.
    parts := [], setAsides := []
    for from in [p, o] {
        moved := false
        for part in from["parts"] {
            if part.Has("moved")
                moved := true
            else
                parts.Push(part)
        }
        if (!moved && from["setAside"] != "")
            setAsides.Push(from["setAside"])
    }
    SK_ImportProblems := (parts.Length > 0 || setAsides.Length > 0) ? Map("parts", parts, "setAsides", setAsides) : ""

    said := SK_PendingNotice()
    return (said = "") ? "" : said["notice"]
}

; What there is to tell the user about the import, now: "" or the Map
; SK_Notice makes, with "moved" true when it includes "your keys were moved".
; That part comes from the shared note, read now - another Supervertaler
; product may have shown it since Sidekick started, and then it is gone - and
; is one notice with one count however many starts and products moved keys.
; Asking changes nothing; say SK_NoticeSeen(said) when it has been on screen.
;
; Cost: one check for a file; when the note is there, one small read.
SK_PendingNotice() {
    parts := [], setAsides := [], moved := false
    note := SK_MovedNote()
    if (note != "" && note["providers"].Length > 0) {
        ; A note from before places were recorded, or one that names only
        ; places this build has no words for, is about the shared file.
        parts.Push(SK_MovedPart(note["places"].Length > 0 ? note["places"] : ["shared"],
            note["providers"].Length, SK_ReplacedNotice(note["replaced"])))
        setAsides.Push(note["damaged"])
        moved := true
    }
    if (SK_ImportProblems != "") {
        parts.Push(SK_ImportProblems["parts"]*)
        setAsides.Push(SK_ImportProblems["setAsides"]*)
    }
    said := SK_Notice(parts, setAsides)
    if (said["notice"] = "")
        return ""
    said["moved"] := moved
    return said
}

; The user has closed the notice. This session's problems are not shown
; again; the note is removed, so no product offers "your keys were moved"
; again - but only when that was part of what was shown: a note another
; product wrote meanwhile has not been seen. If the note cannot be removed
; (logged), the notice is shown once more.
SK_NoticeSeen(said) {
    global SK_ImportProblems, SK_MovedUnsaved
    SK_ImportProblems := ""
    if !(said is Map && said.Has("moved") && said["moved"])
        return
    SK_MovedUnsaved := ""
    path := SK_MovedNoteFile()
    try {
        if (path != "" && FileExist(path))
            FileDelete(path)
    } catch Error as e {
        SK_Log("api-keys.moved.json could not be removed (" e.Message "): the notice about moved API keys will be shown once more.")
    }
}

; The file that remembers a move nobody has been told about yet: beside the
; locked file, so per Windows account and outside the data folder. The same
; file, in the same format, as Plugin Core's (ApiKeyStore.MovedNoteFilePath):
;   {"_comment": "...", "providers": ["claude"], "replaced": [],
;    "places": ["shared", "sidekick"], "damaged": null}
; providers: canonical ids moved; replaced: ids whose saved key was replaced
; by a different one; places: where the keys were readable (SK_Places; none
; means the shared file); damaged: a damaged locked file set aside on the way.
; Never a key.
SK_MovedNoteFile() {
    locked := SK_LockedFile()
    if (locked = "")
        return ""
    SplitPath(locked, , &dir)
    return dir "\api-keys.moved.json"
}

; The note: the one that could not be written, else the one on disk; "" when
; there is none or it cannot be read (logged, never thrown).
SK_MovedNote() {
    if (SK_MovedUnsaved != "")
        return SK_MovedUnsaved
    path := SK_MovedNoteFile()
    if (path = "" || !FileExist(path))
        return ""
    try {
        text := SK_Decode(SK_ReadBytes(path, &why))
        if (why = "missing")
            return ""
        if (why != "")
            throw Error("the file is " why)
        read := Jxon_Load(&text)
        if !(read is Map)
            throw Error("not a JSON object")
        note := Map("providers", [], "replaced", [], "places", [], "otherPlaces", [], "damaged", "")
        for field in ["providers", "replaced", "places"] {
            seen := SK_NewMap()
            if (read.Has(field) && read[field] is Array)
                for item in read[field]
                    if (item is String && Trim(item, " `t`r`n") != "" && !seen.Has(item)) {
                        seen[item] := true
                        note[field].Push(item)
                    }
        }
        ; The places this build has words for, as Plugin Core writes them. One
        ; it does not know is left out of the words rather than guessed at,
        ; and kept apart so that it is written back unchanged.
        named := note["places"], note["places"] := []
        for item in named {
            token := SK_PlaceToken(item)
            if (token = "")
                note["otherPlaces"].Push(item)
            else if !SK_HasPlace(note["places"], token)
                note["places"].Push(token)
        }
        if (read.Has("damaged") && read["damaged"] is String)
            note["damaged"] := read["damaged"]
        return note
    } catch Error as e {
        SK_Log("api-keys.moved.json could not be read (" e.Message "); the notice about moved API keys is not shown.")
        return ""
    }
}

; A place as SK_Places writes it, whatever its case in the file; "" for one
; this build does not know.
SK_PlaceToken(item) {
    for token in SK_Places
        if (token = item)
            return token
    return ""
}

SK_HasPlace(places, token) {
    for have in places
        if (have = token)
            return true
    return false
}

; Adds a move to the note, as Plugin Core's RememberMoved does: read the
; note, add to it, write it back. place is where the keys were readable:
; "shared" for the plain file, "sidekick" for Sidekick's own copies.
;
; Done while the locked key file is held - the one lock every writer of keys
; already takes, after the plain file when that is held too - so that
; products adding at the same moment do not lose each other's part (Plugin
; Core measured two thirds of additions lost without it). SK_Update makes
; the locked file for the hold when there is none and removes it again,
; still empty. If the locked file cannot be held, the note is written all the
; same. If the note cannot be written (logged) it is kept for this session.
;
; Cost: one open of the locked file, a read of it and of the note, one small
; file written. Up to a second longer when another product holds the locked
; file at that moment.
SK_RememberMoved(ids, replaced, setAside, place) {
    now := Map("providers", ids, "replaced", replaced, "places", [place], "otherPlaces", [], "damaged", setAside)
    done := false
    lockedPath := SK_LockedFile()
    if (lockedPath != "")
        SK_Update(lockedPath, Held, &ignored)
    if !done
        SK_JoinAndWriteMoved(now)

    Held(entries) {
        done := true
        SK_JoinAndWriteMoved(now)
        return false                    ; the locked file itself is not changed
    }
}

; The read, add and write of SK_RememberMoved. What the note already holds
; stays: each provider once, each place once, and a place this build does not
; know exactly as it was. Written to a temporary file and renamed over.
; Never throws.
SK_JoinAndWriteMoved(now) {
    global SK_MovedUnsaved
    note := Map("providers", [], "replaced", [], "places", [], "otherPlaces", [], "damaged", now["damaged"])
    try {
        before := SK_MovedNote()
        for field in ["providers", "replaced"] {
            seen := SK_NewMap()
            for from in [now[field], before = "" ? [] : before[field]]
                for id in from
                    if !seen.Has(id) {
                        seen[id] := true
                        note[field].Push(id)
                    }
        }
        ; A note written before places were recorded was about the shared file.
        for from in [now["places"], before = "" ? [] : before["places"].Length > 0 ? before["places"] : ["shared"]]
            for token in from
                if !SK_HasPlace(note["places"], token)
                    note["places"].Push(token)
        if (before != "")
            note["otherPlaces"] := before["otherPlaces"]
        if (note["damaged"] = "" && before != "")
            note["damaged"] := before["damaged"]

        json := '{"_comment":' SK_JsonString("Supervertaler: API keys were moved to the locked key file and the user has not been told yet. Provider ids and place names only, never a key. Removed once a product has shown the notice.")
        for field in ["providers", "replaced", "places"] {
            json .= ',"' field '":['
            first := true
            for from in (field = "places" ? [note["places"], note["otherPlaces"]] : [note[field]])
                for id in from
                    json .= (first ? "" : ",") SK_JsonString(id), first := false
            json .= "]"
        }
        json .= ',"damaged":' (note["damaged"] = "" ? "null" : SK_JsonString(note["damaged"])) "}"

        path := SK_MovedNoteFile()
        size := StrPut(json, "UTF-8") - 1
        buf := Buffer(size + 1)
        StrPut(json, buf, "UTF-8")
        if (path != "" && SK_WriteFile(path, buf, size, true) = "written") {
            SK_MovedUnsaved := ""
            return
        }
        SK_Log("The notice about moved API keys could not be kept for later (" path " was not written): it can be shown in this session only.")
    } catch Error as e {
        SK_Log("The notice about moved API keys could not be kept for later: " e.Message)
    }
    SK_MovedUnsaved := note
}


; The step-2 import of the shared plain file. Every key in it is locked to
; this Windows account, replacing what the locked file holds for that
; provider - the plain file is something somebody put there, so it is the
; newer. Each one is then read back from the locked file on disk and
; compared, and only when every key has come back is the plain file deleted:
; deleted, not moved to the Recycle Bin and not overwritten first.
;
; Nothing is deleted before it is safe elsewhere. If a key cannot be locked,
; the locked file cannot be written, or a key does not read back, the plain
; file stays exactly as it is, its keys are still read, and the next start
; tries again (M5). If the delete itself fails, the keys are locked already.
; A file that is not a valid key file is never deleted: the keys that can be
; made out in it are locked, since that only adds, and the file is left for
; the user to look at.
;
; Several products starting at once: the plain file is held, closed to every
; other reader and writer, from the read to the delete; a second product
; waits up to a second, then finds no file and has nothing to do.
;
; Returns Map("imported", n, "failed", bool, "notice", sentence or "").
SK_ImportPlain() {
    result := SK_NewResult()
    plainPath := SK_File()
    if (plainPath = "")
        return result

    wasCritical := A_IsCritical
    Critical
    h := 0
    try {
        ; A temporary file a killed writer left beside the plain file holds
        ; plain keys too. Sidekick no longer makes any; a product not yet
        ; updated does.
        SK_SweepAbandoned(plainPath)

        ; To read, and to delete afterwards through this same handle: what is
        ; deleted is then the file that was read, not whatever has the name
        ; by then. Without the right to delete it, its keys can still be read
        ; and locked; the delete then fails and says so.
        h := SK_OpenHeld(plainPath, 0x80010000, &err)       ; GENERIC_READ | DELETE
        if (!h && err = 5)
            h := SK_OpenHeld(plainPath, 0x80000000, &err)
        if !h {
            ; None, or another product was importing it and has finished.
            if (err = 2 || err = 3 || !FileExist(plainPath))
                return result
            return SK_Report(result, plainPath, SK_NotMovedPart(plainPath, "the file could not be opened: " SK_WinMessage(err)))
        }
        SK_ImportHeld(plainPath, h, result)
    } catch Error as e {
        SK_Report(result, plainPath, SK_NotMovedPart(plainPath, e.Message))
    } finally {
        if h
            DllCall("CloseHandle", "Ptr", h)
        Critical(wasCritical)
    }

    ; The file that was read is gone. One that a sync tool or an editor put
    ; under the same name meanwhile was not read, so it was not deleted
    ; either: it is there for the next start.
    if (!result["failed"] && FileExist(plainPath))
        SK_Log("Another api-keys.json arrived while the previous one was being locked; it is locked at the next start.")
    return result
}

; The import proper, with the plain file held by the caller.
SK_ImportHeld(plainPath, h, result) {
    valid := SK_ReadPlainForImport(SK_Decode(SK_HandleRead(h)), &keys, &clash)
    n := keys.Count

    setAside := "", said := ""
    if (n > 0) {
        why := SK_LockAndReadBack(keys, &setAside, &replaced)
        if (why != "")
            return SK_Report(result, plainPath, SK_NotMovedPart(plainPath, why), setAside)
        result["imported"] := n
        said := SK_ReplacedNotice(replaced)
    }

    ; Plugin Core's sentences, word for word (its ImportHeld).
    one := (n = 1)
    kept := (one ? "is" : "are") " now kept on this computer, encrypted and locked to your Windows sign-in"
    advice := (n > 0) ? SK_Advice(["shared"], n) : ""

    if (clash != "") {
        ; Two spellings of one provider, two different keys. Which one the
        ; user means cannot be known here, so neither is locked and the file
        ; stays: deleting it would lose one of them without a word.
        return SK_Report(result, plainPath, SK_Part(true,
            "Your API key file holds two different keys for the same provider.",
            "The file " plainPath " holds two different keys for " clash
            . ", so it has been left where it is and neither has been moved. Take out the one you do not use."
            . (n > 0 ? " The other " (one ? "key" : n " keys") " in it " kept "." : "")
            . said, advice), setAside)
    }

    if !valid {
        return SK_Report(result, plainPath, SK_Part(true,
            "Your API key file could not be read completely.",
            "The file " plainPath " is not a valid API key file, so it has been left where it is. "
            . (n > 0 ? "The " (one ? "key" : n " keys") " found in it " kept ". Check the file, then delete it."
                     : "Correct it, or delete it if you no longer need it.")
            . said, advice), setAside)
    }

    ; Through the handle that read it, and while that is still held. Nobody
    ; can open the file between the read and the delete, and a file that was
    ; renamed over its name in that moment is not the one deleted.
    err := SK_DeleteHeld(h)
    if err {
        body := (n = 0) ? "The old file "
              : (one ? "Your key " : "Your " n " keys ") kept ", and " (one ? "is" : "are") " used from there. "
              . "The old file, which holds " (one ? "it" : "them") " as readable text, "
        body .= "could not be removed (" SK_WinMessage(err) "): " plainPath
              . ". Supervertaler tries again at its next start; you can also delete the file yourself." said
        return SK_Report(result, plainPath, SK_Part(true, "The old API key file could not be removed.", body, advice), setAside)
    }

    if (n > 0) {
        for kid, key in keys
            result["movedIds"].Push(kid)
        SK_Report(result, plainPath, SK_MovedPart(["shared"], n, said), setAside)
        ; Still inside the hold on the plain file; the note itself is added
        ; to under the hold on the locked file, taken after it as always.
        SK_RememberMoved(result["movedIds"], replaced, setAside, "shared")
    } else if (setAside != "")
        SK_Report(result, plainPath, "", setAside)
}

; Locks each key into the locked file, then reads the file back from disk and
; unlocks each one. "" when every key came back as it went in; otherwise why
; not, for M5. Never a key in the reason. replaced lists the providers whose
; key was already locked here, readable, and different: the file's key wins,
; and the user is told.
SK_LockAndReadBack(keys, &setAside, &replaced) {
    st := {refused: 0, over: []}
    written := SK_Update(SK_LockedFile(), LockAll, &setAside)
    replaced := st.over

    if (written < 0)
        return "the locked key file could not be written"
    if (st.refused > 0)
        return "Windows would not lock " SK_Count(st.refused)
    return SK_ReadBackProblem(keys)

    LockAll(entries) {
        st.refused := 0, st.over := []
        changed := false
        for kid, want in keys {
            had := (entries.Has(kid) && SK_Unlock(entries[kid], &have, &err)) ? have : ""
            if (had == want)
                continue
            blob := SK_Lock(want)
            if (blob = "") {
                st.refused++
                continue
            }
            entries[kid] := blob
            changed := true
            if (Trim(had, " `t`r`n") != "")
                st.over.Push(kid)
        }
        return changed
    }
}

; The check between locking the keys and deleting the plain file: the locked
; file is read again from disk and every key unlocked and compared. "" when
; each came back exactly as it went in; otherwise why not.
SK_ReadBackProblem(keys) {
    read := SK_ReadLocked(SK_LockedFile())
    if (read["why"] != "")
        return "the locked key file could not be read back"
    for kid, want in keys {
        if (read["map"].Has(kid) && SK_Unlock(read["map"][kid], &back, &err) && back == want)
            continue
        return "the " SK_Name(kid) " key did not read back from the locked key file"
    }
    return ""
}

; The plain file as the import reads it. The import deletes the file
; afterwards, so it has to know whether it understood all of it: true only
; for one JSON object whose values are all text (or null). Empty or blank
; counts as a valid file with no keys. keys is id -> key, trimmed, blanks
; left out.
;
; False means "not a key file the import may delete", and keys is then
; whatever can still be made out: the text values of an object that also
; holds something else, or - for a file that is not JSON at all, cut short or
; mistyped - what the forgiving reader finds. Locking those only adds.
;
; Several names mean one provider ("anthropic" and "claude", or the same name
; in another case). A file that gives one provider two different keys that
; way is named in clash and that provider is left out of keys: which key is
; meant cannot be known, and the caller must then keep the file. The same key
; twice is no clash.
SK_ReadPlainForImport(text, &keys, &clash) {
    keys := SK_NewMap(), clash := ""
    if !SK_ParseObject(text, &pairs) {
        for kid, value in SK_ParsePlain(text) {
            if (Trim(value, " `t`r`n") != "")
                keys[kid] := Trim(value, " `t`r`n")
        }
        return false
    }

    valid := true
    spelt := SK_NewMap()            ; id -> how the file wrote it first
    clashed := SK_NewMap()
    for pair in pairs {
        name := pair[1]
        if (SubStr(name, 1, 1) = "_" || pair[2] = "null")
            continue
        if (pair[2] != "string") {
            valid := false
            continue
        }
        value := Trim(pair[3], " `t`r`n")
        if (value = "")
            continue                ; an empty box, not a key
        kid := SK_Canonical(name)
        if clashed.Has(kid)
            continue
        if (keys.Has(kid) && !(keys[kid] == value)) {
            keys.Delete(kid)
            clashed[kid] := true
            clash .= (clash = "" ? "" : "; ") SK_Name(kid) ' (written as "' spelt[kid] '" and "' name '")'
            continue
        }
        keys[kid] := value
        if !spelt.Has(kid)
            spelt[kid] := name
    }
    return valid
}

; Sidekick's own old copies: settings.ini [Keys], and the OpenAI key the old
; OpenAI-only script kept in ChatGptAPI.ini. A key that neither shared file
; has yet is locked; it never overwrites, since once a shared file holds a
; key for a provider - readable here or not - that one is the newer. Then
; each own copy whose provider now reads back from the locked file is taken
; away: the [Keys] value blanked, ChatGptAPI.ini deleted. One that does not
; read back stays, and is still read.
;
; ChatGptAPI.ini is deleted through the handle that read it, and only when
; there is nothing else in it; otherwise just its key is blanked. A [Keys]
; value is blanked only if it is still the value that was read.
;
; Returns Map("imported", n, "failed", bool, "notice", sentence or "").
SK_ImportOwn() {
    result := SK_NewResult()
    ini := SettingsFile()
    legacyPath := A_ScriptDir "\ChatGptAPI.ini"
    lockedPath := SK_LockedFile()
    if (lockedPath = "")
        return result

    wasCritical := A_IsCritical
    Critical
    h := 0
    try {
        own := SK_OwnKeys(ini, &clash)

        ; The legacy file: what IniRead gives is the key Sidekick has been
        ; using. Held from here to its delete.
        legacyKey := "", legacyWhole := false
        if FileExist(legacyPath) {
            legacyKey := Trim(AI_Ini(legacyPath, "ChatGptAPI", "API_Key", ""))
            h := SK_OpenHeld(legacyPath, 0x80010000, &err)
            if h
                legacyWhole := SK_LegacyIsOnlyKey(SK_Decode(SK_HandleRead(h)), legacyKey)
            else
                legacyKey := ""         ; in use or no rights: the next start
        }
        ; [Keys] comes first, as it always did: the legacy key is a candidate
        ; only when settings.ini has no OpenAI key of its own.
        hasOpenAI := false
        for item in own
            hasOpenAI := hasOpenAI || (item.id = "openai")
        if (legacyKey != "" && !hasOpenAI)
            own.Push({name: "", id: "openai", value: legacyKey, raw: "", file: legacyPath})

        if (own.Length = 0 && clash = "" && !h)
            return result

        ; Nothing is added past a locked file this account cannot read: it
        ; may hold newer keys than these copies, and the user is told the key
        ; cannot be read rather than handed an older one.
        if (SK_ReadLocked(lockedPath)["why"] != "") {
            result["failed"] := true
            return result
        }

        st := {added: 0, refused: 0}
        written := 0, setAside := ""
        if (own.Length > 0) {
            SK_TryLoadPlain(&plain)
            written := SK_Update(lockedPath, AddMissing, &setAside)
        }

        ; What is safe now: read back from the locked file on disk.
        back := SK_ReadLocked(lockedPath)
        why := (written < 0) ? "the locked key file could not be written"
             : (st.refused > 0) ? "Windows would not lock " SK_Count(st.refused) : ""
        failedFile := ""
        moved := SK_NewMap()            ; providers whose own copy was removed
        legacyDone := Safe("openai")
        for item in own {
            if !Safe(item.id) {
                if (item.HasProp("wanted") || written < 0) {
                    if (why = "")
                        why := "the " SK_Name(item.id) " key did not read back from the locked key file"
                    if (failedFile = "")
                        failedFile := item.file
                }
                continue
            }
            if (item.name = "")
                continue
            ; Still the value that was read? A settings.ini a sync tool has
            ; just replaced is not blanked unread.
            if (AI_Ini(ini, "Keys", item.name, "") == item.raw) {
                try {
                    IniWrite("", ini, "Keys", item.name)
                    moved[item.id] := true
                } catch {
                    SK_Log("settings.ini could not be changed: its copy of the " item.id " key is locked to this computer but still there.")
                }
            }
        }
        result["imported"] := st.added

        ; ChatGptAPI.ini goes when its key is safe, or it had none.
        if (h && (legacyDone || legacyKey = "")) {
            if legacyWhole {
                derr := SK_DeleteHeld(h)
                if derr
                    SK_Log("ChatGptAPI.ini could not be removed (" SK_WinMessage(derr) "); the next start tries again.")
                else if (legacyKey != "")
                    moved["openai"] := true
            } else if (legacyKey != "") {
                DllCall("CloseHandle", "Ptr", h), h := 0
                if (Trim(AI_Ini(legacyPath, "ChatGptAPI", "API_Key", "")) == legacyKey) {
                    try {
                        IniWrite("", legacyPath, "ChatGptAPI", "API_Key")
                        moved["openai"] := true
                    }
                }
            }
        }

        ; The same voice as the plain file's notices: to the user it is the
        ; same event. The first is Plugin Core's, for the place "sidekick";
        ; the other two are Sidekick's own sentences.
        parts := []
        if (moved.Count > 0) {
            parts.Push(SK_MovedPart(["sidekick"], moved.Count, ""))
            for kid, x in moved
                result["movedIds"].Push(kid)
            SK_RememberMoved(result["movedIds"], [], setAside, "sidekick")
        }
        if (clash != "")
            parts.Push(SK_Part(true, "Sidekick's settings hold two different keys for the same provider.",
                "The file " ini " holds two different keys for " clash
                . ", so they have been left where they are and neither has been moved. Take out the one you do not use."))
        if (failedFile != "")
            parts.Push(SK_NotMovedPart(failedFile, why))
        if (parts.Length > 0 || setAside != "") {
            result["parts"] := parts
            result["setAside"] := setAside
            SK_Finish(result, failedFile != "" || clash != "", ini)
        }
        return result
    } catch Error as e {
        SK_Log("Sidekick's own key copies not imported: " e.Message)
        result["failed"] := true
        return result
    } finally {
        if h
            DllCall("CloseHandle", "Ptr", h)
        Critical(wasCritical)
    }

    Safe(kid) {
        return back["why"] = "" && back["map"].Has(kid)
            && SK_Unlock(back["map"][kid], &got, &uerr) && Trim(got) != ""
    }

    AddMissing(entries) {
        st.added := 0, st.refused := 0
        for cand in own {
            cand.DeleteProp("wanted")
            if (entries.Has(cand.id) && Trim(entries[cand.id]) != "")
                continue
            if (plain.Has(cand.id) && Trim(plain[cand.id]) != "")
                continue
            cand.wanted := true
            blob := SK_Lock(cand.value)
            if (blob = "") {
                st.refused++
                continue
            }
            entries[cand.id] := blob
            st.added++
        }
        return st.added > 0
    }
}

; settings.ini's [Keys] section as a list of {name, id, value, raw, file},
; one per provider, blanks left out. Two names for one provider with two
; different keys are named in clash and left out, as in the plain file.
SK_OwnKeys(ini, &clash) {
    clash := ""
    byId := SK_NewMap()
    clashed := SK_NewMap()
    try
        section := IniRead(ini, "Keys")
    catch
        return []
    Loop Parse section, "`n", "`r" {
        eq := InStr(A_LoopField, "=")
        name := eq ? Trim(SubStr(A_LoopField, 1, eq - 1)) : ""
        if (name = "")
            continue
        raw := AI_Ini(ini, "Keys", name, "")
        value := Trim(raw, " `t`r`n")
        if (value = "")
            continue
        kid := SK_Id(name)
        if clashed.Has(kid)
            continue
        if (byId.Has(kid) && !(byId[kid].value == value)) {
            clash .= (clash = "" ? "" : "; ") SK_Name(kid) ' (written as "' byId[kid].name '" and "' name '")'
            byId.Delete(kid)
            clashed[kid] := true
            continue
        }
        if !byId.Has(kid)
            byId[kid] := {name: name, id: kid, value: value, raw: raw, file: ini}
    }
    out := []
    for kid, item in byId
        out.Push(item)
    return out
}

; Whether ChatGptAPI.ini holds nothing but its [ChatGptAPI] section with the
; one API_Key line that IniRead gave as key - comments and blank lines aside.
; Only then is the whole file Sidekick's to delete.
SK_LegacyIsOnlyKey(text, key) {
    seen := false
    Loop Parse text, "`n", "`r" {
        line := Trim(A_LoopField)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        if (line = "[ChatGptAPI]")
            continue
        if (!seen && RegExMatch(line, "i)^API_Key\s*=(.*)$", &m)) {
            seen := true
            value := Trim(m[1])
            if (StrLen(value) >= 2 && (SubStr(value, 1, 1) = '"' || SubStr(value, 1, 1) = "'")
                && SubStr(value, -1) = SubStr(value, 1, 1))
                value := SubStr(value, 2, -1)
            if (Trim(value) == key)
                continue
        }
        return false
    }
    return true
}

; ---------------------------------------------------------------------------
; The import's sentences, worded as Plugin Core words them.
; ---------------------------------------------------------------------------



; Added to an import's notice when a key from the file took the place of a
; different one already saved on this computer; "" when none did. Provider
; names only.
SK_ReplacedNotice(ids) {
    names := []
    for id in ids
        names.Push(SK_Name(id))
    list := SK_NameList(names, &n)
    return (n = 0) ? ""
        : (n = 1) ? " It replaced the " list " key saved on this computer with the one from the file."
        : " It replaced the " list " keys saved on this computer with the ones from the file."
}

; Provider names in alphabetical order: "A", "A and B", "A, B and C".
SK_NameList(names, &n) {
    sorted := SK_NewMap()
    for name in names
        sorted[name] := true
    list := "", i := 0, n := sorted.Count
    for name in sorted
        list .= (++i = 1 ? "" : i = n ? " and " : ", ") name
    return list
}

; The sentence for keys that could not be saved - the same one in every
; Supervertaler product. inUse: providers (by name) that had a key in use
; before the save, which is therefore still in use; first: providers that had
; none, so there is nothing to fall back on and nothing more to say.
SK_NotSaved(inUse, first) {
    said := ""
    list := SK_NameList(inUse, &n)
    if (n = 1)
        said := "Your " list " key could not be saved, so the key used before is still in use."
    else if (n > 1)
        said := "Your " list " keys could not be saved, so the keys used before are still in use."
    list := SK_NameList(first, &n)
    if (n > 0)
        said .= (said = "" ? "" : " ") "Your " list " key" (n = 1 ? "" : "s") " could not be saved."
    return said
}


SK_Count(n) {
    return n (n = 1 ? " API key" : " API keys")
}

; What an import gives back:
;   imported   keys locked and read back
;   failed     a plain copy is still there
;   notice     what to tell the user, as one string; "" for nothing
;   heading, paragraphs, link   the same in parts, for a window (SK_Notice)
;   parts, setAside, movedIds   for SK_ImportKeys, which makes one
;              notice of the plain file's import and Sidekick's own
SK_NewResult() {
    return Map("imported", 0, "failed", false, "notice", "", "heading", "", "paragraphs", [], "link", false, "linkAfter", 0,
               "parts", [], "setAside", "", "movedIds", [])
}

; One part of a notice: a heading, what happened, and - when keys were moved
; out of a readable file - the advice about copies of that file, which is
; what the Help link goes with.
SK_Part(failed, heading, body, advice := "") {
    paragraphs := [body]
    if (advice != "")
        paragraphs.Push(advice)
    return Map("failed", failed, "heading", heading, "paragraphs", paragraphs, "link", advice != "")
}

; The advice to replace keys, as Plugin Core's MovedAdvice builds it from the
; set of places (SK_Places tokens, each once) - or "" when none of them is a
; folder that could have been synced or copied: memoQ's settings are on this
; computer only, so then there is no advice and no Help link.
SK_Advice(places, n) {
    dataFolder := SK_HasPlace(places, "shared") || SK_HasPlace(places, "data")
    sidekick := SK_HasPlace(places, "sidekick")
    if (!dataFolder && !sidekick)
        return ""
    folder := (dataFolder && sidekick) ? "either folder"
            : dataFolder ? "your data folder"
            : (places.Length = 1) ? "that folder" : "Sidekick's own folder"
    left := (places.Length = 1 && places[1] = "shared") ? "the old file"
          : (n = 1) ? "the old copy" : "the old copies"
    return "If " folder " has ever been synced, shared or copied to another computer or a cloud service, "
         . left " may still exist there, so it is worth replacing " (n = 1 ? "that key" : "those keys") " at the provider."
}

; Keys moved and their readable copies removed: the one notice that is about
; the change itself, not about a problem. Plugin Core's MovedBody, word for
; word: true to where the keys were kept, whichever product shows it. The
; shared file alone is "the old file was removed"; any other place means
; copies were taken out of a file that stays.
SK_MovedPart(places, n, said) {
    one := (n = 1)
    where := []
    if (SK_HasPlace(places, "shared") || SK_HasPlace(places, "data"))
        where.Push("in your Supervertaler data folder")
    if SK_HasPlace(places, "sidekick")
        where.Push("in Sidekick's own folder")
    if SK_HasPlace(places, "memoq")
        where.Push("in the settings of Supervertaler for memoQ on this computer")
    place := ""
    for text in where
        place .= (A_Index = 1 ? "" : A_Index = where.Length ? " and " : ", ") text
    removed := (places.Length = 1 && places[1] = "shared") ? "the old file was removed"
             : one ? "the old copy was removed" : "the old copies were removed"
    body := one
        ? "Until now it was also kept as readable text " place ". It is now kept only on this computer, encrypted and locked to your Windows sign-in. Your key was moved"
        : "Until now they were also kept as readable text " place ". They are now kept only on this computer, encrypted and locked to your Windows sign-in. Your " n " keys were moved"
    body .= " and " removed ". Nothing changes in how you work." said
    part := SK_Part(false,
        one ? "New: your API key is now stored more safely." : "New: your API keys are now stored more safely.",
        body, SK_Advice(places, n))
    part["moved"] := true
    return part
}

; Nothing was moved; the keys are still read from the readable file (M5).
SK_NotMovedPart(path, why) {
    return SK_Part(true, "Your API keys could not be moved to safer storage.",
        "They are still kept as readable text in " path " and are still used from there, so nothing changes for now. "
        . "Supervertaler tries again at its next start. Reason: " RTrim(Trim(why), ". ") ".")
}

; Parts as one notice: the first part's heading is the heading; a later
; part's heading is a paragraph of its own. A damaged locked file that was
; set aside on the way (M6) comes last. link: show the Help link
; (SK_KeysMovedLinkText, SK_KeysMovedUrl) after the paragraphs.
SK_Notice(parts, setAsides) {
    heading := "", paragraphs := [], link := false, failed := false, linkAfter := 0
    for part in parts {
        if (A_Index = 1)
            heading := part["heading"]
        else
            paragraphs.Push(part["heading"])
        for text in part["paragraphs"]
            paragraphs.Push(text)
        ; The link goes under the advice, which is the last paragraph of the
        ; part that has it (Plugin Core's LinkAfterParagraph); once.
        if (part["link"] && !link)
            linkAfter := paragraphs.Length
        link := link || part["link"]
        failed := failed || part["failed"]
    }
    for path in setAsides
        if (path != "")
            paragraphs.Push(SK_DamagedNotice(path))
    flat := heading
    for text in paragraphs
        flat .= (flat = "" ? "" : " ") text
    return Map("heading", heading, "paragraphs", paragraphs, "link", link, "linkAfter", linkAfter, "failed", failed, "notice", flat)
}

; An import's result for one part (or none, when only a damaged locked file
; was set aside), logged with the file and the count the notice leaves out.
SK_Report(result, path, part, setAside := "") {
    result["parts"] := (part = "") ? [] : [part]
    result["setAside"] := setAside
    return SK_Finish(result, part != "" && part["failed"], path)
}

SK_Finish(result, failed, path) {
    said := SK_Notice(result["parts"], [result["setAside"]])
    result["failed"] := failed
    for field in ["heading", "paragraphs", "link", "linkAfter", "notice"]
        result[field] := said[field]
    SK_Log(said["notice"] " [file: " path "; keys moved: " result["imported"] "]")
    return result
}

; Windows' own words for an error code, without the full stop.
SK_WinMessage(err) {
    buf := Buffer(1024, 0)
    ; FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS.
    n := DllCall("FormatMessageW", "UInt", 0x1200, "Ptr", 0, "UInt", err, "UInt", 0,
                 "Ptr", buf, "UInt", 512, "Ptr", 0, "UInt")
    text := n ? RTrim(StrGet(buf, n, "UTF-16"), " .`t`r`n") : ""
    return (text != "") ? text : "Windows error " err
}

; ---------------------------------------------------------------------------
; The files
; ---------------------------------------------------------------------------

; Opens a file that is already there through one handle that shares only
; delete - so nobody else can read or write it until it closes - waiting out
; another holder for up to a second. access is the Windows access mask.
; Returns the handle, or 0 with err set to Windows' code (2 or 3: no such
; file). A handle with the right to delete can delete the very file it read
; (SK_DeleteHeld), whatever has its name by then.
SK_OpenHeld(path, access, &err) {
    err := 0
    Loop 21 {
        h := DllCall("CreateFileW", "Str", path, "UInt", access, "UInt", 4,
                     "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")     ; FILE_SHARE_DELETE, OPEN_EXISTING
        if (h != -1) {
            err := 0
            return h
        }
        err := A_LastError
        ; Access denied is what a file just deleted and not yet let go of
        ; gives for a moment - and what a read-only file, or one the user has
        ; no rights to, gives for good. Hence three tries, not twenty-one.
        if (!SK_InUse(err) || A_Index = 21 || (err = 5 && A_Index >= 3))
            return 0
        Sleep(50)
    }
    return 0
}

; All the bytes of a file opened with SK_OpenHeld.
SK_HandleRead(h) {
    if !DllCall("GetFileSizeEx", "Ptr", h, "Int64*", &size := 0, "Int")
        throw OSError()
    buf := Buffer(size)
    if (size > 0) {
        if (!DllCall("SetFilePointerEx", "Ptr", h, "Int64", 0, "Ptr", 0, "UInt", 0, "Int")
            || !DllCall("ReadFile", "Ptr", h, "Ptr", buf, "UInt", size, "UInt*", &got := 0, "Ptr", 0, "Int")
            || got != size)
            throw OSError()
    }
    return buf
}

; Deletes the file this handle has open - that file, whatever name it has by
; now, and never another one that has since been given its name. A delete by
; path cannot promise that: a sync tool or an editor can rename a new file
; over the name between the read and the delete. The file goes when the
; handle closes. Returns 0 or a Windows error; 0 also when the file had
; already lost its name, since then there is nothing left to remove.
SK_DeleteHeld(h) {
    info := Buffer(24, 0)
    NumPut("UChar", 1, info, 0)             ; FILE_DISPOSITION_INFO.DeleteFile
    if DllCall("SetFileInformationByHandle", "Ptr", h, "Int", 4, "Ptr", info, "UInt", 1, "Int")
        return 0
    err := A_LastError
    ; FILE_STANDARD_INFO: two 64-bit sizes, NumberOfLinks, DeletePending.
    if (DllCall("GetFileInformationByHandleEx", "Ptr", h, "Int", 1, "Ptr", info, "UInt", 24, "Int")
        && (NumGet(info, 16, "UInt") = 0 || NumGet(info, 20, "UChar") != 0))
        return 0
    return err
}

; One read-modify-write of the locked file under an exclusive open, as the
; plugins do it (#108): several products share it, and two of them saving at
; the same moment must not lose a write. The file is opened sharing only
; delete - still exclusive against every reader and writer - and a second
; writer waits up to a second for it. mutate(entries) returns false to leave
; the file untouched.
;
; Returns 1 written, 0 nothing needed writing, -1 not written.
;
; The new file is written beside the old one and renamed over it while the
; old one is still held (SK_WriteFile), never truncated and rewritten in
; place, so the file is the old keys or the new ones, never neither. It is in
; the user's profile and holds no readable key, so the temporary file beside
; it is no leak.
;
; Read strictly (SK_ParseLocked). A file that is not valid JSON is not
; overwritten until its exact bytes are copied to
; api-keys.locked.damaged-<yyyyMMdd-HHmmss>.json beside it (setAside), and
; nothing is written unless that copy is. It holds only locked values, so
; keeping it costs nothing.
SK_Update(path, mutate, &setAside) {
    setAside := ""
    if (path = "")
        return -1
    SplitPath(path, &name, &dir)
    try DirCreate(dir)
    catch {
        return -1
    }
    SK_SweepAbandoned(path)

    f := SK_Open(path, "rw -rw", &why)
    if !f {
        SK_Log(name " not written: it could not be opened.")
        return -1
    }
    try {
        raw := SK_ReadAll(f)
        damaged := false
        if !SK_ParseLocked(SK_Decode(raw), &entries) {
            damaged := true
            entries := SK_NewMap()
        }

        if !mutate(entries) {
            ; Nothing to write. An empty file - the one this open just made on
            ; a computer that had none - is removed so it cannot be mistaken
            ; for a failed write. Deleted before the handle closes: Windows
            ; marks it delete-pending and nobody can open it meanwhile.
            if (raw.Size = 0)
                DllCall("DeleteFileW", "Str", path)
            return 0
        }

        if damaged {
            setAside := SK_SetAside(path, raw)
            if (setAside = "")
                return -1
            SK_Log(SK_DamagedNotice(setAside))
        }

        text := SK_RenderLocked(entries)
        bytes := Buffer(StrPut(text, "UTF-8"))
        size := StrPut(text, bytes, "UTF-8") - 1

        ; Renamed over the file while this handle still holds it: a POSIX
        ; rename (NTFS) may replace a file whose handles all share delete,
        ; and this one does. Until the new file is in place no other product
        ; can open the old one, so the lock covers the whole
        ; read-modify-write.
        if (SK_WriteFile(path, bytes, size, true) = "written")
            return 1

        ; A volume without POSIX renames (FAT, some network shares) cannot
        ; replace a file that is open, even by this process. Let go of it and
        ; try once more; the file is never left half-written either way.
        f.Close()
        f := ""
        return (SK_WriteFile(path, bytes, size, true) = "written") ? 1 : -1
    } catch Error as e {
        SK_Log(name " not written: " e.Message)
        return -1
    } finally {
        if f
            f.Close()
    }
}

; Writes size bytes of buf to path in one step: first to "<path>.<guid>.tmp"
; in the same folder, flushed to disk, then renamed to path. With replace
; false it only creates path, and says "exists" if another writer got there
; first. Returns "written", "exists" or "failed"; on every path but
; "written" the temporary file is removed and path is untouched.
SK_WriteFile(path, buf, size, replace) {
    SplitPath(path, &name)
    temp := path "." SK_Guid() ".tmp"
    try {
        f := FileOpen(temp, "w -rwd", "UTF-8-RAW")
        f.RawWrite(buf, size)
        DllCall("FlushFileBuffers", "Ptr", f.Handle)
        f.Close()

        ; About a third of a second in all for a file someone has in use.
        for delay in [10, 20, 40, 80, 160, 0] {
            if replace {
                err := SK_RenameReplacing(temp, path)
            } else {
                ; Move refuses to overwrite, which is what makes a first
                ; write safe for two writers to race. 8 = MOVEFILE_WRITE_THROUGH.
                err := DllCall("MoveFileExW", "Str", temp, "Str", path, "UInt", 0x8, "Int") ? 0 : A_LastError
                if (err = 80 || err = 183)          ; file exists, already exists
                    return "exists"
            }
            if !err
                return "written"
            if (!SK_InUse(err) || !delay) {
                SK_Log(name " not written (Windows error " err "); the previous file is unchanged.")
                return "failed"
            }
            Sleep(delay)
        }
    } catch Error as e {
        SK_Log(name " not written: " e.Message)
        return "failed"
    } finally {
        ; On success the temporary file has become the real one and this
        ; finds nothing. On every other path it is the cleanup.
        try FileDelete(temp)
    }
}

; Renames source to target, replacing any file there, in one step. Returns 0
; or a Windows error.
;
; By handle with POSIX semantics (Windows 10 1709 and later, NTFS): the name
; is replaced while readers keep the old file, and it works over a file this
; script still holds with delete sharing. MoveFileEx, the fallback where the
; volume does not support that, has to wait for readers.
SK_RenameReplacing(source, target) {
    ; DELETE | SYNCHRONIZE; share read, write and delete; OPEN_EXISTING.
    h := DllCall("CreateFileW", "Str", source, "UInt", 0x00110000, "UInt", 7,
                 "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
    if (h = -1)
        return A_LastError

    ; FILE_RENAME_INFO: Flags, then RootDirectory (a handle, so
    ; pointer-aligned), then FileNameLength in bytes, then the name.
    nameOffset := 2 * A_PtrSize + 4
    nameBytes := StrLen(target) * 2
    info := Buffer(nameOffset + nameBytes + 2, 0)
    NumPut("UInt", 0x3, info, 0)            ; REPLACE_IF_EXISTS | POSIX_SEMANTICS
    NumPut("UInt", nameBytes, info, 2 * A_PtrSize)
    StrPut(target, info.Ptr + nameOffset, "UTF-16")
    ok := DllCall("SetFileInformationByHandle", "Ptr", h, "Int", 22,    ; FileRenameInfoEx
                  "Ptr", info, "UInt", info.Size, "Int")
    err := ok ? 0 : A_LastError
    DllCall("CloseHandle", "Ptr", h)
    if (!err || SK_InUse(err))
        return err

    ; MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH.
    return DllCall("MoveFileExW", "Str", source, "Str", target, "UInt", 0x9, "Int") ? 0 : A_LastError
}

; Access denied (also what a delete-pending file gives), sharing or lock
; violation: someone has the file for a moment.
SK_InUse(err) {
    return err = 5 || err = 32 || err = 33
}

; Opens path with FileOpen's flags, waiting out a writer that holds it - up
; to a second, 50 ms at a time. Returns the File, or "" with why set to
; "missing" or "unavailable". Access denied gets three tries, not twenty-one:
; it passes in a moment for a file just deleted, and never for one the user
; has no rights to.
SK_Open(path, flags, &why) {
    why := ""
    Loop 21 {
        try
            return FileOpen(path, flags, "UTF-8-RAW")
        catch OSError as e {
            if (e.Number = 2 || e.Number = 3) {
                why := "missing"
                return ""
            }
            if (!SK_InUse(e.Number) || A_Index = 21 || (e.Number = 5 && A_Index >= 3))
                break
            Sleep(50)
        }
    }
    why := "unavailable"
    return ""
}

; An open file's bytes, from the start, as a Buffer.
SK_ReadAll(f) {
    f.Pos := 0
    buf := Buffer(f.Length)
    if (buf.Size > 0)
        f.RawRead(buf, buf.Size)
    return buf
}

; Bytes to text: UTF-8 unless a byte-order mark says UTF-16, the mark itself
; left out. Every byte is converted, a stray zero included, so a garbled file
; cannot pass for a shorter valid one.
SK_Decode(buf) {
    n := buf.Size
    if (n >= 3 && NumGet(buf, 0, "UChar") = 0xEF && NumGet(buf, 1, "UChar") = 0xBB && NumGet(buf, 2, "UChar") = 0xBF)
        return (n = 3) ? "" : StrGet(buf.Ptr + 3, -(n - 3), "UTF-8")
    if (n >= 2 && NumGet(buf, 0, "UChar") = 0xFF && NumGet(buf, 1, "UChar") = 0xFE)
        return (n < 4) ? "" : StrGet(buf.Ptr + 2, -((n - 2) // 2), "UTF-16")
    return (n = 0) ? "" : StrGet(buf, -n, "UTF-8")
}

; Copies a damaged locked file's exact bytes beside it, under a name no
; writer uses. Returns that path, or "" when the copy could not be made.
SK_SetAside(path, raw) {
    SplitPath(path, , &dir, , &stem)
    base := dir "\" stem ".damaged-" FormatTime(, "yyyyMMdd-HHmmss")
    Loop 9 {
        aside := base (A_Index = 1 ? "" : "-" A_Index) ".json"
        result := SK_WriteFile(aside, raw, raw.Size, false)
        if (result = "written")
            return aside
        if (result = "failed")
            return ""
    }
    return ""
}

; Temporary files left by a process killed in the middle of a write - only
; ones old enough that no live write can still own them.
SK_SweepAbandoned(path) {
    try {
        Loop Files, path ".*.tmp" {
            if (DateDiff(A_Now, A_LoopFileTimeModified, "Minutes") >= 5)
                try FileDelete(A_LoopFileFullPath)
        }
    }
}

SK_Guid() {
    g := Buffer(16)
    DllCall("ole32\CoCreateGuid", "Ptr", g)
    out := ""
    Loop 16
        out .= Format("{:02x}", NumGet(g, A_Index - 1, "UChar"))
    return out
}

SK_NewMap() {
    m := Map()
    m.CaseSense := false
    return m
}

; ---------------------------------------------------------------------------
; The locked file's format - the same in every product, or a key locked by
; one will not open in another.
; ---------------------------------------------------------------------------

; Reads the locked file strictly - unlike the plain file's forgiving reader,
; which serves hand edits. Other products write this file too, so a truncated
; or garbled one must be recognised as damaged, never read as fewer keys.
; Its string entries go into entries (ids case-insensitive, kept as spelt, so
; they survive a rewrite - except the second names for a provider, which
; become the first, as Plugin Core reads them); ids starting with "_" and
; values that are not strings are left out. Empty or blank counts as no
; entries.
SK_ParseLocked(text, &entries) {
    static alias := Map("anthropic", "claude", "xai", "grok", "x.ai", "grok", "custom", "custom_openai")
    entries := SK_NewMap()
    if !SK_ParseObject(text, &pairs)
        return false
    for pair in pairs {
        if (pair[2] != "string" || SubStr(pair[1], 1, 1) = "_")
            continue
        k := StrLower(Trim(pair[1], " `t`r`n"))
        entries[alias.Has(k) ? alias[k] : pair[1]] := pair[3]
    }
    return true
}

; Strict JSON: true only for exactly one JSON object and nothing after it
; (or an empty or blank text, which is no entries). pairs is then the
; object's own entries in the file's order, each [name, kind, value] with
; kind "string", "null" or "other" (a number, true, false, an object, an
; array) and value set for a string. A name given twice keeps its first
; place and its last value, as the plugins' reader has it.
SK_ParseObject(text, &pairs) {
    static ws  := "A)[ \t\r\n]*"
    static str := 'A)"((?:[^"\\\x00-\x1F]++|\\(?:["\\/bfnrt]|u[0-9A-Fa-f]{4}))*+)"'
    static num := "A)-?(?:0|[1-9][0-9]*+)(?:\.[0-9]++)?(?:[eE][+-]?[0-9]++)?"
    static lit := "A)(?:true|false|null)"

    pairs := []
    if (StrLen(Trim(text, " `t`r`n")) = 0)
        return true
    try {
        at := Map()                 ; name, exactly as spelt -> its place in pairs
        at.CaseSense := true
        stack := []                 ; "{" or "[" for each open container
        expect := "value"           ; value, value], key, key}, colon, next, end
        id := ""
        pos := 1
        Loop {
            RegExMatch(text, ws, &m, pos)
            pos += m.Len
            ch := SubStr(text, pos, 1)
            if (expect = "end")
                return pos > StrLen(text)
            if (pos > StrLen(text))
                return false        ; ended inside the object: truncated

            if (expect = "colon") {
                if (ch != ":")
                    return false
                pos++, expect := "value"
            } else if (expect = "next") {
                top := stack[stack.Length]
                if (ch = ",") {
                    pos++, expect := (top = "{") ? "key" : "value"
                } else if (ch = (top = "{" ? "}" : "]")) {
                    stack.Pop(), pos++, expect := stack.Length ? "next" : "end"
                } else {
                    return false
                }
            } else if (expect = "key" || expect = "key}") {
                if (ch = "}" && expect = "key}") {
                    stack.Pop(), pos++, expect := stack.Length ? "next" : "end"
                } else if RegExMatch(text, str, &m, pos) {
                    if (stack.Length = 1)
                        id := SK_Unescape(m[1])
                    pos += m.Len, expect := "colon"
                } else {
                    return false
                }
            } else if (ch = "]" && expect = "value]") {
                stack.Pop(), pos++, expect := stack.Length ? "next" : "end"
            } else if (ch = "{" || ch = "[") {
                if (!stack.Length && ch != "{")
                    return false    ; the file is one object
                if (stack.Length = 1)
                    Put("other", "")
                stack.Push(ch), pos++, expect := (ch = "{") ? "key}" : "value]"
            } else if !stack.Length {
                return false
            } else if RegExMatch(text, str, &m, pos) {
                if (stack.Length = 1)
                    Put("string", SK_Unescape(m[1]))
                pos += m.Len, expect := "next"
            } else if (RegExMatch(text, num, &m, pos) || RegExMatch(text, lit, &m, pos)) {
                if (stack.Length = 1)
                    Put(m[0] == "null" ? "null" : "other", "")
                pos += m.Len, expect := "next"
            } else {
                return false
            }
        }
    } catch {
        return false
    }

    Put(kind, value) {
        if at.Has(id)
            pairs[at[id]] := [id, kind, value]
        else
            pairs.Push([id, kind, value]), at[id] := pairs.Length
    }
}

; A JSON string's contents, already checked by SK_ParseLocked's pattern, with
; its escapes undone. A \u pair for a character beyond U+FFFF (as Python
; writes one) becomes that character.
SK_Unescape(s) {
    if !InStr(s, "\")
        return s
    out := "", i := 1
    while (j := InStr(s, "\", true, i)) {
        out .= SubStr(s, i, j - i)
        c := SubStr(s, j + 1, 1)
        switch c, true {
            case "u":
                code := Integer("0x" SubStr(s, j + 2, 4)), i := j + 6
                if (code >= 0xD800 && code <= 0xDBFF && SubStr(s, i, 2) == "\u") {
                    low := Integer("0x" SubStr(s, i + 2, 4))
                    if (low >= 0xDC00 && low <= 0xDFFF)
                        code := 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00), i += 6
                }
                out .= Chr(code)
            case "b": out .= "`b", i := j + 2
            case "f": out .= "`f", i := j + 2
            case "n": out .= "`n", i := j + 2
            case "r": out .= "`r", i := j + 2
            case "t": out .= "`t", i := j + 2
            default:  out .= c, i := j + 2      ; " \ /
        }
    }
    return out SubStr(s, i)
}

; The locked file as core writes it, byte for byte: the comment first, then
; the ids in core's order (ordinal, ignoring case), CRLF line ends; written as
; UTF-8 with no byte-order mark (SK_Update).
SK_RenderLocked(entries) {
    out := "{`r`n  `"_comment`": `"Supervertaler API keys, locked by Windows to this Windows account. "
         . "They cannot be read on another computer or by another account. Change them in any product's settings.`""
    for id in SK_SortedIds(entries)
        out .= ",`r`n  " SK_JsonString(id) ": " SK_JsonString(entries[id])
    return out "`r`n}`r`n"
}

; A Map's ids in core's order: ordinal, ignoring case.
SK_SortedIds(entries) {
    ; Sorted by Sort's case-sensitive (ordinal) order on the upper-cased ids,
    ; each line carrying its id's place in a list rather than the id itself,
    ; so no character in an id can upset the sort's separators.
    ids := [], lines := "", out := []
    for id in entries {
        ids.Push(id)
        lines .= RegExReplace(StrUpper(id), "[\x01\x02]", " ") Chr(1) ids.Length Chr(2)
    }
    if (ids.Length > 0) {
        for line in StrSplit(Sort(RTrim(lines, Chr(2)), "C D" Chr(2)), Chr(2))
            out.Push(ids[Integer(SubStr(line, InStr(line, Chr(1), true, -1) + 1))])
    }
    return out
}

; A JSON string as core's serializer writes one: the short escapes for
; " \ CR LF tab backspace form-feed, \u for the other control characters and
; for ' < > & and the three Unicode line breaks. Base64 needs none of them.
SK_JsonString(s) {
    if !RegExMatch(s, "[\x00-\x1F`"\\'<>&\x{85}\x{2028}\x{2029}]")
        return '"' s '"'
    static short := Map("`r", "\r", "`t", "\t", '"', '\"', "\", "\\", "`n", "\n", "`b", "\b", "`f", "\f")
    out := ""
    Loop Parse s {
        c := A_LoopField
        if short.Has(c)
            out .= short[c]
        else if (Ord(c) < 0x20 || InStr("'<>&", c) || Ord(c) = 0x85 || Ord(c) = 0x2028 || Ord(c) = 0x2029)
            out .= Format("\u{:04x}", Ord(c))
        else
            out .= c
    }
    return '"' out '"'
}

; ---------------------------------------------------------------------------
; Windows' own lock (DPAPI) and base64 - nothing hand-rolled. The contract
; every product keeps: the key, trimmed, as UTF-8 bytes with no byte-order
; mark and no terminating zero; CryptProtectData for the current user,
; CRYPTPROTECT_UI_FORBIDDEN, no description, no entropy; standard base64 with
; padding and no line breaks.
; ---------------------------------------------------------------------------

; Keeps crypt32.dll loaded for as long as Sidekick runs. DllCall loads a DLL
; that is not already loaded for each call and unloads it after, and that
; made every lock and unlock cost about 4.7 ms instead of 0.3.
SK_Crypt32() {
    static lib := DllCall("LoadLibrary", "Str", "crypt32.dll", "Ptr")
    return lib
}

; The key locked to this Windows account, in base64; "" on failure.
SK_Lock(text) {
    if (text = "")
        return ""
    SK_Crypt32()
    size := StrPut(text, "UTF-8") - 1       ; the terminating zero is not part of the key
    plain := Buffer(size + 1)
    StrPut(text, plain, "UTF-8")
    out := SK_Blob()
    if !DllCall("crypt32\CryptProtectData", "Ptr", SK_Blob(plain.Ptr, size), "Ptr", 0, "Ptr", 0,
                "Ptr", 0, "Ptr", 0, "UInt", 0x1, "Ptr", out, "Int") {
        SK_Log(Format("Windows would not lock a key (Windows error 0x{:08X}).", SK_HResult(A_LastError)))
        return ""
    }
    p := NumGet(out, A_PtrSize, "Ptr")
    try return SK_Base64(p, NumGet(out, 0, "UInt"))
    finally DllCall("LocalFree", "Ptr", p, "Ptr")
}

; Unlocks a base64 value made by SK_Lock, or by any other product. False when
; it is not base64 (err 0) or Windows will not unlock it (err is Windows'
; code as an HRESULT, such as 0x8009000B) - for the log only: the user's
; remedy is the same whatever it is.
SK_Unlock(b64, &text, &err) {
    text := "", err := 0
    b64 := Trim(b64)
    if (b64 = "")
        return false
    SK_Crypt32()
    ; CRYPT_STRING_BASE64: first the size, then the bytes.
    if (!DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 0x1,
                 "Ptr", 0, "UInt*", &size := 0, "Ptr", 0, "Ptr", 0, "Int") || !size)
        return false
    bin := Buffer(size)
    if !DllCall("crypt32\CryptStringToBinaryW", "Str", b64, "UInt", 0, "UInt", 0x1,
                "Ptr", bin, "UInt*", &size, "Ptr", 0, "Ptr", 0, "Int")
        return false

    out := SK_Blob()
    if !DllCall("crypt32\CryptUnprotectData", "Ptr", SK_Blob(bin.Ptr, size), "Ptr", 0, "Ptr", 0,
                "Ptr", 0, "Ptr", 0, "UInt", 0x1, "Ptr", out, "Int") {
        err := SK_HResult(A_LastError)
        return false
    }
    p := NumGet(out, A_PtrSize, "Ptr")
    n := NumGet(out, 0, "UInt")
    try text := (n = 0) ? "" : StrGet(p, -n, "UTF-8")
    finally DllCall("LocalFree", "Ptr", p, "Ptr")
    return true
}

; A DATA_BLOB: a 4-byte length, then a pointer - 8 bytes on 32-bit
; AutoHotkey, 16 on 64-bit with the padding.
SK_Blob(ptr := 0, size := 0) {
    blob := Buffer(2 * A_PtrSize, 0)
    NumPut("UInt", size, blob, 0)
    NumPut("Ptr", ptr, blob, A_PtrSize)
    return blob
}

; Bytes to standard base64, padded, on one line (CRYPT_STRING_BASE64 |
; CRYPT_STRING_NOCRLF).
SK_Base64(ptr, size) {
    if !DllCall("crypt32\CryptBinaryToStringW", "Ptr", ptr, "UInt", size, "UInt", 0x40000001,
                "Ptr", 0, "UInt*", &chars := 0, "Int")
        return ""
    out := Buffer(chars * 2)
    if !DllCall("crypt32\CryptBinaryToStringW", "Ptr", ptr, "UInt", size, "UInt", 0x40000001,
                "Ptr", out, "UInt*", &chars, "Int")
        return ""
    return StrGet(out, chars, "UTF-16")
}

; Windows' error as core logs it: a Win32 code as its HRESULT (13 ->
; 0x8007000D), an HRESULT as it is.
SK_HResult(err) {
    return (err > 0 && err <= 0xFFFF) ? (0x80070000 | err) : (err & 0xFFFFFFFF)
}
