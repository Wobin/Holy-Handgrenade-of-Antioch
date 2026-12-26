local DEFAULT_GRACE = 0.25
local DEFAULT_LINGER = 1
local DEFAULT_DEBOUNCE = 0.3

local Detector = {}
Detector.__index = Detector

Detector.new = function(deps)
	local self = setmetatable({}, Detector)

	self._is_target = deps.is_target
	self._on_reading = deps.on_reading
	self._on_count = deps.on_count
	self._on_stop = deps.on_stop
	self._slots = deps.slots
	self._grace = deps.grace or DEFAULT_GRACE
	self._linger = deps.linger or DEFAULT_LINGER
	self._debounce = deps.debounce or DEFAULT_DEBOUNCE
	self._entries = {}

	return self
end

Detector.entries = function(self)
	return self._entries
end

Detector.slot = function(self, unit)
	local entry = self._entries[unit]

	return entry and entry.slot or nil
end

Detector.phase = function(self, unit)
	local entry = self._entries[unit]

	return entry and entry.phase or nil
end

Detector._put_away = function(self, entry, t)
	if entry.phase == "reading" then
		entry.phase = "pending"
		entry.pending_until = t + self._grace
		entry.released_until = t + self._linger
	elseif entry.phase == "count" then
		entry.holding = false
	end
end

Detector.wield = function(self, unit, slot_name, t)
	local entry = self._entries[unit]

	if entry then
		if slot_name ~= entry.slot then
			self:_put_away(entry, t)
		elseif entry.phase == "pending" then
			entry.phase = "reading"
			entry.pending_until = nil
			entry.released_until = nil
		elseif entry.phase == "released" then
			entry.phase = "reading"
			entry.released_until = nil

			self._on_reading(unit)
		elseif entry.phase == "count" then
			entry.holding = true
		end

		return
	end

	if not self._slots[slot_name] then
		return
	end

	if self._is_target(unit) ~= slot_name then
		return
	end

	self._entries[unit] = {
		phase = "reading",
		holding = true,
		slot = slot_name,
	}

	self._on_reading(unit)
end

Detector.unwield = function(self, unit, slot_name, t)
	local entry = self._entries[unit]

	if entry and slot_name == entry.slot then
		self:_put_away(entry, t)
	end
end

Detector.thrown = function(self, unit, projectile, t)
	local entry = self._entries[unit]

	if not entry then
		return
	end

	if entry.phase == "count" then
		if not entry.holding then
			return
		end

		if t - entry.count_t < self._debounce then
			return
		end
	else
		entry.holding = entry.phase == "reading"
	end

	entry.phase = "count"
	entry.pending_until = nil
	entry.released_until = nil
	entry.count_t = t

	self._on_count(unit, projectile)
end

Detector.update = function(self, t)
	local entries = self._entries

	for unit, entry in pairs(entries) do
		local phase = entry.phase

		if phase == "pending" and t >= entry.pending_until then
			entry.phase = "released"
			entry.pending_until = nil

			self._on_stop(unit)
		elseif phase == "released" and t >= entry.released_until then
			entries[unit] = nil
		end
	end
end

Detector.count_finished = function(self, unit)
	local entry = self._entries[unit]

	if not entry or entry.phase ~= "count" then
		return
	end

	if entry.holding then
		entry.phase = "reading"
		self._on_reading(unit)
	else
		self._entries[unit] = nil
	end
end

Detector.forget = function(self, unit)
	if self._entries[unit] then
		self._entries[unit] = nil
		self._on_stop(unit)
	end
end

Detector.reset = function(self)
	local entries = self._entries

	for unit in pairs(entries) do
		entries[unit] = nil
		self._on_stop(unit)
	end
end

return Detector
