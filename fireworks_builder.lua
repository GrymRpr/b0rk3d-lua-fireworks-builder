-- fireworks_builder.lua
-- Build firework shapes in the sky in front of you. Pick a shape, colour,
-- shell type and timing, then launch it, keep it repeating, or line several
-- designs up into a show.
--
-- Networking: every shell is START_NETWORKED_PARTICLE_FX_NON_LOOPED_AT_COORD
-- and the optional booms are ADD_EXPLOSION, so the whole session sees and
-- hears the show.
--
-- How it fires: nothing goes off right away. Each shell is pushed onto
-- S.queue with a fire time (ms) and fire_due_shells() sets them off as their
-- time comes, the same scheduler Frontier Spectacle uses.
--
-- Saving: the three design slots and the show list are kept with b0rk3d's
-- storage library, in scripts/config/fireworks_builder_saves.json, so they
-- come back every time the script loads. On an older b0rk3d build without
-- storage they only last until the script is unloaded or reloaded.

natives.load_natives()

local TITLE = "FW Builder"

-- shell types. each entry names its ptfx asset; every one of these comes from
-- the game's ptfx asset lists in Reference/rdr3_discoveries.
local FW_TYPES = {
    { name = "Random mix" },
    { name = "Burst",             dict = "scr_lom_train",            fx = "scr_ind1_firework_burst" },
    { name = "Long burst",        dict = "scr_lom_train",            fx = "scr_ind1_firework_burst_long" },
    { name = "Short burst",       dict = "scr_lom_train",            fx = "scr_ind1_firework_burst_short" },
    { name = "Points",            dict = "scr_lom_train",            fx = "scr_ind1_firework_points" },
    { name = "Ribbon",            dict = "scr_lom_train",            fx = "scr_ind1_firework_ribbon" },
    { name = "Train firework",    dict = "scr_lom_train",            fx = "scr_lom_train_firework" },
    { name = "Race finish burst", dict = "scr_net_race_checkpoints", fx = "scr_net_race_finish_firework_burst" },
    { name = "Race finish sparks",dict = "scr_net_race_checkpoints", fx = "scr_net_race_finish_firework_sparks" },
    { name = "Starting flare",    dict = "scr_net_race_checkpoints", fx = "scr_net_race_starting_flare" },
}

-- what "Random mix" picks from: the five classic scr_ind1 shells.
local MIX = { 2, 3, 4, 5, 6 }

-- the rising streak used by "Launch trails".
local TRAIL = { dict = "scr_lom_train", fx = "scr_ind1_firework_trail" }
local TRAIL_LEAD_MS = 900

local EXP = {
    FIREWORK = 30,
}

local COLORS = {
    "Rainbow", "Random", "Red", "Orange", "Gold", "Yellow", "Lime",
    "Green", "Cyan", "Sky Blue", "Blue", "Violet", "Magenta", "Pink", "White",
}
local COLOR_RGB = {
    Red = { 1.0, 0.05, 0.05 },
    Orange = { 1.0, 0.4, 0.0 },
    Gold = { 1.0, 0.75, 0.1 },
    Yellow = { 1.0, 1.0, 0.1 },
    Lime = { 0.6, 1.0, 0.1 },
    Green = { 0.1, 1.0, 0.2 },
    Cyan = { 0.1, 1.0, 1.0 },
    ["Sky Blue"] = { 0.3, 0.7, 1.0 },
    Blue = { 0.15, 0.3, 1.0 },
    Violet = { 0.6, 0.2, 1.0 },
    Magenta = { 1.0, 0.1, 1.0 },
    Pink = { 1.0, 0.4, 0.7 },
    White = { 1.0, 1.0, 1.0 },
}

local SHAPES = {
    "Spread", "Ring", "Heart", "Star", "Diamond", "Spiral", "Flower", "Infinity", "Sunburst",
    "Triangle", "Square", "Target", "Smiley", "Crescent", "Butterfly", "Wave", "Horseshoe", "Cross",
}

local TIMINGS = { "Draw in", "All at once", "Sweep left to right", "Random pops" }

-- S holds the live menu settings; design() snapshots the parts that make up
-- one launch so slots and the show can replay them later.
local S = {
    queue = {},
    color = 1,
    distance = 140.0,
    height = 30.0,
    shape = 2,
    size = 26.0,
    points = 28,
    rotation = 0.0,
    fw_type = 1,
    timing = 1,
    trails = false,
    boom = false,
    boom_scale = 1.0,

    repeat_on = false,
    repeat_secs = 6.0,
    next_repeat = 0,

    slots = {},
    show = {},
    show_gap = 4.0,
}

local function now()
    return MISC.GET_GAME_TIMER()
end

local function hsv(h, s, v)
    h = (h % 1.0) * 6.0
    local i = math.floor(h)
    local f = h - i
    local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    if i == 0 then return v, t, p
    elseif i == 1 then return q, v, p
    elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v
    elseif i == 4 then return t, p, v
    else return v, p, q end
end

local function self_ped()
    local h = PLAYER.PLAYER_PED_ID()
    if h == 0 or not ENTITY.DOES_ENTITY_EXIST(h) then
        return 0
    end
    return h
end

local function player_coords()
    local h = self_ped()
    if h == 0 then return nil end
    local v = ENTITY.GET_ENTITY_COORDS(h, true, true)
    return v:get_coords()
end

-- shapes are drawn facing the way the camera looks.
local function view_heading()
    local rot = CAM.GET_GAMEPLAY_CAM_ROT(2)
    if rot then return math.rad(rot:get_z()) end
    local h = self_ped()
    return h ~= 0 and math.rad(ENTITY.GET_ENTITY_HEADING(h)) or 0.0
end

-- ptfx assets stream in. returns true once the asset is ready to use.
local function asset_ready(dict)
    if STREAMING.HAS_NAMED_PTFX_ASSET_LOADED(dict) then return true end
    STREAMING.REQUEST_NAMED_PTFX_ASSET(dict)
    return false
end

local function color_fn(name)
    if name == "Rainbow" then
        return function(frac) return hsv(frac, 0.85, 1.0) end
    end
    if name == "Random" then
        local r, g, b = hsv(math.random(), 0.9, 1.0)
        return function() return r, g, b end
    end
    local c = COLOR_RGB[name] or { 1.0, 1.0, 1.0 }
    return function() return c[1], c[2], c[3] end
end

-- ---- shapes -----------------------------------------------------------------
-- every shape returns n points in a -1..1 box: x across, y up.

-- n points spread evenly along a closed outline through verts.
local function outline(verts, n)
    local vn = #verts
    local pts = {}
    for i = 1, n do
        local f = ((i - 1) / n) * vn
        local seg = math.floor(f) % vn
        local nf = f - math.floor(f)
        local v0 = verts[seg + 1]
        local v1 = verts[(seg + 1) % vn + 1]
        pts[i] = { v0[1] + (v1[1] - v0[1]) * nf, v0[2] + (v1[2] - v0[2]) * nf }
    end
    return pts
end

local function star_outline(n, points, inner)
    local verts = {}
    local vn = points * 2
    for k = 0, vn - 1 do
        local a = -math.pi / 2.0 + k * (math.pi / points)
        local rad = (k % 2 == 0) and 1.0 or inner
        verts[k + 1] = { math.cos(a) * rad, math.sin(a) * rad }
    end
    return outline(verts, n)
end

-- n points along an arc of a circle (cx, cy, r) from angle a0 to a1 (radians).
local function arc(pts, n, cx, cy, r, a0, a1)
    for i = 1, n do
        local t = (n > 1) and ((i - 1) / (n - 1)) or 0.5
        local a = a0 + (a1 - a0) * t
        pts[#pts + 1] = { cx + math.cos(a) * r, cy + math.sin(a) * r }
    end
end

-- n points along a straight line.
local function line(pts, n, x0, y0, x1, y1)
    for i = 1, n do
        local t = (n > 1) and ((i - 1) / (n - 1)) or 0.5
        pts[#pts + 1] = { x0 + (x1 - x0) * t, y0 + (y1 - y0) * t }
    end
end

local function shape_points(kind, n)
    local pts = {}
    if kind == 1 then
        for i = 1, n do
            local a = math.random() * math.pi * 2.0
            local r = math.sqrt(math.random())
            pts[i] = { math.cos(a) * r, math.sin(a) * r }
        end
    elseif kind == 2 then
        for i = 1, n do
            local a = ((i - 1) / n) * math.pi * 2.0
            pts[i] = { math.cos(a), math.sin(a) }
        end
    elseif kind == 3 then
        for i = 1, n do
            local t = ((i - 1) / n) * math.pi * 2.0
            local u = 16.0 * math.sin(t) ^ 3
            local v = 13.0 * math.cos(t) - 5.0 * math.cos(2.0 * t) - 2.0 * math.cos(3.0 * t) - math.cos(4.0 * t)
            pts[i] = { u / 17.0, v / 17.0 }
        end
    elseif kind == 4 then
        pts = star_outline(n, 5, 0.42)
    elseif kind == 5 then
        pts = outline({ { 0.0, 1.0 }, { 1.0, 0.0 }, { 0.0, -1.0 }, { -1.0, 0.0 } }, n)
    elseif kind == 6 then
        for i = 1, n do
            local t = (i - 1) / n
            local a = t * math.pi * 2.0 * 3.0
            local r = 0.15 + 0.85 * t
            pts[i] = { math.cos(a) * r, math.sin(a) * r }
        end
    elseif kind == 7 then
        for i = 1, n do
            local a = ((i - 1) / n) * math.pi * 2.0
            local r = math.cos(5.0 * a)
            pts[i] = { math.cos(a) * r, math.sin(a) * r }
        end
    elseif kind == 8 then
        for i = 1, n do
            local a = ((i - 1) / n) * math.pi * 2.0
            pts[i] = { math.cos(a), math.sin(a) * math.cos(a) }
        end
    elseif kind == 9 then
        pts = star_outline(n, 12, 0.6)
    elseif kind == 10 then
        pts = outline({ { 0.0, 1.0 }, { 0.87, -0.5 }, { -0.87, -0.5 } }, n)
    elseif kind == 11 then
        pts = outline({ { -0.8, 0.8 }, { 0.8, 0.8 }, { 0.8, -0.8 }, { -0.8, -0.8 } }, n)
    elseif kind == 12 then
        local outer = math.ceil(n * 0.6)
        arc(pts, outer, 0.0, 0.0, 1.0, 0.0, math.pi * 2.0 * (outer - 1) / outer)
        local inner = n - outer
        arc(pts, inner, 0.0, 0.0, 0.45, 0.0, math.pi * 2.0 * (inner - 1) / math.max(inner, 1))
    elseif kind == 13 then
        local face = math.ceil(n * 0.55)
        arc(pts, face, 0.0, 0.0, 1.0, 0.0, math.pi * 2.0 * (face - 1) / face)
        local eye = math.max(1, math.floor(n * 0.08))
        arc(pts, eye, -0.38, 0.3, 0.08, 0.0, math.pi * 2.0)
        arc(pts, eye, 0.38, 0.3, 0.08, 0.0, math.pi * 2.0)
        local mouth = math.max(2, n - face - eye * 2)
        arc(pts, mouth, 0.0, 0.05, 0.55, math.rad(205), math.rad(335))
    elseif kind == 14 then
        local outer = math.ceil(n * 0.6)
        arc(pts, outer, 0.0, 0.0, 1.0, math.rad(40), math.rad(320))
        arc(pts, n - outer, 0.35, 0.0, 0.72, math.rad(62), math.rad(298))
    elseif kind == 15 then
        for i = 1, n do
            local t = ((i - 1) / n) * math.pi * 2.0
            local r = math.exp(math.cos(t)) - 2.0 * math.cos(4.0 * t) + math.sin(t / 12.0) ^ 5
            pts[i] = { math.sin(t) * r / 4.0, math.cos(t) * r / 4.0 }
        end
    elseif kind == 16 then
        for i = 1, n do
            local x = ((n > 1) and ((i - 1) / (n - 1)) or 0.5) * 2.0 - 1.0
            pts[i] = { x, math.sin(x * math.pi * 1.5) * 0.4 }
        end
    elseif kind == 17 then
        arc(pts, n, 0.0, 0.0, 0.9, math.rad(-35), math.rad(215))
    elseif kind == 18 then
        local vert = math.ceil(n * 0.6)
        line(pts, vert, 0.0, 1.0, 0.0, -1.0)
        line(pts, n - vert, -0.6, 0.35, 0.6, 0.35)
    end
    return pts
end

-- ---- the scheduler -------------------------------------------------------

local function push(t, px, py, pz, r, g, b, scale, dict, fx, boom, bscale)
    S.queue[#S.queue + 1] = {
        t = t, x = px, y = py, z = pz,
        r = r, g = g, b = b, scale = scale, dict = dict, fx = fx,
        boom = boom, bscale = bscale,
    }
end

-- set off every shell whose time has come. a shell whose asset isn't in yet
-- waits in the queue until it is.
local function fire_due_shells(t)
    if #S.queue == 0 then return end
    local keep = {}
    for _, s in ipairs(S.queue) do
        if s.t <= t and asset_ready(s.dict) then
            GRAPHICS.USE_PARTICLE_FX_ASSET(s.dict)
            GRAPHICS.SET_PARTICLE_FX_NON_LOOPED_COLOUR(s.r, s.g, s.b)
            GRAPHICS.START_NETWORKED_PARTICLE_FX_NON_LOOPED_AT_COORD(
                s.fx, s.x, s.y, s.z, 0.0, 0.0, 0.0, s.scale, false, false, false)
            if s.boom then
                FIRE.ADD_EXPLOSION(s.x, s.y, s.z, EXP.FIREWORK, s.bscale or 1.0, true, false, 1.2)
            end
        else
            keep[#keep + 1] = s
        end
    end
    S.queue = keep
end

-- ---- launching -------------------------------------------------------------

-- snapshot of everything that makes up one launch.
local function design()
    return {
        shape = S.shape, color = S.color, fw_type = S.fw_type, timing = S.timing,
        size = S.size, points = S.points, rotation = S.rotation,
        distance = S.distance, height = S.height,
        trails = S.trails, boom = S.boom, boom_scale = S.boom_scale,
    }
end

local function pick_type(d)
    local idx = d.fw_type
    if idx == 1 then idx = MIX[math.random(#MIX)] end
    return FW_TYPES[idx]
end

-- when shell i of n goes off, in ms after the launch starts.
local function shell_delay(d, i, n, pt)
    if d.timing == 2 then
        return math.random(0, 60)
    elseif d.timing == 3 then
        return math.floor((pt[1] + 1.0) * 0.5 * 900.0)
    elseif d.timing == 4 then
        return math.random(0, 1500)
    end
    return math.floor(i * math.max(30.0, 700.0 / n))
end

-- turn a design into queued shells, starting at time t0.
local function queue_design(d, t0)
    local x, y, z = player_coords()
    if not x then
        notify.warn(TITLE, "No player ped yet - try again once you're in the world.")
        return false
    end

    local h = view_heading()
    local fx, fy = -math.sin(h), math.cos(h)
    local rx, ry = math.cos(h), math.sin(h)
    local rot = math.rad(d.rotation)
    local cr, sr = math.cos(rot), math.sin(rot)

    local n = d.points
    local pts = shape_points(d.shape, n)
    local cf = color_fn(COLORS[d.color])
    local lead = d.trails and TRAIL_LEAD_MS or 0

    for i = 1, #pts do
        local pt = pts[i]
        local sx = pt[1] * cr - pt[2] * sr
        local sy = pt[1] * sr + pt[2] * cr
        local across = sx * d.size
        local up = d.height + sy * d.size
        local px = x + fx * d.distance + rx * across
        local py = y + fy * d.distance + ry * across
        local r, g, b = cf(i / #pts)
        local tt = t0 + lead + shell_delay(d, i, #pts, pt)
        local kind = pick_type(d)
        asset_ready(kind.dict)
        if d.trails then
            asset_ready(TRAIL.dict)
            push(tt - TRAIL_LEAD_MS, px, py, z + 2.0, r, g, b, 1.0, TRAIL.dict, TRAIL.fx, false)
        end
        push(tt, px, py, z + up, r, g, b, 1.0 + math.random() * 0.3, kind.dict, kind.fx, d.boom, d.boom_scale)
    end
    return true
end

local function launch_current()
    queue_design(design(), now() + 250)
end

local function test_color()
    local x, y, z = player_coords()
    if not x then
        notify.warn(TITLE, "No player ped yet.")
        return
    end
    local h = view_heading()
    local fx, fy = -math.sin(h), math.cos(h)
    local r, g, b = color_fn(COLORS[S.color])(0.5)
    local kind = pick_type(design())
    asset_ready(kind.dict)
    push(now() + 150, x + fx * S.distance, y + fy * S.distance, z + S.height, r, g, b, 1.5, kind.dict, kind.fx, false)
end

-- ---- slots and show ------------------------------------------------------

local HAS_STORAGE = type(storage) == "table"

-- a saved design that's missing a field, or holds one out of range from an
-- older version of this script, gets the default for that field.
local function clean_design(d)
    if type(d) ~= "table" then return nil end
    local function pick(v, lo, hi, def, whole)
        if type(v) ~= "number" or v ~= v then return def end
        if whole then v = math.floor(v + 0.5) end
        return math.max(lo, math.min(hi, v))
    end
    local function flag(v) return v == true end
    return {
        shape = pick(d.shape, 1, #SHAPES, 2, true),
        color = pick(d.color, 1, #COLORS, 1, true),
        fw_type = pick(d.fw_type, 1, #FW_TYPES, 1, true),
        timing = pick(d.timing, 1, #TIMINGS, 1, true),
        size = pick(d.size, 5.0, 60.0, 26.0),
        points = pick(d.points, 10, 80, 28, true),
        rotation = pick(d.rotation, -180.0, 180.0, 0.0),
        distance = pick(d.distance, 40.0, 260.0, 140.0),
        height = pick(d.height, 10.0, 80.0, 30.0),
        trails = flag(d.trails),
        boom = flag(d.boom),
        boom_scale = pick(d.boom_scale, 0.3, 3.0, 1.0),
    }
end

-- the save helpers below: store() writes one entry to the save file and warns
-- if it can't, save_slots / save_show write the slots or the show every time
-- they change, and clear_slot empties a slot and saves the gap.
local function store(key, value)
    if not HAS_STORAGE then return end
    local ok, saved = pcall(storage.save, key, value)
    if not ok or not saved then
        notify.warn(TITLE, "Couldn't write the save file - see the log.")
    end
end

local function save_slots()
    local out = {}
    for k = 1, 3 do out["slot" .. k] = S.slots[k] or false end
    store("slots", out)
end

local function save_show()
    if #S.show == 0 then
        store("show", nil)
    else
        store("show", S.show)
    end
end

-- read the slots and show back from the save file when the script starts.
local function load_saves()
    if not HAS_STORAGE then return end
    local ok, slots = pcall(storage.load, "slots")
    local found = 0
    if ok and type(slots) == "table" then
        for k = 1, 3 do
            S.slots[k] = clean_design(slots["slot" .. k])
            if S.slots[k] then found = found + 1 end
        end
    end
    local ok2, show = pcall(storage.load, "show")
    if ok2 and type(show) == "table" then
        for _, d in ipairs(show) do
            local c = clean_design(d)
            if c then S.show[#S.show + 1] = c end
        end
    end
    if found > 0 or #S.show > 0 then
        notify.info(TITLE, string.format("Loaded %d saved slot(s) and a %d-step show.", found, #S.show))
    end
end

local function describe(d)
    return string.format("%s, %s, %s, %s, size %.0f, %d points, rotation %.0f",
        SHAPES[d.shape], COLORS[d.color], FW_TYPES[d.fw_type].name, TIMINGS[d.timing],
        d.size, d.points, d.rotation)
end

local function save_slot(k)
    S.slots[k] = design()
    save_slots()
    notify.success(TITLE, string.format("Slot %d: %s", k, describe(S.slots[k])))
end

local function launch_slot(k)
    if not S.slots[k] then
        notify.warn(TITLE, string.format("Slot %d is empty - save a design into it first.", k))
        return
    end
    queue_design(S.slots[k], now() + 250)
end

local function add_to_show()
    S.show[#S.show + 1] = design()
    save_show()
    notify.info(TITLE, string.format("Show step %d: %s", #S.show, describe(S.show[#S.show])))
end

local function play_show()
    if #S.show == 0 then
        notify.warn(TITLE, "The show is empty - add some designs first.")
        return
    end
    local t0 = now() + 250
    for k, d in ipairs(S.show) do
        if not queue_design(d, t0 + math.floor((k - 1) * S.show_gap * 1000.0)) then return end
    end
    notify.success(TITLE, string.format("Show started: %d steps.", #S.show))
end

local function clear_slot(k)
    S.slots[k] = nil
    save_slots()
    notify.info(TITLE, string.format("Slot %d cleared.", k))
end

local function print_design()
    log.info(TITLE .. " design: " .. describe(design()) .. string.format(
        ", distance %.0f, height %.0f, trails %s, booms %s", S.distance, S.height,
        tostring(S.trails), tostring(S.boom)))
    notify.info(TITLE, "Current design written to the log.")
end

-- ---- menu ----------------------------------------------------------------

local sub = menu.add_submenu(TITLE)

local setc = sub:add_category("Settings")
setc:add_text("Shared by every launch. The whole session sees the fireworks.")
setc:add_combo("Colour", COLORS, 1, function(i) S.color = i end)
setc:add_combo("Shell type", (function()
    local out = {}
    for i, t in ipairs(FW_TYPES) do out[i] = t.name end
    return out
end)(), 1, function(i) S.fw_type = i end)
setc:add_float_slider("Distance (m)", 40.0, 260.0, S.distance, function(v) S.distance = v end)
setc:add_float_slider("Height (m)", 10.0, 80.0, S.height, function(v) S.height = v end)
setc:add_checkbox("Launch trails (a rising streak before each burst)", false, function(on) S.trails = on end)
setc:add_checkbox("Boom per shell", false, function(on) S.boom = on end)
setc:add_float_slider("Boom size", 0.3, 3.0, S.boom_scale, function(v) S.boom_scale = v end)
setc:add_button("Test colour burst", function() test_color() end)

local shp = sub:add_category("Shapes")
shp:add_combo("Shape", SHAPES, 2, function(i) S.shape = i end)
shp:add_combo("Timing", TIMINGS, 1, function(i) S.timing = i end)
shp:add_float_slider("Shape size (m)", 5.0, 60.0, S.size, function(v) S.size = v end)
shp:add_int_slider("Shape points", 10, 80, S.points, function(v) S.points = v end)
shp:add_float_slider("Rotation (degrees)", -180.0, 180.0, S.rotation, function(v) S.rotation = v end)
shp:add_separator()
shp:add_button("Launch shape", function() launch_current() end)
shp:add_checkbox("Repeat launch", false, function(on)
    S.repeat_on = on
    S.next_repeat = now()
end)
shp:add_float_slider("Repeat every (s)", 2.0, 30.0, S.repeat_secs, function(v) S.repeat_secs = v end)

local slots = sub:add_category("Design slots")
slots:add_text(HAS_STORAGE
    and "Save the current design to a slot, then launch it any time.\nSlots and the show are saved to scripts/config and come back next time."
    or "Save the current design to a slot, then launch it any time.\nThis b0rk3d build can't save files, so slots last until the script reloads.")
slots:add_separator()
for k = 1, 3 do
    slots:add_button(string.format("Save to slot %d", k), function() save_slot(k) end)
    slots:add_button(string.format("Launch slot %d", k), function() launch_slot(k) end)
    slots:add_button(string.format("Clear slot %d", k), function() clear_slot(k) end)
end
slots:add_separator()
slots:add_button("Print design to log", function() print_design() end)

local show = sub:add_category("Show")
show:add_text("Line designs up into a show. Each step fires after the gap below.")
show:add_separator()
show:add_button("Add current design to show", function() add_to_show() end)
show:add_float_slider("Gap between steps (s)", 1.0, 15.0, S.show_gap, function(v) S.show_gap = v end)
show:add_button("Play show", function() play_show() end)
show:add_button("Clear show", function()
    S.show = {}
    save_show()
    notify.info(TITLE, "Show cleared.")
end)
show:add_button("Cancel shells still waiting to fire", function()
    S.queue = {}
    notify.info(TITLE, "Queue cleared. Untick Repeat launch to stop repeats.")
end)

load_saves()

notify.success(TITLE, "Loaded - open \"FW Builder\" in the menu.")

-- main loop: fire whatever is due, and relaunch the current design while
-- Repeat launch is on.
script.run_in_callback(function()
    while true do
        menu.process_callbacks()
        local ok, err = pcall(function()
            local t = now()
            if S.repeat_on and t >= S.next_repeat then
                S.next_repeat = t + math.floor(S.repeat_secs * 1000.0)
                launch_current()
            end
            fire_due_shells(t)
        end)
        if not ok then
            log.warn("FW Builder error: " .. tostring(err))
        end
        script.yield(0)
    end
end)
