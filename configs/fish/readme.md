# Fish configuration

`conf.d` files use numeric prefixes because Fish sources them in lexical order:
Homebrew first, the stable user path next, dynamic toolchains after that, and
aliases/theme last.

`~/.local/bin` is the only repository-owned static PATH entry. Repository
commands, `cargo install` binaries, `go install` binaries, and optional Flutter
entry points are published there. Homebrew, fnm, goup, and rustup keep their
managed runtime paths because they carry package-manager or version-selection
semantics that a flat directory of links cannot replace.

fzf is installed by the `fzf` module through Homebrew. Fish automatically calls
`functions/fish_user_key_bindings.fish`, which sources `fzf --fish` and enables:

- `Ctrl-R`: fuzzy command-history search with classic one-based sequence numbers
- `Ctrl-T`: fuzzy file/directory insertion
- `Alt-C`: fuzzy directory change

The sequence number is only picker metadata; it is removed before the selected
command is inserted into the command line.

`functions/bootmux.fish` shadows the `bootmux` binary, so `which bootmux` does
not explain the behaviour: a bare `bootmux start` (or `stop`) in a directory
with no `.tmuxinator.y[a]ml` is rewritten to the global `default` project, whose
layout derives root and session name from `$PWD`. Any invocation that names a
project is forwarded untouched.

Machine-local setup belongs in `~/.config/fish/local.d/*.fish`, sourced last
so it can override the repository. On macOS and Debian `~/.config/fish` is this
repository (the directory is gitignored); on NixOS it sits outside what Home
Manager manages. Anything that only makes sense on one machine goes there: a
kubeconfig, a company cluster, a line a tool installer (OrbStack, pi's, …)
appended to `config.fish`. `config.fish` itself is compiled into the Home
Manager fish config on NixOS, so a stray line there reaches every machine.

On NixOS, `nixos-update` updates all flake inputs, activates the new generation
temporarily with `nixos-rebuild test`, and runs
`nixos-rebuild switch` only when the test command succeeds. It uses
`/etc/nixos#nixos` by default.
