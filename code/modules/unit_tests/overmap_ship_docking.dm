/** Two real hulls, airlocks and sector registrations on existing levels for voluntary docking regressions. */
/datum/unit_test/overmap_docking/ship_pair
	abstract_type = /datum/unit_test/overmap_docking/ship_pair
	/// Peer hull on the existing unit-test level.
	var/obj/docking_port/mobile/stationtrauma_space/unit_test_docking/host_ship
	/// Navigation of the peer hull; fast processing stays disabled in this fixture.
	var/datum/stationtrauma_overmap/space/host_navigation
	/// Shared real sector registry used by the voluntary docking checks.
	var/datum/stationtrauma_overmap_sector/space/ship_sector
	/// Borrowed turf -> original type, baseturfs, area, flags and space destinations.
	var/list/borrowed_turfs = list()

/datum/unit_test/overmap_docking/ship_pair/Destroy()
	UnregisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	// Delete navigation first so teardown cannot start another asynchronous hull return.
	qdel(navigation)
	qdel(ship, force = TRUE)
	qdel(host_navigation)
	qdel(host_ship, force = TRUE)
	qdel(ship_sector)
	host_navigation = null
	host_ship = null
	ship_sector = null
	for(var/turf/tile as anything in borrowed_turfs)
		var/list/original = borrowed_turfs[tile]
		tile = tile.ChangeTurf(original[1], original[2])
		tile.change_area(get_area(tile), original[3])
		tile.turf_flags = original[4]
		if(isopenturf(tile))
			var/turf/open/open_tile = tile
			open_tile.destination_x = original[5]
			open_tile.destination_y = original[6]
			open_tile.destination_z = original[7]
	borrowed_turfs.Cut()
	return ..()

/datum/unit_test/overmap_docking/ship_pair/New()
	..()
	var/host_z = run_loc_floor_bottom_left.z
	TEST_ASSERT_NOTEQUAL(ship.z, host_z, "The two hulls must start on separate physical levels")
	var/host_x = run_loc_floor_bottom_left.x + 12
	var/host_y = run_loc_floor_bottom_left.y + 12
	var/area/space/stationtrauma_space_home/host_exterior = new /area/space/stationtrauma_space_home/unit_test_docking
	var/area/shuttle/stationtrauma_space/host_area = new /area/shuttle/stationtrauma_space/unit_test_docking
	allocated += host_exterior
	allocated += host_area
	// This patch lies outside the unit-test room, on its already allocated level.
	for(var/turf/tile as anything in block(locate(host_x - 4, host_y - 4, host_z), locate(host_x + 5, host_y + 6, host_z)))
		var/turf/open/open_tile = isopenturf(tile) ? tile : null
		borrowed_turfs[tile] = list(tile.type, islist(tile.baseturfs) ? tile.baseturfs.Copy() : tile.baseturfs, get_area(tile), tile.turf_flags, open_tile?.destination_x, open_tile?.destination_y, open_tile?.destination_z)
		tile = tile.ChangeTurf(/turf/open/space)
		tile.change_area(get_area(tile), host_exterior)
		open_tile = tile
		open_tile.destination_x = 0
		open_tile.destination_y = 0
		open_tile.destination_z = 0
	for(var/turf/tile as anything in block(locate(host_x, host_y, host_z), locate(host_x + 1, host_y + 2, host_z)))
		tile = tile.ChangeTurf(/turf/open/floor/plating)
		tile.change_area(get_area(tile), host_area)
	host_ship = allocate(/obj/docking_port/mobile/stationtrauma_space/unit_test_docking, locate(host_x, host_y, host_z), list(host_area))
	host_ship.register()
	for(var/turf/tile as anything in host_ship.return_turfs())
		host_ship.underlying_areas_by_turf[tile] = host_exterior
	var/datum/overmap/ship/entity = allocate(/datum/overmap/ship, host_ship)
	entity.navigation = allocate(/datum/stationtrauma_overmap/space, host_ship)
	host_navigation = entity.navigation
	host_navigation.exterior = host_exterior
	host_navigation.preparing = FALSE
	// Opposing outer airlocks give the real placement search a flush pairing.
	allocate(/obj/machinery/door/airlock, locate(ship.x + 1, ship.y + 1, ship.z))
	allocate(/obj/machinery/door/airlock, locate(host_x, host_y + 1, host_z))
	navigation.sites.Cut()
	navigation.selected_destination = null
	navigation.prepared_site = null
	ship_sector = allocate(/datum/stationtrauma_overmap_sector/space)
	TEST_ASSERT(ship_sector.register(ship.shuttle_id, navigation), "The guest must join the real sector registry")
	TEST_ASSERT(ship_sector.register(host_ship.shuttle_id, host_navigation), "The host must join the same sector registry")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The guest's real engine must start before docking")
	TEST_ASSERT(navigation.can_join_ship(host_navigation), "The real voluntary docking checks must accept the two free hulls")

/// Two real pilots compete for one berth. Deleting it during preflight must preserve the other pilot's grant.
/datum/unit_test/overmap_docking/berth_contention
	parent_type = /datum/unit_test/overmap_docking/ship_pair
	var/obj/docking_port/stationary/stationtrauma_space_station/other_port

/datum/unit_test/overmap_docking/berth_contention/Destroy()
	if(other_port)
		qdel(other_port, force = TRUE)
		other_port = null
	return ..()

/datum/unit_test/overmap_docking/berth_contention/Run()
	var/target_id = "traffic:two_berths"
	ship_sector.sites[site.id] = site
	TEST_ASSERT(ship_sector.register_docking_berth(site, target_id, "Test installation"), "Publish the first physical berth")
	var/datum/overmap/docking_service/service = site.docking_target.docking_service
	other_port = allocate(/obj/docking_port/stationary/stationtrauma_space_station, locate(bay.x - 5, bay.y + 1, bay.z))
	other_port.width = bay.width
	other_port.height = bay.height
	other_port.setDir(bay.dir)
	var/datum/stationtrauma_overmap_site/space/other_site = allocate(/datum/stationtrauma_overmap_site/space)
	other_site.id = "second_berth"
	other_site.physical_docking = TRUE
	other_site.berth = other_port
	other_site.pos_x = site.pos_x
	other_site.pos_y = site.pos_y
	ship_sector.sites[other_site.id] = other_site
	TEST_ASSERT(ship_sector.register_docking_berth(other_site, target_id, "Test installation"), "Publish the second berth for the same dispatcher")
	for(var/datum/stationtrauma_overmap/space/pilot as anything in list(navigation, host_navigation))
		TEST_ASSERT(pilot.select_site(target_id) && pilot.request_station_docking(target_id), "Both pilots must be able to request the installation")
	var/datum/overmap/docking_request/first = navigation.get_station_docking_request()
	var/datum/overmap/docking_request/second = host_navigation.get_station_docking_request()
	TEST_ASSERT(service.respond(ship.shuttle_id, first.token, TRUE, site.id), "Grant the first pilot the requested berth")
	TEST_ASSERT(!service.respond(host_ship.shuttle_id, second.token, TRUE, site.id), "The competing pilot cannot take the first grant")
	TEST_ASSERT(service.respond(host_ship.shuttle_id, second.token, TRUE, other_site.id), "The dispatcher can assign the waiting ship its other berth")
	var/turf/start = get_turf(ship)
	ship.preflight_action = CALLBACK(src, PROC_REF(remove_first_port))
	TEST_ASSERT(!navigation.dock(instant = TRUE), "Removing the physical destination during preflight must reject takeoff")
	TEST_ASSERT(QDELETED(bay) && QDELETED(first), "Removing a mapped berth must cancel the corresponding assignment")
	TEST_ASSERT_EQUAL(get_turf(ship), start, "The interrupted hull must remain on its original turf")
	TEST_ASSERT(second.is_current(), "Removing the neighboring berth must leave this exact clearance valid")
	TEST_ASSERT(host_navigation.dock(instant = TRUE), "The second pilot must still be able to complete native docking")
	TEST_ASSERT_EQUAL(host_ship.get_docked(), other_port, "The surviving berth must physically receive the second ship")

/datum/unit_test/overmap_docking/berth_contention/proc/remove_first_port()
	qdel(bay, force = TRUE)

/// The host can disappear after takeoff while native movement still owns the guest's arrival berth.
/datum/unit_test/overmap_docking/lost_ship_peer
	parent_type = /datum/unit_test/overmap_docking/ship_pair
	/// A blocked flight berth must let the surviving crew retry when the obstruction is removed.
	var/block_home = FALSE
	var/obj/item/home_blocker

/datum/unit_test/overmap_docking/lost_ship_peer/blocked
	block_home = TRUE

/datum/unit_test/overmap_docking/lost_ship_peer/Run()
	RegisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE, PROC_REF(remove_peer))
	var/datum/stationtrauma_ship_docking/link = allocate(/datum/stationtrauma_ship_docking, navigation, host_navigation)
	TEST_ASSERT(!link.connect(), "An arrival cannot finish after losing the other hull")
	TEST_ASSERT(QDELETED(host_navigation) && QDELETED(link), "The peer and its interrupted connection must have been released")
	if(block_home)
		var/datum/stationtrauma_overmap_site/space/mooring = navigation.docked
		TEST_ASSERT(!QDELETED(home_blocker) && get_turf(home_blocker) == get_turf(navigation.flight_berth), "A blocked fallback must leave the obstruction untouched")
		TEST_ASSERT(mooring && mooring.berth_reservation?.ship == navigation, "A hull still alongside must retain an occupied mooring")
		qdel(home_blocker)
		TEST_ASSERT(navigation.depart(instant = TRUE), "The crew can retry native departure once its original berth is clear")
		TEST_ASSERT(QDELETED(mooring), "Departure must retire the orphaned mooring")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "The surviving guest must return to its physical flight berth")
	TEST_ASSERT(!navigation.ship_docking && !navigation.preparing && !navigation.relocating, "The surviving pilot must regain control")

/datum/unit_test/overmap_docking/lost_ship_peer/proc/remove_peer(obj/docking_port/mobile/source)
	SIGNAL_HANDLER
	UnregisterSignal(source, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	if(block_home)
		home_blocker = allocate(/obj/item/crowbar, get_turf(navigation.flight_berth))
	qdel(host_navigation)

/** A committed hatch-to-hatch arrival must retain both hulls when the engines stop during native movement. */
/datum/unit_test/overmap_docking/committed_ship_docking
	parent_type = /datum/unit_test/overmap_docking/ship_pair
	/// Ordinary item left in the vacated flight footprint during the native move.
	var/obj/item/flight_blocker
	/// Whether the shutdown executed inside the real native move.
	var/interrupted = FALSE

/datum/unit_test/overmap_docking/committed_ship_docking/Destroy()
	flight_blocker = null
	return ..()

/datum/unit_test/overmap_docking/committed_ship_docking/Run()
	var/starting_x = host_navigation.motion.pos_x
	host_navigation.motion.pos_x = navigation.motion.pos_x + 150
	TEST_ASSERT(navigation.can_join_ship(host_navigation), "A stationary peer on the helm ring must be in docking range")
	host_navigation.motion.pos_x++
	TEST_ASSERT(!navigation.can_join_ship(host_navigation), "A peer past the helm ring must be out of range")
	host_navigation.motion.pos_x = starting_x
	var/host_z = host_ship.z
	RegisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE, PROC_REF(stop_after_native_move))
	var/datum/stationtrauma_ship_docking/link = allocate(/datum/stationtrauma_ship_docking, navigation, host_navigation)
	var/result = link.connect()
	TEST_ASSERT(interrupted, "The shutdown must occur during actual native movement")
	TEST_ASSERT(!ship.engines_running, "The newer engine shutdown must remain effective")
	TEST_ASSERT_EQUAL(ship.z, host_z, "The guest must physically reach the host's level before completion is checked")
	TEST_ASSERT(!QDELETED(flight_blocker) && get_turf(flight_blocker) == get_turf(navigation.flight_berth), "The flight footprint blocker must remain intact and unmoved")
	TEST_ASSERT(result && !QDELETED(link), "A committed flush arrival must retain its pair despite the newer engine shutdown")
	TEST_ASSERT(link.flush && ship.get_docked() == link.anchor, "The retained pair must describe the actual committed native dock")
	TEST_ASSERT_EQUAL(navigation.ship_docking, link, "The guest must retain its occupied docking link")
	TEST_ASSERT_EQUAL(host_navigation.ship_docking, link, "The host must retain the same occupied docking link")
	TEST_ASSERT(!navigation.preparing && !host_navigation.preparing, "A completed arrival must release both preparation locks")
	TEST_ASSERT_EQUAL(length(link.collar?.floors), 1, "A voluntary pair must deploy a sealed native gangway")
	var/turf/passage = link.collar.floors[1]
	var/obj/item/crowbar/left_item = allocate(/obj/item/crowbar, passage)
	var/mob/living/carbon/human/left_passenger = allocate(/mob/living/carbon/human, passage)
	qdel(flight_blocker)
	flight_blocker = null
	var/obj/structure/cable/wire = allocate(/obj/structure/cable, get_turf(ship))
	var/datum/powernet/powernet = allocate(/datum/powernet)
	powernet.add_cable(wire)
	TEST_ASSERT(!navigation.relocate(navigation.flight_berth, CALLBACK(src, PROC_REF(veto_departure))), "A final movement interlock may still reject the departure")
	TEST_ASSERT(wire.powernet == powernet && !QDELETED(powernet), "A vetoed departure must leave the real ship powernet connected")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The stopped engine must be restartable after arrival")
	TEST_ASSERT(link.release(navigation, instant = TRUE), "The ship must still depart with a passenger and an item on the gangway")
	TEST_ASSERT(isspaceturf(passage), "Departure must retract the gangway to space")
	TEST_ASSERT_EQUAL(get_turf(left_item), passage, "Departure must leave the item on its original cell")
	TEST_ASSERT_EQUAL(get_turf(left_passenger), passage, "Departure must leave the passenger on their original cell")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Departure must physically return the guest to its flight berth")
	TEST_ASSERT_NULL(navigation.ship_docking, "Departure must release the guest's docking link")
	TEST_ASSERT_NULL(host_navigation.ship_docking, "Departure must release the host's docking link")

/datum/unit_test/overmap_docking/committed_ship_docking/proc/veto_departure()
	return FALSE

/** Reproduce an engineer's shutdown and an EVA item entering the footprint after the hull physically moved. */
/datum/unit_test/overmap_docking/committed_ship_docking/proc/stop_after_native_move(obj/docking_port/mobile/source, turf/old_tile)
	SIGNAL_HANDLER
	UnregisterSignal(source, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	interrupted = navigation.relocating && navigation.set_engines_running(FALSE)
	flight_blocker = allocate(/obj/item, old_tile)

/** The twenty-second release spools up while moored, then opens real distance with the helm still locked. */
/datum/unit_test/overmap_docking/ship_release_flight
	parent_type = /datum/unit_test/overmap_docking/ship_pair
	/// Whether the real asynchronous departure has returned.
	var/finished = FALSE
	/// Whether the whole departure completed successfully.
	var/departed = FALSE

/datum/unit_test/overmap_docking/ship_release_flight/Run()
	var/datum/stationtrauma_ship_docking/link = allocate(/datum/stationtrauma_ship_docking, navigation, host_navigation)
	TEST_ASSERT(link.connect() && link.flush, "The fixture must form a real hatch-to-hatch pair")
	var/obj/machinery/computer/stationtrauma_space_navigation/console = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(ship))
	console.vessel = ship
	var/started = world.time
	INVOKE_ASYNC(src, PROC_REF(cast_off))
	sleep(1 SECONDS)
	var/early_thrust = navigation.commanded_thrust()
	var/still_moored = ship.get_docked() == link.anchor && hull_area.parallax_movedir == NONE
	sleep(2 SECONDS)
	var/thrust_increased = navigation.commanded_thrust() > early_thrust && early_thrust > 0
	var/deadline = started + 12 SECONDS
	UNTIL(ship.get_docked() == navigation.flight_berth || finished || world.time >= deadline)
	var/in_flight = !finished && navigation.preparing && navigation.approach_departing && ship.get_docked() == navigation.flight_berth
	var/list/data = console.ui_data(null)
	var/flight_x = navigation.motion.pos_x
	var/flight_y = navigation.motion.pos_y
	sleep(2 SECONDS)
	var/opening_distance = navigation.motion.pos_x != flight_x || navigation.motion.pos_y != flight_y
	var/moving_parallax = hull_area.parallax_movedir == ship.preferred_direction
	deadline = started + 30 SECONDS
	UNTIL(finished || world.time >= deadline)
	TEST_ASSERT(finished && departed, "The complete release must finish normally")
	TEST_ASSERT(still_moored && thrust_increased, "Engine demand must rise while the physically coupled hull and its parallax remain still")
	TEST_ASSERT(in_flight && opening_distance && moving_parallax, "Physical release must precede the remaining automatic outward flight")
	TEST_ASSERT_EQUAL(data["approach"]?["duration"], 20, "The paired ship's pilot must see the complete twenty-second manoeuvre")
	TEST_ASSERT_EQUAL(data["approach"]?["site"], host_ship.name, "The departure display must identify the peer after physical separation")
	TEST_ASSERT(world.time - started >= 20 SECONDS, "Early physical release must not shorten the complete departure")
	TEST_ASSERT_NULL(navigation.ship_docking, "Completion must clear the departing hull's pair")
	TEST_ASSERT_NULL(host_navigation.ship_docking, "Completion must clear the peer's pair")
	TEST_ASSERT(!navigation.preparing && !navigation.approach_started, "Completion must unlock the helm")

/** Exercise the player departure path, including the shared link's timed release and final helm handover. */
/datum/unit_test/overmap_docking/ship_release_flight/proc/cast_off()
	departed = navigation.depart()
	finished = TRUE

/** Declining or superseding a docking request cannot bypass the sender's notification cooldown. */
/datum/unit_test/overmap_docking/ship_request_cooldown
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/ship_request_cooldown/Run()
	navigation.observer.record_ship_observation(host_ship.shuttle_id, host_navigation, "signal")
	var/list/contact = navigation.observer.ship_observations[host_ship.shuttle_id]
	TEST_ASSERT_NOTNULL(contact, "A real sensor observation must supply the crew-local recipient number")
	var/obj/machinery/computer/stationtrauma_space_navigation/console = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(ship))
	console.vessel = ship
	TEST_ASSERT(console.navigation_command("ship_dock", contact["id"]), "The sender's first real docking request must be accepted")
	var/token = host_navigation.docking_request_sequence
	TEST_ASSERT(host_navigation.respond_ship_docking(token, FALSE), "The recipient must decline the actual pending request")
	TEST_ASSERT(!console.navigation_command("ship_dock", contact["id"]), "Declining a request must not permit an immediate notification repeat")
	TEST_ASSERT_EQUAL(host_navigation.docking_request_sequence, token, "A cooldown rejection must not publish another recipient token")
	TEST_ASSERT(console.navigation_command("turn", 15), "The sender must be able to change its helm revision")
	TEST_ASSERT(!console.navigation_command("ship_dock", contact["id"]), "A manual turn must not reset the sender's docking request cooldown")
	TEST_ASSERT_EQUAL(host_navigation.docking_request_sequence, token, "A turn followed by a rejected request must leave the token unchanged")
	// The elapsed interval is the notification rate contract, not an arbitrary scheduling delay.
	sleep(30 SECONDS)
	TEST_ASSERT(console.navigation_command("ship_dock", contact["id"]), "One new docking request must be permitted after the full cooldown")
	TEST_ASSERT_EQUAL(host_navigation.docking_request_sequence, token + 1, "The allowed request must publish exactly one new response token")
	TEST_ASSERT(host_navigation.respond_ship_docking(token + 1, FALSE), "The new real request must remain answerable")
	TEST_ASSERT(!console.navigation_command("ship_dock", contact["id"]), "The allowed request must start the next cooldown")
	TEST_ASSERT_EQUAL(host_navigation.docking_request_sequence, token + 1, "A second immediate repeat must not publish another token")

/** Boarding between ordinary exterior airlocks must leave both hulls walkable on a single level. */
/datum/unit_test/overmap_docking/physical_boarding
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/physical_boarding/Run()
	navigation.observer.record_ship_observation(host_ship.shuttle_id, host_navigation, "active")
	var/list/contact = navigation.observer.ship_sensor_observation(host_ship.shuttle_id)
	TEST_ASSERT(navigation.request_boarding(contact["id"]), "Start capture through a real sensor contact")
	var/deadline = navigation.boarding_attempt.end_time + 10 SECONDS
	UNTIL((!navigation.boarding_attempt && !navigation.preparing) || world.time >= deadline)
	TEST_ASSERT_EQUAL(ship.z, host_ship.z, "The whole guest hull must reach the host level")
	var/datum/stationtrauma_ship_docking/boarding/link = navigation.ship_docking
	TEST_ASSERT(istype(link) && link.flush && length(link.collar?.floors) == 1, "One physical collar must bridge the hatches")
	var/turf/passage = link.collar.floors[1]
	var/obj/machinery/computer/stationtrauma_space_navigation/initiator = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(ship))
	var/obj/machinery/computer/stationtrauma_space_navigation/peer = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(host_ship))
	initiator.vessel = ship
	peer.vessel = host_ship
	TEST_ASSERT(!peer.navigation_command("release_boarding"), "A powerless hull cannot release a hostile collar")
	TEST_ASSERT(initiator.navigation_command("release_boarding"), "A powered helm starts preparation")
	TEST_ASSERT_EQUAL(link.release_at - world.time, (90 SECONDS), "The full countdown starts while the real collar remains in place")
	TEST_ASSERT(!peer.navigation_command("cancel_boarding_release"), "Cancellation requires taking the initiating helm")
	TEST_ASSERT(initiator.navigation_command("cancel_boarding_release"), "Anyone operating the initiating helm can countermand its order")
	TEST_ASSERT(initiator.navigation_command("release_boarding"), "Immediately restarting must create a new independent order")
	sleep(2 SECONDS)
	TEST_ASSERT(link.release_helm == navigation && ship.z == host_ship.z, "The cancelled worker cannot clear the replacement timer")
	TEST_ASSERT(navigation.set_engines_running(FALSE), "Cut thrust mid-preparation")
	sleep(2 SECONDS)
	TEST_ASSERT(!link.release_helm && !link.closing && link.collar, "Losing thrust aborts the order and leaves the gangway in place")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "Restore thrust")
	var/obj/item/crowbar/left_item = allocate(/obj/item/crowbar, passage)
	var/started = world.time
	TEST_ASSERT(link.release(navigation), "A powered hull can complete the entire countdown with an item on the gangway")
	TEST_ASSERT(world.time >= started + (90 SECONDS), "The hull cannot separate before ninety seconds")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "The guest returns to its own native berth")
	TEST_ASSERT(isspaceturf(passage) && !host_navigation.ship_docking, "The host regains open space at the hatch")
	TEST_ASSERT_EQUAL(get_turf(left_item), passage, "The item must remain in space where the gangway was")
