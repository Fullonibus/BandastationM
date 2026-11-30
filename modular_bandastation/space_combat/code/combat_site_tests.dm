/// Exercise native collision on the live map without damaging the station or another test's fixture.
/obj/projectile/bullet/stationtrauma_kinetic/site_test
	damage = 0

/obj/projectile/bullet/stationtrauma_kinetic/site_test/on_hit(atom/target, blocked = 0, pierce_hit)
	return ..(target, 100, pierce_hit)

/datum/unit_test/stationtrauma_fixed_site_combat/Run()
	if(SSmapping.current_map.space_overmap?["station_id"] != "cyberiad")
		return
	var/datum/stationtrauma_overmap_sector/space/home/home = SSovermap.get_sector("epsilon_eridani")
	var/datum/stationtrauma_overmap/space/source = home.ships["overmap_cargo_s"]
	var/datum/stationtrauma_overmap_site/space/docking_target/station = home.sites["traffic:station"]
	TEST_ASSERT_NOTNULL(source, "The mapped cargo shuttle must have a chart.")
	TEST_ASSERT_NOTNULL(station, "The main station must be present.")
	var/list/targets = list(station)
	for(var/level in home.trade_outpost_names)
		var/datum/stationtrauma_overmap_site/space/docking_target/outpost = home.sites["traffic:outpost:[level]"]
		TEST_ASSERT_NOTNULL(outpost, "[home.trade_outpost_names[level]] must have a public chart contact.")
		targets += outpost
	TEST_ASSERT(length(targets) > 1, "At least one trade outpost must be present.")
	var/obj/machinery/computer/stationtrauma_drop_pod_console/console = allocate(/obj/machinery/computer/stationtrauma_drop_pod_console)
	var/mob/living/carbon/human/consistent/operator = allocate(/mob/living/carbon/human/consistent)
	var/mob/living/carbon/human/consistent/passenger = allocate(/mob/living/carbon/human/consistent)
	for(var/datum/stationtrauma_overmap_site/space/docking_target/site as anything in targets)
		TEST_ASSERT(site in home.fixed_combat_sites, "[site.name] must appear as a sector target.")
		TEST_ASSERT(site.has_combat_territory(home), "[site.name] must have one published installation.")
		for(var/datum/stationtrauma_overmap_site/space/berth as anything in site.docking_service.berths)
			TEST_ASSERT_EQUAL(berth.get_territory(), site.territory, "Every berth at [site.name] must resolve the same physical installation.")
		var/datum/stationtrauma_kinetic_shot/shot = allocate(/datum/stationtrauma_kinetic_shot)
		shot.sector_ref = WEAKREF(home)
		shot.projectile_type = /obj/projectile/bullet/stationtrauma_kinetic/site_test
		var/heading = 90 + (targets.Find(site) - 1) * 45
		shot.direction_x = sin(heading)
		shot.direction_y = cos(heading)
		shot.pos_x = site.pos_x - (site.radius + 2) * shot.direction_x
		shot.pos_y = site.pos_y - (site.radius + 2) * shot.direction_y
		shot.remaining = site.radius + 4
		var/previous_impact = home.next_kinetic_impact
		shot.start_sector_travel(home)
		var/timeout = world.time + 12 SECONDS
		UNTIL(!isnull(shot.finished_at) || world.time >= timeout)
		TEST_ASSERT_NOTNULL(shot.finished_at, "The sector path must intersect [site.name].")
		timeout = world.time + 12 SECONDS
		UNTIL(home.next_kinetic_impact > previous_impact || world.time >= timeout)
		TEST_ASSERT(home.next_kinetic_impact > previous_impact, "The incoming round must collide on [site.name]'s physical map.")
		var/list/impact = home.kinetic_impacts[length(home.kinetic_impacts)]
		TEST_ASSERT(abs(impact["x"] - site.pos_x) < 0.05, "A head-on impact must keep the installation's charted X.")
		TEST_ASSERT(abs(impact["y"] - site.pos_y) < 0.05, "A head-on impact must keep the installation's charted Y.")

		var/obj/structure/closet/stationtrauma_drop_pod/pod = allocate(/obj/structure/closet/stationtrauma_drop_pod)
		var/obj/item/cargo = allocate(/obj/item, pod)
		if(site == station)
			passenger.forceMove(pod)
		pod.opened = FALSE
		var/original_x = source.motion.pos_x
		var/original_y = source.motion.pos_y
		source.motion.pos_x = site.pos_x - 5
		source.motion.pos_y = site.pos_y
		var/launched = console.launch_pod(source, pod, site.id, "site", operator)
		source.motion.pos_x = original_x
		source.motion.pos_y = original_y
		TEST_ASSERT(launched, "The console must launch a loaded capsule at [site.name].")
		var/datum/stationtrauma_drop_flight/flight = pod.flight
		allocated += flight
		if(site == station)
			pod.get_remote_view_fullscreens(passenger)
			var/atom/movable/screen/fullscreen/cabin = passenger.screens["remote_view"]
			TEST_ASSERT_EQUAL(cabin?.icon_state, "flight1", "Entering the in-flight pod perspective must show the cruise loop.")
			passenger.forceMove(get_turf(operator))
			TEST_ASSERT_NULL(passenger.screens["remote_view"], "Forced egress must remove the flight view immediately.")
			passenger.forceMove(pod)
			flight.arrives_at = world.time + 1 SECONDS
			pod.get_remote_view_fullscreens(passenger)
			cabin = passenger.screens["remote_view"]
			TEST_ASSERT_EQUAL(cabin?.icon_state, "flight2", "Reacquiring the capsule view on final approach must show braking.")
		flight.arrive()
		TEST_ASSERT_EQUAL(flight.result, "landed", "The capsule must land on [site.name].")
		TEST_ASSERT_NULL(pod.flight, "Touchdown must unlock the hatch.")
		TEST_ASSERT_EQUAL(cargo.loc, pod, "The payload must arrive inside the capsule.")
		if(site == station)
			TEST_ASSERT(!istype(passenger.screens["remote_view"], /atom/movable/screen/fullscreen/stationtrauma_drop_pod), "Landing must clear the flight view even if the passenger disconnected.")
			TEST_ASSERT(is_station_level(pod.z) && istype(get_area(pod), /area/station), "The capsule must land on a station deck.")
		else
			TEST_ASSERT_EQUAL(home.trade_outpost_names["[pod.z]"], site.name, "The capsule must arrive on the selected outpost map.")
			TEST_ASSERT(istype(get_area(pod), /area/stationtrauma_trade_outpost) || istype(get_area(pod), /area/ruin), "The capsule must land on the authored installation.")

/// The receiver outlives one berth. A capsule already in flight to its final withdrawn contact needs rescue.
/datum/unit_test/overmap_drop_pod_site_loss
	parent_type = /datum/unit_test/overmap_docking
	var/obj/docking_port/stationary/stationtrauma_space_station/second_port
	var/datum/stationtrauma_overmap_sector/space/test_sector

/datum/unit_test/overmap_drop_pod_site_loss/Destroy()
	qdel(second_port, force = TRUE)
	SSovermap.unregister_sector(test_sector)
	return ..()

/datum/unit_test/overmap_drop_pod_site_loss/Run()
	test_sector = allocate(__IMPLIED_TYPE__)
	test_sector.id = "unit_test_drop_pod_territory"
	test_sector.ready = TRUE
	TEST_ASSERT(SSovermap.register_sector(test_sector), "The rescue registry needs the test sector.")
	navigation.sites -= site.id
	TEST_ASSERT(test_sector.register(ship.shuttle_id, navigation), "The launch ship must be registered.")
	var/turf/ground = get_step(bay, NORTH)
	ground = ground.ChangeTurf(/turf/open/floor/plating)
	var/area/stationtrauma_space_site/unit_test_standard_dock/deck = allocate(__IMPLIED_TYPE__)
	ground.change_area(get_area(ground), deck)
	var/turf/corner = space.bottom_left_turfs[1]
	var/turf/opposite = space.top_right_turfs[1]
	var/datum/overmap/site_territory/installation = allocate(/datum/overmap/site_territory, ground.z, list(corner.x, corner.y, corner.z, opposite.x, opposite.y, opposite.z), list((deck) = TRUE))
	test_sector.outpost_territories = list("[ground.z]" = installation)
	test_sector.sites[site.id] = site
	TEST_ASSERT(test_sector.register_docking_berth(site, "traffic:test", "Test outpost"), "The first berth must publish the installation.")
	var/datum/stationtrauma_overmap_site/space/docking_target/target = site.docking_target
	second_port = allocate(__IMPLIED_TYPE__, get_step(bay, SOUTH))
	var/datum/stationtrauma_overmap_site/space/second = allocate(__IMPLIED_TYPE__)
	second.id = "unit_test_second"
	second.physical_docking = TRUE
	second.berth = second_port
	test_sector.sites[second.id] = second
	TEST_ASSERT(test_sector.register_docking_berth(second, target.id, target.name), "A second physical berth must publish under the same contact.")
	TEST_ASSERT_EQUAL(length(test_sector.fixed_combat_sites), 1, "Two ports must produce one installation contact.")
	TEST_ASSERT(installation.contains(ground) && !installation.contains(get_turf(ship)), "A real guest hull inside the installation's rectangle must retain its deck.")
	var/obj/projectile/bullet/stationtrauma_kinetic/round = allocate(/obj/projectile/bullet/stationtrauma_kinetic, ground)
	round.target_site_ref = WEAKREF(target)
	TEST_ASSERT(!round.can_hit_target(ship, direct_target = TRUE, ignore_loc = TRUE, cross_failed = TRUE), "An installation shot cannot hit a guest on a different deck inside the same footprint.")
	var/obj/machinery/computer/stationtrauma_drop_pod_console/console = allocate(__IMPLIED_TYPE__)
	var/mob/living/carbon/human/consistent/pilot = allocate(__IMPLIED_TYPE__, get_turf(ship))
	var/obj/structure/closet/stationtrauma_drop_pod/first_pod = allocate(__IMPLIED_TYPE__, get_turf(ship))
	TEST_ASSERT(console.launch_pod(navigation, first_pod, target.id, "site", pilot), "Launch at the two-port installation.")
	var/datum/stationtrauma_drop_flight/first_flight = first_pod.flight
	allocated += first_flight
	qdel(bay, force = TRUE)
	TEST_ASSERT(!QDELETED(target) && second.get_territory() == installation, "Losing one berth must preserve the same destination and territory.")
	first_flight.arrive()
	TEST_ASSERT(first_flight.result == "landed" && get_turf(first_pod) == ground, "The capsule must land on the same outpost after the first berth disappears.")
	var/obj/structure/closet/stationtrauma_drop_pod/lost_pod = allocate(__IMPLIED_TYPE__, get_turf(ship))
	var/mob/living/carbon/human/consistent/passenger = allocate(__IMPLIED_TYPE__, lost_pod)
	ADD_TRAIT(passenger, TRAIT_GODMODE, TRAIT_SOURCE_UNIT_TESTS)
	TEST_ASSERT(console.launch_pod(navigation, lost_pod, target.id, "site", pilot), "Launch another capsule before the last berth is lost.")
	var/datum/stationtrauma_drop_flight/lost_flight = lost_pod.flight
	allocated += lost_flight
	qdel(second_port, force = TRUE)
	TEST_ASSERT(QDELETED(target) && !length(test_sector.fixed_combat_sites), "Withdrawing the final berth must remove the contact.")
	lost_flight.arrive()
	var/datum/stationtrauma_lost_space/incident = SSovermap.get_rescue_level(lost_pod.z)
	var/obj/item/stationtrauma_distress_beacon/beacon = locate() in get_turf(lost_pod)
	if(beacon)
		allocated += beacon
	TEST_ASSERT(lost_flight.result == "rescue" && beacon?.active && incident?.has_casualty(passenger), "The missed capsule must retain its passenger and broadcast from the real rescue level.")
	var/datum/stationtrauma_overmap_site/space/distress/casualty/rescue = incident.rescue_site(passenger)
	rescue.load_map()
	TEST_ASSERT(rescue.berth && rescue.entrance == get_turf(lost_pod), "The native rescue approach must lead to this capsule.")
	passenger.forceMove(get_turf(ship))
	TEST_ASSERT(!incident.has_casualty(passenger) && QDELETED(rescue), "Recovering the passenger must clear that person's rescue approach.")
