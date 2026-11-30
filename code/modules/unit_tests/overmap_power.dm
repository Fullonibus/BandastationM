/// A powered compartment and an unmetered engine bay on the same real hull.
/datum/unit_test/overmap_docking/power
	abstract_type = /datum/unit_test/overmap_docking/power

/datum/unit_test/overmap_docking/power/New()
	..()
	hull_area.requires_power = TRUE
	hull_area.power_equip = FALSE
	var/area/shuttle/overmap_ship/engine_bay = new /area/shuttle/overmap_ship/unit_test_docking
	allocated += engine_bay
	engine_bay.requires_power = FALSE
	var/turf/bay_tile = get_step(ship, NORTH)
	bay_tile.change_area(get_area(bay_tile), engine_bay)
	ship.shuttle_areas[engine_bay] = TRUE
	navigation.sector.set_ship_velocity(navigation, 1, 0)

/// An unmetered engine bay cannot energize the emergency thrusters of a dead ship grid.
/datum/unit_test/overmap_docking/power/dead_grid

/datum/unit_test/overmap_docking/power/dead_grid/Run()
	TEST_ASSERT(!navigation.command_emergency_brake(), "An unmetered engine bay must not let a hull with a dead equipment grid engage emergency braking")

/// Losing equipment power after the brake order leaves only passive hull drag.
/datum/unit_test/overmap_docking/power/grid_loss

/datum/unit_test/overmap_docking/power/grid_loss/Run()
	hull_area.power_equip = TRUE
	TEST_ASSERT(navigation.command_emergency_brake(), "A live equipment grid must allow emergency braking")
	var/list/powered_step = navigation.propulsion_step(1, 0)
	var/powered_velocity = powered_step[3]
	hull_area.power_equip = FALSE
	var/list/unpowered_step = navigation.propulsion_step(1, 0)
	var/unpowered_velocity = unpowered_step[3]
	navigation.emergency_braking = FALSE
	var/list/passive_step = navigation.propulsion_step(1, 0)
	TEST_ASSERT_EQUAL(unpowered_velocity, passive_step[3], "An existing emergency-brake order must fall back to passive drag when the equipment grid loses power")
	TEST_ASSERT(unpowered_velocity > powered_velocity, "Live emergency thrusters must decelerate the hull more than passive drag")

/// Hulls entirely configured for unmetered power retain their native free-power behaviour.
/datum/unit_test/overmap_docking/unmetered_power

/datum/unit_test/overmap_docking/unmetered_power/Run()
	hull_area.power_equip = FALSE
	navigation.sector.set_ship_velocity(navigation, 1, 0)
	var/list/passive_step = navigation.propulsion_step(1, 0)
	var/passive_velocity = passive_step[3]
	TEST_ASSERT(navigation.command_emergency_brake(), "A hull without any metered compartments must retain free emergency-thruster power")
	var/list/powered_step = navigation.propulsion_step(1, 0)
	TEST_ASSERT(powered_step[3] < passive_velocity, "The free-power hull must actually gain emergency-thruster deceleration")

/// A powered helm's limited forecast and its physical exterior must follow the same sector step.
/datum/unit_test/overmap_docking/sector_flight/Run()
	var/datum/overmap/sector/space/chart = navigation.sector
	navigation.sites.Cut()
	navigation.selected_site_id = null
	navigation.prepared_site = null
	ship.measure_hull()
	var/datum/overmap/sector/space/other = allocate(__IMPLIED_TYPE__)
	var/datum/overmap/motion/state = navigation.motion
	var/start_x = state.sector_x
	var/start_y = state.sector_y
	var/heading = state.heading
	var/timestamp = state.last_update
	TEST_ASSERT(!other.place_ship(navigation, start_x + 10, start_y + 20, heading + 90), "A different sector cannot place the hull.")
	TEST_ASSERT(!other.set_ship_velocity(navigation, 3, 4) && !other.start_motion_interval(navigation, timestamp + 1), "A different sector cannot change the impulse or the flight clock.")
	TEST_ASSERT(state.sector_x == start_x && state.sector_y == start_y && state.heading == heading && state.last_update == timestamp, "A rejected placement must preserve the pose and its timestamp.")
	TEST_ASSERT(state.velocity_x == 0 && state.velocity_y == 0 && state.speed == 0, "A rejected impulse must leave the hull at rest.")
	TEST_ASSERT(chart.set_ship_velocity(navigation, 3, 4), "The owning sector must accept the hull's impulse.")
	TEST_ASSERT(state.velocity_x == 3 && state.velocity_y == 4 && state.speed == 5 && state.last_update == world.time, "Both components and their magnitude must describe the same instant.")
	chart.set_ship_velocity(navigation, 0, 0)
	exterior.navigation_ref = WEAKREF(navigation)
	var/turf/adjacent = get_step(ship, WEST)
	adjacent = adjacent.ChangeTurf(/turf/open/space)
	adjacent.change_area(get_area(adjacent), exterior)
	var/obj/item/loose = allocate(/obj/item/pen, adjacent)
	TEST_ASSERT_NULL(loose.GetComponent(/datum/component/shuttle_cling), "The stationary hull must leave exterior objects at rest.")
	var/obj/machinery/power/shuttle_engine/main_engine = ship.engine_list[1]
	var/obj/machinery/power/shuttle_engine/auxiliary = allocate(/obj/machinery/power/shuttle_engine, get_turf(ship))
	auxiliary.engine_power = 0.1
	auxiliary.anchored = TRUE
	auxiliary.connect_to_shuttle(TRUE, ship)
	TEST_ASSERT(navigation.set_engines_running(TRUE) && navigation.command_throttle(50), "The real helm must engage the available engines.")
	var/list/full_forecast = navigation.predict_trajectory()
	main_engine.crew_enabled = FALSE
	var/list/limited_forecast = navigation.predict_trajectory()
	TEST_ASSERT(limited_forecast[1]["x"] < full_forecast[1]["x"], "The forecast must respond when one of the working engines stops delivering thrust.")
	var/start = world.time
	chart.advance_to(start + 1 SECONDS)
	TEST_ASSERT(loose.GetComponent(/datum/component/shuttle_cling), "Starting to move must also catch an object already outside the hull.")
	for(var/second in 2 to 20)
		chart.advance_to(start + second SECONDS)
	var/x = navigation.motion.sector_x
	TEST_ASSERT(abs(x - limited_forecast[1]["x"]) < 0.02 && abs(navigation.motion.sector_y - limited_forecast[1]["y"]) < 0.02, "At the same constant order and available thrust, the sector must reach the displayed 20-second position.")
	chart.advance_to(start + 20 SECONDS)
	TEST_ASSERT_EQUAL(navigation.motion.sector_x, x, "Reading the sector again at the same time cannot move the hull twice.")

/// The engineer sheds only the hull's ordinary loads and restores them in order.
/datum/unit_test/overmap_docking/power/quiet_recovery/Run()
	var/turf/mount = get_turf(ship)
	var/obj/machinery/power/apc/apc = allocate(/obj/machinery/power/apc, mount)
	apc.cell = allocate(/obj/item/stock_parts/power_store/battery/upgraded, apc)
	apc.lighting = APC_CHANNEL_ON
	apc.equipment = APC_CHANNEL_ON
	apc.environ = APC_CHANNEL_ON
	var/obj/machinery/atmospherics/components/binary/overmap_fusion_core/core = allocate(__IMPLIED_TYPE__, mount)
	core.connect_to_shuttle(FALSE, ship)
	var/datum/overmap/quiet_running/mode = ship.overmap_ship.quiet_running
	TEST_ASSERT_EQUAL(navigation.quiet_running, mode, "The helm and reactor must share the hull's quiet-running state.")
	TEST_ASSERT(core.control("quiet_running", list("enabled" = TRUE)), "The engineer must be able to request quiet running on a hull with an APC.")
	TEST_ASSERT(!core.control("quiet_running", list("enabled" = TRUE)), "A repeated request cannot restart entry.")
	mode.deadline = world.time
	mode.process_quiet_running()
	TEST_ASSERT_EQUAL(apc.environ, APC_CHANNEL_ON, "Shedding loads must preserve environmental power.")
	TEST_ASSERT_EQUAL(apc.lighting, APC_CHANNEL_OFF, "Entry disconnects the lighting channel.")
	TEST_ASSERT_EQUAL(apc.equipment, APC_CHANNEL_OFF, "Entry disconnects the equipment channel.")
	TEST_ASSERT(core.control("quiet_running", list("enabled" = FALSE)), "The same engineering control must start recovery.")
	mode.deadline = world.time + 1
	mode.process_quiet_running()
	TEST_ASSERT_EQUAL(apc.lighting, APC_CHANNEL_ON, "A charged APC must restore its saved lighting setting first.")
	TEST_ASSERT_EQUAL(apc.equipment, APC_CHANNEL_OFF, "Equipment must wait for full recovery.")
	mode.deadline = world.time
	mode.process_quiet_running()
	TEST_ASSERT_EQUAL(apc.equipment, APC_CHANNEL_ON, "A charged APC must restore its saved equipment setting.")
	TEST_ASSERT_NULL(mode.phase, "Recovery must finish once both channels are returned.")

/// Direct APC power and a late distributor must both pay for a whole transmitter pulse.
/datum/unit_test/overmap_docking/power/radar_pulse/Run()
	var/turf/mount = get_turf(ship)
	var/obj/structure/cable/wire = allocate(/obj/structure/cable, mount)
	wire.propagate_if_no_network()
	var/obj/machinery/power/rtg/abductor/generator = allocate(__IMPLIED_TYPE__, mount)
	var/obj/machinery/power/apc/apc = allocate(/obj/machinery/power/apc, mount)
	var/obj/machinery/power/terminal/terminal = allocate(__IMPLIED_TYPE__, mount)
	apc.make_terminal()
	apc.connect_to_network()
	apc.cell = allocate(/obj/item/stock_parts/power_store/battery/upgraded, apc)
	apc.set_machine_stat(apc.machine_stat & ~MAINT)
	apc.toggle_breaker()
	TEST_ASSERT(apc.operating && generator.powernet && terminal.powernet == generator.powernet, "The generator must supply the APC over the cable")
	var/obj/machinery/computer/overmap_navigation/helm = allocate(__IMPLIED_TYPE__, mount)
	helm.connect_to_shuttle(FALSE, ship)
	apc.cell.use(apc.cell.charge - (6 KILO JOULES))
	TEST_ASSERT(!navigation.observer.begin_radar_pulse(), "A direct APC with only 6 kJ must refuse an 8 kJ pulse")
	TEST_ASSERT_EQUAL(apc.cell.charge, 6 KILO JOULES, "A refused pulse must leave the battery untouched")
	apc.cell.give(2 KILO JOULES)
	TEST_ASSERT(navigation.observer.begin_radar_pulse(), "A direct APC with exactly 8 kJ must fund a pulse")
	TEST_ASSERT_EQUAL(apc.cell.charge, 0, "The pulse must spend all 8 kJ from the APC battery")
	apc.cell.give(apc.cell.max_charge())
	navigation.observer.next_scan = world.time

	var/obj/machinery/overmap_combat_power/bus = allocate(__IMPLIED_TYPE__, mount)
	bus.connect_to_shuttle(FALSE, ship)
	navigation.set_engines_running(FALSE)
	TEST_ASSERT(bus.set_allocation(0, 100, 0, bus.allocation_revision), "The systems circuit must own the transmitter")
	TEST_ASSERT(helm.navigation_command("scan"), "The bridge must be able to request active radar")
	TEST_ASSERT(!navigation.observer.begin_radar_pulse(), "An empty transmitter must not emit")
	var/active_draw = 0
	for(var/interval in 1 to 4)
		generator.process(2)
		wire.powernet.reset()
		apc.early_process()
		var/ordinary_load = wire.powernet.load
		bus.process_late(2)
		active_draw += wire.powernet.load - ordinary_load - (2 KILO JOULES)
		if(interval < 4)
			TEST_ASSERT(!navigation.observer.begin_radar_pulse(), "A partial charge cannot fund the first transmission")
	TEST_ASSERT_EQUAL(active_draw, 8 KILO JOULES, "The four intervals must pay 8 kJ on top of the passive receiver")
	TEST_ASSERT_EQUAL(navigation.observer.radar_active_fraction(), bus.active_radar_fraction, "The radar must preview the distributor's numerical allocation.")
	TEST_ASSERT_EQUAL(bus.radar_charge, 8 KILO JOULES, "Reading the allocation must preserve the entire transmitter reserve.")
	TEST_ASSERT(navigation.observer.begin_radar_pulse(), "A fully paid transmitter must emit")
	TEST_ASSERT_EQUAL(bus.radar_charge, 0, "The successful pulse must spend its entire reserve")
	TEST_ASSERT(!navigation.observer.begin_radar_pulse(), "An immediate second pulse must be refused")
	var/remaining_charge = apc.cell.charge
	qdel(bus)
	navigation.observer.next_scan = world.time
	TEST_ASSERT(!navigation.observer.begin_radar_pulse(), "Removing a commissioned tactical bus cannot bypass it by drawing from the APC.")
	TEST_ASSERT_EQUAL(apc.cell.charge, remaining_charge, "A managed hull without its distributor must leave the APC untouched.")
	TEST_ASSERT_EQUAL(ship.delivered_engine_power(), 0, "Removing the tactical bus must revoke its thrust allocation.")
