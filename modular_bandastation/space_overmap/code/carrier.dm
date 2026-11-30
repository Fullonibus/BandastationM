/** Standard berths may belong to a moving hull instead of a fixed station. */
/obj/docking_port/stationary/stationtrauma_space_station
	/// Explicit mapper link; the bay itself may lie in vacuum outside the owner's hull areas.
	var/host_ship_id
	/// Live owner, resolved when the named hull joins its sector.
	var/datum/stationtrauma_overmap/space/host
	/// Published destination retained across sector changes and dock renames.
	var/datum/stationtrauma_overmap_site/space/carrier_site

/datum/stationtrauma_overmap_site/space
	/// Moving owner; null for fixed stations and surface destinations.
	var/datum/stationtrauma_overmap/space/host

/datum/stationtrauma_overmap/space
	/// Owned standard markers, including empty bays whose anchors are outside the hull.
	var/list/obj/docking_port/stationary/stationtrauma_space_station/carrier_docks = list()
	/// Relative virtual heading retained while this hull is moored to its carrier.
	var/carrier_heading_offset = 0
	/// Dedicated physical levels retained while the hull or its guests visit other locations.
	var/list/flight_levels = list()

/** Use native area ownership, rather than the carrier's rectangular envelope, to find a machine's hull. */
/proc/stationtrauma_carrier_at(atom/location)
	var/obj/docking_port/mobile/stationtrauma_space/ship = SSshuttle.get_containing_shuttle(location)
	return istype(ship) ? ship.get_navigation() : null

/** Direct parent only; loose reservations and approaching ships are not cargo. */
/datum/stationtrauma_overmap/space/proc/carrier_host()
	var/datum/stationtrauma_overmap/space/owner = docked?.host
	return !QDELETED(owner) && docked.berth_reservation?.ship == src ? owner : null

/** A bounded traversal of the actual mooring tree, retaining each hull's own areas and flight berth. */
/datum/stationtrauma_overmap/space/proc/carrier_tree()
	var/list/assembly = list(src)
	for(var/index = 1, index <= length(assembly), index++)
		var/datum/stationtrauma_overmap/space/owner = assembly[index]
		for(var/obj/docking_port/stationary/stationtrauma_space_station/slot as anything in owner.carrier_docks)
			var/datum/stationtrauma_overmap/space/guest = slot.carrier_site?.berth_reservation?.ship
			if(!QDELETED(guest) && guest.carrier_host() == owner)
				assembly |= guest
	return assembly

/** Reject a physical carrier move or jump while any participant is in another manoeuvre. */
/datum/stationtrauma_overmap/space/proc/carrier_busy()
	for(var/datum/stationtrauma_overmap/space/member as anything in carrier_tree())
		var/shared_move = carrier_relocation && member.carrier_relocation == carrier_relocation
		if(member != src && !shared_move && (member.preparing || member.relocating || member.approach_started || member.jump_target || member.ship_docking))
			return TRUE
		for(var/obj/docking_port/stationary/stationtrauma_space_station/slot as anything in member.carrier_docks)
			var/datum/stationtrauma_overmap/space/claimant = slot.carrier_site?.berth_reservation?.ship
			if(!QDELETED(claimant) && claimant.docked != slot.carrier_site)
				return TRUE
			var/obj/docking_port/stationary/stationtrauma_space_station/standard/standard_slot = slot
			if(istype(standard_slot))
				if(standard_slot.active_berth?.retraction_prepared)
					return TRUE
				for(var/datum/stationtrauma_dock_gangway/gangway as anything in standard_slot.active_berth?.gangways)
					if(gangway.busy && !shared_move)
						return TRUE
	return FALSE

/** Register mapped controllers when the carrier and its sector are ready, before placing guests. */
/datum/stationtrauma_overmap/space/proc/register_carrier_docks()
	var/success = TRUE
	for(var/area/ship_area as anything in vessel.shuttle_areas)
		for(var/obj/machinery/computer/stationtrauma_dock_controller/controller in ship_area)
			if(!controller.site_id || SSshuttle.get_containing_shuttle(controller) != vessel)
				continue
			var/problem = controller.publish_slot(initializing = TRUE, host = src)
			if(problem)
				log_mapping("Could not register carrier dock [controller.site_id] at [COORD(controller)]: [problem]")
				success = FALSE
	return success

/** Commission one mapped or constructed bay without allocating another navigation instance. */
/datum/stationtrauma_overmap/space/proc/register_carrier_dock(obj/docking_port/stationary/stationtrauma_space_station/standard/slot)
	if(QDELETED(slot) || !is_operational() || QDELETED(sector) || !vessel.contains_deck(slot.z) || !istext(slot.site_id) || !length(slot.site_id) || (slot.host && slot.host != src))
		return FALSE
	if(slot.host == src && slot.carrier_site && sector.sites[slot.site_id] == slot.carrier_site)
		return TRUE
	if(sector.sites[slot.site_id])
		return FALSE
	var/datum/stationtrauma_overmap_site/space/site = new
	site.id = slot.site_id
	site.name = slot.station_name || slot.name
	site.pos_x = motion.pos_x
	site.pos_y = motion.pos_y
	site.physical_docking = TRUE
	site.discovered = FALSE
	site.needs_scan = TRUE
	site.host = src
	site.berth = slot
	slot.host_ship_id = vessel.shuttle_id
	slot.host = src
	slot.carrier_site = site
	carrier_docks |= slot
	sector.sites[site.id] = site
	var/datum/stationtrauma_overmap_sector/space/home = sector
	if(home.register_docking_berth(site, "traffic:carrier:[vessel.shuttle_id]", vessel.name))
		return TRUE
	slot.unregister_carrier_dock()
	qdel(site)
	return FALSE

/** Unpublish without deleting the site: a runtime marker or a departing guest may still own it. */
/obj/docking_port/stationary/stationtrauma_space_station/proc/unregister_carrier_dock()
	var/datum/stationtrauma_overmap_site/space/site = carrier_site
	var/datum/stationtrauma_overmap_sector/space/old_sector = host?.sector
	host?.carrier_docks.Remove(src)
	old_sector?.unregister_docking_berth(site)
	if(site && old_sector?.sites[site.id] == site)
		old_sector.sites -= site.id
	if(site)
		site.host = null
	host = null
	carrier_site = null
	return site

/obj/docking_port/stationary/stationtrauma_space_station/Destroy(force)
	if(force && carrier_site)
		var/datum/stationtrauma_overmap_site/space/site = unregister_carrier_dock()
		site.failed = TRUE
		site.berth = null
		site.revoke_berth()
		if(!site.berth_reservation)
			qdel(site)
	return ..()

/** Docks and moored hulls share their owner's virtual motion, without advancing a second helm. */
/datum/stationtrauma_overmap/space/proc/sync_carrier(update_displays = TRUE)
	for(var/obj/docking_port/stationary/stationtrauma_space_station/slot as anything in carrier_docks)
		var/datum/stationtrauma_overmap_site/space/site = slot.carrier_site
		if(QDELETED(site))
			continue
		site.pos_x = motion.pos_x
		site.pos_y = motion.pos_y
		if(site.docking_target)
			site.docking_target.pos_x = motion.pos_x
			site.docking_target.pos_y = motion.pos_y
			site.docking_target.name = vessel.name
		var/datum/stationtrauma_overmap/space/guest = site.berth_reservation?.ship
		if(QDELETED(guest) || guest.carrier_host() != src)
			continue
		guest.encounter_x = motion.pos_x
		guest.encounter_y = motion.pos_y
		guest.ordered_course = WRAP(motion.course + guest.carrier_heading_offset, 0, 360)
		guest.motion.place(motion.pos_x, motion.pos_y, guest.ordered_course, motion.velocity_x, motion.velocity_y, motion.last_update)
		guest.jump_phase = jump_phase
		if(update_displays)
			guest.update_parallax()
		guest.sync_carrier(update_displays)

/** The owner or an actually moored crew knows its own bays; visitors need a non-expired sensor/radio contact. */
/datum/stationtrauma_overmap/space/proc/can_use_carrier_site(datum/stationtrauma_overmap_site/space/site)
	var/datum/stationtrauma_overmap/space/owner = site?.host
	var/obj/docking_port/stationary/stationtrauma_space_station/slot = site?.berth
	if(QDELETED(owner) || QDELETED(owner.vessel) || owner.sector != sector)
		return FALSE
	if(!istype(site, /datum/stationtrauma_overmap_site/space/docking_target) && (!istype(slot) || slot.host != owner))
		return FALSE
	if(src in owner.carrier_tree())
		return TRUE
	var/id = owner.vessel.shuttle_id
	var/list/observation = observer.ship_observations[id]
	return observer.has_contact_observation(id, observation) && !observation["unknown_object"]

/** A chart discovery alone cannot disclose or select a ship-owned bay. */
/datum/stationtrauma_overmap/space/knows_site(datum/stationtrauma_overmap_site/site)
	if(site && site == biosignature_waypoint)
		return TRUE
	var/datum/stationtrauma_overmap_site/space/nukeops_berth/private_berth = site
	if(istype(private_berth))
		return !QDELETED(private_berth) && sites[private_berth.id] == private_berth && !QDELETED(vessel) && private_berth.ship_ref?.resolve() == vessel
	var/datum/stationtrauma_overmap_site/space/destination = site
	if(istype(destination) && destination.host)
		return !QDELETED(site) && sites[site.id] == site && can_use_carrier_site(destination)
	return ..()

/** Never turn a remembered contact into a live course or distance readout. */
/datum/stationtrauma_overmap/space/site_position(datum/stationtrauma_overmap_site/site)
	var/datum/stationtrauma_overmap_site/space/destination = site
	if(istype(destination) && destination.host && !(src in destination.host.carrier_tree()))
		if(!knows_site(site))
			return null
		var/list/observation = observer.ship_observations[destination.host.vessel.shuttle_id]
		return list(observation["x"], observation["y"])
	return ..()

/** Require a stationary live host and reject attempts to moor an ancestor inside its own descendant. */
/datum/stationtrauma_overmap/space/proc/carrier_arrival_ready(datum/stationtrauma_overmap_site/space/site)
	var/datum/stationtrauma_overmap/space/owner = site?.host
	if(!owner)
		return TRUE
	if(!can_use_carrier_site(site) || owner == src || (owner in carrier_tree()) || owner.preparing || owner.relocating || owner.jump_target || owner.ship_docking || owner.approach_started || owner.helm_engaged || owner.motion.speed > ST_NAV_STOPPED_SPEED)
		return FALSE
	return owner.is_operational()

/** Start placements run after every owner has published its bays, independent of fleet load order. */
/datum/stationtrauma_overmap/space/proc/place_starting_dock()
	if(!vessel.starting_dock)
		return TRUE
	var/datum/stationtrauma_overmap_site/space/site = sites[vessel.starting_dock]
	if(site?.host)
		observer.record_ship_observation(site.host.vessel.shuttle_id, site.host, "radio")
	return select_site(vessel.starting_dock) && dock(instant = TRUE, station_authorized = TRUE)

/** Withdraw arrivals on teardown; an already moored guest retains its berth until it casts off. */
/datum/stationtrauma_overmap/space/proc/release_carrier_docks()
	for(var/obj/docking_port/stationary/stationtrauma_space_station/slot as anything in carrier_docks.Copy())
		var/obj/docking_port/stationary/stationtrauma_space_station/standard/runtime/runtime_slot = slot
		if(istype(runtime_slot))
			runtime_slot.retire()
			if(QDELETED(slot))
				continue
		var/datum/stationtrauma_overmap_site/space/site = slot.unregister_carrier_dock()
		if(site)
			site.failed = TRUE
			site.revoke_berth()
			var/datum/stationtrauma_overmap/space/guest = site.berth_reservation?.ship
			if(guest)
				guest.jump_phase = NONE
			if(!site.berth_reservation)
				qdel(site)
	carrier_docks.Cut()

/// Check the exact source entries and every destination reservation before changing either chart.
/datum/controller/subsystem/overmap/proc/can_transfer_ships(datum/stationtrauma_overmap_sector/space/origin, datum/stationtrauma_overmap_sector/space/target, list/assembly, list/moving_sites)
	for(var/datum/stationtrauma_overmap/space/member as anything in assembly)
		if(!member.is_operational() || member.sector != origin || member.vessel.get_navigation() != member)
			return FALSE
		var/id = member.vessel.shuttle_id
		var/list/levels = length(member.flight_levels) ? member.flight_levels : list(member.flight_berth?.z)
		if(origin.ships[id] != member || target.ships[id] || target.pending_ship_levels[id] || !target.can_reserve_ship_levels(levels))
			return FALSE
		for(var/obj/docking_port/stationary/stationtrauma_space_station/slot as anything in member.carrier_docks)
			var/datum/stationtrauma_overmap_site/space/site = slot.carrier_site
			var/datum/stationtrauma_overmap_site/space/docking_target/destination = site?.docking_target
			if(QDELETED(site) || site.host != member || site.berth != slot || site.id != slot.site_id || origin.sites[site.id] != site || target.sites[site.id])
				return FALSE
			if(QDELETED(destination) || destination.host != member || destination.docking_service?.sector != origin || !(site in destination.docking_service.berths) || origin.sites[destination.id] != destination || target.sites[destination.id])
				return FALSE
			if(moving_sites)
				moving_sites |= list(site, destination)
	if(moving_sites)
		for(var/datum/stationtrauma_overmap_site/space/docking_target/destination in moving_sites)
			if(length(destination.docking_service.berths - moving_sites))
				return FALSE
	return TRUE

/// Complete the initiator's current order against resident sectors after both have simulated up to departure.
/datum/controller/subsystem/overmap/proc/transfer_ships(datum/stationtrauma_overmap/space/leader, datum/stationtrauma_overmap_sector/space/target, revision)
	var/datum/stationtrauma_overmap_sector/space/origin = leader.sector
	if(QDELETED(origin) || QDELETED(target) || leader.jump_target != target || leader.jump_revision != revision)
		return FALSE
	origin.advance_to(world.time)
	if(QDELETED(target))
		return FALSE
	target.advance_to(world.time)
	if(QDELETED(leader) || QDELETED(origin) || QDELETED(target) || !leader.is_operational() || leader.sector != origin || leader.jump_revision != revision || leader.control_revision != revision)
		return FALSE
	var/list/assembly = leader.carrier_tree()
	var/list/moving_sites = list()
	if(!leader.can_jump(target.id, TRUE, assembly, moving_sites))
		return FALSE
	if(length(assembly) != length(leader.jump_members) || length(assembly - leader.jump_members))
		return FALSE
	var/list/arrival = target.arrival_point(origin) || list(target.entry_x, target.entry_y)
	var/obj/machinery/stationtrauma_bluespace_drive/drive = leader.jump_drive()
	var/list/departing_requests = list()
	for(var/datum/stationtrauma_overmap_site/space/docking_target/destination in moving_sites)
		departing_requests |= destination.docking_service.get_requests()
	for(var/datum/stationtrauma_overmap/space/member as anything in assembly)
		var/datum/overmap/docking_request/request = member.get_station_docking_request()
		if(request)
			departing_requests |= request
	publish_jump(origin, target, assembly, moving_sites, arrival)
	QDEL_LIST(departing_requests)
	target.wake_simulation()
	drive.spend_charge()
	leader.stop("Блюспейс-переход завершён: [target.name]")
	leader.trip_distance = leader.travelled = 0
	for(var/datum/stationtrauma_overmap/space/member as anything in assembly)
		member.clear_biosignature_course()
		member.clear_encounters(origin.contacts)
		for(var/obj/machinery/console as anything in member.vessel.overmap_consoles)
			console.update_static_data_for_all_viewers()
	leader.navigation_notice("Прибытие в систему: [target.name].")
	return TRUE

/// Publish the hulls, berth locations and charts together. No callbacks, physical relocation or conditional registration.
/datum/controller/subsystem/overmap/proc/publish_jump(datum/stationtrauma_overmap_sector/space/origin, datum/stationtrauma_overmap_sector/space/target, list/assembly, list/moving_sites, list/arrival)
	PRIVATE_PROC(TRUE)
	SHOULD_NOT_SLEEP(TRUE)
	for(var/datum/stationtrauma_overmap_site/space/site as anything in moving_sites)
		origin.sites -= site.id
		target.sites[site.id] = site
		site.pos_x = arrival[1]
		site.pos_y = arrival[2]
	for(var/datum/stationtrauma_overmap_site/space/docking_target/destination in moving_sites)
		destination.docking_service.sector = target
	for(var/datum/stationtrauma_overmap/space/member as anything in assembly)
		var/id = member.vessel.shuttle_id
		origin.ships -= id
		target.ships[id] = member
		member.sector = target
		member.sites = target.sites
		member.contacts = target.contacts
		target.bind_ship_chart(id, member, visiting = TRUE)
		member.motion.place(arrival[1], arrival[2], member.motion.course)
		member.encounter_x = arrival[1]
		member.encounter_y = arrival[2]
		var/datum/stationtrauma_overmap_site/space/destination = member.docked?.docking_target || member.docked
		member.selected_destination = destination?.id
		member.prepared_site = destination
		member.rescue_bearing = null
		member.observer.ship_observations.Cut()
		member.reset_radar_sector()
		member.observer.last_ping = null
		origin.purge_sensor_traces(id, member)
