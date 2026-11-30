#define OVERMAP_QUIET_ENTRY_TIME (4 SECONDS)
#define OVERMAP_QUIET_RECOVERY_TIME (8 SECONDS)
#define OVERMAP_QUIET_THROTTLE 15

/datum/overmap/ship
	var/datum/overmap/quiet_running/quiet_running

/datum/overmap/navigation/space
	/// The physical hull owns this capability throughout registration and withdrawal.
	var/datum/overmap/quiet_running/quiet_running

/datum/overmap/quiet_running
	var/obj/docking_port/mobile/overmap_ship/vessel
	/// Entering, shedding loads, or restoring the grid. Null during normal operation.
	var/phase
	/// End of the current timed transition.
	var/deadline = 0
	/// Weak APC references and their original lighting and equipment settings.
	var/list/channels
	/// The lighting channels have been released during recovery.
	var/lights_restored = FALSE

/// A hull without an APC-controlled grid cannot shed its ordinary loads.
/datum/overmap/quiet_running/New(obj/docking_port/mobile/overmap_ship/hull)
	vessel = hull

/datum/overmap/quiet_running/Destroy()
	restore_channels()
	vessel = null
	return ..()

/datum/overmap/quiet_running/proc/can_run_quiet()
	var/datum/overmap/navigation/space/navigation = vessel?.get_navigation()
	if(!navigation?.is_operational() || navigation.preparing || navigation.relocating || navigation.planning || navigation.jump_target || navigation.approach_started || navigation.arrival_pending || navigation.ship_docking || navigation.planet_flight || navigation.planet_ascent)
		return FALSE
	for(var/area/compartment as anything in vessel.shuttle_areas)
		if(compartment.requires_power && compartment.apc?.area == compartment)
			return TRUE
	return FALSE

/// The recovery fraction is shared by the core and the helm.
/datum/overmap/quiet_running/proc/quiet_recovery()
	if(!phase)
		return 1
	if(phase == "recovering")
		return clamp(1 - (deadline - world.time) / OVERMAP_QUIET_RECOVERY_TIME, 0, 1)
	return 0

/// Whole throttle percent accepted by the helm and shown on the navigation console.
/datum/overmap/quiet_running/proc/quiet_throttle_limit()
	return round(OVERMAP_QUIET_THROTTLE + (100 - OVERMAP_QUIET_THROTTLE) * quiet_recovery())

/// The command specifies the desired state so stale clicks cannot reverse a transition.
/datum/overmap/quiet_running/proc/set_quiet_running(enabled)
	var/datum/overmap/navigation/space/navigation = vessel?.get_navigation()
	if(!navigation)
		return FALSE
	navigation.advance()
	if(enabled)
		if(phase || !can_run_quiet())
			return FALSE
		phase = "entering"
		deadline = world.time + OVERMAP_QUIET_ENTRY_TIME
		navigation.throttle = clamp(navigation.throttle, -OVERMAP_QUIET_THROTTLE, OVERMAP_QUIET_THROTTLE)
		navigation.observer.active_radar_enabled = FALSE
		var/obj/machinery/atmospherics/components/binary/overmap_fusion_core/core = vessel.fusion_core?.resolve()
		if(core?.overdrive)
			core.toggle_overdrive()
		var/obj/machinery/overmap_ship_shield/shield = vessel.combat_shield_ref?.resolve()
		shield?.set_raised(FALSE)
		for(var/obj/machinery/computer/overmap_stealth/device as anything in vessel.stealth_devices)
			device.disable_cloak()
	else
		if(!phase || phase == "recovering")
			return FALSE
		phase = "recovering"
		deadline = world.time + OVERMAP_QUIET_RECOVERY_TIME
		lights_restored = FALSE
	navigation.invalidate_console_snapshot()
	return TRUE

/// Only APCs on this hull are affected. The environmental channel retains its normal power policy.
/datum/overmap/quiet_running/proc/process_quiet_running()
	if(phase == "entering" && world.time >= deadline)
		phase = "quiet"
		channels = list()
		for(var/area/compartment as anything in vessel.shuttle_areas)
			var/obj/machinery/power/apc/apc = compartment.apc
			if(!compartment.requires_power || QDELETED(apc) || apc.area != compartment)
				continue
			channels[WEAKREF(apc)] = list(apc.lighting, apc.equipment)
			apc.lighting = APC_CHANNEL_OFF
			apc.equipment = APC_CHANNEL_OFF
			apc.update()
			apc.update_appearance()
	else if(phase == "recovering")
		if(!lights_restored && quiet_recovery() >= 0.5)
			restore_channels(lights_only = TRUE)
			lights_restored = TRUE
		if(world.time >= deadline)
			restore_channels()
			phase = null
			deadline = 0

/// Restore automatic channels through the APC's normal charge-based thresholds.
/datum/overmap/quiet_running/proc/restore_channels(lights_only = FALSE)
	for(var/datum/weakref/reference as anything in channels)
		var/obj/machinery/power/apc/apc = reference.resolve()
		if(QDELETED(apc) || !vessel?.shuttle_areas[apc.area] || apc.area.apc != apc)
			continue
		var/list/settings = channels[reference]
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
		channels = null

/// Never turn a dead APC's manually enabled channel into a source of power.
/datum/overmap/quiet_running/proc/quiet_restored_channel(obj/machinery/power/apc/apc, setting)
	switch(setting)
		if(APC_CHANNEL_AUTO_ON, APC_CHANNEL_AUTO_OFF)
			return APC_CHANNEL_AUTO_OFF
		if(APC_CHANNEL_ON)
			return apc.cell?.charge > 0 ? APC_CHANNEL_ON : APC_CHANNEL_OFF
	return APC_CHANNEL_OFF

#undef OVERMAP_QUIET_ENTRY_TIME
#undef OVERMAP_QUIET_RECOVERY_TIME
#undef OVERMAP_QUIET_THROTTLE
