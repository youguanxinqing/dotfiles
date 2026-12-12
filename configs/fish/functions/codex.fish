# dotfiles profile 只装跨机器稳定的偏好；项目信任由 Codex 的本机配置管理。
function codex
    set -l profile_args
    set -l profile_supported true
    set -l command_name
    set -l option_takes_value false

    # 这些管理命令不进入 agent runtime，Codex 会拒绝同时传 --profile。
    # 普通 prompt 与 runtime 子命令不在这里列举，因此新能力默认仍能拿到偏好。
    for arg in $argv
        if test "$option_takes_value" = true
            set option_takes_value false
            continue
        end
        switch $arg
            case --
                break
            case -c --config --remote --remote-auth-token-env -i --image -m --model \
                --local-provider -p --profile -s --sandbox -C --cd --add-dir \
                -a --ask-for-approval
                set option_takes_value true
            case '-c*' '-i*' '-m*' '-p*' '-s*' '-C*' '-a*' '--*=*' '-*'
                continue
            case '*'
                set command_name $arg
                break
        end
    end
    if contains -- $command_name agents login logout plugin app-server \
        remote-control app completion update doctor features apply migrate-rollouts cloud \
        exec-server help
        set profile_supported false
    end

    # 显式 -p/--profile 永远优先。profile 尚未安装或 CODEX_HOME 指向别处时，
    # 保持原生 Codex 行为，避免 Fish 配置反过来成为启动前置条件。
    set -l codex_config_home "$HOME/.codex"
    if set -q CODEX_HOME
        set codex_config_home "$CODEX_HOME"
    end
    if not contains -- -p $argv; and not contains -- --profile $argv
        and not string match -qr '^(-p.+|--profile=)' -- $argv
        and test "$profile_supported" = true
        and test -f "$codex_config_home/dotfiles.config.toml"
        # 默认 Full Access（和 claude 函数默认 --permission-mode auto 同理）：不进沙箱、
        # 不逐条批准。/permissions 选预设会把 approvals_reviewer 写回 profile（选 Full
        # Access 写成 user），sandbox 那一半却不落盘，所以三项都在会话层 -c 钉住；
        # -c 压过 profile，会话内照样能用 /permissions 切换。显式 -s/-a 时让位给用户。
        set profile_args --profile dotfiles -c 'approvals_reviewer="auto_review"'
        if not contains -- -s $argv; and not contains -- --sandbox $argv
            and not string match -qr '^(-s.+|--sandbox=)' -- $argv
            set -a profile_args -c 'sandbox_mode="danger-full-access"'
        end
        if not contains -- -a $argv; and not contains -- --ask-for-approval $argv
            and not string match -qr '^(-a.+|--ask-for-approval=)' -- $argv
            set -a profile_args -c 'approval_policy="never"'
        end
    end

    command codex $profile_args $argv
end
