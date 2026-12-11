-- pane.zoom toggles: zoom in if not zoomed, restore if zoomed
rex.bind("ctrl+b>z", "pane.zoom")

-- ctrl+b now starts a sequence; press it twice to send one ctrl+b to the terminal
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

-- tmux muscle memory. Bindings match unshifted keys, so % is shift+5 and " is shift+'.
rex.bind("ctrl+b>shift+5", "pane.split.right")
rex.bind("ctrl+b>shift+'", "pane.split.down")
-- herdr's defaults: prefix+v splits side by side, prefix+minus top and bottom.
-- (prefix+h stays focus-left, as in herdr.)
rex.bind("ctrl+b>v", "pane.split.right")
rex.bind("ctrl+b>-", "pane.split.down")
rex.bind("ctrl+b>x", "pane.close")
-- herdr's prefix+N, but asking for the name first: the session picker's
-- "Filter or create..." field creates a session from a name that matches none.
rex.bind("ctrl+b>shift+n", "session.switch")

-- herdr's prefix+T. An unnamed tab shows its focused pane's title; a renamed one
-- keeps its name. Renaming to empty goes back to following the pane.
rex.bind("ctrl+b>shift+t", "client.tab.rename")

-- Move between panes in this tab, vim-style (herdr's prefix+hjkl). Stops at the edge.
rex.bind("ctrl+b>h", "pane.focus.left")
rex.bind("ctrl+b>j", "pane.focus.down")
rex.bind("ctrl+b>k", "pane.focus.up")
rex.bind("ctrl+b>l", "pane.focus.right")

-- ctrl+b f: fuzzy-jump to any tab in any session (herdr's prefix+f). Rex has no
-- tab picker, so fzf runs in a floating pane. Rex 0.1.0 (1696) facts that shape it:
-- * run must return at once. The app holds back every later key until a key's
--   action returns, so waiting for the pick inside run deadlocks the picker.
-- * The app ignores server-side focus (`rex window focus` moves the server's
--   active window, not the view), so the picker must switch through the client
--   action session.select -- from the CLI, which needs Remote Control on.
-- * The tab list is built by the picker, on the pane's own host, with
--   `rex do -e`, run once against that host's server and once per other
--   machine by Tailscale endpoint (`rex -S URL`), all at once, so a slow or
--   offline machine delays only its own rows. In a pane on another host the action itself runs here on the
--   Mac (see remote_image_paste), and each of its calls there is a round trip
--   through the app; listing tabs from here took one per tab, and was slow.
--   The picker reaches the app through app_client.
local terminal = "com.superlogical.terminal"

-- The pane's last reported cwd, from its file:// URL.
local function pwd_of(q)
  local url = (rex.block.call(terminal, "pwd", q) or {}).pwd or ""
  return (url:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- The window the key came from: the one on screen, which the server's
-- active window may not be.
local function window_of(ctx)
  return assert(rex.session.describe_block{ block_id = ctx.block_id }).block.window_id
end

-- Every floating pane's script starts with this. The pane runs on the key's
-- pane's host, so PATH has to find rex, fzf and bash on the Mac and on NixOS
-- (which has no /bin/bash; tools live in per-user profiles).
local SH_PATH = [[
export PATH="$REX_BIN_DIR:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:$PATH"
]]

-- Prefix for a rex.exec script that runs the Mac's own rex as "$bin/rex".
local MAC_REX = [[
export HOME=${HOME:-$MAC_HOME}
bin=${REX_BIN_DIR:-"$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"}
]]

-- The app, for `rex -C` in a floating pane on the pane's host. ctx.client_id
-- is the Mac server's ID, which other machines don't know, so the app's label
-- stands in -- for a local pane too, since the tab picker selects through
-- other machines' servers. rex.exec runs here on the Mac, so its rex talks to
-- the Mac's server; a key's action gets neither REX_BIN_DIR nor HOME (only
-- `rex do` passes them), so fall back to where the app installs the server.
local app_labels = {}
local function app_client(ctx)
  local id = ctx.client_id or ""
  if app_labels[id] then return app_labels[id] end
  local r = rex.exec{ "/usr/bin/env", "MAC_HOME=" .. (os.getenv("HOME") or ""), "/bin/sh", "-c", MAC_REX .. [[
    "$bin/rex" client inspect "$1" | sed -n 's/^label: *//p']], "sh", ctx.client_id or "" }
  local label = r.ok and r.stdout:gsub("%s+$", "") or ""
  assert(label ~= "", "no label for app client " .. tostring(ctx.client_id) .. ": " .. r.stderr)
  app_labels[id] = label
  return label
end

-- Whether a tab was given a name, rather than keeping the default label made
-- from its ID ("Window 8762a745").
local function is_named(w)
  return w.label ~= "Window " .. w.window_id:sub(-8)
end

-- A renamed tab shows its name. An unnamed one keeps the default label made from
-- its ID ("Window 8762a745") and shows its focused pane's title instead.
-- Prints one row per tab; CURRENT is replaced by the window the key came from,
-- and HOST is a placeholder the picker fills with the machine's name.
local TAB_ROWS = [==[
local terminal, current, home = "com.superlogical.terminal", "CURRENT", os.getenv("HOME")
-- A session's windows are readable only on a stream attached to it.
for _, s in ipairs(assert(rex.call("session.attach_all", { event_scope = "session" })).sessions) do
  -- A session with no windows comes back without a windows field at all.
  local view = rex.session.view{ session_id = s.session_id } or {}
  for i, w in ipairs(view.windows or {}) do
    local q = { session_id = s.session_id, block_id = w.focused_block_id }
    local title = w.label ~= "Window " .. w.window_id:sub(-8) and w.label
      or (rex.block.call(terminal, "title", q) or {}).title or ""
    local url = (rex.block.call(terminal, "pwd", q) or {}).pwd or ""
    local pwd = url:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    if pwd:sub(1, #home) == home then pwd = "~" .. pwd:sub(#home + 1) end
    print(table.concat({
      s.session_id, w.window_id, "HOST", (w.window_id == current and "*" or " ") .. i, s.label or "", title, pwd,
    }, "\t"))
  end
end
]==]

-- When a focused pane closes or is detached, Rex focuses some other block in its
-- window -- the newest, not the one focused before. So each floating prompt
-- below hands focus back to the pane it came from ($3) before it exits.
--
-- One rex per machine stays connected while fzf runs: it prints that
-- machine's tabs, then waits on its FIFO for the pick and selects over the
-- same connection. A fresh `rex -S` to select would cost another TLS
-- handshake, about 150 ms over Tailscale. Closing a FIFO without a pick lets
-- its rex exit. Field 1 is the machine's number (its FIFO is fd 3 + number),
-- fields 2-3 the IDs: hidden from fzf, then cut back out of its pick. awk
-- flushes each row so rows from different machines never interleave mid-line.
-- A failed select (Remote Control off) keeps its error on screen until Enter.
-- $1: rows script, $2: client, $3: pane, $4: this host's name, $5: other
-- machines, one "name endpoint" per line.
local picker = SH_PATH .. [=[
d=$(mktemp -d) || exit 1
trap 'rm -rf "$d"' EXIT
mkfifo "$d/rows" || exit 1
script="$1
local s, w = (io.read() or ''):match('^(%S+) (%S+)$')
if s then rex.client.queue('session.select', { session_id = s, window_id = w }) end"
client=$2
n=0
# A helper must not inherit any FIFO's write end, its own included, or no rex
# ever reads end of input; $closes drops them all.
closes=
start() { # $1: endpoint (empty for this host), $2: name
  mkfifo "$d/$n" && eval "exec $((n + 3))<>\"\$d/$n\""
  closes="$closes $((n + 3))>&-"
  eval "{
    rex \${1:+-S \"\$1\"} --timeout 3s -C \"\$client\" do -e \"\$script\" <\"\$d/$n\" 2>\"\$d/err$n\" |
      awk -F'\t' -v OFS='\t' -v n=$n -v h=\"\$2\" '{ \$3 = h; print n, \$0; fflush() }' >\"\$d/rows\"
  } $closes &"
  n=$((n + 1))
}
start "" "$4"
eval "$(printf '%s\n' "$5" | while read -r name ep; do
  [ -n "$ep" ] && printf 'start %s %s\n' "$ep" "$name"
done)"
pick=$(fzf --delimiter='\t' --with-nth=4.. --layout=reverse --prompt='tab> ' <"$d/rows")
rex focus "$3" 2>/dev/null &
if [ -n "$pick" ]; then
  m=$(printf '%s\n' "$pick" | cut -f1)
  printf '%s %s\n' "$(printf '%s\n' "$pick" | cut -f2)" "$(printf '%s\n' "$pick" | cut -f3)" >"$d/pick"
  eval "cat \"\$d/pick\" >&$((m + 3))"
fi
i=0
while [ $i -lt $n ]; do eval "exec $((i + 3))>&-"; i=$((i + 1)); done
wait
[ -n "$pick" ] && [ -s "$d/err$m" ] && { cat "$d/err$m"; read -r _; }
exit 0
]=]

-- "name endpoint" lines for every machine, this Mac ("mac") included, read
-- once per config load from the Mac's rex. Tailscale endpoints, because a
-- remote host's rex has no host list of its own.
local machines
local function machine_list()
  if machines then return machines end
  local r = rex.exec{ "/usr/bin/env", "MAC_HOME=" .. (os.getenv("HOME") or ""), "/bin/sh", "-c", MAC_REX .. [[
    printf 'mac %s\n' "$("$bin/rex" server status | sed -n 's/^  https: *//p')"
    "$bin/rex" hosts | awk 'NR > 1 { sub(/,.*/, "", $2); print $1, $2 }']] }
  assert(r.ok, "machine_list: " .. r.stderr)
  machines = r.stdout
  return machines
end

rex.action{
  name  = "tab_jump",
  title = "Jump to Tab…",
  run   = function(ctx)
    local here, client = window_of(ctx), app_client(ctx)
    local this = ctx.server or "mac"
    local others = {}
    for line in machine_list():gmatch("[^\n]+") do
      if line:match("^%S+") ~= this then others[#others + 1] = line end
    end
    assert(rex.session.new_layer{
      window_id = here,
      bounds    = { 0.2, 0.15, 0.6, 0.5 },
      focus     = true,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { shell = "none", command = {
          "/bin/sh", "-c", picker, "sh", (TAB_ROWS:gsub("CURRENT", here)), client, ctx.block_id,
          this, table.concat(others, "\n"),
        } },
      },
    })
  end,
}
rex.bind("ctrl+b>f", "tab_jump")

-- ctrl+b u: go to a pane that needs you (herdr's prefix+u, next-agent), on any
-- machine. ctrl+b t: back to the pane the last u or t left, like `cd -`.
--
-- "Needs you" is what the app's sidebar dot shows: a program status (OSC 7501)
-- of blocked, error or done that the app hasn't marked seen. The app keeps its
-- read receipts only in its own defaults (Workspace.programActivitySeen), one
-- per block and record, stamped with the updated_at of the record it saw; no
-- API reads them. rex.exec runs on the app's own machine, so `defaults` reads
-- the receipts of the app the key came from. A blocked pane counts even when
-- seen: it is still waiting for an answer. Order: blocked, error, done, each
-- oldest first.
--
-- Reading statuses when the key is pressed took 0.4 s: a TLS handshake per
-- machine, then one round trip per pane. So a watcher per machine (WATCH)
-- keeps them in a file under CACHE_DIR, updated from status events, and the key
-- only reads files. The pane is then shown through the connection the app
-- already has to its host (rex.server), or a fresh `rex -S` when that fails.
--
-- Rex has no focus events and its own Navigate Back says nothing when the pane
-- is gone, so t remembers only what u and t left, per app, until a config
-- reload. A pane left by a click or ctrl+b f is not remembered.
local NEEDS_YOU = { blocked = 1, error = 2, done = 3 }

-- Reads "session block" and shows that pane, or prints GONE.
local GOTO_PANE = [==[
local s, b = (io.read() or ""):match("^(%S+) (%S+)$")
if not s then return end
-- Attaching returns the session's view, which says whether the block is still
-- on screen and in which window, without another round trip. A closed session
-- fails to attach; a hidden (detached) block is in no window. Both are gone.
local a = rex.call("session.attach", { session_id = s })
local w
for _, win in ipairs(a and a.view and a.view.windows or {}) do
  for _, l in ipairs(win.layers or {}) do
    for _, blk in ipairs(l.blocks or {}) do
      if blk.block_id == b then w = win.window_id end
    end
  end
end
if not w then print("GONE") return end
assert(rex.session.focus_block{ session_id = s, block_id = b })
rex.client.queue("session.select", { session_id = s, window_id = w })
print("OK")
]==]

-- Run by `rex [-S host] do --all` as a long-lived process here on the Mac,
-- with CACHE and VERSION set in front. Keeps every status that may need the
-- user on one machine in CACHE, one "session block state record updated_at"
-- row each, under a "# <time> <version>" line. The time is rewritten every
-- 5 s, so a stale one means the watcher died or hung.
local WATCH = [==[
local t = "com.superlogical.terminal"
local NEED = { blocked = true, error = true, done = true }
local panes = {}

local function refresh(s, b)
  local st = rex.block.call(t, "program_status", { session_id = s, block_id = b })
  local rows = {}
  for _, r in ipairs(st and st.records or {}) do
    if NEED[r.state] then
      rows[#rows + 1] = table.concat({ s, b, r.state, r.id or "", r.updated_at or "" }, "\t")
    end
  end
  panes[b] = rows[1] and rows or nil
end

local function save()
  local f = assert(io.open(CACHE .. ".tmp", "w"))
  f:write("# ", os.time(), " ", VERSION, "\n")
  for _, rows in pairs(panes) do
    for _, row in ipairs(rows) do f:write(row, "\n") end
  end
  f:close()
  assert(os.rename(CACHE .. ".tmp", CACHE))
end

for _, s in ipairs(assert(rex.call("session.attach_all", { event_scope = "session" })).sessions or {}) do
  for _, b in ipairs((rex.session.list_blocks{ session_id = s.session_id } or {}).blocks or {}) do
    if b.creator_name == t then refresh(s.session_id, b.block_id) end
  end
end
save()

local function changed(ctx) refresh(ctx.session_id, ctx.block_id) save() end
rex.on("terminal.program_status_changed", changed)
rex.on("terminal.program_status_removed", changed)
rex.on("block_closed", function(_, ev) panes[ev.block_id] = nil save() end)
rex.on("session_destroyed", function(_, ev)
  for b, rows in pairs(panes) do
    if rows[1]:sub(1, #ev.session_id + 1) == ev.session_id .. "\t" then panes[b] = nil end
  end
  save()
end)
-- A dropped connection may not end the script; a failed call does.
rex.every(5, function()
  if not rex.call("server.version") then rex.stop(1) end
  save()
end)
]==]

local function checksum(text)
  local h = 0
  for i = 1, #text do h = (h * 31 + text:byte(i)) % 2147483647 end
  return tostring(h)
end
local WATCH_VERSION = checksum(WATCH)
local CACHE_DIR = (os.getenv("HOME") or "") .. "/Library/Caches/rex-attention"

-- `defaults read` prints dates in UTC; one "block record date" line per receipt.
local READ_RECEIPTS = [[
defaults read com.superlogical.rex Workspace.programActivitySeen 2>/dev/null | awk '
  /^    [a-z]+ = *\(/ { section = $1; next }
  section != "receipts" { next }
  $1 == "block" { b = $3; gsub(/[";]/, "", b) }
  $1 == "date" { d = $3 " " $4; gsub(/"/, "", d) }
  $1 == "record" { r = $3; gsub(/[";]/, "", r); print b "\t" r "\t" d }']]

-- Seconds since the epoch for "2026-12-11T15:08:23.62+08:00" (a server's
-- updated_at) or "2026-12-11 07:08:23" (UTC). Whole seconds: receipts have no
-- fractions. Days from the civil date as in Howard Hinnant's days_from_civil.
local function utc_seconds(s)
  local y, mo, d, h, mi, se, zone = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)[%.%d]*%s*(.*)$")
  if not y then return nil end
  y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
  if mo <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
  local days = era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
  local secs = days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
  local sign, zh, zm = zone:match("^([+-])(%d%d):?(%d%d)$")
  if sign then secs = secs - (sign == "+" and 1 or -1) * (tonumber(zh) * 3600 + tonumber(zm) * 60) end
  return secs
end

-- A rex command run here on the Mac against one machine ("" for this one):
-- $1 endpoint, $2 client, $3 script.
local function rex_do_argv(endpoint, client, script)
  return { "/usr/bin/env", "MAC_HOME=" .. (os.getenv("HOME") or ""), "/bin/sh", "-c", MAC_REX .. [[
    exec "$bin/rex" ${1:+-S "$1"} --timeout 3s -C "$2" do -e "$3"]], "sh", endpoint, client, script }
end

-- name -> endpoint, with "" for this machine, whose rex talks over its socket.
local function endpoints()
  local eps = {}
  for name, ep in machine_list():gmatch("(%S+) (%S*)\n") do eps[name] = name == "mac" and "" or ep end
  return eps
end

-- A machine's cached rows, or nil when there is no current cache.
local function read_cache(name)
  local f = io.open(CACHE_DIR .. "/" .. name .. ".tsv")
  if not f then return nil end
  local stamp, version = (f:read("*l") or ""):match("^# (%d+) (%S+)$")
  local body = f:read("*a")
  f:close()
  if version ~= WATCH_VERSION or os.time() - tonumber(stamp) > 15 then return nil end
  return body
end

-- $1 endpoint, $2 script, $3 pid file. The old watcher, if any, is stopped
-- only when its pid is still a watcher: pids get reused.
local START_WATCHER = MAC_REX .. [[
mkdir -p "${3%/*}"
old=$(cat "$3" 2>/dev/null)
[ -n "$old" ] && ps -p "$old" -o command= 2>/dev/null | grep -q -- 'do --all' && kill "$old"
echo $$ >"$3"
exec "$bin/rex" ${1:+-S "$1"} --timeout 5s do --all -e "$2"
]]

-- machine -> os.time() of its last start. A machine whose watcher started
-- within a minute and still has no cache is offline or starting: not waited on.
local watcher_started = {}

-- name -> cached rows for every machine with a current cache. A machine
-- without one gets a new watcher; with wait, the key gives it up to 1.5 s to
-- write its first cache (0.2-0.6 s), so the first press after a restart works.
local function current_caches(wait)
  local caches, starting = {}, {}
  for name, ep in pairs(endpoints()) do
    caches[name] = read_cache(name)
    if not caches[name] and os.time() - (watcher_started[name] or 0) > 60 then
      watcher_started[name] = os.time()
      local script = ("local CACHE, VERSION = %q, %q\n"):format(CACHE_DIR .. "/" .. name .. ".tsv", WATCH_VERSION) .. WATCH
      starting[name] = assert(rex.exec.start({ "/usr/bin/env", "MAC_HOME=" .. (os.getenv("HOME") or ""),
        "/bin/sh", "-c", START_WATCHER, "sh", ep, script, CACHE_DIR .. "/" .. name .. ".pid" },
        { detach = true, stdout = false, stderr = false }))
    end
  end
  if not wait then return caches end
  for name, h in pairs(starting) do
    for _ = 1, 30 do
      caches[name] = read_cache(name)
      if caches[name] or not h:running() then break end
      h:wait(0.05)
    end
  end
  return caches
end

-- Start the watchers with the config, so the first press finds them ready.
pcall(current_caches, false)

-- host .. app label -> the app's client ID on that host.
local app_ids = {}

-- Shows a pane: "OK", "GONE" (closed, or hidden), or nil when its host can't
-- be reached. A remote pane goes through the connection the app already has
-- (no handshake, ~3 round trips); if that is refused, through a fresh rex -S.
local function goto_pane(client, host, session, block)
  if host ~= "mac" then
    local ok, res = pcall(function()
      local srv = rex.server(host)
      local key = host .. "\0" .. client
      if not app_ids[key] then
        local r = assert(srv.call("target.resolve", { kinds = { "client" }, queries = { client } }))
        app_ids[key] = assert(r.results[1].target).client_id
      end
      local a = assert(srv.call("session.attach", { session_id = session }))
      local w
      for _, win in ipairs(a.view and a.view.windows or {}) do
        for _, l in ipairs(win.layers or {}) do
          for _, b in ipairs(l.blocks or {}) do
            if b.block_id == block then w = win.window_id end
          end
        end
      end
      if not w then return "GONE" end
      assert(srv.call("session.focus_block", { session_id = session, block_id = block }))
      assert(srv.call("client.perform", { client_id = app_ids[key], action = "session.select",
        args = { session_id = session, window_id = w } }))
      return "OK"
    end)
    if ok then return res end
  end
  local ep = endpoints()[host]
  if not ep then return nil end
  local r = rex.exec(rex_do_argv(ep, client, GOTO_PANE), { stdin = session .. " " .. block .. "\n" })
  return r.stdout:match("GONE") or r.stdout:match("OK")
end

-- A one-line note over the pane for 1.5 s, red and centred. It doesn't take
-- focus, so typing goes on in the pane. The float runs on the pane's host;
-- NixOS has /bin/sh. The app resizes a float after it starts, so the note is
-- redrawn on WINCH; sh runs the trap between the short sleeps.
local HINT = SH_PATH .. [[
msg=$1
draw() {
  set -- $(stty size 2>/dev/null)
  row=$(((${1:-1} + 1) / 2)) col=$(((${2:-0} - ${#msg}) / 2 + 1))
  [ "$col" -ge 1 ] || col=1
  printf '\033[?25l\033[2J\033[%d;%dH\033[31m%s' "$row" "$col" "$msg"
}
trap draw WINCH
draw
i=0
while [ $i -lt 15 ]; do sleep 0.1; i=$((i + 1)); done
]]

local function hint(ctx, msg)
  assert(rex.session.new_layer{
    window_id = window_of(ctx),
    bounds    = { 0.3, 0.02, 0.4, 0.06 },
    focus     = false,
    layout    = rex.layout.block{
      flavor  = "com.superlogical.terminal.shell",
      options = { shell = "none", size = { columns = #msg + 2, rows = 1 }, command = {
        "/bin/sh", "-c", HINT, "sh", msg,
      } },
    },
  })
end

-- app label -> { host, session, block }: where t goes back to. Keyed by
-- label, which every server knows the app by, unlike ctx.client_id.
local back = {}

local function here(ctx)
  return { host = ctx.server or "mac", session = ctx.session_id, block = ctx.block_id }
end

rex.action{
  name  = "attention_jump",
  title = "Go to Pane That Needs You",
  run   = function(ctx)
    local client = app_client(ctx)
    local receipts = assert(rex.exec.start({ "/bin/sh", "-c", READ_RECEIPTS }))
    local caches = current_caches(true)

    local seen, oldest = {}, nil
    for b, r, d in (assert(receipts:wait(3)).stdout):gmatch("([^\t\n]+)\t([^\t\n]*)\t([^\t\n]+)\n") do
      local t = utc_seconds(d)
      local key = b .. "|" .. r
      if t and (not seen[key] or t > seen[key]) then seen[key] = t end
      if t and (not oldest or t < oldest) then oldest = t end
    end

    -- The app keeps its newest 1000 receipts; a record older than all of them
    -- was seen and then forgotten, not never seen.
    local best = {}
    for host, rows in pairs(caches) do
      for s, b, state, r, at in rows:gmatch("([^\t\n]+)\t([^\t\n]+)\t([^\t\n]+)\t([^\t\n]*)\t([^\t\n]+)\n") do
        local t = utc_seconds(at) or 0
        local unseen = t > (seen[b .. "|" .. r] or -1) and (not oldest or t >= oldest)
        local rank = NEEDS_YOU[state]
        if rank and b ~= ctx.block_id and (state == "blocked" or unseen) then
          local c = best[b]
          if not c or rank < c.rank or (rank == c.rank and t < c.t) then
            best[b] = { host = host, session = s, block = b, rank = rank, t = t }
          end
        end
      end
    end
    local order = {}
    for _, c in pairs(best) do order[#order + 1] = c end
    table.sort(order, function(x, y) return x.rank < y.rank or (x.rank == y.rank and x.t < y.t) end)

    -- A cached pane may have been hidden or moved since; try the next one.
    for i = 1, math.min(#order, 3) do
      local c = order[i]
      local res = goto_pane(client, c.host, c.session, c.block)
      if res == "OK" then back[client] = here(ctx) return end
      if res ~= "GONE" then return hint(ctx, "Can't reach " .. c.host) end
    end
    hint(ctx, "No pane needs you")
  end,
}
rex.bind("ctrl+b>u", "attention_jump")

rex.action{
  name  = "pane_back",
  title = "Back to Previous Pane",
  run   = function(ctx)
    local key = app_client(ctx)
    local to = back[key]
    if not to then return hint(ctx, "No previous pane yet") end
    if to.block == ctx.block_id then return hint(ctx, "Already in the previous pane") end
    local res = goto_pane(key, to.host, to.session, to.block)
    if res == "GONE" then
      back[key] = nil
      return hint(ctx, "Previous pane was closed")
    end
    if res ~= "OK" then return hint(ctx, "Can't reach " .. to.host) end
    back[key] = here(ctx)
  end,
}
rex.bind("ctrl+b>t", "pane_back")

-- ctrl+b p / ctrl+b q: a scratch shell per session (herdr's prefix+p / prefix+q).
-- p floats it over this tab, starting it in the current pane's directory the
-- first time; q inside it hides it. Hiding detaches the block, so the shell and its
-- scrollback keep running outside every window until p brings them back. It
-- belongs to the session: another session gets its own, and closing the session
-- closes it. exit or ctrl+b x ends it for good.
local SCRATCH = "scratch" -- block label: how a session finds its scratch again
local SCRATCH_BOUNDS = { 0.15, 0.1, 0.7, 0.7 }

local function scratch_of(session_id)
  for _, b in ipairs(assert(rex.session.list_blocks{ session_id = session_id }).blocks) do
    if b.label == SCRATCH then return b end
  end
end

-- session -> the pane focused when p brought the scratch up, for q to hand
-- focus back to. Lost on config reload; q then leaves focus where Rex puts it.
local scratch_return = {}

local function hide_scratch(ctx)
  local b = scratch_of(ctx.session_id)
  if b and b.placement == "placed" then
    assert(rex.session.detach_block{ block_id = b.block_id })
    local back = scratch_return[ctx.session_id]
    local d = back and rex.session.describe_block{ block_id = back }
    if d and d.block.window_id == b.window_id then
      assert(rex.session.focus_block{ block_id = back })
    end
  end
end

local function show_scratch(ctx)
  scratch_return[ctx.session_id] = ctx.block_id
  local b = scratch_of(ctx.session_id)
  if not b then
    local pwd = pwd_of({ block_id = ctx.block_id })
    local made = assert(rex.session.new_layer{
      window_id = window_of(ctx),
      bounds    = SCRATCH_BOUNDS,
      focus     = true,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { cwd = pwd ~= "" and pwd or nil },
      },
    })
    assert(rex.session.set_block_label{ block_id = made.block_ids[1], label = SCRATCH })
    return
  end
  -- A layout only ever starts new blocks, so an existing one comes back in two
  -- steps: move_block places it (detached or in another tab) as a split here,
  -- then float_block lifts it into a floating layer.
  assert(rex.session.move_block{ block_id = b.block_id, anchor_block_id = ctx.block_id })
  assert(rex.session.float_block{ block_id = b.block_id, bounds = SCRATCH_BOUNDS })
  assert(rex.session.focus_block{ block_id = b.block_id })
end

rex.action{
  name  = "scratch_toggle",
  title = "Toggle Scratch Shell",
  run   = function(ctx)
    local b = scratch_of(ctx.session_id)
    if b and b.placement == "placed" and b.window_id == window_of(ctx) then
      hide_scratch(ctx)
    else
      show_scratch(ctx)
    end
  end,
}
rex.bind("ctrl+b>p", "scratch_toggle")

-- ctrl+b q outside the scratch: tmux's display-panes (herdr-hop in herdr). Each
-- pane in this tab gets a big number; pressing it focuses that pane, any other
-- key or 20 s (display-panes-time in tmux.conf) stays put. The numbers are
-- small floating terminals: Rex draws nothing over a pane itself. The one over
-- the current pane is red, like tmux, and is the one that reads the key.
local DIGITS = {
  { " # ", "## ", " # ", " # ", "###" }, { "###", "  #", "###", "#  ", "###" },
  { "###", "  #", "###", "  #", "###" }, { "# #", "# #", "###", "  #", "  #" },
  { "###", "#  ", "###", "  #", "###" }, { "###", "#  ", "###", "# #", "###" },
  { "###", "  #", "  #", "  #", "  #" }, { "###", "# #", "###", "# #", "###" },
  { "###", "# #", "###", "  #", "###" },
}

local function big(n)
  local rows = {}
  for i, row in ipairs(DIGITS[n]) do rows[i] = (row:gsub(" ", "  "):gsub("#", "██")) end
  return table.concat(rows, "\n")
end

-- Tiled panes in layout order: left to right, top to bottom.
local function tiled(node, out)
  if node.block_id then
    out[#out + 1] = node
  else
    tiled(node.split.before, out)
    tiled(node.split.after, out)
  end
  return out
end

-- $1 digit art, $2 its SGR colour. The reader also gets $3 the pane to fall
-- back to, $4 the panes in number order, $5 the other number floats to close.
-- A new float starts at 80x24 and the app shrinks it to its bounds a moment
-- later; art centred for 80x24 lands off screen until redrawn. So the first
-- frame assumes the 9x14 the bounds aim at, and WINCH redraws for the real
-- size. bash runs the trap while read waits (zsh does not), so even floats that
-- never get a key wait in read -- with the default IFS, which the trap's word
-- splitting runs under.
local hop = [[
art=$1 sgr=$2 orig=$3 panes=$4 others=$5
draw() {
  printf '\033[?25l\033[2J\033[%d;1H\033[%sm' $((($1 - 5) / 2 + 1)) "$sgr"
  printf '%s\n' "$art" | while IFS= read -r l; do printf '%*s%s\n' $((($2 - 6) / 2)) '' "$l"; done
}
trap 'draw $(stty size)' WINCH
size=$(stty size)
if [ "$size" = "24 80" ]; then draw 9 14; else draw $size; fi
read -rsn1 -t 20 k
[ -n "$orig" ] || exit 0
set -- $panes
target=$orig
case $k in [1-9]) [ "$k" -le $# ] && eval "target=\${$k}" ;; esac
rex focus "$target" 2>/dev/null
rex block close $others 2>/dev/null
]]

local function pane_hop(ctx)
  local here, win = window_of(ctx), nil
  for _, w in ipairs(assert(rex.session.view{}).windows) do
    if w.window_id == here then win = w end
  end
  if win.zoomed_block_id then return end -- one pane on screen, nowhere to hop
  local panes = {}
  for _, l in ipairs(win.layers) do
    if l.kind == "tiled" then panes = tiled(l.layout, {}) end
  end
  -- ponytail: one keypress picks, so 9 at most, as in tmux; a 10th pane gets no number.
  while #panes > 9 do table.remove(panes) end

  -- Float size in window fractions, for about 14x9 cells.
  local first = panes[1]
  local size = rex.block.call(terminal, "size", { block_id = first.block_id }) or {}
  local w = math.min(14 * first.rect[3] / (size.columns or 80), 1)
  local h = math.min(9 * first.rect[4] / (size.rows or 24), 1)
  local function float(p, n, focus, extra)
    local r = p.rect
    local cmd = { "/bin/sh", "-c", SH_PATH .. 'exec bash -c "$@"', "sh", hop, "hop", big(n), focus and "1;31" or "1;34" }
    for _, a in ipairs(extra or {}) do cmd[#cmd + 1] = a end
    return assert(rex.session.new_layer{
      window_id = here,
      bounds    = { r[1] + (r[3] - w) / 2, r[2] + (r[4] - h) / 2, w, h },
      focus     = focus,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { shell = "none", command = cmd },
      },
    }).block_ids[1]
  end

  local reader, ids, others = #panes, {}, {}
  for i, p in ipairs(panes) do
    ids[i] = p.block_id
    if p.block_id == ctx.block_id then reader = i end
  end
  for i, p in ipairs(panes) do
    if i ~= reader then others[#others + 1] = float(p, i, false) end
  end
  float(panes[reader], reader, true, { ctx.block_id, table.concat(ids, " "), table.concat(others, " ") })
end

-- herdr splits prefix+q the same way: inside the scratch it hides it.
rex.action{
  name  = "scratch_hide_or_hop",
  title = "Hide Scratch / Number Panes",
  run   = function(ctx)
    local b = scratch_of(ctx.session_id)
    if b and b.block_id == ctx.block_id then return hide_scratch(ctx) end
    pane_hop(ctx)
  end,
}
rex.bind("ctrl+b>q", "scratch_hide_or_hop")

-- ctrl+b s: flash over the pane's visible text (herdr's prefix+s): type to
-- narrow, a label lands the cursor, v/hjkl/wbe/t/f select, y copies over OSC 52,
-- which Rex hands to the Mac's clipboard. rex-flash (github.com/youguanxinqing/
-- rex-flash, installed by modules/rex/install.sh) is herdr-flash's picker run in a float laid exactly over the pane, at its size in
-- cells, so its frame lines up with the text it captured. The float runs on the
-- pane's host, so rex-flash must be installed there too (~/.local/bin). The
-- capture happens there too: the block's format method returns the whole
-- scrollback, which is megabytes over Tailscale for a long-running shell.
local flash = SH_PATH .. [[
if command -v rex-flash >/dev/null; then
  rex-flash --block "$1" --cols "$2" --rows "$3" ${4:+--screen "$4"} || read -r _
else
  echo "rex-flash is not installed on this host"; read -r _
fi
rex focus "$1" 2>/dev/null
]]

-- The last n rows of a vt capture: the screen, without the scrollback before
-- it. vt separates rows with \r\n and doesn't end the last one; unlike text, it
-- keeps the blank rows at the bottom of the screen.
local function last_rows(text, n)
  local nl = {}
  for i in text:gmatch("()\n") do nl[#nl + 1] = i end
  local cut = nl[#nl - n + 1]
  return cut and text:sub(cut + 1) or text
end

-- Where a block sits in its window, in window fractions. A zoomed block fills
-- the window; a floating layer's layout is relative to the layer's bounds.
local function block_bounds(win, block_id)
  if win.zoomed_block_id == block_id then return { 0, 0, 1, 1 } end
  for _, l in ipairs(win.layers) do
    for _, p in ipairs(tiled(l.layout, {})) do
      if p.block_id == block_id then
        local b, r = l.bounds, p.rect
        return { b[1] + r[1] * b[3], b[2] + r[2] * b[4], r[3] * b[3], r[4] * b[4] }
      end
    end
  end
end

rex.action{
  name  = "flash",
  title = "Flash: Search Visible Text…",
  run   = function(ctx)
    local here, win = window_of(ctx), nil
    for _, w in ipairs(assert(rex.session.view{}).windows) do
      if w.window_id == here then win = w end
    end
    local bounds = assert(win and block_bounds(win, ctx.block_id), "flash: pane not on screen")
    local size = assert(rex.block.call(terminal, "size", { block_id = ctx.block_id }))
    -- A local block's text is an in-process call away, so the picker can paint
    -- the moment its float starts instead of after a 20-40 ms rex capture. A
    -- remote one would send its whole scrollback over Tailscale, so the float
    -- captures it there. Past ~960 KiB format fails, and the float captures too.
    local screen = ""
    if not ctx.server then
      local f = rex.block.call(terminal, "format", { block_id = ctx.block_id, format = "vt" })
      if f and f.content and not f.id then screen = last_rows(f.content, size.rows) end
    end
    assert(rex.session.new_layer{
      window_id = here,
      bounds    = bounds,
      focus     = true,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        -- Started at the pane's size: a float otherwise starts at 80x24, shows
        -- blank, and waits for the app to resize it before the picker can paint.
        options = { shell = "none", size = { columns = size.columns, rows = size.rows }, command = {
          "/bin/sh", "-c", flash, "sh", ctx.block_id, tostring(size.columns), tostring(size.rows), screen,
        } },
      },
    })
  end,
}
rex.bind("ctrl+b>s", "flash")

-- New tabs, after herdr-smart-tab. Each opens in the current pane's directory
-- and is shown once it is in place.
--   ctrl+b a  right after this tab, in its group (tmux a). Tabs sharing a base
--             name are numbered in tab order: zsh, zshⅱ, zshⅲ. An unnamed tab
--             has no group, so the new one stays unnamed too.
--   ctrl+b c / cmd+t  at the end, named first in a floating prompt. Esc cancels; an
--             empty name makes an unnamed tab.
local SUFFIX = { "", "ⅱ", "ⅲ", "ⅳ", "ⅴ", "ⅵ", "ⅶ", "ⅷ", "ⅸ", "ⅹ", "ⅺ", "ⅻ" }

local function group_base(label)
  -- Small roman numerals are U+2170-217F, three bytes each in UTF-8.
  while label:find("\226\133[\176-\191]$") do label = label:sub(1, -4) end
  return (label:gsub("%(%d+%)$", ""))
end

local function renumber_group(base)
  local n = 0
  for _, w in ipairs(assert(rex.session.view{}).windows) do
    if is_named(w) and group_base(w.label) == base then
      n = n + 1
      local want = base .. (SUFFIX[n] or ("(" .. n .. ")"))
      if w.label ~= want then
        assert(rex.session.set_window_label{ window_id = w.window_id, label = want })
      end
    end
  end
end

-- Opens a tab at the end and returns its ID. The caller shows it last.
local function open_tab(ctx, label)
  local cwd = pwd_of({ block_id = ctx.block_id })
  return assert(rex.session.new_window{
    window_label = label,
    layout = rex.layout.block{
      flavor  = "com.superlogical.terminal.shell",
      options = { cwd = cwd ~= "" and cwd or nil },
    },
  }).window_id
end

-- The app ignores the server's active window; only a client action moves it.
-- A queued client action resolves its session on the Mac's server, so a remote
-- pane's session is "not found" there: ask the pane's host to do the select.
local function show_tab(ctx, window_id)
  if not ctx.server then
    return rex.client.queue("session.select", { session_id = ctx.session_id, window_id = window_id })
  end
  local r = rex.exec{ "/usr/bin/env", "MAC_HOME=" .. (os.getenv("HOME") or ""), "/bin/sh", "-c", MAC_REX .. [[
    "$bin/rex" -S "$1" -C "$2" do session.select session_id="$3" window_id="$4"]],
    "sh", ctx.server, app_client(ctx), ctx.session_id, window_id }
  assert(r.ok, "show_tab: " .. r.stderr)
end

rex.action{
  name  = "tab_new",
  title = "New Tab at End",
  run   = function(ctx)
    show_tab(ctx, open_tab(ctx))
  end,
}

rex.action{
  name  = "tab_new_after",
  title = "New Tab After This One",
  run   = function(ctx)
    local here, windows = window_of(ctx), assert(rex.session.view{}).windows
    local next_id, base = nil, ""
    for i, w in ipairs(windows) do
      if w.window_id == here then
        next_id = windows[i + 1] and windows[i + 1].window_id
        base = is_named(w) and group_base(w.label) or ""
      end
    end
    local id = open_tab(ctx, base ~= "" and base or nil)
    if next_id then
      assert(rex.session.move_window{ window_id = id, before_window_id = next_id })
    end
    if base ~= "" then renumber_group(base) end
    show_tab(ctx, id)
  end,
}

-- $1: the client to ask, $2: the cwd for the tab, $3: the pane to hand focus
-- back to, $4: the session. fzf exits 130 on Esc.
-- The tab is made here, on the pane's host: the actions in this file exist only
-- on the Mac's server. Showing it goes through the app (Remote Control).
local ask_tab_name = SH_PATH .. [[
name=$(fzf --print-query --layout=reverse --prompt='new tab> ' \
  --header='enter: create (empty = unnamed)   esc: cancel' </dev/null)
cancelled=$?
rex focus "$3" 2>/dev/null
[ $cancelled -eq 130 ] && exit 0
w=$(rex window new -s "$4" --focus=false --json ${2:+-c "$2"} ${name:+"$name"} |
  sed -n 's/.*"window_id": *"\([^"]*\)".*/\1/p' | head -n 1)
[ -n "$w" ] && rex -C "$1" do session.select session_id="$4" window_id="$w" || read -r _
]]

rex.action{
  name  = "tab_new_named",
  title = "New Named Tab…",
  run   = function(ctx)
    assert(rex.session.new_layer{
      window_id = window_of(ctx),
      bounds    = { 0.25, 0.3, 0.5, 0.25 },
      focus     = true,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { shell = "none", command = {
          "/bin/sh", "-c", ask_tab_name, "sh", app_client(ctx), pwd_of({ block_id = ctx.block_id }), ctx.block_id, ctx.session_id,
        } },
      },
    })
  end,
}

rex.bind("ctrl+b>c", "tab_new_named")
rex.bind("ctrl+b>a", "tab_new_after")
rex.bind("cmd+t", "tab_new_named")

-- Half-page scroll in fullscreen Claude Code. Its Scroll context binds
-- PageUp/PageDown to half a viewport by default, so this needs nothing in
-- ~/.claude/keybindings.json. Rex has no action that scrolls its own scrollback,
-- so other panes just get the key: less/nvim page, fish ignores it.
-- [KeyU] matches the physical key, whatever character Option makes the layout
-- type for it (opt+u is a dead key on US layouts).
rex.bind("ctrl+alt+[KeyU]", "pane.send_key", { key = "pageup" })
rex.bind("ctrl+alt+[KeyD]", "pane.send_key", { key = "pagedown" })

-- ctrl+v in a pane on another host pastes the Mac's clipboard image there
-- (herdr's remote_image_paste). An agent CLI on that host reads its own
-- clipboard, which never holds the Mac's screenshot. Shortcuts follow the home
-- server, so this action runs here on the Mac even for a remote pane: ctx.server
-- names the pane's host, and rex.call goes there through the app. The image goes
-- over ssh and its path is pasted; Claude Code and Codex attach a pasted image
-- path. A local pane, or a clipboard with no image, gets a plain ctrl+v.
local function send_ctrl_v() rex.client.queue("pane.send_key", { key = "ctrl+v" }) end

-- $1: ssh host. Prints the image's path on that host; exits 3 when the
-- clipboard has no image. The Mac temp file's random suffix names the copy.
local push_clipboard_image = [[
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
f=$(mktemp -t rex-clip) || exit 1
trap 'rm -f "$f"' EXIT
pngpaste - >"$f" 2>/dev/null || exit 3
dst=/tmp/rex-clipboard-images/${f##*.}.png
ssh -o BatchMode=yes -o ConnectTimeout=5 "$1" "umask 077 && mkdir -p ${dst%/*} && cat >$dst" <"$f" &&
  printf %s "$dst"
]]

-- Rex host label -> ssh alias, for hosts whose two names differ. A label
-- missing here is used as the ssh host as is (nixos is both). The Air's label
-- comes from its hostname, but ssh only knows it as `air`, whose HostKeyAlias
-- is what known_hosts records.
local ssh_alias = { ["guans-macbook-air"] = "air" }

rex.action{
  name  = "remote_image_paste",
  title = "Paste Clipboard Image",
  run   = function(ctx)
    if not ctx.server then return send_ctrl_v() end
    local host = ssh_alias[ctx.server] or ctx.server
    local r = rex.exec{ "/bin/sh", "-c", push_clipboard_image, "sh", host }
    if r.code == 3 then return send_ctrl_v() end
    assert(r.ok, "remote_image_paste: " .. r.stderr)
    assert(rex.call("block.event", {
      session_id = ctx.session_id,
      block_id   = ctx.block_id,
      event      = { type = "paste", payload = { text = r.stdout } },
    }))
  end,
}
rex.bind("ctrl+v", "remote_image_paste")

-- ctrl+b G: worktree dialog (herdr's prefix+shift+g, herdr-worktree). Rex has no
-- worktree concept, so rex-worktree does it with git: a worktree is a session
-- named like bm names it (repo-branch), worktree-links provisions new ones, and
-- dev.yml's two windows are laid out by hand (bootmux has no Rex backend).
-- The float runs on the pane's host, so rex-worktree must be in ~/.local/bin there.
local worktree = SH_PATH .. [[
if command -v rex-worktree >/dev/null; then
  exec bash "$(command -v rex-worktree)" "$@"
else
  echo "rex-worktree is not installed on this host"; read -r _
fi
]]

rex.action{
  name  = "worktree",
  title = "Worktree: Open or Create…",
  run   = function(ctx)
    local pwd = pwd_of({ block_id = ctx.block_id })
    assert(rex.session.new_layer{
      window_id = window_of(ctx),
      bounds    = { 0.15, 0.2, 0.7, 0.4 },
      focus     = true,
      layout    = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { shell = "none", command = {
          "/bin/sh", "-c", worktree, "sh", app_client(ctx), ctx.block_id, pwd,
        } },
      },
    })
  end,
}
rex.bind("ctrl+b>shift+g", "worktree")
