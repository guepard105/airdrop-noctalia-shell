-- Popover AirDrop style Apple : carré arrondi bleu/gris, statut, bascule, envoi de fichiers.
local SRC = "panel"
local BLUE, GRAY = "#0a84ff", "#3a3a3c"

local isOpen = false
local active, pending, phase, remaining, sending, result, errText, downloadDir =
  false, false, "off", 0, false, "", "", ""
local seq = 0

local function fmt(t)
  local h, m, s = t // 3600, (t % 3600) // 60, t % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end

local function request(action)
  seq = seq + 1
  noctalia.state.set("request", SRC .. ":" .. action .. ":" .. noctalia.formatTime("%s") .. ":" .. seq)
end

local function glyphName()
  return noctalia.getConfig("glyph") or "radar-2"
end

local function pull()
  active = noctalia.state.get("active") == true
  pending = noctalia.state.get("pending") == true
  phase = noctalia.state.get("phase") or "off"
  remaining = tonumber(noctalia.state.get("remaining")) or 0
  sending = noctalia.state.get("sending") == true
  result = noctalia.state.get("result") or ""
  errText = noctalia.state.get("error") or ""
  downloadDir = noctalia.state.get("download_dir") or ""
end

local function title()
  if pending then
    return noctalia.tr(phase == "stopping" and "panel.title.stopping" or "panel.title.starting")
  end
  if active then return noctalia.tr("panel.title.on") end
  if phase == "error" then return noctalia.tr("panel.title.error") end
  return noctalia.tr("panel.title.off")
end

local function subtitle()
  if not active then return "" end
  if remaining > 0 then
    return noctalia.tr("panel.subtitle.visible_for", { time = fmt(remaining) })
  end
  return noctalia.tr("panel.subtitle.visible")
end

local function render()
  if not isOpen then return end

  local sub = subtitle()

  local note, noteColor = "", "on_surface/0.6"
  if sending then note = noctalia.tr("panel.sending")
  elseif result == "ok" then note, noteColor = noctalia.tr("panel.sent"), "#30d158"
  elseif result == "error" then note, noteColor = noctalia.tr("panel.failed") .. " — " .. errText, "#ff453a"
  elseif errText ~= "" then note, noteColor = errText, "#ff453a" end

  local children = {
    -- Bouton principal : bleu dès que la réception est confirmée ; gris pendant
    -- une transition ou à l'arrêt. Pas de bascule optimiste.
    ui.column({
      fill = (active and not pending) and BLUE or GRAY, radius = 18, width = 76, height = 76,
      align = "center", justify = "center", onClick = "onSquareClick",
    }, {
      ui.glyph({ name = glyphName(), size = 38, color = "#ffffff" }),
    }),
    ui.label({ text = title(), fontSize = 15, fontWeight = "bold", textAlign = "center" }),
    ui.label({ text = sub, fontSize = 12, color = "on_surface/0.6", textAlign = "center", visible = sub ~= "" }),

    ui.separator({ spacing = 6 }),

    ui.row({ align = "center", justify = "space_between" }, {
      ui.label({ text = noctalia.tr("panel.toggle"), fontSize = 12, flexGrow = 1 }),
      ui.toggle({ checked = active, enabled = not pending, onChange = "onToggleChange" }),
    }),

    ui.button({
      glyph = "upload",
      text = sending and noctalia.tr("panel.sending") or noctalia.tr("panel.send"),
      variant = "primary", enabled = (not sending) and (not pending), onClick = "onSend",
    }),
    ui.label({ text = note, fontSize = 11, color = noteColor, textAlign = "center", visible = note ~= "" }),
  }

  if downloadDir ~= "" then
    children[#children + 1] = ui.label({
      text = noctalia.tr("panel.folder", { dir = downloadDir }),
      fontSize = 11, color = "on_surface/0.6", textAlign = "center",
    })
  end

  panel.render(ui.column({ gap = 12, padding = 20, align = "center" }, children))
end

for _, key in ipairs({ "active", "pending", "phase", "remaining", "sending", "result", "error", "download_dir" }) do
  noctalia.state.watch(key, function() pull(); render() end)
end

function onOpen(_context)
  isOpen = true
  pull()
  -- Efface le message de résultat précédent (succès/échec d'envoi) à l'ouverture
  noctalia.state.set("request", SRC .. ":clear_result:" .. noctalia.formatTime("%s") .. ":1")
  render()
end

function onClose()
  isOpen = false
end

function onSquareClick()
  if pending then return end
  request("toggle")
end

function onToggleChange(value)
  if pending then return end
  request((value == "true") and "on" or "off")
end

function onSend()
  request("send")
  panel.close()                -- libère le focus pour la fenêtre zenity
end
