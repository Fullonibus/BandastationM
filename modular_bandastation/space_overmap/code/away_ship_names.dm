/datum/controller/subsystem/overmap
	/// Case-insensitive names reserved by away crews for this round.
	VAR_PRIVATE/list/used_away_ship_names = list()
	/// Fallback serial when every suggested callsign is occupied.
	VAR_PRIVATE/away_ship_serial = 0

/// Assign a name once, drawing without replacement and falling back to registry numbers.
/obj/docking_port/mobile/stationtrauma_space/proc/draw_away_ship_name(list/names)
	var/datum/overmap/ship/ship = get_overmap_ship()
	if(ship.away_ship_name)
		return
	ship.away_ship_name = SSovermap.reserve_away_ship_name(src, names)
	name = "ОКН «[ship.away_ship_name]»"
	for(var/obj/machinery/computer/stationtrauma_transponder/nt_patrol/transponder in transponders)
		var/obj/item/circuitboard/computer/stationtrauma_transponder/nt/patrol/board = transponder.circuit
		if(istype(board) && board.loc == transponder)
			board.callsign = ship.away_ship_name

/** Choose a round-unique callsign, falling back to a serial when the mission's names are taken. */
/datum/controller/subsystem/overmap/proc/reserve_away_ship_name(obj/docking_port/mobile/stationtrauma_space/ship, list/names)
	for(var/candidate in shuffle(names))
		if(try_reserve_ship_name(ship, candidate))
			return candidate
	var/fallback
	do
		fallback = "Патруль-[++away_ship_serial]"
	while(!try_reserve_ship_name(ship, fallback))
	return fallback

/** Check live transponders as well as names retained after their ship departed. */
/datum/controller/subsystem/overmap/proc/try_reserve_ship_name(obj/docking_port/mobile/stationtrauma_space/ship, new_name)
	PRIVATE_PROC(TRUE)
	var/registry_key = lowertext(new_name)
	if(used_away_ship_names[registry_key])
		return FALSE

	for(var/obj/docking_port/mobile/stationtrauma_space/vessel in SSshuttle.mobile_docking_ports)
		if(vessel == ship || QDELETED(vessel))
			continue
		if(lowertext(vessel.name) == registry_key)
			return FALSE
		for(var/obj/machinery/computer/stationtrauma_transponder/transponder as anything in vessel.transponders)
			var/obj/item/circuitboard/computer/stationtrauma_transponder/board = transponder.circuit
			if(istype(board) && lowertext(board.callsign) == registry_key)
				return FALSE

	used_away_ship_names[registry_key] = TRUE
	return TRUE
