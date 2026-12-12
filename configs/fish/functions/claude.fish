# 启动前 agent-update：Homebrew 装的 Claude Code 不会自己升级，这里补上 Codex
# 那样的启动检查（后台查版本、下次启动时升级）。
# opus 是别名，跟最新的 Opus 走，不写死 claude-opus-5；
# [1m] 后缀要的是 1M context 那个变体，光写 opus 拿到的是默认 200K。
function claude --wraps claude
    type -q agent-update; and agent-update claude
    command claude --permission-mode auto --model "opus[1m]" --effort medium $argv
end
