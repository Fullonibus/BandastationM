#define ST_RADAR_ACTIVE_MULTIPLIER 1.5
#define ST_RADAR_EMISSION_MEMORY (12 SECONDS)
#define ST_RADAR_EMISSION_CELL 120
#define ST_RADAR_SHIP_EMISSION_RANGE 1200

/datum/stationtrauma_overmap
	/// Earliest time another pulse can be sent at full power.
	var/next_scan = 0
	/// Crew request, retained while the radar is temporarily unable to emit.
	var/active_radar_enabled = FALSE

/datum/stationtrauma_overmap/proc/active_radar_range()
	return passive_radar_range() * ST_RADAR_ACTIVE_MULTIPLIER

/// A powered console supplies the transmitter on installations without a tactical distributor.
/datum/stationtrauma_overmap/proc/radar_power_source()
	return null

/// Fraction of rated transmitter power, optionally paying for a pulse from the local APC.
/datum/stationtrauma_overmap/proc/radar_active_fraction(pay = FALSE)
	var/obj/machinery/device = radar_power_source()
	if(!device)
		return 0
	if(pay)
		return device.use_energy(ST_RADAR_PULSE_ENERGY, force = FALSE) == ST_RADAR_PULSE_ENERGY
	return device.available_energy() >= ST_RADAR_PULSE_ENERGY

/// Use the same refractory period for all consoles even when the mode is toggled.
/datum/stationtrauma_overmap/proc/radar_cooldown_left(power_fraction)
	var/ready_at = next_scan
	if(next_scan && power_fraction >= ST_RADAR_MIN_ACTIVE_POWER)
		ready_at += ST_RADAR_ACTIVE_FIX * (1 / power_fraction - 1)
	return max(0, ready_at - world.time)

/datum/stationtrauma_overmap/proc/begin_radar_pulse()
	if(!radar_can_emit())
		return FALSE
	var/power_fraction = radar_active_fraction()
	if(power_fraction < ST_RADAR_MIN_ACTIVE_POWER || radar_cooldown_left(power_fraction) || radar_active_fraction(pay = TRUE) < ST_RADAR_MIN_ACTIVE_POWER)
		return FALSE
	last_ping = world.time
	next_scan = world.time + ST_RADAR_ACTIVE_FIX
	return TRUE

/datum/stationtrauma_overmap/proc/toggle_active_radar()
	if(!can_toggle_active_radar())
		return FALSE
	active_radar_enabled = !active_radar_enabled
	return TRUE

/datum/stationtrauma_overmap/proc/can_toggle_active_radar()
	return active_radar_enabled || radar_online()

/datum/stationtrauma_overmap/proc/radar_can_emit()
	return radar_online()

/datum/stationtrauma_overmap/proc/radar_data()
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

/datum/stationtrauma_overmap/proc/emit_radar_pulse()
	var/datum/stationtrauma_overmap_sector/space/current_sector = sector
	if(!istype(current_sector) || radar_visibility() == ST_RADAR_HIDDEN)
		return FALSE
	for(var/id in current_sector.ships)
		var/datum/stationtrauma_overmap/receiver = current_sector.ships[id]
		receiver.receive_radar_pulse(src)
	var/datum/stationtrauma_overmap_sector/space/home/home = current_sector
	if(istype(home))
		home.station_radar?.receive_radar_pulse(src)
	return TRUE

/datum/stationtrauma_overmap/space/emit_radar_pulse()
	if(quiet_phase)
		return FALSE
	. = ..()
	if(.)
		radar_pulse_until = world.time + ST_RADAR_EMISSION_MEMORY

/datum/stationtrauma_overmap/proc/receive_radar_pulse(datum/stationtrauma_overmap/source)
	if(source == src || !radar_online() || sector != source.sector)
		return
	var/datum/stationtrauma_overmap_sector/space/space_sector = sector
	if(istype(space_sector) && (space_sector.zone_kind_at(motion.pos_x, motion.pos_y) == "nebula" || space_sector.zone_kind_at(source.motion.pos_x, source.motion.pos_y) == "nebula"))
		return
	var/reach = radar_emission_range()
	if((motion.pos_x - source.motion.pos_x) ** 2 + (motion.pos_y - source.motion.pos_y) ** 2 > reach ** 2)
		return
	// Send the centre of the coarse cell, with no emitter key or live position.
	var/x = floor(source.motion.pos_x / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	var/y = floor(source.motion.pos_y / ST_RADAR_EMISSION_CELL) * ST_RADAR_EMISSION_CELL + ST_RADAR_EMISSION_CELL / 2
	radar_emissions[REF(source)] = list("x" = x, "y" = y, "expires" = world.time + ST_RADAR_EMISSION_MEMORY)
	return TRUE

/datum/stationtrauma_overmap/space/receive_radar_pulse(datum/stationtrauma_overmap/source)
	. = ..()
	if(.)
		invalidate_console_snapshot()

/datum/stationtrauma_overmap/proc/prune_radar_emissions()
	for(var/id in radar_emissions)
		if(radar_emissions[id]["expires"] <= world.time)
			radar_emissions -= id

/datum/stationtrauma_overmap/proc/radar_emission_data()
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

/datum/stationtrauma_overmap/space/radar_active_fraction(pay)
	if(!vessel?.combat_power_managed)
		return ..()
	var/obj/machinery/stationtrauma_combat_power/distributor = vessel.combat_power_ref?.resolve()
	if(!distributor?.can_route(vessel))
		return 0
	if(pay)
		if(distributor.radar_charge < ST_RADAR_PULSE_ENERGY)
			return 0
		distributor.radar_charge -= ST_RADAR_PULSE_ENERGY
	return distributor.active_radar_fraction

/datum/stationtrauma_overmap/space/radar_cooldown_left(power_fraction)
	. = ..()
	var/obj/machinery/stationtrauma_combat_power/distributor = vessel?.combat_power_ref?.resolve()
	if(distributor && power_fraction >= ST_RADAR_MIN_ACTIVE_POWER)
		var/charging_seconds = (ST_RADAR_PULSE_ENERGY - distributor.radar_charge) / (ST_RADAR_ACTIVE_POWER * power_fraction)
		return max(., charging_seconds * (1 SECONDS))

/// Stopping the request remains possible when the equipment has lost power.
/datum/stationtrauma_overmap/space/can_toggle_active_radar()
	return active_radar_enabled || (!quiet_phase && !preparing && !relocating && !approach_started && !!radar_power_source())

/datum/stationtrauma_overmap/space/radar_can_emit()
	var/datum/stationtrauma_overmap_sector/space/space_sector = sector
	if(istype(space_sector) && space_sector.zone_kind_at(motion.pos_x, motion.pos_y) == "nebula")
		return FALSE
	return !quiet_phase && !preparing && !relocating && !approach_started && ..()

/datum/stationtrauma_overmap/space/proc/lock_radar_contact(number)
	if(!isnum(number))
		return FALSE
	for(var/id in ship_observations)
		if(ship_observations[id]["id"] != number)
			continue
		var/list/record = radar_track(id)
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

/datum/stationtrauma_overmap/space/forget_radar_contact(id, emitter)
	. = ..()
	if(radar_lock_id == id)
		clear_radar_lock(lost = TRUE)
		. = TRUE
	if(.)
		invalidate_console_snapshot()

/datum/stationtrauma_overmap/space/proc/update_radar_lock()
	if(radar_lock_id && !radar_track(radar_lock_id))
		clear_radar_lock(lost = TRUE)

/datum/stationtrauma_overmap/space/proc/radar_lock_data()
	if(!radar_lock_id)
		return null
	var/list/record = radar_track(radar_lock_id)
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
	radar_emissions.Cut()
	invalidate_console_snapshot()

#undef ST_RADAR_ACTIVE_MULTIPLIER
#undef ST_RADAR_EMISSION_MEMORY
#undef ST_RADAR_EMISSION_CELL
#undef ST_RADAR_SHIP_EMISSION_RANGE
