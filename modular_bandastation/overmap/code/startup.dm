/// Mapped vessel ports opt into the shared sector without checking a primary map name.
SUBSYSTEM_DEF(overmap)
	name = "Overmap"
	ss_flags = SS_NO_FIRE
	dependencies = list(
		/datum/controller/subsystem/lighting,
		/datum/controller/subsystem/shuttle,
		/datum/controller/subsystem/icon_smooth,
	)

	/// Owned sector ID to resident sector instance mapping.
	VAR_PRIVATE/list/sectors_by_id = list()
	/// Physical deck to the charted stations with territory on that deck.
	VAR_PRIVATE/list/stations_by_level
	/// A replacement subsystem must observe preparation that has already yielded in its predecessor.
	VAR_PRIVATE/static/loading_sectors = FALSE
	/// Outcome of this round's single fleet initialization, shared across MC recovery.
	VAR_PRIVATE/static/round_init_result
	VAR_PRIVATE/static/initializing_fleet = FALSE

/datum/controller/subsystem/overmap/Recover()
	initialized = SSovermap.initialized
	sectors_by_id = SSovermap.sectors_by_id
	stations_by_level = SSovermap.stations_by_level
	map_connections = SSovermap.map_connections
	rescue_levels = SSovermap.rescue_levels
	next_rescue_level_number = SSovermap.next_rescue_level_number
	distress_beacons = SSovermap.distress_beacons
	charted_ruin_templates = SSovermap.charted_ruin_templates
	survey_delay_enabled = SSovermap.survey_delay_enabled
	used_away_ship_names = SSovermap.used_away_ship_names
	away_ship_serial = SSovermap.away_ship_serial
	planet_air_by_z = SSovermap.planet_air_by_z
	expedition_surfaces_by_z = SSovermap.expedition_surfaces_by_z

/** Resolve a sector by its mapped ID, including during initialization. */
/datum/controller/subsystem/overmap/proc/get_sector(sector_id)
	RETURN_TYPE(/datum/overmap/sector/space)
	return sectors_by_id[sector_id]

/** Return the resident sectors in registration order without exposing the registry to mutation. */
/datum/controller/subsystem/overmap/proc/get_sectors()
	return assoc_to_values(sectors_by_id)

/// Return the station whose mapped territory contains the machine. A docked ship keeps its own equipment.
/datum/controller/subsystem/overmap/proc/station_at(atom/location, require_chart = TRUE)
	RETURN_TYPE(/datum/overmap/station)
	var/turf/tile = get_turf(location)
	if(!tile)
		return null
	var/datum/overmap/station/owner
	for(var/datum/overmap/station/station as anything in stations_by_level?["[tile.z]"])
		if(QDELETED(station) || !station.sector?.ready || (require_chart && !station.is_charted()) || !station.territory?.contains(tile))
			continue
		if(owner)
			return null
		owner = station
	return owner

/datum/controller/subsystem/overmap/proc/index_station(datum/overmap/station/station)
	if(get_sector(station.sector.id) != station.sector || QDELETED(station.territory))
		return
	for(var/level in station.territory.get_levels())
		LAZYORASSOCLIST(stations_by_level, "[level]", station)

/datum/controller/subsystem/overmap/proc/unindex_station(datum/overmap/station/station)
	for(var/level in stations_by_level?.Copy())
		LAZYREMOVEASSOC(stations_by_level, level, station)

/// Resolve a charted destination by identity. Site IDs are interpreted inside the owning sector.
/datum/controller/subsystem/overmap/proc/sector_for_site(datum/overmap/site/space/site)
	RETURN_TYPE(/datum/overmap/sector/space)
	if(QDELETED(site))
		return null
	for(var/id in sectors_by_id)
		var/datum/overmap/sector/space/sector = sectors_by_id[id]
		if(sector.sites[site.id] == site)
			return sector
	return null

/** Collect the current fleet for equipment that needs hulls from every sector. */
/datum/controller/subsystem/overmap/proc/get_ships()
	. = list()
	for(var/sector_id in sectors_by_id)
		var/datum/overmap/sector/space/sector = sectors_by_id[sector_id]
		for(var/ship_id in sector.get_ship_ids())
			var/datum/overmap/ship/ship = sector.get_ship(ship_id)
			if(ship)
				. += ship

/** Mapped vessels can initialize the sector network even without a fleet profile. */
/datum/controller/subsystem/overmap/proc/has_sectors()
	return length(sectors_by_id) > 0

/** Ready sectors have finished preparing the destinations shared by all ships. */
/datum/controller/subsystem/overmap/proc/are_sectors_ready()
	if(loading_sectors || !has_sectors())
		return FALSE
	for(var/sector_id in sectors_by_id)
		var/datum/overmap/sector/space/sector = sectors_by_id[sector_id]
		if(!sector.ready)
			return FALSE
	return TRUE

/** Publish a sector under its stable ID without replacing a resident instance. */
/datum/controller/subsystem/overmap/proc/register_sector(datum/overmap/sector/space/sector)
	if(QDELETED(sector) || !istext(sector.id) || !length(sector.id) || sectors_by_id[sector.id])
		return FALSE
	sectors_by_id[sector.id] = sector
	for(var/id in sector.stations)
		index_station(sector.stations[id])
	return TRUE

/** Remove only the instance that owns this ID. */
/datum/controller/subsystem/overmap/proc/unregister_sector(datum/overmap/sector/space/sector)
	if(!sector || sectors_by_id[sector.id] != sector)
		return
	sectors_by_id -= sector.id
	for(var/id in sector.stations)
		unindex_station(sector.stations[id])

/** All small destinations are resident before any vessel can enter the sector network. */
/datum/controller/subsystem/overmap/proc/load_sectors()
	if(loading_sectors || has_sectors())
		return are_sectors_ready()
	loading_sectors = TRUE
	var/prepared
	try
		prepared = prepare_sectors()
	catch(var/exception/failure)
		loading_sectors = FALSE
		throw failure
	loading_sectors = FALSE
	return prepared

/** Generate the home system before its frontiers so each jump can find its origin. */
/datum/controller/subsystem/overmap/proc/prepare_sectors()
	PRIVATE_PROC(TRUE)
	var/datum/overmap/sector/space/home/home = new
	if(!register_sector(home))
		qdel(home)
		return FALSE
	if(!home.load_locations())
		return FALSE
	// Three unexplored systems a jump from Epsilon Eridani, one large and two smaller, out in the uncharted space of the galaxy map.
	var/list/sizes = shuffle(list(list(5, 6, "Крупная"), list(4, 4, "Средняя"), list(3, 3, "Малая")))
	// each gateway away map is charted in one of them
	var/list/away_homes = list()
	for(var/key in GLOB.overmap_away_sites)
		away_homes[key] = rand(1, length(sizes))
	var/list/places = shuffle(list(
		list(95, 110), list(150, 60), list(330, 75), list(60, 250), list(110, 340),
		list(900, 720), list(980, 640), list(860, 880), list(760, 960), list(990, 860),
	))
	for(var/index in 1 to length(sizes))
		var/datum/overmap/sector/space/frontier = new
		frontier.id = index == 1 ? "frontier" : "frontier_[index]"
		var/list/size = sizes[index]
		frontier.planet_count = size[1]
		frontier.ruin_count = size[2]
		frontier.size_name = size[3]
		var/list/place = places[index]
		frontier.galaxy_x = place[1]
		frontier.galaxy_y = place[2]
		for(var/key in away_homes)
			if(away_homes[key] == index)
				frontier.away_sites += key
		if(!register_sector(frontier))
			qdel(frontier)
			return FALSE
		home.jump_routes += frontier.id
		if(!frontier.load_locations())
			return FALSE
	return TRUE

/datum/controller/subsystem/overmap/Initialize()
	if(initializing_fleet)
		UNTIL(!initializing_fleet)
	if(!isnull(round_init_result))
		return round_init_result
	initializing_fleet = TRUE
	try
		round_init_result = initialize_fleet()
	catch(var/exception/failure)
		round_init_result = SS_INIT_FAILURE
		initializing_fleet = FALSE
		throw failure
	initializing_fleet = FALSE
	// The MC publishes completion on the instance it called, even if a replacement took over mid-load.
	if(SSovermap != src && Master.current_initializing_subsystem == src && round_init_result != SS_INIT_FAILURE && !SSovermap.initialized)
		SSovermap.initialized = TRUE
		SEND_SIGNAL(SSovermap, COMSIG_SUBSYSTEM_POST_INITIALIZE)
	return round_init_result

/// Startup owns only the native registrations, ship entities and templates it creates.
/datum/controller/subsystem/overmap/proc/initialize_fleet()
	PRIVATE_PROC(TRUE)
	var/list/templates = list()
	var/list/registered_ships = list()
	var/list/registered_ports = list()
	var/exception/problem
	try
		. = load_fleet(templates, registered_ships, registered_ports)
	catch(var/exception/failure)
		problem = failure
		. = SS_INIT_FAILURE
	if(. == SS_INIT_FAILURE)
		for(var/datum/overmap/ship/ship as anything in registered_ships)
			if(!QDELETED(ship))
				ship.withdraw()
		for(var/obj/docking_port/mobile/overmap_ship/port as anything in registered_ports)
			if(!QDELETED(port) && port.registered)
				port.unregister()
		// Restore guests before their carriers and keep the mapped hulls for their native owners.
		for(var/index in length(registered_ships) to 1 step -1)
			var/datum/overmap/ship/ship = registered_ships[index]
			if(QDELETED(ship))
				continue
			try
				if(!return_ship_to_flight_berth(templates, ship.port))
					log_mapping("Could not return startup ship [ship.port.shuttle_id] to its flight berth")
			catch(var/exception/return_failure)
				log_mapping("Could not return startup ship [ship.port.shuttle_id]: [return_failure]")
			try
				var/area/space/overmap_flight/exterior = ship.navigation.exterior
				qdel(ship)
				exterior?.release_flight_space()
			catch(var/exception/cleanup_failure)
				log_mapping("Could not release startup ship resources: [cleanup_failure]")
		rollback_ship_templates(templates)
		if(problem)
			throw problem
	else
		QDEL_LIST(templates)

/** Load mapped and configured hulls. Defer each guest until its actual starting berth is published. */
/datum/controller/subsystem/overmap/proc/load_fleet(list/templates, list/registered_ships, list/registered_ports)
	PRIVATE_PROC(TRUE)
	var/list/vessels = list()
	var/list/config = SSmapping.current_map.overmap
	var/station_id
	if(config)
		station_id = config["station_id"]
		var/list/fleet = config["ships"]
		if(!istext(station_id) || !length(station_id) || !islist(fleet) || !length(fleet))
			log_mapping("Overmap station requires a mapped station site ID and an expedition fleet")
			return SS_INIT_FAILURE
		// Atom initialization needs its native cleanup even when one mapped atom fails.
		for(var/list/ship_config as anything in fleet)
			if(!islist(ship_config))
				log_mapping("Invalid expedition ship profile")
				return SS_INIT_FAILURE
			var/map_path = ship_config["template"]
			if(!istext(map_path) || !fexists(map_path))
				log_mapping("Missing expedition ship template [map_path]")
				return SS_INIT_FAILURE
			var/obj/docking_port/mobile/overmap_ship/ship = create_ship_from_template(map_path, pending_templates = templates)
			if(!ship)
				log_mapping("Failed to load expedition ship [map_path]")
				return SS_INIT_FAILURE
			if(ship_config["starts_docked"])
				ship.initial_docking_site_id = station_id
				ship.spawn_sector_x = 1000
	// Only startup scans the world: mapped hulls join SSshuttle.mobile_docking_ports in register(), which runs here.
	// Navigation processing uses the sector registry.
	for(var/obj/docking_port/mobile/overmap_ship/vessel in world)
		if(!vessel.registered)
			vessel.register()
			registered_ports += vessel
		vessels += vessel
	if(!length(vessels))
		return SS_INIT_NO_NEED
	for(var/obj/effect/landmark/overmap_sector/scenario in GLOB.landmarks_list)
		for(var/map_path in scenario.ship_templates)
			var/obj/docking_port/mobile/overmap_ship/extra = create_ship_from_template(map_path, pending_templates = templates)
			if(!extra)
				log_mapping("Failed to load sector ship [map_path]")
				return SS_INIT_FAILURE
			if(!extra.registered)
				extra.register()
				registered_ports += extra
			vessels += extra
	if(!load_sectors())
		log_mapping("Failed to load sector destinations")
		return SS_INIT_FAILURE
	if(station_id)
		var/datum/overmap/sector/space/home/home_sector = get_sector("epsilon_eridani")
		var/datum/overmap/site/space/station = home_sector.sites[station_id]
		if(QDELETED(station?.berth) || !is_station_level(station.berth.z) || station.berth.get_docked())
			log_mapping("Overmap station site [station_id] requires a free mapped station berth")
			return SS_INIT_FAILURE
	var/list/waiting = vessels.Copy()
	while(length(waiting))
		var/count_before = length(waiting)
		for(var/obj/docking_port/mobile/overmap_ship/vessel as anything in waiting.Copy())
			var/datum/overmap/sector/space/sector = get_sector(vessel.overmap_sector)
			if(!sector?.ready)
				log_mapping("Unknown or unavailable sector [vessel.overmap_sector]")
				return SS_INIT_FAILURE
			if(vessel.initial_docking_site_id && !sector.sites[vessel.initial_docking_site_id])
				continue
			var/was_registered = vessel.overmap_ship?.is_registered()
			var/datum/overmap/ship/ship = register_ship(vessel, sector, undo_placement = CALLBACK(src, PROC_REF(return_ship_to_flight_berth), templates))
			if(!ship)
				log_mapping("Failed to register sector ship [vessel.shuttle_id] at [vessel.initial_docking_site_id]")
				return SS_INIT_FAILURE
			if(!was_registered)
				registered_ships += ship
			waiting -= vessel
		if(length(waiting) == count_before)
			var/obj/docking_port/mobile/overmap_ship/guest = waiting[1]
			log_mapping("Starting berth [guest.initial_docking_site_id] is unavailable for [guest.shuttle_id]")
			return SS_INIT_FAILURE
	for(var/obj/docking_port/stationary/overmap_berth/port in SSshuttle.stationary_docking_ports)
		if(port.host_ship_id && QDELETED(port.host))
			log_mapping("Overmap berth [port.site_id] has no registered carrier [port.host_ship_id]")
			return SS_INIT_FAILURE
	if(station_id)
		// Install station edge links only once the whole fleet and its berths are ready.
		for(var/z_level in SSmapping.levels_by_trait(ZTRAIT_STATION))
			for(var/side in GLOB.cardinals)
				overmap_set_edge(z_level, side, z_level, mirage = FALSE)
	var/datum/overmap/sector/space/home/worm_sector = get_sector("epsilon_eridani")
	worm_sector.spawn_space_worm()
	log_mapping("Space sectors ready: [length(sectors_by_id)] sectors, [length(vessels)] ships")
	return SS_INIT_SUCCESS
