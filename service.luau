-- Service AirDrop : unique exécutant des commandes omdrop.
-- Publie l'état (active, remaining, sending, result, error) dans le canal d'état du plugin ;
-- le widget de barre, le panneau et la tuile ne font que le lire et envoyer des requêtes.

local scripts = ((noctalia.pluginDir() or ""):gsub("/+$", "")) .. "/scripts/"

local active = false          -- AirDrop visible ?
local prevActive = false      -- état précédent (détection d'expiration)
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

-- Bascule réseau : WiFi quand AirDrop actif / envoi, Ethernet au repos.
-- Le script choisit lui-même les connexions NetworkManager (pas de nom en dur).
local function setNetworkMode(useWifi)
  local mode = useWifi and "wifi" or "ethernet"
  noctalia.runAsync("setsid -f bash " .. q(scripts .. "airdrop-network.sh") .. " " .. mode .. " >/dev/null 2>&1")
end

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
  if prevActive and not active then
    -- Fenêtre fermée (expiration ou arrêt externe) : retour Ethernet + arrêt
    -- du répondeur mDNS.
    setNetworkMode(false)
    noctalia.runAsync("setsid -f bash " .. q(scripts .. "airdrop-ctl.sh") .. " off >/dev/null 2>&1")
  end
  prevActive = active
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
  prevActive = on
  if not on then expires = 0 end
  settleUntil = now() + 2
  forceRefreshAt = now() + 2
  -- airdrop-ctl.sh gère lui-même l'ordre réseau + réception + répondeur mDNS.
  noctalia.runAsync("setsid -f bash " .. q(scripts .. "airdrop-ctl.sh") .. " " .. (on and "on" or "off") .. " >/dev/null 2>&1")
  publish()
end

local function sendFiles(paths)
  if sending then return end
  sending = true
  -- Envoi = WiFi requis
  setNetworkMode(true)
  noctalia.state.set("result", "")
  publish()
  local target = noctalia.getConfig("target") or ""
  local cmd = "AIRDROP_TARGET=" .. q(target) .. " bash " .. q(scripts .. "airdrop-send.sh")
  -- Fichiers déposés / envoyés depuis le menu contextuel (un chemin par ligne) : passés en arguments.
  if type(paths) == "string" and paths ~= "" then
    local count = 0
    for p in paths:gmatch("[^\n]+") do
      p = p:gsub("^%s+", ""):gsub("%s+$", "")
      if p ~= "" then
        cmd = cmd .. " " .. q(p)
        count = count + 1
      end
    end
    if count == 0 then
      sending = false
      return
    end
  end
  noctalia.runAsync(cmd, function(res)
    sending = false
    local r = outText(res):match("AIRDROP_RESULT:(%a+)") or "error"
    noctalia.state.set("result", r == "ok" and "ok" or (r == "cancel" and "" or "error"))
    resultClearAt = (r == "cancel") and 0 or (now() + 6)
    publish()
    refresh()
    -- Après envoi, rester en WiFi tant qu'AirDrop est actif
    if active then setNetworkMode(true) else setNetworkMode(false) end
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

-- IPC : noctalia msg plugin gilles/airdrop:daemon all toggle|on|off|send|drop|refresh
-- drop : payload = liste de chemins séparés par des retours à la ligne.
function onIpc(event, payload)
  if event == "toggle" then setActive(not active)
  elseif event == "on" then setActive(true)
  elseif event == "off" then setActive(false)
  elseif event == "send" then sendFiles()
  elseif event == "drop" then sendFiles(payload)
  elseif event == "refresh" then refresh() end
end

function onConfigChanged()
  pollEvery = tonumber(noctalia.getConfig("interval")) or 5
end

noctalia.setUpdateInterval(1000)
pollEvery = tonumber(noctalia.getConfig("interval")) or 5

-- État réseau initial selon l'état AirDrop actuel
setNetworkMode(active)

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
