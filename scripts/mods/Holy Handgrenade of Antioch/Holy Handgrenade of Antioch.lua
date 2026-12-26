local mod = get_mod("Holy Handgrenade of Antioch")
mod.version = mod.get_metadata and mod:get_metadata("version") or "unknown"

local Detector = mod:io_dofile("Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/modules/detector")
local Broadcaster = mod:io_dofile("Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/modules/broadcaster")
local Identity = mod:io_dofile("Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/modules/identity")

local SANCTIFICATION_ABILITY = "dauntless_holy_grenade"
local SANCTIFICATION_PROJECTILE = "holy_grenade"
local TICK_INTERVAL = 0.25
local DUPLICATE_DISTANCE_SQUARED = 25

local next = next
local pairs = pairs
local type = type

local settings = {}
local forget_buffer = {}

local detector = nil
local broadcaster = nil
local in_level = false
local active = false
local tick_elapsed = 0

-- Settings

local function refresh_settings()
	settings.volume = mod:get("hhga_volume") or 100
	settings.teammates = mod:get("hhga_teammates") ~= false
	settings.max_distance = mod:get("hhga_max_distance") or 40
end

refresh_settings()

-- Unit helpers

local function unit_alive(unit)
	return unit ~= nil and Unit.alive(unit)
end

local function local_player_unit()
	local player = Managers.player and Managers.player:local_player_safe(1)

	return player and player.player_unit
end

local function is_local(unit)
	return unit == local_player_unit()
end

local function allowed(unit)
	return settings.teammates or is_local(unit)
end

local function ability_extension(unit)
	if not unit_alive(unit) then
		return nil
	end

	return ScriptUnit.has_extension(unit, "ability_system")
end

local function is_target(unit)
	if not allowed(unit) then
		return nil
	end

	local ext = ability_extension(unit)

	if not ext then
		return nil
	end

	return Identity.target_slot(ext, SANCTIFICATION_ABILITY)
end

local function wielded_slot(unit)
	local ext = ScriptUnit.has_extension(unit, "visual_loadout_system")

	if not ext then
		return nil
	end

	return ext._locally_wielded_slot or ext._wielded_slot
end

local function held_grenade(unit)
	if not unit_alive(unit) then
		return nil
	end

	local slot = detector and detector:slot(unit)

	if not slot then
		return nil
	end

	local ext = ScriptUnit.has_extension(unit, "visual_loadout_system")

	if not ext or not ext.unit_3p_from_slot then
		return nil
	end

	return ext:unit_3p_from_slot(slot) or nil
end

local function position_of(unit)
	if not unit_alive(unit) then
		return nil
	end

	local position = Unit.world_position(unit, 1)

	return position.x, position.y, position.z
end

local function make_position(x, y, z)
	return Vector3(x, y, z)
end

local function far_apart(unit_a, unit_b)
	if not unit_alive(unit_a) or not unit_alive(unit_b) then
		return false
	end

	local distance_squared = Vector3.distance_squared(Unit.world_position(unit_a, 1), Unit.world_position(unit_b, 1))

	return distance_squared > DUPLICATE_DISTANCE_SQUARED
end

local function gameplay_time()
	local time_manager = Managers.time

	if time_manager and time_manager:has_timer("gameplay") then
		return time_manager:time("gameplay")
	end

	return nil
end

local function clock()
	local time_manager = Managers.time

	if time_manager and time_manager:has_timer("main") then
		return time_manager:time("main")
	end

	return 0
end

-- Wiring

local function stop_everything()
	if detector then
		detector:reset()
	end

	if broadcaster then
		broadcaster:stop_all()
	end
end

local function build(sa)
	broadcaster = Broadcaster.new({
		sa = sa,
		settings = settings,
		unit_alive = unit_alive,
		is_local = is_local,
		reading_source = held_grenade,
		position_of = position_of,
		make_position = make_position,
		now = clock,
		on_count_finished = function(unit)
			if detector then
				detector:count_finished(unit)
			end
		end,
		log = function(fmt, ...)
			mod:info(fmt, ...)
		end,
	})

	detector = Detector.new({
		is_target = is_target,
		slots = Identity.SLOTS,
		on_reading = function(unit)
			broadcaster:play_reading(unit)
		end,
		on_count = function(unit, projectile)
			if not broadcaster:play_count(unit, projectile) then
				detector:count_finished(unit)
			end
		end,
		on_stop = function(unit)
			broadcaster:stop(unit)
		end,
	})
end

local function start()
	if broadcaster then
		return true
	end

	local sa = get_mod("SimpleAudio")

	if not sa or type(sa.play_file) ~= "function" or type(sa.stop_file) ~= "function" or type(sa.set_position) ~= "function" then
		mod:error(mod:localize("hhga_simpleaudio_missing"))

		return false
	end

	build(sa)

	return true
end

local function seed()
	if not active or not detector or not in_level then
		return
	end

	local t = gameplay_time()
	local player_manager = Managers.player

	if not t or not player_manager then
		return
	end

	for _, player in pairs(player_manager:players()) do
		local unit = player.player_unit

		if unit_alive(unit) and detector:phase(unit) == nil then
			local slot_name = wielded_slot(unit)

			if slot_name then
				detector:wield(unit, slot_name, t)
			end
		end
	end
end

local function forget_teammates()
	local count = 0

	for unit in pairs(detector:entries()) do
		if not is_local(unit) then
			count = count + 1
			forget_buffer[count] = unit
		end
	end

	for i = 1, count do
		detector:forget(forget_buffer[i])

		forget_buffer[i] = nil
	end

	broadcaster:apply_teammate_toggle()
end

local function forget_dead()
	local count = 0

	for unit in pairs(detector:entries()) do
		if not unit_alive(unit) then
			count = count + 1
			forget_buffer[count] = unit
		end
	end

	for i = 1, count do
		detector:forget(forget_buffer[i])

		forget_buffer[i] = nil
	end
end

local function on_wield(self, slot_name)
	if not active or not detector or not in_level then
		return
	end

	local t = gameplay_time()

	if t then
		detector:wield(self._unit, slot_name, t)
	end
end

local function on_unwield(self, slot_name)
	if not active or not detector or not in_level then
		return
	end

	local t = gameplay_time()

	if t then
		detector:unwield(self._unit, slot_name, t)
	end
end

local function on_projectile(self, extension_init_context, unit, extension_init_data)
	if not active or not detector or not in_level then
		return
	end

	if not extension_init_data or extension_init_data.projectile_template_name ~= SANCTIFICATION_PROJECTILE then
		return
	end

	local owner = extension_init_data.owner_unit

	if owner == nil then
		return
	end

	local phase = detector:phase(owner)

	if phase == nil then
		return
	end

	if phase == "count" and far_apart(owner, unit) then
		return
	end

	local t = gameplay_time()

	if t then
		detector:thrown(owner, unit, t)
	end
end

mod:hook_safe("ProjectileFxExtension", "init", on_projectile)
mod:hook_safe("PlayerUnitVisualLoadoutExtension", "_wield_slot", on_wield)
mod:hook_safe("PlayerUnitVisualLoadoutExtension", "_unwield_slot", on_unwield)
mod:hook_safe("PlayerHuskVisualLoadoutExtension", "wield_slot", on_wield)
mod:hook_safe("PlayerHuskVisualLoadoutExtension", "unwield_slot", on_unwield)

-- Lifecycle

local function sync_in_level()
	local ui = Managers.ui

	in_level = ui ~= nil and ui:get_current_sub_state_name() == "GameplayStateRun"
end

mod.on_all_mods_loaded = function()
	mod:info("Holy Handgrenade of Antioch v%s loaded", tostring(mod.version))

	active = mod:is_enabled()

	if active and start() then
		sync_in_level()
		seed()
	end
end

mod.on_enabled = function(initial_call)
	if initial_call then
		return
	end

	active = true

	if start() then
		stop_everything()
		sync_in_level()
		seed()
	end
end

mod.on_disabled = function()
	active = false

	stop_everything()
end

mod.on_unload = function()
	active = false

	stop_everything()
end

mod.on_game_state_changed = function(status, state_name)
	if status == "enter" then
		in_level = state_name == "GameplayStateRun"

		if in_level then
			seed()
		end
	end

	if status == "exit" and (state_name == "StateGameplay" or state_name == "GameplayStateRun") then
		in_level = false
		stop_everything()
	end
end

mod.on_setting_changed = function()
	refresh_settings()

	if not active or not detector then
		return
	end

	if settings.teammates then
		seed()
	else
		forget_teammates()
	end
end

mod.update = function(dt)
	if not active or not detector then
		return
	end

	local entries = detector:entries()

	if next(entries) == nil then
		return
	end

	local t = gameplay_time()

	if t then
		detector:update(t)
	end

	tick_elapsed = tick_elapsed + (dt or 0)

	if tick_elapsed < TICK_INTERVAL then
		return
	end

	tick_elapsed = 0

	local dead = broadcaster:sweep()

	for i = 1, #dead do
		detector:forget(dead[i])
	end

	forget_dead()

	for unit, entry in pairs(entries) do
		if entry.phase == "reading" and not broadcaster:is_playing(unit) then
			broadcaster:play_reading(unit)
		end
	end
end
