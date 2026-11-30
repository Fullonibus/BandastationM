/// One Overmap ship for the lifetime of a commissioned native hull. Its instance ID is the port's shuttle_id.
/datum/overmap/ship
	var/obj/docking_port/mobile/stationtrauma_space/port
	/// Position, orientation and inertia persist with the hull across navigation and sector changes.
	var/datum/overmap/motion/motion = new
	var/datum/stationtrauma_overmap/space/navigation
	/// DMM that supplied this hull. Map-placed and constructed ships have no catalog origin.
	var/source_template
	/// Crew instance within the originating away mission, independent of the native hull ID.
	var/away_instance_slot
	/// Round-unique name chosen for the crew and shown by the factory transponder.
	var/away_ship_name
	/// Registration and withdrawal can both yield while the physical port needs its private navigator.
	var/registration_locked = FALSE

/datum/overmap/ship/New(obj/docking_port/mobile/stationtrauma_space/hull)
	port = hull
	quiet_running = new(hull)
	port.overmap_ship = src

/datum/overmap/ship/Destroy()
	QDEL_LIST_ASSOC_VAL(planet_surveys)
	QDEL_NULL(berth_request)
	if(port?.overmap_ship == src)
		port.overmap_ship = null
	QDEL_NULL(quiet_running)
	QDEL_NULL(signature)
	QDEL_NULL(navigation)
	QDEL_NULL(motion)
	port = null
	return ..()

/// A loader can record provenance before sectors exist or navigation needs a flight berth.
/obj/docking_port/mobile/stationtrauma_space/proc/get_overmap_ship()
	RETURN_TYPE(/datum/overmap/ship)
	if(!overmap_ship)
		new /datum/overmap/ship(src)
	return overmap_ship

/// The sector index is authoritative even after a jump or removal of the native port.
/datum/overmap/ship/proc/is_registered()
	return !registration_locked && !QDELETED(port) && !QDELETED(navigation) && navigation.sector?.ships[port.shuttle_id] == navigation

/// Hide this hull before returning it to its flight berth during a rollback.
/datum/overmap/ship/proc/withdraw()
	registration_locked = TRUE
	QDEL_NULL(berth_request)
	if(navigation)
		navigation.sector?.withdraw_navigation(port.shuttle_id, navigation)

/// Equipment can be connected to the physical hull while registration is still preparing its chart.
/obj/docking_port/mobile/stationtrauma_space/proc/get_navigation()
	RETURN_TYPE(/datum/stationtrauma_overmap/space)
	if(QDELETED(overmap_ship) || overmap_ship.registration_locked || QDELETED(overmap_ship.navigation))
		return null
	return overmap_ship.navigation

/// Resolve the native instance ID within this sector.
/datum/stationtrauma_overmap_sector/space/proc/get_ship(ship_id)
	RETURN_TYPE(/datum/overmap/ship)
	var/datum/stationtrauma_overmap/space/navigation = ships[ship_id]
	var/datum/overmap/ship/ship = navigation?.vessel?.overmap_ship
	return !QDELETED(ship) && ship.navigation == navigation && !ship.registration_locked ? ship : null

/// Reserve the ID and decks during preparation. Searches see the ship only after placement and validation succeed.
/datum/controller/subsystem/overmap/proc/register_ship(obj/docking_port/mobile/stationtrauma_space/vessel, datum/stationtrauma_overmap_sector/space/sector, datum/stationtrauma_overmap_site/space/construction, turf/flight_position, defer_starting_dock = FALSE, datum/callback/place_ship, datum/callback/validate_ship, datum/callback/undo_placement)
	RETURN_TYPE(/datum/overmap/ship)
	if(QDELETED(vessel) || QDELETED(sector) || vessel.width < 1 || vessel.height < 1 || !length(vessel.shuttle_areas))
		return null
	var/datum/overmap/ship/existing = vessel.overmap_ship
	if(existing?.registration_locked)
		return null
	if(existing?.navigation)
		if(sector.get_ship(vessel.shuttle_id) != existing || (validate_ship && !validate_ship.Invoke(vessel)))
			return null
		return !QDELETED(existing) && existing.is_registered() && existing.navigation.sector == sector ? existing : null
	vessel.measure_hull()
	if(!(vessel.ship_class in list(ST_SHIP_SMALL, ST_SHIP_MEDIUM, ST_SHIP_CAPITAL)))
		stack_trace("Overmap hull [vessel.shuttle_id] has an invalid ship_class: [vessel.ship_class]")
		return null
	if(construction && (QDELETED(construction.berth) || vessel.get_docked() != construction.berth || !flight_position || flight_position.z == vessel.z))
		return null
	var/list/levels = construction ? list(flight_position.z) : vessel.owned_z_levels.Copy()
	if(!length(levels))
		levels += vessel.z
	if(!sector.can_reserve_ship_levels(levels))
		return null
	var/registered_here = !vessel.registered
	var/original_id = vessel.shuttle_id
	var/original_name = vessel.name
	if(registered_here)
		vessel.register()
	var/ship_id = vessel.shuttle_id
	if(sector.ships[ship_id] || sector.pending_ship_levels[ship_id])
		if(registered_here)
			vessel.unregister()
			vessel.shuttle_id = original_id
			vessel.name = original_name
		return null
	var/datum/overmap/ship/ship = vessel.get_overmap_ship()
	ship.registration_locked = TRUE
	sector.pending_ship_levels[ship_id] = levels
	var/area/space/stationtrauma_space_home/exterior = new
	var/success = FALSE
	var/exception/problem
	try
		ship.navigation = new(vessel)
		ship.navigation.flight_levels = levels
		success = ship.prepare(sector, construction, flight_position, exterior)
		if(success && !defer_starting_dock)
			success = ship.navigation.place_starting_dock()
		if(success && place_ship)
			success = place_ship.Invoke(vessel)
		if(success && validate_ship)
			success = validate_ship.Invoke(vessel)
		if(success)
			success = !QDELETED(vessel) && vessel.overmap_ship == ship && vessel.shuttle_id == ship_id && !QDELETED(sector) && !QDELETED(ship.navigation) && sector.register(ship_id, ship.navigation)
	catch(var/exception/failure)
		problem = failure
		success = FALSE
	if(success)
		sector.pending_ship_levels -= ship_id
		ship.navigation.construction_site = construction
		ship.registration_locked = FALSE
		ship.navigation.update_parallax()
		return ship
	if(undo_placement && !QDELETED(ship) && !QDELETED(vessel))
		try
			undo_placement.Invoke(vessel)
		catch(var/exception/rollback_failure)
			log_mapping("Failed to undo placement of overmap ship [ship_id]: [rollback_failure] at [rollback_failure.file]:[rollback_failure.line]")
	if(existing && !QDELETED(ship))
		// The raw template still owns its identity and can retry after a failed attachment.
		var/datum/stationtrauma_overmap/space/rejected = ship.navigation
		ship.navigation = null
		qdel(rejected)
		ship.registration_locked = FALSE
	else
		qdel(ship)
	if(registered_here && !QDELETED(vessel) && vessel.registered && vessel.shuttle_id == ship_id)
		vessel.unregister()
		vessel.shuttle_id = original_id
		vessel.name = original_name
	exterior.release_flight_space()
	if(sector.pending_ship_levels[ship_id] == levels)
		sector.pending_ship_levels -= ship_id
	if(problem)
		throw problem
	return null

/// Return precisely the space adopted by this attempt before its flight deck can be reused.
/area/space/stationtrauma_space_home/proc/release_flight_space()
	var/area/space/vacuum = GLOB.areas_by_type[/area/space]
	if(QDELETED(vacuum))
		vacuum = new
	var/datum/stationtrauma_work_budget/budget = new
	for(var/turf/tile as anything in get_turfs_from_all_zlevels())
		if(get_area(tile) == src)
			tile.change_area(src, vacuum)
		budget.yield()
	qdel(src)

/// Adopt the physical decks and prepare navigation using direct references while the public fleet is unchanged.
/datum/overmap/ship/proc/prepare(datum/stationtrauma_overmap_sector/space/sector, datum/stationtrauma_overmap_site/space/construction, turf/flight_position, area/space/stationtrauma_space_home/exterior)
	if(!sector.bind_geography(navigation))
		return FALSE
	if(construction)
		// Native conversion notifies engines before linkup registers the fitted equipment.
		for(var/obj/machinery/power/shuttle_engine/engine as anything in port.engine_list.Copy())
			engine.unsync_ship()
		port.initial_engine_power = 0
		port.current_engine_power = 0
	port.linkup(null)
	if(construction)
		var/datum/overmap/berth_reservation/claim = construction.reserve_berth(navigation, navigation)
		if(!claim?.occupy(navigation))
			return FALSE
		navigation.flight_berth.forceMove(flight_position)
		navigation.docked = construction
	navigation.zones = sector.zones
	var/unplaced = !port.overmap_x && !port.overmap_y
	sector.place_ship(navigation, unplaced ? sector.entry_x : port.overmap_x, unplaced ? sector.entry_y : port.overmap_y, port.overmap_course)
	navigation.ordered_course = port.overmap_course
	if(construction)
		construction.pos_x = navigation.motion.pos_x
		construction.pos_y = navigation.motion.pos_y
	navigation.exterior = exterior
	exterior.navigation_ref = WEAKREF(navigation)
	var/datum/stationtrauma_work_budget/budget = new
	for(var/deck in navigation.flight_levels)
		for(var/turf/open/space/tile in block(locate(1, 1, deck), locate(world.maxx, world.maxy, deck)))
			var/area/old_area = get_area(tile)
			if(old_area.type == /area/space)
				tile.change_area(old_area, exterior)
			budget.yield()
			if(QDELETED(src) || QDELETED(port) || QDELETED(navigation) || QDELETED(sector))
				return FALSE
	navigation.encounter_x = navigation.motion.pos_x
	navigation.encounter_y = navigation.motion.pos_y
	navigation.preparing = FALSE
	navigation.initialize_ship_audio()
	return navigation.register_carrier_docks()
