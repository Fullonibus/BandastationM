/** Space destination with native docking reservation and detection requirements. */
/datum/stationtrauma_overmap_site/space
	/// The same claim follows a berth from dispatch or purchase through physical occupation.
	var/datum/overmap/berth_reservation/berth_reservation
	/// Whether this destination requires a surface landing.
	var/landing = FALSE
	/// Whether arrival moves the physical hull into the native station berth.
	var/physical_docking = FALSE
	/// Whether this site requires a crew-local sensor discovery.
	var/needs_scan = FALSE
	/// Source ruin template ID retained for diagnostics.
	var/ruin_id
	/// Deferred map load run by the first approach; null once the destination exists or has failed.
	var/datum/callback/map_loader
	/// Set while the first approach loads the destination.
	var/loading_map = FALSE
	/// Approach schematic on the navigation console: "ruin", "cargo" or "asteroids".
	var/approach_scene = "ruin"
	/// Outer airlock of a loaded ruin that the docking pinpointer leads to beyond the seam; null without one.
	var/turf/entrance
	/// Reserved spots for separate hulls on the destination's own level.
	var/list/datum/stationtrauma_overmap_site/space/pads
	/// The destination this hidden pad belongs to.
	var/datum/stationtrauma_overmap_site/space/pad_parent

/datum/stationtrauma_overmap_site/space/Destroy()
	qdel(berth_order())
	QDEL_NULL(berth_reservation)
	if(pad_parent)
		LAZYREMOVE(pad_parent.pads, src)
		pad_parent = null
	for(var/datum/stationtrauma_overmap_site/space/pad as anything in pads)
		pad.pad_parent = null
	pads = null
	docking_target = null
	territory = null
	host = null
	// The loader callback holds the owning sector, which deletes its sites.
	map_loader = null
	return ..()

/// One physical berth can have only one claim, including while an ordered hull has yet to be built.
/datum/stationtrauma_overmap_site/space/proc/reserve_berth(datum/holder, datum/stationtrauma_overmap/space/ship)
	RETURN_TYPE(/datum/overmap/berth_reservation)
	if(berth_reservation || failed || QDELETED(src) || QDELETED(holder))
		return null
	berth_reservation = new(src, holder, ship)
	return berth_reservation

/datum/stationtrauma_overmap_site/space/proc/berth_order()
	RETURN_TYPE(/datum/stationtrauma_shuttle_order)
	var/datum/stationtrauma_shuttle_order/order = berth_reservation?.holder
	return istype(order) ? order : null

/// Cancel an unfinished approach or dispatch when a controller retires. A committed native move may finish.
/datum/stationtrauma_overmap_site/space/proc/revoke_berth()
	var/datum/overmap/berth_reservation/claim = berth_reservation
	if(!claim || claim.phase != "reserved")
		return
	var/datum/stationtrauma_shuttle_order/order = berth_order()
	claim.release(claim.holder)
	if(order)
		qdel(order)

/datum/overmap/berth_reservation
	/// Physical site. A stale callback must match this site's exact claim before changing it.
	var/datum/stationtrauma_overmap_site/space/site
	/// Dispatch request, boarding attempt, delivery order, or navigator taking the berth.
	var/datum/holder
	/// Null until a purchased hull exists.
	var/datum/stationtrauma_overmap/space/ship
	/// Reserved during approach, committed at final native preflight, occupied after physical arrival.
	var/phase = "reserved"

/datum/overmap/berth_reservation/New(datum/stationtrauma_overmap_site/space/site, datum/holder, datum/stationtrauma_overmap/space/ship)
	src.site = site
	src.holder = holder
	src.ship = ship
	RegisterSignal(holder, COMSIG_QDELETING, PROC_REF(holder_deleting))

/datum/overmap/berth_reservation/Destroy()
	if(holder)
		UnregisterSignal(holder, COMSIG_QDELETING)
	if(site?.berth_reservation == src)
		site.berth_reservation = null
	site = null
	holder = null
	ship = null
	return ..()

/datum/overmap/berth_reservation/proc/holder_deleting(datum/source)
	SIGNAL_HANDLER
	if(source == ship && (ship.docked == site || ship.sites[site.id] == site))
		// Navigation clears its fitted berth and gangways before releasing a dock it still owns.
		return
	var/datum/stationtrauma_overmap_site/space/retired_site = site
	var/orphaned = retired_site?.failed && !retired_site.berth && !QDELETED(ship?.sector) && ship.sector.sites[retired_site.id] != retired_site
	release(source)
	if(orphaned && !retired_site.berth_reservation)
		qdel(retired_site)

/// Hand the existing claim to the arriving hull without opening the berth between the two owners.
/datum/overmap/berth_reservation/proc/transfer(datum/expected_holder, datum/next_holder, datum/stationtrauma_overmap/space/arriving)
	if(!site || site.berth_reservation != src || holder != expected_holder || QDELETED(next_holder) || QDELETED(arriving) || (ship && ship != arriving) || phase != "reserved")
		return FALSE
	UnregisterSignal(holder, COMSIG_QDELETING)
	holder = next_holder
	RegisterSignal(holder, COMSIG_QDELETING, PROC_REF(holder_deleting))
	ship = arriving
	return TRUE

/datum/overmap/berth_reservation/proc/commit(datum/stationtrauma_overmap/space/arriving)
	if(site?.berth_reservation != src || holder != arriving || ship != arriving || phase != "reserved")
		return FALSE
	phase = "committed"
	return TRUE

/datum/overmap/berth_reservation/proc/occupy(datum/stationtrauma_overmap/space/arriving)
	if(site?.berth_reservation != src || holder != arriving || ship != arriving)
		return FALSE
	phase = "occupied"
	return TRUE

/// Native takeoff can succeed before its marker is deleted during runway cleanup.
/datum/overmap/berth_reservation/proc/reached_deleted_berth(datum/stationtrauma_overmap/space/arriving, obj/docking_port/stationary/target, turf/anchor, heading)
	return phase == "committed" && holder == arriving && ship == arriving && site?.berth_reservation == src \
		&& QDELETED(target) && anchor && !QDELETED(arriving.vessel) && get_turf(arriving.vessel) == anchor && arriving.vessel.dir == heading

/datum/overmap/berth_reservation/proc/release(datum/expected_holder)
	if(site?.berth_reservation != src || holder != expected_holder)
		return FALSE
	qdel(src)
	return TRUE

/** Callsigns of distress beacons transmitting at this space object; stations and planets carry none. */
/datum/stationtrauma_overmap_site/space/proc/distress_callsigns()
	if(landing || physical_docking || QDELETED(berth))
		return list()
	return SSovermap.get_distress_callsigns(berth.z)

/** Whether docking may begin before the berth exists because the approach loads the destination. */
/datum/stationtrauma_overmap_site/space/proc/awaits_map()
	return pad_parent ? pad_parent.awaits_map() : !!map_loader

/// Probes, approaching ships and relay transport share the first request for this physical map.
/datum/stationtrauma_overmap_site/space/proc/request_map()
	if(!failed && !loading_map && awaits_map())
		INVOKE_ASYNC(src, PROC_REF(load_map))

/// The published native berth can be used while other parts of the map are still being built.
/datum/stationtrauma_overmap_site/space/proc/landing_ready()
	return !failed && !loading_map && !awaits_map() && !QDELETED(berth) && (!pad_parent || pad_parent.landing_ready())

/// A space ruin loads with its berth. A planetary surface finishes its ruin chunks separately.
/datum/stationtrauma_overmap_site/space/proc/ruins_ready()
	return landing_ready()

/**
 * Load the charted destination once, beside live gameplay.
 *
 * Approaches wait on [/datum/stationtrauma_overmap_site/space/var/loading_map]. A crash inside the load only aborts that call,
 * so the site is still released as failed instead of waiting for another attempt. No try block here: it would turn any
 * runtime from a single loaded atom's Initialize into a failed destination.
 */
/datum/stationtrauma_overmap_site/space/proc/load_map()
	// A pad waits for its ruin to load, so approaches holding the pad see the same loading and failure.
	if(pad_parent)
		if(loading_map)
			return
		loading_map = TRUE
		pad_parent.load_map()
		UNTIL(QDELETED(pad_parent) || !pad_parent.loading_map)
		failed = failed || QDELETED(pad_parent) || pad_parent.failed || QDELETED(berth)
		loading_map = FALSE
		return
	if(failed || !awaits_map() || loading_map)
		return
	loading_map = TRUE
	failed = !build_map()
	loading_map = FALSE
	if(failed)
		SEND_GLOBAL_SIGNAL(COMSIG_GLOB_EXPEDITION_RUINS_RESOLVED, src)
	else
		on_map_loaded()

/datum/stationtrauma_overmap_site/space/proc/build_map()
	. = map_loader.Invoke()
	map_loader = null

/datum/stationtrauma_overmap_site/space/proc/on_map_loaded()
	SEND_GLOBAL_SIGNAL(COMSIG_GLOB_EXPEDITION_RUINS_RESOLVED, src)


/** Helm charts show docking targets; relay charts continue to show physical destinations. */
/datum/stationtrauma_overmap/space/known_sites(helm = FALSE)
	var/list/records = ..()
	. = list()
	for(var/list/record as anything in records)
		var/datum/stationtrauma_overmap_site/space/site = sites[record["id"]]
		var/is_docking_target = istype(site, /datum/stationtrauma_overmap_site/space/docking_target)
		if((helm && site.docking_target) || (!helm && is_docking_target) || site.pad_parent)
			continue
		var/sos = length(site.distress_callsigns()) > 0
		// A distress point exists on the chart only while someone transmits there.
		if(istype(site, /datum/stationtrauma_overmap_site/space/distress) && !sos)
			continue
		record["kind"] = istype(site, /datum/stationtrauma_overmap_site/space/planet) ? "planet" : istype(site, /datum/stationtrauma_overmap_site/space/jump_point) ? "jump" : (is_docking_target || site.physical_docking) ? "station" : "signal"
		record["name"] = site_label(site)
		record["type"] = record["kind"] == "signal" ? site_structure(site) : record["kind"] == "planet" ? "Планета" : record["kind"] == "jump" ? "Блюспейс-переход" : site.host ? "Носитель" : "Станция"
		record["sos"] = sos
		// A remembered carrier contact is a measurement, not a live position tracker.
		if(site.host && !(src in site.host.carrier_tree()))
			var/list/observation = observer.ship_observations[site.host.vessel.shuttle_id]
			record["x"] = observation["x"]
			record["y"] = observation["y"]
			record["distance"] = round(sqrt((motion.pos_x - observation["x"]) ** 2 + (motion.pos_y - observation["y"]) ** 2))
		. += list(record)

/** Crew-facing name: space objects stay unidentified; planets and stations are charted. */
/datum/stationtrauma_overmap/space/proc/site_label(datum/stationtrauma_overmap_site/space/site)
	if(site && (site == biosignature_waypoint || istype(site, /datum/stationtrauma_overmap_site/space/distress/casualty)))
		return site.name
	// A pad shares its parent's chart entry.
	if(site.pad_parent)
		return site_label(site.pad_parent)
	var/list/distress = site.distress_callsigns()
	if(length(distress))
		return "SOS · [jointext(distress, "; ")]"
	return site.landing || site.physical_docking || istype(site, /datum/stationtrauma_overmap_site/space/docking_target) || istype(site, /datum/stationtrauma_overmap_site/space/jump_point) ? site.name : "???"

/** Kind of structure a space object reads as on sensors, from its approach schematic; wrecks and stations stay unidentified. */
/datum/stationtrauma_overmap/space/proc/site_structure(datum/stationtrauma_overmap_site/space/site)
	var/static/list/structures = list("cargo" = "Груз", "asteroids" = "Астероиды", "sos" = "Сигнал бедствия")
	return structures[site.approach_scene] || "???"

/** Chart fixed contacts only; moving carrier positions come from the observer's ship samples. */
/datum/overmap/observer/proc/observe_radar_sites(reach)
	var/datum/stationtrauma_overmap/space/ship = navigation
	var/announce = istype(ship) && !ship.docked && !ship.ship_docking && !ship.relocating && !ship.preparing
	var/found = 0
	var/reach_squared = reach ** 2
	var/list/sites = get_sector()?.sites
	for(var/id in sites)
		var/datum/stationtrauma_overmap_site/space/site = sites[id]
		if(QDELETED(site) || site.host || site.pad_parent || site.failed || istype(site, /datum/stationtrauma_overmap_site/space/nukeops_berth) || istype(site, /datum/stationtrauma_overmap_site/space/distress/casualty) || knows_site(site))
			continue
		if((site.pos_x - position_x()) ** 2 + (site.pos_y - position_y()) ** 2 > reach_squared)
			continue
		discover_site(site)
		if(announce && (!site.needs_scan || length(site.distress_callsigns())))
			ship.navigation_notice("Обнаружен контакт — [ship.site_label(site)].")
		found++
	return found

/datum/overmap/observer/proc/knows_site(datum/stationtrauma_overmap_site/site)
	return navigation.knows_site(site)

/datum/overmap/observer/proc/discover_site(datum/stationtrauma_overmap_site/site)
	navigation.discover_site(site)

/** A bounded metadata pulse, independent of loading and never exposing contacts outside detection range. */
/datum/stationtrauma_overmap/space/proc/scan_sector(automatic = FALSE)
	if(!observer.begin_radar_pulse())
		return FALSE
	var/found = 0
	var/reach = active_radar_range()
	found += observer.observe_ships(reach)
	found += observe_biosignatures(reach, "active")
	observer.emit_radar_pulse()
	found += observer.observe_radar_sites(reach)
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		if(!charted_zones[zone] && (motion.pos_x - zone.pos_x) ** 2 + (motion.pos_y - zone.pos_y) ** 2 <= (reach + zone.radius) ** 2)
			charted_zones[zone] = TRUE
			found++
	if(!automatic || found)
		navigation_notice("Сканирование завершено: новых точек [found]. Дальность [reach * ST_SPACE_AU_SCALE] а.е.")
	var/obj/machinery/device = radar_power_source()
	if(device)
		playsound(device, 'sound/machines/radar-ping.ogg', 50, FALSE)
	var/datum/stationtrauma_overmap_site/space/distress/casualty/rescue = local_rescue_site()
	if(rescue)
		report_rescue_bearing(rescue, announce = !automatic || found > 0)
	return TRUE

/**
 * Chart `count` hidden pads of `site`, each its own berth reservation, so several hulls can stand at one destination.
 *
 * The approach loads the parent; its loader gives every pad a berth. Landing pads descend, the others moor.
 */
/datum/stationtrauma_overmap_sector/space/proc/add_pads(datum/stationtrauma_overmap_site/space/site, count)
	for(var/index in 1 to count)
		var/datum/stationtrauma_overmap_site/space/pad = new
		pad.id = "[site.id]:pad[index]"
		pad.name = site.name
		pad.pos_x = site.pos_x
		pad.pos_y = site.pos_y
		pad.discovered = TRUE
		pad.landing = site.landing
		pad.physical_docking = !site.landing
		pad.pad_parent = site
		LAZYADD(site.pads, pad)
		sites[pad.id] = pad

/** Withdraw and delete the hidden pads of `site`. */
/datum/stationtrauma_overmap_sector/space/proc/remove_pads(datum/stationtrauma_overmap_site/space/site)
	for(var/datum/stationtrauma_overmap_site/space/pad as anything in site.pads?.Copy())
		if(sites[pad.id] == pad)
			sites -= pad.id
		qdel(pad)
