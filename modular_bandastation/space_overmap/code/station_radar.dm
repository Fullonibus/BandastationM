#define ST_STATION_RADAR_PASSIVE_RANGE 1400
#define ST_STATION_RADAR_ACTIVE_RANGE 2200
#define ST_STATION_RADAR_EMISSION_RANGE 2800
/// The station chart changes on the 2 s sensor cycle; console refreshes share one build within a second.
#define ST_STATION_RADAR_CACHE_TICKS 10

/// Map-placeable station radar with an ordinary computer frame and circuit board.
/obj/machinery/computer/stationtrauma_station_radar
	name = "консоль управления радаром"
	desc = "Показывает окрестности станции и позволяет запустить активное сканирование."
	icon_state = MAP_SWITCH("computer", "/obj/machinery/computer/shuttle")
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/stationtrauma_station_radar
	/// The station sensor cache this console supplies.
	var/datum/stationtrauma_overmap_sector/space/home/radar_network

/obj/machinery/computer/stationtrauma_station_radar/process()
	. = ..()
	var/datum/stationtrauma_overmap_sector/space/home/home = radar_sector()
	if(home != radar_network)
		radar_network?.station_radar_machines.Remove(src)
		radar_network = home
		if(home)
			home.station_radar_machines |= src
	if(home && (!home.station_radar || world.time >= home.station_radar.next_listen))
		home.sample_station_radar()

/obj/machinery/computer/stationtrauma_station_radar/Destroy()
	radar_network?.station_radar_machines.Remove(src)
	radar_network = null
	return ..()

/obj/machinery/computer/stationtrauma_station_radar/proc/radar_hardware_online()
	return anchored && is_operational && !panel_open && is_station_level(z) && !istype(get_area(src), /area/shuttle)

/obj/item/circuitboard/computer/stationtrauma_station_radar
	name = "консоль управления радаром"
	greyscale_colors = CIRCUIT_COLOR_COMMAND
	build_path = /obj/machinery/computer/stationtrauma_station_radar

/// Resolve the station installation from the machine's actual location.
/obj/machinery/computer/stationtrauma_station_radar/proc/radar_sector()
	if(!radar_hardware_online())
		return null
	var/datum/stationtrauma_overmap_sector/space/home/sector = SSovermap.get_sector("epsilon_eridani")
	return sector?.ready ? sector : null

/obj/machinery/computer/stationtrauma_station_radar/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	var/datum/tgui/window = open_overmap_console(user, ui, "StationRadar")
	if(window)
		apply_overmap_console_refresh(window)

/// The station sensor itself samples every two seconds; a running scan or countdown is the only live value.
/obj/machinery/computer/stationtrauma_station_radar/overmap_console_refreshing()
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	if(!sector?.station_radar)
		return FALSE
	return sector.station_radar.active_radar_enabled || sector.station_radar.next_scan > world.time

/obj/machinery/computer/stationtrauma_station_radar/ui_status(mob/user, datum/ui_state/state)
	if(!radar_sector() || (!isobserver(user) && !can_interact(user)))
		return UI_CLOSE
	return overmap_console_status(user, ..())

/// Public station chart constants the client keeps between updates.
/datum/stationtrauma_overmap_sector/space/home/proc/station_radar_static_data()
	var/datum/stationtrauma_overmap_site/space/docking_target/station = sites["traffic:station"]
	return list(
		"sector" = id, "sector_name" = name, "vessel_name" = station?.name,
		"au_scale" = ST_SPACE_AU_SCALE,
		"star" = list("x" = 0, "y" = 0, "name" = star_name, "radius" = star_radius),
		"celestial_bodies" = celestial_bodies,
	)

/obj/machinery/computer/stationtrauma_station_radar/ui_static_data(mob/user)
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	return sector?.station_radar_static_data() || list()

/obj/machinery/computer/stationtrauma_station_radar/ui_data(mob/user)
	if(ui_status(user, ui_state(user)) < UI_UPDATE)
		return list()
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	return sector?.station_radar_data() || list()

/obj/machinery/computer/stationtrauma_station_radar/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(action != "scan" || !isliving(ui.user) || !Adjacent(ui.user) || ui_status(ui.user, state) != UI_INTERACTIVE)
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/home/sector = radar_sector()
	if(!sector?.station_radar?.toggle_active_radar())
		return FALSE
	sector.invalidate_station_radar_chart()
	return TRUE

/// The sector owns one set of measurements for all connected consoles.
/datum/overmap/observer/station
	/// Keep the local warning readable across updates from different consoles.
	var/unidentified_alert_until = 0
	var/datum/stationtrauma_overmap_sector/space/home/home
	var/list/discovered_sites = list()

/datum/overmap/observer/station/New(datum/stationtrauma_overmap_sector/space/home/network)
	home = network

/datum/overmap/observer/station/Destroy()
	home = null
	return ..()

/datum/overmap/observer/station/proc/resolve_station()
	RETURN_TYPE(/datum/stationtrauma_overmap_site/space/docking_target)
	var/datum/stationtrauma_overmap_site/space/docking_target/station = home?.sites["traffic:station"]
	return QDELETED(station) ? null : station

/datum/overmap/observer/station/get_sector()
	return resolve_station() ? home : null

/datum/overmap/observer/station/position_x()
	return resolve_station().pos_x

/datum/overmap/observer/station/position_y()
	return resolve_station().pos_y

/datum/overmap/observer/station/knows_site(datum/stationtrauma_overmap_site/site)
	return !QDELETED(site) && home.sites[site.id] == site && (site.discovered || discovered_sites[site.id])

/datum/overmap/observer/station/discover_site(datum/stationtrauma_overmap_site/site)
	discovered_sites[site.id] = TRUE

/datum/overmap/observer/station/radar_online()
	return resolve_station() && !!radar_power_source()

/datum/overmap/observer/station/radar_power_source()
	var/obj/machinery/best_source
	var/best_energy = -1
	for(var/obj/machinery/computer/stationtrauma_station_radar/machine as anything in home?.station_radar_machines)
		if(QDELETED(machine) || machine.radar_network != home || !machine.radar_hardware_online())
			continue
		var/energy = machine.available_energy()
		if(energy > best_energy)
			best_energy = energy
			best_source = machine
	return best_source

/datum/overmap/observer/station/passive_radar_range()
	return ST_STATION_RADAR_PASSIVE_RANGE

/datum/overmap/observer/station/active_radar_range()
	return ST_STATION_RADAR_ACTIVE_RANGE

/datum/overmap/observer/station/radar_emission_range()
	return ST_STATION_RADAR_EMISSION_RANGE

/datum/overmap/observer/station/chart_changed()
	home.invalidate_station_radar_chart()

/datum/overmap/observer/station/record_ship_observation(id, datum/stationtrauma_overmap/other, mode)
	var/was_unknown_object = ship_observations[id]?["unknown_object"]
	. = ..()
	var/list/observation = ship_observations[id]
	if((. || was_unknown_object) && observation && !observation["unknown_object"] && !observation["identity"])
		unidentified_alert_until = world.time + ST_RADAR_ACTIVE_FIX

/// Published station chart, shared by every console and invalidated by a new sensor sample.
/datum/stationtrauma_overmap_sector/space/home
	var/list/station_radar_cache
	var/station_radar_cached_at

/datum/stationtrauma_overmap_sector/space/home/get_observers()
	. = ..()
	if(station_radar)
		. += station_radar

/datum/stationtrauma_overmap_sector/space/home/proc/invalidate_station_radar_chart()
	station_radar_cache = null

/// All connected consoles advance the same station sensor on its passive refresh schedule.
/datum/stationtrauma_overmap_sector/space/home/proc/sample_station_radar(active = FALSE)
	var/datum/stationtrauma_overmap_site/space/docking_target/station = sites["traffic:station"]
	if(!ready || QDELETED(station))
		return FALSE
	if(!station_radar)
		station_radar = new(src)
	if(!station_radar.radar_online())
		return FALSE
	if(!active && world.time < station_radar.next_listen)
		return TRUE
	if(active)
		if(!station_radar.begin_radar_pulse())
			return FALSE
	else
		station_radar.next_listen = world.time + ST_RADAR_REFRESH
	var/reach = active ? station_radar.active_radar_range() : station_radar.passive_radar_range()
	station_radar.observe_ships(reach, passive = !active)
	station_radar.observe_radar_sites(reach)
	station_radar.prune_radar_contacts()
	station_radar.prune_radar_emissions()
	if(active)
		station_radar.emit_radar_pulse()
		var/obj/machinery/device = station_radar.radar_power_source()
		if(device)
			playsound(device, 'sound/machines/radar-ping.ogg', 50, FALSE)
	else if(station_radar.active_radar_enabled)
		sample_station_radar(active = TRUE)
	invalidate_station_radar_chart()
	return TRUE

/// Serialize the station's public chart and sampled contacts, never per-crew discoveries.
/datum/stationtrauma_overmap_sector/space/home/proc/station_radar_data()
	var/datum/stationtrauma_overmap_site/space/docking_target/station = sites["traffic:station"]
	if(QDELETED(station_radar) || QDELETED(station))
		invalidate_station_radar_chart()
		return null
	if(station_radar_cache && world.time - station_radar_cached_at <= ST_STATION_RADAR_CACHE_TICKS)
		return station_radar_cache.Copy()
	var/list/routes = list()
	for(var/site_id in sites)
		var/datum/stationtrauma_overmap_site/space/site = sites[site_id]
		if(!station_radar.knows_site(site) || site.host || site.failed || site.pad_parent || istype(site, /datum/stationtrauma_overmap_site/space/nukeops_berth) || istype(site, /datum/stationtrauma_overmap_site/space/distress/casualty))
			continue
		var/kind
		var/label
		if(istype(site, /datum/stationtrauma_overmap_site/space/docking_target))
			kind = "station"
			label = "Станция"
		else if(istype(site, /datum/stationtrauma_overmap_site/space/planet))
			kind = "planet"
			label = "Планета"
		else if(istype(site, /datum/stationtrauma_overmap_site/space/jump_point))
			kind = "jump"
			label = "Блюспейс-переход"
		else if(!site.discovered)
			kind = "signal"
			label = "Обнаруженный объект"
		else
			continue
		routes += list(list(
			"id" = site_id, "name" = site.discovered ? site.name : label, "kind" = kind, "type" = label,
			"x" = site.pos_x, "y" = site.pos_y, "failed" = FALSE,
			"distance" = round(sqrt((site.pos_x - station.pos_x) ** 2 + (site.pos_y - station.pos_y) ** 2)),
		))
	var/scan_age = isnull(station_radar.last_ping) ? null : (world.time - station_radar.last_ping) / (1 SECONDS)
	var/list/data = list(
		"x" = station.pos_x, "y" = station.pos_y, "routes" = routes,
		"ship_contacts" = station_radar.ship_echo_data(),
		"sensor_range" = station_radar.passive_radar_range(), "scan_age" = scan_age,
		"radar" = station_radar.radar_data(),
		"emissions" = station_radar.radar_emission_data(),
		"scan_ready" = station_radar.can_toggle_active_radar(),
		"unidentified_alert" = station_radar.unidentified_alert_until > world.time,
		"course" = 0, "dock_range" = 0, "interference" = 0,
		"preparing" = FALSE, "relocating" = FALSE,
		"path" = list(), "zones" = list(), "terrain" = list(), "trajectory" = list(),
	)
	station_radar_cache = data
	station_radar_cached_at = world.time
	return data.Copy()

#undef ST_STATION_RADAR_PASSIVE_RANGE
#undef ST_STATION_RADAR_ACTIVE_RANGE
#undef ST_STATION_RADAR_EMISSION_RANGE
#undef ST_STATION_RADAR_CACHE_TICKS
