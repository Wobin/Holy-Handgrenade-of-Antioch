return {
	run = function()
		fassert(rawget(_G, "new_mod"), "`Holy Handgrenade of Antioch` encountered an error loading the Darktide Mod Framework.")

		new_mod("Holy Handgrenade of Antioch", {
			mod_script       = "Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/Holy Handgrenade of Antioch",
			mod_data         = "Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/Holy Handgrenade of Antioch_data",
			mod_localization = "Holy Handgrenade of Antioch/scripts/mods/Holy Handgrenade of Antioch/Holy Handgrenade of Antioch_localization",
		})
	end,
	packages = {},
	load_after = {
		"SimpleAudio",
	},
}
