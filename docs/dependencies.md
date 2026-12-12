# Dependencies and plugin declarations

Read this when adding a tool or plugin, changing a version ref, or investigating
why one machine behaves differently from another.

## NixOS: AI harnesses from llm-agents.nix, everything else stable

The harnesses (amp, agy, claude-code, codex, opencode, pi) come from
`github:numtide/llm-agents.nix`, updated daily; nixos-unstable lags upstream by
days and 26.05 by months. The input deliberately has no `nixpkgs.follows`: it
builds against its own pinned nixpkgs-unstable, so each harness carries a
private closure (verified: claude-code links glibc 2.44 while the stable
system keeps 2.42) and nothing else on the machine leaves 26.05. The cost is a
second nixpkgs evaluation and some duplicated store paths.

Packaging: claude-code, amp, agy, and opencode repackage the vendors' release
binaries (hashes pinned in llm-agents); pi is an npm lockfile build; codex is
compiled from source. All six build without numtide's binary cache (only
`cache.nixos.org`); codex is the slow one. Trusting `cache.numtide.com` would
skip that build but lets that key serve any store path, so it is left to the
machine's `nix.settings`, not this repository.

`nix flake update` does not move a nested input: `/etc/nixos` would keep
`dotfiles/llm-agents` at whatever this repository's `flake.lock` pinned.
`nixos-update` therefore also runs `nix flake update <input>/llm-agents` for
every input that has one.

Home Manager activation links the available `agy`, `amp`, `claude`, `codex`,
`opencode`, and `pi` executables from the user profile or
`/run/current-system/sw` into `~/.local/bin`. These links follow profile upgrades and
preserve existing local files.

Both `home.sessionPath` and `systemd.user.sessionVariables.PATH` include
`~/.local/bin`, so shell and desktop launches can find these entry points.
NixOS-generated systemd units can override the session PATH; a machine's T3
unit must also include `path = [ "%h/.local" ];`. Enable
`environment.localBinInPath = true;` in the machine configuration for NixOS's
login environment. An already running service keeps its original PATH until
it restarts.

## Agent CLI upgrades on launch

Codex checks for a new version on startup by itself. The Fish functions
`claude`, `pi`, and `agy` run `bin/agent-update` first to do the same. Like
Codex, it fetches the latest version in the background and caches it in
`~/.local/state/agent-update/`, so a launch never waits on the network (about
20 ms); when the cache already shows a newer version, it upgrades through
whatever owns that install, then starts the CLI:

| Platform | claude | pi | agy |
|---|---|---|---|
| macOS | Homebrew cask → `brew upgrade --cask`; native installer (`~/.local/bin/claude`) → `claude update` | pi.dev installer → `pi update` | Homebrew cask (agy's own updater is disabled); official installer (`~/.local/bin/agy`) updates itself |
| Debian / other Linux | npm under fnm's node → that npm; native installer → `claude update` | pi.dev installer → `pi update` | official manifest + SHA-512 into `~/.local/bin/agy`; agy updates itself, agent-update stays out |
| NixOS | llm-agents.nix → `nixos-update` | llm-agents.nix → `nixos-update` | llm-agents.nix → `nixos-update` |

A native Claude install is compared against the channel `claude update` follows
(`autoUpdatesChannel` in `~/.claude/settings.json`, `latest` by default).
`DISABLE_AUTOUPDATER` only switches off Claude's own background updater; to freeze a
version, set `AGENT_UPDATE_DISABLE=1` as well.

It upgrades only from a terminal, at most once per refresh, and never touches
`/nix/store`. A launch that finds another launch upgrading waits for it; a lock
whose process is gone is removed. Version strings from the network are accepted
only if they contain version characters.

agy's Linux install skips the official installer's last step, `agy install`,
because it appends PATH to shell profiles and purges aliases there, and on
Debian `~/.config/fish` is this repository. `AGENT_UPDATE_DISABLE=1` turns it off.

## Amp

`modules/amp` runs Amp's official `https://ampcode.com/install.sh` on macOS and
Debian: a native binary (no Node) in `~/.amp/bin/amp`, checked against a sha256
from the same host, linked as `~/.local/bin/amp`. The installer edits the shell
profile (`config.fish`, i.e. this repository) only when `~/.local/bin` is not on
PATH, so it runs with `~/.local/bin` first and fails if `config.fish` changed.
Amp updates itself in the background (`amp.updates.mode`, default `auto`), so it
has no Fish wrapper. NixOS installs llm-agents.nix's `amp`, whose wrapper
disables that updater; it moves with `nixos-update`. Homebrew core's `amp` formula is the
unrelated amp.rs editor.

## Pi: the pi.dev installer, not `npm -g`

`modules/pi/install-cli.sh` runs `https://pi.dev/install.sh` detached from the
terminal so it takes its default action without prompting. The installer pins
transitive dependencies with a lockfile and installs to
`~/.pi/agent/install/releases/<version>`, linked as `~/.local/bin/pi`, so pi no
longer disappears when fnm's default Node changes (an `npm -g` copy lives inside
one Node version). `~/.local/bin` is put first on its PATH so it never offers to
edit a shell profile (which is this repository's `config.fish`). Pi still needs
Node.js 22.19+ on PATH at runtime: it comes from fnm in an interactive shell.

## rexume: Homebrew on macOS, a static build on NixOS

`modules/rexume` installs it with Homebrew and runs `rexume install` from
`post-install.sh`. NixOS gets the Linux static build from `nix/packages.nix`
through Home Manager; after the first switch on a machine, run `rexume install`
there once (it writes the agent hooks and `~/.config/systemd/user/rexume.service`,
which Home Manager does not manage). Either way, Codex runs the new hook only
after `/hooks` trusts `rexume report codex`. rexume records the `rexume` and
`rex` paths it finds on `PATH` without resolving links, so profile paths
(`/opt/homebrew/bin`, `~/.nix-profile/bin`) survive upgrades.

## Pi plugins on NixOS

The Home Manager adapter installs `pi-knowledge` and `pi-open-tui` under
`~/.pi/agent/nix-packages` and links the module's `/clear` extension. Activation
reconciles only these package declarations in Pi's writable settings, preserving
other packages, resource filters, model preferences, and credentials.

`nix/packages.nix` pins the UI extension tarball.
`nix/pi-knowledge/package.json` pins the knowledge extension; its lockfile and
Nix dependency hash make the native SQLite, parser, and CPU ONNX dependencies
reproducible. An npm override selects `better-sqlite3` 13.0.3: the upstream
extension's 12.x dependency can abort under Node 24's cleanup hooks; version 13
uses N-API. Native addons are built or patched for NixOS rather than installed
with npm during activation. Model caches and knowledge databases stay outside
the repository, under Pi's data directory.
The portable module also declares `nowledge-mem-pi` for macOS; it is not
packaged for Nix.

## Refs point at what upstream publishes, not at a commit

Use a tag where one exists, the default branch otherwise. Pinning a commit only
means new machines install progressively staler code, which makes the capability
more likely to break, not less.

Before changing a ref, compare it against `requested_ref` and `resolved_commit`
in `~/.config/herdr/plugins.json`. `herdr.scratch` was installed with no ref, so
it tracks `main`, and `main` is not the same commit as the `v1.0.1` tag —
"tidying" that into a tag swaps in code nobody has run.

## Config that references something external needs an installer in the repo

`configs/herdr/config.toml` binds 7 keys to plugin actions, and the plugin code
is gitignored — 220M does not belong in the repo. For a while nothing declared
which plugins to install, so a new machine finished `install.sh` with every one
of those keys dead.

The fix is `modules/herdr/install.sh`, using the module's `script` dependency
and implementing `check` / `install` / `clean`. Follow that pattern for
anything else where config points outside the repo.

## Herdr attention navigation

`prefix+u` uses `martin-ro/herdr-next-agent`, configured for `blocked` and
`done` only in `configs/herdr/plugins/config/martinro.next-agent/config.toml`.
Version 0.2.0 fixes Herdr 0.9 navigation by focusing the pane and then its tab.
Its manifest omits macOS; the installer adds that platform until upstream does.

The plugin cycles server-reported candidates. Herdr 0.9's client-local Done
state can differ from the API; this is not an exact mirror of sidebar colours.
Empty-queue toasts are suppressed by our `[ui.toast] delivery = "off"` setting.
The sidebar retains native `priority` sorting. If an old Agent Inbox session
still shows `Inbox`, clear its transient override with `agent.view.clear`.

## Our own plugins: dev link on this machine, GitHub everywhere else

`youguanxinqing.herdr-flash` (bound to `prefix+s`) is developed in
`~/Projects/herdr-pluck-flash` and `herdr plugin link`ed from there on this
machine, so `herdr plugin list` shows `[local:...]` instead of a GitHub ref.
`modules/herdr/install.sh` still declares it in `PLUGINS` so a new machine
installs it from GitHub (no tag published yet, so it tracks `main`), and it
treats an enabled `[local:]` line as satisfied so a rerun here never replaces
the dev link with a GitHub install.

`youguanxinqing.herdr-hop` (bound to `prefix+q`) is the same kind of plugin but
runs the other way round: it is installed from GitHub on this machine too, so
every machine runs the published `main`. The source checkout stays in
`~/Projects/herdr-panes` — the directory predates the rename to `herdr-hop` —
but it is no longer linked, so editing it changes nothing until the change is
pushed and the plugin reinstalled. That is the tradeoff for one source of truth;
switch it back to a dev link while iterating on the plugin itself.

The `[local:]` exemption is one-directional: it keeps a rerun from clobbering a
dev link, and therefore will not migrate a dev link back to GitHub either. Do
that by hand with `herdr plugin unlink <id>`, then rerun the module.

## A capability can straddle two repos, and the manifest only covers one

`chmarax.herdr-nvim` is two plugins with one name. The herdr half owns the nvim
sidebar (`prefix+e`) and the file picker (`prefix+o`); it is declared in
`modules/herdr/install.sh` like every other herdr plugin, so a new machine gets
those keys. The nvim half owns annotations — comment a line in the sidebar,
send every comment to an agent with `file:line`, repo and branch attached — and
it lives in `lua/custom/plugins.lua` of a different repo,
`youguanxinqing/nvim`.

That repo is not vendored here — it is a NvChad fork with its own history and
remote, and copying it in would merge two histories. `modules/neovim` clones it
to `~/.config/nvim` instead, through the same `script` dependency pattern the
herdr plugins use. So a new machine does get both halves, but only at one
remove: this repo owns *that the config is present*, and that config owns which
nvim plugins exist. Nothing here can pin the herdr-nvim spec itself.

The consequence to remember is the ordering. A clone is not a loaded plugin:
lazy.nvim bootstraps on the first `nvim` launch, so between `install.sh`
finishing and that first launch the sidebar works and every `<leader>a*` is
dead, silently. `modules/herdr/install.sh` and the `prefix+e` comment in
`configs/herdr/config.toml` both say where the other half is; keep those
pointers accurate if either side moves.

`modules/neovim/install.sh` will not touch an existing `~/.config/nvim` it does
not recognise, and `clean` never deletes it — that directory is a repo that can
hold unpushed commits, so removing it is destruction, not cleanup.

Three things on the nvim side, all found by installing it:

- That config sets `defaults = { lazy = true }`, so upstream's
  `{ "ChmaraX/herdr-nvim", opts = {} }` never loads — no event, no command, no
  keys means lazy.nvim has nothing to trigger on. The spec needs explicit
  `cmd` / `keys`.
- Its default prefix is `<leader>a`, which `folke/sidekick.nvim` already used
  for `<leader>ac` and `<leader>as`. Sidekick moved to `<leader>ak` /
  `<leader>aK`. The two plugins are not redundant: sidekick runs an agent
  inside nvim, herdr-nvim annotates for an agent running in a herdr pane.
- The sent prompt opens with a hardcoded `Code review comments from my editor`
  and `setup()` has no option for it, so the spec wraps `prompt.format` to ask
  for the intent before each send. That wrapper matches the upstream header
  literally: if a later version rewords it, the substitution silently no-ops
  and every send goes out framed as a code review again, with no error. Recheck
  it when bumping the ref.

## A platform can need a native integration, not just a different package

Fish is the example. macOS can use the shared Homebrew adapter, while Linux
needs a module-local script: ordinary distributions install the system Fish
package, but Omarchy installs `omarchy-fish` and keeps Bash as the login shell.
The module detects Omarchy from `/etc/os-release` instead of asking the user to
choose a mode.

`modules/fish/platform.sh` owns that detection and the bounded `~/.bashrc`
handoff. Runtime changes are backed up under
`~/.local/state/dotfiles/backups/`, and the installer method is recorded in
`~/.local/state/dotfiles/fish-installer` so an explicit clean never removes a
Fish installation that this repository did not install.

## Installed ≠ right version ≠ right source

For Homebrew formulae and casks, `cli_is_installed` requires both the declared
package and its command. A same-named command from another package manager no
longer satisfies the declaration. Other installer adapters still rely on a
bare `command -v`, so `CLI check passed` does not universally mean the machine
matches what is declared. Two historical divergences motivated the stricter
Homebrew check:

- **Stale version.** herdr sat at 0.8.0 while the manifest only asked for
  "herdr". Its theme rendering differed from another machine, and the cause took
  a while to find: 0.8.2 changed theme painting (release notes #2792, #2987).
- **Wrong source.** `nvim`, `tmux`, `rg`, `fd`, `fnm`, `overmind`, and `direnv`
  all come from `/opt/nanobrew/prefix/bin`, while their modules declare brew.
  `command -v` finds them, so the brew copies never get installed.

`cli_is_managed` remains the cleanup predicate for Cargo, npm, scripts, and
other adapters. Extending source verification beyond Homebrew would require
installer-specific checks; pinning versions would need a `min_version` key in
dependency sections.

## A cask whose command lives inside the .app cannot be declared as one

Sublime Text's `subl` only exists at
`/Applications/Sublime Text.app/Contents/SharedSupport/bin/subl`. The Homebrew
cask has a `binary` stanza that symlinks it into `$HOMEBREW_PREFIX/bin`, so
`installer = brew-cask` with `command = subl` passes on a machine where brew
installed the app -- and can never pass on one where the app was dragged in from
the website. There, `brew_has cask` is false too, so a rerun tries to install
the cask over the existing app and the module fails before any hook could fix
it.

`modules/sublime-text/install.sh` is a script dependency instead: it installs
the cask only when no app bundle is present, then links
`~/.local/bin/subl` at the bundle's binary and checks that link. The result is
the same on both kinds of machine, and `subl` no longer depends on who
installed Sublime. An unmanaged `~/.local/bin/subl` is reported and left alone,
and `clean` removes only the link -- uninstalling the editor is the human's
call.

## A tool that upgrades itself needs a floor, not an equality

`hclient-cli` ships its own `upgrade`, which replaces the binary with whatever
`latest-version.json` names. Mihomo's exact-version `check` would be wrong here:
the next `install.sh` would read the mismatch as drift, re-download 42M, and put
the machine back on the release the user had just moved off.

`modules/hclient-cli/install.sh` treats `HCLIENT_CLI_VERSION` as a minimum
instead. A new machine still gets the pinned build with its published SHA-256
verified, and an already-upgraded machine is left alone. Raising the floor stays
a deliberate edit rather than something a rerun performs silently.

## One trap when scripting against herdr

Running `herdr plugin list | grep -q` once per plugin under-reports. `grep -q`
exits on first match and closes the pipe, and after a few SIGPIPEs in a row
herdr reports installed plugins as missing. Query once into a variable, then
match against that.

## A GUI app's subprocess does not inherit your shell PATH

Sublime's `Format It` command pipes SQL through `pg_format` (declared as
`installer = brew` in `modules/sublime-text/module.ini`). A Sublime launched
from the Dock or Spotlight inherits launchd's PATH -- roughly `/usr/bin:/bin` --
so `shutil.which("pg_format")` finds nothing there while the same lookup
succeeds in every terminal. The plugin therefore probes
`/opt/homebrew/bin` and `/usr/local/bin` by absolute path first and falls back
to PATH only for the `subl`-launched case. The same applies to any future
editor plugin that shells out.
