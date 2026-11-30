/datum/stationtrauma_overmap/space
	/// The original physical berth retained while the ship visits a planetary surface.
	var/obj/docking_port/stationary/stationtrauma_space_flight/flight_berth
	/// Native shuttle movement yields; navigation commands cannot interrupt a partially moved hull.
	var/relocating = FALSE
	/// world.time at which the current approach, descent, ascent or undocking began; zero outside one, which locks the helm.
	var/approach_started = 0
	/// Destination of the current approach, or the berth being left.
	var/datum/stationtrauma_overmap_site/space/approach_site
	/// Length of the current approach.
	var/approach_duration = 0
	/// Whether the current approach leaves its site instead of arriving.
	var/approach_departing = FALSE
	/// Visuals owned by this planetary manoeuvre.
	var/datum/stationtrauma_planet_flight/planet_flight

/** Retained native berth marking the hull position on its stationary flight level. */
/obj/docking_port/stationary/stationtrauma_space_flight
	name = "Орбитальная стоянка"
	shuttle_id = "stationtrauma_space_flight"
	area_type = /area/space/stationtrauma_space_home

/** Surface berth sized for the prototype hull; actual compatibility uses native port bounds. */
/obj/docking_port/stationary/stationtrauma_space_surface
	name = "Лунная посадочная площадка"
	shuttle_id = "stationtrauma_space_surface"
	width = 21
	height = 32
	dheight = 16
	area_type = /area/stationtrauma_space_site/planet

/** Generic templates replace space instead of stacking over it; restore the vacuum below the whole hull first. */
/datum/stationtrauma_overmap/space/proc/prepare_flight_berth()
	flight_berth = new(get_turf(vessel))
	flight_berth.width = vessel.width
	flight_berth.height = vessel.height
	flight_berth.dwidth = vessel.dwidth
	flight_berth.dheight = vessel.dheight
	flight_berth.setDir(vessel.dir)
	for(var/turf/tile as anything in vessel.return_ordered_turfs(vessel.x, vessel.y, vessel.z, vessel.dir))
		if(vessel.shuttle_areas[get_area(tile)] && !isspaceturf(tile) && !isshuttleturf(tile))
			tile.insert_baseturf(2, /turf/open/space)
			tile.insert_baseturf(3, /turf/baseturf_skipover/shuttle)
	vessel.initialize_docking_layers()

/** Skip native trampling; expedition docking checks occupancy again after preflight. */
/turf/toShuttleMove(turf/oldT, move_mode, obj/docking_port/mobile/shuttle)
	if(istype(shuttle, /obj/docking_port/mobile/stationtrauma_space))
		return move_mode
	return ..()

/obj/docking_port/mobile/stationtrauma_space/initiate_docking(obj/docking_port/stationary/new_dock, movement_direction, force = FALSE, datum/callback/before_takeoff)
	var/datum/stationtrauma_overmap/space/navigation = overmap_ship?.navigation
	if(orbital_only || !navigation?.relocating || navigation.docking_relocation \
		|| (navigation.carrier_relocation && navigation.carrier_relocation.root.vessel != src))
		return DOCKING_BLOCKED
	var/datum/stationtrauma_overmap_site/space/site = navigation.selected_docking_site()
	// A ship pair's own anchor is the first hull's flush berth; a seam anchor never receives a hull.
	var/pair_berth = navigation.ship_docking && new_dock == navigation.ship_docking.anchor
	var/obj/docking_port/stationary/selected_berth = site?.berth
	if(istype(selected_berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
		var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = selected_berth
		selected_berth = slot.active_berth
	if(new_dock != navigation.flight_berth && !pair_berth && ((!site?.landing && !site?.physical_docking) || selected_berth != new_dock || !permits_docking(site)))
		return DOCKING_BLOCKED
	var/datum/stationtrauma_docking_layers/layers = new(src, new_dock, before_takeoff)
	if(!layers.build())
		qdel(layers)
		return DOCKING_BLOCKED
	navigation.docking_relocation = layers
	var/result
	var/exception/movement_failure
	try
		result = ..(new_dock, movement_direction, FALSE, CALLBACK(layers, TYPE_PROC_REF(/datum/stationtrauma_docking_layers, commit)))
	catch(var/exception/failure)
		movement_failure = failure
	if(!QDELETED(navigation))
		navigation.docking_relocation = null
	qdel(layers)
	if(movement_failure)
		throw movement_failure
	return result

/** Reused by native docking before and after its yielding preflight; never trample players or their construction. */
/obj/docking_port/mobile/stationtrauma_space/check_dock(obj/docking_port/stationary/target, silent = FALSE)
	var/datum/stationtrauma_overmap/space/navigation = overmap_ship?.navigation
	if(orbital_only || !..())
		return FALSE
	if(navigation?.docking_relocation && !navigation.docking_relocation.validate())
		return FALSE
	if(istype(target, /obj/docking_port/stationary/stationtrauma_space_site/standard))
		var/obj/docking_port/stationary/stationtrauma_space_site/standard/berth = target
		berth.preflight_problem = berth.route_problem(src)
		if(berth.preflight_problem)
			return FALSE
	var/datum/stationtrauma_carrier_movement/movement = navigation?.carrier_relocation
	if(movement?.root.vessel == src)
		return movement.validate()
	if(istype(target, /obj/docking_port/stationary/stationtrauma_space_site/standard))
		return TRUE
	// Native index order pairs each hull tile with its rotated target; bounding-box corners outside the hull never move.
	var/list/hull_turfs = return_ordered_turfs(x, y, z, dir)
	var/list/target_turfs = return_ordered_turfs(target.x, target.y, target.z, target.dir)
	if(length(target_turfs) != length(hull_turfs))
		return FALSE
	for(var/index in 1 to length(hull_turfs))
		if(!shuttle_areas[get_area(hull_turfs[index])] || !has_docking_layer(hull_turfs[index]))
			continue
		var/turf/tile = target_turfs[index]
		if(!isopenturf(tile) || tile.density)
			return FALSE
		if(SSshuttle.get_containing_shuttle(tile))
			return FALSE
		for(var/atom/movable/occupant as anything in tile)
			if(isliving(occupant) || (isobj(occupant) && !iseffect(occupant) && !istype(occupant, /obj/docking_port)))
				return FALSE
	return TRUE

/** Reuse free vacuum on this ship's flight level when an evacuation departure finds its old footprint occupied. */
/datum/stationtrauma_overmap/space/proc/position_service_berth(datum/stationtrauma_overmap_site/space/site)
	var/obj/docking_port/stationary/stationtrauma_space_flight/berth = flight_berth
	if(vessel.check_dock(berth, TRUE))
		return TRUE
	if(QDELETED(exterior))
		return FALSE
	var/flight_z = berth.z
	var/list/candidates = exterior.get_turfs_by_zlevel(flight_z)
	if(!length(candidates))
		return FALSE
	candidates = candidates.Copy()
	var/list/hull_turfs = vessel.return_ordered_turfs(vessel.x, vessel.y, vessel.z, vessel.dir)
	var/datum/stationtrauma_work_budget/budget = new
	for(var/turf/candidate as anything in candidates)
		budget.yield()
		if(QDELETED(src) || !is_operational() || QDELETED(site) || QDELETED(berth) || QDELETED(exterior) || QDELETED(connection) || flight_berth != berth || docked != site || site.berth_reservation?.ship != src || vessel.get_docked() != site.berth)
			return FALSE
		// Native ordered lists collapse off-map null turfs, so reject incomplete bounds before pairing them.
		var/list/bounds = vessel.return_coords(candidate.x, candidate.y, berth.dir)
		if(min(bounds[1], bounds[3]) < 1 || max(bounds[1], bounds[3]) > world.maxx || min(bounds[2], bounds[4]) < 1 || max(bounds[2], bounds[4]) > world.maxy)
			continue
		// Keep both sides usable: this hull may be either participant in the next ship-to-ship seam.
		if(isnull(connection.get_ship_edge(bounds, 1, connection.direction)) || isnull(connection.get_ship_edge(bounds, 1, REVERSE_DIR(connection.direction))))
			continue
		var/list/target_turfs = vessel.return_ordered_turfs(candidate.x, candidate.y, flight_z, berth.dir)
		if(length(target_turfs) != length(hull_turfs))
			return FALSE
		var/clear = TRUE
		for(var/index in 1 to length(hull_turfs))
			if(!vessel.shuttle_areas[get_area(hull_turfs[index])])
				continue
			var/turf/tile = target_turfs[index]
			if(!isspaceturf(tile) || get_area(tile) != exterior)
				clear = FALSE
				break
		if(!clear)
			continue
		berth.forceMove(candidate)
		if(vessel.check_dock(berth, TRUE))
			return TRUE
	return FALSE

/** Relocate the hull and its latejoin turfs through native shuttle movement. */
/datum/stationtrauma_overmap/space/proc/relocate(obj/docking_port/stationary/target, datum/callback/before_takeoff, datum/overmap/berth_reservation/claim)
	if(length(carrier_docks))
		. = relocate_carrier(target, before_takeoff, claim)
		if(.)
			planet_flight?.moved(target)
		return
	if(!QDELETED(vessel))
		vessel.initialize_docking_layers()
	// A ship pair moves only between the first hull's own berth and its flush berth beside the peer.
	if(relocating || (ship_docking && target != flight_berth && target != ship_docking.anchor) || QDELETED(target) || QDELETED(vessel) || !vessel.check_dock(target, TRUE))
		status = "Манёвр отменён: посадочная площадка занята или перекрыта"
		return FALSE
	var/was_preparing = preparing
	var/original_direction = vessel.dir
	var/turf/target_anchor = get_turf(target)
	var/target_heading = target.dir
	clear_encounters()
	preparing = TRUE
	relocating = TRUE
	var/list/crew_spawns = list()
	var/list/old_turfs = vessel.return_ordered_turfs(vessel.x, vessel.y, vessel.z, vessel.dir)
	var/list/new_turfs = vessel.return_ordered_turfs(target.x, target.y, target.z, target.dir)
	for(var/index in 1 to length(old_turfs))
		var/turf/spawn_tile = old_turfs[index]
		if((spawn_tile in SSjob.latejoin_trackers) && vessel.shuttle_areas[get_area(spawn_tile)])
			crew_spawns[spawn_tile] = new_turfs[index]
	var/result
	try
		result = vessel.initiate_docking(target, before_takeoff = before_takeoff)
	catch(var/exception/failure)
		relocating = FALSE
		preparing = was_preparing
		throw failure
	relocating = FALSE
	preparing = was_preparing
	if(QDELETED(src) || QDELETED(vessel) || result != DOCKING_SUCCESS \
		|| ((QDELETED(target) || vessel.get_docked() != target) && !claim?.reached_deleted_berth(src, target, target_anchor, target_heading)))
		status = "Манёвр не выполнен: корабль остался у прежней стоянки"
		return FALSE
	vessel.preferred_direction = turn(vessel.preferred_direction, dir2angle(original_direction) - dir2angle(vessel.dir))
	for(var/turf/original as anything in crew_spawns)
		SSjob.latejoin_trackers -= original
		SSjob.latejoin_trackers |= crew_spawns[original]
	planet_flight?.moved(target)
	// The crew sees the new level's background at once, not after the seam teardown that may still yield.
	update_parallax()
	return TRUE

/** Lock the helm and publish the manoeuvre timer for the pilot plot. */
/datum/stationtrauma_overmap/space/proc/begin_approach(datum/stationtrauma_overmap_site/space/site, duration, departing = FALSE)
	QDEL_NULL(planet_flight)
	approach_started = world.time
	approach_site = site
	approach_duration = duration
	approach_departing = departing
	var/datum/stationtrauma_overmap_site/space/planet/planet = site?.pad_parent || site
	if(site?.landing && istype(planet))
		planet_flight = new(src, site, planet, departing)
		planet_flight.update()
	update_parallax()
	refresh_engine_audio()

/** Unlock the helm after an approach or departure, whatever its outcome. */
/datum/stationtrauma_overmap/space/proc/end_approach()
	QDEL_NULL(planet_flight)
	approach_started = 0
	approach_site = null
	approach_duration = 0
	approach_departing = FALSE
	update_parallax()
	refresh_engine_audio()

/** Fly the remaining departure with normal physics after physical release, keeping manual orders locked until it finishes. */
/datum/stationtrauma_overmap/space/proc/departure_flight(revision)
	if(revision != control_revision || !is_operational() || !vessel.engines_running || engine_fraction() <= 0)
		return FALSE
	// Public sail() refuses a preparing or coupled hull; this phase has already committed its physical release.
	helm_engaged = TRUE
	motion.last_update = world.time
	update_parallax()
	while(world.time - approach_started < approach_duration)
		shake_crew()
		sleep(1 SECONDS)
		if(QDELETED(src) || revision != control_revision || !is_operational() || !vessel.engines_running || engine_fraction() <= 0)
			return FALSE
		advance()
	return revision == control_revision

/** Strength of atmospheric flight from 0 to 1: it builds through the middle half of a descent or ascent and peaks halfway. */
/datum/stationtrauma_overmap/space/proc/entry_heat()
	if(!approach_started || !approach_site?.landing || approach_duration <= 0)
		return 0
	if(planet_flight)
		var/touchdown = planet_flight.descent?.touchdown_time
		if(!touchdown || approach_departing)
			return 0
		var/remaining = touchdown - world.time
		if(remaining >= LANDING_ENTRY_LEAD || remaining <= LANDING_ENTRY_END)
			return 0
		return sin(180 * (LANDING_ENTRY_LEAD - remaining) / (LANDING_ENTRY_LEAD - LANDING_ENTRY_END))
	var/progress = (world.time - approach_started) / approach_duration
	if(progress <= 0.25 || progress >= 0.75)
		return 0
	return sin(180 * (progress - 0.25) / 0.5)

/** Crew aboard feel atmospheric flight: the camera shakes and the hull groans; the shake is purely visual. */
/datum/stationtrauma_overmap/space/proc/shake_crew()
	var/heat = entry_heat()
	if(heat <= 0)
		return
	var/groan = prob(40 * heat)
	for(var/mob/crew as anything in SSmobs.clients_by_zlevel[vessel.z])
		if(!vessel.is_in_shuttle_bounds(crew))
			continue
		// At most two thirds of a tile at the peak.
		shake_camera(crew, 1 SECONDS, 0.65 * heat)
		if(groan)
			crew.playsound_local(get_turf(crew), SFX_HULL_CREAKING, 30 + 40 * heat, TRUE, pressure_affected = FALSE)

/**
 * Hold the hull on its approach, loading an uncharted destination meanwhile; returns whether docking may proceed.
 *
 * The planetary sequence waits in orbit for the loaded map and its pictures, then runs through atmospheric entry.
 */
/datum/stationtrauma_overmap/space/proc/approach(datum/stationtrauma_overmap_site/space/site, revision, datum/overmap/berth_reservation/claim)
	var/hostile_eva = istype(site, /datum/stationtrauma_overmap_site/space/nukeops_berth/eva)
	// Check the footprint before alerting the station; native docking checks it again before moving.
	if(hostile_eva && !vessel.check_dock(site.berth, TRUE))
		return FALSE
	// An open-space rescue stops alongside immediately; the approach clock needs a non-zero duration.
	var/rescue = istype(site, /datum/stationtrauma_overmap_site/space/distress/casualty) || length(site.distress_callsigns())
	var/duration = rescue ? 1 SECONDS : site.landing ? ST_SPACE_LANDING_TIME : site.physical_docking ? ST_SPACE_MOORING_TIME : ST_SPACE_APPROACH_TIME
	begin_approach(site, duration)
	var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
	var/illuminate_pad = istype(slot) && slot.hangar
	status = (site.landing || illuminate_pad) ? "Посадка: [site.name]" : "Сближение: [site_label(site)]"
	if(hostile_eva && SSticker.HasRoundStarted())
		stationtrauma_announce_hostile_approach("Враждебный корабль начал сближение для внешней высадки. До прибытия [duration / (1 SECONDS)] с.")
	if(site.awaits_map() && !site.loading_map)
		INVOKE_ASYNC(site, TYPE_PROC_REF(/datum/stationtrauma_overmap_site/space, load_map))
	while(TRUE)
		if(planet_flight)
			if(planet_flight.update())
				if(planet_flight.failed && !site.failed)
					status = "Посадка отменена: площадка перекрыта"
					return FALSE
				break
		else if(world.time - approach_started >= approach_duration && !site.loading_map)
			break
		if(illuminate_pad && world.time - approach_started >= approach_duration - 2 SECONDS)
			illuminate_pad = FALSE
			if(!QDELETED(slot) && !QDELETED(slot.active_berth) && can_dock(site, revision, claim) && vessel.check_dock(slot.active_berth, TRUE))
				slot.show_hangar_glow()
		shake_crew()
		sleep(1 SECONDS)
		if(QDELETED(src) || QDELETED(site) || site.berth_reservation != claim)
			return FALSE
		if(site.landing && (!is_operational() || !vessel.engines_running || engine_fraction() <= 0))
			status = "Посадка прервана: нет тяги"
			return FALSE
	if(site.failed)
		status = site.landing ? "Посадка отменена: поверхность не картографирована" : "Стыковка отменена: объект не обнаружен"
		return FALSE
	return can_dock(site, revision, claim)


/** Play the shutters at the pad and let the approaching crew hear them across Z-levels. */
/obj/docking_port/stationary/stationtrauma_space_station/standard/proc/play_hangar_shutters(obj/docking_port/mobile/stationtrauma_space/arriving)
	var/clip = 'modular_bandastation/aesthetics/blastdoor/sound/blastdoor.ogg'
	var/list/bounds = return_coords()
	var/turf/pad_center = locate(round((bounds[1] + bounds[3]) / 2), round((bounds[2] + bounds[4]) / 2), z)
	var/hearing_range = round(max(width, height) / 2)
	playsound(pad_center, clip, 50, FALSE, extrarange = hearing_range, pressure_affected = FALSE)
	if(!QDELETED(arriving) && arriving.z != z)
		playsound(arriving, clip, 25, FALSE, extrarange = hearing_range, pressure_affected = FALSE)

/** Tint only the exposed pad, including the open floor left around an irregular hull. */
/obj/docking_port/stationary/stationtrauma_space_station/standard/proc/show_hangar_glow(datum/stationtrauma_overmap/space/arriving)
	var/list/covered_areas = list()
	if(arriving)
		for(var/datum/stationtrauma_overmap/space/member as anything in arriving.carrier_tree())
			covered_areas |= member.vessel.shuttle_areas
	var/list/carrier_areas = host?.vessel?.shuttle_areas
	for(var/turf/tile as anything in return_turfs())
		var/obj/effect/temp_visual/stationtrauma_hangar_glow/previous_glow = locate() in tile
		if(previous_glow)
			qdel(previous_glow)
		var/area/pad_area = get_area(tile)
		if(!isfloorturf(tile) || (pad_area in covered_areas) || (istype(pad_area, /area/shuttle) && !carrier_areas?[pad_area]))
			continue
		new /obj/effect/temp_visual/stationtrauma_hangar_glow(tile)

/** Tint this tile's lighting even under bright hangar lamps, without casting light onto adjacent cells. */
/obj/effect/temp_visual/stationtrauma_hangar_glow
	icon = 'icons/effects/alphacolors.dmi'
	icon_state = "white"
	color = COLOR_BLUE_LIGHT
	alpha = 104
	plane = LIGHTING_PLANE
	layer = LIGHTING_ABOVE_ALL
	blocks_emissive = EMISSIVE_BLOCK_NONE
	duration = 4 SECONDS
	randomdir = FALSE

/obj/effect/temp_visual/stationtrauma_hangar_glow/Initialize(mapload)
	. = ..()
	SET_PLANE_IMPLICIT(src, LIGHTING_PLANE)
	var/static/list/clear_signals = list(COMSIG_TURF_CHANGE, COMSIG_TURF_AREA_CHANGED)
	RegisterSignals(loc, clear_signals, PROC_REF(remove_glow))
	animate(src, alpha = 0, time = duration, easing = SINE_EASING | EASE_IN)

/** A new hull layer or area on this tile immediately hides the pad effect. */
/obj/effect/temp_visual/stationtrauma_hangar_glow/proc/remove_glow(turf/source)
	SIGNAL_HANDLER
	qdel(src)

/obj/effect/temp_visual/stationtrauma_hangar_glow/onShuttleMove(turf/newT, turf/oldT, list/movement_force, move_dir, obj/docking_port/stationary/old_dock, obj/docking_port/mobile/moving_dock)
	qdel(src)
	return FALSE
