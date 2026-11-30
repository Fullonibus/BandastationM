#define OVERMAP_PLANET_APPROACH_MIN (14 SECONDS)
#define OVERMAP_PLANET_APPROACH_LOADED (30 SECONDS)
#define OVERMAP_PLANET_ZOOM_STEP (3 SECONDS)

/// Bridges the visual sequences to the native move. The ship can still land or leave if a picture cannot be built.
/datum/overmap/planet_flight
	var/datum/overmap/operation/berth/operation
	var/datum/overmap/site/space/planet/planet
	var/obj/docking_port/stationary/berth
	var/datum/landing_animation/descent
	var/datum/launch_animation/launch
	var/failed = FALSE
	var/next_zoom = 0
	/// Nominal time for the orbital zoom. Readiness still determines the actual descent.
	var/orbit_duration
	var/list/launch_pairs
	var/launch_rotation
	var/completed = FALSE

/datum/overmap/planet_flight/New(datum/overmap/operation/berth/operation, datum/overmap/site/space/planet/planet)
	src.operation = operation
	src.planet = planet
	var/datum/overmap/site/space/site = operation.site
	orbit_duration = (site.loading_map || planet.loading_map || site.awaits_map()) ? OVERMAP_SPACE_LANDING_TIME : OVERMAP_PLANET_APPROACH_LOADED
	return ..()

/datum/overmap/planet_flight/Destroy()
	var/datum/overmap/navigation/space/navigation = operation?.navigation
	var/current = navigation && navigation.berth_operation == operation
	if(current && !operation.departing && !descent?.touchdown_time)
		navigation?.planet_hover?.settle_after_approach()
	if(descent)
		descent.cancel()
		descent = null
	QDEL_NULL(launch)
	launch_pairs = null
	if(current && operation.departing && !completed)
		QDEL_NULL(navigation.planet_ascent)
	operation = null
	planet = null
	berth = null
	return ..()

/// Keep the orbital disk moving until the map and all its ground pictures are ready.
/datum/overmap/planet_flight/proc/update()
	if(!operation?.is_current())
		return TRUE
	var/datum/overmap/navigation/space/navigation = operation.navigation
	var/datum/overmap/site/space/site = operation.site
	var/obj/docking_port/mobile/overmap_ship/ship = navigation?.vessel
	if(QDELETED(planet) || QDELETED(site) || QDELETED(ship) || site.failed || planet.failed)
		failed = TRUE
		return TRUE
	if(operation.departing)
		if(!berth)
			berth = ship.get_docked()
			var/list/hull_turfs = landing_hull_turfs(ship)
			if(QDELETED(berth) || !length(hull_turfs))
				return TRUE
			var/bow = landing_bow_dir(ship, hull_turfs)
			QDEL_NULL(navigation.planet_ascent)
			navigation.planet_ascent = new(ship, hull_turfs, planet, bow, navigation)
			landing_jolt(hull_turfs, 'modular_bandastation/overmap/sound/landing/spool.ogg', 50, whole_site = TRUE)
		return !navigation.planet_ascent?.ground_jobs
	if(descent?.touchdown_time)
		return world.time >= descent.touchdown_time
	var/elapsed = operation.elapsed()
	if(world.time >= next_zoom)
		next_zoom = world.time + OVERMAP_PLANET_ZOOM_STEP
		navigation.update_planet_hover()
		// the zoom settles by the earliest the descent can start
		navigation.planet_hover?.plan_approach(operation.started, OVERMAP_PLANET_APPROACH_MIN)
	if(!descent && !site.loading_map && !planet.loading_map && !site.awaits_map())
		var/obj/docking_port/stationary/overmap_berth/standard/slot = site.berth
		if(istype(slot))
			var/datum/overmap/operation/berth/approach/approach = operation
			var/obj/docking_port/stationary/overmap_site/standard/port = slot.active_berth || approach.fit(slot)
			if(!operation?.is_current())
				return TRUE
			if(port?.ship == ship)
				berth = port
		else
			berth = site.berth
		if(QDELETED(berth))
			failed = TRUE
			return TRUE
		descent = new(navigation, planet, berth)
	if(!descent || descent.inside_view.ground_jobs || elapsed < OVERMAP_PLANET_APPROACH_MIN)
		operation.duration = max(operation.duration, elapsed + OVERMAP_PLANET_APPROACH_MIN + OVERMAP_PLANET_DESCENT_TIME)
		return FALSE
	operation.duration = elapsed + OVERMAP_PLANET_DESCENT_TIME
	descent.start(OVERMAP_PLANET_DESCENT_TIME, navigation.take_planet_hover())
	return FALSE

/// The native preflight has committed. Remove the descent picture from the crew's view or photograph their hull before it leaves.
/datum/overmap/planet_flight/proc/before_move(obj/docking_port/stationary/target)
	if(!operation?.is_current())
		return
	var/datum/overmap/navigation/space/navigation = operation.navigation
	if(!operation.departing)
		if(target == berth)
			descent?.freeze()
		return
	if(target != navigation.flight_berth || !navigation.planet_ascent || launch)
		return
	launch_pairs = landing_hull_pairs(navigation.vessel, target)
	launch_rotation = -landing_rotation(navigation.vessel, target)
	launch = new(launch_pairs[1], navigation.vessel)

/// The real ship has moved and the planet turfs it stood on are now exposed.
/datum/overmap/planet_flight/proc/moved(obj/docking_port/stationary/target)
	if(!operation?.is_current())
		return
	var/datum/overmap/navigation/space/navigation = operation.navigation
	var/obj/docking_port/mobile/overmap_ship/ship = navigation.vessel
	if(!operation.departing)
		if(target != berth || !descent)
			return
		var/list/arrived_hull = landing_hull_turfs(ship)
		landing_touchdown(arrived_hull, descent.hull_turfs, descent)
		descent.landed()
		descent = null
		return
	if(completed || target != navigation.flight_berth || !navigation.planet_ascent || !launch_pairs)
		return
	completed = TRUE
	operation.duration = operation.elapsed() + OVERMAP_PLANET_ASCENT_LENGTH
	navigation.planet_ascent.lift_off(launch_pairs[2], launch_pairs[1], launch_rotation)
	launch?.lift_off(launch_pairs[2], launch_pairs[1], navigation.planet_ascent)
	launch = null
	launch_pairs = null

/// Turfs of the physical hull, in native docking order.
/proc/landing_hull_turfs(obj/docking_port/mobile/overmap_ship/ship)
	. = list()
	for(var/turf/tile as anything in ship.return_ordered_turfs(ship.x, ship.y, ship.z, ship.dir))
		if(tile && ship.shuttle_areas[tile.loc] && ship.has_docking_layer(tile))
			. += tile

/datum/overmap/navigation/space
	var/datum/landing_view/ascent/planet_ascent
	var/datum/landing_view/hover/planet_hover

/// The vessel has its own physical flight level. The renderer follows the selected world on the overmap.
/datum/overmap/navigation/space/proc/planet_hover_site()
	if(QDELETED(vessel) || QDELETED(flight_berth) || vessel.z != flight_berth.z || vessel.get_docked() != flight_berth)
		return null
	var/datum/overmap/site/space/planet/planet = parallax_site()
	return istype(planet) ? planet : null

/datum/overmap/navigation/space/proc/update_planet_hover(arriving = TRUE)
	if(!planet_ascent?.liftoff && !berth_operation?.planet_flight?.descent?.touchdown_time)
		var/datum/overmap/site/space/planet/planet = planet_hover_site()
		if(planet && planet_hover?.site == planet && get_turf(vessel) == planet_hover.port_turf)
			return
		if(planet_hover)
			planet_hover.leave()
			planet_hover = null
		if(planet)
			planet_hover = new(vessel, landing_hull_turfs(vessel), planet, src, arriving)

/// Give a descent the same apparent size as the disk it replaces.
/datum/overmap/navigation/space/proc/take_planet_hover()
	if(QDELETED(planet_hover))
		return null
	. = planet_hover.size?.at(world.time)
	QDEL_NULL(planet_hover)

#undef OVERMAP_PLANET_APPROACH_MIN
#undef OVERMAP_PLANET_APPROACH_LOADED
#undef OVERMAP_PLANET_ZOOM_STEP
