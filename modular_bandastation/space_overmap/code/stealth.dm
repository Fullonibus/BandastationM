/obj/item/circuitboard/computer/stationtrauma_stealth
	name = "установка радиолокационной маскировки"
	build_path = /obj/machinery/computer/stationtrauma_stealth

/obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	name = "установка маскировки Синдиката"
	build_path = /obj/machinery/computer/stationtrauma_stealth/syndicate

/datum/uplink_item/stealthy_tools/ship_cloak
	name = "Плата корабельной маскировки Синдиката"
	desc = "Плата установки радиолокационной маскировки для корабля с навигационной консолью."
	item = /obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	cost = 8
	purchasable_from = UPLINK_NUKE_OPS

/datum/design/board/shuttle/stationtrauma_stealth
	name = "Плата установки маскировки"
	desc = "Управляет радиолокационной маскировкой корпуса корабля."
	build_path = /obj/item/circuitboard/computer/stationtrauma_stealth

/obj/machinery/computer/stationtrauma_stealth
	name = "установка радиолокационной маскировки"
	desc = "Ослабляет отражённый радиолокационный сигнал корпуса. Управляется с консоли боевого питания."
	processing_flags = START_PROCESSING_MANUALLY
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/stationtrauma_stealth
	/// Electrical load routed through the ship's Systems circuit.
	var/cloak_watts = 60 KILO WATTS
	/// Fraction of the field's paid electrical work coupled back into the core as heat.
	var/core_heat_fraction = 0.4
	var/activation_delay = 4 SECONDS
	var/recovery_delay = 12 SECONDS
	var/cloak_cooldown = 180 SECONDS
	/// Signature retained while the field is disrupted by normal thrust alone.
	var/full_thrust_signature = 1
	/// Whether firing, local ship emissions and power loss are ignored.
	var/admin_cloak = FALSE
	var/datum/weakref/vessel_ref
	var/cloak_requested = FALSE
	/// Whether the installation has spun up and received operating power.
	var/cloaked = FALSE
	var/activate_at = 0
	var/ready_at = 0
	var/recover_at = 0
	var/field_disruption
	var/field_visibility = ST_RADAR_VISIBLE
	var/paid_watts = 0

/obj/machinery/computer/stationtrauma_stealth/syndicate
	name = "установка маскировки Синдиката"
	circuit = /obj/item/circuitboard/computer/stationtrauma_stealth/syndicate
	cloak_watts = 36 KILO WATTS
	core_heat_fraction = 0.25
	activation_delay = 2 SECONDS
	recovery_delay = 8 SECONDS
	cloak_cooldown = 120 SECONDS
	full_thrust_signature = 0.7

/obj/machinery/computer/stationtrauma_stealth/admin
	name = "экспериментальная установка абсолютной маскировки"
	circuit = null
	use_power = NO_POWER_USE
	cloak_watts = 0
	core_heat_fraction = 0
	activation_delay = 0
	recovery_delay = 0
	cloak_cooldown = 0
	admin_cloak = TRUE

/obj/machinery/computer/stationtrauma_stealth/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/computer/stationtrauma_stealth/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/old_hull = vessel_ref?.resolve()
	var/obj/docking_port/mobile/stationtrauma_space/hull = port
	if(!istype(hull) || !hull.shuttle_areas[get_area(src)] || !hull.is_in_shuttle_bounds(src))
		hull = null
	if(old_hull == hull)
		return
	disable_cloak()
	old_hull?.stealth_devices.Remove(src)
	vessel_ref = hull ? WEAKREF(hull) : null
	if(hull)
		hull.stealth_devices |= src

/obj/machinery/computer/stationtrauma_stealth/Destroy()
	disable_cloak()
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	hull?.stealth_devices.Remove(src)
	vessel_ref = null
	return ..()

/obj/machinery/computer/stationtrauma_stealth/on_set_machine_stat(old_value)
	. = ..()
	if((machine_stat & (BROKEN | MAINT)) || (!admin_cloak && (machine_stat & NOPOWER)))
		disable_cloak()

/obj/machinery/computer/stationtrauma_stealth/process(seconds_per_tick)
	if(!cloak_requested)
		return
	if(hardware_status() != "ready")
		disable_cloak()
		return
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref.resolve()
	if(admin_cloak || hull.combat_power_managed || seconds_per_tick <= 0)
		return
	var/demand = cloak_power_demand(seconds_per_tick)
	if(demand)
		receive_cloak_power(use_energy(demand, ignore_apc = TRUE, force = FALSE), seconds_per_tick)

/obj/machinery/computer/stationtrauma_stealth/proc/hardware_status()
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
	if(QDELETED(hull) || !anchored || panel_open || !hull.shuttle_areas[get_area(src)] || !hull.is_in_shuttle_bounds(src) || (machine_stat & (BROKEN | MAINT)))
		return "broken"
	if(admin_cloak)
		return "ready"
	if(machine_stat & NOPOWER)
		return "unpowered"
	if(hull.combat_power_managed)
		var/obj/machinery/stationtrauma_combat_power/distributor = hull.combat_power_ref?.resolve()
		if(!distributor?.can_route(hull))
			return "unpowered"
	else
		var/area/compartment = get_area(src)
		if(!compartment.requires_power || !compartment.apc?.operating || !compartment.apc.terminal?.powernet)
			return "unpowered"
	var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = hull.fusion_core?.resolve()
	return !core || core.thrust_block_reason() ? "core" : "ready"

/obj/machinery/computer/stationtrauma_stealth/proc/radar_status()
	var/status = hardware_status()
	var/deadline = 0
	if(status == "ready")
		if(cloaked)
			status = field_disruption || (field_visibility != ST_RADAR_VISIBLE ? "masked" : "recovering")
			deadline = recover_at
		else if(cloak_requested)
			status = "starting"
			deadline = activate_at
		else if(world.time < ready_at)
			status = "cooldown"
			deadline = ready_at
	return list(
		"status" = status,
		"requested" = cloak_requested,
		"seconds" = max(0, (deadline - world.time) / (1 SECONDS)),
		"watts" = paid_watts,
		"rated_watts" = cloak_watts,
	)

/obj/machinery/computer/stationtrauma_stealth/proc/enable_cloak()
	if(cloak_requested || world.time < ready_at || hardware_status() != "ready")
		return FALSE
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref.resolve()
	if(hull.get_navigation()?.quiet_phase)
		return FALSE
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in hull.stealth_devices)
		if(device.cloak_requested)
			return FALSE
	cloak_requested = TRUE
	activate_at = world.time + activation_delay
	begin_processing()
	if(admin_cloak)
		cloaked = TRUE
		update_field(hull)
	return TRUE

/obj/machinery/computer/stationtrauma_stealth/proc/disable_cloak()
	if(!cloak_requested)
		return FALSE
	end_processing()
	cloak_requested = FALSE
	cloaked = FALSE
	activate_at = 0
	recover_at = 0
	field_disruption = null
	paid_watts = 0
	ready_at = world.time + cloak_cooldown
	if(field_visibility != ST_RADAR_VISIBLE)
		field_visibility = ST_RADAR_VISIBLE
		var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref?.resolve()
		hull?.get_navigation()?.radar_stealth_changed()
	return TRUE

/// Reserve a complete field upkeep grant once activation has finished.
/obj/machinery/computer/stationtrauma_stealth/proc/cloak_power_demand(seconds_per_tick)
	if(!cloak_requested || admin_cloak || world.time < activate_at)
		return 0
	if(hardware_status() != "ready")
		disable_cloak()
		return 0
	return cloak_watts * seconds_per_tick

/// Account only for work actually delivered to a requested field, even while it is disrupted.
/obj/machinery/computer/stationtrauma_stealth/proc/receive_cloak_power(joules, seconds_per_tick)
	if(joules <= 0)
		disable_cloak()
		return
	paid_watts = joules / seconds_per_tick
	cloaked = TRUE
	var/obj/docking_port/mobile/stationtrauma_space/hull = vessel_ref.resolve()
	var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = hull.fusion_core.resolve()
	core.heat += joules * core_heat_fraction / core.thermal_capacity
	update_field(hull)

/// A failed condition restarts the recovery window only after all interference clears.
/obj/machinery/computer/stationtrauma_stealth/proc/update_field(obj/docking_port/mobile/stationtrauma_space/hull)
	if(!cloaked)
		return
	var/visibility = ST_RADAR_HIDDEN
	if(!admin_cloak)
		var/previous_disruption = field_disruption
		field_disruption = null
		if(hull.combat_shield_active())
			field_disruption = "shields"
		else
			var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = hull.fusion_core?.resolve()
			if(core?.overdrive_active())
				field_disruption = "overdrive"
			else if(hull.engines_running && hull.get_navigation() && hull.get_navigation().commanded_thrust() * hull.get_navigation().engine_fraction() > 0.25)
				field_disruption = "thrust"
		if(field_disruption)
			recover_at = 0
		else if(previous_disruption)
			recover_at = world.time + recovery_delay
		visibility = field_disruption || world.time < recover_at ? ST_RADAR_VISIBLE : ST_RADAR_VISUAL_ONLY
	if(field_visibility != visibility)
		field_visibility = visibility
		hull.get_navigation()?.radar_stealth_changed(visibility == ST_RADAR_HIDDEN)

/datum/stationtrauma_overmap/space/proc/stealth_equipment(requested_only = FALSE)
	RETURN_TYPE(/obj/machinery/computer/stationtrauma_stealth)
	var/obj/machinery/computer/stationtrauma_stealth/fallback
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel?.stealth_devices)
		if(device.cloak_requested)
			return device
		if(!requested_only && (!fallback || fallback.hardware_status() != "ready" || world.time < fallback.ready_at))
			fallback = device
	return fallback

/datum/stationtrauma_overmap/space/radar_visibility()
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel?.stealth_devices)
		if(device.cloaked)
			return device.field_visibility
	return ST_RADAR_VISIBLE

/datum/stationtrauma_overmap/space/proc/update_stealth_field()
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel?.stealth_devices)
		if(device.cloaked)
			device.update_field(vessel)
			return

/datum/stationtrauma_overmap/space/proc/toggle_stealth()
	var/obj/machinery/computer/stationtrauma_stealth/device = stealth_equipment()
	return device?.cloak_requested ? device.disable_cloak() : device?.enable_cloak()

/datum/stationtrauma_overmap/space/proc/reveal_weapon_discharge(weapon = TRUE)
	if(weapon)
		radar_shot_until = world.time + ST_RADAR_ACTIVE_FIX
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in vessel.stealth_devices)
		if(!device.admin_cloak)
			device.disable_cloak()

/datum/stationtrauma_overmap/space/proc/radar_stealth_changed(absolute = FALSE)
	var/vessel_id = vessel.shuttle_id
	if(absolute)
		sector?.purge_sensor_traces(vessel_id, src)
		return
	for(var/id in sector?.ships)
		var/datum/stationtrauma_overmap/space/pilot = sector.ships[id]
		if(!istype(pilot))
			continue
		if(pilot.ship_observations[vessel_id])
			pilot.invalidate_console_snapshot()
		if(pilot.radar_lock_id == vessel_id)
			pilot.update_radar_lock()
	var/datum/stationtrauma_overmap_sector/space/home/home = sector
	if(istype(home) && home.station_radar?.ship_observations[vessel_id])
		home.invalidate_station_radar_chart()
