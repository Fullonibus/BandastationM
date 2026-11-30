#define ST_QUIET_ENTRY_TIME (4 SECONDS)
#define ST_QUIET_RECOVERY_TIME (8 SECONDS)
#define ST_QUIET_THROTTLE 15

/datum/stationtrauma_overmap/space
	/// Entering, shedding loads, or restoring the grid. Null during normal operation.
	var/quiet_phase
	/// End of the current timed transition.
	var/quiet_deadline = 0
	/// Weak APC references and their original lighting and equipment settings.
	var/list/quiet_channels
	/// The lighting channels have been released during recovery.
	var/quiet_lights_restored = FALSE

/// A hull without an APC-controlled grid cannot shed its ordinary loads.
/datum/stationtrauma_overmap/space/proc/can_run_quiet()
	if(!is_operational() || preparing || relocating || planning || jump_target || approach_started || arrival_pending || ship_docking || planet_flight || planet_ascent)
		return FALSE
	for(var/area/compartment as anything in vessel.shuttle_areas)
		if(compartment.requires_power && compartment.apc?.area == compartment)
			return TRUE
	return FALSE

/// The recovery fraction is shared by the core and the helm.
/datum/stationtrauma_overmap/space/proc/quiet_recovery()
	if(!quiet_phase)
		return 1
	if(quiet_phase == "recovering")
		return clamp(1 - (quiet_deadline - world.time) / ST_QUIET_RECOVERY_TIME, 0, 1)
	return 0

/// Whole throttle percent accepted by the helm and shown on the navigation console.
/datum/stationtrauma_overmap/space/proc/quiet_throttle_limit()
	return round(ST_QUIET_THROTTLE + (100 - ST_QUIET_THROTTLE) * quiet_recovery())

/// The command specifies the desired state so stale clicks cannot reverse a transition.
/datum/stationtrauma_overmap/space/proc/set_quiet_running(enabled)
	advance()
	if(enabled)
		if(quiet_phase || !can_run_quiet())
			return FALSE
		quiet_phase = "entering"
		quiet_deadline = world.time + ST_QUIET_ENTRY_TIME
		throttle = clamp(throttle, -ST_QUIET_THROTTLE, ST_QUIET_THROTTLE)
		active_radar_enabled = FALSE
		var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = vessel.fusion_core?.resolve()
		if(core?.overdrive)
			core.toggle_overdrive()
		var/obj/machinery/stationtrauma_ship_shield/shield = vessel.combat_shield_ref?.resolve()
		shield?.set_raised(FALSE)
		for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel.stealth_devices)
			device.disable_cloak()
	else
		if(!quiet_phase || quiet_phase == "recovering")
			return FALSE
		quiet_phase = "recovering"
		quiet_deadline = world.time + ST_QUIET_RECOVERY_TIME
		quiet_lights_restored = FALSE
	return TRUE

/// Only APCs on this hull are affected. The environmental channel retains its normal power policy.
/datum/stationtrauma_overmap/space/proc/process_quiet_running()
	if(quiet_phase == "entering" && world.time >= quiet_deadline)
		quiet_phase = "quiet"
		quiet_channels = list()
		for(var/area/compartment as anything in vessel.shuttle_areas)
			var/obj/machinery/power/apc/apc = compartment.apc
			if(!compartment.requires_power || QDELETED(apc) || apc.area != compartment)
				continue
			quiet_channels[WEAKREF(apc)] = list(apc.lighting, apc.equipment)
			apc.lighting = APC_CHANNEL_OFF
			apc.equipment = APC_CHANNEL_OFF
			apc.update()
			apc.update_appearance()
	else if(quiet_phase == "recovering")
		if(!quiet_lights_restored && quiet_recovery() >= 0.5)
			restore_quiet_channels(lights_only = TRUE)
			quiet_lights_restored = TRUE
		if(world.time >= quiet_deadline)
			restore_quiet_channels()
			quiet_phase = null
			quiet_deadline = 0

/// Restore automatic channels through the APC's normal charge-based thresholds.
/datum/stationtrauma_overmap/space/proc/restore_quiet_channels(lights_only = FALSE)
	for(var/datum/weakref/reference as anything in quiet_channels)
		var/obj/machinery/power/apc/apc = reference.resolve()
		if(QDELETED(apc) || !vessel?.shuttle_areas[apc.area] || apc.area.apc != apc)
			continue
		var/list/settings = quiet_channels[reference]
		var/changed = FALSE
		if(!isnull(settings[1]))
			if(apc.lighting == APC_CHANNEL_OFF)
				apc.lighting = quiet_restored_channel(apc, settings[1])
				changed = TRUE
			settings[1] = null
		if(!lights_only && apc.equipment == APC_CHANNEL_OFF)
			apc.equipment = quiet_restored_channel(apc, settings[2])
			changed = TRUE
		if(changed)
			apc.update()
			apc.update_appearance()
	if(!lights_only)
		quiet_channels = null

/// Never turn a dead APC's manually enabled channel into a source of power.
/datum/stationtrauma_overmap/space/proc/quiet_restored_channel(obj/machinery/power/apc/apc, setting)
	switch(setting)
		if(APC_CHANNEL_AUTO_ON, APC_CHANNEL_AUTO_OFF)
			return APC_CHANNEL_AUTO_OFF
		if(APC_CHANNEL_ON)
			return apc.cell?.charge > 0 ? APC_CHANNEL_ON : APC_CHANNEL_OFF
	return APC_CHANNEL_OFF

#undef ST_QUIET_ENTRY_TIME
#undef ST_QUIET_RECOVERY_TIME
#undef ST_QUIET_THROTTLE
