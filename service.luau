-- Service AirDrop : unique exécutant des commandes omdrop.
-- Publie l'état (active, remaining, sending, result, error) dans le canal d'état du plugin ;
-- le widget de barre, le panneau et la tuile ne font que le lire et envoyer des requêtes.

local scripts = ((noctalia.pluginDir() or ""):gsub("/+$", "")) .. "/scripts/"

local active = false          -- AirDrop visible ?
local expires = 0             -- instant d'expiration (epoch, s) ; 0 = inconnu / sans limite
local sending = false
local statusBusy, busySince = false, 0
local settleUntil = 0         -- ignore les sondages périmés juste après un clic
local forceRefreshAt = 0
local resultClearAt = 0
local tick = 0
local pollEvery = 5

local function now() return tonumber(noctalia.formatTime("%s")) or 0 end
local function q(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end

local function outText(res)
  if type(res) == "string" then return res end
  if type(res) == "table" then
    return tostring(res.stdout or res.output or res.out or res[1] or "")
  end
  return ""
end

local function publish()
  local rem = 0
  if active and expires > 0 then rem = math.max(0, expires - now()) end
  noctalia.state.set("active", active)
  noctalia.state.set("remaining", rem)
  noctalia.state.set("sending", sending)
end

local function applyStatus(res)
  if now() < settleUntil then return end
  local text = outText(res)
  local last = text:match("([^\n]+)%s*$")
  local obj = nil
  if last then
    local ok, decoded = pcall(noctalia.json.decode, last)
    if ok then obj = decoded end
  end
  if type(obj) ~= "table" then
    noctalia.state.set("error", "état illisible")
    return
  end
  active = obj.active == true
  if active and type(obj.remaining) == "number" and obj.remaining >= 0 then
    expires = now() + obj.remaining
  else
    expires = 0
  end
  noctalia.state.set("error", obj.error or "")
  publish()
end

local function refresh()
  if statusBusy and (now() - busySince) < 10 then return end
  statusBusy, busySince = true, now()
  noctalia.runAsync("bash " .. q(scripts .. "airdrop-status.sh"), function(res)
    statusBusy = false
    applyStatus(res)
  end, 8000)
end

local function setActive(on)
  active = on
  if not on then expires = 0 end
  settleUntil = now() + 2
  forceRefreshAt = now() + 2
  noctalia.runAsync("setsid -f bash " .. q(scripts .. "airdrop-ctl.sh") .. " " .. (on and "on" or "off") .. " >/dev/null 2>&1")
  publish()
end

local function sendFiles()
  if sending then return end
  sending = true
  noctalia.state.set("result", "")
  publish()
  local target = noctalia.getConfig("target") or ""
  local cmd = "AIRDROP_TARGET=" .. q(target) .. " bash " .. q(scripts .. "airdrop-send.sh")
  noctalia.runAsync(cmd, function(res)
    sending = false
    local r = outText(res):match("AIRDROP_RESULT:(%a+)") or "error"
    noctalia.state.set("result", r == "ok" and "ok" or (r == "cancel" and "" or "error"))
    resultClearAt = (r == "cancel") and 0 or (now() + 6)
    publish()
    refresh()
  end, 300000)
end

-- Requêtes envoyées par les autres entrées : "<source>:<action>:<epoch>:<n>"
noctalia.state.watch("request", function(value)
  if type(value) ~= "string" then return end
  local _, action, epoch = value:match("^(%a+):(%a+):(%d+):")
  if not action or (now() - (tonumber(epoch) or 0)) > 10 then return end   -- requête périmée
  if action == "toggle" then setActive(not active)
  elseif action == "on" then setActive(true)
  elseif action == "off" then setActive(false)
  elseif action == "send" then sendFiles()
  elseif action == "refresh" then refresh() end
end)

-- IPC : noctalia msg plugin gilles/airdrop:daemon all toggle|on|off|send|refresh
function onIpc(event, _payload)
  if event == "toggle" then setActive(not active)
  elseif event == "on" then setActive(true)
  elseif event == "off" then setActive(false)
  elseif event == "send" then sendFiles()
  elseif event == "refresh" then refresh() end
end

function onConfigChanged()
  pollEvery = tonumber(noctalia.getConfig("interval")) or 5
end

noctalia.setUpdateInterval(1000)
pollEvery = tonumber(noctalia.getConfig("interval")) or 5

function update()
  local t = now()
  tick = tick + 1
  if forceRefreshAt > 0 and t >= forceRefreshAt then
    forceRefreshAt = 0
    refresh()
  elseif tick % pollEvery == 0 or (active and expires > 0 and t >= expires) then
    refresh()
  end
  if resultClearAt > 0 and t >= resultClearAt then
    resultClearAt = 0
    noctalia.state.set("result", "")
  end
  publish()
end
