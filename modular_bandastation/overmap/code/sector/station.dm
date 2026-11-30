/// A fixed installation keeps its services when its last public berth is withdrawn and later rebuilt.
/datum/overmap/station
	var/id
	/// Display name used to republish the installation after repairs.
	var/name
	var/datum/overmap/sector/space/sector
	/// Current chart position and receiving traffic service, shared with every berth of the installation.
	var/datum/overmap/site/space/docking_target/site
	/// The station still occupies its physical territory while all its berths are under repair.
	var/datum/overmap/site_territory/territory
	var/datum/overmap/observer/station/radar
	var/datum/overmap/shuttle_supply/shuttle_supply

/datum/overmap/station/New(datum/overmap/sector/space/sector, id)
	src.sector = sector
	src.id = id

/// The crew station starts the round with radar and shuttle dispatch installed.
/datum/overmap/station/home/New(datum/overmap/sector/space/sector, id)
	..()
	radar = new(src)
	shuttle_supply = new(src)

/datum/overmap/station/Destroy()
	set_site(null)
	SSovermap.unindex_station(src)
	territory = null
	QDEL_NULL(shuttle_supply)
	QDEL_NULL(radar)
	if(sector?.stations[id] == src)
		sector.stations -= id
	sector = null
	return ..()

/datum/overmap/station/proc/is_charted()
	return !QDELETED(src) && !QDELETED(sector) && !QDELETED(site) && sector.stations[id] == src && sector.sites[id] == site

/// Update the station's chart entry without losing the installation that can rebuild its berths.
/datum/overmap/station/proc/set_site(datum/overmap/site/space/docking_target/target)
	if(site == target)
		return
	if(site)
		UnregisterSignal(site, COMSIG_QDELETING)
	site = target
	if(site)
		name = site.name
		RegisterSignal(site, COMSIG_QDELETING, PROC_REF(on_site_deleted))
		if(territory != site.territory)
			SSovermap.unindex_station(src)
			territory = site.territory
			SSovermap.index_station(src)
	radar?.station_site_changed()

/datum/overmap/station/proc/on_site_deleted(datum/source)
	SIGNAL_HANDLER
	set_site(null)

/// A mapped native berth registered as a destination in the station's sector.
/obj/docking_port/stationary/overmap_berth
	shuttle_id = "overmap_station"
	/// Stable sector destination ID associated with this station berth.
	var/site_id
	/// Crew-facing station destination name.
	var/station_name
	/// Position on the sector chart. Native station berths use the station's coordinates by default.
	var/sector_x = 1000
	/// Position on the sector chart along the north-south axis.
	var/sector_y = 0
	/// Unstaffed berths automatically answer clearance requests.
	var/auto_approve_docking = FALSE

/** A shared bay may have several profiles on one turf. The S-slot marker only describes its envelope. */
/obj/docking_port/mobile/overmap_ship/get_docked()
	var/obj/docking_port/stationary/overmap_site/standard/berth = locate() in loc
	if(berth?.ship == src)
		return berth
	var/obj/docking_port/stationary/overmap_berth/port = locate() in loc
	if(istype(port, /obj/docking_port/stationary/overmap_berth/standard))
		for(var/obj/docking_port/stationary/other in loc)
			if(other != port && other != berth)
				return other
		return null
	if(port)
		return port
	return ..()

/** The emergency controller normally ignores occupancy; shared bays must not crush expedition ships. */
/obj/docking_port/mobile/emergency/canDock(obj/docking_port/stationary/target)
	if(istype(target?.get_docked(), /obj/docking_port/mobile/overmap_ship))
		return SHUTTLE_SOMEONE_ELSE_DOCKED
	return ..()

/** Every evacuation call path ends here; expedition hulls yield the shared bay without propulsion. */
/obj/docking_port/mobile/emergency/request(obj/docking_port/stationary/S, area/signal_origin, reason, red_alert, set_coefficient = null)
	. = ..()
	// Only opt-in overmap maps place expedition bays on the evacuation berth.
	if(mode == SHUTTLE_CALL && SSmapping.current_map.overmap)
		clear_overmap_bay(SSshuttle.getDock("emergency_home"))

/** Arrival retries cover hulls that finished docking during the call or could not leave on the first attempt. */
/obj/docking_port/mobile/emergency/initiate_docking(obj/docking_port/stationary/new_dock, movement_direction, force = FALSE)
	if(!force && mode == SHUTTLE_CALL)
		clear_overmap_bay(new_dock)
	return ..()

/**
 * Start a service departure for an expedition hull docked at a station bay sharing the evacuation berth.
 *
 * Native occupancy keeps the bay blocked until the hull physically leaves, so crush protection is unchanged.
 * Arguments:
 * * home - Stationary port the evacuation shuttle is heading to
 */
/obj/docking_port/mobile/emergency/proc/clear_overmap_bay(obj/docking_port/stationary/home)
	if(QDELETED(home))
		return
	for(var/obj/docking_port/stationary/overmap_berth/bay in home.loc)
		var/obj/docking_port/mobile/overmap_ship/ship = bay.get_docked()
		var/datum/overmap/navigation/space/navigation = istype(ship) ? ship.get_navigation() : null
		if(navigation?.docked?.berth == bay)
			INVOKE_ASYNC(navigation, TYPE_PROC_REF(/datum/overmap/navigation/space, yield_station_bay))

/** A called evacuation shuttle claims the shared bay before arrival; native occupancy covers its stay. */
/obj/docking_port/mobile/overmap_ship/canDock(obj/docking_port/stationary/target)
	. = ..()
	if(. != SHUTTLE_CAN_DOCK || !istype(target, /obj/docking_port/stationary/overmap_berth) || SSshuttle.emergency?.mode != SHUTTLE_CALL)
		return .
	for(var/obj/docking_port/stationary/home in target.loc)
		if(home.shuttle_id == "emergency_home")
			return SHUTTLE_SOMEONE_ELSE_DOCKED
	return .

/** Service departure from a shared bay: no propulsion, fuel or helm order; the hull keeps its virtual position. */
/datum/overmap/navigation/space/proc/yield_station_bay()
	var/datum/overmap/site/space/site = docked
	var/datum/overmap/berth_reservation/claim = site?.berth_reservation
	if(!site?.physical_docking || relocating || preparing || ship_docking || QDELETED(flight_berth) || !is_operational() || site.berth_reservation?.ship != src || vessel.get_docked() != site.berth)
		return
	var/obj/docking_port/stationary/overmap_flight/berth = flight_berth
	var/turf/original_position = get_turf(berth)
	var/moved = FALSE
	var/exception/relocation_error
	preparing = TRUE
	try
		if(position_service_berth(site))
			moved = relocate(berth)
	catch(var/exception/failure)
		relocation_error = failure
	// Searching moves only our empty marker. Restore it if the physical hull never left the bay.
	if(!moved && !QDELETED(berth) && !QDELETED(vessel) && vessel.get_docked() == site.berth)
		berth.forceMove(original_position)
	if(QDELETED(src))
		return
	preparing = FALSE
	if(relocation_error)
		throw relocation_error
	if(!moved)
		status = "Причал не освобождён: нет безопасной орбитальной стоянки"
		return
	// Native relocation yields; only a hull still holding this dock state drops it.
	if(docked != site)
		return
	claim?.release(src)
	docked = null
	if(selected_site_id == site.id || (site.docking_target && selected_site_id == site.docking_target.id))
		selected_site_id = null
		prepared_site = null
	stop("Причал станции освобождён для эвакуационного шаттла")
	navigation_notice("Причал станции освобождён для эвакуационного шаттла; корабль переведён на орбитальную стоянку.")

/**
 * Living crew away from the station network miss station-wide announcements: a ship in flight,
 * an expedition sector and a planet all occupy away levels. A ship docked at the station shares its level.
 * Ghosts keep receiving them.
 */
/proc/overmap_out_of_station_contact(mob/target)
	if(!isliving(target))
		return FALSE
	var/turf/position = get_turf(target)
	return !!position && SSmapping.level_trait(position.z, ZTRAIT_AWAY)
