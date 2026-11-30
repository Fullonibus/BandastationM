/** A local gunnery station on the same hull as its physical mounts. */
/obj/machinery/computer/stationtrauma_weapon_console
	name = "оружейная консоль"
	desc = "Карта сектора для ручного наведения и управления залпом выбранных корабельных орудий."
	icon = 'modular_bandastation/space_combat/icons/patrol_consoles.dmi'
	icon_state = MAP_SWITCH("computer", "gunnery_map")
	generate_map_preview = FALSE
	icon_screen = "gunnery"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/stationtrauma_weapon_console
	/// Physical hull supplying the chart and weapon roster.
	var/datum/weakref/vessel_ref

/obj/item/circuitboard/computer/stationtrauma_weapon_console
	name = "оружейная консоль"
	greyscale_colors = CIRCUIT_COLOR_COMMAND
	build_path = /obj/machinery/computer/stationtrauma_weapon_console

/obj/machinery/computer/stationtrauma_weapon_console/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/computer/stationtrauma_weapon_console/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/old_vessel = vessel_ref?.resolve()
	if(old_vessel)
		old_vessel.overmap_consoles -= src
	vessel_ref = null
	var/obj/docking_port/mobile/stationtrauma_space/ship = port
	if(istype(ship) && ship.is_in_shuttle_bounds(src))
		vessel_ref = WEAKREF(ship)
		ship.overmap_consoles |= src

/obj/machinery/computer/stationtrauma_weapon_console/Destroy()
	var/obj/docking_port/mobile/stationtrauma_space/old_vessel = vessel_ref?.resolve()
	if(old_vessel)
		old_vessel.overmap_consoles -= src
	vessel_ref = null
	return ..()

/obj/machinery/computer/stationtrauma_weapon_console/proc/current_vessel()
	var/obj/docking_port/mobile/stationtrauma_space/vessel = vessel_ref?.resolve()
	if(!QDELETED(vessel?.overmap) && vessel.is_in_shuttle_bounds(src) && vessel.shuttle_areas[get_area(src)])
		return vessel
	return null

/obj/machinery/computer/stationtrauma_weapon_console/proc/can_control_weapons(mob/user)
	return !QDELETED(src) && !QDELETED(user) && isliving(user) && Adjacent(user) && can_interact(user) \
		&& anchored && !panel_open && !(machine_stat & (NOPOWER|BROKEN|MAINT))

/obj/machinery/computer/stationtrauma_weapon_console/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	var/datum/tgui/window = open_overmap_console(user, ui, "ShipWeapons", window_type = /datum/tgui/overmap_chart)
	if(window)
		apply_overmap_console_refresh(window)

/// A calm gun deck only needs the slow heartbeat; live fire, reloads and a moving hull keep the normal cycle.
/obj/machinery/computer/stationtrauma_weapon_console/overmap_console_refreshing()
	var/obj/docking_port/mobile/stationtrauma_space/vessel = current_vessel()
	var/datum/stationtrauma_overmap/space/map = vessel?.overmap
	if(QDELETED(map))
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/sector = map.sector
	if(length(sector?.kinetic_shots) || length(sector?.kinetic_impacts) || map.active_radar_enabled || map.next_scan > world.time)
		return TRUE
	if(map.helm_engaged || map.speed > ST_NAV_STOPPED_SPEED || map.preparing || map.relocating \
		|| map.approach_started || map.jump_target || map.ship_docking)
		return TRUE
	for(var/obj/machinery/stationtrauma_autocannon/gun as anything in vessel.ship_autocannons)
		if(gun.firing_burst || COOLDOWN_TIMELEFT(gun, burst_cooldown) > 0)
			return TRUE
		if(vessel.combat_power_managed && gun.capacitor_charge < gun.capacitor_capacity)
			return TRUE
		if(!isnull(gun.last_shot_time) && world.time - gun.last_shot_time <= 1 SECONDS)
			return TRUE
	return FALSE

/obj/machinery/computer/stationtrauma_weapon_console/ui_status(mob/user, datum/ui_state/state)
	if(!current_vessel())
		return UI_CLOSE
	return overmap_console_status(user, ..())

/** Coalesce muzzle flashes and physical rounds entering sector space across the hull's mounts. */
/datum/stationtrauma_overmap/space/proc/queue_salvo_display()
	invalidate_console_snapshot()
	addtimer(CALLBACK(src, PROC_REF(update_salvo_display)), 0.3 SECONDS, TIMER_UNIQUE)

/** Wake the open charts that display weapons before a short-lived volley disappears. */
/datum/stationtrauma_overmap/space/proc/update_salvo_display()
	for(var/obj/machinery/console as anything in vessel?.overmap_consoles)
		if(length(console.open_uis) && (istype(console, /obj/machinery/computer/stationtrauma_weapon_console) || istype(console, /obj/machinery/computer/stationtrauma_space_navigation)))
			SStgui.update_uis(console)

/datum/stationtrauma_overmap/space/proc/weapon_range_readout()
	if(length(vessel.ship_autocannons))
		return list("min" = kinetic_launch_offset(), "max" = ST_AUTOCANNON_RANGE)
	return null

/obj/machinery/computer/stationtrauma_weapon_console/ui_static_data(mob/user)
	var/obj/docking_port/mobile/stationtrauma_space/vessel = current_vessel()
	var/datum/stationtrauma_overmap/space/map = vessel?.overmap
	return QDELETED(map) ? list() : map.navigation_static_data(include_navigation = FALSE)

/obj/machinery/computer/stationtrauma_weapon_console/ui_data(mob/user)
	var/obj/docking_port/mobile/stationtrauma_space/vessel = current_vessel()
	var/datum/stationtrauma_overmap/space/map = vessel?.overmap
	if(QDELETED(map))
		return list()
	var/list/data = map.navigation_chart_data(include_navigation = FALSE)
	data["own_outline"] = vessel.radar_hull_outline()
	var/can_control = can_control_weapons(user)
	data["can_control"] = can_control
	data["scan_ready"] = can_control && map.can_toggle_active_radar()
	var/list/weapons = list()
	var/list/muzzle_flashes = list()
	for(var/obj/machinery/stationtrauma_autocannon/gun as anything in vessel.ship_autocannons)
		var/obj/item/stack/ammo = gun.ammo_type
		var/obj/machinery/stationtrauma_autocannon_loader/loader = ammo ? gun.interior_loader() : null
		var/status = gun.readiness(map)
		if(status == "ready" && !vessel.combat_power_managed && !gun.grid_power_ready(src))
			status = "low_power"
		if(!isnull(gun.last_shot_time) && world.time - gun.last_shot_time <= 1 SECONDS)
			var/obj/projectile/bullet/stationtrauma_kinetic/round_type = gun.projectile_type
			muzzle_flashes += list(list(
				"id" = "[REF(gun)]-[gun.last_shot_time]",
				"heading" = gun.last_shot_heading,
				"color" = initial(round_type.plot_color),
				"plasma" = ispath(round_type, /obj/projectile/bullet/stationtrauma_kinetic/energy/plasma),
			))
		weapons += list(list(
			"id" = REF(gun),
			"name" = gun.name,
			"family" = ispath(gun.projectile_type, /obj/projectile/bullet/stationtrauma_kinetic/energy) ? "energy" : "kinetic",
			"ammo_name" = ammo ? initial(ammo.name) : null,
			"shells" = gun.shells,
			"capacity" = gun.feed_capacity,
			"energy_per_shot" = gun.energy_per_shot,
			"capacitor_charge" = vessel.combat_power_managed ? gun.capacitor_charge : null,
			"capacitor_capacity" = gun.capacitor_capacity,
			"loader" = loader ? list(
				"shells" = loader.reserve_shells,
				"capacity" = loader.reserve_capacity,
				"online" = loader.feeder_available(gun),
			) : null,
			"status" = status,
			"reload" = COOLDOWN_TIMELEFT(gun, burst_cooldown) / (1 SECONDS),
			"reload_duration" = gun.reload_time / (1 SECONDS),
			"heading" = gun.firing_heading(map),
			"arc" = ST_AUTOCANNON_ARC,
			"range" = ST_AUTOCANNON_RANGE,
			"min_range" = map.kinetic_launch_offset(),
		))
	data["weapons"] = weapons
	data["muzzle_flashes"] = muzzle_flashes
	return data

/obj/machinery/computer/stationtrauma_weapon_console/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(!can_control_weapons(ui.user) || ui_status(ui.user, state) != UI_INTERACTIVE)
		return FALSE
	var/obj/docking_port/mobile/stationtrauma_space/vessel = current_vessel()
	var/datum/stationtrauma_overmap/space/map = vessel?.overmap
	if(QDELETED(map))
		return FALSE
	switch(action)
		if("radar_lock")
			return map.lock_radar_contact(params["id"])
		if("radar_unlock")
			return map.clear_radar_lock()
		if("scan")
			return map.toggle_active_radar()
		if("fire")
			var/aim_x = params["x"]
			var/aim_y = params["y"]
			if(!IS_FINITE(aim_x) || !IS_FINITE(aim_y))
				return FALSE
			var/list/selected = params["weapons"]
			if(isnull(selected) && istext(params["weapon"]))
				selected = list(params["weapon"])
			// Leave room for stale refs if mounts disappeared since the last UI update.
			if(!islist(selected) || !length(selected) || length(selected) > max(32, 2 * length(vessel.ship_autocannons)))
				return FALSE
			var/started = FALSE
			for(var/obj/machinery/stationtrauma_autocannon/gun as anything in vessel.ship_autocannons)
				if(!(REF(gun) in selected) || (!vessel.combat_power_managed && !gun.grid_power_ready(src)))
					continue
				if(gun.start_burst(src, ui.user, map, aim_x, aim_y))
					started = TRUE
			if(!started)
				balloon_alert(ui.user, "выстрел недоступен")
			return started
	return FALSE

/** A ship still in sector space can be tracked while it prepares to dock or land. */
/datum/stationtrauma_overmap/space/sensor_observable()
	return !jump_phase && !jump_target && (..() || kinetic_exposed())
