local mod = get_mod("Holy Handgrenade of Antioch")

local function numeric(setting_id, default_value, min, max)
	return {
		setting_id = setting_id,
		type = "numeric",
		default_value = default_value,
		range = { min, max },
		decimals_number = 0,
	}
end

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	allow_rehooking = true,
	options = {
		widgets = {
			numeric("hhga_volume", 100, 0, 200),
			{
				setting_id = "hhga_teammates",
				type = "checkbox",
				default_value = true,
			},
			numeric("hhga_max_distance", 40, 5, 100),
		},
	},
}
