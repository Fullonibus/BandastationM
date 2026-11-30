/obj/machinery/computer/overmap_ship_console/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/computer/overmap_ship_console/on_construction(mob/user)
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/computer/overmap_ship_console/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/ship = port
	if(!istype(ship) || QDELETED(ship) || !ship.is_in_shuttle_bounds(src))
		ship = null
	if(vessel && vessel != ship)
		vessel.overmap_consoles -= src
		if(provides_radar)
			vessel.radar_consoles -= src
	vessel = ship
	if(vessel)
		vessel.overmap_consoles |= src
		if(provides_radar)
			vessel.radar_consoles |= src

/obj/machinery/computer/overmap_ship_console/Destroy()
	connect_to_shuttle(FALSE, null)
	return ..()

/// Combat controls require a chart and a console physically inside the hull's own areas.
/obj/machinery/computer/overmap_ship_console/proc/current_vessel()
	if(!QDELETED(vessel?.get_navigation()) && vessel.is_in_shuttle_bounds(src) && vessel.shuttle_areas[get_area(src)])
		return vessel
	return null

/** Navigation and helm console. */
/obj/machinery/computer/stationtrauma_space_navigation
	name = "навигационная консоль"
	desc = "Орбитальная карта, управление тягой и стыковкой корабля."
	icon_state = MAP_SWITCH("computer", "/obj/machinery/computer/shuttle")
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	use_power = IDLE_POWER_USE
	power_channel = AREA_USAGE_ENVIRON
	circuit = /obj/item/circuitboard/computer/stationtrauma_space_navigation
	provides_radar = TRUE
	/// Site looked up on the chart while the autopilot flies elsewhere; the autopilot takes it as its destination when engaged again
	var/inspected_site

/** Circuit board kept when the helm console is dismantled or wrecked. */
/obj/item/circuitboard/computer/stationtrauma_space_navigation
	name = "навигационная консоль"
	greyscale_colors = CIRCUIT_COLOR_COMMAND
	build_path = /obj/machinery/computer/stationtrauma_space_navigation

/datum/design/board/shuttle/stationtrauma_space_navigation
	name = "Плата навигационной консоли"
	desc = "Плата консоли, управляющей полётом корабля, в котором она установлена."
	build_path = /obj/item/circuitboard/computer/stationtrauma_space_navigation

/datum/techweb_node/shuttle_engineering/New()
	. = ..()
	unlocked_designs += list(
		/datum/design/board/shuttle/stationtrauma_space_navigation,
		/datum/design/board/shuttle/stationtrauma_stealth,
		/datum/design/board/stationtrauma_bluespace_drive,
		/datum/design/board/stationtrauma_engine,
		/datum/design/board/stationtrauma_engine/left,
		/datum/design/board/stationtrauma_engine/right,
		/datum/design/board/stationtrauma_engine/burst,
		/datum/design/board/stationtrauma_engine/burst_left,
		/datum/design/board/stationtrauma_engine/burst_right,
		/datum/design/board/stationtrauma_engine/huge,
		/datum/design/board/stationtrauma_large_engine,
		/datum/design/board/stationtrauma_converter,
		/datum/design/board/stationtrauma_ship_generator,
		/datum/design/board/stationtrauma_plasma_core,
		/datum/design/board/stationtrauma_plasma_turbine,
		/datum/design/board/stationtrauma_compact_core,
	)

/obj/machinery/computer/stationtrauma_space_navigation/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	var/datum/tgui/window = open_overmap_console(user, ui, "SpaceNavigation", window_type = /datum/tgui/overmap_chart)
	if(window)
		apply_overmap_console_refresh(window)

/// A parked helm only needs the slow heartbeat; every live manoeuvre or countdown keeps the normal cycle.
/obj/machinery/computer/stationtrauma_space_navigation/overmap_console_refreshing()
	var/datum/stationtrauma_overmap/space/map = vessel?.get_navigation()
	if(QDELETED(map))
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/sector = map.sector
	return map.helm_engaged || map.autopilot || map.planning || map.preparing || map.relocating \
		|| map.approach_started || map.arrival_pending || map.jump_phase || map.ship_docking \
		|| map.motion.speed > ST_NAV_STOPPED_SPEED || map.observer.active_radar_enabled || map.observer.next_scan > world.time \
		|| !!map.boarding_attempt || !!map.docked?.landing || !!map.quiet_running.phase \
		|| length(sector?.kinetic_shots) || length(sector?.kinetic_impacts) || length(sector?.active_drop_pods)

/obj/machinery/computer/stationtrauma_space_navigation/ui_status(mob/user, datum/ui_state/state)
	if(QDELETED(vessel?.get_navigation()) || (!isobserver(user) && !can_interact(user)))
		return UI_CLOSE
	if(state == GLOB.relay_board_state && istype(user, /mob/living/basic/relay_operator))
		return ..()
	return overmap_console_status(user, ..())

/// Chart constants the client keeps between updates; published on open and after a sector jump.
/datum/stationtrauma_overmap/space/proc/navigation_static_data(include_navigation = TRUE)
	var/datum/stationtrauma_overmap_sector/space/chart_sector = sector
	return list(
		"vessel_name" = vessel.name,
		"au_scale" = ST_SPACE_AU_SCALE,
		"sector" = chart_sector?.id, "sector_name" = chart_sector?.name,
		"star" = list("x" = 0, "y" = 0, "name" = chart_sector?.star_name, "radius" = chart_sector?.star_radius || 10),
		"celestial_bodies" = include_navigation ? chart_sector?.celestial_bodies : null,
		"dock_range" = ST_SPACE_DOCK_RANGE, "jump_point_range" = ST_JUMP_POINT_RANGE,
	)

/** The ship's sensor chart, shared by the helm and fire-control stations. */
/datum/stationtrauma_overmap/space/proc/navigation_chart_data(include_navigation = TRUE, include_weapon_effects = TRUE)
	var/list/snapshot = console_chart_snapshot(include_navigation, include_weapon_effects)
	return list(
		"x" = motion.pos_x, "y" = motion.pos_y,
		"vx" = motion.velocity_x, "vy" = motion.velocity_y, "trajectory" = include_navigation ? predict_trajectory() : list(),
		"course" = motion.course,
		"preparing" = preparing, "relocating" = relocating,
		"routes" = include_navigation ? known_sites(helm = TRUE) : list(), "path" = include_navigation ? autopilot_path : null,
		"zones" = include_navigation ? encounter_data() : list(), "terrain" = include_navigation ? terrain_data() : list(),
		"ship_contacts" = snapshot["ship_contacts"],
		"kinetic_shots" = include_weapon_effects ? snapshot["kinetic_shots"] : null,
		"drop_pods" = include_navigation ? snapshot["drop_pods"] : null,
		"impact_waves" = include_weapon_effects ? snapshot["impact_waves"] : null,
		"shield_up" = vessel.combat_shield_active(),
		"sensor_range" = radar_online() ? passive_radar_range() : 0,
		"interference" = round(interference, 0.05),
		"scan_age" = isnull(observer.last_ping) ? null : (world.time - observer.last_ping) / (1 SECONDS),
		"radar" = observer.radar_data(),
		"emissions" = include_navigation ? snapshot["emissions"] : null,
		"target_lock" = radar_lock_data(),
		"target_lost" = radar_target_lost,
	)

/obj/machinery/computer/stationtrauma_space_navigation/ui_static_data(mob/user)
	var/datum/stationtrauma_overmap/space/map = vessel?.get_navigation()
	return QDELETED(map) ? list() : map.navigation_static_data()

/obj/machinery/computer/stationtrauma_space_navigation/ui_data(mob/user)
	var/datum/stationtrauma_overmap/space/map = vessel?.get_navigation()
	if(!map)
		return list()
	var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/reactor = vessel.fusion_core?.resolve()
	var/engine_fraction = map.engine_fraction()
	var/hardware_fraction = map.engine_fraction(regulated = FALSE)
	var/engine_fault = reactor ? reactor.tripped : hardware_fraction <= 0
	if(reactor?.output && !engine_fault)
		engine_fault = hardware_fraction <= 0 || vessel.current_engine_power < vessel.initial_engine_power
		for(var/obj/machinery/power/shuttle_engine/engine as anything in vessel.engine_list)
			if(engine_fault)
				break
			if(!engine.requires_combustion)
				continue
			var/obj/machinery/atmospherics/components/unary/ship_engine_heater/feed = engine.combustion_feed?.resolve()
			engine_fault = !feed || !!feed.unavailable_reason()
	var/datum/stationtrauma_overmap_site/space/target = map.flight_destination()
	if(!map.knows_site(target))
		target = null
	var/datum/stationtrauma_overmap_site/space/dock_target = map.selected_docking_site()
	var/distance = target ? map.distance_to(target) : 0
	var/target_speed = target ? map.get_target_speed() : 0
	var/datum/stationtrauma_ship_docking/boarding/capture = map.ship_docking
	if(!istype(capture))
		capture = null
	var/datum/stationtrauma_overmap/space/jump_owner = map.jump_owner()
	var/list/data = map.navigation_chart_data()
	data["weapon_range"] = map.weapon_range_readout()
	data["own_outline"] = vessel.radar_hull_outline()
	data += list(
		"status" = jump_owner?.status || map.status,
		"control_revision" = map.control_revision, "selected_biosignature" = map.selected_biosignature,
		"rescue_bearing" = map.rescue_bearing_data(),
		"can_approach_biosignature" = map.can_approach_biosignature(),
		"jumping" = !!jump_owner, "can_cancel_jump" = !!map.jump_target,
		"ordered_course" = map.ordered_course,
		"speed" = map.motion.speed, "throttle" = map.approach_started ? round(100 * map.commanded_thrust()) * vessel.engines_running : map.throttle, "speed_scale" = ST_SPACE_MAX_SPEED,
		"maneuver_direction" = map.maneuver_direction,
		"braking" = map.braking, "braking_distance" = map.get_braking_distance(),
		"emergency_braking" = map.emergency_braking && vessel.has_power(),
		"ship_power" = vessel.has_power(),
		"engines" = round(engine_fraction * 100),
		"engines_running" = vessel.engines_running,
		"core_overdrive" = !!reactor?.overdrive_active(),
		"afterburner" = !!reactor?.overdrive,
		"can_afterburner" = !!reactor && reactor.active && !reactor.tripped && !map.quiet_running.phase,
		"throttle_limit" = map.quiet_running.quiet_throttle_limit(),
		"core_heat" = reactor ? round(reactor.heat) : null,
		"fuel" = vessel.fuel_gauges(),
		"engine_fault" = engine_fault,
		"can_start_engines" = engine_fraction > 0,
		"helm" = map.helm_engaged, "autopilot" = map.autopilot,
		"planning" = map.planning,
		"landed" = !!map.docked?.landing,
		"selected" = target?.docking_target?.id || target?.id, "docked" = map.docked?.docking_target?.id || map.docked?.pad_parent?.id || map.docked?.id,
		"coupled" = !!map.ship_docking,
		"docking_request" = map.ship_docking_request_data(),
		"station_docking" = map.station_docking_data(target),
		"can_request_ship_dock" = map.available_for_ship_docking(),
		"dockable_contacts" = map.dockable_ship_contacts(),
		"boardable_contacts" = map.boardable_contacts(),
		"can_board_site" = istype(target, /datum/stationtrauma_overmap_site/space/docking_target) && !target.host ? !!map.station_boarding_berth(target) : null,
		"boarding" = map.boarding_attempt?.display_data(map),
		"boarding_connected" = !!capture,
		"boarding_release_ready" = capture?.can_start_release(map),
		"boarding_release_eta" = capture?.release_helm ? max(0, capture.release_at - world.time) / (1 SECONDS) : null,
		"can_cancel_release" = capture && !capture.closing && capture.release_helm == map,
		"landing" = target?.landing, "distance" = distance,
		"eta" = target_speed > 0 ? max(0, distance - map.radius - target.radius) / target_speed : null,
		"scan_ready" = map.observer.can_toggle_active_radar() && !panel_open && !(machine_stat & (NOPOWER|BROKEN)),
		"can_dock" = !map.preparing && !map.docked && !map.helm_engaged && map.motion.speed <= ST_NAV_STOPPED_SPEED \
			&& (!map.station_clearance_required(dock_target) || map.has_station_clearance(dock_target)) && map.can_dock(dock_target, map.control_revision),
		"encounter" = map.encounter_status,
		"approach" = null,
	)
	var/list/hull = vessel.compartment_report()
	data["compartments"] = hull["rooms"]
	data["hull"] = hull["rows"]
	var/datum/stationtrauma_overmap_site/space/approach_site = map.approach_site
	var/datum/stationtrauma_ship_docking/pair = map.ship_docking
	var/datum/stationtrauma_overmap/space/peer = pair ? (pair.first == map ? pair.second : pair.first) : null
	if(map.approach_started && (!QDELETED(approach_site) || !QDELETED(peer)))
		var/datum/stationtrauma_overmap_site/space/planet/approach_planet = approach_site?.pad_parent || approach_site
		data["approach"] = list(
			"elapsed" = (world.time - map.approach_started) / (1 SECONDS),
			"duration" = map.approach_duration / (1 SECONDS),
			"departing" = map.approach_departing,
			"site" = !QDELETED(approach_site) ? map.site_label(approach_site) : peer.vessel?.name || "Корабль",
			"scene" = istype(approach_planet) ? "planet" : approach_site?.approach_scene || "station",
			"biome" = istype(approach_planet) ? approach_planet.ruin_biome : null,
			"loading" = !!(approach_site?.loading_map || (istype(approach_planet) && approach_planet.loading_map)),
		)
		if(istype(approach_planet) && map.planet_flight)
			var/touchdown = map.planet_flight.descent?.touchdown_time
			var/liftoff = map.planet_ascent?.liftoff
			data["approach"]["planet_timing"] = list(
				"orbit_duration" = map.planet_flight.orbit_duration / (1 SECONDS),
				"descent_start" = touchdown ? (touchdown - ST_PLANET_DESCENT_TIME - map.approach_started) / (1 SECONDS) : null,
				"entry_start" = touchdown ? (touchdown - LANDING_ENTRY_LEAD - map.approach_started) / (1 SECONDS) : null,
				"entry_end" = touchdown ? (touchdown - LANDING_ENTRY_END - map.approach_started) / (1 SECONDS) : null,
				"liftoff" = liftoff ? (liftoff - map.approach_started) / (1 SECONDS) : null,
				"ascent_cloud" = liftoff ? (liftoff + ST_PLANET_ASCENT_CLOUD - map.approach_started) / (1 SECONDS) : null,
				"ascent_orbit" = liftoff ? (liftoff + ST_PLANET_ASCENT_ORBIT - map.approach_started) / (1 SECONDS) : null,
			)
	// A planet is unknown ground until this ship's probes have covered it; its pads appear once it is mapped.
	data["planet"] = null
	data["planet_look"] = null
	var/datum/stationtrauma_overmap_site/space/planet/planet = target
	if(istype(planet))
		var/datum/overmap/planet_survey/survey = map.vessel.overmap_ship.get_planet_survey(planet)
		data["survey"] = list(
			"covered" = !!survey?.covered_at,
			"mapping" = survey ? survey.mapping_progress() : 0,
			"mapped" = !!survey?.mapped(),
			"failed" = !!planet.failed,
			"pads" = map.landing_pad_data(planet),
		)
	// the scanner reads out the site looked up, else the destination; fields are sent even empty, as one left out would keep the last site's
	var/datum/stationtrauma_overmap_site/space/inspected = inspected_site && map.autopilot ? map.sites[inspected_site] : null
	if(inspected && !map.knows_site(inspected))
		inspected = null
	data["inspected"] = inspected?.docking_target?.id || inspected?.id
	var/datum/stationtrauma_overmap_site/space/planet/read_planet = inspected || target
	if(istype(read_planet))
		var/datum/overmap/planet_survey/survey = map.vessel.overmap_ship.get_planet_survey(read_planet)
		var/list/facts = survey?.facts()
		data["planet"] = length(facts) ? facts : null
		data["planet_look"] = read_planet.orbit_look
	data["jump_progress"] = jump_owner?.jump_progress()
	data["jump_eta"] = jump_owner?.jump_seconds_left()
	return data

/** Validate and dispatch a helm command. */
/obj/machinery/computer/stationtrauma_space_navigation/proc/navigation_command(action, value, revision)
	var/datum/stationtrauma_overmap/space/map = vessel?.get_navigation()
	if(!map || panel_open || (machine_stat & (NOPOWER|BROKEN)))
		return FALSE
	// The pilot may relinquish clearance until the physical move consumes it.
	if(action == "cancel_station_dock")
		return istext(value) && value == map.selected_destination && map.cancel_station_docking()
	if(action == "scan")
		return map.observer.toggle_active_radar()
	if(map.relocating || map.approach_started)
		return FALSE
	if(map.jump_phase && !(map.jump_target && action == "stop"))
		return FALSE
	map.advance()
	switch(action)
		if("approach_biosignature")
			if(!isnum(revision) || revision != map.control_revision)
				return FALSE
			inspected_site = null
			return map.approach_biosignature(value)
		if("board_ship")
			return map.request_boarding(value)
		if("board_site")
			return map.request_station_boarding(value)
		if("cancel_boarding")
			if(map.boarding_attempt?.attacker != map || map.preparing)
				return FALSE
			qdel(map.boarding_attempt)
			return TRUE
		if("release_boarding")
			var/datum/stationtrauma_ship_docking/boarding/boarding_link = map.ship_docking
			if(!istype(boarding_link) || !boarding_link.can_start_release(map))
				return FALSE
			INVOKE_ASYNC(boarding_link, TYPE_PROC_REF(/datum/stationtrauma_ship_docking, release), map)
			return TRUE
		if("cancel_boarding_release")
			var/datum/stationtrauma_ship_docking/boarding/boarding_link = map.ship_docking
			return istype(boarding_link) && boarding_link.cancel_release(map)
		if("ship_dock")
			return map.request_ship_docking(value)
		if("accept_ship_dock", "decline_ship_dock")
			return map.respond_ship_docking(value, action == "accept_ship_dock")
		if("request_station_dock")
			return istext(value) && value == map.selected_destination && map.request_station_docking(value)
		if("engine")
			if(!(value in list(0, 1)))
				return FALSE
			return map.set_engines_running(value == 1)
		if("afterburner")
			var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/reactor = vessel.fusion_core?.resolve()
			return reactor?.toggle_overdrive()
		if("maneuver")
			var/direction = value
			return IS_FINITE(direction) && map.command_maneuver(direction)
		if("radar_lock")
			return map.lock_radar_contact(value)
		if("radar_unlock")
			return map.clear_radar_lock()
		if("stop")
			map.request_brake()
		if("emergency_brake")
			return map.command_emergency_brake()
		if("select")
			if(!istext(value))
				return FALSE
			var/datum/stationtrauma_overmap_site/space/site = map.sites[value]
			if(!istype(site, /datum/stationtrauma_overmap_site/space/docking_target) && map.station_clearance_required(site))
				return FALSE
			// looking a site up must not throw the autopilot off its course: the next autopilot order takes it as the destination
			if(map.autopilot && value != map.selected_destination)
				if(!map.knows_site(site))
					return FALSE
				inspected_site = value
				return TRUE
			inspected_site = null
			return map.select_site(value)
		if("turn", "throttle")
			var/number = value
			if(!IS_FINITE(number) || !vessel.engines_running || map.ship_docking)
				return FALSE
			if(action == "turn")
				if(!(number in list(-15, 15)))
					return FALSE
				map.command_course(map.ordered_course + number)
			else
				return map.command_throttle(number)
		if("depart")
			map.command_course(map.ordered_course)
			return map.sail()
		if("autopilot")
			var/next = inspected_site || map.flight_destination()?.id
			if(!next || map.preparing || map.ship_docking || map.planning || map.throttle <= 0 || map.docked?.id == next || map.docked?.docking_target?.id == next || map.docked?.pad_parent?.id == next)
				return FALSE
			if(inspected_site)
				inspected_site = null
				if(!map.select_site(next))
					return FALSE
			INVOKE_ASYNC(map, TYPE_PROC_REF(/datum/stationtrauma_overmap, engage_autopilot))
		if("dock")
			if(!isnull(value) && (!istext(value) || value != map.selected_destination))
				return FALSE
			var/datum/stationtrauma_overmap_site/space/target = map.sites[map.selected_destination]
			if(map.station_clearance_required(target) && (isnull(value) || !map.assigned_station_berth(target)))
				return FALSE
			INVOKE_ASYNC(map, TYPE_PROC_REF(/datum/stationtrauma_overmap/space, dock))
		if("landing_pad")
			return map.choose_landing_pad(value)
		else
			return FALSE
	return TRUE

/** TGUI permissions and machine interaction checks precede every helm command. */
/obj/machinery/computer/stationtrauma_space_navigation/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(!can_interact(ui.user))
		return FALSE
	// The parent already played the button sound. Changing a local tab needs no broadcast.
	if(action == "interface_click")
		return FALSE
	return navigation_command(action, params["value"], params["revision"])

/** Navigation buttons use the supplied tone; the throttle lever keeps the native mechanical click. */
/obj/machinery/computer/stationtrauma_space_navigation/play_ui_sound(action, list/params)
	if(action == "throttle" && params?["button"] != TRUE)
		return ..()
	playsound(src, 'modular_bandastation/space_overmap/sound/navigation_button.wav', ST_CONSOLE_BUTTON_VOLUME, FALSE, FALSE)
