#define OVERMAP_STATION_RADAR_PASSIVE_RANGE 1400
#define OVERMAP_STATION_RADAR_ACTIVE_RANGE 2200
#define OVERMAP_STATION_RADAR_EMISSION_RANGE 2800
/// The station chart changes on the 2 s sensor cycle; console refreshes share one build within a second.
#define OVERMAP_STATION_RADAR_CACHE_TICKS 10

/// Map-placeable station radar with an ordinary computer frame and circuit board.
/obj/machinery/computer/overmap_station_radar
	name = "консоль управления радаром"
	desc = "Показывает окрестности станции и позволяет запустить активное сканирование."
	icon_state = MAP_SWITCH("computer", "/obj/machinery/computer/shuttle")
	icon_screen = "shuttle"
	icon_keyboard = "tech_key"
	circuit = /obj/item/circuitboard/computer/overmap_station_radar
	/// The installed sensor this console currently supplies.
	var/datum/overmap/observer/station/radar_network

/obj/machinery/computer/overmap_station_radar/process()
	. = ..()
	var/datum/overmap/observer/station/network = installed_radar(require_operational = FALSE)
	if(network != radar_network)
		disconnect_radar()
		if(network)
			radar_network = network
			network.terminals |= src
			network.chart_changed()
		update_static_data_for_all_viewers()
	if(network && radar_hardware_online() && world.time >= network.next_listen)
		network.sample()

/obj/machinery/computer/overmap_station_radar/Destroy()
	disconnect_radar()
	return ..()

/obj/machinery/computer/overmap_station_radar/proc/disconnect_radar()
	if(radar_network)
		radar_network.terminals -= src
		radar_network.chart_changed()
		radar_network = null

/obj/machinery/computer/overmap_station_radar/proc/radar_hardware_online()
	return anchored && is_operational && !panel_open

/obj/item/circuitboard/computer/overmap_station_radar
	name = "консоль управления радаром"
	greyscale_colors = CIRCUIT_COLOR_COMMAND
	build_path = /obj/machinery/computer/overmap_station_radar

/// Resolve the station installation from the machine's actual location.
/obj/machinery/computer/overmap_station_radar/proc/installed_radar(require_operational = TRUE)
	RETURN_TYPE(/datum/overmap/observer/station)
	if(require_operational && !radar_hardware_online())
		return null
	var/datum/overmap/station/station = SSovermap.station_at(src)
	return station?.radar

/obj/machinery/computer/overmap_station_radar/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	var/datum/tgui/window = open_overmap_console(user, ui, "StationRadar", window_type = /datum/tgui/overmap_chart)
	if(window)
		apply_overmap_console_refresh(window)

/// The station sensor itself samples every two seconds; a running scan or countdown is the only live value.
/obj/machinery/computer/overmap_station_radar/overmap_console_refreshing()
	var/datum/overmap/observer/station/radar = installed_radar()
	return radar && (radar.active_radar_enabled || radar.next_scan > world.time)

/obj/machinery/computer/overmap_station_radar/ui_status(mob/user, datum/ui_state/state)
	if(!installed_radar()?.get_sector() || (!isobserver(user) && !can_interact(user)))
		return UI_CLOSE
	return overmap_console_status(user, ..())

/// Public station chart constants the client keeps between updates.
/datum/overmap/observer/station/proc/chart_static_data()
	var/datum/overmap/sector/space/sector = get_sector()
	if(!sector)
		return null
	return list(
		"sector" = sector.id, "sector_name" = sector.name, "vessel_name" = station.site.name,
		"au_scale" = OVERMAP_SPACE_AU_SCALE,
		"star" = list("x" = 0, "y" = 0, "name" = sector.star_name, "radius" = sector.star_radius),
		"celestial_bodies" = sector.celestial_bodies,
	)

/obj/machinery/computer/overmap_station_radar/ui_static_data(mob/user)
	return installed_radar()?.chart_static_data() || list()

/obj/machinery/computer/overmap_station_radar/ui_data(mob/user)
	if(ui_status(user, ui_state(user)) < UI_UPDATE)
		return list()
	return installed_radar()?.chart_data() || list()

/obj/machinery/computer/overmap_station_radar/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(action != "scan" || !isliving(ui.user) || !Adjacent(ui.user) || ui_status(ui.user, state) != UI_INTERACTIVE)
		return FALSE
	var/datum/overmap/observer/station/radar = installed_radar()
	if(!radar?.toggle_active_radar())
		return FALSE
	radar.chart_changed()
	return TRUE

/// One installation owns the radar shared by its terminals, including their common pulse cooldown.
/datum/overmap/observer/station
	/// Keep the local warning readable across updates from different consoles.
	var/unidentified_alert_until = 0
	var/datum/overmap/station/station
	var/list/obj/machinery/computer/overmap_station_radar/terminals = list()
	var/list/discovered_sites = list()
	var/list/chart_cache
	var/chart_cached_at

/datum/overmap/observer/station/New(datum/overmap/station/owner)
	station = owner

/datum/overmap/observer/station/Destroy()
	for(var/obj/machinery/computer/overmap_station_radar/terminal as anything in terminals)
		if(terminal.radar_network == src)
			terminal.radar_network = null
	terminals.Cut()
	discovered_sites.Cut()
	chart_cache = null
	station = null
	return ..()

/datum/overmap/observer/station/proc/chart_site()
	RETURN_TYPE(/datum/overmap/site/space/docking_target)
	return station?.is_charted() && station.sector.ready ? station.site : null

/datum/overmap/observer/station/get_sector()
	return chart_site() ? station.sector : null

/datum/overmap/observer/station/position_x()
	return chart_site()?.sector_x

/datum/overmap/observer/station/position_y()
	return chart_site()?.sector_y

/datum/overmap/observer/station/knows_site(datum/overmap/site/site)
	return !QDELETED(site) && station.sector.sites[site.id] == site && (site.discovered || discovered_sites[site.id])

/datum/overmap/observer/station/discover_site(datum/overmap/site/site)
	discovered_sites[site.id] = TRUE

/datum/overmap/observer/station/radar_online()
	return chart_site() && !!radar_power_source()

/datum/overmap/observer/station/radar_power_source()
	var/obj/machinery/best_source
	var/best_energy = -1
	for(var/obj/machinery/computer/overmap_station_radar/machine as anything in terminals)
		if(QDELETED(machine) || machine.radar_network != src || machine.installed_radar() != src)
			continue
		var/energy = machine.available_energy()
		if(energy > best_energy)
			best_energy = energy
			best_source = machine
	return best_source

/datum/overmap/observer/station/passive_radar_range()
	return OVERMAP_STATION_RADAR_PASSIVE_RANGE

/datum/overmap/observer/station/active_radar_range()
	return OVERMAP_STATION_RADAR_ACTIVE_RANGE

/datum/overmap/observer/station/radar_emission_range()
	return OVERMAP_STATION_RADAR_EMISSION_RANGE

/datum/overmap/observer/station/chart_changed()
	chart_cache = null

/// Changing the installation's chart point also invalidates the static map in open windows.
/datum/overmap/observer/station/proc/station_site_changed()
	chart_changed()
	for(var/obj/machinery/computer/overmap_station_radar/terminal as anything in terminals)
		if(terminal.radar_network == src)
			terminal.update_static_data_for_all_viewers()

/datum/overmap/observer/station/record_ship_observation(id, datum/overmap/navigation/other, mode)
	var/was_unknown_object = ship_observations[id]?["unknown_object"]
	. = ..()
	var/list/observation = ship_observations[id]
	if((. || was_unknown_object) && observation && !observation["unknown_object"] && !observation["identity"])
		unidentified_alert_until = world.time + OVERMAP_RADAR_ACTIVE_FIX

/datum/overmap/sector/space/get_observers()
	. = ..()
	for(var/id in stations)
		var/datum/overmap/station/station = stations[id]
		// The sensor retains history while its installation is off-chart or unpowered.
		if(!QDELETED(station.radar))
			. += station.radar

/// All connected consoles advance the same station sensor on its passive refresh schedule.
/datum/overmap/observer/station/proc/sample(active = FALSE)
	if(!radar_online())
		return FALSE
	if(!active && world.time < next_listen)
		return TRUE
	if(active)
		if(!begin_radar_pulse())
			return FALSE
	else
		next_listen = world.time + OVERMAP_RADAR_REFRESH
	var/reach = active ? active_radar_range() : passive_radar_range()
	observe_ships(reach, passive = !active)
	observe_radar_sites(reach)
	prune_radar_contacts()
	prune_radar_emissions()
	if(active)
		emit_radar_pulse()
		var/obj/machinery/device = radar_power_source()
		if(device)
			playsound(device, 'sound/machines/radar-ping.ogg', 50, FALSE)
	else if(active_radar_enabled)
		sample(active = TRUE)
	chart_changed()
	return TRUE

/// Serialize the station's public chart and sampled contacts, never per-crew discoveries.
/datum/overmap/observer/station/proc/chart_data()
	var/datum/overmap/site/space/docking_target/origin = chart_site()
	if(!origin || !radar_power_source())
		chart_changed()
		return null
	if(chart_cache && world.time - chart_cached_at <= OVERMAP_STATION_RADAR_CACHE_TICKS)
		return chart_cache.Copy()
	var/list/routes = list()
	for(var/site_id in station.sector.sites)
		var/datum/overmap/site/space/site = station.sector.sites[site_id]
		if(!knows_site(site) || site.host || site.failed || site.pad_parent || istype(site, /datum/overmap/site/space/nukeops_berth) || istype(site, /datum/overmap/site/space/distress/casualty))
			continue
		var/kind
		var/label
		if(istype(site, /datum/overmap/site/space/docking_target))
			kind = "station"
			label = "Станция"
		else if(istype(site, /datum/overmap/site/space/planet))
			kind = "planet"
			label = "Планета"
		else if(istype(site, /datum/overmap/site/space/jump_point))
			kind = "jump"
			label = "Блюспейс-переход"
		else if(!site.discovered)
			kind = "signal"
			label = "Обнаруженный объект"
		else
			continue
		routes += list(list(
			"id" = site_id, "name" = site.discovered ? site.name : label, "kind" = kind, "type" = label,
			"x" = site.sector_x, "y" = site.sector_y, "failed" = FALSE,
			"distance" = round(sqrt((site.sector_x - origin.sector_x) ** 2 + (site.sector_y - origin.sector_y) ** 2)),
		))
	var/scan_age = isnull(last_ping) ? null : (world.time - last_ping) / (1 SECONDS)
	var/list/data = list(
		"x" = origin.sector_x, "y" = origin.sector_y, "routes" = routes,
		"ship_contacts" = ship_echo_data(),
		"sensor_range" = passive_radar_range(), "scan_age" = scan_age,
		"radar" = radar_data(),
		"emissions" = radar_emission_data(),
		"scan_ready" = can_toggle_active_radar(),
		"unidentified_alert" = unidentified_alert_until > world.time,
		"course" = 0, "dock_range" = 0, "interference" = 0,
		"preparing" = FALSE, "relocating" = FALSE,
		"path" = list(), "zones" = list(), "terrain" = list(), "trajectory" = list(),
	)
	chart_cache = data
	chart_cached_at = world.time
	return data.Copy()

#undef OVERMAP_STATION_RADAR_PASSIVE_RANGE
#undef OVERMAP_STATION_RADAR_ACTIVE_RANGE
#undef OVERMAP_STATION_RADAR_EMISSION_RANGE
#undef OVERMAP_STATION_RADAR_CACHE_TICKS
