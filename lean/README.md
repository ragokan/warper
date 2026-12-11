# Warper

A terminal-focused, **fully offline** `warp-oss` build from branch `main`. It never signs in,
never contacts Warp's servers and takes its settings only from the local `settings.toml`. Stable
Warp's files are read only. `master` stays at upstream; nothing is pushed by this tooling.

Display name: **Warper**; app IDs, data directories and URL scheme are unchanged. The app icon is
Warp's black-on-white Cow icon (`app/DockTilePlugin/Resources/cow.png`), so the Dock, Finder and
desktop notifications all show it. Warper supports macOS on Apple silicon only; releases ship
`warper-macos-arm64.zip` and `.dmg` (0.3.6 and earlier also had a Linux arm64 build).

## Build

With Rust 1.92.0 and the upstream native build prerequisites installed:

```sh
lean/build.sh          # release-like binary in target/lean
lean/build.sh --check  # type-check the same lean feature set
lean/build.sh --dev    # incremental binary in target/debug
```

All modes select `warp-oss`, with `--locked --no-default-features` and the same terminal
features, including `lean` and `jemalloc`. Builds print the binary path. Profile `lean` inherits
release, keeps unwinding, removes debug info and symbols, and disables cross-crate ThinLTO.
ThinLTO roughly doubled a rebuild's CPU time for 2-4% terminal throughput (measurements in
`PROGRESS.md`, 2026-12-03). Neither `release_bundle`, GUI/voice, crash reporting nor any NLD
classifier/heuristic is selected. `gui` is an upstream voice dependency group; the binary still
has the desktop GUI.

The build script defaults to four Cargo jobs and uses `nice -n 10` to leave CPU time for
interactive work. Set `CARGO_BUILD_JOBS=3` to limit parallelism further. The two development modes
use the dev profile and reuse its incremental state in the same checkout. Use the release-like
binary to benchmark terminal behavior and test packaging.

Build and test on ragmini (Mac mini, Apple silicon, 24 GB), natively and one build at a time: the
lean build of the `warp` crate alone peaks at about 10-12 GB in one `rustc` (fewer jobs barely
lower it). The release build takes about 6 minutes from scratch and 4 after a `warp`-only change.
It needs Xcode with its Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain` if a build
fails compiling the `warpui` shaders) and `protoc`. The binary lands in `target/lean/warp-oss`,
already gitignored. Tests use the dev profile with the same features:

```sh
features=$(sed -n 's/^features=//p' lean/build.sh)
cargo test --locked -p warp --lib --no-default-features --features "$features" <filter>
cargo test --locked -p warp --lib <filter>   # the same tests in the default build
```

In the dev profile `debug_assert!` is on; `lean_registered_surfaces_exclude_removed_features` fails
there at baseline (`WorkspaceRegistry` registered twice). Do not run `script/run`, bootstrap, or
reference-fork code for this build.

## Install

Download `warper-macos-arm64.zip` or `.dmg` from the latest `lean-v*` release of
`ragokan/warper` and move `Warper.app` to Applications. To package a local development build:

```sh
bash lean/ci/bundle-macos.sh target/lean/warp-oss dist
```

The [release procedure](ci/README.md) signs with the publisher's Developer ID Application
identity and does not notarize, because releases are installed only on the publisher's own Macs.
macOS may ask for Files & Folders access once when upgrading from the old ad-hoc signature.

Warper keeps `settings.toml` (and `keybindings.yaml`, themes, `avatar.*`) in `~/.warp-oss`, its
data in `~/Library/Application Support/dev.warp.WarpOss` and its log in
`~/Library/Logs/warp-oss.log`. Terminal fonts, shell bootstrap and normal UI assets are embedded.
No Oz skills or remote-server binaries ship.

## Offline

Warper has no account. Startup never reads the keychain, so the app is always signed out, and
there is no sign-in, sign-up, Log out, Account page or Settings sync toggle. `warposs://auth` links
and `warposs://settings/account` are ignored. Settings live only in `settings.toml`
(`~/.warp-oss/settings.toml`); sync it between
machines with your dotfiles. Edits to the file are picked up while Warper runs. The
`account.is_settings_sync_enabled` key is hidden and ignored.

The gates, each reusing an upstream code path:

- The secure-storage service is the existing "unavailable" provider (the one the remote daemon
  uses): reads find nothing and writes/removals are no-ops. Warper therefore never signs in and
  can never delete credentials that an earlier Warper or Warp stored.
- Upstream already skips workspace polling, cloud-object polling, referral lookups and the
  login-gated prompts while signed out. Login-gated prompts and `auth::log_out` (which deletes the
  local database) are additionally inert under lean.
- The settings syncer runs in its inert mode (`SettingsMode::should_sync_to_cloud`, as for the
  TUI), so it neither reads from nor writes to the cloud.
- Telemetry, crash reporting, autoupdate and the changelog were already off.
- As a fail-safe, every `http_client::Client` resolves hostnames through a resolver that always
  fails and ignores proxies, so a request that bypasses the gates above is refused before it opens
  a connection. WebSocket users are all behind the disabled surfaces. The guard is name-based: it
  does not stop a request to a literal IP address, which is blocked in practice only because no
  lean code makes one.

Older Warper builds stored a login in the platform keychain. Warper leaves it alone; delete it
yourself if you want it gone: delete the `dev.warp.WarpOss` items in Keychain Access.

## Hidden surfaces

Lean also hides AI/Drive/MCP/notebooks, analytics/crash-reporting actions, sharing, teams,
billing and referrals from bindings, slash commands, menus, tips, login copy, banners,
tooltips and the settings schema.
Hidden preferences remain stored: registration excludes them and the TOML backend refuses their
writes/deletes while preserving the loaded document.
Lean no longer performs the legacy privacy migration or GetUserSettings, and its settings
syncer is inert, so seventeen upstream syncer tests are lean-excluded, as are twenty-two in
`terminal/view_tests.rs` that assert Agent Mode, CLI-agent and Vim-banner behavior; all run with
default features.
Ten other upstream tests are lean-excluded: four in
`search/slash_command_menu/static_commands/commands_tests.rs` assert removed slash commands;
six in `util/openable_file_type_tests.rs` assert Warp editor/viewer behavior. All remain
enabled with default features.
`notifications.preferences` is the preservation exception: its full compound schema/value
remains so ordinary terminal notifications still persist; the agent row is hidden. Referral
themes that an earlier login already unlocked stay unlocked; no new referral lookup is made.

Also hidden: local/cloud workflows; Warp's editor/review/file tree and Markdown viewer;
tab/launch configurations, groups/pins/colours/vertical tabs; block bookmarks/filter/sticky
headers/compact mode; community/help links; Vim and command corrections (error underlining and suggested fixes). File and Markdown
links use the selected external editor, `$EDITOR`, or the system default. Plain tabs, rename,
blocks, Find, copy and syntax highlighting remain. The “Show Warp network log” binding
(`input:insert_network_logging_workflow`) is hidden with Workflows; the Privacy-page viewer stays.

## Coding agents

Warper recognizes four coding-agent CLIs: Claude Code (`claude`), Codex (`codex`), OpenCode
(`opencode`) and Antigravity (`agy`, `antigravity`), also through shell aliases. While one runs
as a long-running command, the pane shows the agent's toolbar: its logo, Attach File, the diff
stats, working directory and git branch. Shells advertise `WARP_CLI_AGENT_PROTOCOL_VERSION`, so
the agents' Warp plugins (or agents that emit the protocol natively, like Antigravity) send
structured events: the pane tracks the agent's status, and a desktop notification is sent when it
finishes or needs input while you are in another window (Settings → Features → notifications).
Settings → Features → Coding Agents → "Show coding agent toolbar" (or "Enable/Disable coding
agent toolbar" in the command palette) turns the toolbar on or off; it is
`agents.third_party.should_render_cli_agent_toolbar` in `settings.toml`. Off hides only the
toolbar: status tracking and notifications stay. The toolbar always uses the default layout; the
other stored `agents.third_party.*` toolbar settings are kept but ignored.
Codex without its plugin reports completion through its OSC 9 notification. Install the plugins
yourself; Warper has no plugin installer.

Not included: the rich-input composer, voice input, the in-app notification inbox, plugin install
chips, the coding agents settings page, custom toolbar commands, sharing/remote control, and the
file explorer and code review panes. Other agents (Gemini, Amp, Copilot, …) run as plain commands,
and their structured notifications are dropped; since shells now advertise the protocol, their
plugins may no longer fall back to legacy notifications.

## Avatar

The round button at the top right opens the avatar menu. It shows the Yoda image built into
Warper. To use your own, put `avatar.png`, `avatar.jpg` or `avatar.jpeg` (first match wins) in the
config directory that holds `settings.toml` (`~/.warp-oss`). The gear icon only shows while the image loads or if it cannot be decoded. The image is
looked up once per run and cropped to a circle; restart Warper after replacing it.

## Updates

Warper never looks for updates itself. **Check for Updates…** (Warper menu, avatar menu or
command palette) opens a tab that runs the bundled `warper-update` script. The script
asks the GitHub releases of `ragokan/warper` for the latest `lean-vX.Y.Z` and says "up to date"
unless it is newer than the installed version; otherwise it shows the version and release link
and asks before doing anything. If the installed version is unknown it says so and asks too,
instead of treating the release as an update. On yes it downloads the release archive and `SHA256SUMS`, aborts
on a missing or mismatching checksum, installs, then asks whether to restart Warper now (open tabs
close). On yes the script starts a detached relauncher that sends no signal: it waits up to 60 s
for Warper's process to exit, then starts the new version, and Warper quits through its normal
shutdown, so the usual state save runs. It skips the "Quit Warp?" dialog, because you just
confirmed; unsaved code changes still raise it. If Warper never exits (say, you cancel that
dialog) the relauncher gives up silently. Answer no and the update applies the next time you
launch it. The tab hands Warper's PID to the script, so run from another terminal the script just
installs.

It replaces the running `Warper.app` in place, without sudo. The old app waits in the
hidden `.warper-update.*` folder beside it until the new one is in place (and is moved back if
that fails; if even that fails the folder is kept and named), then it is deleted, together with
a `Warper.previous.app` left by an older updater. If the app's folder is not writable it says so
and stops. The installed version is the bundle's `CFBundleShortVersionString`; other platforms
are refused.

## Patches

The terminal-focused removals are gated by `lean`. The behavior-preserving performance
fixes listed below also apply to default builds.

| Path | Change and reason |
| --- | --- |
| `Cargo.toml` | Stripped release-derived `lean` profile without LTO. |
| `app/Cargo.toml` | `lean` feature forwards the executor limit to `warpui_core`. |
| `crates/warpui_core/Cargo.toml` | Adds opt-in `lean` feature. |
| `crates/warp_assets/Cargo.toml`, `crates/warp_assets/src/lib.rs`, `app/Cargo.toml` | Lean does not embed `async/png` (onboarding, launch-modal and Oz imagery that no lean surface shows); `async/jpg` theme backgrounds and `bundled/` stay. A missing asset only fails that image's load. |
| `crates/warpui_core/src/lean.rs`, `keymap.rs`, `platform/menu.rs`, `crates/warp_core/src/context_flag.rs` | Central lean surface/settings policy, binding/menu filters and disabled legacy contexts; also hides Log out, Sign up, Settings sync, the Account page binding and the `account.is_settings_sync_enabled` key. |
| `crates/warpui/src/platform/mac/menus.rs` | Reads the shared display-name helper for macOS app-menu labels. |
| `crates/warpui_core/src/ui_components/link.rs` | Filters hidden help links while keeping privacy links. |
| `crates/settings/src/registration.rs`, `crates/warpui_extras/src/user_preferences/toml_backed.rs` | Excludes hidden settings from registration and prevents writes/deletes without changing the loaded document. |
| `app/src/root_view.rs` | Uses the display-name helper for transferred-tab window titles. |
| `crates/warpui_core/src/async/native/executor.rs` | Caps the shared background executor at four workers. |
| `app/src/features.rs`, `lean/build.sh` | Final terminal allowlist removes AI, MCP, Oz, cloud agents, sharing, recording, update, changelog and telemetry flags; it keeps `CodexPlugin` (structured Codex notifications) and turns on `BoxDrawingGlyphs` (cargo feature `box_drawing_glyphs`; upstream enables it only for dogfood), which draws solid box-drawing lines as cell-filling rectangles, so bars such as OpenCode's `┃` have no seams at tall line heights. Existing user-preference precedence pins exclusions off even if server experiments call `set_enabled`. Runtime feature menu is also disabled. |
| `app/src/settings/input.rs` | Keeps input-style schema copy terminal-focused; both stored styles still persist and sync. |
| `app/src/settings/ai.rs` | Effective AI availability is always false, including after login; stored choices remain intact. |
| `app/src/settings/privacy.rs` | Effective collection stays off; legacy privacy fetch/migration cannot overwrite stored or synced choices. Secret-regex initialization remains. |
| `app/src/drive/settings.rs` | Hides Drive surfaces without disabling settings sync. |
| `app/src/lib.rs` | Never uses the platform keychain (the existing "unavailable" secure storage), so the app is always signed out; disables loopback HTTP, outlining/index restoration, Oz/agent/remote CLI modes custom AI endpoint initialization and AWS AI-credential subscriptions. Normal terminal-server workers remain available. |
| `app/src/ui_components/avatar.rs`, `app/src/workspace/view.rs`, `app/assets/bundled/jpg/warper_avatar.jpg` | The avatar button shows the user's `avatar.png`/`.jpg`/`.jpeg` from the config directory, else the built-in Yoda image (an always-embedded bundled asset); the gear icon is only the loading and decode-failure placeholder. |
| `app/src/lean_update.rs`, `app/src/quit_warning/mod.rs`, `app/src/workspace/mod.rs`, `app/src/workspace/view.rs`, `app/src/app_menus.rs`, `app/src/util/bindings.rs` | Lean-only "Check for Updates…" command (app menu, avatar menu, command palette) opening a tab that runs the `warper-update` in the app bundle's `Resources`; Warper itself makes no request. The restart quit skips the Quit dialog unless code is unsaved. |
| `crates/settings/src/lib.rs` | GUI settings never sync to the cloud: the syncer runs in the same inert mode as the TUI's. |
| `app/src/server/cloud_objects/listener.rs` | Never starts the cloud-objects websocket, even with objects cached from an earlier login. |
| `crates/http_client/src/lib.rs` | Fail-safe: every client resolves hosts through a resolver that always fails and ignores proxies, so no request can leave the machine. |
| `app/src/auth/auth_manager.rs`, `app/src/auth/mod.rs`, `app/src/workspace/view.rs` | Login-gated prompts, sign-up and log-out are inert; log-out would delete the local database. |
| `app/src/menu.rs`, `app/src/settings_view/settings_page.rs`, `app/src/settings/schema_generation.rs` | Filters menu entries, settings widgets and schema keys through the central lean policy. |
| `app/src/util/openable_file_type.rs`, `app/src/banner/view.rs`, `app/src/tab.rs`, `app/src/tips/tip_view.rs` | Uses external file openers and hides removed-feature banners, tab actions and tips. |
| `app/src/system/info.rs` | Stops five-second process-stat sampling; retains the model and initial reading for normal consumers. |
| `app/src/ai/mcp/templatable_manager.rs` | Allows the unused legacy-conversion event only under lean, where its cloud producer is excluded. |
| `app/src/ai/mcp/templatable_manager/native.rs` | Skips the cloud subscription that can migrate/delete MCP objects, restore/migration, built-in Factory MCP and every actual MCP spawn, including explicit spawn requests. |
| `app/src/ai/mcp/file_mcp_watcher.rs` | Reuses the inert watcher; no MCP filesystem scans/subscriptions. |
| `app/src/ai/skills/file_watchers/skill_watcher.rs` | Empty skill watcher; no provider/repository scans or subscriptions. |
| `app/src/ai/llms.rs` | No public or authenticated model-catalog background fetch. |
| `app/src/ai/harness_availability.rs` | No harness/credential background fetch. |
| `app/src/ai/connected_self_hosted_workers.rs` | No cloud-worker discovery requests. |
| `app/src/ai/request_usage_model.rs` | No AI credit/usage requests after login or activation. |
| `app/src/ai/execution_profiles/profiles.rs` | Uses inert local CLI profile state; no AI profile migration or cloud writes. |
| `app/src/settings_view/mod.rs` | Constructs only Appearance, Features, Keybindings, Privacy and About (no Account page) and registers only their palette actions; excluded AI/billing pages cannot start fetches. |
| `app/src/settings_view/update_environment_form.rs` | Suppresses hidden cloud-environment GitHub discovery, including initialization and refocus triggers. |
| `app/src/settings_view/privacy_page.rs` | Hides controls for unavailable telemetry, crash and cloud AI collection. |
| `app/src/settings_view/appearance_page.rs` | Hides agent/notebook font, Drive and agent-tab options, including their palette toggles; the central widget filter also hides Project Explorer. |
| `app/src/settings_view/features_page.rs` | Hides the changelog control; keeps command and agent desktop-notification controls. |
| `app/src/terminal/view/init.rs` | Disables unconditional latest-agent-message and save-to-Drive shortcut commands. |
| `app/src/terminal/buy_credits_banner.rs` | Hides the AI-credit purchase banner, including the logged-in zero-credit state. |
| `app/src/terminal/cli_agent.rs`, `app/src/terminal/view/use_agent_footer/mod.rs` | CLI-agent detection and the toolbar cover only Claude Code, Codex, OpenCode and Antigravity (`CLIAgent::is_enabled_in_build`); no warpify or "Use agent" footer, and per-wakeup toolbar repaints only while one of those agents runs. Rich input stays flag-disabled. |
| `app/src/ai/blocklist/agent_view/agent_input_footer/{mod,toolbar_item}.rs`, `app/src/context_chips/display_chip.rs` | The CLI-agent toolbar has no settings button (lean has no coding agents settings page) and no file explorer button (the project explorer is hidden), and its diff-stats chip does not open the code review pane lean lacks. |
| `app/src/terminal/session_settings.rs`, its readers in `app/src/terminal/local_tty/terminal_manager.rs`, `app/src/context_chips/{current_prompt,prompt_type}.rs` | `SessionSettings::cli_agent_toolbar_chip_selection`: lean always uses the default toolbar layout, since the hidden layout setting has no UI there (an upstream-era empty layout otherwise hides every chip for good). |
| `crates/warpui_core/src/lean.rs`, `app/src/settings_view/features_page.rs`, `app/src/settings/ai.rs` | The toolbar's on/off setting (`agents.third_party.should_render_cli_agent_toolbar`) is the one `agents.*` key lean registers and writes; the Features page shows it under Coding Agents, with the "Enable/Disable coding agent toolbar" palette pair (outside lean both live on the coding agents page). |
| `crates/warp_core/src/cli_agent_protocol.rs`, `crates/warp_terminal/src/local_tty/{unix,windows/environment}.rs` | New shells get `WARP_CLI_AGENT_PROTOCOL_VERSION` without `HOANotifications`, so CLI-agent plugins send the structured notifications lean handles. |
| `app/src/workspace/mod.rs` | Disables hidden settings/Drive search shortcuts and macOS Oz install actions. |
| `app/src/terminal/universal_developer_input.rs` | Hides the AI mode/context/model toolbar while keeping the normal command editor and saved input style. |
| `app/src/terminal/input.rs`, `app/src/terminal/{settings,settings_tests}.rs`, `app/src/terminal/input/classic.rs`, `app/src/workspace/view.rs` | Stable Warp enables AgentView and renders terminal mode through `render_terminal_input` (flush, same background as the pane, top separator only at `show_block_dividers`); lean keeps AgentView off, so universal input takes that upstream layout instead of the universal card. Input spacing follows upstream (normal for universal input); block spacing is unchanged from 0.4.4. The default build is unchanged. |
| `app/src/themes/{theme,default_themes,theme_tests}.rs` | Lean ships only the four Monokai Pro built-ins (Darker, Darker++, Even Darker, Darkest, in that order) with Monokai Pro Darker as the default, the `WarpThemeConfig::theme` fallback and the system-theme defaults. Other built-in kinds stay in the enum for settings deserialization, are skipped in the lean settings schema, and fall back to Monokai Pro Darker; custom theme files still list after the built-ins. The default build keeps every theme and the Dark default. |
| `app/src/workspace/view.rs` | Hides and disables the legacy AI assistant fallback and removes changelog/billing/referral menu entries. |
| `app/src/uri/mod.rs` | Ignores AI, cloud-agent, MCP, Drive, shared-session and auth deep links and the Account settings route; keeps normal terminal URLs. |
| `app/src/changelog_model.rs` | Rejects every changelog request, including explicit actions. |
| `app/src/terminal/view.rs` | Handles intercepted `warp://cli-agent` OSC 777 payloads only from the integrated CLI agents and drops the rest. |
| `app/src/terminal/alt_screen/alt_screen_element.rs` | Lean samples the alt-screen background color only while an integrated CLI agent runs with its toolbar on, the sample's only lean consumer. Lean also draws unstyled alt-screen cells in the terminal font weight (`appearance.text.font_weight`); upstream uses the default weight there, so full-screen apps such as OpenCode ignored the setting while the block list honoured it. |
| `app/src/editor/view/mod.rs`, `app/src/editor/view/mod_tests.rs` | Lean stops the editor cursor blink (and its redraw timer) after 30 s without an editor event; the next event restarts it. A window that is not the active one already stops the timer upstream; a test pins both. |
| `app/src/lib.rs`, `app/src/settings/import/{model,view,model_tests}.rs`, `app/src/settings_view/{appearance_page,appearance_page_tests,mod,mod_tests}.rs`, `app/src/view_components/filterable_dropdown.rs` | Lean does not enumerate and load every system font at startup: the settings-import search (which needs the font list) starts when the import block is first added, and the Appearance page requests the list the first time its font dropdown is opened (selecting the page, as a restored background Settings tab does, only refreshes the dropdown's label; lean's default settings section is Appearance, since it has no Account page). A font list that arrives while the user is already searching keeps a match selected, so Enter works. The configured font and its fallbacks load on demand as before. On macOS the "Import External Settings" entry therefore stays listed until it is used (the block closes itself when nothing is found). |
| `app/src/ai_assistant/panel.rs`, `app/src/ai_assistant/panel_tests.rs` | Lean does not start the AI assistant panel's 60 s refresh tick. Every window builds a panel that lean never shows, and the tick repainted the idle window once a minute. |
| `app/src/lib.rs` (startup), `crates/warp_core/src/interval_timer.rs` | Lean logs the existing startup phase timings once the first frame is drawn (`Startup timing: …`), since it never sends the signed-in telemetry that carries them, and skips the download-method report, which on macOS ran `brew list --cask warp` at every launch for a telemetry field. It also skips indexing global AI rules (`~/.agents/AGENTS.md` and similar). |
| `app/src/terminal/local_shell/mod.rs` | Lean does not start a login shell at launch to read `$PATH`; its only reader is the hidden Drive secrets dialog, which falls back to the login shell's own `PATH`. |
| `crates/watcher/src/home_watcher.rs`, `crates/watcher/src/home_watcher_tests.rs` | Lean registers no watch on the home directory: its subscribers (MCP config, skills, global rules) are AI-only, and on macOS the non-recursive watch is an FSEvents stream over the whole home tree. The singleton stays so AI-only code that looks it up cannot panic. |
| `crates/repo_metadata/src/local_model.rs`, `crates/repo_metadata/src/local_model_tests.rs` | Lean does not index (walk and recursively watch) every repository a session enters; the file tree, `@` menu, command-palette file search and AI context that read the index are all off. Repository detection itself, used by git status, is unchanged. |
| `app/src/lean_update.rs`, `app/src/lean_update_tests.rs`, `app/src/settings_view/about_page.rs` | The About page shows the installed version (the bundle's `CFBundleShortVersionString`, which `warper-update` also reads), since lean compiles no release version into the binary and the page used to show `v#.##.###`. |
| `app/src/appearance.rs` | The packaged Cow icon stays in Finder. Custom Dock icons are applied in memory; Warper keeps the bundle sealed and avoids re-encoding an icon after each update. |
| `lean/ci/bundle-macos.sh`, `lean/ci/entitlements.plist`, `lean/warper-update` | Tagged releases are signed by one Developer ID team; they are notarized only when a notary profile is set. The updater checks the installed team's identity before replacing a signed bundle. |
| `app/src/terminal/{event,view,model/block}.rs` | Command completion uses exit status and timestamps without serializing output when restoration is disabled. Ordinary command history and notifications still update. Terminal bootstrap skips its MCP PATH write and repo navigation skips automatic LSP startup. |
| `app/src/{lib.rs,persistence/mod.rs,persistence/sqlite.rs}` | With restore off, skip loading saved windows, panes and blocks; command history and global shortcuts still initialize. |
| `app/src/terminal/{local_tty/terminal_manager.rs,view/use_agent_footer/mod.rs}`, `crates/warp_terminal/src/model/{ansi/mod.rs,grid/grid_handler.rs}` | Coalesce PTY wakeups, skip the disabled agent toolbar's per-output invalidation, start synchronized updates with a smaller buffer, and compact finished grids that fit in flat storage without dropping history. |
| `lean/build.sh` | Cap default build parallelism and lower scheduling priority; `--check` and `--dev` use the same terminal features and separate incremental development artifacts. |
| `crates/warpui/Cargo.toml`, `crates/warpui/build.rs`, `crates/warpui/src/platform/{mac,headless}/delegate.rs`, `app/Cargo.toml` | AVFoundation is linked only with the new `warpui` feature `microphone_access`, which the app's `voice_input` feature (part of upstream's `gui`) enables. Lean does not load the framework at launch; without the feature the microphone permission reads as not determined. |
| `app/src/pane_group/{mod,mod_tests}.rs`, `app/src/terminal/view.rs`, `app/src/terminal/view_tests.rs`, `app/src/terminal/model/{session,terminal_model,terminal_model_tests}.rs`, `app/src/tui_test_support.rs` | Splitting a pane (Cmd+D/Ctrl+Shift+D, the other split bindings and the app menu's split items) whose active session is a warpified SSH session started by an interactive plain `ssh` command in a local session opens a local shell in the directory that `ssh` ran in, runs the same `ssh` command, and once that SSH session bootstraps on the same user and host, runs `cd` to the original pane's remote directory. It is a new connection, so a password or 2FA login prompts again. Splitting with a shell picked from the split menu, `ssh` commands with a remote command or `-T`, SSH-like commands (`gcloud compute ssh`, `mosh`) and SSH sessions started from a remote session split locally as before. Ungated and behavior-neutral: sessions record the command and directory of the block that started them (`SessionInfo::spawning_block`). |
| `crates/warpui_core/src/fonts.rs`, `crates/warpui_core/src/platform/test/` | Ungated: concurrent `Cache::all_system_fonts` callers share one enumeration instead of each loading and registering every family. |
| `crates/watcher/src/lib.rs`, `crates/watcher/src/lib_tests.rs` | Ungated: a `BulkFilesystemWatcher` starts its background thread (and the debouncer thread, which wakes every quarter of the debounce duration) with its first path command instead of at construction, so watchers that never watch anything cost no threads. |
| `crates/warp_logging/src/native.rs` | Ungated: the log file records milliseconds (it recorded whole seconds), so startup can be timed from the log. |
| `app/build.rs` | Ungated: MetalKit is no longer linked. The Dock plug-in follows Cargo's actual output directory and rebuilds when its resources change. |
| `lean/ci/bundle-macos.sh` | Packaging uses the Cow icon instead of the blue OSS icon. macOS desktop notifications show the bundle's `CFBundleIconFile`, not the custom Finder icon that the app-icon setting writes, so the bundle itself must carry it. |
| `app/src/features_lean_tests.rs`, `app/src/lib_tests.rs`, `app/src/settings/{ai,privacy}_tests.rs`, `app/src/uri/uri_tests.rs`, `app/src/settings_view/update_environment_form_tests.rs` | Policy, startup, privacy and hidden network-fetch regression checks. |

`lean/` owns the build, sync and update scripts, the macOS packaging and its checks, the tooling
self-check, the progress log and a verification report. Screenshots are kept privately under
`/tmp/warp-lean-evidence/`; none are committed because the account avatar is identifying.
The release workflow (disabled; releases are built and uploaded from ragmini) builds macOS only.

The runtime allowlist also disables some non-AI, non-Drive release/experiment flags:

- `UseTantivySearch`: no Tantivy-backed search; ordinary terminal history remains available.
- `GlobalSearch`: no cross-file search tab in the tools panel.
- `TabbedEditorView`: no multi-file editor tab UI; the terminal remains available.
- `CodeFindReplace`: no code-editor or network-viewer find bar; terminal find remains available.
- `FileTree`: no experimental file-tree surface; Project Explorer is hidden by the lean widget/getter policy.
- `SelectablePrompt`: the experimental selectable command-prompt path stays off.
- `VideoRecording` / `WindowsVideoRecording`: no built-in video recording.

Structured `OSC 777;notify;warp://cli-agent;<body>` notifications are handled for Claude Code,
Codex, OpenCode and Antigravity (see "Coding agents") and dropped for every other agent; they are
not converted into ordinary desktop notifications. Ordinary OSC 9/777 notifications are retained.

The optional present-mode, flat-storage and reference-fork optimizations are omitted unless
later measurements justify them. No GPU timing or storage/selection behavior changes are made.

## Ungated performance fixes

- Terminal writes skip empty selection resets while still clearing pending AI context;
  alt-screen motion skips duplicate cell reports, and the cell glyph cache uses hashbrown.
- PTY reads wait for the terminal lock when the input buffer is full or drained, instead
  of spinning. Buffered EOF data is parsed before reading stops.
- macOS windows skip drawing after an occlusion notification and request a redraw
  when visible again; new windows default to visible. The host view coalesces pending AppKit
  redraw requests and skips the dispatch while occluded.
- Alt-screen hover reports respect the mouse-reporting setting, SGR mode and shared-session
  reader restrictions, as clicks and drags already do.
- File watchers start their background and debouncer threads with the first watched path, not
  when they are created.
- The log file has millisecond timestamps, and the unused MetalKit framework is no longer linked.
- Concurrent requests for the system font list share one enumeration; startup used to run it
  twice at once (settings import and the Appearance page), loading every family twice.

## Checks

```sh
lean/check-tools.sh
for script in lean/*.sh lean/ci/*.sh lean/warper-update; do bash -n "$script"; done
python3 -m unittest discover -s lean/ci -p '*_tests.py'
```

The self-check requires `rg` and `python3` in addition to Bash, Git and standard Unix tools.
It checks these prerequisites before creating fixtures. A temporary Cargo stub asserts the build
interface; real local Git repositories exercise upstream sync and conflict handling. The Python
tests cover `warper-update` (against shimmed `uname`, `defaults`, `ditto`, `codesign` and
`open`) and the bundle checks. None of this replaces the release build or the real desktop
checks; run results and gaps are in `PROGRESS.md` and `VERIFICATION.md`.

Use Cua Driver for all launch/input/screenshots. For a desktop check, run the packaged app with its
own `HOME` so it does not touch your Warper's settings and data
(`HOME=$tmp/home Warper.app/Contents/MacOS/warp-oss`); CFPreferences ignores `HOME`, so the app's
user defaults (`dev.warp.WarpOss`) are still the real ones.

## Sync with upstream

Start on `main` with a clean worktree:

```sh
lean/sync.sh
```

It fetches `upstream`, refuses a diverged master, fast-forwards master to upstream/master,
enables repository-local Git `rerere`, then rebases main onto master. A conflict stops with
the normal rebase state for manual resolution or abort. It never pushes and never edits remotes. After each sync, remove `.github/dependabot.yml` again and keep vulnerability alerts and automated security fixes disabled through the API; dependencies are updated by hand, not by Dependabot. A master checked out in another
worktree stops at `git switch master`; resolve that worktree ownership before retrying.

`sync.sh` brings in every upstream change, new features included. To take only bug, performance
and security fixes, fast-forward master (`git fetch upstream master:master`), review
`<last reviewed>..master` and `git cherry-pick -x` the fixes that reach a surface Warper keeps.
Since 2026-11-03 lean sits on upstream `831f4fa9f` plus these picks; upstream is reviewed through
`3dca8f995` (the skipped commits are listed in `PROGRESS.md`):

| Upstream | Lean | Fix |
| --- | --- | --- |
| `edf27fd58` (#16622) | `c9a72fe16` | `rustls-webpki` 0.103.16 and WebPKI roots 1.0.10 (CVE-2026-111943); lockfile only. |
| `3c5115418` (#16529) | `6bf18c9ec` | Settings → Features "Tab key behavior" no longer always reads "User defined". |
| `5a55a2aca` (#16661) | `8fd95cb53` | A queued command waits for the final bootstrap precmd, which replaces the active block. |

A later `sync.sh` rebase drops the first two by patch ID. The third was resolved against the
skipped `3cee055a9` (#16544) and conflicts in `app/src/terminal/input_tests.rs`; master then
already contains it, so skip it (`git rebase --skip`).
