/** Ship templates reserve every deck before native loading initializes the map. */
/datum/map_template/stationtrauma_space/ship
	/// Number of contiguous decks declared by the source map.
	var/depth = 0
	/// Source coordinates must start at one and fit the existing world dimensions.
	var/valid_source_bounds = FALSE
	/// Exact managed levels reserved for this load, including an empty deck.
	var/list/loaded_levels = list()
	/// The exact mobile port created by this template, retained until the load is accepted or withdrawn.
	var/datum/weakref/loaded_vessel_ref
	/// Placement can move the hull before the final crew or permission check.
	var/turf/loaded_vessel_origin
	var/loaded_vessel_direction
	/// Exact movable identities, including initialized locker stock, retained until the load commits or rolls back.
	var/list/mapped_contents
	/// Native centered footprint captured before loading can yield or expand the world.
	var/loaded_min_x
	var/loaded_min_y
	/// Validated single-deck hulls can reuse a cleaned staging level after a rejected load.
	var/reuse_dispatch_level = FALSE

/datum/map_template/stationtrauma_space/ship/Destroy()
	loaded_vessel_ref = null
	loaded_vessel_origin = null
	mapped_contents = null
	loaded_levels?.Cut()
	loaded_levels = null
	return ..()

/datum/map_template/stationtrauma_space/ship/preload_size(path, cache = FALSE)
	var/list/bounds = ..()
	if(!bounds)
		return
	depth = bounds[MAP_MAXZ]
	valid_source_bounds = bounds[MAP_MINX] == 1 && bounds[MAP_MINY] == 1 && bounds[MAP_MINZ] == 1 \
		&& ISINTEGER(width) && width > 0 && width <= world.maxx \
		&& ISINTEGER(height) && height > 0 && height <= world.maxy && ISINTEGER(depth) && depth > 0
	return bounds

/datum/map_template/stationtrauma_space/ship/load_new_z(secret = FALSE)
	if(!valid_source_bounds)
		log_mapping("Overmap ship template [mappath] requires valid bounds starting at 1,1,1 within the world dimensions")
		return null
	loaded_levels = list()
	loaded_min_x = round((world.maxx - width) / 2) + 1
	loaded_min_y = round((world.maxy - height) / 2) + 1
	var/datum/space_level/first_level
	for(var/deck in 1 to depth)
		var/list/traits = secret ? ZTRAITS_AWAY_SECRET : ZTRAITS_AWAY
		if(deck > 1)
			traits[ZTRAIT_DOWN] = TRUE
		if(deck < depth)
			traits[ZTRAIT_UP] = TRUE
		var/level_name = depth == 1 ? name : "[name] — палуба [deck]"
		var/datum/space_level/level
		if(reuse_dispatch_level && depth == 1)
			var/staging_z = SSovermap.take_dispatch_level()
			if(staging_z)
				level = SSmapping.get_level(staging_z)
		if(level)
			clear_atmos_for_load(locate(loaded_min_x, loaded_min_y, level.z_value))
		else
			// Public managed decks need their space area indexed before mapping or rollback can yield.
			level = SSmapping.add_new_zlevel(level_name, traits)
		loaded_levels += level.z_value
		if(!first_level)
			first_level = level
		if(level.z_value != first_level.z_value + deck - 1)
			log_mapping("Overmap ship [mappath] could not reserve contiguous managed decks")
			discard_loaded_ship()
			return null
	var/datum/parsed_map/parsed = load_map(
		file(mappath),
		loaded_min_x,
		loaded_min_y,
		first_level.z_value,
		no_changeturf = (SSatoms.initialized == INITIALIZATION_INSSATOMS),
		place_on_top = should_place_on_top,
	)
	var/list/bounds = parsed?.bounds
	if(!bounds)
		discard_loaded_ship()
		return null
	// Keep the parser's original roots even if a later initialization step stops partway through.
	capture_mapped_contents(partial = TRUE)
	// ChangeTurf can inherit vacuum from the destination instead of the mapped deck material.
	for(var/turf/tile as anything in block(bounds[MAP_MINX], bounds[MAP_MINY], bounds[MAP_MINZ], bounds[MAP_MAXX], bounds[MAP_MAXY], bounds[MAP_MAXZ]))
		if(tile.baseturfs == /turf/baseturf_bottom || tile.baseturfs == /turf/open/space)
			tile.baseturfs = initial(tile.baseturfs)
		CHECK_TICK
	require_area_resort()
	initTemplateBounds(bounds)
	capture_mapped_contents()
	for(var/z_level in loaded_levels)
		smooth_zlevel(z_level)
	log_game("Overmap ship [name] loaded on [depth] managed decks starting at [loaded_min_x],[loaded_min_y],[first_level.z_value]")
	return first_level

/// Capture the entire private map before exposing a port to placement, including templates without a mobile marker.
/datum/map_template/stationtrauma_space/ship/proc/capture_mapped_contents(partial = FALSE)
	PRIVATE_PROC(TRUE)
	mapped_contents = list()
	for(var/z_level in loaded_levels)
		for(var/turf/tile as anything in block(locate(loaded_min_x, loaded_min_y, z_level), locate(loaded_min_x + width - 1, loaded_min_y + height - 1, z_level)))
			var/list/contents = tile.contents.Copy()
			for(var/index = 1, index <= length(contents), index++)
				var/atom/movable/content = contents[index]
				var/mob/occupant = content
				if(QDELETED(content) || (istype(occupant) && (occupant.mind || occupant.client || isobserver(occupant))))
					continue
				// A stopped parser left its atoms awaiting initialization. Existing objects on that deck are external.
				if(partial && (content.flags_1 & INITIALIZED_1))
					continue
				mapped_contents[content] = TRUE
				contents += content.contents

/// A mapped fixture's built-in emergency cell can first materialize when rollback removes its APC.
/datum/map_template/stationtrauma_space/ship/proc/owns_movable(atom/movable/content)
	PRIVATE_PROC(TRUE)
	if(mapped_contents[content])
		return TRUE
	var/obj/machinery/light/fixture = content.loc
	return istype(fixture) && mapped_contents[fixture] && fixture.cell == content

/// Protect whole foreign subtrees before native Destroy recursively deletes a mapped container's contents.
/datum/map_template/stationtrauma_space/ship/proc/release_foreign_contents(atom/movable/root)
	PRIVATE_PROC(TRUE)
	var/turf/drop = get_turf(root) || loaded_vessel_origin || locate(loaded_min_x, loaded_min_y, loaded_levels[1])
	if(!drop || !length(root.contents))
		return
	var/list/containers = list(root)
	for(var/index = 1, index <= length(containers), index++)
		var/atom/movable/container = containers[index]
		for(var/atom/movable/child as anything in container.contents.Copy())
			if(!owns_movable(child))
				child.forceMove(drop)
			else if(length(child.contents))
				containers += child

/// Remove only original identities, even when their container or physical deck changed during placement.
/datum/map_template/stationtrauma_space/ship/proc/remove_mapped_contents(obj/docking_port/mobile/stationtrauma_space/vessel)
	PRIVATE_PROC(TRUE)
	if(isnull(mapped_contents))
		capture_mapped_contents(partial = TRUE)
	var/datum/stationtrauma_work_budget/budget = new
	for(var/atom/movable/content as anything in mapped_contents)
		// Disconnect mapped fixtures before removing any support which would deconstruct them into loose parts.
		if(!QDELETED(content) && HAS_TRAIT(content, TRAIT_WALLMOUNTED))
			qdel(content.GetComponent(/datum/component/atom_mounted))
	// A mapped animal taken over by a player must keep its body and inventory.
	for(var/mob/occupant in mapped_contents.Copy())
		if(occupant.mind || occupant.client || isobserver(occupant))
			mapped_contents -= occupant.get_all_contents()
	for(var/atom/movable/content as anything in mapped_contents)
		budget.yield()
		if(content != vessel && !QDELETED(content))
			release_foreign_contents(content)
			qdel(content, force = TRUE)
	mapped_contents.Cut()

/// Both charts must stop offering the hull before physical rollback can yield.
/datum/map_template/stationtrauma_space/ship/proc/unpublish_loaded_vessel()
	var/obj/docking_port/mobile/stationtrauma_space/vessel = loaded_vessel_ref?.resolve()
	if(vessel?.overmap_ship?.is_registered())
		vessel.overmap_ship.withdraw()
	if(vessel?.registered)
		vessel.unregister()

/// Return any relocated hull and remove its exact mobile port before sweeping the template's decks.
/datum/map_template/stationtrauma_space/ship/proc/withdraw_loaded_vessel()
	unpublish_loaded_vessel()
	var/obj/docking_port/mobile/stationtrauma_space/vessel = loaded_vessel_ref?.resolve()
	if(!vessel)
		return
	vessel.release_rejected_away_crew()
	var/restore_at_berth = FALSE
	if(get_turf(vessel) != loaded_vessel_origin || vessel.dir != loaded_vessel_direction)
		try
			SSovermap.return_ship_to_flight_berth(list(src), vessel)
		catch(var/exception/return_failure)
			log_mapping("Could not return rejected overmap ship [mappath]: [return_failure] at [return_failure.file]:[return_failure.line]")
		if(get_turf(vessel) != loaded_vessel_origin || vessel.dir != loaded_vessel_direction)
			reuse_dispatch_level = FALSE
			restore_at_berth = TRUE
	loaded_vessel_ref = null
	remove_mapped_contents(vessel)
	if(restore_at_berth)
		try
			remove_placed_hull(vessel)
		catch(var/exception/surface_failure)
			log_mapping("Could not remove the rejected overmap hull [mappath] from its berth: [surface_failure] at [surface_failure.file]:[surface_failure.line]")
	try
		release_foreign_contents(vessel)
		qdel(vessel, force = TRUE)
	catch(var/exception/failure)
		log_mapping("Could not withdraw overmap ship [mappath]: [failure] at [failure.file]:[failure.line]")

/// The original berth can become obstructed. Restore only the layers recorded for this hull at its current dock.
/datum/map_template/stationtrauma_space/ship/proc/remove_placed_hull(obj/docking_port/mobile/stationtrauma_space/vessel)
	PRIVATE_PROC(TRUE)
	var/obj/docking_port/stationary/berth = vessel.get_docked()
	var/area/fallback = GLOB.areas_by_type[berth?.area_type || SHUTTLE_DEFAULT_UNDERLYING_AREA]
	for(var/turf/tile as anything in vessel.return_ordered_turfs(vessel.x, vessel.y, vessel.z, vessel.dir))
		if(!tile || !vessel.shuttle_areas[get_area(tile)])
			continue
		var/datum/stationtrauma_dock_surface/surface = vessel.docking_surfaces[tile]
		var/has_layer = vessel.has_docking_layer(tile)
		if(!has_layer && !surface && !vessel.underlying_areas_by_turf[tile])
			continue
		var/area/below = surface?.surface_area || vessel.underlying_areas_by_turf[tile] || fallback
		if(below)
			tile.change_area(get_area(tile), below)
		if(has_layer)
			var/depth = length(tile.baseturfs) - vessel.docking_layer_indices[tile] + 1
			tile.ScrapeAway(depth)
			surface?.restore(tile)

/** Clear a rejected map only on this template's reserved levels and original footprint. */
/datum/map_template/stationtrauma_space/ship/proc/discard_loaded_ship()
	if(!length(loaded_levels))
		return
	withdraw_loaded_vessel()
	remove_mapped_contents()
	var/list/levels = loaded_levels.Copy()
	loaded_levels.Cut()
	var/area/space/exterior = GLOB.areas_by_type[/area/space]
	if(QDELETED(exterior))
		exterior = new /area/space
	var/list/areas = list()
	var/datum/stationtrauma_work_budget/budget = new
	for(var/z_level in levels)
		for(var/turf/tile as anything in block(locate(loaded_min_x, loaded_min_y, z_level), locate(loaded_min_x + width - 1, loaded_min_y + height - 1, z_level)))
			budget.yield()
			areas |= get_area(tile)
			// Replace only the geometry. Native empty() would also delete anything that arrived after map init.
			var/turf/open/space/vacuum = tile.ChangeTurf(/turf/open/space, /turf/baseturf_bottom, CHANGETURF_FORCEOP | CHANGETURF_NO_AREA_CHANGE | CHANGETURF_IGNORE_AIR)
			SSair.remove_from_active(vacuum)
			CALCULATE_ADJACENT_TURFS(vacuum, KILL_EXCITED)
			vacuum.change_area(get_area(vacuum), exterior)
			vacuum.air ||= vacuum.space_gas
	if(reuse_dispatch_level && length(levels) == 1)
		var/staging_z = levels[1]
		// Sector attachment adopts the vacuum outside the map footprint too.
		for(var/turf/open/space/tile in block(locate(1, 1, staging_z), locate(world.maxx, world.maxy, staging_z)))
			budget.yield()
			var/area/old_area = get_area(tile)
			if(istype(old_area, /area/space/stationtrauma_space_home))
				areas |= old_area
				tile.change_area(old_area, exterior)
		if(SSovermap.dispatch_level_is_empty(staging_z))
			SSovermap.release_dispatch_level(staging_z)
	for(var/area/old_area as anything in areas)
		if(old_area != exterior && !QDELETED(old_area) && !old_area.has_contained_turfs())
			qdel(old_area)
	exterior.reg_in_areas_in_z()
	require_area_resort()

/datum/controller/subsystem/overmap
	/// The same lock covers an in-flight operation even if the master replaces this subsystem.
	VAR_PRIVATE/static/loading_ship_template = FALSE
	/// Clean flight level available for the next one-deck delivery across subsystem recovery.
	VAR_PRIVATE/static/dispatch_staging_level

/// Whether another ship load currently owns the native loader.
/datum/controller/subsystem/overmap/proc/is_loading_ship()
	return loading_ship_template

/// A staged level belongs to one loading attempt until cleanup returns it.
/datum/controller/subsystem/overmap/proc/take_dispatch_level()
	if(dispatch_staging_level && dispatch_level_is_empty(dispatch_staging_level))
		. = dispatch_staging_level
	dispatch_staging_level = null

/// Recheck on handoff and acquisition, since a player or an item may reach a previously clean deck.
/datum/controller/subsystem/overmap/proc/dispatch_level_is_empty(z_level)
	for(var/turf/tile as anything in Z_TURFS(z_level))
		for(var/atom/movable/content as anything in tile)
			if(!QDELETED(content) && !istype(content, /atom/movable/lighting_object))
				return FALSE
	return TRUE

/// Make the cleaned deck available for a subsequent one-deck template.
/datum/controller/subsystem/overmap/proc/release_dispatch_level(z_level)
	dispatch_staging_level = z_level

/// Hold the native loader through validation, placement and any yielding cleanup.
/datum/controller/subsystem/overmap/proc/run_ship_load(datum/callback/operation)
	PRIVATE_PROC(TRUE)
	if(loading_ship_template)
		return null
	loading_ship_template = TRUE
	try
		. = operation.Invoke()
	catch(var/exception/failure)
		loading_ship_template = FALSE
		throw failure
	loading_ship_template = FALSE

/// Create a fresh hull for the starting fleet or for a delivery with its own reserved berth.
/datum/controller/subsystem/overmap/proc/create_ship_from_template(map_path, attach_to_sector = FALSE, datum/callback/place_ship, list/pending_templates)
	return run_ship_load(CALLBACK(src, PROC_REF(load_new_ship), map_path, attach_to_sector, place_ship, null, pending_templates))

/// A failed crew draw owns these deliveries and must finish rolling them back even if another load is running.
/datum/controller/subsystem/overmap/proc/rollback_ship_templates(list/pending_templates)
	if(!length(pending_templates))
		return
	UNTIL(!loading_ship_template)
	SSovermap.run_ship_load(CALLBACK(SSovermap, PROC_REF(discard_ship_templates), pending_templates))

/// Withdraw every rejected hull from the native and sector registries before the first deck sweep can yield.
/datum/controller/subsystem/overmap/proc/discard_ship_templates(list/pending_templates)
	PRIVATE_PROC(TRUE)
	for(var/datum/map_template/stationtrauma_space/ship/template as anything in pending_templates)
		template.unpublish_loaded_vessel()
	for(var/datum/map_template/stationtrauma_space/ship/template as anything in pending_templates)
		template.withdraw_loaded_vessel()
	for(var/datum/map_template/stationtrauma_space/ship/template as anything in pending_templates)
		var/map_path = template.mappath
		try
			template.discard_loaded_ship()
		catch(var/exception/failure)
			log_mapping("Could not clean rejected overmap ship [map_path]: [failure] at [failure.file]:[failure.line]")
		try
			qdel(template)
		catch(var/exception/disposal_failure)
			log_mapping("Could not dispose of rejected overmap template [map_path]: [disposal_failure] at [disposal_failure.file]:[disposal_failure.line]")
	pending_templates.Cut()

/** Keep loading and optional midround sector attachment inside the same rejected-template cleanup boundary. */
/datum/controller/subsystem/overmap/proc/load_new_ship(map_path, attach_to_sector = FALSE, datum/callback/place_ship, datum/callback/validate_ship, list/pending_templates, away_instance_slot = 0, spawn_in_flight = FALSE)
	PRIVATE_PROC(TRUE)
	var/datum/map_template/stationtrauma_space/ship/template = new(map_path, "Overmap ship")
	template.reuse_dispatch_level = !!(place_ship || validate_ship)
	var/datum/roundstart_away_mission/mission = away_instance_slot ? away_mission_for_template(map_path) : null
	var/obj/docking_port/mobile/stationtrauma_space/vessel
	var/exception/load_failure
	try
		vessel = template.load_ship()
		if(vessel)
			var/datum/overmap/ship/ship = vessel.get_overmap_ship()
			ship.source_template = map_path
			ship.away_instance_slot = away_instance_slot
			if(away_instance_slot > 1)
				vessel.overmap_y += (away_instance_slot - 1) * ST_SPACE_DOCK_RANGE
		if(vessel && attach_to_sector)
			var/datum/stationtrauma_overmap_sector/space/sector = get_sector(vessel.overmap_sector)
			var/datum/callback/accept_ship = CALLBACK(src, PROC_REF(validate_template_ship), mission, validate_ship)
			if(!sector?.ready || !register_ship(vessel, sector, defer_starting_dock = spawn_in_flight || !!place_ship, place_ship = place_ship, validate_ship = accept_ship, undo_placement = CALLBACK(src, PROC_REF(return_ship_to_flight_berth), list(template))))
				log_mapping("Overmap ship [map_path] failed registration, placement or validation")
				vessel = null
		if(vessel && mission)
			vessel.draw_away_ship_name(mission.ship_names)
	catch(var/exception/failure)
		load_failure = failure
		if(vessel && !(vessel.z in template.loaded_levels))
			template.reuse_dispatch_level = FALSE
		vessel = null
	if(!vessel)
		try
			template.discard_loaded_ship()
		catch(var/exception/cleanup_failure)
			load_failure ||= cleanup_failure
	if(vessel && pending_templates)
		pending_templates += template
	else
		qdel(template)
	if(load_failure)
		throw load_failure
	return vessel

/// Validate the assigned native ID and the current instance limit before a crew claim can consume a seat.
/datum/controller/subsystem/overmap/proc/validate_template_ship(datum/roundstart_away_mission/mission, datum/callback/validate_ship, obj/docking_port/mobile/stationtrauma_space/vessel)
	PRIVATE_PROC(TRUE)
	for(var/obj/docking_port/stationary/stationtrauma_space_station/slot in SSshuttle.stationary_docking_ports)
		if((slot.z in vessel.owned_z_levels) && slot.host_ship_id && slot.host_ship_id != vessel.shuttle_id)
			return FALSE
	if(mission && !mission.can_register_ship(vessel))
		return FALSE
	if(validate_ship && !validate_ship.Invoke(vessel))
		return FALSE
	return !mission || mission.can_register_ship(vessel)

/// A rollback may carry the original hull home only while its passengers and cargo still belong to this template.
/datum/map_template/stationtrauma_space/ship/proc/can_return_mapped_hull(obj/docking_port/mobile/stationtrauma_space/vessel)
	if(QDELETED(vessel) || loaded_vessel_ref?.resolve() != vessel)
		return FALSE
	var/obj/docking_port/stationary/current_berth = vessel.get_docked()
	for(var/turf/tile as anything in vessel.return_ordered_turfs(vessel.x, vessel.y, vessel.z, vessel.dir))
		if(!tile || !vessel.shuttle_areas[get_area(tile)])
			continue
		for(var/atom/movable/content in tile.get_all_contents())
			// These native objects stay on their own turf during shuttle movement.
			if(QDELETED(content) || content == current_berth || istype(content, /atom/movable/lighting_object) || istype(content, /obj/effect/abstract/z_holder))
				continue
			var/mob/occupant = content
			if(!owns_movable(content) || (istype(occupant) && (occupant.mind || occupant.client || isobserver(occupant))))
				return FALSE
	return TRUE

/// Check again at native takeoff after its yielding preflight. A foreign passenger stays at the original dock.
/datum/controller/subsystem/overmap/proc/return_ship_to_flight_berth(list/templates, obj/docking_port/mobile/stationtrauma_space/vessel)
	var/datum/stationtrauma_overmap/space/navigation = vessel.overmap_ship?.navigation
	var/obj/docking_port/stationary/flight_berth = navigation?.flight_berth
	if(QDELETED(flight_berth) || get_turf(vessel) == get_turf(flight_berth))
		return TRUE
	for(var/datum/map_template/stationtrauma_space/ship/template as anything in templates)
		if(template.loaded_vessel_ref?.resolve() == vessel)
			if(!template.can_return_mapped_hull(vessel))
				return FALSE
			return navigation.relocate(flight_berth, before_takeoff = CALLBACK(template, TYPE_PROC_REF(/datum/map_template/stationtrauma_space/ship, can_return_mapped_hull), vessel))
	return navigation.relocate(flight_berth)

/** Server-owned ship files offered alongside the ordinary lazy templates. */
/datum/controller/subsystem/overmap/proc/ship_template_choices()
	var/map_directory = "_maps/map_files/overmap_ships/"
	var/list/choices = list()
	for(var/file_name in sort_list(flist(map_directory)))
		if(copytext(file_name, -4) == ".dmm")
			choices["Overmap — [copytext(file_name, 1, -4)]"] = "[map_directory][file_name]"
	return choices

/** Reuse a live template instance or load and attach it after sectors are ready. */
/datum/controller/subsystem/overmap/proc/load_ship_template(map_path, datum/callback/validate_ship, list/pending_templates, new_instance = FALSE, admin_spawn = FALSE)
	return run_ship_load(CALLBACK(src, PROC_REF(load_catalog_ship), map_path, validate_ship, pending_templates, new_instance, admin_spawn))

/// Apply catalog and instance policy while the requested hull is being selected or created.
/datum/controller/subsystem/overmap/proc/load_catalog_ship(map_path, datum/callback/validate_ship, list/pending_templates, new_instance, admin_spawn)
	PRIVATE_PROC(TRUE)
	var/allowed = FALSE
	var/list/choices = ship_template_choices()
	for(var/label in choices)
		if(choices[label] == map_path)
			allowed = TRUE
			break
	if(!allowed || !initialized || loading_sectors || !has_sectors())
		return null
	// Explicit admin loads are independent of the round's away-mission selection.
	var/datum/roundstart_away_mission/mission = admin_spawn ? null : away_mission_for_template(map_path)
	var/instance_slot = 0
	if(mission)
		var/limit = mission.get_instance_limit()
		if(!limit)
			return null
		var/list/vessels = mission.get_loaded_ships()
		if(!new_instance && length(vessels))
			for(var/obj/docking_port/mobile/stationtrauma_space/vessel as anything in vessels)
				if((!validate_ship || validate_ship.Invoke(vessel)) && vessel.overmap_ship?.is_registered())
					return vessel
			return null
		if(length(vessels) >= limit)
			return null
		var/list/occupied_slots = list()
		for(var/obj/docking_port/mobile/stationtrauma_space/vessel as anything in vessels)
			occupied_slots |= vessel.overmap_ship.away_instance_slot || 1
		for(var/slot in 1 to limit)
			if(!(slot in occupied_slots))
				instance_slot = slot
				break
	else
		if(new_instance)
			return null
		for(var/obj/docking_port/mobile/stationtrauma_space/vessel in SSshuttle.mobile_docking_ports)
			if(vessel.overmap_ship?.source_template == map_path)
				var/datum/stationtrauma_overmap_sector/space/sector = vessel.get_navigation()?.sector
				if(!sector?.ready || !vessel.overmap_ship?.is_registered())
					return null
				return (!validate_ship || validate_ship.Invoke(vessel)) && vessel.overmap_ship?.is_registered() ? vessel : null
	if(!are_sectors_ready())
		return null
	return load_new_ship(map_path, attach_to_sector = TRUE, validate_ship = validate_ship, pending_templates = pending_templates, away_instance_slot = instance_slot, spawn_in_flight = admin_spawn)

/** Collect the whole ship before its one native mobile port is initialized. */
/datum/map_template/stationtrauma_space/ship/proc/load_ship()
	var/datum/space_level/first_level = load_new_z()
	if(!first_level)
		return null
	var/list/areas = list()
	var/list/obj/docking_port/mobile/mobiles = list()
	var/datum/stationtrauma_work_budget/budget = new
	for(var/z_level in loaded_levels)
		for(var/turf/tile as anything in block(locate(loaded_min_x, loaded_min_y, z_level), locate(loaded_min_x + width - 1, loaded_min_y + height - 1, z_level)))
			budget.yield()
			areas |= get_area(tile)
			for(var/obj/docking_port/mobile/mobile in tile)
				mobiles += mobile
	if(length(mobiles) != 1 || QDELETED(mobiles[1]) || !istype(mobiles[1], /obj/docking_port/mobile/stationtrauma_space))
		log_mapping("Overmap ship [mappath] requires exactly one overmap mobile docking port across all decks")
		return null
	var/obj/docking_port/mobile/stationtrauma_space/vessel = mobiles[1]
	loaded_vessel_ref = WEAKREF(vessel)
	loaded_vessel_origin = get_turf(vessel)
	loaded_vessel_direction = vessel.dir
	vessel.owned_z_levels = loaded_levels.Copy()
	for(var/area/ship_area as anything in areas)
		if(istype(ship_area, vessel.area_type))
			vessel.shuttle_areas[ship_area] = TRUE
	if(!length(vessel.shuttle_areas))
		log_mapping("Overmap ship [mappath] has no areas matching its declared hull area type")
		return null
	vessel.calculate_docking_port_information()
	SSatoms.InitializeAtoms(list(vessel))
	return vessel
