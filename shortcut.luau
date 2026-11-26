-- Tuile « AirDrop » du centre de contrôle (bascule on/off)
local SRC = "shortcut"
local active, remaining = false, 0
local seq = 0

local function fmt(t)
  return string.format("%d:%02d", t // 60, t % 60)
end

local function request(action)
  seq = seq + 1
  noctalia.state.set("request", SRC .. ":" .. action .. ":" .. noctalia.formatTime("%s") .. ":" .. seq)
end

local function render()
  shortcut.setLabel((active and remaining > 0) and ("AirDrop · " .. fmt(remaining)) or "AirDrop")
  local glyph = noctalia.getConfig("glyph") or "radar-2"
  shortcut.setIcon(glyph, glyph)
  shortcut.setActive(active)
end

active = noctalia.state.get("active") == true
remaining = tonumber(noctalia.state.get("remaining")) or 0
noctalia.state.watch("active", function(v) active = (v == true); render() end)
noctalia.state.watch("remaining", function(v) remaining = tonumber(v) or 0; render() end)
render()

function onClick()
  request("toggle")
end
