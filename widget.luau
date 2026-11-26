-- Icône de barre : bleue (#0a84ff) quand AirDrop est visible, temps restant à côté.
-- Clic gauche → popover · clic droit → bascule on/off
local SRC = "widget"
local PANEL = "gilles/airdrop:panel"
local BLUE = "#0a84ff"

local active, remaining = false, 0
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

local function render()
  barWidget.setGlyph(noctalia.getConfig("glyph") or "radar-2")
  barWidget.setGlyphColor(active and BLUE or "on_surface")
  local showTime = noctalia.getConfig("show_time")
  if active and remaining > 0 and showTime ~= false then
    barWidget.setText(fmt(remaining))
  else
    barWidget.setText("")
  end
  if active then
    barWidget.setTooltip(remaining > 0 and ("AirDrop activé — visible pendant " .. fmt(remaining)) or "AirDrop activé")
  else
    barWidget.setTooltip("AirDrop désactivé")
  end
end

active = noctalia.state.get("active") == true
remaining = tonumber(noctalia.state.get("remaining")) or 0

noctalia.state.watch("active", function(v) active = (v == true); render() end)
noctalia.state.watch("remaining", function(v) remaining = tonumber(v) or 0; render() end)

function update()
  noctalia.setUpdateInterval(2000)
  render()
end

function onClick()
  if noctalia.togglePanel then
    noctalia.togglePanel(PANEL)
  else
    noctalia.runAsync("noctalia msg panel-toggle " .. PANEL)
  end
end

function onRightClick()
  request("toggle")
end
