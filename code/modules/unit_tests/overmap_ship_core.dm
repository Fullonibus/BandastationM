/** Swap the fixture in place so restoring the real home sector also preserves chart order. */
/datum/controller/subsystem/overmap/proc/replace_test_sector(sector_id, datum/overmap/sector/space/replacement)
	. = get_sector(sector_id)
	if(replacement)
		sectors_by_id[sector_id] = replacement
	else
		sectors_by_id -= sector_id

/// A borrowed chart, an enumeration snapshot and an old ID holder cannot change sector membership.
/datum/unit_test/overmap_ship_registry/Run()
	var/datum/overmap/sector/chart = allocate(__IMPLIED_TYPE__)
	var/datum/overmap/navigation/first = allocate(__IMPLIED_TYPE__)
	var/datum/overmap/navigation/second = allocate(__IMPLIED_TYPE__)
	TEST_ASSERT(chart.bind_geography(first), "A navigator must be able to borrow the chart before registration.")
	TEST_ASSERT_NULL(chart.get_ship_navigation("first"), "Borrowing the chart must not publish the navigator.")
	TEST_ASSERT(chart.register("first", first) && chart.register("second", second), "The sector must accept independent navigators under their own IDs.")
	var/list/ids = chart.get_ship_ids()
	var/list/navigators = chart.get_ship_navigations()
	TEST_ASSERT(compare_list(ids, list("first", "second")) && compare_list(navigators, list(first, second)), "Both snapshots must preserve registration order.")
	ids.Cut()
	navigators.Cut()
	TEST_ASSERT_EQUAL(chart.ship_count(), 2, "Clearing snapshots must leave both registrations intact.")
	TEST_ASSERT(length(chart.get_ship_ids()) == 2 && length(chart.get_ship_navigations()) == 2, "Other callers must still enumerate both registrations.")
	TEST_ASSERT(chart.has_ship_navigation("first", first) && chart.has_ship_navigation("second", second), "Each navigator must remain registered under its own ID.")
	TEST_ASSERT(chart.unregister(first) && chart.unregister(second) && chart.register("first", second), "A released ID must accept its next owner.")
	chart.withdraw_navigation("first", first)
	TEST_ASSERT(!chart.has_ship_navigation("first", first) && chart.get_ship_navigation("first") == second, "A stale withdrawal must preserve the new owner of the ID.")

/// A built frame registers through the matching core and makes its first ordinary departure.
/datum/unit_test/overmap_ship_core
	/// The core and declared ship class expected for this frame.
	var/core_type = /obj/machinery/computer/overmap_ship_core
	/// Vessel class assigned by the registered core.
	var/expected_class = "small"
	/// Extents of the native test frame.
	var/frame_width = 4
	var/frame_height = 4
	/// Player-built hull created by the core.
	var/obj/docking_port/mobile/overmap_ship/player/ship
	/// The synthetic construction area must stop counting as a station after the test.
	var/datum/space_level/station_level
	/// The native frame owns turf registrations that must be removed before deletion.
	var/datum/shuttle_frame/frame
	/// Original sector, restored when the test finishes.
	var/datum/overmap/sector/space/home/original_sector
	/// Isolated home sector for the commissioning attempt.
	var/datum/overmap/sector/space/home/sector
	/// Native ID counters persist after a test port is deleted.
	var/list/stationary_ids
	/// Native ID counters persist after a test ship is deleted.
	var/list/mobile_ids
	/// Builder moved away by the native frame conversion signal in the rejected-registration case.
	var/mob/living/builder_to_move

/datum/unit_test/overmap_ship_core/proc/leave_construction_site()
	SIGNAL_HANDLER
	builder_to_move.forceMove(run_loc_floor_bottom_left)

/datum/unit_test/overmap_ship_core/Run()
	stationary_ids = SSshuttle.assoc_stationary.Copy()
	mobile_ids = SSshuttle.assoc_mobile.Copy()
	sector = allocate(/datum/overmap/sector/space/home)
	sector.ready = TRUE
	original_sector = SSovermap.replace_test_sector(sector.id, sector)
	station_level = SSmapping.add_new_zlevel("Ship core test station", list(ZTRAIT_STATION = TRUE))
	var/station_z = station_level.z_value
	var/hatch_x = 4 + frame_width - 1
	var/list/frame_turfs = list()
	for(var/turf/tile as anything in block(locate(4, 4, station_z), locate(hatch_x, 4 + frame_height - 1, station_z)))
		frame_turfs += tile.ChangeTurf(/turf/open/floor/plating, /turf/open/space)
	frame = allocate(/datum/shuttle_frame, frame_turfs)
	var/turf/origin = locate(4, 4, station_z)
	var/obj/machinery/computer/overmap_ship_core/core = allocate(core_type, origin)
	var/mob/living/carbon/human/consistent/builder = allocate(/mob/living/carbon/human/consistent, locate(5, 4, station_z))
	var/obj/machinery/door/airlock/overmap_docking/ship/hatch = allocate(/obj/machinery/door/airlock/overmap_docking/ship, locate(hatch_x, 5, station_z))
	hatch.setDir(WEST)
	TEST_ASSERT_NULL(core.commission(builder), "An inward hatch must prevent registering a new hull")
	TEST_ASSERT_NULL(SSshuttle.get_containing_shuttle(core), "A rejected frame must remain unregistered")
	hatch.setDir(EAST)
	var/obj/machinery/computer/overmap_navigation/helm = allocate(/obj/machinery/computer/overmap_navigation, locate(4, 5, station_z))
	var/obj/machinery/power/shuttle_engine/engine = allocate(/obj/machinery/power/shuttle_engine, locate(4, 6, station_z))
	engine.anchored = TRUE
	engine.on_construction(builder)
	engine.engine_state = initial(engine.engine_state)
	var/turf/vacuum = locate(hatch_x + 1, 5, station_z)
	var/area/station_vacuum = get_area(vacuum)
	var/obj/docking_port/mobile/overmap_ship/player/converted_hull
	var/obj/docking_port/stationary/construction_berth
	if(type == /datum/unit_test/overmap_ship_core)
		builder_to_move = builder
		RegisterSignal(origin, COMSIG_TURF_ADDED_TO_SHUTTLE, PROC_REF(leave_construction_site))
		var/obj/docking_port/mobile/result = core.commission(builder)
		UnregisterSignal(origin, COMSIG_TURF_ADDED_TO_SHUTTLE)
		builder_to_move = null
		ship = SSshuttle.get_containing_shuttle(core)
		TEST_ASSERT_NULL(result, "Leaving during frame conversion must cancel overmap registration.")
		TEST_ASSERT_NOTNULL(ship, "A converted native hull must survive rejected registration for a retry.")
		converted_hull = ship
		construction_berth = ship.get_docked()
		TEST_ASSERT(istype(construction_berth, /obj/docking_port/stationary/overmap_construction), "The rejected hull must retain its native construction berth.")
		TEST_ASSERT_NULL(sector.get_ship(ship.shuttle_id), "An abandoned frame must not be published to the sector.")
		TEST_ASSERT_NULL(ship.overmap_ship, "Rejected registration must release the candidate entity.")
		TEST_ASSERT_EQUAL(helm.vessel, ship, "The installed helm remains wired to the unpublished native hull.")
		TEST_ASSERT(!length(helm.ui_static_data(builder)), "An unpublished hull cannot expose a navigation chart.")
		builder.forceMove(locate(5, 4, station_z))
	ship = core.commission(builder)
	if(!ship)
		ship = SSshuttle.get_containing_shuttle(core)
		TEST_FAIL("A completed native frame with an outward hatch must register")
		return
	TEST_ASSERT_EQUAL(get_area(vacuum), station_vacuum, "Registering a ship must preserve station vacuum")
	TEST_ASSERT_EQUAL(ship.ship_class, expected_class, "The core must register the hull with its declared ship class")
	TEST_ASSERT_EQUAL(helm.vessel, ship, "Registration must connect the built helm")
	TEST_ASSERT_EQUAL(length(ship.engine_list), 1, "Registration must link the built engine exactly once")
	if(converted_hull)
		TEST_ASSERT_EQUAL(ship, converted_hull, "Retry must register the same native hull.")
		TEST_ASSERT_EQUAL(ship.get_docked(), construction_berth, "Retry must preserve the frame's original berth.")
	var/datum/overmap/ship/entity = sector.get_ship(ship.shuttle_id)
	TEST_ASSERT_NOTNULL(entity, "Commissioning must publish the ship under its native instance ID.")
	TEST_ASSERT_EQUAL(entity, ship.overmap_ship, "The native port and sector must expose the same ship.")
	var/datum/overmap/navigation/space/navigation = ship.get_navigation()
	TEST_ASSERT_NOTNULL(navigation?.docked, "The new hull must start at its private construction berth")
	var/datum/overmap/berth_reservation/claim = navigation.docked.berth_reservation
	TEST_ASSERT(claim && claim.site == navigation.docked && claim.holder == navigation && claim.phase == "occupied", "The already built hull must own its initial physical berth.")
	TEST_ASSERT_NOTEQUAL(navigation.flight_berth.z, station_z, "The flight berth must be on a dedicated level")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The commissioned hull must have its fitted engine")
	TEST_ASSERT(navigation.depart(instant = TRUE), "The new hull must be able to take off through normal navigation")
	TEST_ASSERT(QDELETED(claim), "The first native departure must release the construction claim.")
	TEST_ASSERT_EQUAL(get_turf(ship), get_turf(navigation.flight_berth), "The first departure must move the hull to its flight level")
	TEST_ASSERT_NULL(locate(/obj/docking_port/stationary/overmap_construction) in origin, "Departure must release the temporary construction berth")

/// A complete 475-tile M hull can register even above the ordinary shuttle construction cap.
/datum/unit_test/overmap_ship_core/medium
	core_type = /obj/machinery/computer/overmap_ship_core/medium
	expected_class = "medium"
	frame_width = 19
	frame_height = 25

/datum/unit_test/overmap_ship_core/Destroy()
	if(frame)
		frame.remove_turfs(frame.turfs.Copy())
		frame = null
	if(!QDELETED(ship))
		qdel(ship, force = TRUE)
	ship = null
	if(sector)
		SSovermap.replace_test_sector(sector.id, original_sector)
		sector = null
	if(station_level)
		var/station_z = station_level.z_value
		station_level.traits -= ZTRAIT_STATION
		var/list/station_levels = SSmapping.z_trait_levels[ZTRAIT_STATION]
		station_levels -= list(station_z)
		GLOB.station_levels_cache[station_z] = null
		station_level = null
	if(stationary_ids)
		SSshuttle.assoc_stationary = stationary_ids
	if(mobile_ids)
		SSshuttle.assoc_mobile = mobile_ids
	return ..()

/// Physically moving chart consoles between real hulls transfers the display and radar subscriptions.
/datum/unit_test/overmap_docking/console_rebinding
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/console_rebinding/Run()
	var/list/consoles = list(
		allocate(/obj/machinery/computer/overmap_navigation, get_turf(ship)),
		allocate(/obj/machinery/computer/overmap_weapon_console, get_turf(ship)),
		allocate(/obj/machinery/computer/overmap_drop_pod_console, get_turf(ship)),
	)
	for(var/obj/machinery/computer/overmap_ship_console/console as anything in consoles)
		console.on_construction(null)
		TEST_ASSERT_EQUAL(console.current_vessel(), ship, "A chart console built on an existing hull must be usable.")
		console.forceMove(get_turf(host_ship))
		console.connect_to_shuttle(FALSE, host_ship)
		console.connect_to_shuttle(FALSE, host_ship)
		TEST_ASSERT_EQUAL(console.current_vessel(), host_ship, "Native re-linking must switch the physical hull.")
	TEST_ASSERT_EQUAL(length(ship.overmap_consoles), 0, "The previous hull must lose every chart subscription.")
	TEST_ASSERT_EQUAL(length(ship.radar_consoles), 0, "The previous hull must lose its receiver.")
	TEST_ASSERT_EQUAL(length(host_ship.overmap_consoles), 3, "Repeating native linkup must preserve one subscription per console.")
	TEST_ASSERT_EQUAL(length(host_ship.radar_consoles), 1, "Only the navigation console supplies the receiving hull's radar.")
	var/obj/machinery/computer/overmap_ship_console/helm = consoles[1]
	qdel(helm)
	TEST_ASSERT_EQUAL(length(host_ship.radar_consoles), 0, "Dismantling the helm withdraws its radar.")
	TEST_ASSERT_EQUAL(length(host_ship.overmap_consoles), 2, "Dismantling a console withdraws its chart subscription.")
	qdel(host_ship, force = TRUE)
	for(var/obj/machinery/computer/overmap_ship_console/remaining as anything in consoles - helm)
		TEST_ASSERT_NULL(remaining.vessel, "Removing a native port must disconnect its surviving consoles.")
