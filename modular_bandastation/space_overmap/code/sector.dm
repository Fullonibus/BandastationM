/** Mapper-declared scenario: extra hull templates are loaded before the shared destinations. */
/obj/effect/landmark/stationtrauma_space_sector
	name = "space overmap sector"
	/// Additional hull template paths loaded for this mapped sector scenario.
	var/list/ship_templates = list()

/** Resident star system with shared destinations and separate per-crew charts. */
/datum/stationtrauma_overmap_sector/space
	/// Stable sector key used by jump routes and mapped hulls.
	var/id = "frontier"
	/// Navigation display name, independent of the central star.
	var/name = "ST 220 AB-C d1-1"
	/// Arrival coordinates in virtual sector units.
	var/entry_x = 200
	/// Arrival ordinate in virtual sector units.
	var/entry_y = -400
	/// Sector IDs reachable through the bluespace terminal.
	var/list/jump_routes = list("epsilon_eridani")
	/// True only after every physical destination has finished loading.
	var/ready = FALSE
	/// Per-hull discoveries retained between sector visits; contains no vessel references.
	var/list/ship_charts = list()
	/// Living space worms owned by this sector, independent of the ship registry.
	var/list/datum/stationtrauma_space_worm/space_worms = list()
	/// Sector-owned encounter regions.
	var/list/zones = list()
	/// Chart-only bodies: name, position, symbol radius and orbit centre; never landing targets.
	var/list/celestial_bodies = list()
	/// Points already given to round-random destinations and hazards, the arrival point included.
	var/list/taken_positions
	/// Centre of the asteroid belt; the asteroid field destination lies inside it.
	var/belt_x = 1250
	/// Northing of the asteroid belt centre.
	var/belt_y = -450
	/// Chart name of the central star; null leaves it unlabelled.
	var/star_name
	/// Chart radius of the central star symbol.
	var/star_radius = 10
	/// Planets and ruins this system charts: frontier systems differ in size
	var/planet_count = 5
	var/ruin_count = 6
	/// Crew-facing size of the system on the jump terminal
	var/size_name = "Крупная"
	/// Place on the galaxy map of the jump terminal (SS220 political map units, Sol at 512, 512)
	var/galaxy_x = 0
	var/galaxy_y = 0
	/// Keys of the gateway away maps charted in this system; see GLOB.stationtrauma_away_sites
	var/list/away_sites = list()

/datum/stationtrauma_overmap_sector/space/Destroy()
	for(var/datum/stationtrauma_space_worm/worm as anything in space_worms.Copy())
		qdel(worm)
	fixed_combat_sites.Cut()
	for(var/ship_id in station_docking_requests.Copy())
		qdel(station_docking_requests[ship_id])
	. = ..()
	ship_charts.Cut()
	QDEL_LIST(zones)

/** Environment category affecting detection at a virtual point; nebulae outrank the scattered-object regions. */
/datum/stationtrauma_overmap_sector/space/proc/zone_kind_at(px, py)
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		if(zone.kind == "nebula" && (px - zone.pos_x) ** 2 + (py - zone.pos_y) ** 2 <= zone.radius ** 2)
			return "nebula"
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		if((zone.kind == "asteroids" || zone.kind == "meteors") && (px - zone.pos_x) ** 2 + (py - zone.pos_y) ** 2 <= zone.radius ** 2)
			return zone.kind
	return null

/** Epsilon Eridani station sector, sharing the native station map rather than a copy. */
/datum/stationtrauma_overmap_sector/space/home
	id = "epsilon_eridani"
	name = "Эпсилон Эридана"
	star_name = "Эпсилон"
	star_radius = 18
	// every frontier system is charted from here; see load_sectors()
	jump_routes = list()
	galaxy_x = 436
	galaxy_y = 559
	celestial_bodies = list(
		list("name" = "Лазис Ардакс", "x" = 1000, "y" = -240, "radius" = 22, "kind" = "lava", "orbit_x" = 0, "orbit_y" = 0),
		list("name" = "Эгир", "x" = 1320, "y" = -400, "radius" = 7, "kind" = "moon", "orbit_x" = 1000, "orbit_y" = -240),
	)
	/// Fixed native berth created from the station's controller during sector loading.
	var/obj/docking_port/stationary/stationtrauma_space_station/configured_station_berth
	/// Radar observations and the pulse cooldown shared by this station's consoles.
	var/datum/stationtrauma_overmap/station_sensor/station_radar
	/// Consoles supplying power to the shared radar in this sector.
	var/list/station_radar_machines = list()

/datum/stationtrauma_overmap_sector/space/home/Destroy()
	QDEL_NULL(station_radar)
	for(var/obj/machinery/computer/stationtrauma_station_radar/console as anything in station_radar_machines)
		console.radar_network = null
	station_radar_machines.Cut()
	. = ..()
	if(!QDELETED(configured_station_berth))
		qdel(configured_station_berth, force = TRUE)
	configured_station_berth = null

/// Place the diner 0.8 AU from the station toward its farthest jump.
/datum/stationtrauma_overmap_sector/space/home/proc/diner_position_near_station(station_site_id, obj/docking_port/stationary/stationtrauma_space_station/main_berth, list/dock_controllers)
	var/station_x = main_berth?.overmap_x || 0
	var/station_y = main_berth?.overmap_y || 0
	if(!main_berth)
		for(var/obj/machinery/computer/stationtrauma_dock_controller/controller as anything in dock_controllers)
			if(controller.site_id == station_site_id && is_station_level(controller.z))
				station_x = controller.overmap_x
				station_y = controller.overmap_y
				break

	var/datum/stationtrauma_overmap_site/space/jump_point/farthest
	var/best_distance = -1
	for(var/datum/stationtrauma_overmap_site/space/jump_point/jump as anything in jump_points)
		var/distance = (jump.pos_x - station_x) ** 2 + (jump.pos_y - station_y) ** 2
		if(distance > best_distance)
			best_distance = distance
			farthest = jump
	if(best_distance <= 0)
		return null

	var/list/occupied_positions = taken_positions.Copy()
	for(var/obj/machinery/computer/stationtrauma_dock_controller/controller as anything in dock_controllers)
		var/outpost_name = trade_outpost_names["[controller.z]"]
		if(controller.site_id && outpost_name && outpost_name != /datum/roundstart_away_mission/diner::name)
			occupied_positions += list(list(controller.overmap_x, controller.overmap_y))

	var/scale = 800 / sqrt(best_distance)
	var/offset_x = (farthest.pos_x - station_x) * scale
	var/offset_y = (farthest.pos_y - station_y) * scale
	var/minimum_gap_squared = (2 * ST_SPACE_DOCK_RANGE) ** 2
	// Try nearby bearings so the approach circles stay apart at the same distance from Cyberiad.
	for(var/turn in list(0, 15, -15, 30, -30, 45, -45))
		var/cosine = cos(turn)
		var/sine = sin(turn)
		var/diner_x = round(station_x + offset_x * cosine - offset_y * sine)
		var/diner_y = round(station_y + offset_x * sine + offset_y * cosine)
		var/clear = TRUE
		for(var/list/occupied as anything in occupied_positions)
			if((diner_x - occupied[1]) ** 2 + (diner_y - occupied[2]) ** 2 < minimum_gap_squared)
				clear = FALSE
				break
		if(clear)
			return list(diner_x, diner_y)
	return null

/** The sector retains each hull's static chart between visits, without retaining the hull itself. */
/datum/stationtrauma_overmap_sector/space/register(id, datum/stationtrauma_overmap/space/navigation)
	if(!istype(navigation) || !..())
		return FALSE
	var/list/chart = ship_charts[id]
	if(!chart)
		chart = list(list(), list(), list())
		ship_charts[id] = chart
	navigation.discovered_sites = chart[1]
	navigation.visited_sites = chart[2]
	navigation.charted_zones = chart[3]
	navigation.zones = zones
	return TRUE

/datum/stationtrauma_overmap_sector/space/unregister(datum/stationtrauma_overmap/space/navigation)
	if(navigation.sector == src)
		navigation.clear_biosignature_course()
		navigation.rescue_bearing = null
		navigation.cancel_station_docking()
		navigation.clear_worm_projections()
	if(!..())
		return FALSE
	navigation.discovered_sites = list()
	navigation.visited_sites = list()
	navigation.charted_zones = list()
	navigation.zones = list()
	return TRUE

/** Register a hull and prepare its flight level and consoles. Player construction supplies a separate flight berth. */
/datum/stationtrauma_overmap_sector/space/proc/attach(obj/docking_port/mobile/stationtrauma_space/vessel, datum/stationtrauma_overmap_site/space/construction, turf/flight_position, defer_starting_dock = FALSE)
	if(QDELETED(vessel) || vessel.width < 1 || vessel.height < 1 || !length(vessel.shuttle_areas))
		return FALSE
	if(vessel.overmap)
		return vessel.overmap.sector == src
	vessel.measure_hull()
	if(!(vessel.ship_class in list(ST_SHIP_SMALL, ST_SHIP_MEDIUM, ST_SHIP_CAPITAL)))
		stack_trace("Overmap hull [vessel.shuttle_id] has an invalid ship_class: [vessel.ship_class]")
		return FALSE
	if(construction && (QDELETED(construction.berth) || vessel.get_docked() != construction.berth || !flight_position || flight_position.z == vessel.z))
		return FALSE
	var/flight_z = construction ? flight_position.z : vessel.z
	var/list/reserved_levels = construction ? list(flight_z) : vessel.owned_z_levels.Copy()
	if(!length(reserved_levels))
		reserved_levels += flight_z
	// Every deck has its own exterior; no other independent hull may claim any of them.
	for(var/id in ships)
		var/datum/stationtrauma_overmap/space/other = ships[id]
		var/list/other_levels = length(other.flight_levels) ? other.flight_levels : list(other.flight_berth.z)
		if(length(reserved_levels & other_levels))
			stack_trace("Overmap hull [vessel.shuttle_id] shares a flight level with [other.vessel.shuttle_id]")
			return FALSE
	if(!vessel.registered)
		vessel.register()
	if(construction)
		// Native frame conversion notifies fitted engines before linkup registers all equipment.
		for(var/obj/machinery/power/shuttle_engine/engine as anything in vessel.engine_list.Copy())
			engine.unsync_ship()
		vessel.initial_engine_power = 0
		vessel.current_engine_power = 0
	vessel.linkup(null)
	var/datum/stationtrauma_overmap/space/navigation = new(vessel)
	if(!register(vessel.shuttle_id, navigation))
		qdel(navigation)
		return FALSE
	vessel.overmap = navigation
	navigation.flight_levels = reserved_levels
	if(construction)
		navigation.flight_berth.forceMove(flight_position)
		navigation.construction_site = construction
		navigation.docked = construction
		construction.docking_owner = navigation
	navigation.zones = zones
	// A hull without a mapped start enters where jumps arrive, not on the star at the origin.
	var/unplaced = !vessel.overmap_x && !vessel.overmap_y
	navigation.pos_x = unplaced ? entry_x : vessel.overmap_x
	navigation.pos_y = unplaced ? entry_y : vessel.overmap_y
	navigation.course = vessel.overmap_course
	navigation.ordered_course = vessel.overmap_course
	if(construction)
		construction.pos_x = navigation.pos_x
		construction.pos_y = navigation.pos_y
	var/area/space/stationtrauma_space_home/exterior = new
	exterior.navigation_ref = WEAKREF(navigation)
	var/datum/stationtrauma_work_budget/budget = new
	for(var/deck in reserved_levels)
		for(var/turf/open/space/tile in block(locate(1, 1, deck), locate(world.maxx, world.maxy, deck)))
			var/area/old_area = get_area(tile)
			if(old_area.type == /area/space)
				tile.change_area(old_area, exterior)
			budget.yield()
			if(QDELETED(vessel) || QDELETED(navigation) || QDELETED(src))
				return FALSE
	navigation.exterior = exterior
	navigation.encounter_x = navigation.pos_x
	navigation.encounter_y = navigation.pos_y
	navigation.preparing = FALSE
	navigation.initialize_ship_audio()
	if(!navigation.register_carrier_docks() || (!defer_starting_dock && !navigation.place_starting_dock()))
		qdel(navigation)
		return FALSE
	navigation.update_parallax()
	return TRUE

/datum/stationtrauma_overmap_sector/space
	/// Display names of the trade outpost's traffic target, keyed by its loaded Z-level.
	var/list/trade_outpost_names

/** Physical destinations belong to the sector and are loaded exactly once. */
/datum/stationtrauma_overmap_sector/space/proc/load_locations()
	if(ready || length(sites))
		return ready
	if(istype(src, /datum/stationtrauma_overmap_sector/space/home))
		var/list/outpost_maps = list(
			"Концерн Sable" = 'modular_bandastation/space_overmap/maps/trade_outpost_industrial.dmm',
			"Зелёная Экспансия" = 'modular_bandastation/space_overmap/maps/trade_outpost_medical.dmm',
			"Ol Corp" = 'modular_bandastation/space_overmap/maps/trade_outpost_agricultural.dmm',
			"Верфи Зувийена" = 'modular_bandastation/space_overmap/maps/trade_outpost_research.dmm',
			"WitherVit" = 'modular_bandastation/space_overmap/maps/trade_outpost_security.dmm',
			"Donk Co." = 'modular_bandastation/space_overmap/maps/trade_outpost_service.dmm',
			"Interdyne Pharmaceutics" = 'modular_bandastation/space_overmap/maps/trade_outpost_interdyne.dmm',
			"NanoTrasen" = 'modular_bandastation/space_overmap/maps/trade_outpost_corporate.dmm',
		)
		if(SSmapping.current_map?.space_overmap)
			outpost_maps[/datum/roundstart_away_mission/diner::name] = 'modular_bandastation/space_overmap/maps/all_american_diner.dmm'
		var/list/trade_levels = list()
		trade_outpost_names = list()
		for(var/outpost_name in outpost_maps)
			var/datum/map_template/stationtrauma_space/outpost = new(outpost_maps[outpost_name], outpost_name)
			var/datum/space_level/trade_level = outpost.load_new_z()
			qdel(outpost)
			if(!trade_level)
				log_mapping("Failed to load Epsilon Eridani outpost [outpost_name]")
				return FALSE
			trade_levels += trade_level.z_value
			trade_outpost_names["[trade_level.z_value]"] = outpost_name
		// The map loader connects the cable nets after machine initialization.
		for(var/obj/machinery/power/solar_control/controller as anything in SSmachines.get_machines_by_type(/obj/machinery/power/solar_control))
			if(!(controller.z in trade_levels))
				continue
			controller.search_for_connected()
			controller.set_panels(SSsun.azimuth)
		taken_positions = list()
		chart_jump_points()
		var/station_site_id = SSmapping.current_map.space_overmap?["station_id"]
		var/obj/docking_port/stationary/stationtrauma_space_station/main_berth
		for(var/obj/docking_port/stationary/stationtrauma_space_station/port in SSshuttle.stationary_docking_ports)
			if(station_site_id && port.site_id == station_site_id)
				main_berth = port
				break
		var/datum/stationtrauma_overmap_sector/space/home/home_sector = src
		for(var/obj/machinery/computer/stationtrauma_dock_controller/station/controller as anything in SSmachines.get_machines_by_type(/obj/machinery/computer/stationtrauma_dock_controller/station))
			if(!station_site_id || controller.site_id != station_site_id || !is_station_level(controller.z))
				continue
			if(main_berth)
				log_mapping("Multiple definitions for station berth [station_site_id] at [COORD(controller)]")
				return FALSE
			main_berth = controller.create_station_berth()
			if(!main_berth)
				log_mapping("Invalid station berth [station_site_id] at [COORD(controller)]")
				return FALSE
			home_sector.configured_station_berth = main_berth
		for(var/obj/docking_port/stationary/stationtrauma_space_station/port in SSshuttle.stationary_docking_ports)
			if(port.host_ship_id || istype(port, /obj/docking_port/stationary/stationtrauma_space_station/standard))
				continue
			var/datum/stationtrauma_overmap_site/space/site = new
			site.id = port.site_id
			site.name = port.station_name
			site.pos_x = port.overmap_x
			site.pos_y = port.overmap_y
			site.physical_docking = TRUE
			site.berth = port
			sites[site.id] = site
			var/outpost_name = trade_outpost_names["[port.z]"]
			if(outpost_name)
				register_docking_berth(site, "traffic:outpost:[port.z]", outpost_name)
			else if(is_station_level(port.z))
				register_docking_berth(site, "traffic:station", main_berth?.station_name || "Станция")
			else
				register_docking_berth(site, "traffic:site:[port.site_id]", site.name)
			taken_positions += list(list(site.pos_x, site.pos_y))
		for(var/list/body as anything in celestial_bodies)
			taken_positions += list(list(body["x"], body["y"]))
		var/list/dock_controllers = SSmachines.get_machines_by_type_and_subtypes(/obj/machinery/computer/stationtrauma_dock_controller)
		var/list/diner_position = station_site_id ? home_sector.diner_position_near_station(station_site_id, main_berth, dock_controllers) : null
		for(var/obj/machinery/computer/stationtrauma_dock_controller/controller as anything in dock_controllers)
			if(!controller.site_id || istype(controller, /obj/machinery/computer/stationtrauma_dock_controller/station) || istype(get_area(controller), /area/shuttle) || !(is_station_level(controller.z) || trade_outpost_names["[controller.z]"]))
				continue
			if(diner_position && trade_outpost_names["[controller.z]"] == /datum/roundstart_away_mission/diner::name)
				controller.overmap_x = diner_position[1]
				controller.overmap_y = diner_position[2]
			var/problem = controller.publish_slot(initializing = TRUE)
			if(problem)
				log_mapping("Could not register dock [controller.site_id] at [COORD(controller)]: [problem]")
				continue
			taken_positions += list(list(controller.overmap_x, controller.overmap_y))
		if(!length(sites))
			return FALSE
		// A few charted wrecks around the station for short runs and for crew lost overboard.
		load_ruin_sector(4)
		ready = TRUE
		return ready
	// Every round charts a new system: its name, and where its planets, ruins and hazards lie.
	name = "[pick("HD ", "HIP ", "Gliese ", "Kepler-", "TOI-", "Wolf ", "Ross ", "LHS ")][rand(100, 9999)]"
	taken_positions = list()
	chart_jump_points()
	// crews arrive at the jump point facing Epsilon Eridani; the planets grow more dangerous away from it
	var/list/entry = arrival_point(SSstationtrauma_space_voyage.sectors["epsilon_eridani"])
	if(entry)
		entry_x = entry[1]
		entry_y = entry[2]
	var/list/belt = random_position(1100, 1700, 600)
	belt_x = belt[1]
	belt_y = belt[2]
	var/list/cargo = random_position(600, 1200, 350)
	var/list/locations = list(
		list("[id]_asteroid_field", "Астероидное поле", belt_x, belt_y, 'modular_bandastation/space_overmap/maps/asteroid_field.dmm', /atom/movable/screen/parallax_layer/random/asteroids, "asteroids"),
		list("[id]_drift_cargo", "Дрейфующий груз", cargo[1], cargo[2], 'modular_bandastation/space_overmap/maps/drift_cargo.dmm', /atom/movable/screen/parallax_layer/layer_3, "cargo"),
	)
	for(var/list/location as anything in locations)
		var/datum/stationtrauma_overmap_site/space/site = new
		site.id = location[1]
		site.name = location[2]
		site.pos_x = location[3]
		site.pos_y = location[4]
		site.discovered = FALSE
		site.needs_scan = TRUE
		site.approach_scene = location[7]
		site.map_loader = CALLBACK(src, PROC_REF(load_location), site, location[5], location[6])
		sites[site.id] = site
	var/list/positions = list()
	for(var/index in 1 to planet_count)
		positions += list(random_position(700, 2000, 450))
	var/list/profiles = shuffle(list(
		/datum/stationtrauma_overmap_site/space/planet,
		/datum/stationtrauma_overmap_site/space/planet/frozen,
		/datum/stationtrauma_overmap_site/space/planet/frozen/plain,
		/datum/stationtrauma_overmap_site/space/planet/arid,
		/datum/stationtrauma_overmap_site/space/planet/lush,
		/datum/stationtrauma_overmap_site/space/planet/forest,
		/datum/stationtrauma_overmap_site/space/planet/lava,
		/datum/stationtrauma_overmap_site/space/planet/dead,
	))
	var/static/list/planet_letters = list("b", "c", "d", "e", "f")
	var/first_seed = rand(1, 1000001 - length(positions))
	// Planets farther from the arrival point roll stronger dangers and rewards.
	var/list/levels = list()
	for(var/index in 1 to length(positions))
		// out at the edge the arrival point lies further from the planets: the same spread of dangers as from the old central entry
		levels += sqrt((positions[index][1] - entry_x) ** 2 + (positions[index][2] - entry_y) ** 2) / 880
	// Whatever the rolls, the two farthest worlds with wildlife hold anomaly fields and dangerous fauna; the farther one is overrun.
	var/overrun
	var/infested
	for(var/index in 1 to length(positions))
		var/datum/stationtrauma_overmap_site/space/planet/profile = profiles[index]
		var/datum/map_generator/expedition_barren/generator_type = initial(profile.generator_type)
		if(!initial(generator_type.wildlife))
			continue
		if(!overrun || levels[index] > levels[overrun])
			infested = overrun
			overrun = index
		else if(!infested || levels[index] > levels[infested])
			infested = index
	for(var/index in 1 to length(positions))
		var/profile = profiles[index]
		var/list/required
		if(index == overrun)
			required = list(/datum/expedition_planet_modifier/anomaly_zone, /datum/expedition_planet_modifier/horde)
		else if(index == infested)
			required = list(/datum/expedition_planet_modifier/anomaly_zone, /datum/expedition_planet_modifier/predators)
		var/datum/stationtrauma_overmap_site/space/planet/planet = create_stationtrauma_planet(seed = first_seed + index - 1, planet_id = "[id]_planet_[index]", planet_name = "[name] [planet_letters[index]]", planet_type = profile, modifier_level = levels[index], required_modifiers = required)
		if(!planet)
			return FALSE
		planet.pos_x = positions[index][1]
		planet.pos_y = positions[index][2]
		sites[planet.id] = planet
		// Clearings beside the first: the survey offers a choice of where to land, and several hulls stand there at once.
		add_pads(planet, ST_PLANET_EXTRA_PADS)
	for(var/key in away_sites)
		chart_away_site(key)
	if(!load_ruin_sector(ruin_count))
		return null
	build_encounters()
	ready = TRUE
	return TRUE

/** Load a charted fixed location on its own level; the first approach runs this. */
/**
 * A free point on a ring around the star, at least `gap` from points already taken. Permanent locations reserve the result.
 *
 * Gives up spacing after a few tries rather than fail the sector, so a crowded ring still places everything.
 */
/datum/stationtrauma_overmap_sector/space/proc/random_position(min_radius, max_radius, gap, reserve = TRUE)
	var/list/point
	for(var/attempt in 1 to 30)
		var/angle = rand(0, 359)
		var/distance = rand(min_radius, max_radius)
		point = list(round(distance * sin(angle)), round(distance * cos(angle)))
		var/clear = TRUE
		for(var/list/taken as anything in taken_positions)
			if((point[1] - taken[1]) ** 2 + (point[2] - taken[2]) ** 2 < gap ** 2)
				clear = FALSE
				break
		if(clear)
			break
	if(reserve)
		taken_positions += list(point)
	return point

/datum/stationtrauma_overmap_sector/space/proc/load_location(datum/stationtrauma_overmap_site/space/site, map_path, parallax)
	var/datum/map_template/stationtrauma_space/template = new(map_path, site.name)
	var/datum/space_level/level = template.load_new_z()
	if(!level)
		qdel(template)
		return FALSE
	level.space_parallax_background = parallax
	var/right_edge = round((world.maxx - template.width) / 2) + template.width
	site.berth = new /obj/docking_port/stationary/stationtrauma_space_site(locate(right_edge + 1, round(world.maxy / 2), level.z_value))
	qdel(template)
	return TRUE
