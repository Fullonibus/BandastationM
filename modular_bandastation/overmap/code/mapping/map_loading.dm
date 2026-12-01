/datum/map_config
	/// Optional expedition profile; absent for ordinary station configurations.
	var/list/overmap

/datum/map_config/LoadConfig(filename, error_if_missing)
	. = ..()
	var/list/config = .
	overmap = null
	if(!islist(config))
		return
	var/legacy_key = "space_overmap"
	var/profile
	if("overmap" in config)
		profile = config["overmap"]
		if(legacy_key in config)
			// Map selection also runs during PreInit, before the round logger exists.
			SEND_TEXT(world.log, "Map config [filename] defines both overmap and [legacy_key]. Using overmap.")
	else
		profile = config[legacy_key]
	if(islist(profile))
		overmap = profile

/** Ship and destination loader replacing space instead of stacking over it. */
/datum/map_template/overmap
	should_place_on_top = FALSE

/** Templates initialize their footprint; the traversable vacuum outside it also needs native space gas. */
/datum/map_template/overmap/initTemplateBounds(list/bounds)
	if(bounds)
		for(var/z_level in bounds[MAP_MINZ] to bounds[MAP_MAXZ])
			set_overmap_vacuum(z_level)
	return ..()

/** Initialize vacuum outside a loaded template's footprint. */
/proc/set_overmap_vacuum(z_level)
	var/datum/overmap/work_budget/budget = new
	for(var/turf/open/space/tile in block(locate(1, 1, z_level), locate(world.maxx, world.maxy, z_level)))
		tile.air ||= tile.space_gas
		budget.yield()
