/// A powered compartment and an unmetered engine bay on the same real hull.
/datum/unit_test/overmap_docking/power
	abstract_type = /datum/unit_test/overmap_docking/power

/datum/unit_test/overmap_docking/power/New()
	..()
	hull_area.requires_power = TRUE
	hull_area.power_equip = FALSE
	var/area/shuttle/stationtrauma_space/engine_bay = new /area/shuttle/stationtrauma_space/unit_test_docking
	allocated += engine_bay
	engine_bay.requires_power = FALSE
	var/turf/bay_tile = get_step(ship, NORTH)
	bay_tile.change_area(get_area(bay_tile), engine_bay)
	ship.shuttle_areas[engine_bay] = TRUE
	navigation.speed = 1
	navigation.velocity_x = 1

/// An unmetered engine bay cannot energize the emergency thrusters of a dead ship grid.
/datum/unit_test/overmap_docking/power/dead_grid

/datum/unit_test/overmap_docking/power/dead_grid/Run()
	TEST_ASSERT(!navigation.command_emergency_brake(), "An unmetered engine bay must not let a hull with a dead equipment grid engage emergency braking")

/// Losing equipment power after the brake order leaves only passive hull drag.
/datum/unit_test/overmap_docking/power/grid_loss

/datum/unit_test/overmap_docking/power/grid_loss/Run()
	hull_area.power_equip = TRUE
	TEST_ASSERT(navigation.command_emergency_brake(), "A live equipment grid must allow emergency braking")
	navigation.integrate_velocity(1, 0)
	var/powered_velocity = navigation.velocity_x
	hull_area.power_equip = FALSE
	navigation.velocity_x = 1
	navigation.integrate_velocity(1, 0)
	var/unpowered_velocity = navigation.velocity_x
	navigation.emergency_braking = FALSE
	navigation.velocity_x = 1
	navigation.integrate_velocity(1, 0)
	TEST_ASSERT_EQUAL(unpowered_velocity, navigation.velocity_x, "An existing emergency-brake order must fall back to passive drag when the equipment grid loses power")
	TEST_ASSERT(unpowered_velocity > powered_velocity, "Live emergency thrusters must decelerate the hull more than passive drag")

/// Hulls entirely configured for unmetered power retain their native free-power behaviour.
/datum/unit_test/overmap_docking/unmetered_power

/datum/unit_test/overmap_docking/unmetered_power/Run()
	hull_area.power_equip = FALSE
	navigation.speed = 1
	navigation.velocity_x = 1
	navigation.integrate_velocity(1, 0)
	var/passive_velocity = navigation.velocity_x
	navigation.velocity_x = 1
	TEST_ASSERT(navigation.command_emergency_brake(), "A hull without any metered compartments must retain free emergency-thruster power")
	navigation.integrate_velocity(1, 0)
	TEST_ASSERT(navigation.velocity_x < passive_velocity, "The free-power hull must actually gain emergency-thruster deceleration")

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
	var/obj/machinery/computer/stationtrauma_space_navigation/helm = allocate(__IMPLIED_TYPE__, mount)
	helm.connect_to_shuttle(FALSE, ship)
	apc.cell.use(apc.cell.charge - (6 KILO JOULES))
	TEST_ASSERT(!navigation.begin_radar_pulse(), "A direct APC with only 6 kJ must refuse an 8 kJ pulse")
	TEST_ASSERT_EQUAL(apc.cell.charge, 6 KILO JOULES, "A refused pulse must leave the battery untouched")
	apc.cell.give(2 KILO JOULES)
	TEST_ASSERT(navigation.begin_radar_pulse(), "A direct APC with exactly 8 kJ must fund a pulse")
	TEST_ASSERT_EQUAL(apc.cell.charge, 0, "The pulse must spend all 8 kJ from the APC battery")
	apc.cell.give(apc.cell.max_charge())
	navigation.next_scan = world.time

	var/obj/machinery/stationtrauma_combat_power/bus = allocate(__IMPLIED_TYPE__, mount)
	bus.connect_to_shuttle(FALSE, ship)
	navigation.set_engines_running(FALSE)
	TEST_ASSERT(bus.set_allocation(0, 100, 0, bus.allocation_revision), "The systems circuit must own the transmitter")
	TEST_ASSERT(helm.navigation_command("scan"), "The bridge must be able to request active radar")
	TEST_ASSERT(!navigation.begin_radar_pulse(), "An empty transmitter must not emit")
	var/active_draw = 0
	for(var/interval in 1 to 4)
		generator.process(2)
		wire.powernet.reset()
		apc.early_process()
		var/ordinary_load = wire.powernet.load
		bus.process_late(2)
		active_draw += wire.powernet.load - ordinary_load - (2 KILO JOULES)
		if(interval < 4)
			TEST_ASSERT(!navigation.begin_radar_pulse(), "A partial charge cannot fund the first transmission")
	TEST_ASSERT_EQUAL(active_draw, 8 KILO JOULES, "The four intervals must pay 8 kJ on top of the passive receiver")
	TEST_ASSERT(navigation.begin_radar_pulse(), "A fully paid transmitter must emit")
	TEST_ASSERT_EQUAL(bus.radar_charge, 0, "The successful pulse must spend its entire reserve")
	TEST_ASSERT(!navigation.begin_radar_pulse(), "An immediate second pulse must be refused")
