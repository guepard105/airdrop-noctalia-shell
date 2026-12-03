-- Tuile « AirDrop » du centre de contrôle (bascule on/off)
local SRC = "shortcut"
local active, pending, remaining = false, false, 0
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
  local label = noctalia.tr("shortcut.label")
  if active and remaining > 0 then
    label = label .. " · " .. fmt(remaining)
  end
  shortcut.setLabel(label)
  local glyph = noctalia.getConfig("glyph") or "radar-2"
  shortcut.setIcon(glyph, glyph)
  shortcut.setActive(active)
  shortcut.setEnabled(not pending)
end

local function pull()
  active = noctalia.state.get("active") == true
  pending = noctalia.state.get("pending") == true
  remaining = tonumber(noctalia.state.get("remaining")) or 0
end

pull()
for _, key in ipairs({ "active", "pending", "remaining" }) do
  noctalia.state.watch(key, function() pull(); render() end)
end
render()

function onClick()
  if pending then return end
  request("toggle")
end
