-- The owner's rule for every enemy macro (21 Dec 2026): the mob under the mouse first, otherwise the leader's target,
-- otherwise the own target – recommended and own macros, single, sequence, priority, One button and the wand line, with
-- and without "Take the leader's target". The macros are played line by line the way the client reads them (the first
-- [group] that is true decides; /target with a unit changes the own target for the lines after it).
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

--- Play body: world = {mouseover = "A", leadertarget = "B", target = "C"} (mobs that are there). Returns the list of
--- {cmd, spell, mob} the lines act on, in order.
local function play(body, unit, world)
  local at = { mouseover = world.mouseover, target = world.target, [unit .. "target"] = world.leadertarget }
  local out = {}
  for line in (body .. "\n"):gmatch("([^\n]*)\n") do
    local cmd, rest = line:match("^(/%a+)%s*(.*)$")
    if cmd then
      local conds, tail = {}, rest
      while tail:sub(1, 1) == "[" do
        local j = tail:find("]", 1, true)
        conds[#conds + 1] = tail:sub(2, j - 1)
        tail = tail:sub(j + 1):gsub("^%s+", "")
      end
      local pass, mob = #conds == 0, #conds == 0 and at.target or nil
      for _, c in ipairs(conds) do
        local u = c:match("@(%w+)") or "target"
        if c == "combat" then pass, mob = true, at.target; break end
        if at[u] then pass, mob = true, at[u]; break end
      end
      if cmd == "/target" and #conds > 0 then if pass then at.target = mob end
      elseif cmd == "/assist" then at.target = world.leadertarget
      elseif pass and #conds == 0 and not body:find("\n/target [", 1, true) then -- no target at all: Consecration
      elseif pass and not rest:find("^%[combat%]") then out[#out + 1] = { cmd, tail, mob } end
    end
  end
  return out
end

local function check(body, unit, who, full, leader)
  for _, w in ipairs({
    { { mouseover = "A", leadertarget = "B", target = "C" }, "A", "the mouseover beats the leader's target" },
    { { mouseover = "A", target = "C" }, "A", "the mouseover when the leader has no target" },
    { { mouseover = "A" }, "A", "the mouseover when nobody has a target" },
    { { leadertarget = "B", target = "C" }, "B", "no mouseover: the leader's target" },
    { { target = "C" }, "C", "neither: the own target", true } }) do
    local acts = play(body, unit, w[1])
    if leader and w[2] == "B" then w[2] = "C" end -- the leader has no leader's target: its own
    if not w[4] or full then
      H.ok(#acts > 0, who .. ": " .. w[3] .. " (something is cast)\n" .. body)
      for _, a in ipairs(acts) do if a[3] ~= w[2] then H.ok(false, who .. ": " .. w[3] .. ": " .. a[1] .. " " .. a[2] .. " goes to " .. tostring(a[3]) .. "\n" .. body) end end
    end
  end
end

-- the recommended keys with One button hidden (as shipped) and switched on
for _, game in ipairs({ { "forever", 16001, "camelot" }, { "era", 11509 }, { "tbc", 20506 }, { "forever", 16001, "camelot", true }, { "era", 11509, nil, true }, { "tbc", 20506, nil, true } }) do
  local W = Mock.new(H, { toc = game[2] })
  local ns = H.loadAddon({ env = W.env, gameType = game[3] })
  local E, K, M, S = ns.Engine, ns.Kit, ns.Macros, ns.State
  E.ONE_BUTTON = game[4] or false
  local kinds = {}
  for _, cls in ipairs(ns.Data.classOrder) do
    for _, role in ipairs(ns.Data.classes[cls].roles) do
      for _, mode in ipairs({ "on", "off", "leader" }) do
        local assist = mode == "on"
        for _, tier in ipairs({ "medium", "advanced" }) do
          for _, L in ipairs({ 20, 60 }) do
            local m = S.newMember({ id = "a", name = "A", cls = cls, role = role, race = "human", level = L, unit = "party1", seq = tier })
            if mode == "off" then m.assist = false elseif mode == "leader" then m.leader = true; m.unit = nil end
            for _, d in ipairs(M.desired(m, L, {})) do
              local control = d.spell and (d.spell.category == "Control" or d.spell.action == "hostile")
              if d.body:find("harm", 1, true) and not d.body:find("help", 1, true) and not control and d.group ~= "helper" then
                local who = game[1] .. " " .. cls .. " " .. role .. " " .. tier .. " L" .. L .. (assist and "" or " (" .. mode .. ")") .. " " .. d.key
                H.ok(#d.body <= 255, who .. " fits 255 (" .. #d.body .. ")")
                -- without the target line a long macro may leave out the own-target fallback, never the mouseover
                check(d.body, "party1", who, assist or d.seq == nil or mode == "leader", mode == "leader")
                kinds[(d.seq and d.seq.base or "single") .. (assist and "" or " " .. mode)] = true
              end
            end
          end
        end
      end
    end
  end
  H.ok(game[4] or not kinds.onebutton, game[1] .. ": hidden = no recommended One button")
  for _, k in ipairs({ "single", "sequence", "priority", game[4] and "onebutton" or nil }) do H.ok(kinds[k] and kinds[k .. " off"] and kinds[k .. " leader"], game[1] .. ": " .. k .. " macros checked") end

  -- own macros, every kind; long ones keep the mouseover too
  local pm = S.newMember({ cls = "priest", race = "human", level = 60 })
  local by = {}
  for _, s in ipairs(K.customSpellsOf(pm)) do by[s.name] = s end
  local function has(n) return by[n] end
  local long = { "Mind Blast", "Shadow Word: Pain", "Devouring Plague", "Holy Fire", "Mana Burn", "Smite", "Mind Flay" }
  for _, kind in ipairs({ "priority", "sequence", "onebutton" }) do
    for _, steps in ipairs({ { "Mind Blast" }, { "Shadow Word: Pain", "Mind Blast" }, long }) do
      for _, assist in ipairs({ true, false }) do
        for _, wand in ipairs({ true, false }) do
          local r = E.buildCustom("priest", { id = "q", name = "x", kind = kind, aim = "harm", steps = steps, filler = "Smite", fills = 6, reset = "combat" },
            { unit = "party1", wand = wand, assist = assist }, has, {})
          local who = game[1] .. " own " .. kind .. " " .. #steps .. " steps" .. (assist and "" or " (off)")
          H.ok(#r.macro <= 255, who .. " fits 255 (" .. #r.macro .. ")")
          check(r.macro, "party1", who, assist)
          if assist and wand and #steps < 3 then H.ok(r.macro:find("!Shoot$"), who .. ": the wand line is there and last") end
        end
      end
    end
  end
  -- the Wand squad macro
  for _, assist in ipairs({ true, false }) do
    local m = S.newMember({ cls = "priest", race = "human", level = 20, unit = "party1" })
    if not assist then m.assist = false end
    for _, d in ipairs(M.desired(m, 20, {})) do if d.key == "Wand" then check(d.body, "party1", game[1] .. " Wand", true) end end
  end
end
-- the player's own targeting (Advanced): the target line follows it
do
  local W = Mock.new(H, { toc = 16001 })
  local ns = H.loadAddon({ env = W.env, gameType = "camelot" })
  local s = { name = "Smite", action = "ranged", category = "Damage" }
  local body = ns.Engine.makeMacro(s, { unit = "party1", wand = true, assist = true })
  local ctx = { me = { name = "A", unit = "party1" }, squad = { members = {} } }
  local t = ns.Override.fromBody(body, ctx)
  H.eq(t[1] and t[1].who, "mouseover", "the editor lists the mouseover first")
  H.eq(t[2] and t[2].who, "leadertarget", "… then the leader's target")
  H.eq(t[3] and t[3].who, "target", "… then the own target")
  local out = ns.Override.apply(body, { targets = { { who = "focus", help = false, nodead = true } } }, ctx)
  H.ok(out:find("/target [@focus,harm,nodead]", 1, true) and not out:find("@mouseover", 1, true), "own targeting: the target line has only that\n" .. out)
end
os.exit(H.report("mouseover") and 0 or 1)
