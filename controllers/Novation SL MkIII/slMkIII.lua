-----------------------------------------------------------------------------------------------
-- slMkIII.lua: Novation SL MkIII (InControl mode) device script for Akai MPC OS 3.10.1+
--
-- Runs exclusively on Port 2 (SL MkIII InControl), MIDI Channel 16 (0-indexed channel 15),
-- leaving Port 1 (SL MkIII MIDI) free for keyboard playing.
--
-- Layout:
--   8 Rotary Knobs (CC 21-28)         -> MPC Q-Links (Bank 0: 1-8, Bank 1: 9-16)
--   4 Left TFT Screens (cols 0-7)     -> Live Q-Link names, values, dial arcs, track names (row 3)
--   5th TFT Screen (col 8)            -> Current track, Q-Link bank, fader-button layer
--   Display Up/Down (CC 81/82)        -> Switch Q-Link bank (1-8 / 9-16)
--   16 RGB Pads (notes 96-103, 112-119)-> 8x2 Clip Launcher (clipMatrixAperture 8x2)
--   Scene 1 & 2 (CC 83/84)            -> Trigger rows 0 & 1 (Shift + Scene 2 = Stop All Clips)
--   Scene Up/Down (CC 85/86)          -> Scroll scenes up/down (Shift = by 2)
--   8 Faders (CC 41-48)               -> Track volume for the 8 tracks in view (+ RGB fader LEDs)
--   Track Left/Right (CC 102/103)     -> Scroll 8-track window left/right (Shift = bank by 8)
--   Grid / Options (CC 89/90)         -> Also scroll 8-track window left/right (Shift = bank by 8)
--   8 Screen Soft Buttons (CC 51-58)  -> Select tracks 1-8 in view
--   16 Fader Buttons (CC 59-66, 67-74)-> Mute/Solo (default) or Rec Arm/Stop Clips
--   Buttons Up/Down (CC 87/88)        -> Switch Fader Buttons between Mute/Solo & Rec Arm/Stop
--   Transport (CC 112-117)            -> Rewind, FF, Stop, Play, Loop, Record (+ Shift layers)
--   Shift (CC 91)                     -> Fine Q-Link adjust, bank by 8, select-only pads, etc.
-----------------------------------------------------------------------------------------------

local deviceName = "slMkIII";  -- must match filename; MPC exposes global table slMkIII
local controlPortIndex = 0;    -- first (and only) output= port in slMkIII.ini (InControl port)

local CH_INCONTROL = 15;       -- MIDI Channel 16 (0-indexed): static LEDs & all InControl I/O
local CH_BLINK     = 1;        -- MIDI Channel 2  (0-indexed): fast blink on SL MkIII pads
local CH_PULSE     = 2;        -- MIDI Channel 3  (0-indexed): slow pulse on SL MkIII pads

local COLS = 8;
local ROWS = 2;

-- Hardware MIDI assignments on Channel 16 (0-indexed 15)
local NOTE_INCONTROL   = 12;   -- 0x0C: Note On vel 127 = Enter InControl, vel 0 = Exit
local PAD_ROW0_BASE    = 96;   -- 0x60..0x67 (top row)
local PAD_ROW1_BASE    = 112;  -- 0x70..0x77 (bottom row)

local KNOB_CC_BASE     = 21;   -- 0x15..0x1C (8 rotary encoders)
local FADER_CC_BASE    = 41;   -- 0x29..0x30 (8 faders)
local SOFT_BTN_BASE    = 51;   -- 0x33..0x3A (8 screen soft buttons)
local FADER_BTN1_BASE  = 59;   -- 0x3B..0x42 (upper 8 fader buttons: Mute / Rec Arm)
local FADER_BTN2_BASE  = 67;   -- 0x43..0x4A (lower 8 fader buttons: Solo / Stop Clips)

local CC_DISPLAY_UP    = 81;   -- 0x51
local CC_DISPLAY_DOWN  = 82;   -- 0x52
local CC_SCENE_1       = 83;   -- 0x53
local CC_SCENE_2       = 84;   -- 0x54
local CC_SCENE_UP      = 85;   -- 0x55
local CC_SCENE_DOWN    = 86;   -- 0x56
local CC_BUTTONS_UP    = 87;   -- 0x57
local CC_BUTTONS_DOWN  = 88;   -- 0x58
local CC_GRID          = 89;   -- 0x59 (track window left, mirrors Track Left)
local CC_OPTIONS       = 90;   -- 0x5A (track window right, mirrors Track Right)
local CC_SHIFT         = 91;   -- 0x5B
local CC_TRACK_LEFT    = 102;  -- 0x66
local CC_TRACK_RIGHT   = 103;  -- 0x67

local CC_REWIND        = 112;  -- 0x70
local CC_FF            = 113;  -- 0x71
local CC_STOP          = 114;  -- 0x72
local CC_PLAY          = 115;  -- 0x73
local CC_LOOP          = 116;  -- 0x74
local CC_RECORD        = 117;  -- 0x75

local SOFT_BTN_LED_BASE = 0x04; -- 0x04..0x0B (RGB LEDs on the 8 screen soft / track select buttons)
local PAD_LED_ROW0_BASE = 0x26; -- 0x26..0x2D (RGB LEDs on top 8 pads)
local PAD_LED_ROW1_BASE = 0x2E; -- 0x2E..0x35 (RGB LEDs on bottom 8 pads)
local FADER_LED_BASE    = 0x36; -- 0x36..0x3D (RGB LEDs above faders)

local LED_SOLID = 0x01;
local LED_FLASH = 0x02;
local LED_PULSE = 0x03;

local SHIFT_SOFT_LABELS = {
  [0] = "MAIN",
  [1] = "MIXER",
  [2] = "MATRIX",
  [3] = "CLIP",
  [4] = "EDIT",
  [5] = "SOUNDS",
  [6] = "UNDO",
  [7] = "REDO",
};

local QLINK_BANK_MAX = 1;      -- 0 = Q-Links 1-8, 1 = Q-Links 9-16

local MPC_PPQN = 960.0;

-- SL MkIII SysEx header (omit F0/F7; MPC's SendMIDISysex adds them)
local SYSEX_HDR        = string.char(0x00, 0x20, 0x29, 0x02, 0x0A, 0x01);
local SYSEX_KNOB_LAYOUT = SYSEX_HDR .. string.char(0x01, 0x01);

-- Clip states (MPC OS 3.10.1)
local S = {
  NoSlot = 0, Empty = 1, Ready = 2,
  WillPlay = 3, Playing = 4, WillStopPlaying = 5,
  WillRecord = 6, Recording = 7, WillStopRecording = 8,
  WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11,
};

-- Novation 128-color palette indices for fixed UI states
local P = {
  off       = 0,
  dimWhite  = 1,
  grey      = 2,
  white     = 3,
  lightRed  = 4,
  red       = 5,
  dimRed    = 7,
  orange    = 9,
  dimOrange = 11,
  yellow    = 13,
  dimYellow = 15,
  green     = 21,
  dimGreen  = 23,
  cyan      = 37,
  dimCyan   = 39,
  blue      = 45,
  dimBlue   = 47,
  purple    = 49,
  magenta   = 53,
};

-- MPC's 27 track/clip colours -> Novation/Ableton 128-colour palette index
local mpcColourPalette = {
  [0xFFFFFF] = 2,  [0x00FF00] = 87, [0xFF0000] = 5,  [0xFF6D17] = 96, [0xFF4400] = 60,
  [0xFF8800] = 84, [0xECEC24] = 12, [0xFFD500] = 13, [0xE6FF00] = 109, [0xA2FF00] = 73,
  [0x55FF00] = 75, [0x11FF00] = 88, [0x00FF33] = 29, [0x00FF80] = 33, [0x00FFC4] = 32,
  [0x00F7FF] = 90, [0x00AAFF] = 78, [0x0066FF] = 91, [0xA2A9AD] = 3,  [0x0022FF] = 41,
  [0x5200FF] = 45, [0x6F00FF] = 49, [0xB200FF] = 48, [0xFF00FF] = 53, [0xFF00BB] = 56,
  [0xFF0077] = 57, [0x29B574] = 77,
};

-- Novation 128-colour palette RGB table for nearest-colour fallback
local paletteRGB = { [0] =
  0x000000, 0x1E1E1E, 0x7F7F7F, 0xFFFFFF, 0xFF4C4C, 0xFF0000, 0x590000, 0x190000,
  0xFFBD6C, 0xFF5400, 0x591D00, 0x271B00, 0xFFFF4C, 0xFFFF00, 0x595900, 0x191900,
  0x88FF4C, 0x54FF00, 0x1D5900, 0x142B00, 0x4CFF4C, 0x00FF00, 0x005900, 0x001900,
  0x4CFF5E, 0x00FF19, 0x00590D, 0x001902, 0x4CFF88, 0x00FF55, 0x00591D, 0x001F12,
  0x4CFFB7, 0x00FF99, 0x005935, 0x001912, 0x4CC3FF, 0x00A9FF, 0x004152, 0x001019,
  0x4C88FF, 0x0055FF, 0x001D59, 0x000819, 0x4C4CFF, 0x0000FF, 0x000059, 0x000019,
  0x874CFF, 0x5400FF, 0x190064, 0x0F0030, 0xFF4CFF, 0xFF00FF, 0x590059, 0x190019,
  0xFF4C87, 0xFF0054, 0x59001D, 0x220013, 0xFF1500, 0x993500, 0x795100, 0x436400,
  0x033900, 0x005735, 0x00547F, 0x0000FF, 0x00454F, 0x2500CC, 0x7F7F7F, 0x202020,
  0xFF0000, 0xBDFF2D, 0xAFED06, 0x64FF09, 0x108B00, 0x00FF87, 0x00A9FF, 0x002AFF,
  0x3F00FF, 0x7A00FF, 0xB21A7D, 0x402100, 0xFF4A00, 0x88E106, 0x72FF15, 0x00FF00,
  0x3BFF26, 0x59FF71, 0x38FFCC, 0x5B8AFF, 0x3151C6, 0x877FE9, 0xD31DFF, 0xFF005D,
  0xFF7F00, 0xB9B000, 0x90FF00, 0x835D07, 0x392B00, 0x144C10, 0x0D5038, 0x15152A,
  0x16205A, 0x693C1C, 0xA8000A, 0xDE513D, 0xD86A1C, 0xFFE126, 0x9EE12F, 0x67B50F,
  0x1E1E30, 0xDCFF6B, 0x80FFBD, 0x9A99FF, 0x8E66FF, 0x404040, 0x757575, 0xE0FFFF,
  0xA00000, 0x350000, 0x1AD000, 0x074200, 0xB9B000, 0x3F3100, 0xB35F00, 0x4B1502,
};

-----------------------------------------------------------------------------------------------
-- State & caches
-----------------------------------------------------------------------------------------------

local loaded = false;
local hasClipWorkflow = false;
local settled = false;
local shiftHeld = false;
local qlinkBank = 0;           -- 0 = Q-Links 1-8 (indices 0-7), 1 = Q-Links 9-16 (indices 8-15)
local faderBtnMode = 0;        -- 0 = Mute/Solo, 1 = Rec Arm/Stop Clips

local SETTLE_DELAY_MS = 800;
local TICK_INTERVAL_MS = 50;   -- 20 Hz for smooth tempo-locked pulsing & accurate beat blinking
local DIAL_SYNC_TICKS = 3;     -- sync Q-Link dials every 150ms
local FADER_HOLD_MS = 350;     -- hold faded color briefly while dragging selected track fader

local currentBpm = 120.0;
local freeBeatPhase = 0.0;     -- continuous beat counter when stopped (or if GetPosition unavailable)
local lastTickMs = nil;
local faderHoldUntilMs = 0;
local dialTickCount = 0;

local blinkWhite = false;      -- beat-locked toggle: true on beat (0..0.5), false on off-beat (0.5..1.0)
local fastBlinkOn = false;     -- 16th-note beat-locked toggle for stopping states
local pulseLevel = 1.0;        -- smooth 0.25..1.0 cosine wave peaking on each beat

local nearestCache = {};
local padLedCache = {};        -- note -> "ch:vel"
local ccLedCache = {};         -- cc -> color
local dialCache = {};          -- col -> pos (0-127)
local textCache = {};          -- "col:row" -> string
local colorCache = {};         -- "col:vPos" -> color
local highlightCache = {};     -- col -> 0|1
local rgbLedCache = {};        -- ledId -> "beh:r:g:b[:r2:g2:b2]"

local mixerListened = {};
local MIX_KEY = deviceName .. "/mix";
local failuresLogged = {};

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

local function log(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

local function report(label, ok, ...)
  if not ok and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring((...)));
  end
  return ok, ...;
end

local function try(label, fn)
  return report(label, pcall(fn));
end

local function clearCaches()
  padLedCache = {};
  ccLedCache = {};
  dialCache = {};
  textCache = {};
  colorCache = {};
  highlightCache = {};
  rgbLedCache = {};
end

local function clamp(val, lo, hi)
  if val < lo then return lo; end
  if val > hi then return hi; end
  return val;
end

-- Sanitize to printable 7-bit ASCII, max 9 characters for SL MkIII TFT cells
local function sanitizeText(str, maxLen)
  if str == nil then return ""; end
  str = tostring(str);
  maxLen = maxLen or 9;

  -- Common UTF-8 replacements
  str = str:gsub("\226\128\147", "-");
  str = str:gsub("\226\128\148", "-");
  str = str:gsub("\226\128\153", "'");
  str = str:gsub("\226\128\156", '"');
  str = str:gsub("\226\128\157", '"');
  str = str:gsub("\226\128\166", "...");
  str = str:gsub("\194\176", "d");  -- degree sign

  local out = {};
  for i = 1, #str do
    if #out >= maxLen then break; end
    local b = str:byte(i);
    if b and b >= 0x20 and b <= 0x7E then
      out[#out + 1] = string.char(b);
    elseif b and b < 0x20 then
      out[#out + 1] = " ";
    end
  end
  return table.concat(out);
end

local function nearestPalette(rgb)
  if nearestCache[rgb] then return nearestCache[rgb]; end
  local r, g, b = (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF;
  local top = math.max(r, g, b);
  if top == 0 then return P.white; end
  r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
  local best, bestDist = P.white, nil;
  for idx = 1, 127 do
    local p = paletteRGB[idx];
    local pr, pg, pb = (p >> 16) & 0xFF, (p >> 8) & 0xFF, p & 0xFF;
    if math.max(pr, pg, pb) >= 0x50 then
      local d = 2 * (r - pr) ^ 2 + 4 * (g - pg) ^ 2 + 3 * (b - pb) ^ 2;
      if bestDist == nil or d < bestDist then best, bestDist = idx, d; end
    end
  end
  nearestCache[rgb] = best;
  return best;
end

local function argbToPalette(argb, fallback)
  local rgb = (argb or 0) & 0xFFFFFF;
  if rgb == 0 then return fallback or P.white; end
  return mpcColourPalette[rgb] or nearestPalette(rgb);
end

local function argbToRGB7(argb, scale)
  local rgb = (argb or 0) & 0xFFFFFF;
  if rgb == 0 then rgb = 0xFFFFFF; end
  local r8 = (rgb >> 16) & 0xFF;
  local g8 = (rgb >> 8) & 0xFF;
  local b8 = rgb & 0xFF;
  local top = math.max(r8, g8, b8);
  if top == 0 then r8, g8, b8, top = 255, 255, 255, 255; end
  scale = clamp(scale or 1.0, 0.0, 1.0);
  local factor = (127.0 / top) * scale;
  local r = math.floor(r8 * factor + 0.5);
  local g = math.floor(g8 * factor + 0.5);
  local b = math.floor(b8 * factor + 0.5);
  return clamp(r, 0, 127), clamp(g, 0, 127), clamp(b, 0, 127);
end

-----------------------------------------------------------------------------------------------
-- SL MkIII MIDI & SysEx output helpers (cached)
-----------------------------------------------------------------------------------------------

local function sendSysex(payload)
  slMkIII.midiOut.SendMIDISysex(payload, controlPortIndex);
end

local function sendInControlMode(enable)
  slMkIII.midiOut.SendMIDINoteOn(CH_INCONTROL, NOTE_INCONTROL, enable and 127 or 0, controlPortIndex);
end

local function sendKnobLayout()
  sendSysex(SYSEX_KNOB_LAYOUT);
end

local function sendNotification(line1, line2)
  local l1 = sanitizeText(line1, 18);
  local l2 = sanitizeText(line2, 18);
  sendSysex(SYSEX_HDR .. string.char(0x04) .. l1 .. string.char(0x00) .. l2 .. string.char(0x00));
end

local function setScreenText(col, row, text)
  local clean = sanitizeText(text, 9);
  local key = col .. ":" .. row;
  if textCache[key] == clean then return; end
  textCache[key] = clean;
  sendSysex(SYSEX_HDR .. string.char(0x02, col, 0x01, row) .. clean .. string.char(0x00));
end

local function setScreenColor(col, vPos, color)
  color = clamp(math.floor(color or 0), 0, 127);
  local key = col .. ":" .. vPos;
  if colorCache[key] == color then return; end
  colorCache[key] = color;
  sendSysex(SYSEX_HDR .. string.char(0x02, col, 0x02, vPos, color));
end

local function setBottomHighlight(col, on)
  local val = on and 1 or 0;
  if highlightCache[col] == val then return; end
  highlightCache[col] = val;
  sendSysex(SYSEX_HDR .. string.char(0x02, col, 0x03, 0x01, val));
end

local function setKnobDial(col, pos)
  pos = clamp(math.floor(pos or 0), 0, 127);
  if dialCache[col] == pos then return; end
  dialCache[col] = pos;
  slMkIII.midiOut.SendMIDICC(CH_INCONTROL, KNOB_CC_BASE + col, pos, controlPortIndex);
end

local function setRgbLed(ledId, behavior, r, g, b, r2, g2, b2)
  r = clamp(r or 0, 0, 127);
  g = clamp(g or 0, 0, 127);
  b = clamp(b or 0, 0, 127);
  behavior = behavior or LED_SOLID;
  if behavior == LED_FLASH then
    r2 = clamp(r2 or 0, 0, 127);
    g2 = clamp(g2 or 0, 0, 127);
    b2 = clamp(b2 or 0, 0, 127);
    local key = behavior .. ":" .. r .. ":" .. g .. ":" .. b .. ":" .. r2 .. ":" .. g2 .. ":" .. b2;
    if rgbLedCache[ledId] == key then return; end
    rgbLedCache[ledId] = key;
    -- SL MkIII flashes between the previously set solid color (0x01) and the flash color (0x02)
    sendSysex(SYSEX_HDR .. string.char(0x03, ledId, LED_SOLID, r, g, b));
    sendSysex(SYSEX_HDR .. string.char(0x03, ledId, LED_FLASH, r2, g2, b2));
  else
    local key = behavior .. ":" .. r .. ":" .. g .. ":" .. b;
    if rgbLedCache[ledId] == key then return; end
    rgbLedCache[ledId] = key;
    sendSysex(SYSEX_HDR .. string.char(0x03, ledId, behavior, r, g, b));
  end
end

local function setFaderLedRGB(col, r, g, b)
  setRgbLed(FADER_LED_BASE + col, LED_SOLID, r, g, b);
end

local function setSoftBtnLedRGB(col, behavior, r, g, b, r2, g2, b2)
  setRgbLed(SOFT_BTN_LED_BASE + col, behavior, r, g, b, r2, g2, b2);
end

local function setButtonLed(cc, color)
  color = clamp(math.floor(color or 0), 0, 127);
  if ccLedCache[cc] == color then return; end
  ccLedCache[cc] = color;
  slMkIII.midiOut.SendMIDICC(CH_INCONTROL, cc, color, controlPortIndex);
end

local function padLedId(col, row)
  return (row == 0 and PAD_LED_ROW0_BASE or PAD_LED_ROW1_BASE) + col;
end

local function setPadRgb(col, r, g, b, row)
  setRgbLed(padLedId(col, row), LED_SOLID, r, g, b);
end

local function getTimerNow()
  local ok, now = pcall(function() return slMkIII.timer.Now(); end);
  if ok and type(now) == "number" then return now; end
  return nil;
end

local function readProjectBpm()
  local ok, bpm = pcall(function() return mpc.project.BPM.value; end);
  if ok and type(bpm) == "number" and bpm >= 20 and bpm <= 300 then
    currentBpm = bpm;
  end
  return currentBpm;
end

local function advanceBeatClock()
  local now = getTimerNow();
  local dtMs = TICK_INTERVAL_MS;
  if now ~= nil then
    if lastTickMs ~= nil and now >= lastTickMs and (now - lastTickMs) < 2000 then
      dtMs = now - lastTickMs;
    end
    lastTickMs = now;
  end

  local bpm = readProjectBpm();
  freeBeatPhase = freeBeatPhase + (dtMs * bpm / 60000.0);

  local beat = freeBeatPhase;
  local okPlay, playing = pcall(function() return mpc.sequencer.Playing.value; end);
  if okPlay and playing then
    local okPos, pulses = pcall(function() return mpc.sequencer.GetPosition(); end);
    if okPos and type(pulses) == "number" and pulses >= 0 then
      beat = pulses / MPC_PPQN;
      freeBeatPhase = beat;
    end
  end

  local frac = beat % 1.0;
  local newBlink = (frac < 0.5);
  local newFastBlink = ((beat * 2.0) % 1.0) < 0.5;
  -- Quantize pulse to 16 steps (0.25..1.0) so cache stays clean while looking silky smooth
  local rawPulse = 0.25 + 0.75 * 0.5 * (1.0 + math.cos(2.0 * math.pi * frac));
  local newPulse = math.floor(rawPulse * 16.0 + 0.5) / 16.0;

  local blinkChanged = (newBlink ~= blinkWhite);
  local fastChanged = (newFastBlink ~= fastBlinkOn);
  local pulseChanged = (newPulse ~= pulseLevel);

  blinkWhite = newBlink;
  fastBlinkOn = newFastBlink;
  pulseLevel = newPulse;

  return blinkChanged, fastChanged, pulseChanged, now;
end

-----------------------------------------------------------------------------------------------
-- MPC helpers
-----------------------------------------------------------------------------------------------

local function aperture() return slMkIII.clipMatrixAperture; end

local function padNote(col, row)
  return (row == 0 and PAD_ROW0_BASE or PAD_ROW1_BASE) + col;
end

local function padPosition(note)
  if note >= PAD_ROW0_BASE and note < PAD_ROW0_BASE + COLS then
    return note - PAD_ROW0_BASE, 0;
  elseif note >= PAD_ROW1_BASE and note < PAD_ROW1_BASE + COLS then
    return note - PAD_ROW1_BASE, 1;
  end
  return nil, nil;
end

local function clipSlot(col, row)
  return aperture().clipProperties[col][row];
end

local function normalTrackCount()
  local ok, count = try("normalTracks.Count", function() return mpc.tracks.normalTracks.Count.value; end);
  return (ok and count) or 0;
end

local function windowTrack(col)
  if not hasClipWorkflow then
    if col >= normalTrackCount() then return nil, nil; end
    return col, mpc.tracks.normalTracks[col];
  end
  local ok, global = try("ToGlobalColumn", function() return aperture().ToGlobalColumn(col); end);
  if not ok or global == nil or global < 0 or global >= normalTrackCount() then return nil, nil; end
  return global, mpc.tracks.normalTracks[global];
end

local function currentTrackColumn()
  local ok, idx = try("currentTrack.Index", function() return mpc.tracks.currentTrack.Index.value; end);
  if not ok or idx == nil or idx >= normalTrackCount() then return nil; end
  if not hasClipWorkflow then
    return (idx >= 0 and idx < COLS) and idx or nil;
  end
  local ok2, col = try("ToLocalColumn", function() return aperture().ToLocalColumn(idx); end);
  if ok2 and col ~= nil and col >= 0 and col < COLS then return col; end
  return nil;
end

local function trackFlag(track, name)
  if not track then return false; end
  local ok, v = pcall(function() return track[name].value; end);
  if not ok or v == nil or v == false or v == 0 then return false; end
  return true;
end

local function setTrackFlag(track, name, val)
  if not track then return; end
  try("set track." .. name, function()
    track[name].value = val;
  end);
end

local function columnHasActiveClip(col)
  if not hasClipWorkflow then return false; end
  for row = 0, ROWS - 1 do
    local ok, s = pcall(function() return clipSlot(col, row).State.value; end);
    if ok and s and s >= S.WillPlay then return true; end
  end
  return false;
end

local function numQLinks()
  local ok, n = try("qlinks.GetNumQLinks", function() return mpc.controlSurface.qlinks.GetNumQLinks(); end);
  return (ok and n) or 16;
end

local function qlinkAt(qIdx)
  if qIdx < 0 or qIdx >= numQLinks() then return nil; end
  return mpc.controlSurface.qlinks[qIdx];
end

local function currentTrackPaletteColor()
  local ok, argb = pcall(function() return mpc.tracks.currentTrack.Colour.value; end);
  if not ok then return P.cyan; end
  return argbToPalette(argb, P.cyan);
end

-----------------------------------------------------------------------------------------------
-- Screen, Q-Link, Fader, Pad & Button painters
-----------------------------------------------------------------------------------------------

local function qlinkIndexForColumn(col)
  local qIdx = qlinkBank * COLS + col;
  if qIdx < 0 or qIdx >= numQLinks() then return nil; end
  return qIdx;
end

local function updateQLinkColumn(col)
  local qIdx = qlinkIndexForColumn(col);
  local q = (qIdx ~= nil) and qlinkAt(qIdx) or nil;
  if not q then
    setScreenText(col, 0, "");
    setScreenText(col, 1, "");
    setScreenColor(col, 0, P.off);
    setScreenColor(col, 1, P.off);
    setKnobDial(col, 0);
    return;
  end

  local okName, name = pcall(function() return q.TargetName.value; end);
  local okVal, valStr = pcall(function() return q.ValueString.value; end);
  local okPos, pos = pcall(function() return q.GetPosition(); end);

  name = (okName and name) or "";
  valStr = (okVal and valStr) or "";
  pos = (okPos and pos) or 0;

  if name == "" then
    setScreenText(col, 0, "QL " .. tostring(qIdx + 1));
    setScreenText(col, 1, "---");
    setScreenColor(col, 0, P.dimWhite);
    setScreenColor(col, 1, P.off);
    setKnobDial(col, 0);
  else
    setScreenText(col, 0, name);
    setScreenText(col, 1, valStr);
    setScreenColor(col, 0, currentTrackPaletteColor());
    setScreenColor(col, 1, P.white);
    setKnobDial(col, pos);
  end
end

local function updateAllQLinks()
  for col = 0, COLS - 1 do
    updateQLinkColumn(col);
  end
end

local function syncQLinkDials()
  for col = 0, COLS - 1 do
    local qIdx = qlinkIndexForColumn(col);
    local q = (qIdx ~= nil) and qlinkAt(qIdx) or nil;
    if q then
      local okName, name = pcall(function() return q.TargetName.value; end);
      if okName and name ~= "" then
        local okPos, pos = pcall(function() return q.GetPosition(); end);
        if okPos and pos ~= nil then
          setKnobDial(col, pos);
        end
      end
    end
  end
end

local function updateFifthScreen()
  local okName, tName = pcall(function() return mpc.tracks.currentTrack.Name.value; end);
  local okIdx, tIdx = pcall(function() return mpc.tracks.currentTrack.Index.value; end);
  local okCol, tArgb = pcall(function() return mpc.tracks.currentTrack.Colour.value; end);

  local trackLabel = (okName and tName and tName ~= "") and tName or "Track";
  if okIdx and tIdx ~= nil then
    trackLabel = tostring(tIdx + 1) .. ":" .. trackLabel;
  end

  local bankLabel = (qlinkBank == 0) and "QL 1-8" or "QL 9-16";
  local modeLabel = (faderBtnMode == 0) and "MUTE/SOLO" or "ARM /STOP";

  local tColor = okCol and argbToPalette(tArgb, P.cyan) or P.cyan;
  local bankColor = (qlinkBank == 0) and P.cyan or P.orange;
  local modeColor = (faderBtnMode == 0) and P.orange or P.red;

  local okMet, metro = pcall(function() return mpc.sequencer.MetronomeEnabled.value; end);
  local metOn = (okMet and metro == true);

  setScreenText(8, 0, trackLabel);
  setScreenText(8, 1, bankLabel);
  setScreenText(8, 2, shiftHeld and "SHIFT" or (metOn and "METRO ON" or "MPC 3.10"));
  setScreenText(8, 3, modeLabel);

  setScreenColor(8, 0, tColor);
  setScreenColor(8, 1, bankColor);
  setScreenColor(8, 2, modeColor);
  setBottomHighlight(8, shiftHeld);

  -- Display Up/Down LEDs
  setButtonLed(CC_DISPLAY_UP,   qlinkBank > 0 and P.white or P.dimWhite);
  setButtonLed(CC_DISPLAY_DOWN, qlinkBank < QLINK_BANK_MAX and P.white or P.dimWhite);

  -- Buttons Up/Down LEDs (fader button layer)
  setButtonLed(CC_BUTTONS_UP,   faderBtnMode == 0 and P.orange or P.dimWhite);
  setButtonLed(CC_BUTTONS_DOWN, faderBtnMode == 1 and P.red    or P.dimWhite);
end

local function updateTrackColumnUI(col)
  local globalIdx, track = windowTrack(col);
  local curCol = currentTrackColumn();

  local now = getTimerNow();
  local holdingFader = (now ~= nil and now < faderHoldUntilMs);
  local isSelected = (track ~= nil and col == curCol);

  -- 1) Fader RGB LED & 16 Fader buttons always reflect the track in this column
  local r, g, b = 0, 0, 0;
  local name, tColor = "", P.off;
  if not track then
    setFaderLedRGB(col, 0, 0, 0);
    setButtonLed(FADER_BTN1_BASE + col, P.off);
    setButtonLed(FADER_BTN2_BASE + col, P.off);
  else
    local okName, trkName = pcall(function() return track.Name.value; end);
    local okCol, argb     = pcall(function() return track.Colour.value; end);
    local okVol, vol      = pcall(function() return track.Volume.value; end);

    name = (okName and trkName and trkName ~= "") and trkName or ("Trk " .. tostring((globalIdx or col) + 1));
    argb = (okCol and argb) or 0xFFFFFF;
    vol  = clamp((okVol and vol) or 0.0, 0.0, 1.0);
    tColor = argbToPalette(argb, P.white);

    local muted = trackFlag(track, "Mute");
    local scale = muted and (vol * 0.12) or (0.06 + vol * 0.94);
    if vol <= 0.001 then scale = 0.0; end
    r, g, b = argbToRGB7(argb, scale);

    if isSelected and blinkWhite and not holdingFader then
      setFaderLedRGB(col, 127, 127, 127);
    else
      setFaderLedRGB(col, r, g, b);
    end

    if faderBtnMode == 0 then
      local soloed = trackFlag(track, "Solo");
      setButtonLed(FADER_BTN1_BASE + col, muted  and P.orange or P.dimWhite);
      setButtonLed(FADER_BTN2_BASE + col, soloed and P.blue   or P.dimWhite);
    else
      local armed = trackFlag(track, "RecArm");
      local active = columnHasActiveClip(col);
      setButtonLed(FADER_BTN1_BASE + col, armed  and P.red   or P.dimWhite);
      setButtonLed(FADER_BTN2_BASE + col, active and P.green or P.dimWhite);
    end
  end

  -- 2) Screen row 3 (bottom row) & 8 Screen Soft Buttons:
  --    While Shift is held -> MPC screen / Undo / Redo shortcut layer (all 8 dim white).
  --    Normally            -> Track names & volume-faded track RGB colors (selected blinks white).
  if shiftHeld then
    setScreenText(col, 3, SHIFT_SOFT_LABELS[col] or "");
    setScreenColor(col, 2, P.grey);
    setBottomHighlight(col, false);
    setSoftBtnLedRGB(col, LED_SOLID, 28, 28, 28);
  else
    if not track then
      setScreenText(col, 3, "");
      setScreenColor(col, 2, P.off);
      setBottomHighlight(col, false);
      setSoftBtnLedRGB(col, LED_SOLID, 0, 0, 0);
    else
      setScreenText(col, 3, name);
      setScreenColor(col, 2, tColor);
      setBottomHighlight(col, isSelected);
      if isSelected and blinkWhite and not holdingFader then
        setSoftBtnLedRGB(col, LED_SOLID, 127, 127, 127);
      else
        setSoftBtnLedRGB(col, LED_SOLID, r, g, b);
      end
    end
  end
end

local function updateAllTrackColumns()
  for col = 0, COLS - 1 do
    updateTrackColumnUI(col);
  end
  -- Track Left/Right and Grid/Options nav LEDs
  local okX, ox = pcall(function() return hasClipWorkflow and aperture().ToGlobalColumn(0) or 0; end);
  ox = (okX and ox) or 0;
  local count = normalTrackCount();
  local leftLed  = (ox > 0) and P.white or P.grey;
  local rightLed = (ox + COLS < count) and P.white or P.grey;
  setButtonLed(CC_TRACK_LEFT,  leftLed);
  setButtonLed(CC_TRACK_RIGHT, rightLed);
  setButtonLed(CC_GRID,        leftLed);
  setButtonLed(CC_OPTIONS,     rightLed);
end

local function clipStateToRgb(state, argb)
  if state == S.NoSlot or state == S.Empty then
    return 0, 0, 0;
  elseif state == S.Ready then
    return argbToRGB7(argb, 1.0);
  elseif state == S.WillPlay then
    if blinkWhite then return 0, 127, 0; else return 0, 0, 0; end
  elseif state == S.Playing then
    return 0, math.floor(127 * pulseLevel + 0.5), 0;
  elseif state == S.WillStopPlaying then
    if fastBlinkOn then return 0, 127, 0; else return 0, 0, 0; end
  elseif state == S.WillRecord then
    if blinkWhite then return 127, 0, 0; else return 0, 0, 0; end
  elseif state == S.Recording then
    return math.floor(127 * pulseLevel + 0.5), 0, 0;
  elseif state == S.WillStopRecording then
    if fastBlinkOn then return 127, 0, 0; else return 0, 0, 0; end
  elseif state == S.WillOverdub then
    if blinkWhite then return 127, 45, 0; else return 0, 0, 0; end
  elseif state == S.Overdubbing then
    return math.floor(127 * pulseLevel + 0.5), math.floor(45 * pulseLevel + 0.5), 0;
  elseif state == S.WillStopOverdubbing then
    if fastBlinkOn then return 127, 45, 0; else return 0, 0, 0; end
  end
  return 0, 0, 0;
end

local function updatePad(col, row)
  if not hasClipWorkflow then
    setPadRgb(col, 0, 0, 0, row);
    return;
  end
  local c = clipSlot(col, row);
  local r, g, b = clipStateToRgb(c.State.value, c.Colour.value);
  setPadRgb(col, r, g, b, row);
end

local function updateAnimatedPads()
  if not hasClipWorkflow then return; end
  for col = 0, COLS - 1 do
    for row = 0, ROWS - 1 do
      local c = clipSlot(col, row);
      local st = c.State.value;
      if st and st >= S.WillPlay then
        local r, g, b = clipStateToRgb(st, c.Colour.value);
        setPadRgb(col, r, g, b, row);
      end
    end
  end
end

local function updateSceneButton(row)
  local cc = (row == 0) and CC_SCENE_1 or CC_SCENE_2;
  if not hasClipWorkflow then
    setButtonLed(cc, P.off);
    return;
  end
  local ok, s = try("sceneProperties.State", function() return aperture().sceneProperties[row].State.value; end);
  local color = P.dimWhite;
  if ok and s then
    if s == S.Playing then color = P.green;
    elseif s == S.WillPlay then color = blinkWhite and P.green or P.off;
    elseif s == S.WillStopPlaying then color = fastBlinkOn and P.green or P.off;
    elseif s == S.Recording then color = P.red;
    elseif s == S.WillRecord then color = blinkWhite and P.red or P.off;
    elseif s == S.Overdubbing then color = P.orange;
    elseif s == S.WillOverdub then color = blinkWhite and P.orange or P.off;
    end
  end
  setButtonLed(cc, color);
end

local function updateSceneNavLeds()
  if not hasClipWorkflow then
    setButtonLed(CC_SCENE_UP, P.off);
    setButtonLed(CC_SCENE_DOWN, P.off);
    return;
  end
  local okY, oy = pcall(function() return aperture().ToGlobalRow(0); end);
  oy = (okY and oy) or 0;
  setButtonLed(CC_SCENE_UP, oy > 0 and P.white or P.dimWhite);
  setButtonLed(CC_SCENE_DOWN, P.white);
end

local function updateTransportLeds()
  local okPlay, playing = pcall(function() return mpc.sequencer.Playing.value; end);
  local okLoop, looping = pcall(function() return mpc.sequencer.Loop.value; end);
  local okRec,  recSt   = pcall(function() return mpc.sequencer.RecordState.value; end);
  local okOvd,  ovdSt   = pcall(function() return mpc.sequencer.OverdubState.value; end);
  local okMet,  metro   = pcall(function() return mpc.sequencer.MetronomeEnabled.value; end);

  setButtonLed(CC_REWIND, P.dimWhite);
  setButtonLed(CC_FF,     P.dimWhite);
  setButtonLed(CC_STOP,   (okPlay and playing) and P.white or P.dimWhite);
  setButtonLed(CC_PLAY,   (okPlay and playing) and P.green or P.dimGreen);

  if shiftHeld then
    setButtonLed(CC_LOOP, (okMet and metro) and P.cyan or P.dimWhite);
    local ovdColor = P.dimOrange;
    if okOvd and ovdSt == 2 then ovdColor = P.orange;
    elseif okOvd and ovdSt == 1 then ovdColor = P.yellow; end
    setButtonLed(CC_RECORD, ovdColor);
  else
    setButtonLed(CC_LOOP, (okLoop and looping) and P.cyan or P.dimCyan);
    local recColor = P.dimRed;
    if okRec and recSt == 2 then recColor = P.red;
    elseif okRec and recSt == 1 then recColor = P.lightRed;
    elseif okOvd and ovdSt == 2 then recColor = P.orange; end
    setButtonLed(CC_RECORD, recColor);
  end
end

local function refreshAll()
  updateAllQLinks();
  updateFifthScreen();
  updateAllTrackColumns();
  for col = 0, COLS - 1 do
    for row = 0, ROWS - 1 do
      updatePad(col, row);
    end
  end
  for row = 0, ROWS - 1 do
    updateSceneButton(row);
  end
  updateSceneNavLeds();
  updateTransportLeds();
end

local function repaintAll()
  clearCaches();
  sendKnobLayout();
  refreshAll();
end

local function clearHardware()
  clearCaches();
  for col = 0, COLS - 1 do
    setPadRgb(col, 0, 0, 0, 0);
    setPadRgb(col, 0, 0, 0, 1);
    setSoftBtnLedRGB(col, LED_SOLID, 0, 0, 0);
    setButtonLed(FADER_BTN1_BASE + col, P.off);
    setButtonLed(FADER_BTN2_BASE + col, P.off);
    setFaderLedRGB(col, 0, 0, 0);
    setKnobDial(col, 0);
  end
  for _, cc in ipairs({
    CC_DISPLAY_UP, CC_DISPLAY_DOWN, CC_SCENE_1, CC_SCENE_2,
    CC_SCENE_UP, CC_SCENE_DOWN, CC_BUTTONS_UP, CC_BUTTONS_DOWN,
    CC_GRID, CC_OPTIONS, CC_TRACK_LEFT, CC_TRACK_RIGHT,
    CC_REWIND, CC_FF, CC_STOP, CC_PLAY, CC_LOOP, CC_RECORD,
  }) do
    setButtonLed(cc, P.off);
  end
end

-----------------------------------------------------------------------------------------------
-- Mappings & Listeners
-----------------------------------------------------------------------------------------------

local surfaceNotes = { NOTE_INCONTROL };
for col = 0, COLS - 1 do
  surfaceNotes[#surfaceNotes + 1] = PAD_ROW0_BASE + col;
  surfaceNotes[#surfaceNotes + 1] = PAD_ROW1_BASE + col;
end

local surfaceCCs = {
  CC_DISPLAY_UP, CC_DISPLAY_DOWN,
  CC_SCENE_1, CC_SCENE_2, CC_SCENE_UP, CC_SCENE_DOWN,
  CC_BUTTONS_UP, CC_BUTTONS_DOWN,
  CC_GRID, CC_OPTIONS, CC_SHIFT,
  CC_TRACK_LEFT, CC_TRACK_RIGHT,
  CC_REWIND, CC_FF, CC_STOP, CC_PLAY, CC_LOOP, CC_RECORD,
};
for col = 0, COLS - 1 do
  surfaceCCs[#surfaceCCs + 1] = KNOB_CC_BASE + col;
  surfaceCCs[#surfaceCCs + 1] = FADER_CC_BASE + col;
  surfaceCCs[#surfaceCCs + 1] = SOFT_BTN_BASE + col;
  surfaceCCs[#surfaceCCs + 1] = FADER_BTN1_BASE + col;
  surfaceCCs[#surfaceCCs + 1] = FADER_BTN2_BASE + col;
end

local function updateQLinkKnobMappings(enable)
  local qlMap = slMkIII.mappings.controlSurface.qlinks;
  local maxQ = numQLinks();
  for col = 0, COLS - 1 do
    local cc = KNOB_CC_BASE + col;
    try("RemoveInfiniteCCToQLink", function() qlMap.RemoveInfiniteCCToQLink(CH_INCONTROL, cc); end);
    if enable then
      local qIdx = qlinkIndexForColumn(col);
      if qIdx ~= nil and qIdx < maxQ then
        try("AddInfiniteCCToQLink", function() qlMap.AddInfiniteCCToQLink(CH_INCONTROL, cc, qIdx); end);
      end
    end
  end
end

local function routeSurface(toScript)
  local script = slMkIII.mappings.script;
  for _, note in ipairs(surfaceNotes) do
    if toScript then script.AddNoteToScript(CH_INCONTROL, note);
    else script.RemoveNoteToScript(CH_INCONTROL, note); end
  end
  for _, cc in ipairs(surfaceCCs) do
    if toScript then script.AddCCToScript(CH_INCONTROL, cc);
    else script.RemoveCCToScript(CH_INCONTROL, cc); end
  end
  updateQLinkKnobMappings(toScript);
end

local function clearMixerListeners()
  for _, t in ipairs(mixerListened) do
    try("mix:stopListening", function()
      t.Mute:stopListening(MIX_KEY);
      t.Solo:stopListening(MIX_KEY);
      t.RecArm:stopListening(MIX_KEY);
      t.Volume:stopListening(MIX_KEY);
      t.Colour:stopListening(MIX_KEY);
      t.Name:stopListening(MIX_KEY);
    end);
  end
  mixerListened = {};
end

local function registerMixerListeners()
  clearMixerListeners();
  for col = 0, COLS - 1 do
    local _, t = windowTrack(col);
    if t then
      local c = col;
      local function onTrackChanged() updateTrackColumnUI(c); end
      if try("mix:listen", function()
        t.Mute:listen(onTrackChanged, MIX_KEY);
        t.Solo:listen(onTrackChanged, MIX_KEY);
        t.RecArm:listen(onTrackChanged, MIX_KEY);
        t.Volume:listen(onTrackChanged, MIX_KEY);
        t.Colour:listen(onTrackChanged, MIX_KEY);
        t.Name:listen(onTrackChanged, MIX_KEY);
      end) then
        mixerListened[#mixerListened + 1] = t;
      end
    end
  end
end

local function windowMoved()
  registerMixerListeners();
  updateAllTrackColumns();
  if hasClipWorkflow then
    for col = 0, COLS - 1 do
      for row = 0, ROWS - 1 do
        updatePad(col, row);
      end
    end
    for row = 0, ROWS - 1 do
      updateSceneButton(row);
    end
    updateSceneNavLeds();
  end
end

local function onCurrentTrackChanged()
  faderHoldUntilMs = 0;
  updateFifthScreen();
  updateAllTrackColumns();
  updateAllQLinks();
end

local function registerListeners()
  -- Q-Link listeners across all 16 Q-Links
  local maxQ = numQLinks();
  for qIdx = 0, maxQ - 1 do
    local q = qlinkAt(qIdx);
    if q then
      local idx = qIdx;
      local function onQLinkChanged()
        local col = idx - qlinkBank * COLS;
        if col >= 0 and col < COLS then
          updateQLinkColumn(col);
        end
      end
      try("qlink.TargetName:listen",  function() q.TargetName:listen(onQLinkChanged, deviceName); end);
      try("qlink.ValueString:listen", function() q.ValueString:listen(onQLinkChanged, deviceName); end);
    end
  end

  -- Current track listeners
  try("currentTrack.Index:listen",  function() mpc.tracks.currentTrack.Index:listen(onCurrentTrackChanged, deviceName); end);
  try("currentTrack.Name:listen",   function() mpc.tracks.currentTrack.Name:listen(onCurrentTrackChanged, deviceName); end);
  try("currentTrack.Colour:listen", function() mpc.tracks.currentTrack.Colour:listen(onCurrentTrackChanged, deviceName); end);
  try("normalTracks.Count:listen",  function() mpc.tracks.normalTracks.Count:listen(windowMoved, deviceName); end);

  -- Clip matrix listeners
  if hasClipWorkflow then
    for col = 0, COLS - 1 do
      for row = 0, ROWS - 1 do
        local c = clipSlot(col, row);
        local lCol, lRow = col, row;
        local function onClipChanged()
          updatePad(lCol, lRow);
          if faderBtnMode == 1 then updateTrackColumnUI(lCol); end
        end
        c.State:listen(onClipChanged, deviceName);
        c.Colour:listen(onClipChanged, deviceName);
      end
    end
    for row = 0, ROWS - 1 do
      local lRow = row;
      try("sceneProperties.State:listen", function()
        aperture().sceneProperties[lRow].State:listen(function() updateSceneButton(lRow); end, deviceName);
      end);
    end
    try("OriginX:listen", function() aperture().OriginX:listen(windowMoved, deviceName); end);
    try("OriginY:listen", function() aperture().OriginY:listen(windowMoved, deviceName); end);
  end

  -- Transport / sequencer / tempo listeners
  try("BPM:listen",              function() mpc.project.BPM:listen(function(bpm)
    if type(bpm) == "number" and bpm >= 20 and bpm <= 300 then currentBpm = bpm; end
  end, deviceName); end);
  try("Playing:listen",          function() mpc.sequencer.Playing:listen(updateTransportLeds, deviceName); end);
  try("Loop:listen",             function() mpc.sequencer.Loop:listen(updateTransportLeds, deviceName); end);
  try("RecordState:listen",      function() mpc.sequencer.RecordState:listen(updateTransportLeds, deviceName); end);
  try("OverdubState:listen",     function() mpc.sequencer.OverdubState:listen(updateTransportLeds, deviceName); end);
  try("MetronomeEnabled:listen", function() mpc.sequencer.MetronomeEnabled:listen(function()
    updateTransportLeds();
    updateFifthScreen();
  end, deviceName); end);
end

local function clearListeners()
  local maxQ = numQLinks();
  for qIdx = 0, maxQ - 1 do
    local q = qlinkAt(qIdx);
    if q then
      try("qlink.TargetName:stop",  function() q.TargetName:stopListening(deviceName); end);
      try("qlink.ValueString:stop", function() q.ValueString:stopListening(deviceName); end);
    end
  end

  try("currentTrack.Index:stop",  function() mpc.tracks.currentTrack.Index:stopListening(deviceName); end);
  try("currentTrack.Name:stop",   function() mpc.tracks.currentTrack.Name:stopListening(deviceName); end);
  try("currentTrack.Colour:stop", function() mpc.tracks.currentTrack.Colour:stopListening(deviceName); end);
  try("normalTracks.Count:stop",  function() mpc.tracks.normalTracks.Count:stopListening(deviceName); end);

  if hasClipWorkflow then
    for col = 0, COLS - 1 do
      for row = 0, ROWS - 1 do
        local c = clipSlot(col, row);
        c.State:stopListening(deviceName);
        c.Colour:stopListening(deviceName);
      end
    end
    for row = 0, ROWS - 1 do
      try("sceneProperties.State:stop", function() aperture().sceneProperties[row].State:stopListening(deviceName); end);
    end
    try("OriginX:stop", function() aperture().OriginX:stopListening(deviceName); end);
    try("OriginY:stop", function() aperture().OriginY:stopListening(deviceName); end);
  end

  try("BPM:stop",              function() mpc.project.BPM:stopListening(deviceName); end);
  try("Playing:stop",          function() mpc.sequencer.Playing:stopListening(deviceName); end);
  try("Loop:stop",             function() mpc.sequencer.Loop:stopListening(deviceName); end);
  try("RecordState:stop",      function() mpc.sequencer.RecordState:stopListening(deviceName); end);
  try("OverdubState:stop",     function() mpc.sequencer.OverdubState:stopListening(deviceName); end);
  try("MetronomeEnabled:stop", function() mpc.sequencer.MetronomeEnabled:stopListening(deviceName); end);
end

-----------------------------------------------------------------------------------------------
-- Actions
-----------------------------------------------------------------------------------------------

local function setQLinkBank(bank)
  bank = clamp(bank, 0, QLINK_BANK_MAX);
  if bank == qlinkBank then return; end
  qlinkBank = bank;
  updateQLinkKnobMappings(true);
  updateAllQLinks();
  updateFifthScreen();
  sendNotification("Q-Link Bank", bank == 0 and "Q-Links 1 - 8" or "Q-Links 9 - 16");
end

local function setFaderBtnMode(mode)
  mode = clamp(mode, 0, 1);
  if mode == faderBtnMode then return; end
  faderBtnMode = mode;
  updateAllTrackColumns();
  updateFifthScreen();
  sendNotification("Fader Buttons", mode == 0 and "Mute / Solo" or "Rec Arm / Stop");
end

local function moveTracks(dir, bank)
  if not hasClipWorkflow then return; end
  local a = aperture();
  if dir < 0 then
    if bank then try("BankLeft", function() a.BankLeft(); end);
    else a.MoveLeft(1); end
  elseif dir > 0 then
    if bank then try("BankRight", function() a.BankRight(); end);
    else a.MoveRight(1); end
  end
  windowMoved();
end

local function moveScenes(dir, bank)
  if not hasClipWorkflow then return; end
  local a = aperture();
  if dir < 0 then
    if bank then try("BankUp", function() a.BankUp(); end);
    else a.MoveUp(1); end
  elseif dir > 0 then
    if bank then try("BankDown", function() a.BankDown(); end);
    else a.MoveDown(1); end
  end
  windowMoved();
end

local function handlePadPress(col, row)
  if not hasClipWorkflow then return; end
  local a = aperture();
  a.SelectClip(col, row);
  if not shiftHeld then
    a.TriggerClip(col, row);
  end
end

local function handleFader(col, value)
  local _, track = windowTrack(col);
  if not track then return; end
  if col == currentTrackColumn() then
    -- Show live faded color while dragging the selected track's fader, then resume beat blink
    local now = getTimerNow();
    if now ~= nil then faderHoldUntilMs = now + FADER_HOLD_MS; end
  end
  try("track.Volume", function() track.Volume.value = value / 127.0; end);
end

local function pressMpcButton(buttonName)
  if not buttonName then return false; end
  return try("press." .. buttonName, function()
    local cs = mpc.controlSurface;
    if cs and cs[buttonName] and cs[buttonName].Press then
      cs[buttonName].Press();
    else
      error("button not found: " .. tostring(buttonName));
    end
  end);
end

local function handleShiftSoftButton(col)
  if col == 0 then
    try("mode.Main", function() mpc.engineMode.RequestModeChange("Main Mode"); end);
  elseif col == 1 then
    pressMpcButton("trackMixer");
  elseif col == 2 then
    try("mode.ClipMatrix", function() mpc.engineMode.RequestModeChange("Clip Matrix"); end);
  elseif col == 3 then
    try("mode.ClipEditor", function() mpc.engineMode.RequestModeChange("Clip Editor"); end);
  elseif col == 4 then
    pressMpcButton("programEdit");
  elseif col == 5 then
    pressMpcButton("sounds");
  elseif col == 6 then
    try("Undo", function() mpc.commandManager.Undo(); end);
  elseif col == 7 then
    try("Redo", function() mpc.commandManager.Redo(); end);
  end
end

local function handleSoftButton(col)
  if shiftHeld then
    handleShiftSoftButton(col);
    return;
  end
  local globalIdx, track = windowTrack(col);
  if not track then return; end
  if hasClipWorkflow then
    try("SelectTrack", function() aperture().SelectTrack(col); end);
  else
    try("clipMatrix.SelectTrack", function() mpc.clipMatrix.SelectTrack(globalIdx); end);
  end
end

local function handleFaderButton1(col)
  local _, track = windowTrack(col);
  if not track then return; end
  if faderBtnMode == 0 then
    setTrackFlag(track, "Mute", not trackFlag(track, "Mute"));
  else
    setTrackFlag(track, "RecArm", not trackFlag(track, "RecArm"));
  end
  updateTrackColumnUI(col);
end

local function handleFaderButton2(col)
  local _, track = windowTrack(col);
  if not track then return; end
  if faderBtnMode == 0 then
    setTrackFlag(track, "Solo", not trackFlag(track, "Solo"));
  else
    if hasClipWorkflow then
      try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);
    end
  end
  updateTrackColumnUI(col);
end

local function handleTransport(cc)
  if cc == CC_REWIND then
    try("Rewind", function()
      if shiftHeld then mpc.sequencer.StepBack(); else mpc.sequencer.BarBack(); end
    end);
  elseif cc == CC_FF then
    try("FF", function()
      if shiftHeld then mpc.sequencer.StepForward(); else mpc.sequencer.BarForward(); end
    end);
  elseif cc == CC_STOP then
    if shiftHeld and hasClipWorkflow then
      try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
    else
      try("Stop", function() mpc.sequencer.Stop(); end);
    end
  elseif cc == CC_PLAY then
    try("Play", function()
      if shiftHeld then mpc.sequencer.TogglePlay(); else mpc.sequencer.TogglePlayStart(); end
    end);
  elseif cc == CC_LOOP then
    if shiftHeld then
      try("Metronome", function()
        local nextVal = not mpc.sequencer.MetronomeEnabled.value;
        mpc.sequencer.MetronomeEnabled.value = nextVal;
        sendNotification("Metronome", nextVal and "ON" or "OFF");
      end);
      updateFifthScreen();
    else
      try("Loop", function() mpc.sequencer.Loop.value = not mpc.sequencer.Loop.value; end);
    end
  elseif cc == CC_RECORD then
    if shiftHeld then
      pressMpcButton("recordToArrange");
      sendNotification("Record", "Record to Arrange");
    else
      try("Record", function() mpc.sequencer.Record(); end);
    end
  end
  updateTransportLeds();
end

-----------------------------------------------------------------------------------------------
-- MPC entry points (called from C++)
-----------------------------------------------------------------------------------------------

function slMkIII.HandleMIDINoteOn(channel, note, velocity)
  if channel ~= CH_INCONTROL then return; end

  -- SL MkIII notifies us when InControl mode is toggled on the hardware
  if note == NOTE_INCONTROL then
    if velocity > 0 then
      log("InControl mode entered; repainting surface");
      repaintAll();
    end
    return;
  end

  if velocity == 0 then return; end
  local col, row = padPosition(note);
  if col ~= nil then
    handlePadPress(col, row);
  end
end

function slMkIII.HandleMIDINoteOff(channel, note, velocity)
end

function slMkIII.HandleMIDICC(channel, cc, value)
  if channel ~= CH_INCONTROL then return; end

  -- Shift button (momentary)
  if cc == CC_SHIFT then
    shiftHeld = (value > 0);
    try("SetQLinkFineAdjust", function()
      slMkIII.mappings.controlSurface.qlinks.SetQLinkFineAdjust(shiftHeld);
    end);
    updateFifthScreen();
    updateAllTrackColumns();
    updateTransportLeds();
    return;
  end

  -- 8 Rotary Knobs: AddInfiniteCCToQLink handles the Q-Link twist natively;
  -- here we immediately refresh that column's dial arc and text.
  if cc >= KNOB_CC_BASE and cc < KNOB_CC_BASE + COLS then
    updateQLinkColumn(cc - KNOB_CC_BASE);
    return;
  end

  -- 8 Faders (continuous 0-127)
  if cc >= FADER_CC_BASE and cc < FADER_CC_BASE + COLS then
    handleFader(cc - FADER_CC_BASE, value);
    return;
  end

  -- All remaining CCs are buttons: act on press (value > 0)
  if value == 0 then return; end

  if cc >= SOFT_BTN_BASE and cc < SOFT_BTN_BASE + COLS then
    handleSoftButton(cc - SOFT_BTN_BASE);
  elseif cc >= FADER_BTN1_BASE and cc < FADER_BTN1_BASE + COLS then
    handleFaderButton1(cc - FADER_BTN1_BASE);
  elseif cc >= FADER_BTN2_BASE and cc < FADER_BTN2_BASE + COLS then
    handleFaderButton2(cc - FADER_BTN2_BASE);
  elseif cc == CC_DISPLAY_UP then
    setQLinkBank(qlinkBank - 1);
  elseif cc == CC_DISPLAY_DOWN then
    setQLinkBank(qlinkBank + 1);
  elseif cc == CC_BUTTONS_UP then
    setFaderBtnMode(0);
  elseif cc == CC_BUTTONS_DOWN then
    setFaderBtnMode(1);
  elseif cc == CC_TRACK_LEFT or cc == CC_GRID then
    moveTracks(-1, shiftHeld);
  elseif cc == CC_TRACK_RIGHT or cc == CC_OPTIONS then
    moveTracks(1, shiftHeld);
  elseif cc == CC_SCENE_1 then
    if hasClipWorkflow then try("TriggerRow 0", function() aperture().TriggerRow(0); end); end
  elseif cc == CC_SCENE_2 then
    if hasClipWorkflow then
      if shiftHeld then
        try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
      else
        try("TriggerRow 1", function() aperture().TriggerRow(1); end);
      end
    end
  elseif cc == CC_SCENE_UP then
    moveScenes(-1, shiftHeld);
  elseif cc == CC_SCENE_DOWN then
    moveScenes(1, shiftHeld);
  elseif cc >= CC_REWIND and cc <= CC_RECORD then
    handleTransport(cc);
  end
end

function slMkIII.HandleTimer()
  if not settled then
    settled = true;
    lastTickMs = getTimerNow();
    readProjectBpm();
    sendInControlMode(true);
    repaintAll();
    sendNotification("MPC Live III", hasClipWorkflow and "SL MkIII Ready" or "Q-Links + Mix");
    try("timer.Start tick", function() slMkIII.timer.Start(TICK_INTERVAL_MS); end);
    return;
  end

  -- Advance MPC tempo-synced beat clock (locked to sequencer playhead when playing)
  local blinkChanged, fastChanged, pulseChanged, now = advanceBeatClock();

  -- Update selected track select button + fader LED on beat toggle (or right after fader drag ends)
  local curCol = currentTrackColumn();
  if curCol ~= nil and (blinkChanged or (faderHoldUntilMs > 0 and now ~= nil and now >= faderHoldUntilMs)) then
    if faderHoldUntilMs > 0 and now ~= nil and now >= faderHoldUntilMs then
      faderHoldUntilMs = 0;
    end
    updateTrackColumnUI(curCol);
  end

  -- Update playing/queued/stopping clip pads & queued scene buttons in tempo
  if blinkChanged or fastChanged or pulseChanged then
    updateAnimatedPads();
  end
  if blinkChanged or fastChanged then
    for row = 0, ROWS - 1 do
      updateSceneButton(row);
    end
  end

  -- Lightweight cached Q-Link dial sync (~150ms)
  dialTickCount = dialTickCount + 1;
  if dialTickCount >= DIAL_SYNC_TICKS then
    dialTickCount = 0;
    syncQLinkDials();
  end
end

local function stopTimer()
  try("timer.Stop", function() slMkIII.timer.Stop(); end);
end

local function teardown()
  if not loaded then return; end
  loaded = false;
  clearListeners();
  clearMixerListeners();
  routeSurface(false);
  try("SetQLinkFineAdjust false", function()
    slMkIII.mappings.controlSurface.qlinks.SetQLinkFineAdjust(false);
  end);
  if hasClipWorkflow then
    try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
  end
end

function slMkIII.OnLoad()
  stopTimer();
  teardown();

  shiftHeld = false;
  qlinkBank = 0;
  faderBtnMode = 0;
  settled = false;
  lastTickMs = getTimerNow();
  faderHoldUntilMs = 0;
  dialTickCount = 0;
  readProjectBpm();

  local ok, clipWF = try("UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  hasClipWorkflow = (ok and clipWF == true);

  loaded = true;

  if hasClipWorkflow then
    local a = aperture();
    a.SetColumns(COLS);
    a.SetRows(ROWS);
    a.SetFollowsTUI(false);
    a.SetFollowsTUIActiveMatrix(false);
    a.ActiveMatrix.value = "Normal";
    a.SetLabel("SL MkIII");
    a.MoveToColumn(0);
    a.MoveToRow(0);
    try("clipMatrixAperture.Show", function() a.Show(); end);
  else
    log("clip workflow not enabled; running Q-Links, mixer & transport only");
  end

  routeSurface(true);
  registerListeners();
  registerMixerListeners();

  -- Enter InControl & paint immediately, then repaint again after USB MIDI settles
  sendInControlMode(true);
  repaintAll();
  if not try("timer.Start settle", function() slMkIII.timer.Start(SETTLE_DELAY_MS); end) then
    settled = true;
  end
  log("ready (clipWorkflow=" .. tostring(hasClipWorkflow) .. ", qlinks=" .. tostring(numQLinks()) .. ")");
end

function slMkIII.OnUnload()
  stopTimer();
  teardown();
  clearHardware();
  sendInControlMode(false);
  log("unloaded");
end

log("script file loaded");
