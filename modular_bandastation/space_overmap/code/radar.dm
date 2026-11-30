#define ST_RADAR_ACTIVE_MULTIPLIER 1.5
#define ST_RADAR_EMISSION_MEMORY (12 SECONDS)
#define ST_RADAR_EMISSION_CELL 120
#define ST_RADAR_SHIP_EMISSION_RANGE 1200

/datum/overmap/observer
	/// Earliest time another pulse can be sent at full power.
	var/next_scan = 0
	/// Crew request, retained while the radar is temporarily unable to emit.
	var/active_radar_enabled = FALSE

/datum/overmap/observer/proc/radar_online()
	return navigation.radar_online()

/datum/overmap/observer/proc/radar_power_source()
	return navigation.radar_power_source()

/datum/overmap/observer/proc/passive_radar_range()
	return navigation.passive_radar_range()

/datum/overmap/observer/proc/active_radar_range()
	return navigation.active_radar_range()

/datum/overmap/observer/proc/radar_emission_range()
	return navigation.radar_emission_range()

/datum/stationtrauma_overmap/proc/active_radar_range()
	return passive_radar_range() * ST_RADAR_ACTIVE_MULTIPLIER

/// A powered console supplies the transmitter on installations without a tactical distributor.
/datum/stationtrauma_overmap/proc/radar_power_source()
	return null

/// Fraction of rated transmitter power, optionally paying for a pulse from the local APC.
/datum/overmap/observer/proc/radar_active_fraction(pay = FALSE)
	var/obj/machinery/device = radar_power_source()
	if(!device)
		return 0
	if(pay)
		return device.use_energy(ST_RADAR_PULSE_ENERGY, force = FALSE) == ST_RADAR_PULSE_ENERGY
	return device.available_energy() >= ST_RADAR_PULSE_ENERGY

/// Use the same refractory period for all consoles even when the mode is toggled.
/datum/overmap/observer/proc/radar_cooldown_left(power_fraction)
	var/ready_at = next_scan
	if(next_scan && power_fraction >= ST_RADAR_MIN_ACTIVE_POWER)
		ready_at += ST_RADAR_ACTIVE_FIX * (1 / power_fraction - 1)
	return max(0, ready_at - world.time)

/datum/overmap/observer/proc/begin_radar_pulse()
	if(!radar_can_emit())
		return FALSE
	var/power_fraction = radar_active_fraction()
	if(power_fraction < ST_RADAR_MIN_ACTIVE_POWER || radar_cooldown_left(power_fraction) || radar_active_fraction(pay = TRUE) < ST_RADAR_MIN_ACTIVE_POWER)
		return FALSE
	last_ping = world.time
	next_scan = world.time + ST_RADAR_ACTIVE_FIX
	return TRUE

/datum/overmap/observer/proc/can_toggle_active_radar()
	return active_radar_enabled || radar_online()

/datum/overmap/observer/proc/radar_can_emit()
	return radar_online()

/datum/overmap/observer/proc/toggle_active_radar()
	if(!can_toggle_active_radar())
		return FALSE
	active_radar_enabled = !active_radar_enabled
	return TRUE

/datum/overmap/observer/proc/radar_data()
	var/online = radar_online()
	var/power_fraction = radar_can_emit() ? radar_active_fraction() : 0
	return list(
		"online" = online,
		"active_enabled" = active_radar_enabled,
		"active_powered" = power_fraction >= ST_RADAR_MIN_ACTIVE_POWER,
		"active_range" = active_radar_range(),
		"cooldown" = radar_cooldown_left(power_fraction) / (1 SECONDS),
	)

/datum/stationtrauma_overmap/proc/radar_emission_range()
	return ST_RADAR_SHIP_EMISSION_RANGE

/datum/overmap/observer/proc/emit_radar_pulse()
	var/datum/stationtrauma_overmap_sector/chart = get_sector()
	if(!chart || (navigation && navigation.radar_visibility() == ST_RADAR_HIDDEN))
		return FALSE
	var/datum/stationtrauma_overmap/space/ship = navigation
	if(istype(ship) && ship.quiet_running.phase)
		return FALSE
	chart.broadcast_radar_pulse(src)
	if(istype(ship))
		ship.signature.radar_pulse_until = world.time + ST_RADAR_EMISSION_MEMORY
	return TRUE

/datum/stationtrauma_overmap_sector/proc/broadcast_radar_pulse(datum/overmap/observer/source)
	for(var/datum/overmap/observer/receiver as anything in get_observers())
		receiver.receive_radar_pulse(source)

/datum/overmap/observer/proc/receive_radar_pulse(datum/overmap/observer/source)
	if(source == src || !radar_online() || get_sector() != source.get_sector())
		return
	var/datum/stationtrauma_overmap_sector/space/space_sector = get_sector()
	if(istype(space_sector) && (space_sector.zone_kind_at(position_x(), position_y()) == "nebula" || space_sector.zone_kind_at(source.position_x(), source.position_y()) == "nebula"))
		return
	var/reach = radar_emission_range()
	if((position_x() - source.position_x()) ** 2 + (position_y() - source.position_y()) ** 2 > reach ** 2)
		return
	// Send the centre of the coarse cell, with no emitter key or live position.
	var/x = floor(source.position_x() / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	var/y = floor(source.position_y() / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	radar_emissions[REF(source)] = list("x" = x, "y" = y, "expires" = world.time + ST_RADAR_EMISSION_MEMORY)
	chart_changed()
	return TRUE

/datum/overmap/observer/proc/chart_changed()
	var/datum/stationtrauma_overmap/space/ship = navigation
	if(istype(ship))
		ship.invalidate_console_snapshot()

/datum/overmap/observer/proc/prune_radar_emissions()
	for(var/id in radar_emissions)
		if(radar_emissions[id]["expires"] <= world.time)
			radar_emissions -= id

/datum/overmap/observer/proc/radar_emission_data()
	var/list/visible = list()
	var/list/cells = list()
	for(var/id in radar_emissions)
		var/list/echo = radar_emissions[id]
		if(echo["expires"] <= world.time)
			continue
		var/cell = "[echo["x"]]:[echo["y"]]"
		var/list/previous = cells[cell]
		if(!previous || echo["expires"] > previous["expires"])
			cells[cell] = echo
	for(var/cell in cells)
		var/list/echo = cells[cell]
		visible += list(list(
			"x" = echo["x"], "y" = echo["y"], "radius" = ST_RADAR_EMISSION_CELL,
			"pulse" = echo["expires"],
			"age" = (world.time + ST_RADAR_EMISSION_MEMORY - echo["expires"]) / (1 SECONDS),
			"duration" = ST_RADAR_EMISSION_MEMORY / (1 SECONDS),
		))
	return visible

/datum/stationtrauma_overmap/space
	/// One combat track shared by the helm and all fire control consoles.
	var/radar_lock_id
	/// Retained indication until a replacement target is acquired or the crew acknowledges it.
	var/radar_target_lost = FALSE

/datum/stationtrauma_overmap/space/passive_radar_range()
	if(!vessel?.combat_power_managed)
		return sensor_range
	var/obj/machinery/stationtrauma_combat_power/distributor = vessel.combat_power_ref?.resolve()
	return distributor?.can_route(vessel) ? sensor_range * distributor.passive_radar_fraction : 0

/datum/stationtrauma_overmap/space/active_radar_range()
	return sensor_range * ST_RADAR_ACTIVE_MULTIPLIER

/datum/stationtrauma_overmap/space/radar_emission_range()
	return sensor_range > 0 ? ..() * passive_radar_range() / sensor_range : 0

/datum/stationtrauma_overmap/space/radar_online()
	return passive_radar_range() > 0 && !!radar_power_source()

/datum/stationtrauma_overmap/space/radar_power_source()
	if(!is_operational() || jump_target || jump_phase)
		return null
	for(var/obj/machinery/computer/stationtrauma_space_navigation/device as anything in vessel.radar_consoles)
		if(!QDELETED(device) && device.anchored && !device.panel_open && device.is_operational && vessel.shuttle_areas[get_area(device)])
			return device
	return null

/datum/overmap/observer/ship/radar_active_fraction(pay)
	var/datum/stationtrauma_overmap/space/ship = navigation
	if(!ship.vessel?.combat_power_managed)
		return ..()
	var/obj/machinery/stationtrauma_combat_power/distributor = ship.vessel.combat_power_ref?.resolve()
	return distributor?.transmitter_fraction(ship.vessel, pay) || 0

/datum/overmap/observer/ship/radar_cooldown_left(power_fraction)
	var/datum/stationtrauma_overmap/space/ship = navigation
	. = ..()
	var/obj/machinery/stationtrauma_combat_power/distributor = ship.vessel?.combat_power_ref?.resolve()
	if(distributor && power_fraction >= ST_RADAR_MIN_ACTIVE_POWER)
		var/charging_seconds = (ST_RADAR_PULSE_ENERGY - distributor.radar_charge) / (ST_RADAR_ACTIVE_POWER * power_fraction)
		return max(., charging_seconds * (1 SECONDS))

/// Stopping the request remains possible when the equipment has lost power.
/datum/overmap/observer/ship/can_toggle_active_radar()
	var/datum/stationtrauma_overmap/space/ship = navigation
	return active_radar_enabled || (!ship.quiet_running.phase && !ship.preparing && !ship.relocating && !ship.approach_started && !!radar_power_source())

/datum/overmap/observer/ship/radar_can_emit()
	var/datum/stationtrauma_overmap/space/ship = navigation
	var/datum/stationtrauma_overmap_sector/space/space_sector = ship.sector
	if(istype(space_sector) && space_sector.zone_kind_at(ship.motion.pos_x, ship.motion.pos_y) == "nebula")
		return FALSE
	return !ship.quiet_running.phase && !ship.preparing && !ship.relocating && !ship.approach_started && ..()

/datum/stationtrauma_overmap/space/proc/lock_radar_contact(number)
	if(!isnum(number))
		return FALSE
	for(var/id in observer.ship_observations)
		if(observer.ship_observations[id]["id"] != number)
			continue
		var/list/record = observer.radar_track(id)
		if(!record)
			return FALSE
		var/list/own_identity = transponder_identity()
		var/list/identity = record["identity"]
		if(own_identity && identity && own_identity["faction"] == identity["faction"])
			return FALSE
		radar_lock_id = id
		radar_target_lost = FALSE
		return TRUE
	return FALSE

/datum/stationtrauma_overmap/space/proc/clear_radar_lock(lost = FALSE)
	var/had_lock = !!radar_lock_id || radar_target_lost
	radar_target_lost = lost && !!radar_lock_id
	radar_lock_id = null
	return had_lock

/datum/stationtrauma_overmap/space/proc/update_radar_lock()
	if(radar_lock_id && !observer.radar_track(radar_lock_id))
		clear_radar_lock(lost = TRUE)

/datum/stationtrauma_overmap/space/proc/radar_lock_data()
	if(!radar_lock_id)
		return null
	var/list/record = observer.radar_track(radar_lock_id)
	if(!record)
		return null
	return list(
		"id" = record["id"], "x" = record["x"], "y" = record["y"],
		"vx" = record["vx"], "vy" = record["vy"],
		"identity" = record["identity"],
		"mode" = record["mode"], "trackable" = TRUE,
		"age" = (world.time - record["seen"]) / (1 SECONDS),
	)

/datum/stationtrauma_overmap/space/proc/reset_radar_sector()
	clear_radar_lock(lost = TRUE)
	observer.radar_emissions.Cut()
	invalidate_console_snapshot()

#undef ST_RADAR_ACTIVE_MULTIPLIER
#undef ST_RADAR_EMISSION_MEMORY
#undef ST_RADAR_EMISSION_CELL
#undef ST_RADAR_SHIP_EMISSION_RANGE
