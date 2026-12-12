# 启动前 agent-update：pi 是 fnm 那份 node 的全局 npm 包，npm 不会替它升级。
function pi --wraps pi
    type -q agent-update; and agent-update pi
    command pi $argv
end
