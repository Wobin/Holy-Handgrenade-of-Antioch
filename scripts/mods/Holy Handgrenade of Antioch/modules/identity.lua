local type = type

local ABILITY_TYPES = { "combat_ability", "grenade_ability" }
local SLOT_BY_ABILITY_TYPE = {
	combat_ability = "slot_combat_ability",
	grenade_ability = "slot_grenade_ability",
}

local Identity = {}

Identity.SLOTS = {}

for i = 1, #ABILITY_TYPES do
	Identity.SLOTS[SLOT_BY_ABILITY_TYPE[ABILITY_TYPES[i]]] = true
end

local function equipped_abilities(ability_extension)
	if not ability_extension or type(ability_extension.equipped_abilities) ~= "function" then
		return nil
	end

	local equipped = ability_extension:equipped_abilities()

	if type(equipped) ~= "table" then
		return nil
	end

	return equipped
end

local function ability_name(equipped, ability_type)
	local ability = equipped[ability_type]

	return type(ability) == "table" and ability.name or nil
end

Identity.target_slot = function(ability_extension, target)
	local equipped = equipped_abilities(ability_extension)

	if not equipped then
		return nil
	end

	if target ~= nil then
		for i = 1, #ABILITY_TYPES do
			local ability_type = ABILITY_TYPES[i]

			if ability_name(equipped, ability_type) == target then
				return SLOT_BY_ABILITY_TYPE[ability_type]
			end
		end
	end

	return nil
end

return Identity
