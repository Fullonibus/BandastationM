/// A powered deployment device installed on the relay's physical hull.
/obj/machinery/relay_transport
	icon = 'modular_bandastation/space_overmap/icons/droid_relay.dmi'
	density = TRUE
	anchored = TRUE
	idle_power_usage = 100

/obj/machinery/relay_transport/bluespace
	name = "блюспейс-установка дроидов"
	desc = "Перемещает корпус дроида на заданную точку и возвращает его на корабль."
	icon_state = "transport_bluespace"

/obj/machinery/relay_transport/pod
	name = "капсульная установка дроидов"
	desc = "Отправляет корпус дроида в грузовой капсуле. Возвращает дроида на корабль через блюспейс."
	icon_state = "transport_pod"

/obj/machinery/relay_transport/wrench_act(mob/living/user, obj/item/tool)
	return default_unfasten_wrench(user, tool) == SUCCESSFUL_UNFASTEN ? ITEM_INTERACT_SUCCESS : ITEM_INTERACT_BLOCKING

/obj/machinery/relay_transport/multitool_act(mob/living/user, obj/item/multitool/tool)
	if(!check_rights_for(user.client, R_ADMIN))
		return ITEM_INTERACT_BLOCKING
	var/obj/machinery/overmap_droid_relay/relay = tool.buffer
	if(istype(relay) && relay.link_device(src))
		balloon_alert(user, "установка подключена")
	else
		tool.set_buffer(src)
		balloon_alert(user, "установка сохранена в буфер")
	return ITEM_INTERACT_SUCCESS

/// Whether this device can serve its linked relay aboard the same hull.
/obj/machinery/relay_transport/proc/is_link_ready(obj/machinery/overmap_droid_relay/relay)
	return !QDELETED(src) && !QDELETED(relay) && !(machine_stat & (NOPOWER | BROKEN | MAINT)) \
		&& relay.linked_ship() && relay.valid_link(src) && (WEAKREF(src) in relay.transport_refs)

/// Find a known fixed destination in the current sector's normal arrival range without loading its map.
/obj/machinery/relay_transport/proc/target_site(obj/machinery/overmap_droid_relay/relay, site_id)
	if(!istext(site_id) || !is_link_ready(relay))
		return null
	var/obj/docking_port/mobile/stationtrauma_space/ship = relay.linked_ship()
	var/datum/stationtrauma_overmap/space/navigation = ship.get_navigation()
	if(QDELETED(navigation) || !navigation.is_operational())
		return null
	for(var/datum/stationtrauma_overmap/space/hull = navigation; hull; hull = hull.carrier_host())
		if(hull.relocating || hull.approach_started || hull.jump_target || hull.ship_docking)
			return null
	var/datum/stationtrauma_overmap_site/space/site = navigation.sector?.sites[site_id]
	if(QDELETED(site) || site.failed || site.host || istype(site, /datum/stationtrauma_overmap_site/space/docking_target) || istype(site, /datum/stationtrauma_overmap_site/space/distress) \
		|| !navigation.knows_site(site) || !navigation.in_arrival_range(site))
		return null
	if(site.awaits_map() || site.get_territory())
		return site
	return null

/// Choose a destination after the native loader finishes, then recheck the chosen tile and device.
/obj/machinery/relay_transport/proc/resolve_target(obj/machinery/overmap_droid_relay/relay, site_id, mode, turf/aimed_tile, obj/item/relay_beacon/beacon)
	if(!(mode in list("random", "aimed", "beacon")))
		return null
	var/datum/stationtrauma_overmap_site/space/site = target_site(relay, site_id)
	if(!site)
		return null
	site.request_map()
	while(site.loading_map)
		sleep(1 SECONDS)
		if(target_site(relay, site_id) != site)
			return null
	if(target_site(relay, site_id) != site || QDELETED(site.berth))
		return null

	var/turf/destination
	switch(mode)
		if("aimed")
			destination = aimed_tile
		if("beacon")
			destination = beacon?.active_turf(relay)
		if("random")
			destination = site.get_territory()?.random_drop_turf()
	return target_site(relay, site_id) == site && !site.loading_map && site.get_territory()?.contains(destination) && overmap_drop_turf(destination) ? destination : null

/// Synchronous admission for a physically suitable tile of the selected destination.
/obj/machinery/relay_transport/proc/target_valid(obj/machinery/overmap_droid_relay/relay, site_id, turf/destination)
	if(!overmap_drop_turf(destination))
		return FALSE
	var/datum/stationtrauma_overmap_site/space/site = target_site(relay, site_id)
	return site && !site.loading_map && site.get_territory()?.contains(destination)

/// Dispatch one body pre-admitted by the relay to its destination.
/obj/machinery/relay_transport/proc/deploy(mob/living/basic/relay_droid/unit, turf/destination)
	return teleport_unit(unit, destination)

/// Return one live body to its carrier via the normal bluespace channel.
/obj/machinery/relay_transport/proc/recall(mob/living/basic/relay_droid/unit, turf/destination)
	return teleport_unit(unit, destination)

/// Keep the destination exact even though carried bluespace items can scatter normal teleports.
/obj/machinery/relay_transport/proc/teleport_unit(mob/living/basic/relay_droid/unit, turf/destination)
	if(QDELETED(src) || QDELETED(unit) || QDELETED(destination) || unit.stat == DEAD || unit.in_transit)
		return FALSE
	for(var/obj/item/carried as anything in unit.get_all_contents_type(/obj/item))
		if(HAS_TRAIT(carried, TRAIT_BLUESPACE_INTERFERENCE))
			to_chat(unit, span_warning("Перемещение заблокировано блюспейс-помехами."))
			return FALSE
	return do_teleport(unit, destination)

/obj/machinery/relay_transport/pod/deploy(mob/living/basic/relay_droid/unit, turf/destination)
	if(QDELETED(src) || QDELETED(unit) || unit.stat == DEAD || unit.in_transit || !overmap_drop_turf(destination))
		return FALSE
	var/atom/source_location = unit.loc
	var/turf/origin = get_turf(unit)
	if(!origin)
		return FALSE
	var/obj/structure/closet/supplypod/podspawn/relay_payload/pod = new
	pod.origin = origin
	pod.destination = destination
	pod.ship_ref = WEAKREF(SSshuttle.get_containing_shuttle(src))
	unit.in_transit = TRUE
	if(!unit.forceMove(pod) || unit.loc != pod)
		unit.in_transit = FALSE
		qdel(pod)
		return FALSE
	var/obj/effect/pod_landingzone/relay_payload/landing_zone = new(destination, pod)
	if(QDELETED(landing_zone) || QDELETED(pod))
		if(!QDELETED(pod))
			qdel(pod)
		if(!QDELETED(unit) && !QDELETED(source_location))
			unit.forceMove(source_location)
		return FALSE
	pod.dispatched = TRUE
	return TRUE

/// Disposable cargo pod with the native descent, opening and departure animations.
/obj/structure/closet/supplypod/podspawn/relay_payload
	specialised = TRUE
	name = "транспортная капсула дроидов"
	desc = "Грузовая капсула с корпусом дроида."
	pod_flags = FIRST_SOUNDS
	/// Safe original turf used if the landing zone is lost before the capsule arrives.
	var/turf/origin
	/// Precise delivery tile authorized by the transport at launch.
	var/turf/destination
	/// Ship that dispatched the capsule, used to recover its payload even after the ship moves.
	var/datum/weakref/ship_ref
	/// The transport committed the launch and released the source chassis.
	var/dispatched = FALSE
	/// The native opening is releasing the droid on the authorized destination.
	var/delivering = FALSE

/obj/structure/closet/supplypod/podspawn/relay_payload/Initialize(mapload)
	. = ..()
	rubble_type = RUBBLE_NONE

/obj/structure/closet/supplypod/podspawn/relay_payload/open_pod(atom/movable/holder, broken = FALSE, forced = FALSE)
	if(!broken && !opened)
		var/mob/living/basic/relay_droid/unit = locate() in contents
		var/datum/stationtrauma_overmap_site/space/site = unit?.site_ref?.resolve()
		if(get_turf(src) != destination || !site?.get_territory()?.contains(destination) || !overmap_drop_turf(destination, src, exclude_mobs = TRUE))
			qdel(src)
			return
		delivering = TRUE
	return ..()

/obj/structure/closet/supplypod/podspawn/relay_payload/Exited(atom/movable/gone, direction)
	. = ..()
	var/mob/living/basic/relay_droid/unit = gone
	if(!istype(unit))
		return
	unit.in_transit = FALSE
	if(!delivering)
		unit.site_ref = null

/obj/structure/closet/supplypod/podspawn/relay_payload/Destroy(force)
	for(var/mob/living/basic/relay_droid/unit in src)
		if(QDELETED(unit))
			continue
		var/obj/machinery/overmap_droid_relay/relay = unit.relay_ref?.resolve()
		var/obj/docking_port/mobile/stationtrauma_space/ship = ship_ref?.resolve()
		var/onboard_relay = dispatched && ship && relay?.linked_ship() == ship
		var/turf/return_turf = QDELETED(origin) ? null : origin
		if(onboard_relay)
			return_turf = get_turf(relay)
			for(var/direction in GLOB.alldirs)
				var/turf/adjacent = get_step(relay, direction)
				if(isfloorturf(adjacent) && ship.shuttle_areas[get_area(adjacent)] && !adjacent.is_blocked_turf())
					return_turf = adjacent
					break
		else if(ship && (!isfloorturf(return_turf) || !ship.is_in_shuttle_bounds(return_turf)))
			return_turf = get_turf(ship)
		if(return_turf)
			unit.forceMove(return_turf)
		if(onboard_relay && unit.loc == return_turf)
			relay.stow_unit(unit)
	origin = null
	destination = null
	ship_ref = null
	return ..()

/// The marker owns the cargo pod until the native landing hands it off to its opening timer.
/obj/effect/pod_landingzone/relay_payload
	/// True once the marker's animation has finished normally.
	var/landed = FALSE

/obj/effect/pod_landingzone/relay_payload/Initialize(mapload, obj/structure/closet/supplypod/podspawn/relay_payload/cargo_pod)
	. = ..()
	if(!QDELETED(cargo_pod))
		RegisterSignal(cargo_pod, COMSIG_QDELETING, PROC_REF(pod_lost))

/obj/effect/pod_landingzone/relay_payload/end_launch()
	landed = TRUE
	return ..()

/obj/effect/pod_landingzone/relay_payload/Destroy()
	if(!QDELETED(pod))
		UnregisterSignal(pod, COMSIG_QDELETING)
		if(!landed)
			qdel(pod)
	pod = null
	QDEL_NULL(helper)
	smoke_effects = null
	return ..()

/obj/effect/pod_landingzone/relay_payload/proc/pod_lost()
	SIGNAL_HANDLER
	qdel(src)

/// Portable marker; only its bound relay can use a transmission from the ground.
/obj/item/relay_beacon
	name = "маяк высадки дроидов"
	desc = "Укажите этому маяку реле, включите его в руке и положите на место высадки."
	icon = 'modular_bandastation/space_overmap/icons/droid_relay.dmi'
	icon_state = "beacon"
	inhand_icon_state = "beacon"
	lefthand_file = 'icons/mob/inhands/items/devices_lefthand.dmi'
	righthand_file = 'icons/mob/inhands/items/devices_righthand.dmi'
	w_class = WEIGHT_CLASS_SMALL
	light_system = OVERLAY_LIGHT
	light_range = 1
	light_power = 0.3
	light_on = FALSE
	/// Owning relay network, if paired.
	var/datum/weakref/relay_ref
	/// Preserve the display order even when an older beacon is paired to this relay later.
	var/registration_order
	/// Whether the transmitter is switched on.
	var/active = FALSE

/obj/item/relay_beacon/Initialize(mapload)
	. = ..()
	var/static/next_order = 0
	registration_order = ++next_order

/obj/item/relay_beacon/Destroy()
	var/obj/machinery/overmap_droid_relay/relay = relay_ref?.resolve()
	relay?.deployment_beacons.Remove(src)
	relay_ref = null
	return ..()

/// A new pairing resets the transmitter so an old placement cannot carry over to another relay.
/obj/item/relay_beacon/proc/bind(obj/machinery/overmap_droid_relay/relay)
	var/obj/machinery/overmap_droid_relay/previous = relay_ref?.resolve()
	if(previous == relay || (relay && QDELETED(relay)))
		return
	previous?.deployment_beacons.Remove(src)
	relay_ref = relay ? WEAKREF(relay) : null
	if(relay)
		BINARY_INSERT(src, relay.deployment_beacons, /obj/item/relay_beacon, src, registration_order, COMPARE_KEY)
	active = FALSE
	set_light_on(FALSE)

/// An active beacon directly on the ground is eligible only for the relay that paired it.
/obj/item/relay_beacon/proc/active_turf(obj/machinery/overmap_droid_relay/relay)
	if(!QDELETED(src) && !QDELETED(relay) && active && isturf(loc) && relay_ref?.resolve() == relay)
		return loc
	return null

/obj/item/relay_beacon/attack_self(mob/user)
	. = ..()
	if(.)
		return
	if(!relay_ref?.resolve())
		balloon_alert(user, "маяк не привязан")
		return TRUE
	active = !active
	set_light_on(active)
	balloon_alert(user, active ? "маяк включён" : "маяк выключен")
	return TRUE
