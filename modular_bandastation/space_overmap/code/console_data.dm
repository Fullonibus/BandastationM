/datum/stationtrauma_overmap/space
	/// Sensor and effect lists shared by consoles reading this hull during one TGUI cycle.
	var/list/console_snapshot
	/// Earliest time the next reader must refresh moving contacts and effects.
	var/console_snapshot_expires = 0

/** Build each requested layer once, even when several consoles open just after an invalidation. */
/datum/stationtrauma_overmap/space/proc/console_chart_snapshot(include_navigation, include_weapon_effects)
	if(!console_snapshot || world.time >= console_snapshot_expires)
		console_snapshot = list("ship_contacts" = observer.ship_echo_data())
		console_snapshot_expires = world.time + SStgui.wait
	if(include_navigation)
		console_snapshot["drop_pods"] ||= drop_pod_echo_data()
		console_snapshot["emissions"] ||= observer.radar_emission_data()
	if(include_weapon_effects)
		console_snapshot["kinetic_shots"] ||= kinetic_echo_data()
		console_snapshot["impact_waves"] ||= kinetic_impact_data()
	return console_snapshot

/** Force the next console read to use the current sensor observations and effects. */
/datum/stationtrauma_overmap/space/proc/invalidate_console_snapshot()
	console_snapshot = null
