/** A real standard berth carried by a separate native hull, with private flight levels for both ships. */
/datum/unit_test/overmap_carrier
	parent_type = /datum/unit_test/overmap_standard_dock
	standalone_fixture_berth = TRUE
	abstract_type = /datum/unit_test/overmap_carrier
	/// Carrier hull surrounding the inherited guest's destination.
	var/obj/docking_port/mobile/overmap_ship/unit_test_docking/host_ship
	/// Carrier navigation; processing is advanced explicitly by the test.
	var/datum/overmap/navigation/space/host_navigation
	/// Shared non-station sector, so carrier traffic cannot rely on the home-sector special case.
	var/datum/overmap/sector/space/carrier_sector
	/// Reusable empty level receiving the whole rotated assembly.
	var/static/datum/space_level/relocation_level
	/// Powered command console physically aboard the carrier.
	var/obj/machinery/computer/overmap_station_traffic/traffic
	/// Adjacent command operator using a real access card.
	var/mob/living/carbon/human/consistent/operator
	/// Item inserted after the genuine native preflight has yielded.
	var/obj/item/late_blocker

/datum/unit_test/overmap_carrier/New()
	..()
	if(!relocation_level)
		relocation_level = SSmapping.add_new_zlevel("Carrier relocation test", list(ZTRAIT_AWAY = TRUE))
	TEST_ASSERT(world.maxx >= 19 && world.maxy >= 19, "The carrier fixture needs room for a rotated fifteen-tile hull")
	prepare_vacuum(locate(3, 3, relocation_level.z_value), locate(19, 19, relocation_level.z_value), navigation.exterior)
	var/area/shuttle/overmap_ship/host_area = new /area/shuttle/overmap_ship/unit_test_docking
	allocated += host_area
	// The pad's vacuum belongs to the carrier; guest hull areas remain separate after arrival.
	for(var/turf/tile as anything in block(locate(bay.x, bay.y, bay.z), locate(bay.x + 9, bay.y + 14, bay.z)))
		tile.change_area(get_area(tile), host_area)
	host_ship = allocate(/obj/docking_port/mobile/overmap_ship/unit_test_docking, locate(bay.x + 9, bay.y, bay.z), list(host_area))
	host_ship.ship_class = "medium"
	host_ship.calculate_docking_port_information()
	host_ship.register()
	for(var/turf/tile as anything in host_ship.return_turfs())
		host_ship.underlying_areas_by_turf[tile] = navigation.exterior
	var/datum/overmap/ship/entity = allocate(/datum/overmap/ship, host_ship)
	entity.navigation = allocate(/datum/overmap/navigation/space, host_ship)
	host_navigation = entity.navigation
	host_navigation.exterior = navigation.exterior
	host_navigation.preparing = FALSE
	// Movement is the contract here; balanced vacuum prevents unrelated decompression from moving the actors.
	empty_hull_air(ship)
	empty_hull_air(host_ship)
	start_engine(ship, locate(ship.x + 3, ship.y + 8, ship.z))
	start_engine(host_ship, locate(bay.x + 9, bay.y + 11, bay.z))
	carrier_sector = navigation.sector
	carrier_sector.id = "unit_test_carrier_origin"
	carrier_sector.ready = TRUE
	navigation.sites.Cut()
	TEST_ASSERT(carrier_sector.register(host_ship.shuttle_id, host_navigation), "The carrier must register independently")
	bay.site_id = "unit_test_carrier_slot"
	bay.host_ship_id = host_ship.shuttle_id
	TEST_ASSERT(host_navigation.register_carrier_dock(bay), "The synthetic carrier must register its test berth")
	site = carrier_sector.sites[bay.site_id]
	TEST_ASSERT_NOTNULL(site, "The mapped host ID must publish the carrier's standard berth")
	TEST_ASSERT_EQUAL(bay.host, host_navigation, "The mapped slot must bind to the intended live carrier")
	TEST_ASSERT_EQUAL(site.host, host_navigation, "The hosted destination must retain its carrier")
	traffic = allocate(/obj/machinery/computer/overmap_station_traffic, locate(bay.x + 9, bay.y + 6, bay.z))
	operator = allocate(/mob/living/carbon/human/consistent, locate(bay.x + 9, bay.y + 7, bay.z))
	protect_vacuum_actor(operator)
	var/obj/item/clothing/under/color/grey/uniform = allocate(/obj/item/clothing/under/color/grey)
	TEST_ASSERT(operator.equip_to_slot_if_possible(uniform, ITEM_SLOT_ICLOTHING), "The carrier operator must wear a uniform for its ID slot")
	var/obj/item/card/id/advanced/command_card = allocate(/obj/item/card/id/advanced)
	command_card.set_access(list(ACCESS_COMMAND), FORCE_ADD_ALL)
	TEST_ASSERT(operator.equip_to_slot_if_possible(command_card, ITEM_SLOT_ID), "The carrier operator must wear command credentials through native takeoff")

/datum/unit_test/overmap_carrier/Destroy()
	QDEL_NULL(navigation)
	if(ship)
		qdel(ship, force = TRUE)
		ship = null
	QDEL_NULL(host_navigation)
	if(host_ship)
		qdel(host_ship, force = TRUE)
		host_ship = null
	QDEL_NULL(carrier_sector)
	traffic = null
	operator = null
	late_blocker = null
	return ..()

/** Fit an ordinary native engine instead of bypassing departure's propulsion checks. */
/datum/unit_test/overmap_carrier/proc/start_engine(obj/docking_port/mobile/overmap_ship/vessel, turf/tile)
	var/obj/machinery/power/shuttle_engine/engine = allocate(/obj/machinery/power/shuttle_engine, tile)
	engine.anchored = TRUE
	engine.engine_state = initial(engine.engine_state)
	engine.connect_to_shuttle(TRUE, vessel)
	TEST_ASSERT(vessel.get_navigation().set_engines_running(TRUE), "The real engine must enable the fixture's helm")

/** Remove the actual gas from both hulls so their open test decks cannot produce a decompression gust. */
/datum/unit_test/overmap_carrier/proc/empty_hull_air(obj/docking_port/mobile/overmap_ship/vessel)
	for(var/area/hull_area as anything in vessel.shuttle_areas)
		for(var/list/deck_turfs as anything in hull_area.get_zlevel_turf_lists())
			for(var/turf/open/floor/tile in deck_turfs)
				if(!vessel.contains_deck(tile.z))
					continue
				var/datum/gas_mixture/air = tile.return_air()
				var/datum/gas_mixture/removed = air.remove_ratio(1)
				qdel(removed)
				tile.air_update_turf(FALSE, FALSE)

/** Isolate vacuum exposure while retaining normal human interaction, access, collision and native movement. */
/datum/unit_test/overmap_carrier/proc/protect_vacuum_actor(mob/living/carbon/human/consistent/person)
	ADD_TRAIT(person, TRAIT_NOBREATH, TRAIT_SOURCE_UNIT_TESTS)
	ADD_TRAIT(person, TRAIT_RESISTLOWPRESSURE, TRAIT_SOURCE_UNIT_TESTS)
	ADD_TRAIT(person, TRAIT_RESISTCOLD, TRAIT_SOURCE_UNIT_TESTS)

/** Send a pilot request and approve it through the command console physically on the carrier. */
/datum/unit_test/overmap_carrier/proc/approve_guest(stale_token)
	TEST_ASSERT(navigation.select_site(site.docking_target.id), "A detected carrier berth must be selectable")
	TEST_ASSERT(navigation.request_station_docking(site.docking_target.id), "A pilot must be able to request the carrier berth")
	var/datum/overmap/docking_request/request = navigation.get_station_docking_request()
	TEST_ASSERT_NOTNULL(request, "The carrier's traffic service must own the pilot's request")
	// Standing crew recover from the ordinary native takeoff stun before operating the console again.
	var/deadline = world.time + 2 SECONDS
	UNTIL(!operator.IsParalyzed() || world.time >= deadline)
	TEST_ASSERT(traffic.can_operate(operator), "The powered carrier console must accept its recovered command operator")
	TEST_ASSERT_EQUAL(traffic.traffic_sector(), host_navigation.sector, "Carrier traffic must resolve its own live sector")
	if(!isnull(stale_token))
		TEST_ASSERT(!traffic.respond_to_request(operator, ship.shuttle_id, stale_token, TRUE, site.id), "A console action retained from the previous sector must not approve the new request")
		TEST_ASSERT(!request.assigned_berth() && !site.berth_reservation, "The stale response must leave the replacement request pending and its berth unreserved")
	TEST_ASSERT(traffic.respond_to_request(operator, ship.shuttle_id, request.token, TRUE, site.id), "The carrier's controller must approve its own berth")
	return navigation.has_station_clearance(site)

/** Let native index pairing determine the expected transformed coordinate, without assuming an anchor convention. */
/datum/unit_test/overmap_carrier/proc/project_assembly(obj/docking_port/stationary/target)
	var/list/source = host_ship.return_ordered_turfs(host_ship.x, host_ship.y, host_ship.z, host_ship.dir)
	var/list/destination = host_ship.return_ordered_turfs(target.x, target.y, target.z, target.dir)
	var/list/result = list()
	for(var/index in 1 to length(source))
		result[source[index]] = destination[index]
	return result

/** Move the empty flight marker so the real carrier return path performs a quarter-turn on a separate level. */
/datum/unit_test/overmap_carrier/proc/position_carrier_target()
	var/list/bounds = host_ship.return_coords(0, 0, EAST)
	var/target_x = 4 - min(bounds[1], bounds[3])
	var/target_y = 4 - min(bounds[2], bounds[4])
	host_navigation.flight_berth.forceMove(locate(target_x, target_y, relocation_level.z_value))
	host_navigation.flight_berth.setDir(EAST)
	return host_navigation.flight_berth

/** Introduce a collision after preflight so the final compound validation must veto the entire move. */
/datum/unit_test/overmap_carrier/proc/block_compound_target(turf/target)
	late_blocker = allocate(/obj/item, target)

/** Detection, command clearance and native transport preserve a moored guest through rotation and independent release. */
/datum/unit_test/overmap_carrier/round_trip/Run()
	TEST_ASSERT(!navigation.knows_site(site), "A mapped carrier ID must not reveal its berth before detection")
	TEST_ASSERT(!navigation.select_site(site.docking_target.id), "A forged unknown carrier destination must not be selectable")
	navigation.selected_site_id = site.docking_target.id
	TEST_ASSERT(!navigation.request_station_docking(site.docking_target.id), "A forged destination ID must not bypass carrier detection")
	navigation.selected_site_id = null
	carrier_sector.place_ship(host_navigation, 12, 16, host_navigation.motion.heading)
	var/obj/machinery/computer/overmap_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(navigation.scan_sector(), "The real active sensor must scan nearby registered hulls")
	TEST_ASSERT(navigation.knows_site(site), "A fresh carrier observation must reveal its hosted berth")
	var/list/observation = navigation.observer.ship_observations[host_ship.shuttle_id]
	TEST_ASSERT_NOTNULL(observation, "The active scan must record the host itself")
	carrier_sector.place_ship(host_navigation, host_navigation.motion.sector_x + 400, host_navigation.motion.sector_y, host_navigation.motion.heading)
	var/list/remembered_position = navigation.site_position(site)
	TEST_ASSERT_EQUAL(remembered_position[1], 12, "A hosted destination must use its last observed easting")
	TEST_ASSERT_EQUAL(remembered_position[2], 16, "A hosted destination must use its last observed northing")
	TEST_ASSERT_EQUAL(navigation.distance_to(site), 20, "Distance must not disclose unobserved live carrier movement")
	var/course_before = navigation.requested_heading
	TEST_ASSERT(navigation.select_site(site.docking_target.id), "A remembered live contact must remain selectable")
	TEST_ASSERT_EQUAL(navigation.requested_heading, course_before, "Selecting a destination must not turn the helm; only the autopilot or the pilot does")
	var/list/helm_data = helm.ui_data(null)
	TEST_ASSERT_EQUAL(helm_data["distance"], 20, "The pilot display must use the same sensor snapshot as course selection")
	var/turf/pre_request_position = get_turf(ship)
	TEST_ASSERT(approve_guest(), "A remembered contact must permit a request before reaching the carrier")
	TEST_ASSERT(!navigation.dock(instant = TRUE), "A near sensor snapshot must not permit native docking to the now distant live carrier")
	TEST_ASSERT_EQUAL(get_turf(ship), pre_request_position, "A live-range rejection must retain the guest's physical position")
	TEST_ASSERT_NULL(bay.active_berth, "A distant carrier must not allocate an arrival marker for the rejected approach")
	TEST_ASSERT(navigation.cancel_station_docking(), "The pilot must be able to cancel the unused distant-carrier approval")
	observation["seen"] = world.time - 2 MINUTES
	TEST_ASSERT(!navigation.knows_site(site), "A charted berth must become unavailable when its host observation expires")
	TEST_ASSERT(!navigation.request_station_docking(site.docking_target.id), "A still-selected expired contact must not accept a docking request")
	helm_data = helm.ui_data(null)
	TEST_ASSERT_NULL(helm_data["landing"], "An expired selection must hide its destination metadata")
	TEST_ASSERT_NULL(helm_data["eta"], "An expired selection must hide the destination ETA")
	TEST_ASSERT_EQUAL(helm_data["distance"], 0, "An expired selection must hide its destination distance")
	TEST_ASSERT_EQUAL(length(helm_data["routes"]), 0, "The pilot chart must hide the expired carrier berth")
	var/list/clearance_data = helm_data["station_docking"]
	TEST_ASSERT(!clearance_data["canRequest"] && !helm_data["can_dock"], "Expired controls must not permit requests or native docking")
	carrier_sector.place_ship(host_navigation, 12, host_navigation.motion.sector_y, host_navigation.motion.heading)
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest(), "A fresh observation and the carrier's command approval must authorize the guest")
	TEST_ASSERT(navigation.dock(instant = TRUE), "The approved guest must perform real native docking. Status: [navigation.status]")
	var/obj/docking_port/stationary/overmap_site/standard/berth = bay.active_berth
	TEST_ASSERT_NOTNULL(berth, "The carrier slot must retain the guest's native arrival berth")
	TEST_ASSERT_EQUAL(navigation.carrier_host(), host_navigation, "A moored guest must resolve its carrier")
	TEST_ASSERT_EQUAL(length(berth.gangways), 1, "The genuine arrival must deploy the aligned passage")
	var/datum/overmap/dock_gangway/gangway = berth.gangways[1]
	var/deadline = world.time + 5 SECONDS
	UNTIL(!gangway.busy || world.time >= deadline)
	TEST_ASSERT(!gangway.busy, "The fitted bridge must finish its arrival interlock before transport")
	var/turf/bridge = gangway.floors[1]
	var/obj/machinery/door/airlock/overmap_docking/wall/wall = gangway.wall
	var/mob/living/carbon/human/consistent/traveller = allocate(/mob/living/carbon/human/consistent, bridge)
	protect_vacuum_actor(traveller)
	var/obj/item/loose_item = allocate(/obj/item, bridge)
	var/obj/item/cabin_item = allocate(/obj/item, get_step(hatch, WEST))
	var/host_area_count = length(host_ship.shuttle_areas)
	var/guest_area_count = length(ship.shuttle_areas)
	carrier_sector.place_ship(host_navigation, 32, 24, host_navigation.motion.heading)
	TEST_ASSERT(navigation.motion.sector_x == 32 && navigation.motion.sector_y == 24 && site.sector_x == 32 && site.sector_y == 24, "Moving the carrier must immediately place both the moored guest and its berth.")
	carrier_sector.set_ship_velocity(host_navigation, 3, 4)
	TEST_ASSERT(navigation.motion.velocity_x == 3 && navigation.motion.velocity_y == 4 && navigation.motion.speed == 5, "A carrier impulse must reach the guest before another sector tick.")
	navigation.stop()
	TEST_ASSERT_EQUAL(navigation.motion.speed, 5, "Stopping a moored guest's helm must preserve the carrier's velocity.")
	host_navigation.helm_engaged = TRUE
	host_navigation.throttle = 50
	var/previous_x = host_navigation.motion.sector_x
	carrier_sector.advance_to(world.time + 1 SECONDS)
	TEST_ASSERT_NOTEQUAL(host_navigation.motion.sector_x, previous_x, "The host must actually advance through virtual space")
	TEST_ASSERT_EQUAL(navigation.motion.sector_x, host_navigation.motion.sector_x, "A moored guest must follow virtual carrier movement")
	TEST_ASSERT_EQUAL(navigation.motion.sector_y, host_navigation.motion.sector_y, "The guest must inherit the carrier's virtual northing")
	TEST_ASSERT_EQUAL(site.sector_x, host_navigation.motion.sector_x, "The berth must follow its moving carrier on the chart")
	host_navigation.stop()
	var/obj/docking_port/stationary/target = position_carrier_target()
	var/list/projected = project_assembly(target)
	var/turf/old_host = get_turf(host_ship)
	var/turf/old_ship = get_turf(ship)
	var/turf/old_hatch = get_turf(hatch)
	var/turf/old_wall = get_turf(wall)
	var/turf/old_slot = get_turf(bay)
	var/turf/old_cabin = get_turf(cabin_item)
	host_ship.preflight_action = CALLBACK(src, PROC_REF(block_compound_target), projected[old_hatch])
	TEST_ASSERT(!host_navigation.relocate(target), "A late blocker under a carried child must cancel the whole native assembly")
	TEST_ASSERT_NOTNULL(late_blocker, "The obstruction must be inserted during genuine native preflight")
	TEST_ASSERT_EQUAL(get_turf(host_ship), old_host, "A rejected carrier move must leave the host in place")
	TEST_ASSERT_EQUAL(get_turf(ship), old_ship, "A rejected carrier move must leave the child in place")
	TEST_ASSERT_EQUAL(get_turf(bay), old_slot, "A rejected carrier move must retain the mapped slot")
	TEST_ASSERT_EQUAL(get_turf(traveller), bridge, "A rejected carrier move must retain bridge occupants")
	TEST_ASSERT(!gangway.breached && !isspaceturf(bridge), "Aborting must preserve the connected passage")
	TEST_ASSERT(!host_navigation.relocating && !navigation.relocating, "A failed compound move must release every relocation lock")
	QDEL_NULL(late_blocker)
	TEST_ASSERT(host_navigation.relocate(target), "The whole native assembly must relocate once the target is clear. Status: [host_navigation.status]")
	TEST_ASSERT_EQUAL(get_turf(host_ship), projected[old_host], "The host must reach its projected native coordinate")
	TEST_ASSERT_EQUAL(get_turf(ship), projected[old_ship], "The carried child's marker must move with its hull")
	TEST_ASSERT_EQUAL(get_turf(hatch), projected[old_hatch], "The carried child's hatch must reach its projected coordinate")
	TEST_ASSERT_EQUAL(get_turf(wall), projected[old_wall], "The carrier's docking wall must move with the assembly")
	TEST_ASSERT_EQUAL(get_turf(bay), projected[old_slot], "The mapped slot must move with its carrier")
	TEST_ASSERT_EQUAL(get_turf(berth), projected[old_ship], "The guest's technical native berth must follow the carried hull")
	TEST_ASSERT_EQUAL(ship.dir, EAST, "The native child marker must inherit the carrier's quarter-turn")
	TEST_ASSERT_EQUAL(bay.dir, EAST, "The carried standard marker must inherit the quarter-turn")
	TEST_ASSERT_EQUAL(hatch.dir, SOUTH, "The east-facing hatch must rotate south with the assembly")
	TEST_ASSERT_EQUAL(get_turf(traveller), projected[bridge], "A person standing on the bridge must travel with the carrier")
	TEST_ASSERT_EQUAL(get_turf(loose_item), projected[bridge], "A loose bridge item must travel with the carrier")
	TEST_ASSERT_EQUAL(get_turf(cabin_item), projected[old_cabin], "Contents of the child's separate area must travel with its hull")
	TEST_ASSERT(!gangway.breached && !isspaceturf(get_turf(traveller)), "Carrying must retain the connected bridge instead of folding it")
	TEST_ASSERT_EQUAL(length(host_ship.shuttle_areas), host_area_count, "Transport must not permanently merge the child's areas into the host")
	TEST_ASSERT_EQUAL(length(ship.shuttle_areas), guest_area_count, "Transport must preserve the child's own area registry")
	TEST_ASSERT_EQUAL(SSshuttle.get_containing_shuttle(cabin_item), ship, "Equipment in the child must still resolve the child after compound movement")
	var/turf/carried_bridge = get_turf(traveller)
	var/turf/host_position = get_turf(host_ship)
	TEST_ASSERT(!gangway.tile_obstruction(get_turf(hatch), hatch, closing = TRUE) && !gangway.tile_obstruction(get_turf(wall), wall, closing = TRUE), "Native transport must leave both endpoint doorways clear before normal closure")
	TEST_ASSERT(navigation.depart(instant = TRUE), "A carried guest must still depart through the normal native path. Status: [navigation.status]")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Departure must return the child to its independent flight berth")
	TEST_ASSERT_EQUAL(get_turf(host_ship), host_position, "The guest's departure must leave its carrier in place")
	TEST_ASSERT_EQUAL(get_turf(traveller), carried_bridge, "Normal retraction must leave the bridge traveller at the same coordinates")
	TEST_ASSERT_EQUAL(get_turf(loose_item), carried_bridge, "Normal retraction must leave the loose bridge item at the same coordinates")
	TEST_ASSERT(isspaceturf(carried_bridge), "The departed guest's bridge must retract to vacuum")
	TEST_ASSERT_NULL(navigation.carrier_host(), "An independently departed child must release its carrier relation")
	// Recover the EVA occupants after checking their unchanged coordinates, freeing the vacuum approach for the return.
	traveller.forceMove(get_turf(operator))
	loose_item.forceMove(get_turf(operator))
	navigation.stop()
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest(), "The departed guest must request a fresh approval from the relocated carrier")
	TEST_ASSERT(navigation.dock(instant = TRUE), "The child must be able to dock again at the rotated carrier berth. Status: [navigation.status]")
	TEST_ASSERT_EQUAL(navigation.carrier_host(), host_navigation, "Returning must restore the real carrier relation")
	TEST_ASSERT_EQUAL(ship.get_docked(), bay.active_berth, "Returning must use the relocated native berth")

/** A carrier's command console cannot enumerate or approve a foreign berth in the same star system. */
/datum/unit_test/overmap_carrier/traffic_scope
	/// Independent fixed berth, explicitly force-deleted like the fixture's other native ports.
	var/obj/docking_port/stationary/overmap_berth/foreign_berth

/datum/unit_test/overmap_carrier/traffic_scope/Destroy()
	if(foreign_berth)
		qdel(foreign_berth, force = TRUE)
		foreign_berth = null
	return ..()

/datum/unit_test/overmap_carrier/traffic_scope/Run()
	monitor_dispatch(traffic)
	foreign_berth = allocate(/obj/docking_port/stationary/overmap_berth, locate(4, 4, relocation_level.z_value))
	foreign_berth.width = ship.width
	foreign_berth.height = ship.height
	var/datum/overmap/site/space/foreign_site = allocate(/datum/overmap/site/space)
	foreign_site.id = "unit_test_foreign_carrier_berth"
	foreign_site.name = "Foreign berth"
	foreign_site.physical_docking = TRUE
	foreign_site.berth = foreign_berth
	foreign_site.discovered = TRUE
	carrier_sector.sites[foreign_site.id] = foreign_site
	carrier_sector.register_docking_berth(foreign_site, "traffic:foreign", "Foreign installation")
	TEST_ASSERT(navigation.select_site(foreign_site.docking_target.id), "The independent foreign berth must be selectable for this scope check")
	TEST_ASSERT(navigation.request_station_docking(foreign_site.docking_target.id), "The pilot must submit a genuine request for the foreign berth")
	TEST_ASSERT_EQUAL(dispatch_announcements, 0, "The carrier's dispatcher must stay silent for a request addressed to the other installation")
	var/datum/overmap/docking_request/request = navigation.get_station_docking_request()
	TEST_ASSERT_NOTNULL(request, "The foreign request must exist in the same live sector")
	var/list/data = traffic.ui_data(operator)
	TEST_ASSERT_EQUAL(length(data["docks"]), 1, "The carrier console must list only its own berth")
	TEST_ASSERT_EQUAL(length(data["requests"]), 0, "The carrier console must hide requests addressed to foreign berths")
	TEST_ASSERT(!traffic.respond_to_request(operator, ship.shuttle_id, request.token, TRUE, site.id), "A forged console response must not approve a foreign berth")
	TEST_ASSERT_NULL(foreign_site.berth_reservation, "A rejected foreign response must not reserve that berth")
	TEST_ASSERT(navigation.cancel_station_docking(), "The unrelated pilot request must remain independently cancellable")

	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(navigation.select_site(site.docking_target.id), "The pilot can select the detected carrier")
	TEST_ASSERT(navigation.request_station_docking(site.docking_target.id), "The carrier console must receive a request for its own target")
	TEST_ASSERT_EQUAL(dispatch_announcements, 1, "The carrier's dispatcher must announce its own request while away from station levels")
	request = navigation.get_station_docking_request()
	TEST_ASSERT(!traffic.respond_to_request(operator, ship.shuttle_id, request.token, TRUE, foreign_site.id), "The carrier dispatcher must not assign a foreign berth to its own request")
	TEST_ASSERT(!request.assigned_berth() && !site.berth_reservation && !foreign_site.berth_reservation, "The rejected assignment must leave the request and both berths untouched")
	var/datum/overmap/docking_service/foreign_service = foreign_site.docking_target.docking_service
	carrier_sector.unregister_docking_berth(foreign_site)
	TEST_ASSERT(QDELETED(foreign_service), "Removing a receiver's last berth must retire its service")
	TEST_ASSERT_EQUAL(site.docking_target.docking_service.get_request(ship.shuttle_id), request, "The carrier's pending request must outlive removal of an independent receiver")

/** A charged native drive transfers the carrier's moored tree and its destination to the next real sector registry. */
/datum/unit_test/overmap_carrier/sector_transfer
	/// Temporary destination registry, removed from the subsystem before fixture teardown.
	var/datum/overmap/sector/space/destination_sector

/datum/unit_test/overmap_carrier/sector_transfer/Destroy()
	SSovermap.unregister_sector(carrier_sector)
	SSovermap.unregister_sector(destination_sector)
	destination_sector = null
	return ..()

/datum/unit_test/overmap_carrier/sector_transfer/Run()
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest(), "The transfer fixture must grant the first real docking request")
	var/datum/overmap/docking_request/origin_request = navigation.get_station_docking_request()
	var/origin_token = origin_request.token
	var/datum/overmap/site/space/docking_target/origin_target = site.docking_target
	var/datum/overmap/docking_service/host_service = origin_target.docking_service
	TEST_ASSERT(navigation.dock(instant = TRUE), "The transfer fixture must start with a genuinely moored guest")
	var/deadline = world.time + 5 SECONDS
	UNTIL(!host_navigation.carrier_busy() || world.time >= deadline)
	TEST_ASSERT(!host_navigation.carrier_busy(), "A fully moored guest must leave its carrier ready to fly")
	destination_sector = allocate(/datum/overmap/sector/space)
	destination_sector.id = "unit_test_carrier_destination"
	destination_sector.ready = TRUE
	destination_sector.entry_x = 870
	destination_sector.entry_y = 420
	SSovermap.register_sector(carrier_sector)
	SSovermap.register_sector(destination_sector)
	carrier_sector.jump_routes = list(destination_sector.id)
	var/obj/machinery/overmap_bluespace_drive/drive = allocate(/obj/machinery/overmap_bluespace_drive, locate(host_ship.x, host_ship.y + 2, host_ship.z))
	drive.charges = 1
	drive.connect_to_shuttle(TRUE, host_ship)
	var/turf/physical_host = get_turf(host_ship)
	var/turf/physical_guest = get_turf(ship)
	var/turf/physical_slot = get_turf(bay)
	var/datum/overmap/navigation/space/radar_test_target/witness = allocate(__IMPLIED_TYPE__)
	TEST_ASSERT(carrier_sector.register("jump-observer", witness), "A local observer should register in the departure sector")
	carrier_sector.place_ship(witness, host_navigation.motion.sector_x, host_navigation.motion.sector_y, witness.motion.heading)
	var/datum/overmap/observer/observer = witness.observer
	observer.observe_ships(host_navigation.sensor_range, passive = TRUE)
	TEST_ASSERT(observer.ship_observations[host_ship.shuttle_id] && observer.ship_observations[ship.shuttle_id], "The observer must see both hulls before the jump")
	TEST_ASSERT(host_navigation.request_jump(destination_sector.id), "A carrier with a fully moored child and a charged native drive must begin its normal jump")
	TEST_ASSERT(!length(observer.ship_observations), "Jump warmup must withdraw both the carrier's and guest's echoes")
	observer.observe_ships(host_navigation.sensor_range, passive = TRUE)
	TEST_ASSERT(!length(observer.ship_observations), "A new sweep in the origin must not reacquire a jumping hull or its guest")
	var/obj/machinery/computer/overmap_navigation/guest_helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	guest_helm.connect_to_shuttle(FALSE, ship)
	var/list/guest_data = guest_helm.ui_data()
	TEST_ASSERT(guest_data["jumping"] && guest_data["jump_eta"] > 0 && !isnull(guest_data["jump_progress"]), "A moored helm must show the carrier's live jump timer")
	TEST_ASSERT(!guest_data["can_cancel_jump"] && !guest_helm.navigation_command("stop"), "A guest must not cancel the carrier's jump")
	var/obj/machinery/computer/overmap_bluespace/guest_terminal = allocate(__IMPLIED_TYPE__, get_turf(ship))
	var/list/terminal_data = guest_terminal.ui_data()
	TEST_ASSERT_EQUAL(terminal_data["target"], destination_sector.id, "The guest's bluespace terminal must follow its carrier's destination")
	TEST_ASSERT(!isnull(terminal_data["progress"]) && terminal_data["jump_eta"] > 0 && !terminal_data["can_cancel"], "The guest's terminal must report time and progress without granting drive control")
	var/datum/overmap/operation/jump/original = host_navigation.jump
	TEST_ASSERT_EQUAL(navigation.current_jump(), original, "The moored guest must observe the exact carrier operation.")
	TEST_ASSERT(original.set_phase(HYPERSPACE_LAUNCH), "The current operation must start its native launch effects.")
	terminal_data = guest_terminal.ui_data()
	TEST_ASSERT(terminal_data["jump_status"] == host_navigation.status && terminal_data["jump_status"] != guest_data["status"], "The guest must see the drive change from warmup to flight")
	var/datum/callback/stale_effect = CALLBACK(original, TYPE_PROC_REF(/datum/overmap/operation/jump, set_phase), HYPERSPACE_END)
	var/datum/callback/stale_completion = CALLBACK(original, TYPE_PROC_REF(/datum/overmap/operation/jump, finish))
	host_navigation.request_brake()
	TEST_ASSERT(!host_navigation.jump && !navigation.current_jump(), "Cancelling at the carrier must end the guest's warmup")
	TEST_ASSERT_EQUAL(drive.charges, 1, "Cancellation must leave the charge in the physical drive")
	TEST_ASSERT(host_navigation.request_jump(destination_sector.id), "The same destination must be selectable after cancellation")
	var/datum/overmap/operation/jump/replacement = host_navigation.jump
	var/next_timer = replacement.completion_timer
	TEST_ASSERT(!stale_effect.Invoke() && !stale_completion.Invoke(), "Callbacks from the cancelled jump cannot change a new order to the same destination.")
	TEST_ASSERT(host_navigation.jump == replacement && replacement.completion_timer == next_timer && host_navigation.preparing && navigation.current_jump()?.phase == HYPERSPACE_WARMUP, "The replacement keeps its own timer, phase and passengers after the stale callbacks.")

	// Another registration claims just the child's ID while the drive is warming up.
	var/list/guest_chart = navigation.discovered_sites
	guest_chart |= "departure discovery"
	destination_sector.pending_ship_levels[ship.shuttle_id] = list(relocation_level.z_value)
	TEST_ASSERT(!replacement.finish(), "A late reservation for the guest must reject the entire assembly")
	TEST_ASSERT_EQUAL(carrier_sector.get_ship(host_ship.shuttle_id), host_ship.overmap_ship, "Rejected transfer must retain the origin carrier")
	TEST_ASSERT_EQUAL(carrier_sector.get_ship(ship.shuttle_id), ship.overmap_ship, "Rejected transfer must retain the origin guest")
	TEST_ASSERT(carrier_sector.sites[site.id] == site && carrier_sector.sites[origin_target.id] == origin_target && site.berth_reservation?.ship == navigation, "Rejected transfer must retain the origin bay, destination and mooring")
	TEST_ASSERT(!destination_sector.ship_count() && !length(destination_sector.sites) && !length(destination_sector.ship_charts), "A rejected assembly must not create even a transient destination chart")
	TEST_ASSERT(navigation.discovered_sites == guest_chart && drive.charges == 1, "The rejected guest must keep its discoveries and the drive its charge")
	destination_sector.pending_ship_levels -= ship.shuttle_id
	var/datum/overmap/sector/space/retired = allocate(__IMPLIED_TYPE__)
	retired.id = "unit_test_retired_jump_destination"
	retired.ready = TRUE
	TEST_ASSERT(SSovermap.register_sector(retired), "Register a temporary jump destination.")
	carrier_sector.jump_routes += retired.id
	TEST_ASSERT(host_navigation.request_jump(retired.id), "Start the genuine timer before the destination is withdrawn.")
	qdel(retired)
	TEST_ASSERT(!host_navigation.jump && !navigation.current_jump() && !host_navigation.preparing, "Deleting the destination must release the fleet and its timers.")
	TEST_ASSERT_EQUAL(drive.charges, 1, "The drive keeps its charge when the selected system disappears.")
	var/list/remembered_chart = list("destination discovery")
	destination_sector.ship_charts[ship.shuttle_id] = list(remembered_chart, list(), list())
	TEST_ASSERT(host_navigation.request_jump(destination_sector.id), "Releasing the conflicting reservation must allow a complete retry")
	var/obj/machinery/computer/overmap_navigation/host_helm = allocate(__IMPLIED_TYPE__, get_turf(host_ship))
	host_helm.connect_to_shuttle(FALSE, host_ship)
	// Both chart sessions are opening when the transfer broadcasts its sector change.
	var/datum/tgui/overmap_chart/host_chart_window = allocate(__IMPLIED_TYPE__, operator, host_helm, "SpaceNavigation")
	var/datum/tgui/overmap_chart/guest_chart_window = allocate(__IMPLIED_TYPE__, operator, guest_helm, "SpaceNavigation")
	LAZYADD(host_helm.open_uis, host_chart_window)
	LAZYADD(guest_helm.open_uis, guest_chart_window)
	// The four-minute timer is unchanged; invoke its real validated completion without delaying the regression suite.
	TEST_ASSERT(host_navigation.jump.finish(), "The genuine jump completion must transfer the moored assembly")
	TEST_ASSERT_NULL(host_navigation.jump, "Completed transfer must cancel the owned jump state")
	TEST_ASSERT_EQUAL(host_navigation.sector, destination_sector, "The carrier must enter the destination's actual registry")
	TEST_ASSERT_EQUAL(navigation.sector, destination_sector, "The moored guest must enter the same destination registry")
	TEST_ASSERT_NULL(carrier_sector.get_ship_navigation(host_ship.shuttle_id), "The old sector must release the carrier")
	TEST_ASSERT_NULL(carrier_sector.get_ship_navigation(ship.shuttle_id), "The old sector must release the carried child")
	TEST_ASSERT_NULL(carrier_sector.sites[site.id], "The old chart must release the moving berth")
	TEST_ASSERT_EQUAL(destination_sector.sites[site.id], site, "The carried berth must retain its identity in the new sector")
	TEST_ASSERT_NULL(carrier_sector.sites[origin_target.id], "The old chart must release the carrier destination")
	TEST_ASSERT_EQUAL(destination_sector.sites[origin_target.id], origin_target, "The carrier destination must transfer with its berths")
	TEST_ASSERT_EQUAL(site.docking_target, origin_target, "The carried berth must remain attached to the same carrier destination")
	TEST_ASSERT(host_service == traffic.traffic_service() && host_service.sector == destination_sector, "The physical console must retain its exact traffic service across the jump")
	TEST_ASSERT_EQUAL(destination_sector.get_ship_navigation(ship.shuttle_id), navigation, "The child's independent registration must survive transfer")
	TEST_ASSERT_EQUAL(site.berth_reservation?.ship, navigation, "A sector transfer must retain physical berth occupancy")
	TEST_ASSERT_EQUAL(get_turf(host_ship), physical_host, "A virtual sector jump must leave the host's physical hull in place")
	TEST_ASSERT_EQUAL(get_turf(ship), physical_guest, "A virtual sector jump must preserve the carried child's physical hull")
	TEST_ASSERT_EQUAL(get_turf(bay), physical_slot, "A virtual sector jump must preserve the native berth")
	TEST_ASSERT_EQUAL(navigation.motion.sector_x, destination_sector.entry_x, "The carried child must inherit the arrival easting")
	TEST_ASSERT_EQUAL(navigation.motion.sector_y, destination_sector.entry_y, "The carried child must inherit the arrival northing")
	TEST_ASSERT_EQUAL(drive.charges, 0, "One compound jump must spend one carrier drive charge")
	TEST_ASSERT(navigation.discovered_sites == remembered_chart && !("departure discovery" in navigation.discovered_sites), "A returning guest must restore only its private destination chart")
	TEST_ASSERT_EQUAL(carrier_sector.ship_charts[ship.shuttle_id][1], guest_chart, "The origin sector must retain the guest's discoveries for its next visit")
	TEST_ASSERT(!("destination discovery" in host_navigation.discovered_sites), "The carrier must not inherit the guest's discoveries")
	TEST_ASSERT(host_chart_window.chart_refresh_pending && guest_chart_window.chart_refresh_pending, "Both opening chart windows must retain a full refresh through the ready handshake")
	var/list/guest_static = guest_helm.ui_static_data()
	var/list/host_static = host_helm.ui_static_data()
	TEST_ASSERT(guest_static["sector"] == destination_sector.id && host_static["sector"] == destination_sector.id, "Both consoles must now supply static geography for the destination")
	LAZYREMOVE(host_helm.open_uis, host_chart_window)
	LAZYREMOVE(guest_helm.open_uis, guest_chart_window)
	TEST_ASSERT_EQUAL(traffic.traffic_sector(), destination_sector, "The same physical traffic console must follow its carrier's new sector")
	TEST_ASSERT(navigation.depart(instant = TRUE), "The carried child must still be able to depart after the sector transfer")
	navigation.stop()
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest(origin_token) && navigation.dock(instant = TRUE), "The child must be able to request and physically return in the new sector")

/** Remove a real carrier owner while preserving the guest's occupied native berth for either cleanup path. */
/datum/unit_test/overmap_carrier/proc/orphan_guest()
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest() && navigation.dock(instant = TRUE), "The orphan fixture must start with a genuinely moored guest")
	var/obj/docking_port/stationary/overmap_site/standard/berth = bay.active_berth
	var/datum/overmap/dock_gangway/gangway = berth.gangways[1]
	var/deadline = world.time + 5 SECONDS
	UNTIL(!gangway.busy || world.time >= deadline)
	TEST_ASSERT(!gangway.busy, "The arrival interlock must finish before owner deletion")
	QDEL_NULL(host_navigation)
	TEST_ASSERT(site.failed && !site.host, "A deleted owner must withdraw and invalidate its published destination")
	TEST_ASSERT_EQUAL(navigation.docked, site, "Owner deletion must retain the guest's physical mooring state")
	TEST_ASSERT_EQUAL(bay.active_berth, berth, "Owner deletion must preserve the occupied technical berth")
	TEST_ASSERT(!gangway.breached, "Deleting navigation alone must not tear down a physically intact bridge")
	return berth

/** An invalidated orphan destination still permits its physically moored guest to depart safely. */
/datum/unit_test/overmap_carrier/owner_deleted_departure/Run()
	var/obj/docking_port/stationary/overmap_site/standard/berth = orphan_guest()
	TEST_ASSERT_NOTNULL(berth, "The orphan departure needs its retained native berth")
	var/turf/host_position = get_turf(host_ship)
	TEST_ASSERT(navigation.depart(instant = TRUE), "A failed orphan destination must still allow independent native departure. Status: [navigation.status]")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "The orphaned guest must return to its own flight berth")
	TEST_ASSERT_EQUAL(get_turf(host_ship), host_position, "An orphan departure must leave the carrier hull untouched")
	TEST_ASSERT_NULL(bay.active_berth, "An orphan departure must release the technical berth")
	TEST_ASSERT(QDELETED(berth), "The unused orphan arrival marker must be deleted")

/** Deleting the remaining guest navigator releases an orphan technical berth and both endpoint links. */
/datum/unit_test/overmap_carrier/owner_deleted_guest_cleanup/Run()
	var/obj/docking_port/stationary/overmap_site/standard/berth = orphan_guest()
	TEST_ASSERT_NOTNULL(berth, "The orphan cleanup needs its retained native berth")
	var/datum/overmap/dock_gangway/gangway = berth.gangways[1]
	var/obj/machinery/door/airlock/overmap_docking/wall/wall = gangway.wall
	var/turf/bridge = gangway.floors[1]
	QDEL_NULL(navigation)
	TEST_ASSERT_NULL(bay.active_berth, "Deleting the orphan guest navigator must release its technical berth")
	TEST_ASSERT(QDELETED(berth) && QDELETED(gangway), "Orphan cleanup must delete the owned berth and passage datums")
	TEST_ASSERT_NULL(hatch.gangway, "Orphan cleanup must unlink the surviving ship endpoint")
	TEST_ASSERT_NULL(wall.gangway, "Orphan cleanup must unlink the surviving wall endpoint")
	TEST_ASSERT(isspaceturf(bridge), "Orphan cleanup must restore the temporary bridge to vacuum")

/** An outer berth's reserved passage must not intersect a child's real projected hull in the carrier assembly. */
/datum/unit_test/overmap_carrier/blocked_receiving_route
	/// Real compound movement admission, explicitly finished even if an assertion fails.
	var/datum/overmap/carrier_movement/compound
	/// Receiving slot supplies the actual destination bounds for the compound validator.
	var/obj/docking_port/stationary/overmap_berth/standard/receiving_slot
	/// Receiving native anchor owns the route supplied to the production validator.
	var/obj/docking_port/stationary/overmap_site/standard/receiving_berth

/datum/unit_test/overmap_carrier/blocked_receiving_route/Destroy()
	QDEL_NULL(compound)
	if(receiving_berth)
		qdel(receiving_berth, force = TRUE)
		receiving_berth = null
	if(receiving_slot)
		qdel(receiving_slot, force = TRUE)
		receiving_slot = null
	return ..()

/datum/unit_test/overmap_carrier/blocked_receiving_route/Run()
	navigation.observer.observe_ships(navigation.sensor_range)
	TEST_ASSERT(approve_guest() && navigation.dock(instant = TRUE), "The receiving-route fixture must start with a genuinely moored guest")
	var/datum/overmap/dock_gangway/gangway = hatch.gangway
	var/deadline = world.time + 5 SECONDS
	UNTIL(!gangway.busy || world.time >= deadline)
	TEST_ASSERT(!gangway.busy, "The guest's actual passage must finish its arrival before compound admission")
	var/obj/docking_port/stationary/target = position_carrier_target()
	receiving_slot = allocate(/obj/docking_port/stationary/overmap_berth/standard_m, locate(1, 1, target.z))
	receiving_berth = allocate(/obj/docking_port/stationary/overmap_site/standard, get_turf(target))
	receiving_berth.setDir(target.dir)
	receiving_berth.slot = receiving_slot
	var/datum/overmap/dock_route/route = new
	receiving_berth.routes += route
	compound = new(host_navigation, receiving_berth)
	TEST_ASSERT(compound.lock_members(), "The production movement context must lock the real carrier and moored child")
	route.path = list(compound.project(get_turf(hatch)))
	TEST_ASSERT(!compound.build(), "An outer reserved passage crossing the carried child's projected hatch must reject the compound approach")
	TEST_ASSERT_EQUAL(compound.owners[get_turf(hatch)], navigation, "The intersected cell must belong to the real child rather than the carrier's own hull")
	route.path = list(locate(3, 3, target.z))
	TEST_ASSERT(compound.validate(), "The identical assembly and receiving bounds must be admitted when only the route intersection is removed")
	compound.finish()
