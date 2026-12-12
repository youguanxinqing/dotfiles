# System/vendor conf.d files run before config.fish. Omarchy's Fish package
# initializes Starship and its own fzf bindings there, so re-apply the
# repository-owned interactive UI last. Calling the binding function here also
# guarantees that Fish autoloads it before checking for user bindings.
if status is-interactive
    source "$__fish_config_dir/functions/fish_prompt.fish"
    source "$__fish_config_dir/functions/fish_right_prompt.fish"
    fish_user_key_bindings
end

# bun
set --export BUN_INSTALL "$HOME/.bun"
set --export PATH $BUN_INSTALL/bin $PATH

# 本机专属配置放 ~/.config/fish/local.d/*.fish，最后加载，能覆盖上面的一切。
# 那个目录被 .gitignore 挡着（macOS / Debian 上 ~/.config/fish 就是本仓库），
# NixOS 上它在 Home Manager 管理的目录之外。指向某台机器才有的文件、公司集群、
# 某个装了才有的软件（OrbStack 之类安装器往这个 config.fish 追加的那一行）都属于
# 这里，而不是本文件：本文件在 NixOS 上会被原样编进 Home Manager 的 fish 配置。
for local_config in $HOME/.config/fish/local.d/*.fish
    test -r "$local_config"; and source "$local_config"
end
set -e local_config
