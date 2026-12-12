# 启动前 agent-update：Homebrew 的 antigravity-cli 关掉了 agy 自带的更新
# （AGY_CLI_DISABLE_AUTO_UPDATE），改由 brew upgrade --cask 升级。
function agy --wraps agy
    type -q agent-update; and agent-update agy
    command agy $argv
end
