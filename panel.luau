-- Popover AirDrop style Apple : carré arrondi bleu/gris, statut, bascule, envoi de fichiers.
local SRC = "panel"
local BLUE, GRAY = "#0a84ff", "#3a3a3c"

local isOpen = false
local active, remaining, sending, result, errText = false, 0, false, "", ""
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
  remaining = tonumber(noctalia.state.get("remaining")) or 0
  sending = noctalia.state.get("sending") == true
  result = noctalia.state.get("result") or ""
  errText = noctalia.state.get("error") or ""
end

local function render()
  if not isOpen then return end

  local title = active and "AirDrop activé" or "AirDrop désactivé"
  local subtitle = ""
  if active then subtitle = remaining > 0 and ("Visible pendant " .. fmt(remaining)) or "Visible" end

  local note, noteColor = "", "on_surface/0.6"
  if sending then note = "Envoi en cours…"
  elseif result == "ok" then note, noteColor = "Envoyé ✓", "#30d158"
  elseif result == "error" then note, noteColor = "Échec — voir ~/.cache/airdrop-widget.log", "#ff453a"
  elseif errText ~= "" then note, noteColor = errText, "#ff453a" end

  panel.render(ui.column({ gap = 12, padding = 20, align = "center" }, {
    -- Bouton principal : carré arrondi, bleu actif / gris inactif
    ui.column({
      fill = active and BLUE or GRAY, radius = 18, width = 76, height = 76,
      align = "center", justify = "center", onClick = "onSquareClick",
    }, {
      ui.glyph({ name = glyphName(), size = 38, color = "#ffffff" }),
    }),
    ui.label({ text = title, fontSize = 15, fontWeight = "bold", textAlign = "center" }),
    ui.label({ text = subtitle, fontSize = 12, color = "on_surface/0.6", textAlign = "center", visible = subtitle ~= "" }),

    ui.separator({ spacing = 6 }),

    ui.row({ align = "center", justify = "space_between" }, {
      ui.label({ text = "Visible par les appareils proches", fontSize = 12, flexGrow = 1 }),
      ui.toggle({ checked = active, onChange = "onToggleChange" }),
    }),

    ui.button({
      glyph = "upload", text = sending and "Envoi en cours…" or "Envoyer un fichier",
      variant = "primary", enabled = not sending, onClick = "onSend",
    }),
    ui.label({ text = note, fontSize = 11, color = noteColor, textAlign = "center", visible = note ~= "" }),
  }))
end

for _, key in ipairs({ "active", "remaining", "sending", "result", "error" }) do
  noctalia.state.watch(key, function() pull(); render() end)
end

function onOpen(_context)
  isOpen = true
  pull()
  render()
end

function onClose()
  isOpen = false
end

function onSquareClick()
  active = not active          -- retour visuel immédiat ; le service confirme ensuite
  request("toggle")
  render()
end

function onToggleChange(value)
  local on = (value == "true")
  active = on
  request(on and "on" or "off")
  render()
end

function onSend()
  request("send")
  panel.close()                -- libère le focus pour la fenêtre zenity
end
