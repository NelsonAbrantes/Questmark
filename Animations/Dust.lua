local _, ns = ...
local Core = ns.Core

-- luacheck: push ignore 113
local CreateFrame = CreateFrame
local GetTime = GetTime
local C_Timer = C_Timer
local C_QuestLog = C_QuestLog
local wipe = wipe
local geterrorhandler = geterrorhandler
-- luacheck: pop

local FLAT = "Interface\\Buttons\\WHITE8x8"
local DISSOLVE_TIME = 1.1     -- seconds for a text to turn to dust
local LINE_STAGGER = 0.08     -- each line starts a little after the one above
local SOFT_EDGE = 4           -- letters fading at the dissolving edge
local PARTICLES_PER_SECOND = 140 -- per text, while it dissolves
local MAX_PARTICLES = 220

----
-- Dust
--
-- Abandoning a quest (Animations: Glass): the quest turns to dust, like a
-- snap of the fingers. The game takes the quest out of the tracker right
-- after saying it was removed, so at that moment the addon takes a picture of
-- it (texts, colors, places), draws a copy where it was and blows that away:
-- the letters vanish from right to left while specks in their color drift
-- off to the right and up. Nothing runs until a quest is abandoned.

local tracker = Core.frame

----
-- Pictures of a quest (taken the moment the game says it was abandoned,
-- while it's still in the tracker)
local function Readable(value)
  return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- How visible a text is inside the tracker: its own transparency times its
-- line's (completed objectives can be dimmed)
local function Alpha(text)
  local parent = text:GetParent()
  local alpha = (text:GetAlpha() or 1) * (parent and parent.GetAlpha and parent:GetAlpha() or 1)
  return Readable(alpha) and alpha or 1
end

local function TextItem(text)
  if not text or not text:IsVisible() then return nil end
  local value = text:GetText()
  if not Readable(value) or value == "" then return nil end
  local left, top = text:GetLeft(), text:GetTop()
  local tLeft, tTop = tracker:GetLeft(), tracker:GetTop()
  if not (left and top and tLeft and tTop) then return nil end
  local file, size, flags = text:GetFont()
  local r, g, b = text:GetTextColor()
  return {
    text = value, file = file, size = size, flags = flags,
    r = r, g = g, b = b, alpha = Alpha(text),
    x = left - tLeft, y = top - tTop, width = text:GetWidth(), stringWidth = text:GetStringWidth(),
    height = text:GetHeight(),
  }
end

-- The quest's block in the tracker, if it's shown
local function FindBlock(questID)
  if not questID then return nil end
  local block = Core.FindBlock(questID)
  return block and block:IsVisible() and block or nil
end

-- The same, only if it can be seen (the tracker not faded out): where the
-- reward's bubbles start
local function SeenBlock(questID)
  local block = FindBlock(questID)
  if not block then return nil end
  local alpha = block:GetEffectiveAlpha()
  if Readable(alpha) and alpha < 0.5 then return nil end
  return block
end

-- A picture of a quest: its name and objectives, top to bottom
local function TakePicture(questID)
  local block = FindBlock(questID)
  if not block then return nil end
  local items = {}
  local header = TextItem(block.title)
  if header then
    header.row = 1
    table.insert(items, header)
  end
  local lines = {}
  for _, line in pairs(block.lines.used) do table.insert(lines, line) end
  table.sort(lines, function (a, b) return (a:GetTop() or 0) > (b:GetTop() or 0) end)
  -- (each objective with its dash: the line's text is `text`)
  -- (each objective with its dash in one piece: "- " before its text,
  -- from where the dash is, so it turns to dust in one go)
  for row, line in ipairs(lines) do
    local item = TextItem(line.text)
    local dash = line.dash and line.dash:IsVisible() and TextItem(line.dash)
    if item and dash then
      local shift = item.x - dash.x
      item.text, item.x = dash.text.." "..item.text, dash.x
      item.width, item.stringWidth = item.width + shift, item.stringWidth + shift
    end
    if item then
      item.row = row + 1
      table.insert(items, item)
    end
  end
  return #items > 0 and { items = items } or nil
end

----
-- Which quests were turned in (those don't turn to dust)

local turnedIn = {}

----
-- The dust

-- On the screen itself, placed over the tracker but not inside it: when the
-- abandoned quest was the last one shown, the tracker hides (or fades out)
-- right away, and the dust went with it
local stage = CreateFrame("Frame", nil, _G.UIParent)
stage:SetAllPoints(tracker)

-- Same layer and size as the tracker, worked out when the dust starts (Edit
-- Mode can change them)
local function PlaceStage()
  stage:SetFrameStrata(tracker:GetFrameStrata())
  stage:SetFrameLevel(tracker:GetFrameLevel() + 20)
  local scale = tracker:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
  if scale > 0 then stage:SetScale(scale) end
  stage:ClearAllPoints()
  stage:SetAllPoints(tracker)
end

local texts, particles = {}, {}
local active = {}   -- running effects: { start, items }
local liveParticles = {}

local function GetText(i)
  if not texts[i] then
    texts[i] = stage:CreateFontString(nil, "OVERLAY")
    texts[i]:SetJustifyH("LEFT")
    texts[i]:SetJustifyV("TOP")
    texts[i]:SetWordWrap(true)
  end
  return texts[i]
end

local function SpawnParticle(x, y, r, g, b)
  if #liveParticles >= MAX_PARTICLES then return end
  local speck = table.remove(particles) or Core.Smooth(stage:CreateTexture(nil, "OVERLAY"))
  -- (little round grains)
  speck:SetTexture(Core.ASSETS.."circleFill")
  local size = 2 + math.random() * 2
  speck:SetSize(size, size)
  -- A little lighter or darker than the text, like grains of sand
  local shade = 0.8 + math.random() * 0.4
  speck:SetVertexColor(math.min(1, r * shade), math.min(1, g * shade), math.min(1, b * shade))
  speck:Show()
  table.insert(liveParticles, {
    texture = speck, x = x, y = y,
    vx = 25 + math.random() * 55, vy = 8 + math.random() * 35,
    life = 0.6 + math.random() * 0.6, age = 0,
  })
end

local REVEAL_TIME = 0.3   -- the quests below fade back in over this
local hiddenBlocks = {}   -- quest blocks kept hidden while the dust flies
local hideTop             -- quests from this height down are hidden (tracker coordinates)
local revealStart

-- Hides the quests at or below where the abandoned quest was: the game moves
-- them up into its place at once, under the dust
local function HideQuestsBelow()
  local trackerTop = tracker:GetTop()
  if not hideTop or not trackerTop then return end
  local limit = trackerTop + hideTop + 1
  for _, block in pairs(Core.ShownBlocks()) do
    local top = block:IsVisible() and block:GetTop()
    if top and top <= limit and not hiddenBlocks[block] then
      hiddenBlocks[block] = true
      block:SetAlpha(0)
    end
  end
end

local usedTexts = 0
local driver = CreateFrame("Frame")
driver:Hide()
local lastUpdate = GetTime()

driver:SetScript("OnUpdate", function ()
  local now = GetTime()
  local elapsed = now - lastUpdate
  lastUpdate = now

  for effect in pairs(active) do
    local finished = true
    for _, item in ipairs(effect.items) do
      local t = now - effect.start - item.delay
      local text = item.fontString
      if t < 0 then
        finished = false
      elseif t < DISSOLVE_TIME then
        finished = false
        local progress = t / DISSOLVE_TIME
        -- Letters go from the right: show only up to this one
        local shown = math.floor(item.length * (1 - progress))
        text:SetAlphaGradient(shown, SOFT_EDGE)
        -- Specks fly off where the letters are going
        local count = math.random() < (PARTICLES_PER_SECOND * elapsed) % 1 and 1 or 0
        count = count + math.floor(PARTICLES_PER_SECOND * elapsed)
        local frontX = item.x + item.stringWidth * (1 - progress)
        for _ = 1, count do
          SpawnParticle(frontX + math.random() * 6, item.y - math.random() * item.height, item.r, item.g, item.b)
        end
      else
        text:Hide()
      end
    end
    if finished then active[effect] = nil end
  end

  for i = #liveParticles, 1, -1 do
    local speck = liveParticles[i]
    speck.age = speck.age + elapsed
    if speck.age >= speck.life then
      speck.texture:Hide()
      table.insert(particles, speck.texture)
      table.remove(liveParticles, i)
    else
      speck.x = speck.x + speck.vx * elapsed
      speck.y = speck.y + speck.vy * elapsed
      speck.vy = speck.vy + 10 * elapsed -- drifts up a little more as it goes
      speck.texture:ClearAllPoints()
      speck.texture:SetPoint("CENTER", stage, "TOPLEFT", speck.x, speck.y)
      speck.texture:SetAlpha(0.9 * (1 - speck.age / speck.life))
    end
  end

  -- The quests that move up into the abandoned one's place stay hidden while
  -- it turns to dust, then fade in
  if next(active) ~= nil then
    HideQuestsBelow()
  elseif next(hiddenBlocks) ~= nil then
    revealStart = revealStart or now
    local progress = math.min(1, (now - revealStart) / REVEAL_TIME)
    for block in pairs(hiddenBlocks) do block:SetAlpha(progress) end
    if progress >= 1 then
      wipe(hiddenBlocks)
      revealStart = nil
    end
  end

  if next(active) == nil and #liveParticles == 0 and next(hiddenBlocks) == nil then
    usedTexts = 0
    hideTop = nil
    driver:Hide()
  end
end)

-- Letters that show (color codes and links don't)
local function VisibleLength(value)
  local plain = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
    :gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "x"):gsub("|A.-|a", "x")
  -- Letters, not bytes: accented, Cyrillic or Asian letters take 2 to 3 bytes
  local _, letters = plain:gsub("[^\128-\191]", "")
  return math.max(1, letters)
end

local function Snap(picture)
  PlaceStage()
  local effect = { start = GetTime(), items = {} }
  for i, item in ipairs(picture.items) do
    usedTexts = usedTexts + 1
    local text = GetText(usedTexts)
    text:SetFont(item.file, item.size, item.flags)
    text:SetTextColor(item.r, item.g, item.b)
    text:SetAlpha(item.alpha)
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", stage, "TOPLEFT", item.x, item.y)
    text:SetWidth(item.width)
    text:SetText(item.text)
    text:SetAlphaGradient(#item.text + SOFT_EDGE, 1)
    text:Show()
    table.insert(effect.items, {
      fontString = text, length = VisibleLength(item.text), delay = ((item.row or i) - 1) * LINE_STAGGER,
      x = item.x, y = item.y, height = item.height, stringWidth = math.min(item.stringWidth, item.width),
      r = item.r, g = item.g, b = item.b,
    })
  end
  active[effect] = true
  -- The tracker waits while it turns to dust: the quest's place stays empty
  -- (the quest itself hidden under its copy), then what's under it glides up
  -- into it (Tracker.lua)
  if Core.HoldLayout then
    local last = picture.items[#picture.items]
    Core.HoldLayout(DISSOLVE_TIME + ((last.row or #picture.items) - 1) * LINE_STAGGER + 0.1)
  end
  revealStart = nil
  lastUpdate = GetTime()
  driver:Show()
  if Core.Reveal then Core.Reveal() end -- shows the tracker while it happens
end

----

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function (_, event, questID)
  if not questID then return end
  if event == "QUEST_TURNED_IN" then
    turnedIn[questID] = GetTime()
  elseif event == "QUEST_REMOVED" then
    -- Turned in, not abandoned: the game may say so a moment after this, so
    -- it's decided a moment later (the tracker waits meanwhile, the quest
    -- still in it for its picture). A quest the game marks as done was
    -- turned in too.
    local flagged = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if flagged and flagged(questID) then return end
    if not Core:Animates() then
      Core:AnimLog("quest removed, no dust: animations are off", tostring(questID))
      return
    end
    if Core.HoldLayout then Core.HoldLayout(0.2) end
    C_Timer.After(0.08, function ()
      local turned = turnedIn[questID]
      turnedIn[questID] = nil
      if turned and GetTime() - turned < 2 then return end
      if flagged and flagged(questID) then return end
      -- A problem here shows once and never stops the game's own handling
      local ok, problem = pcall(function ()
        local block = FindBlock(questID)
        local picture = TakePicture(questID)
        Core:AnimLog("quest removed", tostring(questID), block and "shown" or "not in the tracker",
          picture and "dust" or "no dust")
        if picture then
          Snap(picture)
          if block then block:SetAlpha(0) end
        end
      end)
      if not ok then geterrorhandler()(problem) end
    end)
  end
end)

----
-- XP bubbles
--
-- Turning in a quest (Animations on): its experience turns into glowing
-- bubbles that rise from the quest's window (or its place in the tracker)
-- and curve down into the experience bar, where it's filled up to, with a
-- little flash as each one lands. Nothing runs until a quest is turned in.

local ORB_COLOR = { 0.62, 0.45, 1 } -- the experience bar's purple, lighter
local ORB_TIME = 1.05      -- seconds a bubble flies (a little more or less each)
local ORB_STAGGER = 0.4    -- the last bubble leaves this much after the first
local ORB_MIN, ORB_MAX = 7, 16
local TAIL = 4             -- glows trailing each bubble
local TAIL_GAP = 0.035     -- seconds between them

local sky = CreateFrame("Frame", nil, _G.UIParent)
sky:SetAllPoints()
sky:SetFrameStrata("HIGH")
local orbs, spareOrbs, flashes = {}, {}, {}
local lastQuestWindow -- { x, y, at }: where the quest's window was

-- A frame's middle, in the screen's (UIParent's) units
local function Middle(frame)
  local x, y = frame:GetCenter()
  if not (x and y and Readable(x) and Readable(y)) then return nil end
  local scale = frame:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
  return x * scale, y * scale
end

-- The experience bar shown (XP Forever's, the game's...): the point where
-- it's filled up to right now, read from the bar itself (its bright edge,
-- or the end of its fill), else worked out from the experience
local BARS = { "XPForeverBar", "MainStatusTrackingBarContainer", "MainMenuExpBar", "StatusTrackingBarManager" }

local function ScreenPoint(region, x, y)
  local scale = region:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
  return x * scale, y * scale
end

-- (XP Forever: the thin bright line at the end of its fill, found once)
local xpForeverEdge
local function XPForeverEdge(bar)
  if xpForeverEdge then return xpForeverEdge end
  for _, child in ipairs({ bar:GetChildren() }) do
    for _, region in ipairs({ child:GetRegions() }) do
      if region.GetDrawLayer then
        local layer, sublevel = region:GetDrawLayer()
        if layer == "ARTWORK" and sublevel == 3 and region:GetWidth() <= 3 then
          xpForeverEdge = region
          return region
        end
      end
    end
  end
  return nil
end

local function FillPoint(bar)
  local edge = bar:GetName() == "XPForeverBar" and XPForeverEdge(bar)
  if edge and edge:IsVisible() then
    local x, y = edge:GetCenter()
    if x and Readable(x) and Readable(y) then return ScreenPoint(edge, x, y) end
  end
  local fill = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
  if fill and fill:IsVisible() then
    local right, bottom, top = fill:GetRight(), bar:GetBottom(), bar:GetTop()
    if right and Readable(right) and Readable(bottom) and Readable(top) then
      return ScreenPoint(bar, right, (bottom + top) / 2)
    end
  end
  return nil
end

-- (the game's own experience bar: in one of its tracking bars' holders,
-- whichever shows it now)
local function GameXPBar()
  local manager, info = _G.StatusTrackingBarManager, _G.StatusTrackingBarInfo
  if not (manager and info and info.BarsEnum and info.BarsEnum.Experience) then return nil end
  for _, holder in ipairs(manager.barContainers or {}) do
    local bar = holder.bars and holder.bars[info.BarsEnum.Experience]
    if bar and bar:IsVisible() and bar:GetAlpha() > 0 then return bar.StatusBar or bar end
  end
  return nil
end

local function BarPoint()
  local forever = _G.XPForeverBar
  if forever and forever:IsVisible() then
    local x, y = FillPoint(forever)
    if x then return x, y end
  end
  local game = GameXPBar() or _G.MainMenuExpBar
  if game and game.IsVisible and game:IsVisible() and game:GetWidth() > 50 then
    local x, y = FillPoint(game)
    if x then return x, y end
  end
  for _, name in ipairs(BARS) do
    local bar = _G[name]
    if bar and bar.IsVisible and bar:IsVisible() and bar:GetWidth() > 50 then
      local left, bottom, width, height = bar:GetRect()
      if left and Readable(left) then
        local scale = bar:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
        local have, need = _G.UnitXP("player"), _G.UnitXPMax("player")
        local filled = (Readable(have) and Readable(need) and need and need > 0) and math.min(1, have / need) or 0.5
        return (left + width * filled) * scale, (bottom + height / 2) * scale
      end
    end
  end
  return nil
end

-- The quest's name in the tracker, in the screen's units: from where to
-- where it's written, and its middle's height
local function NameSpan(questID)
  local block = SeenBlock(questID)
  local title = block and block.title
  if not (title and title:IsVisible()) then return nil end
  local left, bottom, width, height = title:GetRect()
  local written = title:GetStringWidth()
  if not (left and Readable(left) and Readable(written)) then return nil end
  local scale = title:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
  local wide = math.max(20, math.min(width, written))
  return { left = left * scale, right = (left + wide) * scale, y = (bottom + height / 2) * scale }
end

-- The quest's name breaking into bubbles: this long after the turn-in (the
-- tracker's light passes over it first, Animations.lua)
local BREAK_AT = 0.3
local breaking = {} -- [questID] = { color, at }: its line goes with them
function Core.NameBreaking(questID)
  local one = questID and breaking[questID]
  if one and GetTime() - one.at < 3 then return one.color end
  return nil
end

-- Where the bubbles come from: the quest's window, else the quest in the
-- tracker, else a little under the screen's middle
local function Source(questID)
  -- (the quest's line in the tracker first; else its window)
  local block = SeenBlock(questID)
  if block then
    local x, y = Middle(block)
    if x then return x, y end
  end
  -- (its zone minimized in the tracker: from the zone's title)
  local zone = Core.ZoneOfQuest and Core.FindCollapsedZone and Core.FindCollapsedZone(Core.ZoneOfQuest(questID))
  if zone and zone:IsVisible() then
    local alpha = zone:GetEffectiveAlpha()
    if not (Readable(alpha) and alpha < 0.5) then
      local x, y = Middle(zone.text or zone)
      if x then return x, y end
    end
  end
  local window = _G.QuestFrame
  if window and window:IsVisible() then
    local x, y = Middle(window)
    if x then return x, y end
  end
  if lastQuestWindow and GetTime() - lastQuestWindow.at < 3 then return lastQuestWindow.x, lastQuestWindow.y end
  local width, height = _G.UIParent:GetSize()
  return width / 2, height * 0.45
end

local function NewOrb()
  local orb = table.remove(spareOrbs)
  if orb then return orb end
  orb = {
    glow = Core.Smooth(sky:CreateTexture(nil, "ARTWORK")),
    core = Core.Smooth(sky:CreateTexture(nil, "OVERLAY")),
  }
  orb.glow:SetTexture(Core.ASSETS.."circleSoft")
  orb.glow:SetBlendMode("ADD")
  orb.core:SetTexture(Core.ASSETS.."circleFill")
  orb.core:SetBlendMode("ADD")
  -- (a short tail of fainter glows where it just was)
  orb.tail = {}
  for i = 1, TAIL do
    local ghost = Core.Smooth(sky:CreateTexture(nil, "ARTWORK"))
    ghost:SetTexture(Core.ASSETS.."circleSoft")
    ghost:SetBlendMode("ADD")
    orb.tail[i] = ghost
  end
  return orb
end

local function Flash(x, y, color, scale)
  color = color or ORB_COLOR
  local flash = table.remove(flashes) or { texture = Core.Smooth(sky:CreateTexture(nil, "OVERLAY")) }
  flash.texture:SetTexture(Core.ASSETS.."circleSoft")
  flash.texture:SetBlendMode("ADD")
  flash.texture:SetVertexColor(color[1], color[2], color[3])
  flash.x, flash.y, flash.age, flash.flashing, flash.scale = x, y, 0, true, scale or 1
  flash.texture:Show()
  orbs[#orbs + 1] = flash
end

local function EaseIn(k) return k * k * (3 - 2 * k) * 0.35 + k * k * 0.65 end

-- A bubble's place at a moment of its flight (0 to 1): a curve, up and out
-- first, then down into the bar
local function OrbAt(orb, k)
  local e = EaseIn(k)
  local u = 1 - e
  return u * u * orb.x0 + 2 * u * e * orb.cx + e * e * orb.x1,
    u * u * orb.y0 + 2 * u * e * orb.cy + e * e * orb.y1
end

local orbDriver = CreateFrame("Frame")
orbDriver:Hide()
local orbLast = GetTime()
orbDriver:SetScript("OnUpdate", function ()
  local now = GetTime()
  local elapsed = now - orbLast
  orbLast = now
  -- (bubbles going into the experience bar follow where it's filled up to,
  -- as it grows)
  local barX, barY, barRead
  for i = #orbs, 1, -1 do
    local orb = orbs[i]
    if orb.toBar and not orb.flashing then
      if not barRead then
        barRead = true
        barX, barY = BarPoint()
      end
      if barX then orb.tx, orb.ty = barX + orb.aim, barY end
    end
    if orb.flashing then
      -- (a landing: a soft flash on the bar, growing as it fades)
      orb.age = orb.age + elapsed
      local k = orb.age / 0.35
      if k >= 1 then
        orb.texture:Hide()
        table.insert(flashes, orb)
        table.remove(orbs, i)
      else
        local size = (24 + 36 * k) * orb.scale
        orb.texture:SetSize(size, size)
        orb.texture:ClearAllPoints()
        orb.texture:SetPoint("CENTER", _G.UIParent, "BOTTOMLEFT", orb.x, orb.y)
        orb.texture:SetAlpha(0.9 * (1 - k))
      end
    else
      local t = now - orb.start
      if orb.tx then
        -- (a new place to land, found in flight: it bends there smoothly)
        local pull = math.min(1, elapsed * 10)
        orb.x1 = orb.x1 + (orb.tx - orb.x1) * pull
        orb.y1 = orb.y1 + (orb.ty - orb.y1) * pull
      end
      if t >= 0 then
        local k = math.min(1, t / orb.time)
        local x, y = OrbAt(orb, k)
        local appear = math.min(1, t / 0.15)
        local size = orb.size * (1 - 0.3 * EaseIn(k))
        if orb.coin then
          -- (a gold coin turning over as it flies: narrower, then wide again)
          local turn = math.abs(math.cos(t * orb.spin))
          orb.glow:SetSize(size * 2, size * 2)
          orb.core:SetSize(size * math.max(0.12, turn), size)
        else
          orb.glow:SetSize(size * 3, size * 3)
          orb.core:SetSize(size * 0.7, size * 0.7)
        end
        orb.glow:ClearAllPoints()
        orb.glow:SetPoint("CENTER", _G.UIParent, "BOTTOMLEFT", x, y)
        orb.core:ClearAllPoints()
        orb.core:SetPoint("CENTER", orb.glow)
        orb.glow:SetAlpha((orb.coin and 0.45 or 0.9) * appear)
        orb.core:SetAlpha(appear)
        orb.glow:Show()
        orb.core:Show()
        -- (its tail: where it was a moment before, smaller and fainter)
        for j, ghost in ipairs(orb.tail) do
          local back = t - j * TAIL_GAP
          if back > 0 then
            local gx, gy = OrbAt(orb, math.min(1, back / orb.time))
            local fade = 1 - j / (TAIL + 1)
            ghost:SetSize(size * 2.2 * fade, size * 2.2 * fade)
            ghost:ClearAllPoints()
            ghost:SetPoint("CENTER", _G.UIParent, "BOTTOMLEFT", gx, gy)
            ghost:SetAlpha(0.45 * fade * appear)
            ghost:Show()
          else
            ghost:Hide()
          end
        end
        if k >= 1 then
          orb.glow:Hide()
          orb.core:Hide()
          for _, ghost in ipairs(orb.tail) do ghost:Hide() end
          table.insert(spareOrbs, orb)
          table.remove(orbs, i)
          Flash(orb.x1, orb.y1, orb.color, orb.flashScale)
        end
      end
    end
  end
  if #orbs == 0 then orbDriver:Hide() end
end)

-- At the top level a quest gives gold instead: gold bubbles into the
-- backpack (its button, else the bags' place at the bottom right)
local GOLD_COLOR = { 1, 0.78, 0.25 }
local COIN = "Interface\\MoneyFrame\\UI-GoldIcon"
local function BagPoint()
  local button = _G.MainMenuBarBackpackButton
  if button and button:IsVisible() then
    local x, y = Middle(button)
    if x then return x, y end
  end
  local width = _G.UIParent:GetWidth()
  return width - 60, 40
end

local function Bubbles(questID, xp, gold, x0, y0, span, since)
  local x1, y1
  if gold then x1, y1 = BagPoint() else x1, y1 = BarPoint() end
  if not x1 then return end
  local color = gold and GOLD_COLOR or ORB_COLOR
  if not x0 then x0, y0 = Source(questID) end
  -- (more experience, more bubbles: a level's tenth is all of them; gold:
  -- a gold coin is all of them)
  local need = _G.UnitXPMax("player")
  local share = gold and (gold / 10000 / 10)
    or ((Readable(need) and need and need > 0) and xp / need or 0.05)
  local count = math.floor(ORB_MIN + (ORB_MAX - ORB_MIN) * math.min(1, share * 10) + 0.5)
  local now = GetTime()
  -- (from the quest's name: they break out of it, left to right, once the
  -- light has passed; the line goes with them)
  local delay = 0
  if span then
    delay = math.max(0, (since or now) + BREAK_AT - now)
    breaking[questID] = { color = color, at = now }
  end
  for i = 1, count do
    local orb = NewOrb()
    if span then
      orb.x0 = span.left + (span.right - span.left) * (i - 0.5) / count + (math.random() - 0.5) * 6
      orb.y0 = span.y + (math.random() - 0.5) * 6
    else
      local spread = 40 + math.random() * 50
      local angle = math.random() * math.pi * 2
      orb.x0 = x0 + math.cos(angle) * spread * 0.5
      orb.y0 = y0 + math.sin(angle) * spread * 0.35
    end
    -- (the bend: away from the bar a little, and up)
    orb.cx = orb.x0 + (math.random() - 0.5) * 260
    orb.cy = math.max(orb.y0, y1) + 80 + math.random() * 140
    orb.x1 = x1 + (math.random() - 0.5) * 4
    orb.y1 = y1
    orb.size = 13 + math.random() * 9
    orb.time = ORB_TIME * (0.8 + math.random() * 0.4)
    orb.start = now + delay + (i - 1) / math.max(1, count - 1) * ORB_STAGGER
    local shade = 0.85 + math.random() * 0.3
    local r, g, b = math.min(1, color[1] * shade), math.min(1, color[2] * shade), math.min(1, color[3] * shade)
    orb.glow:SetVertexColor(r, g, b)
    -- (gold: the game's gold coin, turning; experience: a bright dot)
    orb.coin = gold and true or nil
    if gold then
      orb.core:SetTexture(COIN)
      orb.core:SetTexCoord(0, 1, 0, 1)
      orb.core:SetBlendMode("BLEND")
      orb.core:SetVertexColor(1, 1, 1)
      orb.spin = 7 + math.random() * 5
      orb.size = orb.size * 1.4
    else
      orb.core:SetTexture(Core.ASSETS.."circleFill")
      orb.core:SetBlendMode("ADD")
      orb.core:SetVertexColor(1, 0.97, 1)
    end
    orb.glow:Hide()
    orb.core:Hide()
    orb.color = color
    orb.flashScale = nil
    orb.tx, orb.ty, orb.trip = nil, nil, nil
    orb.toBar, orb.aim = not gold, (math.random() - 0.5) * 4
    for _, ghost in ipairs(orb.tail) do
      ghost:SetVertexColor(r, g, b)
      ghost:Hide()
    end
    orbs[#orbs + 1] = orb
  end
  orbLast = GetTime()
  orbDriver:Show()
end

----
-- Reward rising (Turning in a quest: Reward rising): what the quest gave,
-- "+480 XP" or the gold, rises a little from its name and fades. And the
-- Glow of a quest just accepted (below) runs here too.

local RISE_TIME = 1.6
local RISE_HEIGHT = 20
local XP_TEXT = { 0.78, 0.66, 1 }
local risers, spareRisers = {}, {}
local riseDriver = CreateFrame("Frame")
riseDriver:Hide()
riseDriver:SetScript("OnUpdate", function ()
  local now = GetTime()
  for i = #risers, 1, -1 do
    local one = risers[i]
    local t = now - one.start
    local k = math.min(1, math.max(0, t / one.time))
    local done = k >= 1 or (one.block and one.block.id ~= one.id)
    if done then
      one.region:Hide()
      table.remove(risers, i)
      if one.spare then table.insert(spareRisers, one) end
    elseif t >= 0 then
      local fadeIn = math.min(1, t / 0.2)
      local fadeOut = k > 0.55 and (1 - k) / 0.45 or 1
      if one.text then
        local rise = RISE_HEIGHT * (1 - (1 - k) * (1 - k))
        one.region:ClearAllPoints()
        one.region:SetPoint(one.point, _G.UIParent, "BOTTOMLEFT", one.x, one.y + rise)
        one.region:SetAlpha(fadeIn * fadeOut)
      else
        one.region:SetAlpha(one.peak * fadeIn * fadeOut)
      end
      one.region:Show()
    end
  end
  if #risers == 0 then riseDriver:Hide() end
end)

local function Rise(text, x, y, color, point)
  local one = table.remove(spareRisers)
  if not one then
    local region = sky:CreateFontString(nil, "OVERLAY")
    region:SetFontObject(_G.GameFontNormalLarge)
    local font, size = region:GetFont()
    if font then region:SetFont(font, size, "OUTLINE") end
    region:SetShadowOffset(1, -1)
    region:SetShadowColor(0, 0, 0, 0.9)
    one = { region = region, text = true, spare = true }
  end
  one.region:SetText(text)
  one.region:SetTextColor(color[1], color[2], color[3])
  -- (kept on the screen: a long name near its right edge)
  if point == "LEFT" then
    local room = _G.UIParent:GetWidth() - (one.region:GetStringWidth() or 0) - 12
    if x > room then x = room end
  end
  one.region:SetAlpha(0)
  one.x, one.y, one.point = x, y, point
  one.start, one.time = GetTime() + 0.1, RISE_TIME
  one.block, one.id = nil, nil
  risers[#risers + 1] = one
  riseDriver:Show()
end

local function XPText(xp)
  local amount = math.floor(xp + 0.5)
  local shown = _G.BreakUpLargeNumbers and _G.BreakUpLargeNumbers(amount) or tostring(amount)
  return "+"..shown.." XP"
end

-- (the game's coin icons, the parts that are 0 left out: "+1 (gold) 25 (copper)")
local COINS = {
  { 10000, "Interface\\MoneyFrame\\UI-GoldIcon" },
  { 100, "Interface\\MoneyFrame\\UI-SilverIcon" },
  { 1, "Interface\\MoneyFrame\\UI-CopperIcon" },
}
local function GoldText(copper)
  local parts, left = {}, math.floor(copper)
  for _, coin in ipairs(COINS) do
    local amount = math.floor(left / coin[1])
    left = left - amount * coin[1]
    if amount > 0 then parts[#parts + 1] = amount.."|T"..coin[2]..":0:0:2:0|t" end
  end
  return "+"..table.concat(parts, " ")
end

-- A quest's reward, shown the way the options say (Turning in a quest)
local function Reward(questID, xp, gold, x0, y0, span, since)
  local effect = Core.db.profile.turnInEffect or "bubbles"
  if effect == "off" then return end
  if effect == "rise" then
    local text, color = gold and GoldText(gold) or XPText(xp), gold and GOLD_COLOR or XP_TEXT
    if span then
      -- (just right of the name, so the titles above stay readable)
      Rise(text, span.right + 8, span.y, color, "LEFT")
    else
      if not x0 then x0, y0 = Source(questID) end
      Rise(text, x0, y0, color, "CENTER")
    end
    return
  end
  Bubbles(questID, xp, gold, x0, y0, span, since)
end

----
-- Accepting a quest: a few small sparks leave the quest's window the moment
-- "Accept" is clicked and fly toward the tracker; once the quest shows up
-- there they bend to its name, which writes itself as they land
-- (Animations.lua asks as the quest comes in). Several quests taken one
-- after the other: fewer sparks, quicker.

local SPARK_COLOR = { 0.72, 0.86, 1 }
local SPARK_TIME = 0.6
local SPARK_STAGGER = 0.12
local flying = {}     -- [questID] = { orbs, at }: sparks on their way to it
local glowing = {}    -- [questID] = when: its name to light up as it comes in (Glow)
local lastSparks = 0

-- Where a new quest will most likely show: near the top of the tracker
local function TrackerPoint()
  local frame = tracker
  if frame and frame:IsVisible() then
    local left, bottom, _, height = frame:GetRect()
    if left and Readable(left) then
      local scale = frame:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
      return (left + 20) * scale, (bottom + height - 40) * scale
    end
  end
  local width, height = _G.UIParent:GetSize()
  return width - 220, height * 0.7
end

-- A quest's name in the tracker: where the sparks land
local function NamePoint(block)
  local title = block and block.title
  if not title then return nil end
  local left, bottom, _, height = title:GetRect()
  if not (left and Readable(left) and Readable(bottom)) then return nil end
  local scale = title:GetEffectiveScale() / _G.UIParent:GetEffectiveScale()
  return (left + 6) * scale, (bottom + height / 2) * scale
end

local function Sparks(questID, x0, y0, x1, y1)
  local now = GetTime()
  local busy = now - lastSparks < 1.5
  lastSparks = now
  local count = busy and 3 or 6
  local flight = SPARK_TIME * (busy and 0.75 or 1)
  local top = _G.UIParent:GetHeight() - 20
  local list = {}
  for i = 1, count do
    local orb = NewOrb()
    orb.x0 = x0 + (math.random() - 0.5) * 60
    orb.y0 = y0 + (math.random() - 0.5) * 40
    -- (a gentle arc, up between the two)
    orb.cx = (orb.x0 + x1) / 2 + (math.random() - 0.5) * 120
    orb.cy = math.min(top, math.max(orb.y0, y1) + 40 + math.random() * 60)
    orb.x1 = x1 + (math.random() - 0.5) * 4
    orb.y1 = y1
    orb.tx, orb.ty, orb.trip = nil, nil, questID
    orb.toBar = nil
    orb.size = 8 + math.random() * 4
    orb.time = flight * (0.9 + math.random() * 0.2)
    orb.start = now + (i - 1) / math.max(1, count - 1) * SPARK_STAGGER * (busy and 0.5 or 1)
    local shade = 0.9 + math.random() * 0.2
    local r = math.min(1, SPARK_COLOR[1] * shade)
    local g = math.min(1, SPARK_COLOR[2] * shade)
    local b = math.min(1, SPARK_COLOR[3] * shade)
    orb.glow:SetVertexColor(r, g, b)
    orb.coin = nil
    orb.core:SetTexture(Core.ASSETS.."circleFill")
    orb.core:SetTexCoord(0, 1, 0, 1)
    orb.core:SetBlendMode("ADD")
    orb.core:SetVertexColor(1, 1, 1)
    orb.glow:Hide()
    orb.core:Hide()
    orb.color = SPARK_COLOR
    orb.flashScale = 0.6
    for _, ghost in ipairs(orb.tail) do
      ghost:SetVertexColor(r, g, b)
      ghost:Hide()
    end
    orbs[#orbs + 1] = orb
    list[i] = orb
  end
  orbLast = GetTime()
  orbDriver:Show()
  if questID then flying[questID] = { orbs = list, at = now } end
  return list
end

-- The quest offered and where its window is, taken as the window opens:
-- by the time the game says "Accept" was clicked, the window is already
-- closed and the game no longer says which quest it was
local offered -- { id, x, y, at }
local function SeeOffer()
  local questID = _G.GetQuestID and _G.GetQuestID()
  local window = _G.QuestFrame
  if not (questID and Readable(questID) and questID > 0 and window and window:IsVisible()) then return end
  local x, y = Middle(window)
  if x then offered = { id = questID, x = x, y = y, at = GetTime() } end
end

-- "Accept" clicked: off they go, from where the window was
local function OnAccept()
  local offer = offered
  offered = nil
  if not (offer and GetTime() - offer.at < 600 and Core:Animates()) then return end
  -- (taken at once, before its window was seen: another quest's offer
  -- left over, not this one)
  local now = _G.GetQuestID and _G.GetQuestID()
  if now and Readable(now) and now > 0 and now ~= offer.id then return end
  local questID, x0, y0 = offer.id, offer.x, offer.y
  local effect = Core.db.profile.acceptEffect or "sparks"
  if effect == "glow" then
    glowing[questID] = GetTime()
  elseif effect == "sparks" then
    local x1, y1 = TrackerPoint()
    Sparks(questID, x0, y0, x1, y1)
  end
end
if _G.AcceptQuest then _G.hooksecurefunc("AcceptQuest", function ()
  local ok, problem = pcall(OnAccept)
  if not ok then geterrorhandler()(problem) end
end) end

-- The quest showed up in the tracker: its sparks bend to its name. Returns
-- how long until the first one lands (0: none on their way).
local function GlowName(block)
  local title = block.title
  if not title then return end
  local glow = block.gftAcceptGlow
  if not glow then
    glow = block:CreateTexture(nil, "OVERLAY")
    glow:SetTexture(Core.ASSETS.."softBackground")
    glow:SetBlendMode("ADD")
    block.gftAcceptGlow = glow
  end
  local written = title:GetStringWidth() or 0
  local wide = math.max(40, math.min(title:GetWidth(), Readable(written) and written or 0))
  glow:ClearAllPoints()
  glow:SetPoint("LEFT", title, "LEFT", -14, 0)
  glow:SetSize(wide + 40, math.max(14, title:GetHeight()) * 3.2)
  glow:SetVertexColor(SPARK_COLOR[1], SPARK_COLOR[2], SPARK_COLOR[3])
  glow:SetAlpha(0)
  risers[#risers + 1] = { region = glow, peak = 1, start = GetTime(), time = 1.8, block = block, id = block.id }
  -- (twice over, for a brighter light)
  local again = block.gftAcceptGlow2
  if not again then
    again = block:CreateTexture(nil, "OVERLAY")
    again:SetTexture(Core.ASSETS.."softBackground")
    again:SetBlendMode("ADD")
    block.gftAcceptGlow2 = again
  end
  again:ClearAllPoints()
  again:SetAllPoints(glow)
  again:SetVertexColor(SPARK_COLOR[1], SPARK_COLOR[2], SPARK_COLOR[3])
  again:SetAlpha(0)
  risers[#risers + 1] = { region = again, peak = 0.7, start = GetTime(), time = 1.8, block = block, id = block.id }
  riseDriver:Show()
end

function Core.AcceptSparks(block)
  local id = block and block.id
  local glowAt = id and glowing[id]
  if glowAt then
    glowing[id] = nil
    if GetTime() - glowAt < 3 then GlowName(block) end
    return 0
  end
  local trip = id and flying[id]
  if not trip then return 0 end
  flying[id] = nil
  local now = GetTime()
  if now - trip.at > 3 then return 0 end
  local x1, y1 = NamePoint(block)
  local first
  for _, orb in ipairs(trip.orbs) do
    -- (still flying, not reused meanwhile)
    if orb.trip == id and orb.start + orb.time > now then
      if x1 then orb.tx, orb.ty = x1 + (math.random() - 0.5) * 4, y1 end
      local lands = orb.start + orb.time - now
      if lands > 0 and (not first or lands < first) then first = lands end
    end
  end
  return first or 0
end

-- (to see them on a quest in the tracker:
-- /run Questmark.ShowAcceptSparks(questID))
function Core.ShowAcceptSparks(questID)
  local block = FindBlock(questID)
  if not block then return end
  if (Core.db.profile.acceptEffect or "sparks") == "glow" then
    glowing[questID] = GetTime()
    Core:Changed("questAdded", block)
    return
  end
  local width, height = _G.UIParent:GetSize()
  local x1, y1 = TrackerPoint()
  Sparks(questID, width * 0.2, height * 0.6, x1, y1)
  C_Timer.After(0.3, function () Core:Changed("questAdded", block) end)
end

-- (where they'd land now: /run print(Questmark.XPBarPoint()))
Core.XPBarPoint = BarPoint

-- (to see them without a quest: /run Questmark.ShowXPBubbles(); from a
-- quest's line in the tracker: Questmark.ShowXPBubbles(false, questID))
function Core.ShowXPBubbles(gold, questID)
  questID = questID or 0
  if Core.RevealNow and (Core.FindBlock(questID) or Core.FindCollapsedZone(Core.ZoneOfQuest(questID))) then
    Core.RevealNow()
  end
  local span = NameSpan(questID)
  if span and Core.QuestLeaving then
    -- (as at a turn-in: its line leaves too; it comes back with the next
    -- layout)
    local block = FindBlock(questID)
    Core.QuestLeaving(block, function () C_Timer.After(1, function () block:SetAlpha(1) end) end)
  end
  local x, y = Source(questID)
  if gold then Reward(questID, 0, 50000, x, y, span) else Reward(questID, (_G.UnitXPMax("player") or 1000) * 0.05, nil, x, y, span) end
end

local moneyBefore, moneyAt, goldWait
local orbEvents = CreateFrame("Frame")
-- (the gold of the quest just turned in: coins when the purse grew, given
-- a few seconds; true when the wait is over)
local function GoldArrived()
  local wait = goldWait
  if not wait then return true end
  if GetTime() - wait.at > 3 then goldWait = nil return true end
  local gained = _G.GetMoney() - wait.before
  if gained <= 0 then return false end
  goldWait = nil
  local ok, problem = pcall(Reward, wait.questID, 0, gained, wait.x, wait.y, wait.span, wait.at)
  if not ok then geterrorhandler()(problem) end
  return true
end
orbEvents:SetScript("OnEvent", function (_, event, questID, xp)
  if event == "PLAYER_MONEY" then
    if GoldArrived() then orbEvents:UnregisterEvent("PLAYER_MONEY") end
    return
  end
  if event == "QUEST_DETAIL" then
    -- (once the game has shown its window)
    C_Timer.After(0, SeeOffer)
    return
  end
  if event == "QUEST_COMPLETE" then
    -- (the reward window: where it is, before it closes)
    local window = _G.QuestFrame
    local x, y
    if window and window:IsVisible() then x, y = Middle(window) end
    lastQuestWindow = x and { x = x, y = y, at = GetTime() } or nil
    moneyBefore, moneyAt = _G.GetMoney(), GetTime()
    return
  end
  -- (the purse as the reward window opened: used once, and not from a
  -- window left open long ago, or other money since would count as the
  -- quest's)
  local before = moneyBefore
  moneyBefore = nil
  if before and GetTime() - moneyAt > 120 then before = nil end
  if not Core:Animates() then return end
  -- (the tracker faded out: shown at once, its quest's name, or its
  -- minimized zone, seen leaving)
  if Core.db.profile.turnInEffect ~= "off" and Core.RevealNow and (Core.FindBlock(questID)
    or (Core.ZoneOfQuest and Core.FindCollapsedZone(Core.ZoneOfQuest(questID)))) then
    Core.RevealNow()
  end
  xp = tonumber(xp) or 0
  local top = _G.UnitLevel("player") >= (_G.GetMaxPlayerLevel and _G.GetMaxPlayerLevel() or 60)
  -- (experience: into the bar)
  if xp > 0 and not top then
    local ok, problem = pcall(Reward, questID, xp, nil, nil, nil, NameSpan(questID))
    if not ok then geterrorhandler()(problem) end
    return
  end
  -- (no experience: the gold, into the bags, only when the purse really
  -- grew; the money can arrive a moment after the event)
  if not before then return end
  -- (where it starts: taken now, while the quest's line is still there)
  local x, y = Source(questID)
  goldWait = { questID = questID, before = before, at = GetTime(), x = x, y = y, span = NameSpan(questID) }
  if not GoldArrived() then orbEvents:RegisterEvent("PLAYER_MONEY") end
end)

Core:OnChange(function (key)
  if key ~= "enable" or not Core.trackerOn then return end
  events:RegisterEvent("QUEST_TURNED_IN")
  events:RegisterEvent("QUEST_REMOVED")
  orbEvents:RegisterEvent("QUEST_TURNED_IN")
  orbEvents:RegisterEvent("QUEST_COMPLETE")
  orbEvents:RegisterEvent("QUEST_DETAIL")
end)
