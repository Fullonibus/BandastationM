/** The same drive switch used by the helm allows the worm to find a hull before sonar can see it. */
/datum/unit_test/overmap_space_worm
	parent_type = /datum/unit_test/overmap_docking

/datum/unit_test/overmap_space_worm/Run()
	navigation.sites.Cut()
	navigation.selected_destination = null
	navigation.prepared_site = null
	var/datum/stationtrauma_overmap_sector/space/sector = allocate(__IMPLIED_TYPE__)
	sector.ready = TRUE
	TEST_ASSERT(sector.register(ship.shuttle_id, navigation), "The hull must be in its own sector for the hunt.")
	var/obj/machinery/computer/stationtrauma_space_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	helm.set_machine_stat(helm.machine_stat & ~NOPOWER)
	var/datum/stationtrauma_space_worm/worm = allocate(__IMPLIED_TYPE__, sector, navigation.motion.pos_x + navigation.active_radar_range() + 1, navigation.motion.pos_y)
	var/initial_x = worm.pos_x
	sector.step_kinetics(world.time - 1 SECONDS, world.time, list())
	TEST_ASSERT_EQUAL(worm.pos_x, initial_x, "The worm must ignore the nearby ship with its engines shut down.")
	TEST_ASSERT(navigation.scan_sector(), "The active scanner must be available in free flight.")
	TEST_ASSERT_EQUAL(length(navigation.observer.ship_echo_data()), 0, "The worm outside sonar range must stay off the crew's chart.")

	TEST_ASSERT(navigation.set_engines_running(TRUE), "The working engine must start from the helm.")
	navigation.motion.pos_x -= navigation.sensor_range
	sector.step_kinetics(world.time - 1 SECONDS, world.time, list())
	TEST_ASSERT_EQUAL(worm.pos_x, initial_x, "A distant engine must stay beyond the worm's reach.")
	navigation.motion.pos_x = initial_x - navigation.sensor_range - 1
	sector.step_kinetics(world.time - 1 SECONDS, world.time, list())
	TEST_ASSERT(worm.pos_x < initial_x, "A running engine just beyond passive sensor range must draw the worm toward the ship.")
	TEST_ASSERT(navigation.set_engines_running(FALSE), "The helm must accept the order to cut the engine.")
	var/stopped_x = worm.pos_x
	sector.step_kinetics(world.time - 1 SECONDS, world.time, list())
	TEST_ASSERT_EQUAL(worm.pos_x, stopped_x, "Cutting the engine must stop the pursuit.")

	navigation.motion.pos_x = stopped_x - navigation.active_radar_range() + 1
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "A fresh sonar pulse must cover the new position.")
	var/list/echoes = navigation.observer.ship_echo_data()
	TEST_ASSERT_EQUAL(length(echoes), 1, "Crossing the sonar boundary must yield one fauna contact.")
	var/list/echo = echoes[1]
	var/list/fauna = echo["fauna"]
	TEST_ASSERT(islist(fauna) && fauna["kind"] == "worm" && fauna["name"] == "Космический глист", "The sonar contact must identify the worm species and its display name.")
	TEST_ASSERT(echo["mode"] == "active" && echo["x"] == stopped_x, "The active contact must report the worm at its measured position.")

	// Align chart east with deck east so the shot enters through this wall at the centre of the hull's east face.
	navigation.motion.course = dir2angle(ship.preferred_direction)
	navigation.motion.pos_x = stopped_x - 75
	var/turf/hull_edge = locate(ship.x + 1, ship.y + 1, ship.z)
	hull_edge = hull_edge.ChangeTurf(/turf/closed/wall)
	var/turf/adjacent_deck = get_step(hull_edge, NORTH)
	var/turf/outside_deck = get_step(hull_edge, SOUTHEAST)
	outside_deck = outside_deck.ChangeTurf(/turf/open/floor/plating)
	TEST_ASSERT(navigation.set_engines_running(TRUE), "Restarting the engine in spitting range must attract the worm again.")
	sector.step_kinetics(world.time - 1 SECONDS, world.time, list())
	TEST_ASSERT_EQUAL(length(sector.kinetic_shots), 1, "The worm must launch a shot onto the sector map.")
	TEST_ASSERT(navigation.set_engines_running(FALSE), "The target must be able to cut its engine after the shot.")
	var/deadline = world.time + 12 SECONDS
	UNTIL(hull_edge.GetComponent(/datum/component/acid) || world.time >= deadline)
	var/datum/component/acid/direct_acid = hull_edge.GetComponent(/datum/component/acid)
	TEST_ASSERT_NOTNULL(direct_acid, "The launched glob must reach and corrode actual hull plating after engine shutdown.")
	var/datum/component/acid/splash_acid = adjacent_deck.GetComponent(/datum/component/acid)
	TEST_ASSERT_NOTNULL(splash_acid, "The same glob must splash acid onto adjacent hull plating.")
	TEST_ASSERT(direct_acid.acid_volume > 50 && direct_acid.acid_volume > splash_acid.acid_volume, "The direct hit must leave a heavier acid coating than the splash or the old glob.")
	TEST_ASSERT(direct_acid.acid_power > splash_acid.acid_power, "The direct coating must corrode more strongly than the splash.")
	TEST_ASSERT_NULL(outside_deck.GetComponent(/datum/component/acid), "Splash must stay within the targeted hull, even next to an acidable tile.")

	worm.take_damage(worm.health)
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The scanner must sample the worm again after the lethal hit.")
	echoes = navigation.observer.ship_echo_data()
	TEST_ASSERT(length(echoes) == 1 && echoes[1]["id"] == echo["id"] && echoes[1]["fauna"]["dead"], "The same sonar contact must now identify the worm as dead.")

/** Two crews cutting the same sector carcass must share a single harvest. */
/datum/unit_test/overmap_space_worm_harvest
	parent_type = /datum/unit_test/overmap_docking/ship_pair

/datum/unit_test/overmap_space_worm_harvest/Run()
	host_navigation.motion.pos_x = navigation.motion.pos_x
	host_navigation.motion.pos_y = navigation.motion.pos_y
	navigation.motion.course = dir2angle(ship.preferred_direction)
	host_navigation.motion.course = dir2angle(host_ship.preferred_direction)
	var/datum/stationtrauma_space_worm/worm = allocate(__IMPLIED_TYPE__, ship_sector, navigation.motion.pos_x + 3, navigation.motion.pos_y)
	navigation.update_exterior_contacts()
	host_navigation.update_exterior_contacts()
	var/obj/structure/stationtrauma_space_worm/body = navigation.worm_projections?[worm]
	var/obj/structure/stationtrauma_space_worm/peer_body = host_navigation.worm_projections?[worm]
	TEST_ASSERT(body && peer_body && body.z != peer_body.z, "Both flight decks must show the same worm.")
	var/turf/first_site = get_turf(body)
	var/turf/second_site = get_turf(peer_body)

	var/mob/living/carbon/human/consistent/slow/first_crew = allocate(__IMPLIED_TYPE__, first_site)
	var/mob/living/carbon/human/consistent/second_crew = allocate(__IMPLIED_TYPE__, second_site)
	var/obj/item/knife/kitchen/knife = allocate(__IMPLIED_TYPE__, first_site)
	var/obj/item/knife/kitchen/peer_knife = allocate(__IMPLIED_TYPE__, second_site)
	first_crew.put_in_active_hand(knife)
	second_crew.put_in_active_hand(peer_knife)
	click_wrapper(second_crew, peer_body)
	TEST_ASSERT(!QDELETED(worm) && worm.health > 0 && worm.health < initial(worm.health), "A knife must still wound the living worm.")
	worm.take_damage(worm.health)
	INVOKE_ASYNC(src, PROC_REF(click_wrapper), first_crew, body)
	TEST_ASSERT(DOING_INTERACTION_WITH_TARGET(first_crew, body), "The first crew must be cutting when the other ship reaches the carcass.")
	click_wrapper(second_crew, peer_body)
	var/deadline = world.time + 15 SECONDS
	UNTIL(!length(first_crew.do_afters) || world.time >= deadline)
	TEST_ASSERT(QDELETED(worm) && QDELETED(body) && QDELETED(peer_body) && !(worm in ship_sector.space_worms), "Harvest must consume the sector animal and both deck projections.")

	var/list/slabs = first_site.get_all_contents_type(/obj/item/food/meat/slab/space_worm) + second_site.get_all_contents_type(/obj/item/food/meat/slab/space_worm)
	var/list/glands = first_site.get_all_contents_type(/obj/item/space_worm_acid_gland) + second_site.get_all_contents_type(/obj/item/space_worm_acid_gland)
	allocated += slabs + glands
	TEST_ASSERT_EQUAL(length(slabs), 3, "Both attempts together must yield three cuts of meat.")
	TEST_ASSERT_EQUAL(length(glands), 1, "There must be a single acid gland between the two decks.")
	var/obj/item/space_worm_acid_gland/gland = glands[1]
	for(var/obj/item/food/meat/slab/cut as anything in slabs)
		TEST_ASSERT_EQUAL(cut.loc, gland.loc, "All meat must be recoverable alongside the gland.")

	var/mob/living/carbon/human/butcher = gland.loc == first_site ? first_crew : second_crew
	var/obj/item/reagent_containers/cup/mortar/mortar = allocate(__IMPLIED_TYPE__, gland.loc)
	butcher.put_in_hands(gland)
	gland.melee_attack_chain(butcher, mortar)
	TEST_ASSERT_EQUAL(mortar.grinded, gland, "The harvested gland must fit into a mortar for processing.")
	mortar.grind_item(gland, butcher)
	TEST_ASSERT_EQUAL(mortar.reagents.get_reagent_amount(/datum/reagent/toxin/acid), 10, "Grinding the gland must recover ten units of acid.")

/** A targeted admin spawn must give the selected hull a new sonar contact, even inside a nebula. */
/datum/unit_test/overmap_space_worm_targeted_spawn
	parent_type = /datum/unit_test/overmap_docking

/datum/unit_test/overmap_space_worm_targeted_spawn/Run()
	var/datum/stationtrauma_overmap_sector/space/sector = allocate(__IMPLIED_TYPE__)
	sector.ready = TRUE
	navigation.sites -= site.id
	sector.sites[site.id] = site
	TEST_ASSERT(sector.register(ship.shuttle_id, navigation), "The selected hull must start in the spawn sector.")
	var/obj/machinery/computer/stationtrauma_space_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	navigation.motion.pos_x = 2400
	navigation.motion.pos_y = -1400
	var/clear_range = navigation.sensor_range
	sector.zones += new /datum/stationtrauma_overmap_zone("Test nebula", "nebula", navigation.motion.pos_x, navigation.motion.pos_y, 200)
	navigation.process_encounters()
	TEST_ASSERT(navigation.sensor_range < clear_range, "The nebula must reduce the selected ship's actual sensor range.")

	var/datum/stationtrauma_space_worm/worm = sector.spawn_space_worm(navigation)
	TEST_ASSERT(worm && (worm in sector.space_worms), "Targeted spawning must place a worm in the selected ship's sector.")
	var/separation = sqrt((worm.pos_x - navigation.motion.pos_x) ** 2 + (worm.pos_y - navigation.motion.pos_y) ** 2)
	TEST_ASSERT(separation > navigation.radius + worm.radius && separation <= navigation.sensor_range, "The new animal must be clear of the hull and inside its current sonar range.")
	TEST_ASSERT(!navigation.scan_sector(), "The nebula must still suppress active pulses after a targeted spawn.")
	navigation.listen()
	var/list/echoes = navigation.observer.ship_echo_data()
	TEST_ASSERT_EQUAL(length(echoes), 1, "The sonar should report the single spawned animal.")
	var/list/echo = echoes[1]
	var/list/fauna = echo["fauna"]
	TEST_ASSERT(fauna?["kind"] == "worm" && echo["mode"] == "passive" && echo["x"] == worm.pos_x && echo["y"] == worm.pos_y, "A passive fix must identify the spawned worm at its actual coordinates.")

	var/datum/stationtrauma_overmap_sector/space/other_sector = allocate(__IMPLIED_TYPE__)
	TEST_ASSERT(sector.unregister(navigation) && other_sector.register(ship.shuttle_id, navigation), "Move the selected ship to another sector before using its stale selection.")
	TEST_ASSERT_NULL(sector.spawn_space_worm(navigation), "A ship which left the chosen sector must invalidate a targeted spawn.")
	TEST_ASSERT_EQUAL(length(sector.space_worms), 1, "A stale selection must not spawn an extra animal at random.")
	var/datum/stationtrauma_space_worm/random_worm = sector.spawn_space_worm()
	TEST_ASSERT(random_worm && random_worm != worm && (random_worm in sector.space_worms), "An explicit untargeted spawn must still work in a sector without ships.")

/** A stranded container produces one sonar fix and one physical rescue destination per person inside. */
/datum/unit_test/overmap_biosignature_rescue
	parent_type = /datum/unit_test/overmap_docking/evacuation_then_virtual_dock
	var/datum/stationtrauma_overmap_sector/space/rescue_sector
	var/datum/stationtrauma_lost_space/loss

/datum/unit_test/overmap_biosignature_rescue/Destroy()
	if(rescue_sector)
		SSovermap.unregister_sector(rescue_sector)
	return ..()

/datum/unit_test/overmap_biosignature_rescue/Run()
	rescue_sector = allocate(/datum/stationtrauma_overmap_sector/space)
	rescue_sector.ready = TRUE
	rescue_sector.id = "unit_test_biosignature_rescue"
	SSovermap.register_sector(rescue_sector)
	navigation.sites -= site.id
	navigation.selected_destination = null
	navigation.prepared_site = null
	TEST_ASSERT(rescue_sector.register(ship.shuttle_id, navigation), "The rescue ship must have a working sector.")
	var/obj/machinery/computer/stationtrauma_space_navigation/helm = allocate(__IMPLIED_TYPE__, get_turf(ship))
	helm.connect_to_shuttle(FALSE, ship)
	helm.set_machine_stat(helm.machine_stat & ~NOPOWER)
	var/obj/structure/closet/crate/box = allocate(/obj/structure/closet/crate, space.bottom_left_turfs[1])
	var/mob/living/carbon/human/consistent/survivor = allocate(/mob/living/carbon/human/consistent, box)
	var/mob/living/carbon/human/consistent/body = allocate(/mob/living/carbon/human/consistent, box)
	var/mob/living/carbon/human/consistent/rescuer = allocate(/mob/living/carbon/human/consistent, get_turf(ship))
	var/obj/machinery/computer/stationtrauma_space_navigation/console = allocate(/obj/machinery/computer/stationtrauma_space_navigation, get_turf(ship))
	console.vessel = ship
	ADD_TRAIT(survivor, TRAIT_GODMODE, TRAIT_SOURCE_UNIT_TESTS)
	ADD_TRAIT(rescuer, TRAIT_GODMODE, TRAIT_SOURCE_UNIT_TESTS)
	navigation.motion.pos_x = 315
	navigation.motion.pos_y = -280
	// Use a fresh physical level without removing other incidents from the subsystem.
	loss = SSovermap.allocate_rescue_level(rescue_sector, navigation.motion.pos_x, navigation.motion.pos_y, navigation)
	TEST_ASSERT_NOTNULL(loss, "The rescue fixture must have a dedicated level.")
	TEST_ASSERT(navigation.strand(box, EAST), "A container lost overboard must land on a physical open-space level.")
	box.throwing?.finalize()
	qdel(box.drift_handler)
	TEST_ASSERT_EQUAL(navigation.lost_space(), loss, "Recent losses at this location must share the reserved level.")
	TEST_ASSERT(loss.has_casualty(survivor) && loss.has_casualty(body) && !loss.has_casualty(rescuer), "Only the two people who went overboard should register.")
	var/list/bounds = ship.return_coords()
	var/middle_row = round((bounds[2] + bounds[4]) / 2)
	var/search_y = middle_row + (middle_row < world.maxy / 2 ? 25 : -25)
	var/turf/body_turf = locate(world.maxx - TRANSITIONEDGE - 2, search_y, loss.level.z_value)
	box.forceMove(body_turf)
	survivor.forceMove(locate(round(world.maxx / 2), round(world.maxy / 2), body_turf.z))
	TEST_ASSERT_NULL(loss.signal, "A real castaway should not create an SOS transmitter.")
	var/datum/stationtrauma_overmap_sector/space/other_sector = allocate(__IMPLIED_TYPE__)
	other_sector.id = "unit_test_biosignature_neighbor"
	TEST_ASSERT(rescue_sector.unregister(navigation) && other_sector.register(ship.shuttle_id, navigation), "The search ship must enter the neighbouring sector.")
	TEST_ASSERT(navigation.scan_sector() && !length(navigation.observer.ship_echo_data()), "Another sector must not receive either human contact at the same chart coordinates.")
	TEST_ASSERT(other_sector.unregister(navigation) && rescue_sector.register(ship.shuttle_id, navigation), "The search ship must return to the lost crew's sector.")
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The navigation sonar must scan the site of the loss.")
	var/list/echoes = navigation.observer.ship_echo_data()
	TEST_ASSERT_EQUAL(length(echoes), 2, "Two silent castaways at one chart position must have distinct sonar echoes.")
	var/list/body_fix = navigation.observer.ship_sensor_observation(WEAKREF(body))
	var/list/survivor_fix = navigation.observer.ship_sensor_observation(WEAKREF(survivor))
	TEST_ASSERT(body_fix && survivor_fix && body_fix["id"] != survivor_fix["id"], "Each body needs its own stable crew contact number.")
	var/number = body_fix["id"]
	body.death()
	TEST_ASSERT(!body_fix["fauna"]["dead"], "A stored live sample must not change between sonar observations.")
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The next pulse must sample the person's new state.")
	echoes = navigation.observer.ship_echo_data()
	var/list/body_echo
	for(var/list/echo as anything in echoes)
		if(echo["id"] == number)
			body_echo = echo
	TEST_ASSERT(body_echo && body_echo["fauna"]["kind"] == "human" && body_echo["fauna"]["dead"], "The same crew contact must now report a human body.")
	TEST_ASSERT(body_echo["x"] == loss.pos_x && body_echo["y"] == loss.pos_y, "A body in a container must retain the charted location of its loss.")
	TEST_ASSERT(navigation.set_engines_running(TRUE), "The rescue helm must have real engine thrust.")
	navigation.throttle = 50
	body_fix = navigation.observer.ship_sensor_observation(WEAKREF(body))
	body_fix["seen"] = world.time - 5 MINUTES
	TEST_ASSERT(!navigation.approach_biosignature(number), "An expired fix must not launch a rescue approach.")
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "A recent fix must be available for the rescue.")
	body_fix = navigation.observer.ship_sensor_observation(WEAKREF(body))
	number = body_fix["id"]
	navigation.observer.record_contact_observation("ship_only", loss.pos_x, loss.pos_y, "active")
	TEST_ASSERT(!navigation.approach_biosignature(navigation.observer.ship_observations["ship_only"]["id"]), "A ship's sensor fix must not launch a biological approach.")
	navigation.motion.pos_x -= 80
	TEST_ASSERT(navigation.approach_biosignature(number), "The helm must accept a fresh human contact with its engines running.")
	var/datum/stationtrauma_overmap_site/space/distress/casualty/target = loss.rescue_site(body)
	TEST_ASSERT(navigation.autopilot && navigation.selected_docking_site() == target, "The helm must select this body's real destination and engage autopilot.")
	var/datum/stationtrauma_overmap_site/space/distress/casualty/other_target = loss.rescue_site(survivor)
	TEST_ASSERT(target && other_target && target != other_target, "People separated on the same level must have independent approaches.")
	other_target.load_map()
	TEST_ASSERT_EQUAL(other_target.entrance, get_turf(survivor), "A different person's rescue berth must open beside that person.")
	var/obj/item/stationtrauma_distress_beacon/beacon = allocate(/obj/item/stationtrauma_distress_beacon, get_turf(survivor))
	beacon.attack_self(survivor)
	TEST_ASSERT(loss.signal && loss.signal != target, "An independent distress beacon must have its own SOS route.")
	beacon.attack_self(survivor)
	TEST_ASSERT(!loss.signal && rescue_sector.sites[target.id] == target, "Switching off a beacon must preserve the active biological route.")
	qdel(survivor)
	TEST_ASSERT(length(loss.casualties) == 1 && !(other_target.id in rescue_sector.sites), "Deleting one survivor must withdraw just their berth.")
	loss.last_loss = world.time - 5 MINUTES
	TEST_ASSERT(loss.busy(), "A lone dead body in a container must hold the loss level for recovery even without a transmitting beacon.")
	var/ship_edge = navigation.connection.get_ship_edge(ship.return_coords(), 1, EAST)
	TEST_ASSERT_NOTNULL(ship_edge, "The rescue fixture must have a valid ship-side passage.")
	for(var/turf/tile as anything in block(locate(ship_edge - 1, 1, ship.z), locate(ship_edge, world.maxy, ship.z)))
		borrow_space(tile)
	for(var/tick in 1 to 240)
		navigation.motion.last_update = world.time - 0.5 SECONDS
		rescue_sector.simulated_until = navigation.motion.last_update
		navigation.advance()
		if(!navigation.helm_engaged)
			break
	TEST_ASSERT(!navigation.helm_engaged && navigation.in_arrival_range(target), "Autopilot must actually reach and stop beside the lost body.")
	var/list/arrival_data = console.ui_data(null)
	var/list/bearing = arrival_data["rescue_bearing"]
	TEST_ASSERT(bearing?["contact_id"] == number && bearing["exit"] == "Выход с середины восточного борта", "Arrival must give the selected human contact its usable exit before docking.")
	TEST_ASSERT(findtext(arrival_data["status"], "Точка назначения достигнута"), "The helm must retain its normal arrival status alongside the scanner reading.")
	TEST_ASSERT(navigation.dock(instant = TRUE), "Docking at the human contact must open the native map passage.")
	TEST_ASSERT(navigation.connection.active && target.entrance == body_turf && navigation.connection.direction == EAST, "The rescue passage must open toward the selected body at the eastern edge.")
	var/east_offset = body_turf.x - target.berth.x
	bearing = console.ui_data(null)["rescue_bearing"]
	var/measured_route = bearing?["route"]
	TEST_ASSERT(findtext(measured_route, "[east_offset] кл. на восток"), "The scanner must report the local distance beyond the actual crossing.")
	box.forceMove(locate(target.berth.x - 2, search_y, body_turf.z))
	TEST_ASSERT_EQUAL(console.ui_data(null)["rescue_bearing"]?["route"], measured_route, "Opening the scanner again must not take a new local measurement.")
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The rescue sonar must be able to resample the moving target.")
	bearing = console.ui_data(null)["rescue_bearing"]
	TEST_ASSERT(!bearing?["exit"] && findtext(bearing?["route"], "Отстыкуйтесь"), "If the body moves behind an open passage, the scanner must replace the old exit with a call for a new approach.")
	body_turf = locate(world.maxx, search_y, body_turf.z)
	box.forceMove(body_turf)
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The next sonar pulse must sample the target at the map edge.")
	bearing = console.ui_data(null)["rescue_bearing"]
	TEST_ASSERT_EQUAL(bearing?["route"], "[world.maxx - target.berth.x] кл. на восток и 25 кл. на [search_y > middle_row ? "север" : "юг"]", "A new sonar pulse must report both local offsets to the body at the last map column.")
	var/turf/outbound_gate = locate(ship_edge, middle_row, ship.z)
	rescuer.forceMove(get_step(outbound_gate, WEST))
	TEST_ASSERT(rescuer.Move(outbound_gate), "The rescuer must be able to enter the east passage from the ship.")
	var/deadline = world.time + 5 SECONDS
	UNTIL(rescuer.z == body_turf.z || world.time >= deadline)
	TEST_ASSERT(rescuer.z == body_turf.z && rescuer.x < body_turf.x, "The rescuer must reach the loss level with the body still ahead.")
	var/turf/beside_body = get_step(body_turf, SOUTH)
	for(var/step_index in 1 to get_dist(rescuer, beside_body))
		TEST_ASSERT(step(rescuer, get_dir(rescuer, beside_body)), "The reported route from midships must be traversable all the way into the edge band.")
	TEST_ASSERT_EQUAL(get_turf(rescuer), beside_body, "The rescuer must reach the last map column beside the body.")
	rescuer.start_pulling(box)
	TEST_ASSERT_EQUAL(rescuer.pulling, box, "The rescuer must be able to grab the container at the map edge.")
	var/turf/return_gate = get_step(locate(target.berth.x, search_y, body_turf.z), WEST)
	for(var/step_index in 1 to get_dist(rescuer, return_gate))
		TEST_ASSERT(step(rescuer, get_dir(rescuer, return_gate)), "The rescuer must be able to tow the container back to the passage.")
	deadline = world.time + 5 SECONDS
	UNTIL(box.z == ship.z || world.time >= deadline)
	TEST_ASSERT(rescuer.z == ship.z && box.z == ship.z && !(body in loss.casualties), "A body towed aboard inside a container must leave the loss registry immediately.")
	TEST_ASSERT_NULL(console.ui_data(null)["rescue_bearing"], "Recovery must withdraw the old directions before the next measurement.")
	navigation.observer.next_scan = world.time
	TEST_ASSERT(navigation.scan_sector(), "The ship must be able to check the silent signal while the passage is still open.")
	bearing = console.ui_data(null)["rescue_bearing"]
	TEST_ASSERT(bearing?["contact_id"] == number && !bearing["exit"] && findtext(bearing["route"], "Пеленг потерян"), "The remembered contact must report the loss of the local signal without retaining the old exit.")
	body_fix = navigation.observer.ship_sensor_observation(WEAKREF(body))
	body_fix["seen"] = world.time - 5 MINUTES
	TEST_ASSERT_NULL(console.ui_data(null)["rescue_bearing"], "The rescue reading must disappear with an expired contact.")
	TEST_ASSERT(!navigation.approach_biosignature(number), "An earlier measurement must not target the rescued passenger.")
	TEST_ASSERT(loss.busy() && navigation.docked == target && navigation.connection.active, "Recovery must keep the occupied rescue passage available for the crew.")
	TEST_ASSERT(!length(loss.casualties) && loss.busy(), "An occupied passage must hold its now empty level against reuse.")
	TEST_ASSERT(navigation.depart(instant = TRUE), "The crew must be able to cast off after bringing the body aboard.")
	TEST_ASSERT(!loss.busy(), "After the last person and ship have departed, the empty level must be reusable.")
