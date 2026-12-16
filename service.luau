-- Service AirDrop : unique exécutant des commandes omdrop.
-- Publie l'état (active, pending, phase, remaining, sending, result, error,
-- download_dir) dans le canal d'état du plugin ; le widget de barre, le
-- panneau et la tuile ne font que le lire et envoyer des requêtes.
--
-- Principe : `active` ne vient QUE d'un `omdrop status --json` confirmé.
-- Les commandes on/off écrivent leur résultat dans $STATE_DIR/ctl.state, et
-- les envois dans $STATE_DIR/send.state : plus d'état optimiste qui se
-- contredit au sondage suivant, plus de runAsync plafonné à 60 s.

local scripts = ((noctalia.pluginDir() or ""):gsub("/+$", "")) .. "/scripts/"
local home = noctalia.getenv("HOME") or ""
local cacheHome = noctalia.getenv("XDG_CACHE_HOME")
if not cacheHome or cacheHome == "" then cacheHome = home .. "/.cache" end
local stateDir = noctalia.getenv("AIRDROP_STATE_DIR")
if not stateDir or stateDir == "" then stateDir = cacheHome .. "/airdrop" end
local dataDir = noctalia.pluginDataDir() or stateDir

local active = false            -- réception confirmée par omdrop
local pending = false           -- opération on/off en cours
local desired = nil             -- true/false : dernière intention utilisateur
local phase = "off"             -- off|starting|stopping|on|sending|error
local expires = 0               -- expiration (epoch, s) ; 0 = inconnu / sans limite
local mode = "off"              -- off|timed|forever|once
local sending = false
local result = ""
local errorMsg = ""
local downloadDir = ""
local reason = ""

local opSeq, opToken, opStart = 0, "", 0
local opQueued = nil
local opTimeout = 180
local sendSeq, sendToken, sendStart = 0, "", 0
local sendWasActive = false
local resultClearAt = 0
local errorClearAt = 0
local statusBusy, busySince = false, 0
local nextPoll = 0
local cleaningUntil = 0
local booted = false
local pollEvery = 5

local function now() return tonumber(noctalia.formatTime("%s")) or os.time() end
local function q(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end

local function outText(res)
  if type(res) == "string" then return res end
  if type(res) == "table" then
    return tostring(res.stdout or res.output or res.out or res[1] or "")
  end
  return ""
end

-- Lance un script détaché (setsid) avec un environnement explicite. Sans
-- callback, Noctalia ne capture aucune sortie et n'impose aucun délai.
local function detach(env, cmd)
  local parts = {}
  for k, v in pairs(env or {}) do
    parts[#parts + 1] = k .. "=" .. q(v)
  end
  table.sort(parts)
  local prefix = (#parts > 0) and ("env " .. table.concat(parts, " ") .. " ") or ""
  return noctalia.runAsync("setsid -f " .. prefix .. cmd .. " >/dev/null 2>&1")
end

local function ctlEnv(owner, token)
  local env = {
    AIRDROP_STATE_DIR = stateDir,
    AIRDROP_OWNER = owner,
    AIRDROP_TOKEN = token,
  }
  if noctalia.getConfig("auto_network") == false then
    env.AIRDROP_AUTO_NETWORK = "0"
  end
  -- Un lien reçu s'ouvre tout seul (défaut) : on ne l'envoie que décoché.
  env.AIRDROP_OPEN_LINKS = (noctalia.getConfig("open_links") == false) and "0" or "1"
  return env
end

-- Petit lecteur clé=valeur : les scripts écrivent des fichiers plats, sans
-- JSON à échapper (messages et chemins peuvent contenir n'importe quoi).
local function readKeyVals(path)
  local raw = noctalia.readFile(path)
  if type(raw) ~= "string" or raw == "" then return nil end
  local out = {}
  for line in raw:gmatch("[^\n]+") do
    local k, v = line:match("^([%w_]+)=(.*)$")
    if k then out[k] = v end
  end
  return out
end

local function publish()
  local rem = 0
  if active and expires > 0 then rem = math.max(0, expires - now()) end
  if not active then rem = 0 end
  noctalia.state.set("active", active)
  noctalia.state.set("pending", pending)
  noctalia.state.set("phase", phase)
  noctalia.state.set("remaining", rem)
  noctalia.state.set("mode", mode)
  noctalia.state.set("sending", sending)
  noctalia.state.set("result", result)
  noctalia.state.set("error", errorMsg)
  noctalia.state.set("download_dir", downloadDir)
  noctalia.state.set("reason", reason)
end

local function requestRefreshIn(seconds)
  local at = now() + (seconds or 1)
  if nextPoll == 0 or at < nextPoll then nextPoll = at end
end

-- Nettoyage après une fermeture externe (expiration, `omdrop off` en CLI).
local function externalCleanup()
  if now() < cleaningUntil then return end
  cleaningUntil = now() + 20
  detach(ctlEnv("service", "cleanup-" .. tostring(now())),
    "bash " .. q(scripts .. "airdrop-ctl.sh") .. " off")
end

local function applyStatus(res)
  local text = outText(res)
  local last = text:match("([^\n]+)%s*$")
  local obj = nil
  if last then
    local ok, decoded = pcall(noctalia.json.decode, last)
    if ok then obj = decoded end
  end
  if type(obj) ~= "table" then
    if not pending and not sending then errorMsg = "état illisible" end
    publish()
    return
  end

  local recv = obj.receiving == true
  if type(obj.mode) == "string" then mode = obj.mode end
  if type(obj.reason) == "string" then reason = obj.reason end
  if type(obj.dir) == "string" and obj.dir ~= "" then downloadDir = obj.dir end
  local err = obj.error
  if type(err) == "string" and err ~= "" and not pending and not sending then
    errorMsg = err
  end

  -- Pendant une opération, seul ctl.state tranche : on ne déduit rien du
  -- sondage, sinon un `omdrop on` encore en train de monter la radio serait
  -- lu comme un arrêt et déclencherait un retour Ethernet prématuré.
  if pending then
    if recv and type(obj.remaining) == "number" and obj.remaining >= 0 then
      expires = now() + obj.remaining
    end
    publish()
    return
  end

  -- Pendant un envoi, la fenêtre éventuellement ouverte pour trouver les
  -- appareils ne doit pas allumer l'icône AirDrop : l'utilisateur n'a pas
  -- demandé la réception.
  if sending then
    active = sendWasActive
    if active and recv and type(obj.remaining) == "number" and obj.remaining >= 0 then
      expires = now() + obj.remaining
    elseif not recv then
      expires = 0
    end
    publish()
    return
  end

  local wasActive = active
  active = recv
  if active and type(obj.remaining) == "number" and obj.remaining >= 0 then
    expires = now() + obj.remaining
  else
    expires = 0
  end

  if active then
    if errorMsg ~= "" and obj.error == nil then errorMsg = "" end
    phase = "on"
  else
    expires = 0
    if phase ~= "error" or errorMsg == "" then phase = "off" end
    if wasActive then externalCleanup() end
  end

  -- Au premier sondage : adopter une réception déjà ouverte (lancée en CLI
  -- ou avant un rechargement) sans réinitialiser sa durée.
  if not booted then
    booted = true
    if active then
      detach(ctlEnv("service", "attach-" .. tostring(now())),
        "bash " .. q(scripts .. "airdrop-ctl.sh") .. " attach")
    end
  end

  publish()
end

local function refresh()
  if statusBusy and (now() - busySince) < 8 then return end
  statusBusy, busySince = true, now()
  local started = noctalia.runAsync("bash " .. q(scripts .. "airdrop-status.sh"), function(res)
    statusBusy = false
    applyStatus(res)
  end, 8000)
  if not started then statusBusy = false end
end

local function startOp(op)
  opSeq = opSeq + 1
  opToken = tostring(now()) .. "-" .. tostring(opSeq)
  opStart = now()
  pending = true
  desired = (op == "on")
  phase = desired and "starting" or "stopping"
  result = ""
  resultClearAt = 0
  errorMsg = ""
  errorClearAt = 0
  local args = (op == "on") and " on 10m" or " off"
  local launched = detach(ctlEnv("service", opToken),
    "bash " .. q(scripts .. "airdrop-ctl.sh") .. args)
  if not launched then
    pending = false
    desired = nil
    phase = "error"
    errorMsg = "impossible de lancer la commande AirDrop"
    errorClearAt = now() + 10
  end
  publish()
end

local function requestOp(op)
  if pending then
    -- Un clic pendant une transition remplace l'intention ; on ne lance
    -- jamais deux opérations concurrentes.
    if desired ~= (op == "on") then opQueued = op end
    return
  end
  opQueued = nil
  startOp(op)
end

-- Fin d'une opération on/off : le script a écrit phase/result/owner/token.
local function handleCtlState()
  if not pending then return end
  if now() - opStart > opTimeout then
    pending = false
    desired = nil
    opQueued = nil
    phase = "error"
    errorMsg = "délai dépassé : omdrop ne répond pas"
    errorClearAt = now() + 12
    requestRefreshIn(1)
    return
  end
  local st = readKeyVals(stateDir .. "/ctl.state")
  if not st then return end
  if st.owner ~= "service" or st.token ~= opToken then return end
  if (tonumber(st.ts) or 0) < opStart then return end
  if st.result == "running" or st.phase == "starting" or st.phase == "stopping" then
    return
  end

  pending = false
  if st.result == "error" then
    phase = "error"
    errorMsg = (st.message ~= "" and st.message) or "opération AirDrop impossible"
    errorClearAt = now() + 12
    if desired == false then active = false end
  else
    errorMsg = ""
    errorClearAt = 0
    if st.phase == "on" then
      active = true
      mode = (mode == "off") and "timed" or mode
      phase = "on"
    elseif st.phase == "off" then
      active = false
      expires = 0
      mode = "off"
      phase = "off"
    end
  end
  desired = nil
  requestRefreshIn(0.5)

  if opQueued then
    local nextOp = opQueued
    opQueued = nil
    startOp(nextOp)
  end
end

local function sendFiles(paths)
  if sending then return end
  local list = {}
  if type(paths) == "string" then
    for p in paths:gmatch("[^\n]+") do
      p = p:gsub("^%s+", ""):gsub("%s+$", "")
      if p ~= "" then list[#list + 1] = p end
    end
  end

  -- Les chemins passent par un fichier NUL-separated : aucun nom avec espace,
  -- quote ou retour à la ligne ne casse la ligne de commande.
  local pathsFile = nil
  if #list > 0 then
    pathsFile = dataDir .. "/send.paths"
    noctalia.writeFile(pathsFile, table.concat(list, "\0"))
  end

  sending = true
  sendWasActive = active
  sendSeq = sendSeq + 1
  sendToken = tostring(now()) .. "-" .. tostring(sendSeq)
  sendStart = now()
  result = ""
  errorMsg = ""
  errorClearAt = 0
  phase = "sending"
  resultClearAt = 0

  local env = ctlEnv("send", sendToken)
  if pathsFile then env.AIRDROP_SEND_PATHS = pathsFile end
  local target = noctalia.getConfig("target")
  if type(target) == "string" and target ~= "" then env.AIRDROP_TARGET = target end

  local launched = detach(env, "bash " .. q(scripts .. "airdrop-send.sh"))
  if not launched then
    sending = false
    phase = "error"
    errorMsg = "impossible de lancer l'envoi"
    errorClearAt = now() + 10
  end
  publish()
end

local function handleSendState()
  if not sending then return end
  -- Garde-fou : un envoi bloqué depuis des heures ne doit pas figer l'UI.
  if now() - sendStart > 6 * 3600 then
    sending = false
    result = "error"
    resultClearAt = now() + 10
    errorMsg = "envoi interrompu"
    errorClearAt = now() + 10
    requestRefreshIn(0.5)
    return
  end
  local st = readKeyVals(stateDir .. "/send.state")
  if not st then return end
  if st.owner ~= "send" or st.token ~= sendToken then return end
  if (tonumber(st.ts) or 0) < sendStart then return end
  local ph = st.phase
  if ph == "running" then return end

  sending = false
  if ph == "ok" then
    result = "ok"
    errorMsg = ""
    resultClearAt = now() + 6
  elseif ph == "cancel" then
    result = ""
    resultClearAt = 0
  else
    result = "error"
    resultClearAt = now() + 10
    if st.message ~= "" then errorMsg = st.message end
    errorClearAt = now() + 10
  end
  requestRefreshIn(0.5)
end

local function ensureDownloadDir()
  local want = noctalia.getConfig("download_dir")
  if type(want) ~= "string" then want = "" end
  noctalia.runAsync(
    "bash " .. q(scripts .. "airdrop-dir.sh") .. " --ensure " .. q(want),
    function(res)
      local text = outText(res)
      local last = text:match("([^\n]+)%s*$")
      if not last then return end
      local ok, obj = pcall(noctalia.json.decode, last)
      if ok and type(obj) == "table" then
        if type(obj.dir) == "string" and obj.dir ~= "" then
          downloadDir = obj.dir
          publish()
        end
        if obj.error and obj.error ~= "" then
          noctalia.log("AirDrop dossier : " .. tostring(obj.error))
        end
      end
    end, 60000)
end

-- Requêtes envoyées par les autres entrées : "<source>:<action>:<epoch>:<n>"
noctalia.state.watch("request", function(value)
  if type(value) ~= "string" then return end
  local _, action, epoch = value:match("^(%a+):([%w_]+):(%d+):")
  if not action or (now() - (tonumber(epoch) or 0)) > 10 then return end
  if action == "toggle" then
    local current = pending and desired or active
    requestOp(current and "off" or "on")
  elseif action == "on" then requestOp("on")
  elseif action == "off" then requestOp("off")
  elseif action == "send" then sendFiles()
  elseif action == "refresh" then refresh()
  elseif action == "clear_result" then
    result = ""
    resultClearAt = 0
    errorMsg = ""
    errorClearAt = 0
    publish()
  end
end)

-- IPC : noctalia msg plugin gilles/airdrop:daemon all toggle|on|off|send|drop|refresh
-- drop : payload = liste de chemins séparés par des retours à la ligne.
function onIpc(event, payload)
  if event == "toggle" then
    local current = pending and desired or active
    requestOp(current and "off" or "on")
  elseif event == "on" then requestOp("on")
  elseif event == "off" then requestOp("off")
  elseif event == "send" then sendFiles()
  elseif event == "drop" then sendFiles(payload)
  elseif event == "refresh" then refresh()
  end
end

function onConfigChanged()
  pollEvery = tonumber(noctalia.getConfig("interval")) or 5
  if pollEvery < 1 then pollEvery = 1 end
  ensureDownloadDir()
  requestRefreshIn(0.5)
end

function onExit(signal, reason)
  if reason == "reload" then return end
  if reason == "disable" or reason == "uninstall" then
    detach(ctlEnv("service", "exit-" .. tostring(now())),
      "bash " .. q(scripts .. "airdrop-ctl.sh") .. " off")
  elseif reason == "shutdown" then
    detach(ctlEnv("service", "exit-" .. tostring(now())),
      "bash " .. q(scripts .. "airdrop-ctl.sh") .. " cleanup")
  end
end

function onResume()
  requestRefreshIn(0)
  if active then
    detach(ctlEnv("service", "resume-" .. tostring(now())),
      "bash " .. q(scripts .. "airdrop-ctl.sh") .. " attach")
  end
end

noctalia.setUpdateInterval(1000)
pollEvery = tonumber(noctalia.getConfig("interval")) or 5
if pollEvery < 1 then pollEvery = 1 end

-- L'état par défaut est publié tout de suite : aucun reste de l'instance
-- précédente ne doit laisser croire que l'AirDrop est actif.
publish()
ensureDownloadDir()
-- On sonde AVANT de toucher au réseau : une réception lancée en CLI ne doit
-- pas être écrasée par un retour Ethernet au démarrage.
nextPoll = 0

function update()
  local t = now()
  if resultClearAt > 0 and t >= resultClearAt then
    resultClearAt = 0
    result = ""
  end
  if errorClearAt > 0 and t >= errorClearAt then
    errorClearAt = 0
    -- Le message d'erreur d'un envoi doit s'effacer après son délai,
    -- indépendamment de l'état AirDrop (actif/inactif).
    errorMsg = ""
    if phase == "error" then phase = "off" end
  end
  handleCtlState()
  handleSendState()
  if nextPoll == 0 or t >= nextPoll then
    nextPoll = t + pollEvery
    refresh()
  end
  publish()
end
