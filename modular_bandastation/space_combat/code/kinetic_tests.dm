/** A moving hull can cross the shot between processing steps even when both sampled endpoints miss. */
/datum/unit_test/overmap_kinetic_crossing/Run()
	var/datum/overmap/kinetic_shot/shot = allocate(/datum/overmap/kinetic_shot)
	shot.sector_x = 0
	shot.sector_y = 0
	var/fraction = shot.contact_fraction(10, 0, 5, 5, 0, -10, 2)
	TEST_ASSERT_NOTNULL(fraction, "The swept path missed a moving hull crossing the middle of the shot.")
	TEST_ASSERT(abs(fraction - 0.3586) < 0.001, "The contact must be the entry, before the paths cross in the middle.")
	TEST_ASSERT_NULL(shot.contact_fraction(10, 0, 5, 5, 0, 0, 2), "A stationary hull clear of the trajectory must not be hit.")

/// A shot that runs out of range between processing ticks must publish its terminal echo on that tick.
/datum/unit_test/overmap_kinetic_range/Run()
	var/datum/overmap/sector/space/sector = allocate(__IMPLIED_TYPE__)
	var/datum/overmap/kinetic_shot/shot = allocate(__IMPLIED_TYPE__)
	shot.sector_ref = WEAKREF(sector)
	shot.direction_x = 1
	shot.direction_y = 0
	shot.sector_x = 0
	shot.sector_y = 0
	shot.remaining = 1
	shot.start_sector_travel(sector, world.time - 0.2 SECONDS)
	sector.step_kinetics(shot.last_update, world.time, list())
	TEST_ASSERT_NOTNULL(shot.finished_at, "The final partial step must end the shot without leaving a rounding residual.")
	TEST_ASSERT_EQUAL(shot.sector_x, 1, "The terminal echo must stop exactly at maximum range.")

/// A station behind a hull must let a shot reach it across multiple processing steps.
/datum/unit_test/overmap_kinetic_station_cover
	parent_type = /datum/unit_test/overmap_docking
	standalone_fixture_berth = TRUE

/datum/unit_test/overmap_kinetic_station_cover/Run()
	navigation.sites.Cut()
	navigation.selected_site_id = null
	navigation.prepared_site = null
	var/datum/overmap/sector/space/sector = navigation.sector
	sector.ready = TRUE
	TEST_ASSERT(navigation.kinetic_exposed(), "The target ship must be exposed to sector fire.")
	site.sector_x = 200
	site.sector_y = 0
	sector.sites[site.id] = site
	sector.register_docking_berth(site, "traffic:unit_test", "Test station")

	sector.place_ship(navigation, 170, 0, navigation.motion.heading)
	var/datum/overmap/kinetic_shot/shot = launch_test_shot(sector)
	TEST_ASSERT_NULL(shot.finished_at, "Entering the station's approach radius must leave the shot in flight.")
	step_shot(sector, shot, 1 SECONDS)
	TEST_ASSERT_NOTNULL(shot.finished_at, "The shot must contact the ship in front of the station.")
	TEST_ASSERT(abs(shot.sector_x - (navigation.motion.sector_x - navigation.radius)) < 0.05, "The contact must be with the near edge of the ship.")

	sector.place_ship(navigation, 230, navigation.motion.sector_y, navigation.motion.heading)
	shot = launch_test_shot(sector)
	step_shot(sector, shot, 2 SECONDS)
	TEST_ASSERT_NOTNULL(shot.finished_at, "The station must intercept a shot at a ship behind it.")
	TEST_ASSERT(abs(shot.sector_x - site.sector_x) < 0.05, "The shot must stop at the station before reaching the hull.")

	// The station still has width on the chart, and a shot beyond it can reach a ship behind it.
	sector.place_ship(navigation, navigation.motion.sector_x, 40, navigation.motion.heading)
	shot = launch_test_shot(sector, navigation.motion.sector_y)
	step_shot(sector, shot, 2 SECONDS)
	TEST_ASSERT(abs(shot.sector_x - site.sector_x) < 0.05, "A shot within the station's lateral extent must still hit it.")

	sector.place_ship(navigation, navigation.motion.sector_x, 90, navigation.motion.heading)
	shot = launch_test_shot(sector, navigation.motion.sector_y)
	step_shot(sector, shot, 2 SECONDS)
	TEST_ASSERT(abs(shot.sector_x - (navigation.motion.sector_x - navigation.radius)) < 0.05, "A shot outside that extent must reach the ship behind the station.")

/datum/unit_test/overmap_kinetic_station_cover/proc/launch_test_shot(datum/overmap/sector/space/sector, shot_y = 0)
	var/datum/overmap/kinetic_shot/shot = allocate(__IMPLIED_TYPE__)
	shot.sector_ref = WEAKREF(sector)
	shot.projectile_type = /obj/projectile/bullet/overmap_kinetic/site_test
	shot.sector_x = 110
	shot.sector_y = shot_y
	shot.direction_x = 1
	shot.direction_y = 0
	shot.remaining = 160
	shot.start_sector_travel(sector)
	step_shot(sector, shot, 0.4 SECONDS)
	return shot

/datum/unit_test/overmap_kinetic_station_cover/proc/step_shot(datum/overmap/sector/space/sector, datum/overmap/kinetic_shot/shot, duration)
	sector.step_kinetics(shot.last_update, shot.last_update + duration, list((navigation) = list(navigation.motion.sector_x, navigation.motion.sector_y)))

/// A hull that stopped at the end of a crossing still intersects the shot during that interval.
/datum/overmap/kinetic_shot/unit_test_crossing
	var/datum/weakref/hit_ref
	/// Sequence of physical deliveries to the same hull within a single sector step.
	var/list/deliveries

/// Record the contacted hull; fixed site and worm tests exercise physical delivery separately.
/datum/overmap/kinetic_shot/unit_test_crossing/project_into_hull(datum/overmap/navigation/space/target, offset_x, offset_y, strength)
	hit_ref = WEAKREF(target)
	deliveries += src

/datum/unit_test/overmap_docking/kinetic_step_order
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_docking/kinetic_step_order/Run()
	var/acceleration = navigation.get_braking_acceleration()
	TEST_ASSERT(acceleration > 0, "The real crossing hull must have working engines to brake.")
	// A full stop from this speed carries the hull 80 m, from +40 to -40 along the north axis.
	var/initial_speed = sqrt(160 * acceleration)
	var/duration = ceil(initial_speed / acceleration + 1) * (1 SECONDS)
	var/shot_range = /obj/projectile/bullet/overmap_kinetic::sector_speed * duration / (1 SECONDS)
	var/crossing_x = shot_range / 2
	var/glob_x = crossing_x - 1.5 * /obj/projectile/bullet/overmap_kinetic/worm_acid::sector_speed
	var/first_contact
	for(var/reverse in list(FALSE, TRUE))
		if(reverse)
			// Reinsert the first hull last through the production registry.
			TEST_ASSERT(ship_sector.unregister(navigation) && ship_sector.register(ship.shuttle_id, navigation), "Reversing registration must keep both hulls in the sector.")
		var/from_time = max(ship_sector.simulated_until, world.time)
		ship_sector.advance_to(from_time)
		ship_sector.place_ship_at_boundary(navigation, crossing_x, 40, navigation.motion.heading, 0, -initial_speed, from_time)
		navigation.request_brake()
		ship_sector.start_motion_interval(navigation, from_time)
		ship_sector.place_ship_at_boundary(host_navigation, crossing_x + 40, 0, host_navigation.motion.heading, timestamp = from_time)
		var/datum/overmap/kinetic_shot/unit_test_crossing/hit = make_shot(0, 0, shot_range)
		var/datum/overmap/kinetic_shot/miss = make_shot(0, 70, shot_range)
		var/datum/overmap/kinetic_shot/short = make_shot(crossing_x - 10, 0, 20)
		var/datum/overmap/kinetic_shot/late = make_shot(crossing_x - 10, 0, 15)
		var/datum/overmap/kinetic_shot/unit_test_crossing/glob_hit = make_shot(glob_x, 0, 80)
		var/datum/overmap/kinetic_shot/unit_test_crossing/glob_miss = make_shot(glob_x, 70, 80)
		glob_hit.projectile_type = glob_miss.projectile_type = /obj/projectile/bullet/overmap_kinetic/worm_acid
		var/list/rounds = reverse ? list(glob_miss, glob_hit, late, short, miss, hit) : list(hit, miss, short, late, glob_hit, glob_miss)
		var/list/deliveries = list()
		for(var/datum/overmap/kinetic_shot/unit_test_crossing/shot as anything in rounds)
			shot.deliveries = deliveries
			var/released_at = from_time
			if(shot == late)
				released_at += duration * 0.85
			else if(shot == glob_hit || shot == glob_miss)
				released_at += duration / 2 - 1.5 SECONDS
			shot.start_sector_travel(ship_sector, released_at)
		ship_sector.advance_to(from_time + duration)
		TEST_ASSERT(abs(navigation.motion.sector_y + 40) < 0.05 && navigation.motion.speed == 0, "The crossing must use the native movement and finish at rest.")
		TEST_ASSERT_NOTNULL(hit.finished_at, "The crossing hull must intercept the shot before the distant stationary hull.")
		TEST_ASSERT_EQUAL(hit.hit_ref?.resolve(), navigation, "The nearer moving ship must receive the physical hit.")
		TEST_ASSERT(hit.sector_x >= crossing_x - navigation.radius - 0.05 && hit.sector_x < crossing_x, "The shot must reach the near side of the crossing hull.")
		if(reverse)
			TEST_ASSERT_EQUAL(hit.sector_x, first_contact, "Reversing both hulls and shots must preserve the contact point.")
		first_contact = hit.sector_x
		TEST_ASSERT_EQUAL(miss.sector_x, shot_range, "A shot clear of both hulls must reach the end of its range.")
		TEST_ASSERT_EQUAL(short.sector_x, crossing_x + 10, "A hull crossing after the shot ran out of range must survive the pass.")
		TEST_ASSERT_EQUAL(late.sector_x, crossing_x + 5, "A hull that crossed before muzzle release must not intercept the shot.")
		TEST_ASSERT_EQUAL(glob_hit.hit_ref?.resolve(), navigation, "A worm glob arriving midway through the same interval must hit the crossing hull.")
		TEST_ASSERT(!glob_miss.hit_ref && glob_miss.sector_x == glob_x + 80, "A worm glob off the crossing line must exhaust its range.")
		TEST_ASSERT(length(deliveries) == 2 && deliveries[1] == glob_hit && deliveries[2] == hit, "The slower glob reaches the hull's near edge first; both impact effects must follow contact time.")
		deliveries.Cut()
		for(var/datum/overmap/kinetic_shot/shot as anything in rounds)
			qdel(shot)

/datum/unit_test/overmap_docking/kinetic_step_order/proc/make_shot(x, y, distance)
	var/datum/overmap/kinetic_shot/unit_test_crossing/shot = allocate(__IMPLIED_TYPE__)
	shot.sector_ref = WEAKREF(ship_sector)
	shot.projectile_type = /obj/projectile/bullet/overmap_kinetic/site_test
	shot.sector_x = x
	shot.sector_y = y
	shot.direction_x = 1
	shot.direction_y = 0
	shot.remaining = distance
	return shot

/datum/unit_test/overmap_kinetic_sprite/Run()
	var/obj/projectile/bullet/overmap_kinetic/round = allocate(/obj/projectile/bullet/overmap_kinetic)
	TEST_ASSERT(round.icon_state in icon_states(round.icon), "The native projectile's actual icon resource must contain its sprite.")

/datum/unit_test/overmap_kinetic_projection/Run()
	var/datum/overmap/kinetic_shot/shot = allocate(/datum/overmap/kinetic_shot)
	shot.direction_x = 0
	shot.direction_y = 1
	var/x = round(world.maxx / 2)
	var/y = round(world.maxy / 2)
	var/z = run_loc_floor_bottom_left.z
	var/list/bounds = list(x - 4, y - 10, z, x + 4, y + 10, z)
	TEST_ASSERT_EQUAL(shot.deck_entry(bounds, 0, 0, -20, 20), locate(x, y - 12, z), "A head-on round must enter along the centre line.")
	TEST_ASSERT_EQUAL(shot.deck_entry(bounds, 0, -10, -sqrt(300), 20), locate(x - 2, y - 12, z), "A port offset must be preserved on the narrow face.")
	TEST_ASSERT_EQUAL(shot.deck_entry(bounds, 0, 10, -sqrt(300), 20), locate(x + 2, y - 12, z), "A starboard offset must be preserved on the narrow face.")
	TEST_ASSERT_EQUAL(shot.deck_entry(bounds, 90, 10, -sqrt(300), 20), locate(x - 6, y - 5, z), "Turning the hull must map the same contact halfway across the long face.")
	TEST_ASSERT_EQUAL(shot.deck_entry(bounds, 0, 20, 0, 20), locate(x + 4, y - 12, z), "A tangential hit must run along the edge of the physical hull.")

/datum/unit_test/torn_wall/ship_plasma
	var/turf/flank_wall
	var/turf/open/floor/flank_floor

/datum/unit_test/torn_wall/ship_plasma/Destroy()
	flank_wall?.ChangeTurf(/turf/open/indestructible)
	flank_floor?.ChangeTurf(/turf/open/indestructible)
	flank_wall = flank_floor = null
	return ..()

/// A real impact bursts one tile outward; the shield weakens the direct hit and its splash together.
/datum/unit_test/torn_wall/ship_plasma/Run()
	var/turf/entry = get_step(run_loc_floor_bottom_left, NORTH)
	test_wall = get_step(get_step(entry, EAST), EAST)
	flank_wall = get_step(test_wall, NORTHWEST).ChangeTurf(/turf/closed/wall)
	flank_floor = get_step(test_wall, SOUTHWEST).ChangeTurf(/turf/open/floor/iron)
	var/mob/living/carbon/human/bystander = allocate(/mob/living/carbon/human/consistent, flank_floor)
	var/obj/structure/closet/nearby = allocate(__IMPLIED_TYPE__, get_step(test_wall, EAST))
	var/obj/structure/closet/distant = allocate(__IMPLIED_TYPE__, get_step(nearby, EAST))
	// The first breach vents the room. Keep both splash targets at their measured distances.
	nearby.set_anchored(TRUE)
	distant.set_anchored(TRUE)
	var/datum/overmap/kinetic_shot/shot = allocate(/datum/overmap/kinetic_shot)
	for(var/strength in list(1, 0.5))
		test_wall = test_wall.ChangeTurf(/turf/closed/wall)
		var/integrity = nearby.get_integrity()
		var/obj/projectile/bullet/overmap_kinetic/energy/plasma/bolt = allocate(__IMPLIED_TYPE__, entry)
		shot.fire_incoming(bolt, 90, strength, 3)
		var/deadline = world.time + 2 SECONDS
		UNTIL(QDELETED(bolt) || world.time >= deadline)
		TEST_ASSERT(QDELETED(bolt), "The plasma bolt must complete its physical trajectory.")
		if(strength == 1)
			TEST_ASSERT(!iswallturf(test_wall), "A direct plasma hit must breach fresh plating.")
		else
			TEST_ASSERT(iswallturf(test_wall) && test_wall.GetComponent(/datum/component/torn_wall), "A half-absorbed plasma bolt must leave a repairable tear.")
		TEST_ASSERT_EQUAL(integrity - nearby.get_integrity(), 60 * strength, "Adjacent equipment must take one quarter of the remaining bolt damage.")
	TEST_ASSERT(iswallturf(flank_wall) && flank_wall.GetComponent(/datum/component/torn_wall), "The wave must crack adjacent plating diagonally.")
	TEST_ASSERT(flank_floor.burnt && bystander.get_fire_loss() > 0, "Exposed crew and flooring must be scorched diagonally.")
	TEST_ASSERT_EQUAL(distant.get_integrity(), distant.max_integrity, "The wave must stop after one tile.")

	var/obj/structure/closet/direct = allocate(__IMPLIED_TYPE__, entry)
	var/obj/projectile/bullet/overmap_kinetic/energy/plasma/bolt = allocate(__IMPLIED_TYPE__, entry)
	bolt.damage = 40
	direct.bullet_act(bolt)
	TEST_ASSERT_EQUAL(direct.max_integrity - direct.get_integrity(), 40, "The primary target must take the direct hit exactly once.")
	TEST_ASSERT(locate(/obj/effect/temp_visual/circle_wave) in entry, "A hit on equipment must emit the shockwave at the impact point.")

/datum/unit_test/overmap_autocannon_loading/Run()
	var/obj/machinery/overmap_autocannon_loader/tray = allocate(/obj/machinery/overmap_autocannon_loader)
	var/mob/living/carbon/human/gunner = allocate(/mob/living/carbon/human/consistent)
	// Keep each action open for the ordinary crew duration, including the interrupted second shell.
	gunner.add_or_update_variable_actionspeed_modifier(/datum/actionspeed_modifier/base, multiplicative_slowdown = 1)
	var/obj/item/stack/overmap_autocannon_shell/ammo = allocate(/obj/item/stack/overmap_autocannon_shell, null, 3)
	TEST_ASSERT(gunner.put_in_active_hand(ammo), "The gunner needs the stack in hand.")
	ASYNC
		tray.item_interaction(gunner, ammo, list())
	TEST_ASSERT(DOING_INTERACTION(gunner, tray) && !tray.reserve_shells, "The first shell must wait for a loading action.")
	var/deadline = world.time + 5 SECONDS
	UNTIL(tray.reserve_shells || world.time >= deadline)
	TEST_ASSERT_EQUAL(tray.reserve_shells, 1, "Exactly one round should enter the tray when its first loading action completes.")
	TEST_ASSERT(DOING_INTERACTION(gunner, tray), "Loading the second shell from the stack must start a new action.")
	gunner.dropItemToGround(ammo)
	UNTIL(!DOING_INTERACTION(gunner, tray) || world.time >= deadline)
	TEST_ASSERT(!DOING_INTERACTION(gunner, tray) && tray.reserve_shells == 1 && ammo.get_amount() == 2, "Dropping the stack must interrupt the next shell while preserving the first.")

	var/mob/living/carbon/human/helper = allocate(/mob/living/carbon/human/consistent)
	var/obj/item/stack/overmap_autocannon_shell/last_shell = allocate(/obj/item/stack/overmap_autocannon_shell, helper)
	TEST_ASSERT(helper.put_in_active_hand(last_shell) && gunner.put_in_active_hand(ammo), "Both loaders need their own ammunition.")
	tray.reserve_shells = tray.reserve_capacity - 1
	ASYNC
		tray.item_interaction(gunner, ammo, list())
	TEST_ASSERT(DOING_INTERACTION(gunner, tray), "The gunner must be mid-load when the helper fills the last slot.")
	tray.item_interaction(helper, last_shell, list())
	deadline = world.time + 5 SECONDS
	UNTIL(!DOING_INTERACTION(gunner, tray) || world.time >= deadline)
	TEST_ASSERT_EQUAL(tray.reserve_shells, tray.reserve_capacity, "Two loaders must not overfill the last slot.")
	TEST_ASSERT(QDELETED(last_shell) && ammo.get_amount() == 2 && !DOING_INTERACTION(gunner, tray), "Only the helper who filled the slot may spend a round.")

	tray.reserve_shells--
	tray.item_interaction(gunner, ammo, list())
	var/turf/hand = get_turf(gunner)
	var/shell_visible = FALSE
	for(var/atom/movable/flick_visual/transfer in hand.vis_contents)
		if(transfer.icon == ammo.icon && transfer.icon_state == "shell")
			shell_visible = TRUE
			break
	TEST_ASSERT(shell_visible, "Loading from a cassette must animate a single round moving from the gunner to the tray.")
