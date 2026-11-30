/// Close an unpowered dock wall using the ship connected to its gangway.
#define OVERMAP_DOCK_CLOSE_ON_SHIP_POWER 3

/// Match the energy used by a normal airlock closing animation.
#define OVERMAP_DOCK_WALL_CLOSE_ENERGY (50 JOULES)

/// Maximum pressure difference, in kPa, allowed across a docking endpoint.
#define OVERMAP_DOCK_MAX_PRESSURE_DELTA 30

/** A docking endpoint only opens along the axis of a commissioned passage. */
/obj/machinery/door/airlock/overmap_docking
	name = "стыковочный шлюз"
	autoclose = FALSE
	air_tight = TRUE
	can_atmos_pass = ATMOS_PASS_PROC
	generate_map_preview = TRUE
	WHEN_MAP(icon = 'icons/obj/fluff/map_previews.dmi')
	WHEN_MAP(icon_state = "/obj/machinery/door/airlock/overmap_docking")
	/// The passage using this endpoint, while physically moored.
	var/datum/overmap/dock_gangway/gangway
	/// Throttle repeated feedback when someone keeps bumping the hatch.
	COOLDOWN_DECLARE(docking_alert_cooldown)

/** The outward direction points from the hull toward a compatible dock. */
/obj/machinery/door/airlock/overmap_docking/ship
	name = "корабельный стыковочный шлюз"
	icon = 'modular_bandastation/overmap/icons/ship_hatch.dmi'
	icon_state = "closed"
	overlays_file = 'modular_bandastation/overmap/icons/ship_hatch.dmi'
	generate_map_preview = FALSE
	/// Require authorization at the ship hatch before either endpoint opens the passage.
	var/require_gangway_access = FALSE
	/// Physical collar to another ship. Each endpoint keeps its ordinary access checks.
	var/datum/overmap/dock_gangway/ship_to_ship/ship_collar

/** The outward direction points from the dock wall into the slot. */
/obj/machinery/door/airlock/overmap_docking/wall
	name = "секция стыковочной стены"
	icon = 'modular_bandastation/overmap/icons/dock_wall.dmi'
	icon_state = "closed"
	overlays_file = 'modular_bandastation/overmap/icons/dock_wall.dmi'
	generate_map_preview = FALSE

/obj/machinery/door/airlock/overmap_docking/wall/ui_interact(mob/user, datum/tgui/ui)
	return FALSE

/obj/machinery/door/airlock/overmap_docking/wall/try_to_force_door_shut(force_type = DEFAULT_DOOR_CHECKS)
	if(force_type != OVERMAP_DOCK_CLOSE_ON_SHIP_POWER)
		return ..()
	if(QDELETED(gangway) || gangway.wall != src || !gangway.busy || gangway.breached || !(machine_stat & NOPOWER))
		return FALSE
	if((remaining_main_outage() && remaining_backup_outage()) || wires.is_cut(WIRE_BOLTS) || !..(DEFAULT_DOOR_CHECKS))
		return FALSE

	// Native close has already checked for mechanical locks and obstructions.
	var/obj/machinery/door/airlock/overmap_docking/ship/ship_endpoint = gangway.ship
	if(QDELETED(ship_endpoint) || ship_endpoint.gangway != gangway || !ship_endpoint.density || ship_endpoint.operating || !ship_endpoint.hasPower())
		return FALSE
	return ship_endpoint.use_energy(OVERMAP_DOCK_WALL_CLOSE_ENERGY, force = FALSE)

/obj/machinery/door/airlock/overmap_docking/wall/animation_effects(animation, force_type = DEFAULT_DOOR_CHECKS)
	if(force_type == OVERMAP_DOCK_CLOSE_ON_SHIP_POWER)
		// The ship already paid for this closing cycle.
		return ..(animation, BYPASS_DOOR_CHECKS)
	return ..()

/** Explain the same outward direction used by the docking validator and installation kit. */
/obj/machinery/door/airlock/overmap_docking/examine(mob/user)
	. = ..()
	var/outward_direction
	switch(dir)
		if(NORTH)
			outward_direction = "на север"
		if(SOUTH)
			outward_direction = "на юг"
		if(EAST)
			outward_direction = "на восток"
		if(WEST)
			outward_direction = "на запад"
	. += span_notice("Стыковочная сторона направлена [outward_direction]. Герметичное помещение должно находиться с противоположной стороны.")
	if(gangway?.breached)
		. += span_warning("Стыковочный трап повреждён.")
	else if(gangway?.opening_problem)
		. += span_warning("Последняя попытка открыть трап: [gangway.opening_problem].")

/obj/machinery/door/airlock/overmap_docking/update_overlays()
	. = ..()
	if(airlock_state != AIRLOCK_CLOSED)
		return
	// The interlock owns opening. Keep its closed indicator independent of the mechanical bolts.
	if(!locked || !feedback || !hasPower() || (machine_stat & MAINT))
		. += get_airlock_overlay("lights_[AIRLOCK_LIGHT_BOLTS]", overlays_file, src, em_block = FALSE)

/obj/machinery/door/airlock/overmap_docking/open(forced = DEFAULT_DOOR_CHECKS, mob/living/opener)
	// A ship-to-ship collar joins live hulls; each crew still controls its own door and access checks.
	var/obj/machinery/door/airlock/overmap_docking/ship/hatch = src
	if(istype(hatch) && hatch.ship_collar && !hatch.ship_collar.busy && !hatch.ship_collar.breached)
		return ..()
	if(gangway?.opening_endpoint == src)
		return ..()
	if(!opener || forced != DEFAULT_DOOR_CHECKS)
		return FALSE
	var/datum/overmap/dock_gangway/passage = gangway
	if(QDELETED(passage))
		show_open_failure(opener, "стыковочный трап не подключён")
		return FALSE
	if(passage.open_passage(opener = opener))
		return TRUE
	if(!QDELETED(passage) && gangway == passage)
		var/problem = passage.busy ? "трап занят другой операцией" : passage.opening_problem
		show_open_failure(opener, problem)
	return FALSE

/** Show the reason to the player still next to the hatch after their attempt. */
/obj/machinery/door/airlock/overmap_docking/proc/show_open_failure(mob/living/opener, problem)
	if(!problem || QDELETED(src) || QDELETED(opener) || !opener.Adjacent(src) || !COOLDOWN_FINISHED(src, docking_alert_cooldown))
		return
	COOLDOWN_START(src, docking_alert_cooldown, 2 SECONDS)
	balloon_alert(opener, problem)

/obj/machinery/door/airlock/overmap_docking/close(forced = DEFAULT_DOOR_CHECKS, force_crush = FALSE)
	if(force_crush && gangway)
		return FALSE
	return ..()

/obj/machinery/door/airlock/overmap_docking/can_atmos_pass(turf/target_turf, vertical = FALSE)
	var/heading = get_dir(src, target_turf)
	return !density && !vertical && (!heading || heading == dir || heading == REVERSE_DIR(dir))

/** A retractable floor must not claim ownership of a ship or invent air while deploying. */
/turf/open/floor/plating/overmap_dock_gangway
	name = "стыковочный трап"
	initial_gas_mix = AIRLESS_ATMOS
	attachment_holes = FALSE
	upgradable = FALSE
	rcd_proof = TRUE
	/// Owns this floor and its two temporary side seals.
	var/datum/overmap/dock_gangway/gangway
	/// Ground covered when a carrier transports this temporary floor onto a surface.
	var/datum/overmap/dock_surface/docking_surface

/turf/open/floor/plating/overmap_dock_gangway/Initialize(mapload)
	. = ..()
	AddElement(/datum/element/forced_gravity, STANDARD_GRAVITY)

/turf/open/floor/plating/overmap_dock_gangway/Destroy(force)
	RemoveElement(/datum/element/forced_gravity, STANDARD_GRAVITY)
	QDEL_NULL(docking_surface)
	return ..()

/turf/open/floor/plating/overmap_dock_gangway/item_interaction(mob/living/user, obj/item/tool, list/modifiers)
	if(istype(tool, /obj/item/stack/tile))
		return ITEM_INTERACT_BLOCKING
	return ..()

/turf/open/floor/plating/overmap_dock_gangway/zAirIn(direction, turf/source)
	return FALSE

/turf/open/floor/plating/overmap_dock_gangway/zAirOut(direction, turf/source)
	return FALSE

/turf/open/floor/plating/overmap_dock_gangway/zPassIn(direction)
	return FALSE

/turf/open/floor/plating/overmap_dock_gangway/zPassOut(direction)
	return FALSE

/** Temporary border wall using the native window collision and atmos behavior. */
/obj/structure/window/reinforced/overmap_dock_side
	name = "борт стыковочного трапа"

/** The dock uses the RCD animation without taking input or blocking passage. */
/obj/effect/constructing_effect/overmap_gangway
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	obj_flags = NONE

/obj/docking_port/stationary/overmap_site/standard
	/// All passages on this berth belong to the current departure attempt.
	var/retraction_prepared = FALSE

/** Prepare every passage in parallel, returning a failure reason or null when all are ready to fold. */
/obj/docking_port/stationary/overmap_site/standard/proc/prepare_retraction(instant)
	if(retraction_prepared)
		return "трап уже готовится к уборке"
	if(!length(gangways))
		return "стыковочный трап недоступен"
	var/list/attempt = list("pending" = length(gangways))
	for(var/datum/overmap/dock_gangway/gangway as anything in gangways)
		if(QDELETED(gangway) || (gangway in attempt))
			return "изменилась конфигурация стыковочного трапа"
		if(gangway.busy)
			return "стыковочный трап занят другой операцией"
		attempt[gangway] = FALSE
	// The typed loop selects gangways from the snapshot and skips the pending count.
	for(var/datum/overmap/dock_gangway/gangway in attempt)
		INVOKE_ASYNC(gangway, TYPE_PROC_REF(/datum/overmap/dock_gangway, prepare_group_retraction), instant, attempt)
	UNTIL(!attempt["pending"])
	attempt -= "pending"
	var/retraction_failure
	for(var/datum/overmap/dock_gangway/gangway as anything in attempt)
		if(attempt[gangway])
			retraction_failure = attempt[gangway]
			break
		if(QDELETED(src) || length(gangways) != length(attempt) || QDELETED(gangway) || !(gangway in gangways) || !gangway.can_fold_for_departure())
			retraction_failure = "стыковочный трап потерял блокировку"
			break
	if(retraction_failure)
		for(var/datum/overmap/dock_gangway/gangway as anything in attempt)
			if(!attempt[gangway] && !QDELETED(gangway))
				gangway.cancel_retraction()
		return retraction_failure
	retraction_prepared = TRUE
	return null

/** Validate every interlock before removing the temporary passage. */
/obj/docking_port/stationary/overmap_site/standard/proc/fold_for_departure()
	if(!retraction_prepared)
		return FALSE
	for(var/datum/overmap/dock_gangway/gangway as anything in gangways)
		if(QDELETED(gangway) || !gangway.can_fold_for_departure())
			return FALSE
	for(var/datum/overmap/dock_gangway/gangway as anything in gangways)
		gangway.fold_for_departure()
	return TRUE

/** Revalidate and release all interlocks in the native movement commit. */
/obj/docking_port/stationary/overmap_site/standard/proc/finish_retraction()
	if(!fold_for_departure())
		return FALSE
	retraction_prepared = FALSE
	for(var/datum/overmap/dock_gangway/gangway as anything in gangways)
		gangway.finish_retraction()
	return TRUE

/** Restore all passages held by a cancelled departure. */
/obj/docking_port/stationary/overmap_site/standard/proc/cancel_retraction()
	if(!retraction_prepared)
		return
	retraction_prepared = FALSE
	for(var/datum/overmap/dock_gangway/gangway as anything in gangways)
		if(!QDELETED(gangway))
			gangway.cancel_retraction()

/** Owns a straight physical passage and the interlock between its two endpoints. */
/datum/overmap/dock_gangway
	/// Mobile endpoint at the far end of the floor strip.
	var/obj/machinery/door/airlock/overmap_docking/ship/ship
	/// Fixed endpoint serving the strip.
	var/obj/machinery/door/airlock/overmap_docking/wall/wall
	/// Passage floors ordered from wall to ship; existing ground is reused.
	var/list/turf/open/floor/floors = list()
	/// Side walls on the temporary floors.
	var/list/obj/structure/window/reinforced/overmap_dock_side/seals = list()
	/// Bridge cells exposed during the departure pause, retained until the move commits.
	var/list/folded_path
	/// Temporary cells must redeploy over their original substrate if departure is cancelled.
	var/list/folded_temporary
	/// Only this endpoint may open during the current operation.
	var/obj/machinery/door/airlock/overmap_docking/opening_endpoint
	/// Reason shown on the endpoints after an unsuccessful opening attempt.
	var/opening_problem
	/// An endpoint is currently animating as part of an operation.
	var/busy = FALSE
	/// A participant in this passage moved, changed direction, or was replaced.
	var/breached = FALSE
	/// Changes that invalidate a fitted doorway or side seal.
	var/static/list/watched_signals = list(COMSIG_QDELETING, COMSIG_MOVABLE_MOVED, COMSIG_ATOM_DIR_CHANGE, COMSIG_MOVABLE_SET_ANCHORED)

/datum/overmap/dock_gangway/Destroy()
	remove_passage()
	return ..()

/** Native carrying replaces floors and moves both endpoints as one assembly. Deletion stays watched. */
/datum/overmap/dock_gangway/proc/begin_carrier_move()
	busy = TRUE
	var/list/movement_signals = watched_signals - list(COMSIG_QDELETING)
	for(var/atom/movable/part as anything in seals + list(ship, wall))
		UnregisterSignal(part, movement_signals)
	for(var/turf/tile as anything in floors)
		UnregisterSignal(tile, COMSIG_TURF_CHANGE)

/** Resume breach detection only after native floor scraping and rotation are complete. */
/datum/overmap/dock_gangway/proc/finish_carrier_move()
	var/list/movement_signals = watched_signals - list(COMSIG_QDELETING)
	for(var/atom/movable/part as anything in seals + list(ship, wall))
		if(!QDELETED(part))
			RegisterSignals(part, movement_signals, PROC_REF(on_breach))
	for(var/turf/tile as anything in floors)
		RegisterSignal(tile, COMSIG_TURF_CHANGE, PROC_REF(on_breach))
	busy = FALSE
	if(breached)
		INVOKE_ASYNC(src, PROC_REF(seal_breach))

/** Assemble the reserved gangway, returning a reason if the passage cannot be built. */
/datum/overmap/dock_gangway/proc/deploy(obj/machinery/door/airlock/overmap_docking/ship/ship_endpoint, obj/machinery/door/airlock/overmap_docking/wall/wall_endpoint, list/path, direction)
	if(ship || wall)
		return "трап уже подключён"
	if(QDELETED(ship_endpoint) || ship_endpoint.gangway)
		return "корабельный шлюз недоступен"
	if(QDELETED(wall_endpoint) || wall_endpoint.gangway)
		return "секция стыковочной стены недоступна"
	if(!path_available(ship_endpoint, wall_endpoint, path, direction))
		return "путь трапа изменился или перекрыт"
	ship = ship_endpoint
	wall = wall_endpoint
	ship.gangway = wall.gangway = src
	RegisterSignals(ship, watched_signals, PROC_REF(on_breach))
	RegisterSignals(wall, watched_signals, PROC_REF(on_breach))
	if(!install_floors(path, direction))
		remove_passage()
		return "не удалось развернуть настил трапа"
	return null

/datum/overmap/dock_gangway/proc/path_available(obj/machinery/door/airlock/overmap_docking/ship/ship_endpoint, obj/machinery/door/airlock/overmap_docking/wall/wall_endpoint, list/path, direction, restoring = FALSE, list/temporary)
	if(QDELETED(ship_endpoint) || QDELETED(wall_endpoint))
		return FALSE
	if(!(direction in GLOB.cardinals) || wall_endpoint.dir != direction || ship_endpoint.dir != REVERSE_DIR(direction))
		return FALSE
	if(!ship_endpoint.density || ship_endpoint.operating || !wall_endpoint.density || wall_endpoint.operating)
		return FALSE
	var/turf/cursor = get_turf(wall_endpoint)
	var/datum/overmap/navigation/space/host = overmap_carrier_at(wall_endpoint)
	for(var/turf/tile as anything in path)
		if(get_step(cursor, direction) != tile || !overmap_standard_dock_surface(tile) || (!restoring && tile_obstruction(tile)))
			return FALSE
		var/obj/docking_port/mobile/owner = SSshuttle.get_containing_shuttle(tile)
		if((owner && owner != host?.vessel) || (host && isfloorturf(tile) && owner != host.vessel && !(restoring && temporary?[tile])))
			return FALSE
		if(temporary?[tile] && isfloorturf(tile) && (islist(tile.baseturfs) ? length(tile.baseturfs) : 1) >= 10)
			return FALSE
		cursor = tile
	return get_step(cursor, direction) == get_turf(ship_endpoint)

/datum/overmap/dock_gangway/proc/install_floors(list/path, direction, list/temporary)
	for(var/turf/tile as anything in path)
		var/turf/open/floor/floor = tile
		if(isspaceturf(tile) || temporary?[tile])
			var/datum/overmap/dock_surface/surface
			if(isfloorturf(tile))
				surface = new(tile)
				surface.conceal(tile)
			var/turf/open/floor/plating/overmap_dock_gangway/temporary_floor = tile.place_on_top(/turf/open/floor/plating/overmap_dock_gangway, CHANGETURF_NO_AREA_CHANGE | CHANGETURF_IGNORE_AIR)
			if(!istype(temporary_floor))
				surface?.restore(tile)
				qdel(surface)
				return FALSE
			temporary_floor.gangway = src
			temporary_floor.docking_surface = surface
			var/area/original_area = temporary?[tile]
			if(!QDELETED(original_area) && get_area(temporary_floor) != original_area)
				temporary_floor.change_area(get_area(temporary_floor), original_area)
			floor = temporary_floor
		if(!isfloorturf(floor))
			return FALSE
		floors += floor
		RegisterSignal(floor, COMSIG_TURF_CHANGE, PROC_REF(on_breach))
		seals += new /obj/structure/window/reinforced/overmap_dock_side(floor, turn(direction, 90))
		seals += new /obj/structure/window/reinforced/overmap_dock_side(floor, turn(direction, -90))
	for(var/obj/structure/window/reinforced/overmap_dock_side/seal as anything in seals)
		RegisterSignals(seal, watched_signals, PROC_REF(on_breach))
	return TRUE

/** Report failures of automatic opening only to people near the connected endpoints. */
/datum/overmap/dock_gangway/proc/open_on_arrival()
	if(open_passage() || QDELETED(src) || busy || !opening_problem)
		return
	if(!QDELETED(ship) && ship.gangway == src)
		ship.balloon_alert_to_viewers(opening_problem)
	if(!QDELETED(wall) && wall.gangway == src)
		wall.balloon_alert_to_viewers(opening_problem)

/**
 * Equalize the corridor and open the interlocked doors.
 * After a cancelled departure, reopen the ship hatch if the closed wall has lost its area power.
 */
/datum/overmap/dock_gangway/proc/open_passage(recover_ship_access = FALSE, mob/living/opener)
	if(busy)
		return FALSE
	opening_problem = null
	if(breached || QDELETED(ship) || QDELETED(wall))
		opening_problem = "трап повреждён или отсоединён"
		return FALSE
	// Either endpoint can request a cycle. Automatic deployment must honor the ship's lock too.
	if(ship.require_gangway_access && (!opener || !ship.allowed(opener)))
		opening_problem = "требуется допуск корабельного шлюза"
		return FALSE
	var/wall_unpowered = wall.density && (wall.machine_stat & NOPOWER)
	if(wall_unpowered && !recover_ship_access)
		opening_problem = "секция стыковочной стены обесточена"
		return FALSE
	if(!ship.density && !wall.density && !ship.operating && !wall.operating)
		return TRUE
	var/both_endpoints_closed = ship.density && wall.density
	if(ship.operating || wall.operating)
		opening_problem = "дождитесь завершения движения шлюзов"
		return FALSE
	if(both_endpoints_closed)
		opening_problem = equalize_pressure(ship_only = wall_unpowered)
		if(opening_problem)
			return FALSE
	busy = TRUE
	var/opened = TRUE
	for(var/obj/machinery/door/airlock/overmap_docking/endpoint as anything in list(wall, ship))
		if(breached || QDELETED(endpoint))
			opened = FALSE
			break
		if(!endpoint.density || (wall_unpowered && endpoint == wall))
			continue
		if(!endpoint_pressure_matches(endpoint))
			// Room air can restore ship pressure during the wall's opening animation.
			var/recheck_pressure = endpoint == ship && both_endpoints_closed && !wall.density && !wall.operating
			if(recheck_pressure)
				opening_problem = equalize_pressure()
			if(!recheck_pressure || opening_problem || !endpoint_pressure_matches(endpoint))
				opening_problem ||= "давление по сторонам шлюза небезопасно"
				opened = FALSE
				break
		opening_endpoint = endpoint
		opened = endpoint.open()
		if(QDELETED(src))
			return FALSE
		if(!opened)
			var/label = endpoint == ship ? "Корабельный шлюз" : "Секция стыковочной стены"
			opening_problem = "[label] — [endpoint_open_problem(endpoint)]"
			break
	opening_endpoint = null
	if(!opened || breached || QDELETED(ship) || QDELETED(wall))
		opening_problem ||= "трап повреждён или отсоединён"
		close_endpoints()
		opened = FALSE
	busy = FALSE
	return opened

/** Explain a rejection by the native airlock opening checks. */
/datum/overmap/dock_gangway/proc/endpoint_open_problem(obj/machinery/door/airlock/overmap_docking/endpoint)
	if(QDELETED(endpoint))
		return "дверь недоступна"
	if(endpoint.welded)
		return "дверь заварена"
	if(endpoint.locked)
		return "опущены болты"
	if(endpoint.seal)
		return "дверь заблокирована"
	if(!endpoint.hasPower())
		return "нет питания"
	if(endpoint.wires.is_cut(WIRE_OPEN) || (endpoint.obj_flags & EMAGGED))
		return "повреждена электроника управления"
	return "привод не смог открыть дверь"

/datum/overmap/dock_gangway/proc/endpoint_pressure_matches(obj/machinery/door/airlock/overmap_docking/endpoint)
	var/turf/open/floor/inside = get_step(endpoint, REVERSE_DIR(endpoint.dir))
	var/turf/open/floor/outside = get_step(endpoint, endpoint.dir)
	if(!isfloorturf(inside) || !isfloorturf(outside) || !inside.air || !outside.air)
		return FALSE
	var/inside_pressure = inside.air.return_pressure()
	var/outside_pressure = outside.air.return_pressure()
	return abs(inside_pressure - outside_pressure) <= OVERMAP_DOCK_MAX_PRESSURE_DELTA && min(inside_pressure, outside_pressure) > HAZARD_LOW_PRESSURE && max(inside_pressure, outside_pressure) < HAZARD_HIGH_PRESSURE

/** Equalize with the connected compartments, returning the reason if the air cannot be shared safely. */
/datum/overmap/dock_gangway/proc/equalize_pressure(ship_only = FALSE)
	var/turf/open/floor/ship_inside = get_step(ship, REVERSE_DIR(ship.dir))
	if(!isfloorturf(ship_inside) || !ship_inside.air)
		return "повреждён отсек за корабельным шлюзом"
	var/ship_pressure = ship_inside.air.return_pressure()
	if(ship_pressure <= HAZARD_LOW_PRESSURE || ship_pressure >= HAZARD_HIGH_PRESSURE)
		return "небезопасное давление на корабле"
	var/list/turf/open/floor/volume_tiles = floors + list(get_turf(ship), ship_inside)
	if(!ship_only)
		var/turf/open/floor/wall_inside = get_step(wall, REVERSE_DIR(wall.dir))
		if(!isfloorturf(wall_inside) || !wall_inside.air)
			return "повреждён коридор за стыковочной стеной"
		var/wall_pressure = wall_inside.air.return_pressure()
		if(wall_pressure <= HAZARD_LOW_PRESSURE || wall_pressure >= HAZARD_HIGH_PRESSURE)
			return "небезопасное давление на причале"
		if(abs(ship_pressure - wall_pressure) > OVERMAP_DOCK_MAX_PRESSURE_DELTA)
			return "слишком велик перепад давления между кораблём и причалом"
		volume_tiles += list(get_turf(wall), wall_inside)
	return overmap_equalize_gangway_air(volume_tiles)

/** Share only the gas already present in the connected volumes, including the sealed passage. */
/proc/overmap_equalize_gangway_air(list/turf/open/floor/volume_tiles)
	var/datum/gas_mixture/total_air = new
	var/total_volume = 0
	for(var/turf/open/floor/tile as anything in volume_tiles)
		if(!isfloorturf(tile) || !tile.air)
			qdel(total_air)
			return "повреждён настил трапа"
		total_air.merge(tile.air)
		total_volume += tile.air.volume
	total_air.volume = total_volume
	var/pressure = total_air.return_pressure()
	if(pressure <= HAZARD_LOW_PRESSURE || pressure >= HAZARD_HIGH_PRESSURE)
		qdel(total_air)
		return "после выравнивания давление в трапе было бы небезопасным"
	for(var/turf/open/floor/tile as anything in volume_tiles)
		tile.air.copy_from_ratio(total_air, tile.air.volume / total_volume)
		tile.air_update_turf(FALSE, FALSE)
	qdel(total_air)
	return null

/** Close the doors and play the retraction animation. Return a failure reason or null on success. */
/datum/overmap/dock_gangway/proc/prepare_retraction(instant)
	if(QDELETED(src))
		return "стыковочный трап недоступен"
	if(busy)
		return "стыковочный трап занят другой операцией"
	busy = TRUE
	var/close_failure = close_endpoints(use_ship_power = TRUE)
	if(QDELETED(src))
		return "стыковочный трап недоступен"
	if(close_failure)
		cancel_retraction()
		return close_failure
	if(!instant && length(floors))
		var/duration = 1.5 SECONDS
		var/list/effects = list()
		for(var/turf/open/floor/floor as anything in floors)
			effects += new /obj/effect/constructing_effect/overmap_gangway(floor, duration, RCD_DECONSTRUCT)
		sleep(duration)
		QDEL_LIST(effects)
	return QDELETED(src) ? "стыковочный трап недоступен" : null

/** Report completion to the berth even if a passage fails while a door is closing. */
/datum/overmap/dock_gangway/proc/prepare_group_retraction(instant, list/attempt)
	var/exception/preparation_failure
	try
		attempt[src] = prepare_retraction(instant)
	catch(var/exception/failure)
		preparation_failure = failure
		attempt[src] = "сбой при подготовке стыковочного трапа"
	attempt["pending"]--
	if(preparation_failure)
		if(!QDELETED(src))
			cancel_retraction()
		stack_trace("Failed to prepare docking gangway retraction: [preparation_failure]")

/** Restore a folded bridge if the move was cancelled while both endpoints were still connected. */
/datum/overmap/dock_gangway/proc/cancel_retraction()
	if(length(folded_path))
		var/direction = wall?.dir
		if(breached || !path_available(ship, wall, folded_path, direction, restoring = TRUE, temporary = folded_temporary) || !install_floors(folded_path, direction, folded_temporary))
			remove_floors()
			breached = TRUE
		folded_path = null
		folded_temporary = null
	busy = FALSE
	if(breached)
		INVOKE_ASYNC(src, PROC_REF(seal_breach))
	else
		INVOKE_ASYNC(src, PROC_REF(open_passage), TRUE)

/** A bridge can fold only while its surviving endpoints are closed and interlocked. */
/datum/overmap/dock_gangway/proc/can_fold_for_departure()
	return busy && (QDELETED(ship) || (ship.density && !ship.operating)) && (QDELETED(wall) || (wall.density && !wall.operating))

/** Remove the temporary floor after every passage in the group is ready. */
/datum/overmap/dock_gangway/proc/fold_for_departure()
	if(length(floors))
		if(!breached)
			folded_path = floors.Copy()
			folded_temporary = list()
			for(var/turf/open/floor/plating/overmap_dock_gangway/floor in floors)
				if(floor.gangway == src)
					folded_temporary[floor] = get_area(floor)
		playsound(floors[1], 'sound/machines/click.ogg', 50, vary = TRUE, pressure_affected = FALSE)
		remove_floors()

/** Leave the contents on their original cells and release the interlock when the ship departs. */
/datum/overmap/dock_gangway/proc/finish_retraction()
	remove_passage()
	busy = FALSE

/**
 * Close both ends before retracting the passage or sealing a breach.
 * Ship power is available to the wall only during departure. Return the first failure, or null if both ends closed.
 */
/datum/overmap/dock_gangway/proc/close_endpoints(use_ship_power = FALSE)
	var/close_failure
	for(var/obj/machinery/door/airlock/overmap_docking/endpoint as anything in list(ship, wall))
		if(QDELETED(src))
			return "стыковочный трап недоступен"
		if(QDELETED(endpoint))
			continue
		var/endpoint_label = endpoint == ship ? "Корабельный шлюз" : "Секция стыковочной стены"
		var/reason
		if(endpoint.operating)
			reason = "дверь уже движется"
		else if(endpoint.density)
			continue
		else if(!endpoint.safe)
			reason = "отключена защита от защемления"
		else
			var/atom/movable/obstruction = tile_obstruction(get_turf(endpoint), endpoint, closing = TRUE)
			if(obstruction)
				reason = isliving(obstruction) ? "в проёме кто-то находится" : "проём занят ([obstruction.name])"
			else
				var/close_mode = DEFAULT_DOOR_CHECKS
				if(use_ship_power && endpoint == wall && (endpoint.machine_stat & NOPOWER))
					close_mode = OVERMAP_DOCK_CLOSE_ON_SHIP_POWER
				if(!endpoint.close(close_mode))
					reason = endpoint_close_failure(endpoint, close_mode)
		if(reason && !close_failure)
			close_failure = "[endpoint_label] — [reason]"
	return close_failure

/** Explain why the native airlock refused a safely requested close. */
/datum/overmap/dock_gangway/proc/endpoint_close_failure(obj/machinery/door/airlock/overmap_docking/endpoint, close_mode)
	if(QDELETED(endpoint))
		return "дверь недоступна"
	if(endpoint.welded)
		return "дверь заварена"
	if(endpoint.locked)
		return "опущены болты"
	if(endpoint.seal)
		return "дверь заблокирована"
	if(endpoint.obj_flags & EMAGGED)
		return "повреждена электроника управления"
	if(endpoint.wires.is_cut(WIRE_BOLTS))
		return "перерезан провод управления болтами"
	if(endpoint.remaining_main_outage() && endpoint.remaining_backup_outage())
		return "отключены обе цепи питания двери"
	if(close_mode == OVERMAP_DOCK_CLOSE_ON_SHIP_POWER)
		if(breached)
			return "узел обесточен, трап повреждён"
		if(QDELETED(ship) || !ship.hasPower())
			return "узел обесточен, бортовое питание недоступно"
		return "узел обесточен, секция не получила питание от корабля"
	if(!endpoint.hasPower())
		return "нет питания"
	return "привод не смог закрыть дверь"

/** Find a physical blocker in the passage or doorway. */
/datum/overmap/dock_gangway/proc/tile_obstruction(turf/tile, atom/movable/ignored, closing = FALSE)
	for(var/atom/movable/occupant in tile)
		if(occupant == ignored || (occupant in seals))
			continue
		// A fitted air barrier shares the hatch tile without obstructing the door.
		if(closing && istype(occupant, /obj/structure/fans/tiny) && occupant.anchored && !occupant.density)
			continue
		if(occupant.density || isliving(occupant) || (isobj(occupant) && !iseffect(occupant)))
			return occupant
	return null

/** A changed floor or seal must never authorize another opening. */
/datum/overmap/dock_gangway/proc/on_breach()
	SIGNAL_HANDLER
	if(breached)
		return
	breached = TRUE
	INVOKE_ASYNC(src, PROC_REF(seal_breach))

/datum/overmap/dock_gangway/proc/seal_breach()
	if(busy || QDELETED(src))
		return
	busy = TRUE
	close_endpoints()
	busy = FALSE

/datum/overmap/dock_gangway/proc/remove_passage()
	opening_endpoint = null
	folded_path = null
	folded_temporary = null
	for(var/obj/machinery/door/airlock/overmap_docking/endpoint as anything in list(ship, wall))
		if(!QDELETED(endpoint))
			UnregisterSignal(endpoint, watched_signals)
			if(endpoint.gangway == src)
				endpoint.gangway = null
	ship = null
	wall = null
	remove_floors()

/datum/overmap/dock_gangway/proc/remove_floors()
	for(var/obj/structure/window/reinforced/overmap_dock_side/seal as anything in seals)
		if(!QDELETED(seal))
			UnregisterSignal(seal, watched_signals)
			qdel(seal)
	seals.Cut()
	for(var/turf/tile as anything in floors)
		UnregisterSignal(tile, COMSIG_TURF_CHANGE)
		var/turf/open/floor/plating/overmap_dock_gangway/floor = tile
		if(istype(floor) && floor.gangway == src)
			floor.gangway = null
			var/datum/overmap/dock_surface/surface = floor.docking_surface
			floor.docking_surface = null
			var/turf/revealed = floor.ScrapeAway(flags = CHANGETURF_NO_AREA_CHANGE)
			if(surface)
				if(surface.surface_area && get_area(revealed) != surface.surface_area)
					revealed.change_area(get_area(revealed), surface.surface_area)
				surface.restore(revealed)
				qdel(surface)
	floors.Cut()

#undef OVERMAP_DOCK_CLOSE_ON_SHIP_POWER
#undef OVERMAP_DOCK_WALL_CLOSE_ENERGY
#undef OVERMAP_DOCK_MAX_PRESSURE_DELTA

/** A physical pressure collar uses the dock's native plating, side windows and breach signals. */
/datum/overmap/dock_gangway/ship_to_ship
	var/list/doors = list()

/datum/overmap/dock_gangway/ship_to_ship/proc/fit(obj/machinery/door/airlock/guest, obj/machinery/door/airlock/host, outward)
	var/turf/gap = get_step(host, outward)
	if(QDELETED(guest) || QDELETED(host) || !isspaceturf(gap) || get_step(gap, outward) != get_turf(guest) || gap.is_blocked_turf())
		return FALSE
	if(!install_floors(list(gap), outward))
		return FALSE
	for(var/obj/machinery/door/airlock/door as anything in list(guest, host))
		doors += door
		RegisterSignals(door, watched_signals, TYPE_PROC_REF(/datum/overmap/dock_gangway, on_breach))
		var/obj/machinery/door/airlock/overmap_docking/ship/hatch = door
		if(istype(hatch))
			hatch.ship_collar = src
	// Tiny fans isolate some doorway tiles. Include the floor on the cabin side of each door.
	opening_problem = overmap_equalize_gangway_air(floors + list(get_turf(guest), get_step(guest, outward), get_turf(host), get_step(host, REVERSE_DIR(outward))))
	return TRUE

/datum/overmap/dock_gangway/ship_to_ship/Destroy()
	for(var/obj/machinery/door/airlock/door as anything in doors)
		if(QDELETED(door))
			continue
		UnregisterSignal(door, watched_signals)
		var/obj/machinery/door/airlock/overmap_docking/ship/hatch = door
		if(istype(hatch) && hatch.ship_collar == src)
			hatch.ship_collar = null
	doors.Cut()
	return ..()

/datum/overmap/dock_gangway/ship_to_ship/proc/doorway_occupied(obj/machinery/door/airlock/door)
	for(var/atom/movable/occupant in get_turf(door))
		if(occupant != door && (isliving(occupant) || occupant.density))
			return TRUE
	return FALSE

/** Close intact hatches before release. Retracting the collar leaves its occupants in place. */
/datum/overmap/dock_gangway/ship_to_ship/proc/seal_for_release()
	if(busy)
		return "шлюзы заняты"
	busy = TRUE
	for(var/obj/machinery/door/airlock/door as anything in doors)
		if(QDELETED(door))
			continue
		if(door.operating || doorway_occupied(door))
			return "проём шлюза [door.name] занят"
		if(!door.density && (!door.safe || !door.close()))
			return "не удалось закрыть шлюз [door.name]"
	return null

/datum/overmap/dock_gangway/ship_to_ship/proc/clear_for_release()
	if(!busy)
		return FALSE
	for(var/obj/machinery/door/airlock/door as anything in doors)
		if(!QDELETED(door) && (!door.density || door.operating || doorway_occupied(door)))
			return FALSE
	return TRUE

/datum/overmap/dock_gangway/ship_to_ship/seal_breach()
	if(busy)
		return
	busy = TRUE
	for(var/obj/machinery/door/airlock/door as anything in doors)
		if(!QDELETED(door) && !door.density && door.safe && !doorway_occupied(door))
			door.close()
	busy = FALSE
