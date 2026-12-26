local AUDIO_DIR = "mods/Holy Handgrenade of Antioch/audio/"
local DECAY = 0
local MIN_DISTANCE = 1
local POSITION_INTERVAL = 0.1
local COUNT_START = 0.6
local RETRY_DELAY = 5
local MISSES_BEFORE_LOST = 2

local pairs = pairs
local tostring = tostring

local Broadcaster = {}
Broadcaster.__index = Broadcaster

Broadcaster.READING = AUDIO_DIR .. "reading.mp3"
Broadcaster.COUNT = AUDIO_DIR .. "count.mp3"

Broadcaster.new = function(deps)
	local self = setmetatable({}, Broadcaster)

	self._sa = deps.sa
	self._settings = deps.settings
	self._unit_alive = deps.unit_alive
	self._reading_source = deps.reading_source
	self._position_of = deps.position_of
	self._make_position = deps.make_position
	self._is_local = deps.is_local
	self._on_count_finished = deps.on_count_finished
	self._log = deps.log
	self._now = deps.now
	self._playing = {}
	self._progress = {}
	self._dead = {}
	self._lost = {}
	self._logged = {}
	self._retry_at = nil

	return self
end

Broadcaster._report = function(self, message)
	if self._logged[message] then
		return
	end

	self._logged[message] = true

	self._log("%s", message)
end

Broadcaster._world_position = function(self, source)
	if source == nil or not self._unit_alive(source) then
		return nil
	end

	local x, y, z = self._position_of(source)

	if x == nil then
		return nil
	end

	return self._make_position(x, y, z)
end

Broadcaster._reading_resolver = function(self, unit)
	local reading_source = self._reading_source

	return function()
		local source = reading_source and reading_source(unit)

		return self:_world_position(source) or self:_world_position(unit)
	end
end

Broadcaster._count_resolver = function(self, unit, projectile)
	local unit_alive = self._unit_alive
	local position_of = self._position_of
	local make_position = self._make_position
	local x, y, z = nil, nil, nil

	return function()
		if projectile ~= nil and unit_alive(projectile) then
			local px, py, pz = position_of(projectile)

			if px ~= nil then
				x, y, z = px, py, pz
			end
		end

		if x ~= nil then
			return make_position(x, y, z)
		end

		return self:_world_position(unit)
	end
end

Broadcaster._finish = function(self, unit, entry)
	if self._playing[unit] ~= entry then
		return
	end

	self._playing[unit] = nil

	if entry.is_reading then
		self._progress[unit] = nil
		self:play_reading(unit)
	else
		self._on_count_finished(unit)
	end
end

Broadcaster._play = function(self, unit, path, is_count, resolve, start)
	self:stop(unit)

	local now = self._now() or 0

	if self._retry_at and now < self._retry_at then
		return false
	end

	local sa = self._sa
	local settings = self._settings
	local set_position = sa.set_position
	local max_distance = settings.max_distance
	local since_update = 0
	local entry = { pid = nil, is_reading = not is_count, start = start or 0, elapsed = 0, misses = 0 }
	local start_source = resolve()

	local pid = sa.play_file(path, {
		audio_type = "sfx",
		volume = settings.volume,
		pos = start,
		on_update = function(play_id, dt)
			entry.elapsed = entry.elapsed + dt
			since_update = since_update + dt

			if since_update < POSITION_INTERVAL then
				return
			end

			since_update = 0

			local source = resolve()

			if source ~= nil then
				if set_position(play_id, source, DECAY, MIN_DISTANCE, max_distance) == false then
					self:_report("set_position failed")
				end
			end
		end,
		on_finished = function()
			self:_finish(unit, entry)
		end,
	}, start_source, DECAY, MIN_DISTANCE, max_distance)

	if not pid then
		self._retry_at = now + RETRY_DELAY

		if not is_count then
			self._progress[unit] = nil
		end

		self:_report("play_file failed for " .. tostring(path) .. ": " .. tostring(pid))

		return false
	end

	self._retry_at = nil
	entry.pid = pid
	self._playing[unit] = entry

	return true
end

Broadcaster.play_reading = function(self, unit)
	return self:_play(unit, Broadcaster.READING, false, self:_reading_resolver(unit), self._progress[unit])
end

Broadcaster.play_count = function(self, unit, projectile)
	return self:_play(unit, Broadcaster.COUNT, true, self:_count_resolver(unit, projectile), COUNT_START)
end

Broadcaster.is_playing = function(self, unit)
	return self._playing[unit] ~= nil
end

Broadcaster.stop = function(self, unit)
	local entry = self._playing[unit]

	if not entry then
		return
	end

	self._playing[unit] = nil

	if entry.is_reading then
		self._progress[unit] = entry.start + entry.elapsed
	end

	self._sa.stop_file(entry.pid)
end

Broadcaster.stop_all = function(self)
	local playing = self._playing
	local progress = self._progress
	local logged = self._logged

	for unit in pairs(playing) do
		self:stop(unit)
	end

	for unit in pairs(progress) do
		progress[unit] = nil
	end

	for message in pairs(logged) do
		logged[message] = nil
	end

	self._retry_at = nil
end

Broadcaster._sweep_lost = function(self)
	local is_file_playing = self._sa.is_file_playing

	if not is_file_playing then
		return
	end

	local lost = self._lost
	local playing = self._playing
	local count = 0

	for unit, entry in pairs(playing) do
		if not is_file_playing(entry.pid) then
			entry.misses = entry.misses + 1

			if entry.misses >= MISSES_BEFORE_LOST then
				count = count + 1
				lost[count] = unit
			end
		else
			entry.misses = 0
		end
	end

	for i = 1, count do
		local unit = lost[i]
		local entry = playing[unit]

		lost[i] = nil

		if entry then
			self:stop(unit)

			if entry.is_reading then
				self:play_reading(unit)
			else
				self._on_count_finished(unit)
			end
		end
	end
end

Broadcaster.sweep = function(self)
	local dead = self._dead
	local unit_alive = self._unit_alive
	local progress = self._progress
	local count = 0

	for i = #dead, 1, -1 do
		dead[i] = nil
	end

	for unit in pairs(self._playing) do
		if not unit_alive(unit) then
			count = count + 1
			dead[count] = unit
		end
	end

	for i = 1, count do
		self:stop(dead[i])
	end

	for unit in pairs(progress) do
		if not unit_alive(unit) then
			progress[unit] = nil
		end
	end

	self:_sweep_lost()

	return dead
end

Broadcaster.apply_teammate_toggle = function(self)
	local stopped = {}

	if self._settings.teammates then
		return stopped
	end

	local is_local = self._is_local

	for unit in pairs(self._playing) do
		if not is_local(unit) then
			stopped[#stopped + 1] = unit
		end
	end

	for i = 1, #stopped do
		self:stop(stopped[i])
	end

	return stopped
end

return Broadcaster
