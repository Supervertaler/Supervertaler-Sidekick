# Changelog

Supervertaler Sidekick – the free system-wide toolbox. Distributed as the
AutoHotkey script itself rather than as versioned builds, so the headings here
are dates.

This file starts on 2026-09-16. Anything before the entries below is in the git
history rather than here, because reconstructing it after the fact would be
guesswork.

## 2026-12-29

### Changed

- **API keys are kept only in the locked key file.** A key you save in
  **Settings → AI providers & keys…** now goes to
  `C:\Users\<you>\AppData\Roaming\Supervertaler\api-keys.locked.json` and
  nowhere else. That file is locked by Windows so that it opens only for your
  Windows account, and Supervertaler for Trados and Supervertaler for memoQ
  read and write the same one. Sidekick no longer writes keys to the shared
  `api-keys.json` in the data folder or to `settings.ini`.
- **Keys still lying about in plain text are locked and then removed.** When
  Sidekick starts, it locks every key it finds in the data folder's
  `settings\api-keys.json`, in the `[Keys]` section of `settings.ini` and in
  an old `ChatGptAPI.ini`. It checks that each key reads back from the locked
  file, and only then removes the plain copy: the key file is deleted, the
  `[Keys]` entries are blanked, and `ChatGptAPI.ini` is deleted if it holds
  nothing else. The first time you then open one of Sidekick's settings
  windows (AI providers & keys, the Library Editor, Text expansion, Hotkeys or
  About), a small window says so once: "New: your API keys are now stored more
  safely.", with how many keys were moved and where they had been kept (your
  data folder, Sidekick's own folder, or both). Until you have read it, the tray
  icon's menu also starts with "Your API keys were moved – read more…". If
  another Supervertaler product has already told you, Sidekick does not say it
  again. If the folder a key was in has ever
  been synced, shared or copied elsewhere, it is worth replacing that key at
  the provider; the window links to the Help page that explains why and how.
- **A file that is not a valid key file is never deleted.** Nor is one that
  holds two different keys for the same provider under two names, such as
  `anthropic` and `claude`: Sidekick leaves it where it is and says which
  provider, so that you can take out the key you do not use.
- **A key that could not be saved is said not to be saved.** If the locked
  file cannot be written, the providers window says "Your Anthropic key could
  not be saved, so the key used before is still in use." instead of "Saved",
  and that key does still work. **Save** now writes only the keys you changed
  in the window.

### Fixed

- **The key for a custom endpoint no longer disappears after Trados or memoQ
  saves a key.** Sidekick stored it under a name the plugins rename when they
  rewrite the key file; it now uses the name they use.
- **No temporary copy of your keys in the data folder.** Changing the shared
  key file used to pass through a temporary file beside it, in a folder that
  may be synced.

## 2026-12-27

### Fixed

- **A double tap of Ctrl, Shift or Alt counts only when you make it on the
  keyboard.** Key presses sent by another program could be taken for one. In
  Trados, starting or stopping a dictation by voice confirmed the segment and
  moved to the next, for anyone with "Confirm segment" on a double tap of Ctrl.

## 2026-12-26

### Fixed

- **The tabs of the main window are easy to read again on a high-resolution
  screen.** At 250% scaling the labels touched each other and the open tab
  looked like the other two. The tabs now have room around them, and the open
  one is purple with a line under it.

## 2026-12-21

### Changed

- **Claude Opus 5.6 and Claude Sonnet 5.6 replace Opus 5.5 and Sonnet 5.5.**
  Same prices, and Sonnet 5.6 is now the Claude default, also for a setup
  that leaves the model blank. A 5.5 model you chose yourself stays chosen.
  Anthropic keeps what you send to Opus 5.6 for 30 days, unless your
  organisation has agreed otherwise with Anthropic.

## 2026-12-17

### Changed

- **The AI model lists offer the providers' current models, and a retired
  model moves to its replacement.** GPT-6.3 Astra and GPT-6.2 Sol (now the
  OpenAI default) replace GPT-6 Astra and 6.1 Sol, Gemini 4 Carbon replaces
  Gemini 4 Argon, Mistral Large uses Mistral's current name, and DeepSeek's
  default is DeepSeek Flash. A saved model its provider has switched off,
  such as GPT-4o or Gemini 2.5 Pro, is sent as the provider's replacement.
  OpenRouter has withdrawn the free Qwen 3.8: asking it now says to choose
  another model, rather than moving you to the paid one.

## 2026-12-11

### Fixed

- **Long text expansions no longer come out garbled.** An expansion was
  typed as keystrokes, hundreds of them for a long one, with Shift and AltGr
  pressed and released around every capital, colon and euro sign. A program
  that fell behind on that stream, such as Notepad in Windows 11, dropped
  letters, lost capitals, put line breaks in the wrong place and typed "4"
  for "€". Expansions longer than 30 characters, and any with a line break,
  are now pasted in one go instead. Your clipboard is put back afterwards,
  also if something goes wrong, and is left alone if you copy something
  yourself in the meantime. The pasted text is kept out of the Clipboard list
  and out of Windows clipboard history (Win+V). Short expansions are still
  typed, so they still match the capitals you type (teh, Teh, TEH). A long
  one is pasted exactly as stored.
- **Expansions with {date}, {time} or {clipboard} keep the space (or other
  character) you typed to end the abbreviation.**
- **An expansion with {date}, {time} or {clipboard} and a double quote or
  " ;" in its text no longer stops all expansions from loading.**

The first start after this update rewrites the expansions file once, so the
change applies to the expansions you already have.

## 2026-12-05

### Fixed

- **The Clipboard list is drawn in full when the window opens.** The first
  time the main window opened after Sidekick started, the list came up mostly
  blank: only the selected row was drawn, the other rows showed just the
  right-hand ends of their text, and the rest appeared only as the mouse
  passed over them. The list is now redrawn whole each time the window
  appears.
- **The Clipboard list's Text column fits the list.** It ran a few pixels
  past the edge, which gave the list a horizontal scroll bar it had no use
  for, and after every new clip it shrank to a fixed width until the window
  was resized. It now always takes exactly the width the list has left.

## 2026-12-04

### Fixed

- **The main window no longer opens huge on a second monitor.** On a laptop
  set to a high scaling (such as 250%) beside a monitor at a lower one (such
  as 125%), the window could open with double-size text and run off the edge
  onto the laptop screen. Windows draws Sidekick at the scaling of whichever
  monitor it counts the window as being on, and a window hanging over onto the
  laptop screen was counted as the laptop's. The window now always opens
  wholly inside the monitor the pointer is on, made smaller if it was sized on
  a bigger screen, so it is drawn at that monitor's scaling. A window size
  saved while Windows ran at a different scaling is now converted, rather
  than reused as it was.

## 2026-11-29

### Added

- **Help and About, with the version number.** The menu ends with a new
  **Help** section: **Sidekick help** opens the documentation in your
  browser, and **About Supervertaler Sidekick…** shows which version you
  have, the folder it runs from, and a newer version if there is one. Both
  are in the tray menu too. The section is added for everyone, whatever your
  own menu holds, and does not appear in the Library Editor. A copy run from
  the source shows the version an installer built from it would have. (Released
  on its own, later the same day as 2026.11.29.6, which does not have it.)
- **Sidekick tells you when a newer version is out.** An installed Sidekick
  asks GitHub once a day, a minute after it starts, which release is the
  latest. If yours is older, the tray menu gets a **Get Sidekick …** entry
  that opens the download page, and a notification says so once. It downloads
  and installs nothing itself, and what it sends says nothing about you or
  your computer. Untick **Check for a new version at start-up** in the tray
  menu to switch it off. This starts with the first release that has it:
  older installs do not know to look.
- **Insert only the part you want from an AI answer.** An answer often wraps
  the text you asked for in "Here's a cleaned-up version:" and an offer of
  more. Sidekick now asks the model to mark the text that is meant to be
  pasted, and **Insert & close** types that and nothing else. When the answer
  offers several versions, each is shown with a number – **[1]**, **[2]** –
  and pressing that digit inserts it.
- **Enter inserts.** In the AI answer window, Enter does what **Insert &
  close** does. Select part of the answer first and Enter types just the
  selection. The line at the top of the window says which keys do what.

### Changed

- **No bullets in the starter menu.** Every entry of the menu a new install
  starts with, and of the Dutch ⇄ English language pack, began with "• ".
  The main window and the palette never showed them, so they were only
  clutter in the Library Editor and the classic pop-up menu. Your own menu
  is not touched: if yours has them and you would rather it did not, take
  them out in the Library Editor.
- **The model lists match the Trados and memoQ plugins again.** Gemini 4
  Argon replaces Gemini 3.1 Pro (Preview) as the top Gemini model, under
  Gemini and under OpenRouter, and Claude Haiku 5.5 joins the Claude list
  for small, mechanical requests. If you had Gemini 3.1 Pro chosen, it stays
  chosen and keeps working.
- **A blank model box means a current model.** The model Sidekick uses when
  you have not picked one is now Claude Sonnet 5.5, GPT-6.1 Sol, Gemini 3.8
  Flash, DeepSeek V4 Flash, and Claude Sonnet 5.5 on OpenRouter – the ones
  the lists recommend. They were Claude Opus 5, GPT-5, Gemini 2.5 Flash,
  `deepseek-chat` (which DeepSeek has withdrawn) and Claude Sonnet 5. A
  model you picked yourself is not touched.

- **An empty model box says which model it means.** In **AI providers &
  keys**, a QuickTrans engine whose model box is blank now shows its default
  in grey – "default: gemini-3.8-flash" – as the **AI menu actions use:**
  box already did.

- **Models and Show all models say what they do.** Hover over either in
  **AI providers & keys** for a tooltip, which also says how to get back to
  the short list: untick **Show all models**.

### Fixed

- **An error message can no longer be inserted.** After a failed request,
  **Insert & close** is greyed, so a provider's error is never typed into
  your document.

## 2026-11-19

### Changed

- **Claude Fable 5.2 replaces Claude Fable 5.1 in the Claude and OpenRouter
  model lists,** as in the Trados and memoQ plugins. Fable 5.2 is
  Anthropic's most capable model, released on 10 November 2026, at $8/$40 per
  million tokens instead of 5.1's $10/$50. If you had Fable 5.1 chosen, it
  stays chosen and keeps working; pick Fable 5.2 from the list to switch.
- **The Sv mark is purple.** Sidekick's icon – in the tray, on its shortcuts
  and on the installer – goes from black to purple, the new colour of the
  Supervertaler brand mark on supervertaler.com and in the docs. Sidekick
  wears the brand mark rather than a colour of its own, as before.
- **One tray icon for light and dark taskbars.** A purple disc shows on both,
  so the second, inverted icon that was swapped in on a dark taskbar is gone
  (`Sidekick-on-dark.ico`), and so is the code that watched the taskbar's
  theme to swap it.
- **The main window looks like Supervertaler.** It takes its colours from
  supervertaler.com instead of the plain Windows grey: a faint purple title
  bar and background (the title bar on Windows 11 only), white boxes and
  lists, purple **SOURCE** and **FROM** labels and row numbers, and a purple
  **Translate** button. In QuickTrans the selected translation has a light
  purple wash, so you can see which one Enter will insert. The menu tree and
  the clipboard list are drawn as File Explorer draws its lists, with arrows
  for folders instead of dotted lines and boxed plus signs. The other windows
  – the AI answer, the settings and the editors – still look as they did.
- **The purple Translate button cannot be reached with Tab.** Click it, or
  press `Ctrl+Enter`, which translates from anywhere on the QuickTrans tab.
- **The main window opens on the screen your mouse pointer is on.** It used to
  reopen exactly where you last closed it, which with two or more monitors
  could be a screen you were not looking at. It still remembers its size, and
  where on a screen you put it; only the screen is now the pointer's.

### Fixed

- **Translations in QuickTrans are no longer cut off.** A translation that
  needed one line more than its box had been given showed its last line as a
  sliver, most often at larger text sizes. Each box – and the source box – is
  now as tall as its text needs at the width it has.
- **The translations follow the window when you resize it.** They kept the
  heights they had before, so a narrower window cut them off and a wider one
  left gaps.
- **The status line at the bottom of the main window is no longer cut in
  half**, and the panes now run down to it instead of stopping short and
  leaving an empty band.

## 2026-11-03

### Added

- **Choose which AI answers your AI menu prompts.** **Settings → AI providers &
  keys…** now starts with **AI menu actions use:** – a provider (Claude,
  OpenAI, Gemini, Mistral, DeepSeek or OpenRouter) and a model, from the same
  lists the engine rows below it have. Until now this meant editing
  `settings.ini` by hand. The choice takes effect at once, without reloading.
  It is not saved while that provider has no key Sidekick can use, and the
  window says why. A prompt that names its own provider or model keeps it.

- **API keys are also locked to this computer.** Every key Sidekick saves in
  **Settings → AI providers & keys…**, and every key it finds in the shared key
  file when it starts, is now also kept in your Windows profile –
  `C:\Users\<you>\AppData\Roaming\Supervertaler\api-keys.locked.json` – locked
  by Windows so that it opens only for your Windows account. Supervertaler for
  Trados and Supervertaler for memoQ read and write the same file. The shared
  `api-keys.json` in the data folder is still written as before, so nothing
  changes in use; a later version will stop keeping keys in the data folder.
- **"Can't be read on this computer".** A key that Windows will not unlock for
  you – saved under another Windows sign-in, or before an administrator reset
  your Windows password – is never sent to a provider blank, and an older copy
  is not used in its place. The providers window says so under that key's box;
  an AI action, or that engine's row in QuickTrans, says "Can't use your … key –
  it can't be read on this computer…". Paste the key in again and click
  **Save**. Leaving the box empty and clicking **Save** keeps the stored key, as
  some causes pass by themselves.

### Changed

- **AI answers are shown formatted.** The answer window now shows headings,
  bold and italic text, bullet and numbered lists, tables, code, and sub- and
  superscript as the AI meant them, instead of the raw `#`, `**` and `-` marks.
  **Copy** puts the answer on the clipboard as plain text without those marks,
  and formatted as well, so Word pastes it with its headings and bold;
  **Insert & close** types the plain text. Right-click in the answer for
  **Copy** (what you selected), **Select all** and **Copy as Markdown** (the
  answer exactly as the AI wrote it). Error messages are shown exactly as they
  arrive.

### Fixed

- **Making the AI window bigger no longer puts its buttons over the answer.**
  They now stay below it.

- **A key saved in Sidekick at the same moment as one saved in a Supervertaler
  plugin no longer loses one of them.** Sidekick now takes the same lock on the
  shared key file as the plugins, and replaces the file in one step, so a save
  cut short can no longer leave it empty. A shared key file Sidekick cannot read
  – a slip made while editing it by hand, say – is no longer overwritten with
  only the key being saved; the providers window says which keys the plugins
  don't have yet.

## 2026-10-23

### Added

- **A licence.** Sidekick now has a `LICENSE` file. It stays free to use, for
  personal and professional work, with no licence key. Its source code is
  source-available, as for the Supervertaler plugins: you may read it, audit it
  and change your own copy, but not pass the program or the installer on.
  Installing it for the people in your own organisation is allowed. JXON and the
  copy of AutoHotkey the installer brings keep their own licences.

### Changed

- **The code that lets Sidekick's menus follow dark mode is rewritten.** The few
  lines that did it were the last ones carried over from
  ChatGPT-AutoHotkey-Utility, where Sidekick's AI handling began; nothing of that
  project's code remains. The new version also checks that Windows has the two
  system calls before using them. Nothing changes in use: it makes the same two
  calls as before.

## 2026-10-18

### Added

- **An installer, for anyone who has never used AutoHotkey.** Download
  `Supervertaler-Sidekick-Setup.exe` from the GitHub releases and run it. It needs
  no administrator rights and brings its own copy of AutoHotkey, so there is
  nothing to install first. It asks where Sidekick should go and suggests a
  `sidekick` folder in the Supervertaler data folder, because your menu, clipboard
  history, notes and settings live in that folder too; it refuses Program Files,
  where Sidekick could not save anything. It offers to start Sidekick when you sign
  in. An update closes Sidekick properly first, so a note being typed is saved, and
  never touches your `data` folder or `settings.ini`; uninstalling leaves both and
  says where they are. Running `Sidekick.ahk` with your own AutoHotkey works as
  before.

### Changed

- **Ctrl+R and Ctrl+Shift+D are no longer claimed on a new install.** `Ctrl+R`
  reloaded Sidekick in every program, which took it away from browsers (reload)
  and Word (right-align); `Ctrl+Shift+D` started dtSearch, which most people do not
  have. Both are off by default now. **Settings → Reload Sidekick** is in the menu,
  and either key can be given back in **Settings → Keyboard shortcuts**. An install
  that already has them in `settings.ini` keeps them.

## 2026-10-17

### Added

- **Text size buttons on the QuickTrans tab.** A small **−** and **+** at the right
  end of the Source line, for the mouse: the same steps as `Ctrl+-` and `Ctrl+=`,
  remembered the same way, and they grow the note on the Scratchpad tab too. After
  a click the focus goes back to the selected translation, so `1`–`9` and Enter
  still insert.

### Changed

- **The character keys can be changed or switched off.** `Ctrl+Shift+3` (€),
  `Ctrl+Shift+6` and `Ctrl+Shift+-` (en and em dash), `Ctrl+Shift+9` and
  `Ctrl+Shift+0` (‘ and ’), `Ctrl+Shift+'` (‘ ’ around the selection),
  `Ctrl+Shift+O` (a bullet) and ``Ctrl+Shift+` `` (a backtick) were written into
  the script itself. They are built-in shortcuts now, on the same keys, in
  **Settings → Keyboard shortcuts**, where each can have another key, be limited
  to some programs, or be turned off. `Ctrl+Shift+7`, which opened one person's
  Talon folder, is gone.

- **Searches open in your default browser.** Every web search in the starter menu,
  Google this! (`Ctrl+/`) and Microsoft Terminology Search used to open Microsoft
  Edge whatever browser you use.

- **A tidier starter menu for new installs.** The menu a first run copies into
  `data\` loses what only made sense on the machine it came from: the voice-command
  notes, the AutoCorrect entry, a regex placeholder, the Dutch–English translation
  prompts (QuickTrans does translation), Localize, the GitHub-issue summary, the
  dtSearch and LogiTerm searches, the Oxford Premium search, "Edit Sidekick.ahk",
  and the hints naming text expansions a new install does not have. The HTML link
  snippet is now a plain template. A menu you already have is never changed.

- **Model lists come in two tiers, as in Supervertaler for Trados.** Each
  engine's dropdown in **AI providers & keys** now opens on the few models worth
  recommending, the same short list the Trados plugin shows, and picking one
  shows its verdict and price on the status line. **Show all models** adds
  everything the provider lists for your key; **Models** beside an engine does
  the same for that one engine. A provider's own list runs to dozens of dated
  snapshots and previews, which was all the dropdown used to show. Show all
  models replaces the **Fetch all models** button, which it does the work of.
  The short list is a copy of Trados's, so it changes when that one does.

## 2026-09-19

### Added

- **Scratchpad.** A third tab beside Clipboard and QuickTrans, and `Ctrl+Alt+N` to
  land in it with the caret already at the end of the note. Plain text in
  `data\scratchpad.txt`; it saves itself a beat after typing stops, when the window
  closes, and when the script exits or reloads. A hand edit made while Sidekick is
  running is picked up on the way into the tab, so typing cannot silently overwrite
  it, and a note that cannot be read is never saved over.

- **Text size, on the keys a browser uses.** `Ctrl+=` and `Ctrl+-` in the main
  window, `Ctrl+0` back to 9pt, remembered in `settings.ini`. It is not a zoom of
  the window: what grows is the text you sit and read and write – the note, the
  QuickTrans source box and the translations – while the clipboard list, the menu
  tree, the labels and the buttons stay the size they are. The QuickTrans tab
  measures its boxes in lines of that text, so a translation still gets as many
  lines as it needs at any size.

- **The tab the window opens on is a choice.** Clipboard, QuickTrans, Scratchpad
  or "last used", from an **Opens on:** box that sits in the spare space on the tab
  strip rather than in a settings dialog. It applies to the plain shortcut only –
  the QuickTrans and Scratchpad keys name the tab they want and always get it – and
  the box hides itself rather than sitting on top of the tabs when the window is
  too narrow for both.

### Fixed

- **The Scratchpad box hung past the bottom of its tab.** It was built from the
  QuickTrans tab's first row, which starts lower than the tab body does. It now
  takes the same rectangle as the clipboard list, read from it rather than written
  down a second time.

- **Keys typed in a text box arrive in order.** The window caught digits, arrows,
  Home/End and Enter and sent them on again, which put them back a beat late –
  typing "7 copies" into the QuickTrans source box could produce "  copies7". They
  are now registered under a condition instead, so while the caret is in the note or
  the source box they are not hooked at all. Home, End and → no longer jump into the
  menu tree from the source box either, and `Ctrl+Enter` only translates on the tab
  that has something to translate.

## 2026-09-13

### Added

- **Language packs.** The search sources that belong to one language pair, as data
  rather than as code: `nl-en.json` replaces the separate `nl` and `en` sets in one
  click, and the pack appears as a single submenu inside Web searches, named by its
  pair. MultiSearch became data with them.
- **Double-tap keyboard shortcuts**, an **Add another key** button, and a resizable
  shortcut editor.

## 2026-09-09

### Changed

- **The mark is black.** The three products are told apart by the colour of the
  same mark – blue for Trados, vermillion for memoQ, black for Sidekick, which is
  also the mark on supervertaler.com. Recoloured by draining the saturation and
  remapping the value rather than by flood-filling, so the anti-aliased rim
  survives; all nine frames are mapped against one range taken from the largest, so
  the 16px and the 256px versions are the same black.
- **The tray icon follows the taskbar.** A black disc on a dark taskbar leaves the
  white "Sv" floating, so a dark taskbar gets the mark inverted. The state read is
  `SystemUsesLightTheme` – the taskbar – rather than `AppsUseLightTheme`, which is
  application windows and is commonly set the other way round. Windows broadcasts
  `WM_SETTINGCHANGE` when the theme is switched, so the icon follows without a
  timer polling the registry.

## 2026-09-06

### Changed

- **API keys are shared with the Supervertaler plugins.** The file the plugins
  keep is read first, and the providers window writes to it, so a key rotated in
  one place is rotated everywhere.
