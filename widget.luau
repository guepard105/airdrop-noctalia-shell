-- Icône de barre : bleue (#0a84ff) quand AirDrop est visible, temps restant à côté.
-- Clic gauche → popover · clic droit → bascule on/off
local SRC = "widget"
local PANEL = "gilles/airdrop:panel"
local BLUE = "#0a84ff"

local active, pending, phase, remaining, sending = false, false, "off", 0, false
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

local function tooltip()
  if pending then
    return noctalia.tr(phase == "stopping" and "widget.tooltip.stopping" or "widget.tooltip.starting")
  end
  if sending or phase == "sending" then
    return noctalia.tr("widget.tooltip.sending")
  end
  if phase == "error" then
    return noctalia.tr("widget.tooltip.error")
  end
  if active then
    if remaining > 0 then
      return noctalia.tr("widget.tooltip.active") .. " — "
        .. noctalia.tr("widget.tooltip.visible_for", { time = fmt(remaining) })
    end
    return noctalia.tr("widget.tooltip.active")
  end
  return noctalia.tr("widget.tooltip.off")
end

local function render()
  barWidget.setGlyph(noctalia.getConfig("glyph") or "radar-2")
  barWidget.setGlyphColor((active and not pending and phase == "on") and BLUE or "on_surface")
  local showTime = noctalia.getConfig("show_time")
  if active and remaining > 0 and showTime ~= false then
    barWidget.setText(fmt(remaining))
  else
    barWidget.setText("")
  end
  barWidget.setTooltip(tooltip())
end

local function pull()
  active = noctalia.state.get("active") == true
  pending = noctalia.state.get("pending") == true
  phase = noctalia.state.get("phase") or "off"
  remaining = tonumber(noctalia.state.get("remaining")) or 0
  sending = noctalia.state.get("sending") == true
end

pull()

for _, key in ipairs({ "active", "pending", "phase", "remaining", "sending" }) do
  noctalia.state.watch(key, function() pull(); render() end)
end

function update()
  noctalia.setUpdateInterval(2000)
  pull()
  render()
end

function onClick()
  noctalia.togglePanel(PANEL)
end

function onRightClick()
  request("toggle")
end
