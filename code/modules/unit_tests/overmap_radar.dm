/// Ordinary communications and live sensor tracks share geography but apply their own contact rules.
/datum/unit_test/overmap_docking/observer_communications
	parent_type = /datum/unit_test/overmap_docking/ship_pair
	var/list/original_overmap
	var/overrode_map = FALSE

/datum/unit_test/overmap_docking/observer_communications/Destroy()
	if(overrode_map)
		SSmapping.current_map.overmap = original_overmap
	return ..()

/datum/unit_test/overmap_docking/observer_communications/Run()
	original_overmap = SSmapping.current_map.overmap
	overrode_map = TRUE
	SSmapping.current_map.overmap = original_overmap || list("station_id" = "test")
	var/obj/machinery/holopad/ship/source = allocate(__IMPLIED_TYPE__, get_turf(ship))
	var/obj/machinery/holopad/ship/target = allocate(__IMPLIED_TYPE__, get_turf(host_ship))
	TEST_ASSERT_EQUAL(SSovermap.locate_sector(source), ship_sector, "The location query must use the physical hull registry.")
	TEST_ASSERT(overmap_comms_in_range(source, target), "Ordinary messages between registered hulls need only sector range.")
	TEST_ASSERT(!source.holocall_reachable(target), "Starting an intership call requires an observed contact.")
	navigation.observer.record_ship_observation(host_ship.shuttle_id, host_navigation, "signal")
	TEST_ASSERT(source.holocall_reachable(target), "A remembered communication contact in range can receive a holocall.")
	TEST_ASSERT_NULL(navigation.observer.radar_track(host_ship.shuttle_id), "Receiving a radio packet cannot authorize a combat track.")
	var/list/record = navigation.observer.ship_observations[host_ship.shuttle_id]
	record["seen"] -= 1 SECONDS
	host_navigation.sector.place_ship(host_navigation, host_navigation.motion.sector_x + 1, host_navigation.motion.sector_y, host_navigation.motion.heading)
	navigation.observer.record_ship_observation(host_ship.shuttle_id, host_navigation, "active")
	var/list/first_fix = navigation.observer.ship_sensor_observation(host_ship.shuttle_id)
	TEST_ASSERT_NULL(first_fix["vx"], "A first sensor fix cannot estimate combat velocity from an earlier radio packet.")
	navigation.observer.record_ship_observation(host_ship.shuttle_id, host_navigation, "signal")
	record = navigation.observer.ship_observations[host_ship.shuttle_id]
	record["seen"] -= 2 MINUTES
	TEST_ASSERT(!source.holocall_reachable(target), "An expired observation cannot start another holocall.")
	TEST_ASSERT(source.holocall_reachable(target, established = TRUE), "An established call survives the expiration of its observation.")
	host_navigation.sector.place_ship(host_navigation, host_navigation.motion.sector_x + navigation.sensor_range * 2, host_navigation.motion.sector_y, host_navigation.motion.heading)
	TEST_ASSERT(!source.holocall_reachable(target, established = TRUE), "An established call ends when the remote hull leaves range.")
	ship_sector.unregister(host_navigation)
	TEST_ASSERT_EQUAL(SSovermap.locate_sector(target), host_ship, "An unregistered hull retains its own communication domain.")
	TEST_ASSERT(!overmap_comms_in_range(source, target), "A hull awaiting registration cannot borrow its previous sector.")

/// A configurable return lets the sensor test exercise its boundaries without advancing a hull.
/datum/overmap/navigation/space/radar_test_target
	var/test_visibility = OVERMAP_RADAR_VISIBLE
	var/test_transponder = TRUE

/datum/overmap/navigation/space/radar_test_target/New()
	motion = new
	quiet_running = new
	signature = new
	observer = new /datum/overmap/observer/ship(src)

/datum/overmap/navigation/space/radar_test_target/Destroy()
	QDEL_NULL(quiet_running)
	QDEL_NULL(signature)
	return ..()

/datum/overmap/navigation/space/radar_test_target/is_operational()
	return TRUE

/datum/overmap/navigation/space/radar_test_target/radar_online()
	return FALSE

/datum/overmap/navigation/space/radar_test_target/update_parallax()
	return

/datum/overmap/navigation/space/radar_test_target/radar_visibility()
	return test_visibility

/datum/overmap/navigation/space/radar_test_target/transponder_identity()
	return test_transponder ? list("callsign" = "Test carrier", "faction" = "Test registry") : null

/datum/unit_test/overmap_standard_dock/radar
	standalone_fixture_berth = TRUE

/datum/unit_test/overmap_standard_dock/radar/Run()
	var/datum/overmap/sector/space/test_sector = allocate(__IMPLIED_TYPE__)
	test_sector.id = "unit_test_station_radar"
	navigation.sites -= site.id
	navigation.sector.unregister(navigation)
	TEST_ASSERT(test_sector.register(ship.shuttle_id, navigation), "Observer must join the sector")
	var/obj/machinery/computer/overmap_navigation/console = allocate(/obj/machinery/computer/overmap_navigation, get_turf(ship))
	console.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(navigation.radar_online(), "The real navigation console should provide radar")

	var/datum/overmap/site/space/unlisted = allocate(__IMPLIED_TYPE__)
	unlisted.id = "unlisted"
	unlisted.discovered = FALSE
	unlisted.sector_x = navigation.motion.sector_x
	unlisted.sector_y = navigation.motion.sector_y
	test_sector.sites[unlisted.id] = unlisted
	console.set_machine_stat(console.machine_stat | NOPOWER)
	navigation.process_encounters()
	navigation.listen()
	TEST_ASSERT(!navigation.knows_site(unlisted), "An unpowered receiver must not discover a nearby unlisted site")
	console.set_machine_stat(console.machine_stat & ~NOPOWER)
	navigation.listen()
	TEST_ASSERT(navigation.knows_site(unlisted), "Restoring the receiver must let the next passive sample discover the site")

	var/datum/overmap/navigation/space/radar_test_target/target = allocate(/datum/overmap/navigation/space/radar_test_target)
	TEST_ASSERT(test_sector.register("private-shuttle-key", target), "Target must join the sector")
	var/reach = navigation.passive_radar_range()
	target.sector.place_ship(target, navigation.motion.sector_x + reach / 2, navigation.motion.sector_y, target.motion.heading)
	navigation.listen()
	var/list/contact = navigation.observer.ship_observations["private-shuttle-key"]
	TEST_ASSERT(contact, "A normal target must be passively tracked")
	TEST_ASSERT_EQUAL(contact["identity"]["callsign"], "Test carrier", "The transponder must identify a passively discovered vessel")
	TEST_ASSERT(navigation.lock_radar_contact(contact["id"]), "The crew's numbered fix should be lockable")
	TEST_ASSERT(!navigation.lock_radar_contact("private-shuttle-key"), "A forged real shuttle ID cannot be used to lock")

	target.test_visibility = OVERMAP_RADAR_HIDDEN
	TEST_ASSERT_NULL(navigation.radar_lock_data(), "Hiding between instrument updates must immediately withdraw the fire-control solution.")
	TEST_ASSERT(!navigation.lock_radar_contact(contact["id"]), "A cached contact number must not reacquire a hidden hull.")
	target.test_visibility = OVERMAP_RADAR_VISUAL_ONLY
	navigation.listen()
	TEST_ASSERT(!navigation.radar_lock_id && navigation.radar_target_lost, "Ordinary masking must cut the lock outside passive range")
	TEST_ASSERT(!navigation.observer.radar_sees(target, reach * 2, FALSE), "The active pulse must not defeat masking")
	target.sector.place_ship(target, navigation.motion.sector_x + 150, target.motion.sector_y, target.motion.heading)
	navigation.listen()
	var/list/close_fix = navigation.observer.ship_observations["private-shuttle-key"]
	TEST_ASSERT(!close_fix["identity"], "A close passive detection of a masked ship must remain unidentified")
	TEST_ASSERT(navigation.lock_radar_contact(close_fix["id"]), "The contact can be locked within the reduced passive range")
	target.sector.place_ship(target, target.motion.sector_x + 1, target.motion.sector_y, target.motion.heading)
	navigation.listen()
	TEST_ASSERT(!navigation.radar_lock_id, "A masked hull one unit beyond visual range must break the passive lock")

	target.test_visibility = OVERMAP_RADAR_HIDDEN
	navigation.listen()
	TEST_ASSERT(!length(navigation.observer.ship_echo_data()), "Admin masking cannot yield a current or historic radar marker")
	target.observer.emit_radar_pulse()
	TEST_ASSERT(!length(navigation.observer.radar_emission_data()), "Admin masking must suppress emitted contacts")
	target.test_visibility = OVERMAP_RADAR_VISUAL_ONLY
	target.observer.emit_radar_pulse()
	var/list/emissions = navigation.observer.radar_emission_data()
	TEST_ASSERT_EQUAL(length(emissions), 1, "An ordinary masked emitter must still produce an anonymous pulse")
	var/list/emission = emissions[1]
	TEST_ASSERT(!emission["id"] && !emission["identity"] && emission["radius"] > 0, "Emission must only describe a coarse area")
	TEST_ASSERT(emission["x"] != target.motion.sector_x || emission["y"] != target.motion.sector_y, "The packet must not contain the emitter's sampled position")

	target.test_visibility = OVERMAP_RADAR_VISIBLE
	target.sector.place_ship(target, navigation.motion.sector_x + reach * 1.25, target.motion.sector_y, target.motion.heading)
	TEST_ASSERT(console.navigation_command("scan"), "The helm should enable automatic pulses")
	navigation.listen()
	TEST_ASSERT(!length(navigation.observer.radar_emission_data()), "The detected ship should replace its anonymous emission")
	var/list/active_fix = navigation.observer.ship_observations["private-shuttle-key"]
	TEST_ASSERT_EQUAL(active_fix?["mode"], "active", "A scheduled pulse must observe contacts beyond passive reach")
	var/sample_x = active_fix["x"]
	target.sector.place_ship(target, target.motion.sector_x + 20, target.motion.sector_y, target.motion.heading)
	navigation.listen()
	var/list/echoes = navigation.observer.ship_echo_data()
	var/list/echo = echoes[1]
	TEST_ASSERT_EQUAL(echo["x"], sample_x, "A moving target must not update an active-only snapshot")
	navigation.observer.next_scan = world.time
	navigation.listen()
	TEST_ASSERT_EQUAL(navigation.observer.ship_observations["private-shuttle-key"]["x"], target.motion.sector_x, "The next scheduled pulse must update the sampled position")
	TEST_ASSERT(console.navigation_command("scan"), "The helm must be able to disable pulses during cooldown")
	active_fix = navigation.observer.ship_observations["private-shuttle-key"]
	active_fix["seen"] = world.time - 40 SECONDS
	TEST_ASSERT(!navigation.lock_radar_contact(active_fix["id"]), "Expired active snapshots cannot acquire locks")
	target.observer.emit_radar_pulse()
	var/list/last_emission = navigation.observer.radar_emissions[REF(target.observer)]
	last_emission["expires"] = world.time
	TEST_ASSERT(!length(navigation.observer.radar_emission_data()), "An expired radio marker must disappear even before cleanup")
	navigation.reset_radar_sector()
	TEST_ASSERT(!length(navigation.observer.radar_emission_data()), "A sector transfer must discard anonymous fixes from the previous system")

	var/turf/radar_tile = locate(bay.x + 9, bay.y, bay.z)
	bay.forceMove(radar_tile)
	test_sector.ready = TRUE
	TEST_ASSERT(SSovermap.register_sector(test_sector), "The physical installation's sector must be registered.")
	test_sector.sites[site.id] = site
	TEST_ASSERT(test_sector.register_docking_berth(site, "traffic:radar_test", "Radar test station", /datum/overmap/station/home), "The station must own its chart entry and radar.")
	var/datum/overmap/station/station = test_sector.stations["traffic:radar_test"]
	var/datum/overmap/observer/station/station_radar = station.radar
	var/obj/machinery/computer/overmap_station_radar/traffic = allocate(__IMPLIED_TYPE__, radar_tile)
	var/obj/machinery/computer/overmap_station_radar/backup = allocate(__IMPLIED_TYPE__, radar_tile)
	traffic.process(0)
	backup.process(0)
	TEST_ASSERT_EQUAL(traffic.radar_network, station_radar, "The computer must resolve its sensor from the mapped installation.")
	TEST_ASSERT(station_radar.sample(), "The station radar should sample with the console online")
	TEST_ASSERT(station_radar.radar_online(), "The station radar should come online with the console")
	target.sector.place_ship(target, station_radar.position_x() + reach * 1.6, station_radar.position_y(), target.motion.heading)
	station_radar.next_listen = world.time
	station_radar.sample()
	TEST_ASSERT(station_radar.ship_observations["private-shuttle-key"], "Station passive range should exceed ship active range")
	target.test_visibility = OVERMAP_RADAR_VISUAL_ONLY
	TEST_ASSERT(!station_radar.radar_sees(target, station_radar.passive_radar_range(), TRUE), "Station range must respect stealth")
	target.test_visibility = OVERMAP_RADAR_VISIBLE
	target.sector.place_ship(target, station_radar.position_x() + 1800, target.motion.sector_y, target.motion.heading)
	TEST_ASSERT(station_radar.toggle_active_radar(), "The station must enable automatic scanning")
	station_radar.next_listen = world.time
	TEST_ASSERT(station_radar.sample(), "The shared station cycle should send an active pulse")
	TEST_ASSERT_EQUAL(station_radar.ship_observations["private-shuttle-key"]["x"], target.motion.sector_x, "The active station pulse must find contacts outside passive reach")
	TEST_ASSERT(!station_radar.sample(active = TRUE), "The station pulse needs to recharge")
	target.sector.place_ship(target, station_radar.position_x() + 2300, target.motion.sector_y, target.motion.heading)
	TEST_ASSERT(!station_radar.radar_sees(target, station_radar.active_radar_range(), FALSE), "The station must leave contacts outside its active radius undetected")
	var/datum/overmap/navigation/space/radar_test_target/unknown = allocate(__IMPLIED_TYPE__)
	TEST_ASSERT(test_sector.register("unknown-hull", unknown), "The unknown ship should join the same sector")
	unknown.test_transponder = FALSE
	unknown.sector.place_ship(unknown, station_radar.position_x() + 1100, station_radar.position_y(), unknown.motion.heading)
	station_radar.next_listen = world.time
	station_radar.sample()
	var/list/station_data = station_radar.chart_data()
	TEST_ASSERT(station_data["unidentified_alert"], "A new unidentified contact should raise a warning in the shared console data")
	TEST_ASSERT(!station_data["ship_contacts"][1]["identity"], "The warning must not identify the unknown ship")
	station_radar.unidentified_alert_until = 0
	station_radar.ship_observations -= ship.shuttle_id
	navigation.sector.place_ship(navigation, station_radar.position_x() + 300, station_radar.position_y(), navigation.motion.heading)
	navigation.quiet_running.phase = "quiet"
	ship.engines_running = FALSE
	station_radar.observe_ships(station_radar.passive_radar_range(), passive = TRUE)
	TEST_ASSERT(station_radar.ship_observations[ship.shuttle_id]?["unknown_object"], "The cold quiet hull must appear as an unidentified object to the station")
	TEST_ASSERT(!station_radar.unidentified_alert_until, "A station warning must not disclose that an unidentified object is a ship")
	navigation.quiet_running.phase = null
	station_radar.observe_ships(station_radar.passive_radar_range(), passive = TRUE)
	TEST_ASSERT(station_radar.unidentified_alert_until > world.time, "Resolving the object into a ship should warn the station")
	var/list/observer_contact = station_radar.ship_observations[ship.shuttle_id]
	TEST_ASSERT(observer_contact, "The station should have a measured contact for the observer")
	navigation.observer.emit_radar_pulse()
	station_data = station_radar.chart_data()
	TEST_ASSERT(length(station_data["emissions"]), "The station chart must publish the new pulse immediately")

	var/obj/machinery/computer/overmap_stealth/admin/admin_cloak = allocate(/obj/machinery/computer/overmap_stealth/admin, get_turf(ship))
	admin_cloak.connect_to_shuttle(FALSE, ship)
	TEST_ASSERT(admin_cloak.enable_cloak(), "The administrator variant can engage")
	station_data = station_radar.chart_data()
	TEST_ASSERT(!length(station_data["emissions"]), "Absolute masking must also erase the station's cached emission")
	for(var/list/entry as anything in station_data["ship_contacts"])
		TEST_ASSERT_NOTEQUAL(entry["id"], observer_contact["id"], "Absolute masking must withdraw the cached ship echo immediately")
	traffic.set_machine_stat(traffic.machine_stat | NOPOWER)
	TEST_ASSERT(station_radar.radar_online(), "A second console must keep the same sensor online")
	backup.set_machine_stat(backup.machine_stat | NOPOWER)
	TEST_ASSERT(!station_radar.radar_online(), "Power loss must shut down the station radar")
	backup.set_machine_stat(backup.machine_stat & ~NOPOWER)
	test_sector.unregister_docking_berth(site)
	navigation.observer.emit_radar_pulse()
	TEST_ASSERT(!station_radar.radar_online() && !station_radar.emit_radar_pulse(), "Withdrawing the station reference disables both its receiver and its emitter.")
	TEST_ASSERT_NULL(station_radar.chart_data(), "A withdrawn station cannot return its cached chart.")
	TEST_ASSERT(station_radar.ship_observations["private-shuttle-key"], "A chartless station still holds its earlier measurement.")
	test_sector.unregister(target)
	TEST_ASSERT_NULL(station_radar.ship_observations["private-shuttle-key"], "A departing target must be removed even from a temporarily chartless station.")
	site.sector_x += 50
	TEST_ASSERT(test_sector.register_docking_berth(site, station.id, "Rebuilt radar test station", /datum/overmap/station/home), "The installation can rebuild its last berth.")
	TEST_ASSERT_EQUAL(station.radar, station_radar, "Rebuilding the berth must preserve the station's sensor.")
	station_data = station_radar.chart_data()
	TEST_ASSERT_EQUAL(station_data["x"], site.sector_x, "The rebuilt station's chart must use its new position immediately.")
	navigation.reveal_weapon_discharge()
	TEST_ASSERT(admin_cloak.cloaked, "Discharge must not disable the administrator variant")

/// Two fixed installations on one deck must keep distinct power sources, contacts and cooldowns.
/datum/unit_test/overmap_standard_dock/station_radar_ownership
	standalone_fixture_berth = TRUE
	var/obj/docking_port/stationary/overmap_berth/standard/second_port

/datum/unit_test/overmap_standard_dock/station_radar_ownership/Destroy()
	if(second_port)
		qdel(second_port, force = TRUE)
	second_port = null
	return ..()

/datum/unit_test/overmap_standard_dock/station_radar_ownership/Run()
	var/datum/overmap/sector/space/chart = navigation.sector
	chart.id = "unit_test_independent_station_radars"
	chart.ready = TRUE
	TEST_ASSERT(SSovermap.register_sector(chart), "Register the chart containing both installations.")
	var/turf/first_floor = locate(bay.x + 9, bay.y, bay.z)
	var/turf/second_floor = get_step(first_floor, NORTH)
	var/area/overmap_site/unit_test_standard_dock/second_room = new
	allocated += second_room
	second_floor.change_area(get_area(second_floor), second_room)
	bay.forceMove(first_floor)
	second_port = allocate(/obj/docking_port/stationary/overmap_berth/standard_s, second_floor)
	var/datum/overmap/site/space/second_berth = chart_berth(navigation, second_port, "unit_radar_berth_two", "Second berth")
	second_berth.sector_x = site.sector_x + 7000
	TEST_ASSERT(chart.register_docking_berth(site, "traffic:radar_one", "First station", /datum/overmap/station/home), "Publish the first fixed station.")
	TEST_ASSERT(chart.register_docking_berth(second_berth, "traffic:radar_two", "Second station", /datum/overmap/station/home), "Publish the second fixed station.")
	var/datum/overmap/station/first = chart.stations["traffic:radar_one"]
	var/datum/overmap/station/second = chart.stations["traffic:radar_two"]
	var/obj/machinery/computer/overmap_station_radar/terminal = allocate(__IMPLIED_TYPE__, first_floor)
	var/obj/machinery/computer/overmap_station_radar/other_terminal = allocate(__IMPLIED_TYPE__, second_floor)
	terminal.process(0)
	other_terminal.process(0)
	TEST_ASSERT_EQUAL(terminal.radar_network, first.radar, "An installed terminal must resolve its own station.")
	TEST_ASSERT_EQUAL(other_terminal.radar_network, second.radar, "A terminal on the same deck can belong to another station.")
	var/list/observers = chart.get_observers()
	TEST_ASSERT((first.radar in observers) && (second.radar in observers), "Both stations must receive sector sensor events.")
	TEST_ASSERT(first.radar.sample(active = TRUE), "The first station must be able to transmit.")
	TEST_ASSERT(first.radar.ship_observations[ship.shuttle_id] && !second.radar.ship_observations[ship.shuttle_id], "A distant station must not inherit the first station's observation.")
	TEST_ASSERT(second.radar.sample(active = TRUE), "The second station must still have its own available pulse.")
	var/mob/living/carbon/human/consistent/operator = allocate(__IMPLIED_TYPE__, first_floor)
	var/datum/tgui/overmap_chart/moving_window = allocate(__IMPLIED_TYPE__, operator, terminal, "StationRadar")
	LAZYADD(terminal.open_uis, moving_window)
	terminal.forceMove(second_floor)
	var/previous_radar_online = first.radar.radar_online()
	terminal.process(0)
	LAZYREMOVE(terminal.open_uis, moving_window)
	TEST_ASSERT(!previous_radar_online, "A moved terminal cannot power its previous sensor before the machine tick.")
	TEST_ASSERT_EQUAL(terminal.radar_network, second.radar, "The terminal must reconnect to the destination installation.")
	var/list/moving_static = terminal.ui_static_data()
	TEST_ASSERT(moving_window.chart_refresh_pending && moving_static["vessel_name"] == second.site.name, "An opening window must receive the new owner's static chart after its ready handshake.")
	var/datum/tgui/overmap_chart/rebuilding_window = allocate(__IMPLIED_TYPE__, operator, other_terminal, "StationRadar")
	LAZYADD(other_terminal.open_uis, rebuilding_window)
	chart.unregister_docking_berth(second_berth)
	var/rebuilt = chart.register_docking_berth(second_berth, second.id, "Rebuilt second station", /datum/overmap/station/home)
	LAZYREMOVE(other_terminal.open_uis, rebuilding_window)
	var/list/rebuilt_static = other_terminal.ui_static_data()
	TEST_ASSERT(rebuilt && rebuilding_window.chart_refresh_pending && rebuilt_static["vessel_name"] == "Rebuilt second station", "Rebuilding the same installation must republish its new chart identity to an opening window.")
	terminal.forceMove(get_turf(ship))
	TEST_ASSERT_NULL(terminal.installed_radar(), "A console moved onto a ship cannot operate a fixed station radar.")
	terminal.process(0)
	terminal.forceMove(first_floor)
	terminal.process(0)
	qdel(second)
	TEST_ASSERT_NULL(other_terminal.radar_network, "Destroying a radar owner must detach its installed terminals.")
	TEST_ASSERT_EQUAL(terminal.radar_network, first.radar, "Deleting another owner must preserve a reconnected terminal.")
	TEST_ASSERT(first.radar.radar_online(), "The surviving installation must still be operational.")

/// The same sensor path serves class and thermal returns, and both bridge chart readers.
/datum/unit_test/overmap_docking/radar_signature
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/radar_signature/Run()
	var/obj/machinery/computer/overmap_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	helm.set_machine_stat(helm.machine_stat & ~NOPOWER)
	var/obj/machinery/computer/overmap_weapon_console/gunnery = allocate(__IMPLIED_TYPE__, get_turf(ship))
	gunnery.connect_to_shuttle(FALSE, ship)
	gunnery.set_machine_stat(gunnery.machine_stat & ~NOPOWER)
	var/mob/living/carbon/human/consistent/operator = allocate(__IMPLIED_TYPE__, get_turf(ship))
	ADD_TRAIT(operator, TRAIT_PRESERVE_UI_WITHOUT_CLIENT, TRAIT_SOURCE_UNIT_TESTS)
	var/datum/tgui/overmap_chart/bridge_window = allocate(__IMPLIED_TYPE__, operator, helm, "SpaceNavigation")
	var/datum/tgui/overmap_chart/weapon_window = allocate(__IMPLIED_TYPE__, operator, gunnery, "ShipWeapons")
	bridge_window.process_status()
	weapon_window.process_status()
	TEST_ASSERT(bridge_window.status == UI_INTERACTIVE && weapon_window.status == UI_INTERACTIVE, "Both chart windows must accept the operator's commands.")
	TEST_ASSERT(navigation.radar_online(), "The actual helm must supply the shared receiver")
	var/target_id = host_ship.shuttle_id
	host_navigation.sector.place_ship(host_navigation, navigation.motion.sector_x + 375, navigation.motion.sector_y, host_navigation.motion.heading)
	host_ship.ship_class = "small"
	host_ship.measure_hull()
	host_navigation.listen()
	navigation.listen()
	TEST_ASSERT_NULL(navigation.observer.ship_observations[target_id], "A cold small hull must fall outside passive range at 375 units")

	host_ship.ship_class = "medium"
	host_navigation.listen()
	navigation.listen()
	TEST_ASSERT(navigation.observer.ship_observations[target_id], "The same cold hull with a medium classification must be detected")
	navigation.observer.ship_observations.Cut()

	host_ship.ship_class = "small"
	var/obj/machinery/atmospherics/components/binary/overmap_fusion_core/core = allocate(__IMPLIED_TYPE__, get_turf(host_ship))
	core.connect_to_shuttle(FALSE, host_ship)
	TEST_ASSERT_EQUAL(host_ship.fusion_core?.resolve(), core, "The core must bind to the physical target")
	core.active = FALSE
	core.heat = core.trip_heat / 2
	host_navigation.listen()
	navigation.listen()
	TEST_ASSERT(navigation.observer.ship_observations[target_id], "Residual heat from the switched-off core must make the small hull detectable")
	navigation.observer.ship_observations.Cut()

	core.heat = 0
	host_navigation.listen()
	host_navigation.sector.place_ship(host_navigation, navigation.motion.sector_x + 151, host_navigation.motion.sector_y, host_navigation.motion.heading)
	navigation.listen()
	var/list/return_outside_docking_range = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(return_outside_docking_range && !return_outside_docking_range["outline"], "A silent hull just beyond docking range must only leave an echo")
	host_navigation.sector.place_ship(host_navigation, host_navigation.motion.sector_x - 1, host_navigation.motion.sector_y, host_navigation.motion.heading)
	navigation.listen()
	var/list/visual_return = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(visual_return["outline"] && !visual_return["identity"], "Docking range must reveal the outline while a silent transponder leaves identity undisclosed")

	var/obj/machinery/computer/overmap_drop_pod_console/drop_console = allocate(__IMPLIED_TYPE__, get_turf(ship))
	drop_console.connect_to_shuttle(FALSE, ship)
	var/obj/structure/closet/overmap_drop_pod/pod = allocate(__IMPLIED_TYPE__, get_turf(ship))
	visual_return["seen"] = world.time - 9 SECONDS
	TEST_ASSERT(navigation.observer.ship_sensor_observation(target_id) && host_navigation.kinetic_exposed(), "The nearby free hull must retain a historical sensor fix")
	TEST_ASSERT(!drop_console.launch_pod(navigation, pod, visual_return["id"], "bow", operator), "A historical contact in launch range must not guide a capsule")

	host_navigation.sector.place_ship(host_navigation, navigation.motion.sector_x + 410, host_navigation.motion.sector_y, host_navigation.motion.heading)
	TEST_ASSERT(navigation.scan_sector(), "The actual active scan must sample the cold hull beyond passive reach")
	var/list/sample = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(sample && sample["mode"] == "active" && !sample["identity"] && !sample["outline"], "A distant hull without a transponder reply must remain anonymous")
	host_navigation.sector.place_ship(host_navigation, host_navigation.motion.sector_x + navigation.active_radar_range(), host_navigation.motion.sector_y, host_navigation.motion.heading)
	var/list/helm_data = helm.ui_data(operator)
	var/list/gunnery_data = gunnery.ui_data(operator)
	var/list/helm_return = helm_data["ship_contacts"][1]
	var/list/gunnery_return = gunnery_data["ship_contacts"][1]
	TEST_ASSERT(helm_return["id"] == gunnery_return["id"] && helm_return["x"] == sample["x"] && gunnery_return["x"] == sample["x"], "Both consoles must present the same sampled position")
	TEST_ASSERT(gunnery_return["trackable"], "An active fix must remain usable until it expires")
	TEST_ASSERT(gunnery.ui_act("radar_lock", list("id" = sample["id"]), weapon_window, weapon_window.state), "The weapons console must lock the sampled anonymous contact.")
	helm_data = helm.ui_data(operator)
	gunnery_data = gunnery.ui_data(operator)
	var/list/solution = gunnery_data["target_lock"]
	TEST_ASSERT(solution && solution["id"] == sample["id"] && solution["x"] == sample["x"] && solution["x"] != host_navigation.motion.sector_x, "The lock must publish the sampled position of a moving hull.")
	TEST_ASSERT_EQUAL(json_encode(helm_data["target_lock"]), json_encode(solution), "The bridge must receive the same complete lock as fire control.")
	TEST_ASSERT(helm.ui_act("radar_unlock", list(), bridge_window, bridge_window.state), "The bridge must be able to release the shared lock.")
	gunnery_data = gunnery.ui_data(operator)
	TEST_ASSERT_NULL(gunnery_data["target_lock"], "Fire control must see a release from the bridge.")
	TEST_ASSERT(helm.ui_act("radar_lock", list("value" = sample["id"]), bridge_window, bridge_window.state), "The bridge must be able to reacquire the return.")
	sample["seen"] = world.time - 9 SECONDS
	TEST_ASSERT_NULL(navigation.radar_lock_data(), "An expired lock must withdraw its firing coordinates before the next instrument update.")
	TEST_ASSERT(!gunnery.ui_act("radar_lock", list("id" = sample["id"]), weapon_window, weapon_window.state), "A stale contact number from the weapons window must be rejected.")
	navigation.listen()
	helm_data = helm.ui_data(operator)
	gunnery_data = gunnery.ui_data(operator)
	TEST_ASSERT(!helm_data["target_lock"] && !gunnery_data["target_lock"] && helm_data["target_lost"] && gunnery_data["target_lost"], "Both consoles must withdraw the expired solution and report its loss.")
	gunnery_return = gunnery_data["ship_contacts"][1]
	TEST_ASSERT(!gunnery_return["trackable"] && gunnery_return["x"] == sample["x"], "Only the historical position may survive loss of the fix")

/// Environment regions: nebulae blind distant detection, and scattered objects hide a cold quiet hull.
/datum/unit_test/overmap_docking/environment_radar
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/environment_radar/Run()
	var/datum/overmap/sector/space/sector = ship_sector
	sector.zones += new /datum/overmap/zone("Туманность", "nebula", 0, 400, 200)
	sector.zones += new /datum/overmap/zone("Астероиды", "asteroids", 400, 0, 300)
	var/obj/machinery/computer/overmap_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	helm.set_machine_stat(helm.machine_stat & ~NOPOWER)
	TEST_ASSERT(navigation.radar_online(), "The observer's helm must supply radar")
	var/target_id = host_ship.shuttle_id
	var/reach = navigation.passive_radar_range()

	// Scenario 40-41: a hull inside a nebula is blind to distant radar, active or passive.
	navigation.sector.place_ship(navigation, 0, 0, navigation.motion.heading)
	host_navigation.sector.place_ship(host_navigation, 0, 400, host_navigation.motion.heading)
	TEST_ASSERT(!navigation.observer.radar_sees(host_navigation, reach, TRUE), "A hull inside a nebula must evade passive detection beyond visual range")
	TEST_ASSERT(!navigation.observer.radar_sees(host_navigation, navigation.active_radar_range(), FALSE), "A hull inside a nebula must evade active detection beyond visual range")
	navigation.sector.place_ship(navigation, 0, 300, navigation.motion.heading)
	TEST_ASSERT(navigation.observer.radar_sees(host_navigation, reach, TRUE), "Visual contact at the nebula edge must still resolve the hull")

	// Scenario 40: an observer inside a nebula loses active radar and distant passive detection.
	navigation.sector.place_ship(navigation, 0, 400, navigation.motion.heading)
	host_navigation.sector.place_ship(host_navigation, 0, 100, host_navigation.motion.heading)
	TEST_ASSERT(!navigation.observer.radar_sees(host_navigation, reach, TRUE), "An observer inside a nebula must not detect beyond visual range")
	TEST_ASSERT(!navigation.observer.radar_can_emit(), "An observer inside a nebula must not run active radar")

	// Scenario 40: a pulse from inside a nebula never reaches an outside observer.
	navigation.sector.place_ship(navigation, 0, 0, navigation.motion.heading)
	host_navigation.sector.place_ship(host_navigation, 0, 400, host_navigation.motion.heading)
	host_navigation.observer.emit_radar_pulse()
	TEST_ASSERT(!length(navigation.observer.radar_emission_data()), "A pulse from inside a nebula must not reach an outside observer")

	// Scenario 38: a cold quiet hull with engines off vanishes among asteroids.
	navigation.sector.place_ship(navigation, 0, 0, navigation.motion.heading)
	host_navigation.sector.place_ship(host_navigation, 400, 0, host_navigation.motion.heading)
	host_navigation.quiet_running.phase = "quiet"
	host_ship.engines_running = FALSE
	host_navigation.signature.radar_thermal_return = 0
	TEST_ASSERT(!navigation.observer.radar_sees(host_navigation, reach, TRUE), "A cold quiet hull in an asteroid field must vanish from passive radar")
	TEST_ASSERT(!navigation.observer.radar_sees(host_navigation, navigation.active_radar_range(), FALSE), "A cold quiet hull in an asteroid field must vanish from active radar")
	host_navigation.sector.place_ship(host_navigation, 140, host_navigation.motion.sector_y, host_navigation.motion.heading)
	TEST_ASSERT(navigation.observer.radar_sees(host_navigation, reach, TRUE), "Visual contact must still reveal a cold quiet hull among asteroids")

	// Scenario 38: an ordinary (non-quiet) hull stays on radar in the same field.
	host_navigation.quiet_running.phase = null
	host_navigation.sector.place_ship(host_navigation, 400, host_navigation.motion.sector_y, host_navigation.motion.heading)
	TEST_ASSERT(navigation.observer.radar_sees(host_navigation, reach, TRUE), "An ordinary hull in an asteroid field must stay on radar")

	// Scenario 37: in open space a cold quiet hull reads as an unknown object.
	host_navigation.sector.place_ship(host_navigation, 0, -300, host_navigation.motion.heading)
	host_navigation.quiet_running.phase = "quiet"
	host_ship.engines_running = FALSE
	host_navigation.signature.radar_thermal_return = 0
	navigation.observer.ship_observations.Cut()
	navigation.listen()
	var/list/quiet_contact = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(quiet_contact, "A cold quiet hull must still leave a contact echo")
	TEST_ASSERT(quiet_contact["unknown_object"], "A cold quiet hull must read as an unknown object")
	TEST_ASSERT(!quiet_contact["outline"] && !quiet_contact["identity"], "An unknown object must not reveal hull or transponder")
	TEST_ASSERT(!navigation.lock_radar_contact(quiet_contact["id"]), "An unknown object must not be lockable as a ship")

	// Even before the pilot orders thrust, starting the engines reveals the hull's outline.
	host_ship.engines_running = TRUE
	host_navigation.throttle = 0
	navigation.listen()
	var/list/idling_contact = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(idling_contact && !idling_contact["unknown_object"] && idling_contact["outline"], "A running engine at idle must reveal an unknown ship")

	// Scenario 37: a small thrust order keeps the hull visible.
	host_navigation.helm_engaged = TRUE
	host_navigation.throttle = 15
	navigation.observer.ship_observations.Cut()
	navigation.listen()
	var/list/quiet_ship = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(quiet_ship && !quiet_ship["unknown_object"] && quiet_ship["outline"], "A moving quiet hull must read as an unknown ship with a hull outline")
	TEST_ASSERT(navigation.lock_radar_contact(quiet_ship["id"]), "An unknown ship must be lockable")
	host_ship.engines_running = FALSE
	navigation.observer.record_ship_observation(target_id, host_navigation, "signal")
	TEST_ASSERT(!navigation.observer.radar_track(target_id), "A newly anonymous object must not be targetable through an earlier ship fix")

	// Scenario 37: residual core heat alone also reclassifies a stopped hull.
	host_ship.engines_running = FALSE
	host_navigation.throttle = 0
	host_navigation.signature.radar_thermal_return = 0.2
	navigation.observer.ship_observations.Cut()
	navigation.listen()
	var/list/hot_ship = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(hot_ship && !hot_ship["unknown_object"] && hot_ship["outline"], "Residual heat alone must reclassify a quiet hull as a ship")

	// Scenario 37: visual contact reveals the cold quiet hull's outline.
	host_navigation.signature.radar_thermal_return = 0
	host_navigation.sector.place_ship(host_navigation, 0, -140, host_navigation.motion.heading)
	navigation.observer.ship_observations.Cut()
	navigation.listen()
	var/list/visual_ship = navigation.observer.ship_observations[target_id]
	TEST_ASSERT(visual_ship && visual_ship["outline"] && !visual_ship["unknown_object"], "Visual contact must reveal the quiet hull's outline as a ship")
