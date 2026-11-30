/// Pause the real native preflight at a deterministic point; retain all movement and occupancy checks.
/obj/docking_port/mobile/overmap_ship/unit_test_docking
	width = 2
	height = 3
	/// One-shot callback run inside the real native preflight, after its yield.
	var/datum/callback/preflight_action
	/// The ascent had already started when native cleanup first gained a chance to yield.
	var/launched_before_cleanup = FALSE

/obj/docking_port/mobile/overmap_ship/unit_test_docking/cleanup_runway(obj/docking_port/stationary/new_dock, list/old_turfs, list/new_turfs, list/areas_to_move, list/underlying_areas, list/moved_atoms, rotation, movement_direction, area/fallback_area, list/shuttle_depths)
	var/datum/overmap/navigation/space/navigation = get_navigation()
	if(navigation?.berth_operation?.departing)
		launched_before_cleanup = !!navigation.planet_ascent?.liftoff
	return ..()

/obj/docking_port/mobile/overmap_ship/unit_test_docking/preflight_check(list/old_turfs, list/new_turfs, list/areas_to_move, list/underlying_areas, rotation)
	. = ..()
	if(. || !preflight_action)
		return
	var/datum/callback/action = preflight_action
	preflight_action = null
	sleep(0)
	action.Invoke()

/obj/docking_port/mobile/overmap_ship/unit_test_docking/Destroy(force)
	preflight_action = null
	return ..()

/// A small real shuttle and two physical berths, without loading a map template.
/area/space/overmap_flight/unit_test_docking
	area_flags_mapping = NONE

/// Hull area of the fixture shuttle.
/area/shuttle/overmap_ship/unit_test_docking
	area_flags_mapping = NONE

/// A free physical berth belongs to a charted destination. Dispatcher tests publish the berth itself.
/datum/unit_test/overmap_berth_fixture
	abstract_type = /datum/unit_test/overmap_berth_fixture
	/// Set when the scenario registers its own receiving facility or supplies its own pad parent.
	var/standalone_fixture_berth = FALSE

/datum/unit_test/overmap_berth_fixture/proc/chart_berth(datum/overmap/navigation/space/navigation, obj/docking_port/stationary/bay, id, label)
	RETURN_TYPE(/datum/overmap/site/space)
	var/datum/overmap/sector/space/chart = navigation.sector
	var/datum/overmap/site/space/destination = allocate(__IMPLIED_TYPE__)
	destination.id = id
	destination.name = label
	destination.sector_x = navigation.motion.sector_x
	destination.sector_y = navigation.motion.sector_y
	chart.sites[id] = destination
	var/datum/overmap/site/space/berth = destination
	if(!standalone_fixture_berth)
		chart.add_pads(destination, 1)
		berth = destination.pads[1]
		allocated += berth
	berth.physical_docking = TRUE
	berth.berth = bay
	return berth

/// Shared fixture: a two-by-three shuttle with a real engine and a physical bay in reserved space.
/datum/unit_test/overmap_docking
	parent_type = /datum/unit_test/overmap_berth_fixture
	abstract_type = /datum/unit_test/overmap_docking
	/// Reserved space holding the fixture; released in Destroy().
	var/datum/turf_reservation/space
	/// The fixture shuttle.
	var/obj/docking_port/mobile/overmap_ship/unit_test_docking/ship
	/// Shared station bay the ship docks at.
	var/obj/docking_port/stationary/overmap_berth/bay
	/// Native evacuation home port on the same turf as the bay.
	var/obj/docking_port/stationary/home
	/// Overmap navigation of the fixture ship, registered in its own sector.
	var/datum/overmap/navigation/space/navigation
	/// Docking site backed by the bay.
	var/datum/overmap/site/space/site
	/// Flight-level exterior area covering the reservation.
	var/area/space/overmap_flight/exterior
	/// Area of the fixture hull tiles.
	var/area/shuttle/overmap_ship/hull_area
	/// Native stationary port ID counters, restored after the test.
	var/list/stationary_ids
	/// Native mobile port ID counters, restored after the test.
	var/list/mobile_ids
	/// Reserved turf -> its area before the fixture took it over.
	var/list/original_areas = list()

/datum/unit_test/overmap_docking/New()
	..()
	stationary_ids = SSshuttle.assoc_stationary.Copy()
	mobile_ids = SSshuttle.assoc_mobile.Copy()
	space = SSmapping.request_turf_block_reservation(18, 10)
	exterior = new /area/space/overmap_flight/unit_test_docking
	hull_area = new /area/shuttle/overmap_ship/unit_test_docking
	allocated += exterior
	allocated += hull_area
	for(var/turf/tile as anything in space.reserved_turfs)
		original_areas[tile] = get_area(tile)
		tile.change_area(get_area(tile), exterior)
	var/turf/corner = space.bottom_left_turfs[1]
	var/turf/anchor = locate(corner.x + 2, corner.y + 2, corner.z)
	for(var/turf/tile as anything in block(anchor, locate(anchor.x + 1, anchor.y + 2, anchor.z)))
		tile = tile.ChangeTurf(/turf/open/floor/plating)
		tile.change_area(get_area(tile), hull_area)
	anchor = locate(corner.x + 2, corner.y + 2, corner.z)
	ship = allocate(/obj/docking_port/mobile/overmap_ship/unit_test_docking, anchor, list(hull_area))
	ship.register()
	for(var/turf/tile as anything in ship.return_ordered_turfs(ship.x, ship.y, ship.z, ship.dir))
		TEST_ASSERT_EQUAL(get_area(tile), hull_area, "Every fixture hull tile must belong to the shuttle area")
		ship.underlying_areas_by_turf[tile] = exterior
	var/obj/machinery/power/shuttle_engine/engine = allocate(/obj/machinery/power/shuttle_engine, anchor)
	engine.anchored = TRUE
	engine.engine_state = initial(engine.engine_state)
	engine.connect_to_shuttle(TRUE, ship)
	var/datum/overmap/ship/entity = allocate(/datum/overmap/ship, ship)
	entity.navigation = allocate(/datum/overmap/navigation/space, ship)
	navigation = entity.navigation
	navigation.exterior = exterior
	navigation.preparing = FALSE
	var/datum/overmap/sector/space/fixture_sector = allocate(__IMPLIED_TYPE__)
	TEST_ASSERT(fixture_sector.register(ship.shuttle_id, navigation), "The fixture hull must join its private sector.")
	var/turf/destination = locate(corner.x + 11, corner.y + 5, corner.z)
	bay = allocate(/obj/docking_port/stationary/overmap_berth, destination)
	bay.width = ship.width
	bay.height = ship.height
	bay.setDir(EAST)
	home = allocate(/obj/docking_port/stationary, destination)
	site = chart_berth(navigation, bay, "unit_test_dock", "Unit test bay")
	navigation.selected_site_id = site.id
	navigation.prepared_site = site

/datum/unit_test/overmap_docking/Destroy()
	qdel(navigation)
	qdel(ship, force = TRUE)
	qdel(bay, force = TRUE)
	qdel(home, force = TRUE)
	// Native registration keeps counters after ports are deleted.
	SSshuttle.assoc_stationary = stationary_ids
	SSshuttle.assoc_mobile = mobile_ids
	stationary_ids = null
	mobile_ids = null
	navigation = null
	ship = null
	bay = null
	home = null
	site = null
	for(var/turf/tile as anything in original_areas)
		tile.change_area(get_area(tile), original_areas[tile])
	original_areas.Cut()
	qdel(space)
	space = null
	return ..()

/// An S/M hull moors at a free corner pad of a ruin through the ordinary docking order, leaving the ruin itself free.
/datum/unit_test/overmap_docking/ruin_pads
	/// The two corner pad slots, cleared before the fixture deletes the hull.
	var/list/slots = list()

/datum/unit_test/overmap_docking/ruin_pads/Destroy()
	for(var/obj/docking_port/stationary/overmap_berth/standard/ruin_pad/slot as anything in slots)
		slot.clear_berth()
	slots.Cut()
	return ..()

/datum/unit_test/overmap_docking/ruin_pads/Run()
	var/turf/corner = space.bottom_left_turfs[1]
	var/datum/overmap/site/space/ruin = allocate(/datum/overmap/site/space)
	ruin.id = "unit_test_ruin"
	ruin.name = "Unit test ruin"
	ruin.sector_x = navigation.motion.sector_x
	ruin.sector_y = navigation.motion.sector_y
	navigation.sites[ruin.id] = ruin
	for(var/index in 1 to 2)
		var/datum/overmap/site/space/pad = allocate(/datum/overmap/site/space)
		pad.id = "[ruin.id]:pad[index]"
		pad.name = ruin.name
		pad.discovered = TRUE
		pad.physical_docking = TRUE
		pad.pad_parent = ruin
		LAZYADD(ruin.pads, pad)
		navigation.sites[pad.id] = pad
		// The fixture hull is tiny, so the pads shrink to fit the reservation while staying open space.
		var/obj/docking_port/stationary/overmap_berth/standard/ruin_pad/slot = allocate(/obj/docking_port/stationary/overmap_berth/standard/ruin_pad, locate(corner.x + 2 + index * 4, corner.y + 1, corner.z))
		slot.width = 3
		slot.height = 4
		slots += slot
		pad.berth = slot
	var/datum/overmap/site/space/taken = ruin.pads[1]
	var/datum/overmap/site/space/free = ruin.pads[2]
	// Another hull already holds the first pad.
	var/datum/overmap/berth_reservation/taken_claim = taken.reserve_berth(src)
	navigation.selected_site_id = ruin.id
	navigation.prepared_site = ruin
	TEST_ASSERT_EQUAL(navigation.selected_docking_site(), free, "The ruin must offer its free corner pad, not the taken one or the seam")
	TEST_ASSERT(navigation.dock(instant = TRUE), "An S/M hull must moor at the ruin's free corner pad")
	TEST_ASSERT_EQUAL(navigation.docked, free, "The hull must be docked at the pad it took")
	var/obj/docking_port/stationary/overmap_berth/standard/ruin_pad/free_slot = free.berth
	TEST_ASSERT(free_slot.active_berth && ship.get_docked() == free_slot.active_berth, "The hull must physically stand on the pad")
	TEST_ASSERT_NULL(ruin.berth_reservation, "Mooring at a pad must leave the ruin free for another hull")
	var/obj/machinery/computer/overmap_navigation/console = allocate(/obj/machinery/computer/overmap_navigation, get_turf(ship))
	console.vessel = ship
	TEST_ASSERT_EQUAL(console.ui_data(null)["docked"], ruin.id, "The helm must read a pad mooring as docked at the ruin")
	taken_claim.release(src)

/// An emergency engine stop during native relocation keeps the committed arrival and blocks racing helm orders.
/datum/unit_test/overmap_docking/engine_stop
	/// Set once the stop ran inside preflight.
	var/interrupted = FALSE
	/// Helm revision right after the stop; arrival must not advance it.
	var/revision_after_stop

/datum/unit_test/overmap_docking/engine_stop/Run()
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The real engine must start before docking")
	ship.preflight_action = CALLBACK(src, PROC_REF(stop_during_preflight))
	var/result = navigation.dock(instant = TRUE)
	TEST_ASSERT(interrupted, "The stop action must execute while native relocation is suspended")
	TEST_ASSERT(!ship.engines_running, "Emergency engine shutdown must remain effective during relocation")
	TEST_ASSERT_EQUAL(ship.get_docked(), bay, "Native docking must actually move the hull into the bay")
	TEST_ASSERT_EQUAL(navigation.docked, site, "A committed physical arrival must retain its dock state despite a newer helm revision")
	TEST_ASSERT_EQUAL(site.berth_reservation?.ship, navigation, "The physically occupied site must remain owned")
	TEST_ASSERT(result, "Committed docking must report success")
	TEST_ASSERT_EQUAL(navigation.control_revision, revision_after_stop, "Arrival must not overwrite the stop action with another helm order")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The engine must be restartable after docking")
	TEST_ASSERT(navigation.depart(instant = TRUE), "Departure after the interrupted arrival must remain possible")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Departure must physically return the hull to flight space")
	TEST_ASSERT_NULL(navigation.docked, "Departure must clear the virtual dock")
	TEST_ASSERT_NULL(site.berth_reservation, "Departure must release site ownership")

/** Stop the engines and try racing orders while native relocation is suspended. */
/datum/unit_test/overmap_docking/engine_stop/proc/stop_during_preflight()
	TEST_ASSERT(navigation.relocating && navigation.preparing, "The callback must run within native docking")
	interrupted = TRUE
	TEST_ASSERT(navigation.set_engines_running(FALSE), "Emergency stop must be accepted during native docking")
	revision_after_stop = navigation.control_revision
	TEST_ASSERT(!navigation.dock(), "A repeated dock request cannot start another relocation")
	TEST_ASSERT(!navigation.sail(), "Departure cannot race an unfinished native relocation")
	TEST_ASSERT(!navigation.select_site("missing"), "Selection cannot change during native relocation")

/// A rejected native approach releases its own claim; its callback cannot affect the next attempt.
/datum/unit_test/overmap_docking/berth_operation_ownership
	var/datum/callback/stale_commit
	var/interrupted = FALSE
	var/retried = FALSE

/datum/unit_test/overmap_docking/berth_operation_ownership/Run()
	ship.preflight_action = CALLBACK(src, PROC_REF(cancel_first))
	TEST_ASSERT(!navigation.dock(instant = TRUE) && interrupted, "Cancelling before takeoff must reject the first approach")
	TEST_ASSERT(!navigation.berth_operation && !navigation.preparing && !site.berth_reservation, "The cancelled worker must release its helm and claim")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "A cancelled approach must leave the native hull at its original berth")
	ship.preflight_action = CALLBACK(src, PROC_REF(check_retry))
	TEST_ASSERT(navigation.dock(instant = TRUE) && retried, "A fresh approach to the same site must succeed")
	TEST_ASSERT_EQUAL(ship.get_docked(), bay, "Only the new operation may move the hull")
	TEST_ASSERT_EQUAL(site.berth_reservation?.phase, "occupied", "The new exact claim must own the physical berth")
	TEST_ASSERT_NULL(navigation.berth_operation, "A completed approach must detach from the helm")
	stale_commit = null

/datum/unit_test/overmap_docking/berth_operation_ownership/proc/cancel_first()
	var/datum/overmap/operation/berth/approach/first = navigation.berth_operation
	TEST_ASSERT(istype(first) && first.claim == site.berth_reservation, "Even an instant approach must own its native preflight")
	stale_commit = CALLBACK(first, TYPE_PROC_REF(/datum/overmap/operation/berth/approach, commit_ordinary_berth))
	first.finish()
	TEST_ASSERT_EQUAL(navigation.berth_operation, first, "A cancelled native worker must retain its helm until it unwinds")
	TEST_ASSERT(!navigation.dock(instant = TRUE), "Another attempt must wait until the native preflight returns")
	interrupted = TRUE

/datum/unit_test/overmap_docking/berth_operation_ownership/proc/check_retry()
	var/datum/overmap/operation/berth/approach/current = navigation.berth_operation
	TEST_ASSERT(istype(current) && current.is_current(), "The retry must own this hull")
	TEST_ASSERT(!stale_commit.Invoke(), "The old callback cannot commit a retried berth")
	TEST_ASSERT(current.claim == site.berth_reservation && current.claim.phase == "reserved", "The retry's reservation must remain available to its own native callback")
	retried = TRUE

/// Losing a fixed port during native runway cleanup must leave the physically arrived hull able to depart.
/datum/unit_test/overmap_docking/lost_occupied_berth
	standalone_fixture_berth = TRUE
	var/saw_native_commit = FALSE

/datum/unit_test/overmap_docking/lost_occupied_berth/Destroy()
	UnregisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	return ..()

/datum/unit_test/overmap_docking/lost_occupied_berth/Run()
	var/datum/overmap/sector/space/sector = navigation.sector
	TEST_ASSERT(sector.register_docking_berth(site, "traffic:test_installation", "Test installation"), "The fixed receiver must publish its real bay")
	var/datum/overmap/docking_service/service = site.docking_target.docking_service
	TEST_ASSERT(navigation.select_site(service.target.id) && navigation.request_station_docking(service.target.id), "The pilot must request this installation through its chart target")
	var/datum/overmap/docking_request/request = navigation.get_station_docking_request()
	TEST_ASSERT(service.respond(ship.shuttle_id, request.token, TRUE, site.id), "The receiver must approve the real physical berth")
	var/datum/overmap/berth_reservation/claim = request.reservation
	var/turf/destination = get_turf(bay)
	var/turf/origin = get_turf(ship)
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The hull must be able to depart under its own power")
	RegisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE, PROC_REF(delete_arrival_port))
	var/arrived = navigation.dock(instant = TRUE)
	TEST_ASSERT(saw_native_commit && QDELETED(bay), "The receiving port must disappear during the committed native move")
	TEST_ASSERT_EQUAL(get_turf(ship), destination, "The native shuttle moved its hull onto the receiving berth")
	TEST_ASSERT(arrived && navigation.docked == site, "A physically arrived hull must retain the orphaned site for departure")
	TEST_ASSERT(site.failed && !site.berth && !sector.sites[site.id], "A lost port must immediately withdraw its chart entry")
	TEST_ASSERT(site.berth_reservation == claim && claim.phase == "occupied", "The original committed claim must reach occupancy")
	TEST_ASSERT(navigation.depart(instant = TRUE), "The moored hull must still be able to return to its flight berth")
	TEST_ASSERT(get_turf(ship) == origin && ship.get_docked() == navigation.flight_berth, "Departure must physically return the shuttle to its original anchor")
	TEST_ASSERT(!navigation.docked && QDELETED(site) && QDELETED(claim), "Departure must retire the orphan and its exact claim")

/datum/unit_test/overmap_docking/lost_occupied_berth/proc/delete_arrival_port(obj/docking_port/mobile/source)
	SIGNAL_HANDLER
	UnregisterSignal(source, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	saw_native_commit = site.berth_reservation?.phase == "committed" && !navigation.docked && get_turf(source) == get_turf(bay)
	qdel(bay, force = TRUE)

/// A berth occupied during the yielding preflight rejects the arrival without moving the occupant.
/datum/unit_test/overmap_docking/blocked_preflight
	/// Item dropped on the bay during preflight.
	var/obj/item/blocker

/datum/unit_test/overmap_docking/blocked_preflight/Run()
	ship.preflight_action = CALLBACK(src, PROC_REF(block_during_preflight))
	var/result = navigation.dock(instant = TRUE)
	TEST_ASSERT_NOTNULL(blocker, "The blocking action must execute during real native preflight")
	TEST_ASSERT(!result, "A destination occupied during yielding preflight must reject the arrival")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Rejected arrival must leave the physical hull at its old berth")
	TEST_ASSERT_NULL(navigation.docked, "Rejected arrival cannot publish a dock")
	TEST_ASSERT_NULL(site.berth_reservation, "Rejected arrival must release its reservation")
	TEST_ASSERT_EQUAL(get_turf(blocker), get_turf(bay), "The late blocker must not be moved or crushed")

/** Occupy the bay while native preflight is suspended. */
/datum/unit_test/overmap_docking/blocked_preflight/proc/block_during_preflight()
	blocker = allocate(/obj/item, get_turf(bay))

/// A real landing orders engine thrust and aborts in flight space if the engines stop before touchdown.
/datum/unit_test/overmap_docking/powered_landing
	/// Whether the asynchronous docking call has returned.
	var/finished = FALSE
	/// Result of the real docking call.
	var/landed = FALSE

/datum/unit_test/overmap_docking/powered_landing/Run()
	site.landing = TRUE
	TEST_ASSERT(!navigation.can_dock(site, navigation.control_revision), "Landing must require running engines")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The landing fixture needs its real engine")
	INVOKE_ASYNC(src, PROC_REF(land))
	var/deadline = world.time + 5 SECONDS
	UNTIL(!isnull(navigation.berth_operation?.started) || finished || world.time >= deadline)
	var/thrust = navigation.commanded_thrust()
	var/obj/machinery/computer/overmap_navigation/console = allocate(/obj/machinery/computer/overmap_navigation, get_turf(ship))
	console.vessel = ship
	var/list/data = console.ui_data(null)
	navigation.set_engines_running(FALSE)
	deadline = world.time + 5 SECONDS
	UNTIL(finished || world.time >= deadline)
	TEST_ASSERT(finished, "Engine failure must end the landing without waiting for the full descent")
	TEST_ASSERT_EQUAL(thrust, 1, "The automatic descent must demand full thrust despite an idle manual lever")
	TEST_ASSERT_EQUAL(data["throttle"], 100, "The pilot must see the automatic descent thrust")
	TEST_ASSERT(!landed, "A landing without thrust must not commit")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "An interrupted descent must leave the hull in flight space")
	TEST_ASSERT_NULL(site.berth_reservation, "An interrupted descent must release its surface reservation")
	TEST_ASSERT_EQUAL(navigation.commanded_thrust(), 0, "Cancelled automatic thrust must not remain latched")

/** Exercise the real asynchronous landing, including its waiting and final revalidation. */
/datum/unit_test/overmap_docking/powered_landing/proc/land()
	landed = navigation.dock()
	finished = TRUE

/// Shared timed departure check: the hull must leave early while automatic flight still locks the helm.
/datum/unit_test/overmap_docking/early_departure
	abstract_type = /datum/unit_test/overmap_docking/early_departure
	/// Whether this departure is an ascent from a planetary surface.
	var/planetary = FALSE
	/// Whether the asynchronous departure call has returned.
	var/finished = FALSE
	/// Result of the real departure call.
	var/departed = FALSE

/datum/unit_test/overmap_docking/early_departure/Run()
	site.landing = planetary
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The departure fixture needs its real engine")
	TEST_ASSERT(navigation.dock(instant = TRUE, station_authorized = TRUE), "Place the hull at its real starting berth with station clearance")
	INVOKE_ASYNC(src, PROC_REF(depart))
	TEST_ASSERT_EQUAL(hull_area.parallax_movedir, NONE, "Spooling up at the old berth must keep the parallax still")
	var/deadline = world.time + 12 SECONDS
	UNTIL(isnull(navigation.docked) || finished || world.time >= deadline)
	var/left_early = isnull(navigation.docked) && ship.get_docked() == navigation.flight_berth
	var/in_flight = left_early && !isnull(navigation.berth_operation?.started) && !finished
	var/thrust = navigation.commanded_thrust()
	var/locked = navigation.preparing && !navigation.sail()
	var/moving_parallax = hull_area.parallax_movedir == ship.preferred_direction
	var/departure_x = navigation.motion.sector_x
	var/departure_y = navigation.motion.sector_y
	var/duration = navigation.berth_operation?.duration
	sleep(2 SECONDS)
	var/opening_distance = navigation.motion.sector_x != departure_x || navigation.motion.sector_y != departure_y
	if(planetary || !left_early)
		navigation.set_engines_running(FALSE)
	deadline = world.time + 25 SECONDS
	UNTIL(finished || world.time >= deadline)
	TEST_ASSERT(finished, "The departure coroutine must finish or safely abort")
	TEST_ASSERT(left_early, "The native hull must already be in flight space before the departure timer ends")
	TEST_ASSERT(in_flight && locked, "Automatic flight must continue after the berth is freed, without allowing racing helm orders")
	TEST_ASSERT_EQUAL(thrust, planetary ? 1 : 0.5, "Automatic thrust must continue after docked is cleared")
	TEST_ASSERT_EQUAL(duration, planetary ? 14 SECONDS : 20 SECONDS, "The full manoeuvre must retain its agreed duration")
	TEST_ASSERT(opening_distance, "The ship must physically open overmap distance while the remaining departure still locks the helm")
	TEST_ASSERT(moving_parallax, "Only the released hull's flight phase starts the moving parallax")
	TEST_ASSERT_NULL(navigation.docked, "The old virtual dock must stay released")
	TEST_ASSERT_NULL(site.berth_reservation, "Another ship must be able to reserve the freed berth")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Neither completion nor engine failure may return the hull to the old berth")
	TEST_ASSERT(!navigation.berth_operation && !navigation.preparing, "Completion must release the manoeuvre lock")
	TEST_ASSERT_EQUAL(departed, !planetary, "The powered departure completes; the ascent interrupted in space does not")

/** Run the normal departure rather than bypassing the timing with the admin instant path. */
/datum/unit_test/overmap_docking/early_departure/proc/depart()
	departed = navigation.depart()
	finished = TRUE

/// A station departure completes its remaining manoeuvre in flight space before engaging the helm.
/datum/unit_test/overmap_docking/early_departure/station

/// Losing engines after takeoff leaves the hull in space and safely cancels the remaining climb.
/datum/unit_test/overmap_docking/early_departure/planet
	planetary = TRUE

/// A newer stop after native departure commits must not be overwritten by automatic outward flight.
/datum/unit_test/overmap_docking/stop_after_departure_move
	/// Whether the stop executed inside the real native movement.
	var/interrupted = FALSE

/datum/unit_test/overmap_docking/stop_after_departure_move/Destroy()
	UnregisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	return ..()

/datum/unit_test/overmap_docking/stop_after_departure_move/Run()
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The departure fixture needs its real engine")
	TEST_ASSERT(navigation.dock(instant = TRUE), "The fixture must first be physically moored")
	var/origin_x = navigation.motion.sector_x
	var/origin_y = navigation.motion.sector_y
	RegisterSignal(ship, COMSIG_ATOM_AFTER_SHUTTLE_MOVE, PROC_REF(stop_after_move))
	TEST_ASSERT(!navigation.depart(), "A newer stop must cancel automatic flight after the committed native release")
	TEST_ASSERT(interrupted, "The stop must run during real relocation")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "The stop must retain the already committed physical departure")
	TEST_ASSERT_NULL(navigation.docked, "The physically vacated berth must stay released")
	TEST_ASSERT(!navigation.helm_engaged && !navigation.preparing && !navigation.berth_operation, "Automatic flight must not relaunch a stopped hull")
	TEST_ASSERT_EQUAL(navigation.motion.sector_x, origin_x, "The old departure must not move the stopped hull east or west")
	TEST_ASSERT_EQUAL(navigation.motion.sector_y, origin_y, "The old departure must not move the stopped hull north or south")
	TEST_ASSERT_EQUAL(hull_area.parallax_movedir, NONE, "The stopped hull must retain stationary parallax")

/** Stop with the engines still lit, after relocation committed but before the old departure starts flight. */
/datum/unit_test/overmap_docking/stop_after_departure_move/proc/stop_after_move(obj/docking_port/mobile/source, turf/old_tile)
	SIGNAL_HANDLER
	UnregisterSignal(source, COMSIG_ATOM_AFTER_SHUTTLE_MOVE)
	interrupted = navigation.relocating
	navigation.stop("Departure interrupted by the engineer")

/// Evacuation frees the shared bay even when the old flight footprint is occupied, harming nobody left outside.
/datum/unit_test/overmap_docking/evacuation

/datum/unit_test/overmap_docking/evacuation/Run()
	TEST_ASSERT(navigation.dock(instant = TRUE), "The expedition ship must first physically dock at the shared bay")
	var/turf/old_flight_anchor = get_turf(navigation.flight_berth)
	var/obj/item/blocker = allocate(/obj/item, old_flight_anchor)
	var/mob/living/carbon/human/consistent/eva = allocate(/mob/living/carbon/human/consistent, old_flight_anchor)
	ADD_TRAIT(eva, TRAIT_GODMODE, TRAIT_GENERIC)
	var/old_health = eva.health
	var/old_maxz = world.maxz
	TEST_ASSERT(!ship.check_dock(navigation.flight_berth, TRUE), "The abandoned flight footprint must actually block native return")
	TEST_ASSERT_EQUAL(SSshuttle.emergency.canDock(home), SHUTTLE_SOMEONE_ELSE_DOCKED, "The emergency shuttle must not crush the expedition hull")
	SSshuttle.emergency.clear_overmap_bay(home)
	var/deadline = world.time + 10 SECONDS
	UNTIL((!navigation.relocating && !navigation.preparing) || world.time >= deadline)
	TEST_ASSERT(!navigation.relocating && !navigation.preparing, "Service departure must finish within its bounded search")
	TEST_ASSERT_NULL(home.get_docked(), "Evacuation must clear the shared bay even when the old flight footprint is occupied")
	TEST_ASSERT_EQUAL(SSshuttle.emergency.canDock(home), SHUTTLE_CAN_DOCK, "The evacuation shuttle must be allowed to arrive after the service departure")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "Service departure must move the hull to its retained flight berth")
	TEST_ASSERT_EQUAL(world.maxz, old_maxz, "An available berth on the existing flight level must not allocate another z-level")
	TEST_ASSERT_NULL(navigation.docked, "Service departure must release the virtual dock")
	TEST_ASSERT_NULL(site.berth_reservation, "Service departure must release site ownership")
	TEST_ASSERT_NULL(navigation.selected_site_id, "Service departure must clear the old arrival order")
	TEST_ASSERT(!QDELETED(eva) && get_turf(eva) == old_flight_anchor && eva.health == old_health, "The stranded EVA occupant must remain alive and unmoved")
	TEST_ASSERT(!QDELETED(blocker) && get_turf(blocker) == old_flight_anchor, "The item left outside must remain intact and unmoved")
	SSshuttle.emergency.clear_overmap_bay(home)
	TEST_ASSERT_EQUAL(world.maxz, old_maxz, "Repeated evacuation attempts must not allocate new space")

/// With every flight berth blocked, evacuation keeps the hull at the bay and moves nothing.
/datum/unit_test/overmap_docking/no_safe_berth

/datum/unit_test/overmap_docking/no_safe_berth/Run()
	TEST_ASSERT(navigation.dock(instant = TRUE), "The expedition ship must first dock at the shared bay")
	var/turf/original_position = get_turf(navigation.flight_berth)
	var/old_maxz = world.maxz
	var/list/blockers = list()
	for(var/turf/tile as anything in space.reserved_turfs)
		if(get_area(tile) == exterior)
			var/obj/item/blocker = allocate(/obj/item, tile)
			blockers[blocker] = tile
	SSshuttle.emergency.clear_overmap_bay(home)
	var/deadline = world.time + 10 SECONDS
	UNTIL((!navigation.relocating && !navigation.preparing) || world.time >= deadline)
	TEST_ASSERT(!navigation.relocating && !navigation.preparing, "An exhausted search must release its preparation lock")
	TEST_ASSERT_EQUAL(home.get_docked(), ship, "With no safe destination the expedition hull must stay at the bay")
	TEST_ASSERT_EQUAL(get_turf(navigation.flight_berth), original_position, "An exhausted search must restore the old flight marker")
	TEST_ASSERT_EQUAL(site.berth_reservation?.ship, navigation, "A failed departure cannot release the occupied site")
	TEST_ASSERT_EQUAL(world.maxz, old_maxz, "An exhausted search must not grow world.maxz on retries")
	for(var/obj/item/blocker as anything in blockers)
		TEST_ASSERT(!QDELETED(blocker) && get_turf(blocker) == blockers[blocker], "Searching for a berth must preserve every blocking object")

/// A service departure whose new berth is occupied during preflight keeps the hull and its dock state.
/datum/unit_test/overmap_docking/service_preflight_blocked
	/// Item dropped on the alternative berth during preflight.
	var/obj/item/late_blocker
	/// Alternative berth found by the service departure.
	var/turf/rejected_position

/datum/unit_test/overmap_docking/service_preflight_blocked/Run()
	TEST_ASSERT(navigation.dock(instant = TRUE), "The expedition ship must first dock at the shared bay")
	var/turf/original_position = get_turf(navigation.flight_berth)
	allocate(/obj/item, original_position)
	ship.preflight_action = CALLBACK(src, PROC_REF(block_service_departure))
	SSshuttle.emergency.clear_overmap_bay(home)
	var/deadline = world.time + 10 SECONDS
	UNTIL((!navigation.relocating && !navigation.preparing) || world.time >= deadline)
	TEST_ASSERT(!navigation.relocating && !navigation.preparing, "A rejected service departure must release its preparation lock")
	TEST_ASSERT_NOTNULL(late_blocker, "The new service berth must reach native yielding preflight")
	TEST_ASSERT_NOTEQUAL(rejected_position, original_position, "The service departure must have found an alternative berth")
	TEST_ASSERT_EQUAL(home.get_docked(), ship, "A late blocker must keep the hull at the original bay")
	TEST_ASSERT_EQUAL(get_turf(navigation.flight_berth), original_position, "Failed physical relocation must restore the old flight marker")
	TEST_ASSERT_EQUAL(navigation.docked, site, "A failed service departure must retain its dock state")
	TEST_ASSERT_EQUAL(site.berth_reservation?.ship, navigation, "A failed service departure must retain ownership")
	TEST_ASSERT(!QDELETED(late_blocker) && get_turf(late_blocker) == rejected_position, "Late occupants must not be crushed or moved")

/** Occupy the alternative berth and retry evacuation while the service departure is suspended. */
/datum/unit_test/overmap_docking/service_preflight_blocked/proc/block_service_departure()
	TEST_ASSERT(navigation.relocating && navigation.preparing, "The callback must run during the service departure")
	rejected_position = get_turf(navigation.flight_berth)
	late_blocker = allocate(/obj/item, rejected_position)
	SSshuttle.emergency.clear_overmap_bay(home)
	TEST_ASSERT_EQUAL(home.get_docked(), ship, "Repeated evacuation cannot start a second relocation during preflight")

/// A service departure must leave the ship able to visit a virtual site through a real map seam.
/datum/unit_test/overmap_docking/evacuation_then_virtual_dock
	/// Borrowed turf -> list(type, baseturfs, area, turf_flags, destination x/y/z) to restore.
	var/list/borrowed_turfs = list()
	/// Berth of the virtual site on another level.
	var/obj/docking_port/stationary/virtual_berth

/datum/unit_test/overmap_docking/evacuation_then_virtual_dock/Destroy()
	// Remove passages and the moved hull before restoring their borrowed coordinates.
	qdel(navigation)
	qdel(ship, force = TRUE)
	qdel(virtual_berth, force = TRUE)
	virtual_berth = null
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

/** Record a turf for restoration and turn it into plain space, optionally inside the flight exterior. */
/datum/unit_test/overmap_docking/evacuation_then_virtual_dock/proc/borrow_space(turf/tile, add_to_exterior = FALSE)
	var/turf/open/open_tile = isopenturf(tile) ? tile : null
	if(!borrowed_turfs[tile])
		borrowed_turfs[tile] = list(tile.type, islist(tile.baseturfs) ? tile.baseturfs.Copy() : tile.baseturfs, get_area(tile), tile.turf_flags, open_tile?.destination_x, open_tile?.destination_y, open_tile?.destination_z)
	if(!isspaceturf(tile))
		tile = tile.ChangeTurf(/turf/open/space)
	open_tile = tile
	open_tile.destination_x = 0
	open_tile.destination_y = 0
	open_tile.destination_z = 0
	if(add_to_exterior)
		tile.change_area(get_area(tile), exterior)

/datum/unit_test/overmap_docking/evacuation_then_virtual_dock/Run()
	TEST_ASSERT(navigation.dock(instant = TRUE), "The expedition hull must first dock at the shared bay")
	var/turf/original_flight = get_turf(navigation.flight_berth)
	var/obj/item/blocker = allocate(/obj/item, original_flight)
	// Restrict this test's exterior to two real positions, with the world-edge candidate first.
	for(var/turf/tile as anything in space.reserved_turfs)
		if(get_area(tile) == exterior)
			tile.change_area(exterior, original_areas[tile])
	var/flight_z = original_flight.z
	var/remote_z = run_loc_floor_bottom_left.z
	TEST_ASSERT_NOTEQUAL(flight_z, remote_z, "A virtual site must be on another physical level")
	// x < SHUTTLE_TRANSIT_BORDER is outside every reservation, so these cells have no other owner.
	for(var/anchor_x in list(1, 12))
		for(var/turf/tile as anything in block(locate(anchor_x, 32, flight_z), locate(anchor_x + 1, 34, flight_z)))
			TEST_ASSERT_NULL(SSmapping.used_turfs[tile], "Borrowed flight cells must not belong to another reservation")
			borrow_space(tile, TRUE)
	// Native seams span the entire level. Prepare and later restore both real gate/landing columns.
	for(var/gate_z in list(flight_z, remote_z))
		for(var/turf/tile as anything in block(locate(10, 1, gate_z), locate(11, world.maxy, gate_z)))
			borrow_space(tile)
	virtual_berth = allocate(/obj/docking_port/stationary/overmap_site, locate(10, 32, remote_z))
	var/datum/overmap/site/space/virtual_site = allocate(/datum/overmap/site/space)
	virtual_site.id = "unit_test_virtual_dock"
	virtual_site.name = "Unit test virtual site"
	virtual_site.berth = virtual_berth
	virtual_site.sector_x = navigation.motion.sector_x
	virtual_site.sector_y = navigation.motion.sector_y
	navigation.sites[virtual_site.id] = virtual_site
	SSshuttle.emergency.clear_overmap_bay(home)
	var/deadline = world.time + 10 SECONDS
	UNTIL((!navigation.relocating && !navigation.preparing) || world.time >= deadline)
	TEST_ASSERT(!navigation.relocating && !navigation.preparing, "Service departure must complete")
	TEST_ASSERT_NULL(home.get_docked(), "The shared bay must be physically vacated")
	TEST_ASSERT(!QDELETED(blocker) && get_turf(blocker) == original_flight, "The original flight blocker must stay intact")
	TEST_ASSERT(navigation.select_site(virtual_site.id), "The crew must be able to select a virtual destination after evacuation")
	TEST_ASSERT(navigation.dock(instant = TRUE), "The post-evacuation hull position must permit a real virtual-site seam")
	TEST_ASSERT(navigation.connection.active, "The post-evacuation seam must publish its passages")
	var/obj/item/coin/traveller = allocate(/obj/item/coin, locate(11, 32, flight_z))
	TEST_ASSERT(traveller.Move(locate(10, 32, flight_z)), "The traveller must enter the actual ship-side passage")
	deadline = world.time + 5 SECONDS
	UNTIL(traveller.z == remote_z || world.time >= deadline)
	TEST_ASSERT_EQUAL(get_turf(traveller), locate(10, 32, remote_z), "The published seam must transport the traveller to the virtual site")

/datum/unit_test/overmap_docking/console_sessions/Run()
	var/turf/console_turf = get_turf(ship)
	var/obj/machinery/computer/overmap_navigation/console = allocate(/obj/machinery/computer/overmap_navigation, console_turf)
	console.vessel = ship
	var/mob/living/carbon/human/consistent/pilot = allocate(/mob/living/carbon/human/consistent, get_step(console_turf, NORTH))
	ADD_TRAIT(pilot, TRAIT_PRESERVE_UI_WITHOUT_CLIENT, TRAIT_SOURCE_UNIT_TESTS)
	var/datum/tgui/overmap_chart/pilot_window = allocate(__IMPLIED_TYPE__, pilot, console, "SpaceNavigation")
	pilot_window.process_status()
	TEST_ASSERT_EQUAL(pilot_window.status, UI_INTERACTIVE, "A pilot adjacent to the helm should be able to operate it")

	pilot.forceMove(locate(console_turf.x, console_turf.y + 2, console_turf.z))
	pilot_window.on_message("ready", null, list())
	TEST_ASSERT(pilot_window.closing && !pilot_window.initialized, "A pilot who stepped away before ready must lose the opening chart")

	var/mob/dead/observer/observer = allocate(/mob/dead/observer)
	observer.mock_client = allocate(/datum/client_interface)
	observer.forceMove(get_step(console_turf, NORTH))
	var/datum/tgui/overmap_chart/observer_window = allocate(__IMPLIED_TYPE__, observer, console, "SpaceNavigation")
	observer_window.on_message("ping/reply", null, list())
	TEST_ASSERT(observer_window.initialized && !observer_window.closing, "A pooled chart must accept its authorized observer's handshake")
	TEST_ASSERT_EQUAL(observer_window.status, UI_UPDATE, "An observer nearby should receive helm updates without control")
	TEST_ASSERT(console.ui_act("interface_click", list(), observer_window, observer_window.state), "The UI action should be consumed by the read-only check")

	observer.forceMove(console_turf.z == 1 ? locate(console_turf.x, console_turf.y, 2) : locate(console_turf.x, console_turf.y, 1))
	console.ui_interact(observer, observer_window)
	TEST_ASSERT(observer_window.closing && observer_window.status == UI_CLOSE, "Refreshing after an observer leaves this deck must close the open helm window")

/// The jump effect follows the native drive phases without using the fast star field.
/datum/unit_test/overmap_docking/bluespace_parallax/Run()
	ship.preferred_direction = EAST
	navigation.sector.set_ship_velocity(navigation, 1, 0)
	navigation.update_parallax()
	TEST_ASSERT_EQUAL(hull_area.parallax_movedir, ship.preferred_direction, "Ordinary movement must scroll the stars")
	var/datum/overmap/sector/space/target = allocate(__IMPLIED_TYPE__)
	target.id = "unit_test_jump"
	navigation.jump = allocate(/datum/overmap/operation/jump, navigation, target)
	TEST_ASSERT(navigation.jump.set_phase(HYPERSPACE_WARMUP), "The drive must start warming up")
	TEST_ASSERT_EQUAL(hull_area.parallax_movedir, NONE, "The tunnel must not inherit the star scroll")
	TEST_ASSERT_EQUAL(exterior.space_bluespace_stage, HYPERSPACE_WARMUP, "An outside viewer must share the jump phase")
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_heading, EAST, "Streaks must follow the direction of travel")
	hull_area.space_bluespace_at -= hull_area.space_bluespace_duration / 2
	var/mid_warmup = hull_area.space_bluespace_opacity()
	TEST_ASSERT(mid_warmup > 0 && mid_warmup < hull_area.space_bluespace_target, "The tunnel must fade in gradually during warmup")
	TEST_ASSERT(navigation.jump.set_phase(HYPERSPACE_LAUNCH), "The warmed drive must enter bluespace")
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_from, mid_warmup, "Launch must blend continuously from the current opacity")
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_target, 255, "Flight must cover the normal stars")
	hull_area.space_bluespace_at -= hull_area.space_bluespace_duration
	var/launch_at = hull_area.space_bluespace_at
	TEST_ASSERT(navigation.jump.set_phase(HYPERSPACE_END), "The drive must begin its final effects")
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_at, launch_at, "The exit audio must not restart the tunnel")
	navigation.cancel_jump()
	TEST_ASSERT_EQUAL(exterior.space_bluespace_heading, EAST, "Fading streaks must retain their last heading")
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_opacity(), 255, "Leaving bluespace must start with the fully visible tunnel")
	hull_area.space_bluespace_at -= hull_area.space_bluespace_duration / 2
	var/mid_fade = hull_area.space_bluespace_opacity()
	TEST_ASSERT(mid_fade > 0 && mid_fade < 255, "The tunnel must fade over the restored star field")
	hull_area.space_bluespace_at -= hull_area.space_bluespace_duration
	TEST_ASSERT_EQUAL(hull_area.space_bluespace_opacity(), 0, "The tunnel must disappear after the fade")

/// Exercise one landing and launch at a cardinally rotated berth through native movement.
/datum/unit_test/overmap_docking/planet_flight_picture
	standalone_fixture_berth = TRUE
	var/obj/docking_port/stationary/planet_berth
	var/landing_finished = FALSE
	var/landed = FALSE

/datum/unit_test/overmap_docking/planet_flight_picture/proc/land()
	landed = navigation.dock()
	landing_finished = TRUE

/datum/unit_test/overmap_docking/planet_flight_picture/Destroy()
	qdel(planet_berth, force = TRUE)
	return ..()

/datum/unit_test/overmap_docking/planet_flight_picture/Run()
	var/datum/landing_view_piece/sample = allocate(/datum/landing_view_piece)
	sample.scale.mark(0, 1).mark(10, 1).mark(11, 2)
	sample.sample_animation(0)
	var/list/frames = sample.animation_steps
	TEST_ASSERT_EQUAL(length(frames), 1, "A still interval should be stored as one hold")
	var/list/frame = frames[1]
	TEST_ASSERT_EQUAL(frame[3], 10, "Sharing keyframes must preserve the full hold before motion")
	sample.sample_animation(0)
	TEST_ASSERT(sample.animation_steps == frames, "Every image started in the same tick must reuse the sampled frames")
	sample.sample_animation(11)
	TEST_ASSERT_EQUAL(sample.animation_start[1], 2, "An image starting later must start at the current scale")

	var/turf/corner = space.bottom_left_turfs[1]
	for(var/turf/tile as anything in block(locate(corner.x + 8, corner.y + 1, corner.z), locate(corner.x + 16, corner.y + 8, corner.z)))
		tile.ChangeTurf(/turf/open/floor/plating)
	var/list/berth_tiles = ship.return_ordered_turfs(bay.x, bay.y, bay.z, bay.dir)
	var/turf/marked_ground = berth_tiles[1]
	var/ground_tint = "#6c85a2"
	marked_ground.color = ground_tint
	site.landing = TRUE
	var/datum/overmap/site/space/planet/lava/planet = allocate(/datum/overmap/site/space/planet/lava)
	site.pad_parent = planet
	planet.id = "unit_test_planet"
	// The planet itself must be off the flight level even though the rotated child pad uses the fixture bay.
	planet_berth = new(run_loc_floor_top_right)
	planet.berth = planet_berth
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The fixture needs main propulsion to land")
	navigation.sector.place_ship(navigation, site.sector_x + 150, navigation.motion.sector_y, navigation.motion.heading)
	TEST_ASSERT(!navigation.can_dock(site, navigation.control_revision), "A planet must not be landed on before this ship has surveyed it")
	var/datum/overmap/planet_survey/survey = ship.overmap_ship.get_planet_survey(planet, begin = TRUE)
	// covered and mapped long enough ago; never zero, which reads as not covered
	survey.covered_at = (world.time - 3 MINUTES) || -1
	TEST_ASSERT(navigation.can_dock(site, navigation.control_revision), "A landing must be available on the helm ring")
	navigation.sector.place_ship(navigation, navigation.motion.sector_x + 1, navigation.motion.sector_y, navigation.motion.heading)
	TEST_ASSERT(!navigation.can_dock(site, navigation.control_revision), "A landing past the helm ring must be out of range")
	navigation.sector.place_ship(navigation, site.sector_x, navigation.motion.sector_y, navigation.motion.heading)

	// A generated planet supplies a clearing, then fits a separate native port for the ship.
	var/obj/docking_port/stationary/overmap_berth/standard/planet_pad/clearing = allocate(/obj/docking_port/stationary/overmap_berth/standard/planet_pad, locate(corner.x + 9, corner.y + 2, corner.z))
	clearing.width = 7
	clearing.height = 7
	site.berth = null
	site.loading_map = TRUE
	var/datum/overmap/operation/berth/approach/approach = new(navigation, site)
	TEST_ASSERT(approach.begin() && approach.start_clock(2 MINUTES), "The approach must own its planetary view")
	var/datum/overmap/planet_flight/flight = approach.planet_flight
	TEST_ASSERT_NOTNULL(navigation.planet_hover, "The disk must already be visible when the map is still loading")
	TEST_ASSERT(!flight.descent && !navigation.entry_heat(), "Atmospheric entry must wait for the terrain")
	// the orbital zoom is planned once: it grows, then barely creeps on while the descent waits to take over
	var/datum/landing_track/zoom = navigation.planet_hover.size
	var/opening_scale = zoom.at(world.time)
	TEST_ASSERT(zoom.at(world.time + 14 SECONDS) > opening_scale, "The planet must grow on the orbital approach")
	var/settled = zoom.at(world.time + 20 SECONDS)
	var/later = zoom.at(world.time + 50 SECONDS)
	TEST_ASSERT(later > settled, "The ship must not hang still while the descent waits for its ground")
	TEST_ASSERT((later - settled) / 30 < 0.02, "The planet must close in too slowly for the descent's handover to jerk")
	approach.started -= 2 MINUTES
	flight.next_zoom = 0
	TEST_ASSERT(!flight.update(), "Passing the estimated load time cannot start atmosphere against an unbuilt planet")
	site.berth = clearing
	site.loading_map = FALSE
	flight.update()
	TEST_ASSERT_NOTNULL(clearing.active_berth, "The first approach must fit the real ship into the generated clearing")
	TEST_ASSERT_EQUAL(flight.berth, clearing.active_berth, "The picture must use the physical port under the ship")
	approach.finish()
	clearing.clear_berth()
	site.berth = bay

	approach = new(navigation, site)
	TEST_ASSERT(approach.begin() && approach.start_clock(2 MINUTES), "The loaded landing must have its own scene")
	var/datum/landing_animation/descent = approach.planet_flight?.descent
	TEST_ASSERT_NOTNULL(descent?.inside_view, "A planetary descent must use the full inside view")
	TEST_ASSERT_EQUAL(descent.inside_view.palette.heat, "#ff8a3c", "A lava planet must use the imported volcanic palette")
	descent.start(12 SECONDS, navigation.take_planet_hover())
	descent.show_shadow()
	descent.show_proxies()
	var/obj/effect/abstract/landing_proxy/cancelled = descent.proxy
	TEST_ASSERT_NOTNULL(cancelled, "A descent must have a proxy visible from the ground")
	TEST_ASSERT_NOTNULL(descent.shadow, "A descent must cast a blurred shadow on the berth")
	TEST_ASSERT(!cancelled.density && cancelled.mouse_opacity == MOUSE_OPACITY_TRANSPARENT, "The picture cannot obstruct or intercept gameplay")
	var/datum/landing_view/descent/cancelled_view = descent.inside_view
	approach.finish()
	TEST_ASSERT(QDELETED(cancelled) && cancelled_view.ended, "Cancelling must clear the ground picture and fade the crew's view")
	var/deadline = world.time + 3 SECONDS
	UNTIL(QDELETED(cancelled_view) || world.time >= deadline)
	TEST_ASSERT(QDELETED(cancelled_view), "A cancelled descent must release its view after fading")

	INVOKE_ASYNC(src, PROC_REF(land))
	deadline = world.time + 5 SECONDS
	UNTIL(navigation.berth_operation?.planet_flight?.descent || landing_finished || world.time >= deadline)
	approach = navigation.berth_operation
	descent = approach?.planet_flight?.descent
	TEST_ASSERT_NOTNULL(descent, "A second approach needs its own scene")
	// The ground pictures are built in a tenth of each tick beside the game: about 25 seconds on a test runner, not a contract.
	var/picture_wait = 60 SECONDS
	deadline = world.time + picture_wait
	UNTIL(!descent.inside_view.ground_jobs || world.time >= deadline)
	TEST_ASSERT(!descent.inside_view.ground_jobs, "Atmospheric entry must have its complete view ready")
	approach.started -= 14 SECONDS
	TEST_ASSERT(!approach.planet_flight.update() && descent.touchdown_time > world.time, "Readiness must start the atmospheric sequence before allowing the move")
	TEST_ASSERT(!navigation.entry_heat(), "The hull must stay calm before the entry sparks")
	var/touchdown = descent.touchdown_time
	descent.touchdown_time = world.time + 12 SECONDS
	TEST_ASSERT(navigation.entry_heat() > 0, "The hull shakes in the donor's entry interval")
	descent.touchdown_time = touchdown
	descent.show_proxies()
	TEST_ASSERT(!navigation.dock(instant = TRUE), "A second order cannot take over an active planetary approach")
	deadline = touchdown + 15 SECONDS
	UNTIL(landing_finished || world.time >= deadline)
	TEST_ASSERT(landed, "The pictured approach must complete its own native landing")
	TEST_ASSERT_EQUAL(ship.get_docked(), bay, "The real hull must land at the photographed berth")
	TEST_ASSERT(descent.frozen && descent.landed && QDELETED(descent.inside_view), "Touchdown must hand the view over to the real world")
	deadline = world.time + 4 SECONDS
	UNTIL(QDELETED(descent) || world.time >= deadline)
	TEST_ASSERT(QDELETED(descent), "The landing proxy must finish fading after touchdown")

	var/datum/overmap/operation/berth/departure/departure = new(navigation, site, site.berth_reservation)
	TEST_ASSERT(departure.begin() && departure.start_clock(1 MINUTES), "Ascent must own the launch picture")
	var/datum/landing_view/ascent/ascent = navigation.planet_ascent
	TEST_ASSERT_NOTNULL(ascent, "Ascent must prepare the real terrain beside the hull")
	var/turf/covered = ascent.berth_turfs[1]
	TEST_ASSERT(isfloorturf(covered) && ship.docking_surfaces[covered], "The rotated berth must conceal real ground beneath the hull")
	deadline = world.time + picture_wait
	UNTIL(!ascent.ground_jobs || world.time >= deadline)
	TEST_ASSERT(!ascent.ground_jobs, "The full launch picture must be ready while the hull is still on the ground")
	TEST_ASSERT(navigation.relocate(navigation.flight_berth), "The real hull must be able to depart the photographed berth")
	TEST_ASSERT_EQUAL(ship.get_docked(), navigation.flight_berth, "The native departure must reach the flight berth")
	TEST_ASSERT(ship.launched_before_cleanup, "The new view must attach before native docking cleanup can expose a frame of empty space")
	TEST_ASSERT(ascent.liftoff && length(ascent.close.parts), "The ascent must switch to the original ground in the move tick")
	var/turf/revealed = locate(covered.x, covered.y, covered.z)
	TEST_ASSERT_EQUAL(revealed.color, ground_tint, "The original ground beneath the hull must now be exposed")
	var/found_under_hull = FALSE
	for(var/list/part as anything in ascent.close.parts)
		var/mutable_appearance/group = part[1]
		for(var/mutable_appearance/tile_picture as anything in group.overlays)
			if(tile_picture.color == ground_tint)
				found_under_hull = TRUE
	TEST_ASSERT(found_under_hull, "The close-up picture must contain the exact tile that the hull concealed")
	departure.finish()
	TEST_ASSERT(!QDELETED(ascent) && !navigation.berth_operation, "Completing the manoeuvre must allow the ascent to finish playing")
	ascent.finish()
	deadline = world.time + 3 SECONDS
	UNTIL(QDELETED(ascent) || world.time >= deadline)
	TEST_ASSERT(QDELETED(ascent), "Ascent must release its flight pictures after the animation")
	TEST_ASSERT(isnull(navigation.planet_ascent), "The completed animation must clear its navigation reference")

/// Probes fly the server's ballistics and cover both faces; the planet is mapped only once built, and a landing waits for the pilot's pad.
/datum/unit_test/overmap_docking/planet_survey/Run()
	// thrown from the launcher at the bottom of the orbit at the middle of the face
	var/list/centre = overmap_survey_flight(0, 0, 0.5)
	var/list/impact = centre[3]
	TEST_ASSERT_NOTNULL(impact, "A probe aimed at the middle of the face must strike the planet")
	TEST_ASSERT(impact[3] > 0, "A probe thrown at the front face must strike the front face")
	TEST_ASSERT(abs(impact[1] ** 2 + impact[2] ** 2 + impact[3] ** 2 - 1) < 0.001, "A probe must strike the planet's surface")
	TEST_ASSERT(impact[3] > 0.99, "A probe thrown at half power must strike where it was aimed")
	var/list/path = centre[1]
	var/list/midway = path[round(length(path) / 2)]
	TEST_ASSERT(midway[1] > 0.1, "A probe's flight must bend along the orbit, to the right of a straight throw")
	var/list/weak = overmap_survey_flight(0, 0, 0)
	var/list/strong = overmap_survey_flight(0, 0, 1)
	var/list/weak_impact = weak[3]
	var/list/strong_impact = strong[3]
	TEST_ASSERT(weak_impact && strong_impact && strong_impact[2] - weak_impact[2] > 0.1, "A weaker throw must fall short of the aim and a stronger one carry past it")
	var/list/wide = overmap_survey_flight(2.4, 2.4, 1)
	TEST_ASSERT_NULL(wide[3], "A full-power probe thrown wide of the planet must miss")

	var/datum/overmap/site/space/planet/lava/planet = allocate(/datum/overmap/site/space/planet/lava)
	planet.id = "unit_test_survey"
	planet.berth = bay
	planet.sector_x = navigation.motion.sector_x
	planet.sector_y = navigation.motion.sector_y
	navigation.sites[planet.id] = planet
	TEST_ASSERT_EQUAL(navigation.survey_target(), planet, "A stopped ship beside a charted planet must be able to survey it")
	var/datum/overmap/planet_survey/survey = ship.overmap_ship.get_planet_survey(planet, begin = TRUE)
	TEST_ASSERT(survey.launch(0, 0, 0.5, FALSE), "The launcher must fire")
	TEST_ASSERT(!survey.launch(0, 0, 0.5, FALSE), "The launcher must reload between probes")
	// one probe on each axis and each octant reads the whole sphere
	for(var/x in -1 to 1)
		for(var/y in -1 to 1)
			for(var/z in -1 to 1)
				if(x || y || z)
					var/norm = sqrt(x * x + y * y + z * z)
					survey.land("unit_test", list(x / norm, y / norm, z / norm))
	TEST_ASSERT(survey.coverage >= 0.9, "Probes all round must cover the planet")
	TEST_ASSERT(survey.covered_at && survey.efficient, "Covering both faces within the probe budget must start an efficient mapping")
	TEST_ASSERT(!survey.mapped(), "Mapping must take its time")
	survey.covered_at = (world.time - 3 MINUTES) || -1
	planet.loading_map = TRUE
	TEST_ASSERT(!survey.mapped(), "Mapping cannot finish before the planet is built")
	planet.loading_map = FALSE
	TEST_ASSERT(survey.mapped(), "Mapping must finish once its time has passed on a built planet")

	// a ship has only so many probes for a planet
	var/datum/overmap/planet_survey/spent = new(ship.overmap_ship, planet)
	for(var/shot in 1 to 14)
		spent.next_launch = 0
		spent.flights.Cut()
		TEST_ASSERT(spent.launch(0, 0, 0.5, FALSE), "Probe [shot] of fourteen must launch")
	spent.next_launch = 0
	spent.flights.Cut()
	TEST_ASSERT(!spent.launch(0, 0, 0.5, FALSE), "A fifteenth probe must not launch")
	// what a partial survey tells, and when it may be mapped
	spent.coverage = 0.4
	var/list/partial = spent.facts()
	TEST_ASSERT(partial["atmosphere"] && !partial["ore"], "Two fifths of the planet must show its air but not its ore")
	TEST_ASSERT(!spent.begin_mapping(), "Two fifths of the planet must be too little to map")
	spent.coverage = 0.5
	TEST_ASSERT(spent.begin_mapping(), "Half the planet must be enough to map")
	qdel(spent)

	planet.survey_map = list("pads" = list(list(0.1, 0.1, 0.2, 0.2, FALSE, TRUE)))
	navigation.selected_site_id = planet.id
	TEST_ASSERT_NULL(navigation.selected_docking_site(), "A surveyed planet must wait for the pilot to choose a pad")
	TEST_ASSERT(!navigation.choose_landing_pad(2), "A pad the planet does not have cannot be chosen")
	TEST_ASSERT(navigation.choose_landing_pad(1), "The pilot must be able to choose a free pad")
	TEST_ASSERT_EQUAL(navigation.selected_docking_site(), planet, "The chosen pad must be the landing site")
	var/list/pads = navigation.landing_pad_data(planet)
	TEST_ASSERT(length(pads) == 1 && pads[1]["chosen"], "The helm must show the chosen pad")
	TEST_ASSERT_EQUAL(pads[1]["label"], "у входа в пещеры", "A pad beside a cave entrance must say so")
	planet.berth = null
	navigation.selected_site_id = site.id

/// Both crews chart the same world independently and compete for the same physical pad.
/datum/unit_test/overmap_docking/planet_survey_crews
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/planet_survey_crews/proc/complete_survey(datum/overmap/planet_survey/survey, face)
	for(var/list/impact as anything in list(list(0, 0, face), list(0, 0, -face), list(0, 1, 0), list(0, -1, 0), list(1, 0, 0), list(-1, 0, 0)))
		survey.read_ground(impact)
	TEST_ASSERT(survey.begin_mapping(), "Probe coverage on the six axes must qualify this crew for mapping")
	survey.covered_at = (world.time - 3 MINUTES) || -1

/datum/unit_test/overmap_docking/planet_survey_crews/Run()
	var/datum/overmap/site/space/planet/planet = allocate(/datum/overmap/site/space/planet)
	planet.id = "shared_survey_planet"
	planet.berth = bay
	planet.survey_map = list("pads" = list(list(0, 0, 1, 1)))
	ship_sector.sites[planet.id] = planet
	navigation.selected_site_id = planet.id
	host_navigation.selected_site_id = planet.id
	var/datum/overmap/planet_survey/first = ship.overmap_ship.get_planet_survey(planet, begin = TRUE)
	complete_survey(first, 1)
	TEST_ASSERT(navigation.choose_landing_pad(1), "A crew with a completed map can select its pad")
	TEST_ASSERT_NULL(host_navigation.landing_pad_data(planet), "Another crew must not receive the first survey")
	TEST_ASSERT(!host_navigation.choose_landing_pad(1), "Knowing the pad number must not bypass surveying")
	var/datum/overmap/planet_survey/second = host_ship.overmap_ship.get_planet_survey(planet, begin = TRUE)
	complete_survey(second, -1)
	TEST_ASSERT(first.hits != second.hits && first.hits[1][3] != second.hits[1][3], "Crews must retain independent probe hits")
	TEST_ASSERT(host_navigation.choose_landing_pad(1), "The second survey grants its own pilot access")
	var/datum/overmap/berth_reservation/claim = planet.reserve_berth(navigation, navigation)
	TEST_ASSERT_NOTNULL(claim, "The first crew can reserve the physical pad")
	TEST_ASSERT_NULL(host_navigation.selected_docking_site(), "The second pilot must see the shared reservation")
	claim.release(navigation)
	TEST_ASSERT_EQUAL(host_navigation.selected_docking_site(), planet, "Releasing the berth restores the second pilot's selection")

/// Exercise the board, its published destination and the salvage step on two registered sector charts.
/area/ruin/space/unit_test_expedition_contract
	area_flags_mapping = NONE

/datum/unit_test/expedition_ruin_contract
	var/datum/overmap/sector/space/local_sector
	var/datum/overmap/sector/space/foreign_sector
	var/datum/expedition_contract_board/board
	var/turf/ruin_floor
	var/area/original_area
	var/obj/docking_port/stationary/port

/datum/unit_test/expedition_ruin_contract/Destroy()
	SSovermap.unregister_sector(local_sector)
	SSovermap.unregister_sector(foreign_sector)
	if(ruin_floor && original_area)
		ruin_floor.change_area(get_area(ruin_floor), original_area)
	if(board)
		QDEL_LIST(board.customers)
	if(port)
		qdel(port, force = TRUE)
	return ..()

/datum/unit_test/expedition_ruin_contract/proc/publish_main(datum/overmap/site/space/planet/planet)
	RETURN_TYPE(/datum/expedition_contract)
	var/datum/expedition_contract/survey/main = allocate(/datum/expedition_contract/survey)
	main.setup(board.customers[1], planet)
	main.id = "main-[length(board.contracts)]"
	board.contracts[main.id] = main
	board.offer_side(main, planet)
	if(main.side_order)
		allocated += main.side_order
	return main

/datum/unit_test/expedition_ruin_contract/proc/load_ruin(datum/overmap/site/space/ruin/site)
	site.berth = port
	site.territory = new /datum/overmap/site_territory(ruin_floor.z, list(ruin_floor.x, ruin_floor.y, ruin_floor.z, ruin_floor.x, ruin_floor.y, ruin_floor.z))
	return TRUE

/datum/unit_test/expedition_ruin_contract/proc/chart_ruin(datum/overmap/sector/space/sector, id, distance)
	RETURN_TYPE(/datum/overmap/site/space/ruin)
	var/datum/overmap/site/space/ruin/site = new
	site.id = id
	site.sector_x = distance
	site.sector_y = 0
	site.map_loader = CALLBACK(src, PROC_REF(load_ruin), site)
	sector.sites[id] = site
	return site

/datum/unit_test/expedition_ruin_contract/Run()
	local_sector = allocate(/datum/overmap/sector/space)
	foreign_sector = allocate(/datum/overmap/sector/space)
	local_sector.id = "ruin_contract_sector"
	foreign_sector.id = "ruin_contract_neighbor"
	TEST_ASSERT(SSovermap.register_sector(local_sector) && SSovermap.register_sector(foreign_sector), "Both charts must be registered")
	board = allocate(/datum/expedition_contract_board)
	ruin_floor = run_loc_floor_bottom_left
	original_area = get_area(ruin_floor)
	var/area/ruin/space/unit_test_expedition_contract/ruin_area = new
	allocated += ruin_area
	ruin_floor.change_area(original_area, ruin_area)
	port = allocate(/obj/docking_port/stationary, ruin_floor)
	var/obj/item/disk/data/find = allocate(/obj/item/disk/data, ruin_floor)
	var/datum/overmap/site/space/planet/planet = new
	planet.id = "contract_planet"
	planet.sector_x = 0
	planet.sector_y = 0
	local_sector.sites[planet.id] = planet
	var/datum/overmap/site/space/ruin/foreign = chart_ruin(foreign_sector, "same-id", 1)
	planet.generator = allocate(/datum/map_generator/expedition_barren, 332)
	var/datum/expedition_contract/main = publish_main(planet)
	TEST_ASSERT_NULL(main.side_order, "Foreign ruins must not justify publishing a side order for an ungenerated planet")
	TEST_ASSERT_EQUAL(length(board.contracts), 1, "Only the main order may appear in the journal")
	TEST_ASSERT(planet.awaits_map() && !planet.loading_map && !planet.berth, "Offering an order must not start generating a surface")
	QDEL_NULL(planet.generator)
	planet.berth = port
	main = publish_main(planet)
	TEST_ASSERT(!main.side_order && board.serial == 0, "A loaded planet with no local ruin must not consume a side order ID")
	chart_ruin(local_sector, "further", 30)
	var/datum/overmap/site/space/ruin/near = chart_ruin(local_sector, foreign.id, 10)
	main = publish_main(planet)
	var/datum/expedition_contract/side/side = main.side_order
	TEST_ASSERT_NOTNULL(side, "The board must publish the local alternative")
	TEST_ASSERT(side.target_id == near.id && side.target_x == near.sector_x, "Pick the closest eligible local ruin despite a closer foreign ruin")
	var/mob/living/carbon/human/operator = allocate(/mob/living/carbon/human/consistent)
	TEST_ASSERT(main.accept(operator), "The side order is activated with the main order")
	foreign.load_map()
	TEST_ASSERT_EQUAL(length(side.bound), 0, "An identically named foreign destination cannot trigger placement")
	near.load_map()
	TEST_ASSERT_EQUAL(length(side.bound), 1, "Loading the chosen native footprint must bind one item")
	TEST_ASSERT_EQUAL(side.bound[1], find, "Prefer the real salvage item already present")
	var/datum/expedition_contract_step/salvage/step = side.steps[1]
	step.activate()
	near.on_map_loaded()
	TEST_ASSERT_EQUAL(length(side.bound), 1, "Repeated activation and load signals must preserve the original binding")
	planet.loaded_ruin_bounds = list(near.territory.footprint)
	main = publish_main(planet)
	TEST_ASSERT_EQUAL(main.side_order?.target_id, planet.id, "The planet's own usable ruin has priority over both charted alternatives")
	main.accept(operator)
	TEST_ASSERT_EQUAL(length(main.side_order.bound), 1, "Activation after ruin completion must place the item immediately")
	TEST_ASSERT_NOTEQUAL(main.side_order.bound[1], find, "Two active orders must not claim the same find")
	allocated += main.side_order.bound[1]
