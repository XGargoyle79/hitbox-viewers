--[[
------------------------------------------------------------------------------------
Samurai Shodown 2 (samsho2.zip) Hitbox & Axis Viewer - MAME 
Tested on MAME 0.287

Original data analysis, reverse engineering, and LUA script by XGargoyle. 
AI assistance has been used for unpacking/deciphering the sizebox and optimizing the LUA script.
URL: https://github.com/XGargoyle79/hitbox-viewers/

Last updated: 20261215
------------------------------------------------------------------------------------
--]]

--[[
------------------------------------------------------------------------------------
NOTES:
In Samurai Shodown 2, depending on the character's attack animation, it can use up to 3x hitboxes.
Some moves will display a small hitbox in weird positions such as behind the characters or between their feet. 
THIS IS NOT AN ERROR! 
The game populates the data for this hitbox and it's fully functional in-game.
It is possible that they use as a dummy value for specific game routine checks or processes, which may be the reason 
why they are placed in a location that under normal gameplay they will not hit the other player.
For that reason, I have decided to leave these "ghost boxes" visible, in case another developer or player finds an explanation for them.

KNOWN ISSUES:
- None
------------------------------------------------------------------------------------
--]]


local PTR_ADDRS = {
    p1       = 0x100A46,
    p2       = 0x100A4A,
    -- pets and projectiles are treated as the same OBJ (variable by parent character)
    p1_pet   = 0x100A4E, -- Tama
    p2_pet   = 0x100A52, -- Tama
    p1_proj1 = 0x100AA6,
    p2_proj1 = 0x100AB6,
    p1_proj2 = 0x100AAA,
    p2_proj2 = 0x100ABA
}

local ZOOM_ADDR          = 0x10109A
local SIZE_TBL_FLAG_ADDR = 0x100AEA
local SIZE_TBL_ALT_ADDR  = 0x00CE58 -- used during sword clash button mashing
local SIZE_TBL_MAIN_ADDR = 0x00CD38

local OFF_HITBOX_ACT     = 0x26
local OFF_HITBOX         = 0x28
local OFF_HITBOX_2_ACT   = 0x2C
local OFF_HITBOX_2       = 0x2E
local OFF_HITBOX_3_ACT   = 0x32
local OFF_HITBOX_3       = 0x34
local OFF_HURTBOX_ACT    = 0x3A
local OFF_HURTBOX        = 0x3C
local OFF_HURTBOX_2_ACT  = 0x40
local OFF_HURTBOX_2      = 0x42
local OFF_HURTBOX_3_ACT  = 0x46
local OFF_HURTBOX_3      = 0x48
local OFF_POS_X          = 0x5C
local OFF_POS_Y          = 0x5E
local OFF_SIZE_STATE_IDX = 0x64
local OFF_FACING         = 0x7F
local LIFE               = 0xBB -- for debug overlay purposes only
local OFF_SIZE_FLAG_EE   = 0xEE
local OFF_SIZE_FLAG_FC   = 0xFC
local OFF_SIZE_FLAG_FF   = 0xFF -- bit 6 (0x40) selects +0x0C sizebox (muteki/invincibility)
local SIZE_FLAG_BIT6_ALT = 0x40

--cam_x_addr     = cam_x_addr or 0x106906 -- not used in the script but kept in case it's needed in the future
--cam_y_addr     = cam_y_addr or 0x106908 -- not used in the script but kept in case it's needed in the future
floor_y        = floor_y or 16 -- Base ground Y level in 240px screen space

axis_size      = 5 --adjust the value if you want a different axis size
mini_axis_size = 3 --adjust the value if you want a different miniaxis size


-- Adjust the frame delay (0, 1, 2, 3...) until drawn boxes align with the rendered sprites
local frame_delay = 0

-- Colors used for the boxes. You can change the colors if you want (Colors in ARGB format)
colors = {
    hitbox_line      = 0xFFFF0000,
    hitbox_fill      = 0x00FF0000,
    hurtbox_line     = 0xFF0000FF,
    hurtbox_fill     = 0x000000FF,
    sizebox_line     = 0xFF00FF00, -- sizeboxes define the size of the character, but not the "push an oponent" effect.
    sizebox_fill     = 0x0000FF00,
    invincibility_line    = 0xFFFFAA00, -- Muteki: Used during air fall and other invincibility frames, to keep character size despite lack of hurtboxes. Active +0x0C box when bit 6 (0x40) of +0xFF is set 
    invincibility_fill    = 0x00FFAA00,
    --proj_hitbox_line = 0xFFFF66FF, -- not used because projectiles share mascot's structure
    --proj_hitbox_fill = 0x00FF66FF, -- not used because projectiles share mascot's structure
    axis_color       = 0xFFFFFFFF,
    mini_axis_color  = 0xFFFF00FF
}


local OBJ_SPECS = {
    { key = "p1",       ptr_addr = PTR_ADDRS.p1,       facing =  1, mini = false, has_sizebox = true  },
    { key = "p2",       ptr_addr = PTR_ADDRS.p2,       facing = -1, mini = false, has_sizebox = true  },
    { key = "p1_pet",   ptr_addr = PTR_ADDRS.p1_pet,   facing =  1, mini = true,  has_sizebox = false },
    { key = "p2_pet",   ptr_addr = PTR_ADDRS.p2_pet,   facing = -1, mini = true,  has_sizebox = false },
    { key = "p1_proj1", ptr_addr = PTR_ADDRS.p1_proj1, facing =  1, mini = true,  has_sizebox = false },
    { key = "p2_proj1", ptr_addr = PTR_ADDRS.p2_proj1, facing = -1, mini = true,  has_sizebox = false },
    { key = "p1_proj2", ptr_addr = PTR_ADDRS.p1_proj2, facing =  1, mini = true,  has_sizebox = false },
    { key = "p2_proj2", ptr_addr = PTR_ADDRS.p2_proj2, facing = -1, mini = true,  has_sizebox = false }
}

local BOX_GROUPS = {
    {
        type = "hitbox",
        slots = {
            { act_off = OFF_HITBOX_ACT,   box_off = OFF_HITBOX },
            { act_off = OFF_HITBOX_2_ACT, box_off = OFF_HITBOX_2 },
            { act_off = OFF_HITBOX_3_ACT, box_off = OFF_HITBOX_3 }
        }
    },
    {
        type = "hurtbox",
        slots = {
            { act_off = OFF_HURTBOX_ACT,   box_off = OFF_HURTBOX },
            { act_off = OFF_HURTBOX_2_ACT, box_off = OFF_HURTBOX_2 },
            { act_off = OFF_HURTBOX_3_ACT, box_off = OFF_HURTBOX_3 }
        }
    }
}

-- history[1] = newest captured frame, history[2] = 1 frame older, etc.
local history = {}
local capture_count = 0
local frame_notifier = nil
local reset_notifier = nil

local function num(v, fallback)
    local n = tonumber(v)
    if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0.0
    end
    return n + 0.0
end

local function u8(v)
    return ((math.floor(num(v, 0)) % 0x100) + 0x100) % 0x100
end

local function s8(v)
    local b = u8(v)
    return (b >= 0x80) and (b - 0x100) or b
end

local function u16(v)
    return ((math.floor(num(v, 0)) % 0x10000) + 0x10000) % 0x10000
end

local function read_u8_num(space, addr)
    return num(u8(space:read_u8(addr)), 0.0)
end

local function read_s8_num(space, addr)
    return num(s8(space:read_u8(addr)), 0.0)
end

local function read_u16_num(space, addr)
    return num(u16(space:read_u16(addr)), 0.0)
end

local function read_fighter_base(space, ptr_addr)
    local ptr = space:read_u32(ptr_addr)
    if type(ptr) == "number" and ptr >= 0x100000 and ptr <= 0x10FFFF then
        return ptr
    end
    return nil
end

local function build_fighter_boxes(space, base_addr)
    if not base_addr then
        return {}
    end

    local boxes = {}
    for _, group in ipairs(BOX_GROUPS) do
        local is_hb = (group.type == "hitbox")
        local line  = is_hb and colors.hitbox_line  or colors.hurtbox_line
        local fill  = is_hb and colors.hitbox_fill  or colors.hurtbox_fill

        for _, slot in ipairs(group.slots) do
            local act = u16(space:read_u16(base_addr + slot.act_off))
            if act == 0xFFFF then
                break
            end
            if (is_hb and act ~= 0xFFFF) or (not is_hb and act == 0x0000) then
                local addr = base_addr + slot.box_off
                boxes[#boxes + 1] = {
                    x0       = num(space:read_i8(addr + 0x00), 0.0),
                    x_growth = num(space:read_i8(addr + 0x01), 0.0),
                    y0       = num(space:read_i8(addr + 0x02), 0.0),
                    y_growth = num(space:read_i8(addr + 0x03), 0.0),
                    scale    = 4.0,
                    line     = line,
                    fill     = fill
                }
            end
        end
    end
    return boxes
end

local function build_fighter_sizebox(space, base_addr)
    if not base_addr then
        return nil, false, 0
    end

    local alt_flag = u8(space:read_u8(SIZE_TBL_FLAG_ADDR)) ~= 0
    local ff_val   = u8(space:read_u8(base_addr + OFF_SIZE_FLAG_FF))
    local bit6_set = (math.floor(ff_val / SIZE_FLAG_BIT6_ALT) % 2) == 1
    local addr     = alt_flag and SIZE_TBL_ALT_ADDR or SIZE_TBL_MAIN_ADDR

    if not alt_flag then
        local row_off = (u16(space:read_u16(base_addr + OFF_SIZE_STATE_IDX)) * 16) % 0x10000
        addr = (addr + row_off) % 0x1000000
        if u8(space:read_u8(base_addr + OFF_SIZE_FLAG_EE)) ~= 0 then
            addr = (addr + 0x8) % 0x1000000
        elseif u8(space:read_u8(base_addr + OFF_SIZE_FLAG_FC)) ~= 0 then
            addr = (addr + 0x4) % 0x1000000
        elseif bit6_set then
            addr = (addr + 0xC) % 0x1000000
        end
    end

    local dir      = (u8(space:read_u8(base_addr + OFF_FACING)) == 0) and 1.0 or -1.0
    local total_w  = read_u8_num(space, addr + 0)
    local w_off    = read_s8_num(space, addr + 1)
    local total_h  = read_u8_num(space, addr + 2)
    local h_off    = read_s8_num(space, addr + 3)

    return {
        tbl_addr   = addr,
        total_w    = total_w,
        x_off      = w_off,
        total_h    = total_h,
        y_off      = h_off,
        x_growth     = total_w,
        y_growth     = total_h,
        dx         = dir * w_off,
        dy         = h_off,
        dir        = dir,
        line       = bit6_set and colors.invincibility_line or colors.sizebox_line,
        fill       = bit6_set and colors.invincibility_fill or colors.sizebox_fill,
        alt_active = bit6_set,
        flag_ff    = ff_val
    }, bit6_set, ff_val
end

local function capture_obj_state(space, spec, zoom_factor)
    local base  = read_fighter_base(space, spec.ptr_addr)
    local boxes = build_fighter_boxes(space, base)
    local hb1   = boxes[1] or { x0 = 0.0, y0 = 0.0, x_growth = 0.0, y_growth = 0.0 }
    local sizebox, alt_active, ff_val = nil, false, 0
    if spec.has_sizebox then
        sizebox, alt_active, ff_val = build_fighter_sizebox(space, base)
    end

    local facing = num(spec.facing, 1.0)
    if base then
        facing = (u8(space:read_u8(base + OFF_FACING)) == 0) and 1.0 or -1.0
    end

    return {
        base        = base or 0,
        pos_x       = base and num(space:read_i16(base + OFF_POS_X), 0.0) or 0.0,
        pos_y       = base and num(space:read_i16(base + OFF_POS_Y), 0.0) or 0.0,
        life        = base and read_u8_num(space, base + LIFE) or 0.0,
        zoom_factor = num(zoom_factor, 1.0),
        facing      = facing,
        flag_ff     = ff_val,
        sizebox_alt      = alt_active,
        boxes       = boxes,
        sizebox     = sizebox,
        hb1_debug   = { x0 = hb1.x0, y0 = hb1.y0, x_gro = hb1.x_growth, y_gro = hb1.y_growth }
    }
end

local function capture_state()
    local rom = emu.romname()
    if not rom or not rom:match("samsho2") then
        history = {}
        return
    end

    local machine = manager.machine
    local space = machine and not machine.paused and machine.devices[":maincpu"] and machine.devices[":maincpu"].spaces["program"]
    if not space then
        return
    end

    capture_count = capture_count + 1

    local zoom_raw    = math.max(0.0, math.min(80.0, read_u8_num(space, ZOOM_ADDR)))
    local zoom_factor = 1.0 - (zoom_raw / 80.0) * 0.30

    local objs = {}
    for _, spec in ipairs(OBJ_SPECS) do
        objs[spec.key] = capture_obj_state(space, spec, zoom_factor)
    end

    local p1, p2 = objs.p1, objs.p2
    table.insert(history, 1, {
        frame_num     = capture_count,
        p1_base       = p1.base,
        p2_base       = p2.base,
        p1_pet_base   = objs.p1_pet.base,
        p2_pet_base   = objs.p2_pet.base,
        p1_proj1_base = objs.p1_proj1.base,
        p2_proj1_base = objs.p2_proj1.base,
        p1_proj2_base = objs.p1_proj2.base,
        p2_proj2_base = objs.p2_proj2.base,
        P1_pos_x      = p1.pos_x,
        P1_pos_y      = p1.pos_y,
        P2_pos_x      = p2.pos_x,
        P2_pos_y      = p2.pos_y,
        P1_pet_pos_x  = objs.p1_pet.pos_x,
        P1_pet_pos_y  = objs.p1_pet.pos_y,
        P2_pet_pos_x  = objs.p2_pet.pos_x,
        P2_pet_pos_y  = objs.p2_pet.pos_y,
        P1_life       = p1.life,
        P2_life       = p2.life,
        zoom_factor   = zoom_factor,
        P1_facing     = p1.facing,
        P2_facing     = p2.facing,
        cam_x         = cam_x_addr and read_u16_num(space, cam_x_addr) or 0.0,
        cam_y         = cam_y_addr and read_u16_num(space, cam_y_addr) or 0.0,
        p1_boxes      = p1.boxes,
        p2_boxes      = p2.boxes,
        p1_sizebox    = p1.sizebox,
        p2_sizebox    = p2.sizebox,
        hb1_debug     = p1.hb1_debug,
        objs          = objs
    })

    local max_keep = math.max(frame_delay + 2, 5)
    while #history > max_keep do
        table.remove(history)
    end
end

local function draw_sorted_box(screen, left, top, right, bottom, line_color, fill_color)
    if left > right then left, right = right, left end
    if top > bottom then top, bottom = bottom, top end
    screen:draw_box(left, top, right, bottom, line_color, fill_color)
end

local function draw_obj_snapshot(screen, obj, is_mini)
    if not obj or obj.base == 0 then
        return
    end

    local sx = num(obj.pos_x, 0.0)
    local sy = num(obj.pos_y, 0.0) - num(floor_y, 16.0)
    local f  = num(obj.facing, 1.0)
    local z  = num(obj.zoom_factor, 1.0)

    for _, box in ipairs(obj.boxes) do
        local left  = sx + box.scale * z * (f * box.x0)
        local top   = sy + box.scale * z * box.y0
        local right = left + box.scale * z * (f * box.x_growth)
        local bot   = top + box.scale * z * box.y_growth
        draw_sorted_box(screen, left, top, right, bot, box.line, box.fill)
    end

    local sizebox = obj.sizebox
    if sizebox then
        local growth_x = sizebox.total_w * z * sizebox.dir
        local cy     = sy + sizebox.dy * z
        local growth_y = sizebox.total_h * z
        draw_sorted_box(screen, sx - growth_x, cy - growth_y, sx + growth_x, cy + growth_y, sizebox.line, sizebox.fill)
    end

    local arm = num(is_mini and mini_axis_size or axis_size, 5.0)
    local col = is_mini and colors.mini_axis_color or colors.axis_color
    screen:draw_line(sx - arm, sy, sx + arm, sy, col)
    screen:draw_line(sx, sy - arm, sx, sy + arm, col)
end


--[[
--Debug overlay data
local function render_overlay(screen, s)
    local fy = num(floor_y, 16.0)
    local p1_sy = num(s.P1_pos_y, 0.0) - fy
    local p2_sy = num(s.P2_pos_y, 0.0) - fy
    local pet_sy = num(s.P1_pet_pos_y, 0.0) - fy

    screen:draw_text(10, 12, string.format("P1(%06X) Life:%d Pos:(%d,%d) Scr:(%d,%d) Face:%d", s.p1_base, s.P1_life, s.P1_pos_x, s.P1_pos_y, s.P1_pos_x, p1_sy, s.P1_facing), 0xFFFFFF00, 0x80000000)
    screen:draw_text(10, 20, string.format("P2(%06X) Life:%d Pos:(%d,%d) Scr:(%d,%d) Face:%d", s.p2_base, s.P2_life, s.P2_pos_x, s.P2_pos_y, s.P2_pos_x, p2_sy, s.P2_facing), 0xFF00FFFF, 0x80000000)
    screen:draw_text(10, 28, string.format("+28 Bytes: x0=%d xg=%d y0=%d yg=%d", s.hb1_debug.x0, s.hb1_debug.x_gro, s.hb1_debug.y0, s.hb1_debug.y_gro), 0xFF00FF00, 0x80000000)
    screen:draw_text(10, 36, string.format("Poppy(%06X) Pos:(%d,%d) Scr:(%d,%d) P1 Face:%d", s.p1_pet_base, s.P1_pet_pos_x, s.P1_pet_pos_y, s.P1_pet_pos_x, pet_sy, s.P1_facing), 0xFFFFFF00, 0x80000000)

    if s.objs then
        screen:draw_text(10, 44, string.format("P1 proj1:%06X Proj2:%06X | P2 Proj1:%06X Proj2:%06X | Zoom:%f", s.objs.p1_proj1.base, s.objs.p1_proj2.base, s.objs.p2_proj1.base, s.objs.p2_proj2.base, s.zoom_factor), 0xFFFF66FF, 0x80000000)
    end
    if s.p1_sizebox and s.p2_sizebox and s.objs then
        screen:draw_text(10, 52, string.format("Size Tbl P1:%06X (ff=%02X%s) P2:%06X (ff=%02X%s)", s.p1_sizebox.tbl_addr, s.objs.p1.flag_ff, s.objs.p1.sizebox_alt and "+0C" or "", s.p2_sizebox.tbl_addr, s.objs.p2.flag_ff, s.objs.p2.sizebox_alt and "+0C" or ""), 0xFF00FF00, 0x80000000)
        screen:draw_text(10, 60, string.format("sizebox1 dx=%.1f dy=%.1f sp=(%.0f,%.0f)", s.p1_sizebox.dx, s.p1_sizebox.dy, s.p1_sizebox.x_growth, s.p1_sizebox.y_growth), 0xFF00FF00, 0x80000000)
    end
end
--]]

local function draw_hitboxes()
    local rom = emu.romname()
    if not rom or not rom:match("samsho2") then
        return
    end

    local screen = manager.machine.screens[":screen"]
    if not screen or #history == 0 then
        return
    end

    local s = history[math.min(#history, math.max(1, frame_delay + 1))]
    if not s then
        return
    end

    local ok, err = pcall(function()
        if s.objs then
            for _, spec in ipairs(OBJ_SPECS) do
                draw_obj_snapshot(screen, s.objs[spec.key], spec.mini)
            end
        end
       -- render_overlay(screen, s)
    end)
    if not ok then
        print("draw_hitboxes error: " .. tostring(err))
    end
end

local function install_frame_notifier()
    history = {}
    if manager.machine then
        frame_notifier = emu.add_machine_frame_notifier(capture_state)
    end
end

if manager.machine then
    reset_notifier = emu.add_machine_reset_notifier(install_frame_notifier)
    install_frame_notifier()
end

emu.register_frame_done(draw_hitboxes)