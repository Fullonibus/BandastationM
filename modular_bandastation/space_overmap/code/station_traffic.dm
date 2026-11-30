#define ST_STATION_DOCKING_REQUEST_TIME (2 MINUTES)
#define ST_STATION_DOCKING_AUTO_RESPONSE_DELAY (3 SECONDS)

/datum/stationtrauma_overmap_site/space
	/// Navigation destination whose dispatchers can assign this physical berth.
	var/datum/stationtrauma_overmap_site/space/docking_target/docking_target

/// The chart destination owns one traffic service, whether it represents an installation or a ship.
/datum/stationtrauma_overmap_site/space/docking_target
	var/datum/overmap/docking_service/docking_service

/datum/stationtrauma_overmap_site/space/docking_target/Destroy()
	QDEL_NULL(docking_service)
	return ..()

/datum/overmap/ship
	/// The one outstanding request made by this hull, even when its helm chooses another destination.
	var/datum/overmap/docking_request/berth_request

/// The receiver publishes its own berths, handles its inbound requests and assigns their reservations.
/datum/overmap/docking_service
	var/datum/stationtrauma_overmap_site/space/docking_target/target
	var/datum/stationtrauma_overmap_sector/space/sector
	var/list/datum/stationtrauma_overmap_site/space/berths = list()
	VAR_PRIVATE/list/requests_by_ship = list()
	var/automatic = FALSE

/datum/overmap/docking_service/New(datum/stationtrauma_overmap_site/space/docking_target/target, datum/stationtrauma_overmap_sector/space/sector, automatic)
	src.target = target
	src.sector = sector
	src.automatic = automatic

/datum/overmap/docking_service/Destroy()
	for(var/id in requests_by_ship.Copy())
		qdel(requests_by_ship[id])
	for(var/datum/stationtrauma_overmap_site/space/site as anything in berths)
		if(site?.docking_target == target)
			UnregisterSignal(site, COMSIG_QDELETING)
			if(site.berth)
				UnregisterSignal(site.berth, COMSIG_QDELETING)
			site.docking_target = null
	berths.Cut()
	target = null
	sector = null
	return ..()

/// Both mapped and constructed slots join the chart through this publication point.
/datum/stationtrauma_overmap_sector/space/proc/register_docking_berth(datum/stationtrauma_overmap_site/space/site, target_id, target_name)
	if(!is_station_berth(site))
		return FALSE
	var/datum/stationtrauma_overmap_site/space/docking_target/target = sites[target_id]
	if(target && (!istype(target) || target.host != site.host || target.docking_service?.sector != src))
		return FALSE
	if(site.docking_target && site.docking_target != target)
		return FALSE
	if(!target)
		target = new
		target.id = target_id
		target.name = target_name
		target.pos_x = site.pos_x
		target.pos_y = site.pos_y
		target.host = site.host
		var/obj/docking_port/stationary/stationtrauma_space_station/port = site.berth
		target.docking_service = new(target, src, port.auto_approve_docking)
		sites[target_id] = target
		if(!target.host)
			target.territory = territory_at_port(port)
			fixed_combat_sites += target
	target.docking_service.add_berth(site)
	return TRUE

/datum/overmap/docking_service/proc/add_berth(datum/stationtrauma_overmap_site/space/site)
	if(site in berths)
		return
	berths += site
	site.docking_target = target
	RegisterSignal(site, COMSIG_QDELETING, PROC_REF(on_berth_deleted))
	// Hosted and runtime slots already withdraw their chart in their own teardown.
	if(!site.host && !istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard/runtime))
		RegisterSignal(site.berth, COMSIG_QDELETING, PROC_REF(on_fixed_port_deleted))

/// An independently removed chart entry must also disappear from the receiver's assignments.
/datum/overmap/docking_service/proc/on_berth_deleted(datum/stationtrauma_overmap_site/space/site)
	SIGNAL_HANDLER
	var/datum/stationtrauma_overmap_sector/space/home = sector
	if(QDELETED(home))
		return
	home.unregister_docking_berth(site)
	if(home.sites[site.id] == site)
		home.sites -= site.id

/// Docking ports survive ordinary qdel. A forced deletion removes only the chart entry owned by that physical port.
/datum/overmap/docking_service/proc/on_fixed_port_deleted(obj/docking_port/stationary/port, force)
	SIGNAL_HANDLER
	if(!force || QDELETED(sector))
		return
	for(var/datum/stationtrauma_overmap_site/space/site as anything in berths)
		if(site.berth != port)
			continue
		var/datum/stationtrauma_overmap_sector/space/home = sector
		home.unregister_docking_berth(site)
		if(home.sites[site.id] == site)
			home.sites -= site.id
		site.failed = TRUE
		site.berth = null
		if(!site.berth_reservation)
			qdel(site)
		return

/// Return a snapshot so expiry and cancellation can remove entries during traversal.
/datum/overmap/docking_service/proc/get_requests()
	return assoc_to_values(requests_by_ship)

/datum/overmap/docking_service/proc/get_request(ship_id)
	RETURN_TYPE(/datum/overmap/docking_request)
	return requests_by_ship[ship_id]

/datum/overmap/docking_service/proc/forget_request(datum/overmap/docking_request/request)
	if(requests_by_ship[request.ship_id] == request)
		requests_by_ship -= request.ship_id

/// Withdrawing the last berth also removes the chart destination. An unrelated replacement cannot be removed by ID.
/datum/stationtrauma_overmap_sector/space/proc/unregister_docking_berth(datum/stationtrauma_overmap_site/space/site)
	var/datum/stationtrauma_overmap_site/space/docking_target/target = site?.docking_target
	var/datum/overmap/docking_service/service = target?.docking_service
	if(QDELETED(service) || service.sector != src || !service.remove_berth(site))
		return
	if(length(service.berths))
		return
	if(sites[target.id] == target)
		sites -= target.id
	fixed_combat_sites -= target
	qdel(target)

/datum/overmap/docking_service/proc/remove_berth(datum/stationtrauma_overmap_site/space/site)
	if(!berths.Remove(site))
		return FALSE
	UnregisterSignal(site, COMSIG_QDELETING)
	if(site.berth)
		UnregisterSignal(site.berth, COMSIG_QDELETING)
	cancel_berth_requests(site)
	site.revoke_berth()
	site.docking_target = null
	return TRUE

/// A physical berth is assignable only while it belongs to this sector's registry.
/datum/stationtrauma_overmap_sector/space/proc/is_station_berth(datum/stationtrauma_overmap_site/space/site)
	return !QDELETED(site) && sites[site.id] == site && site.physical_docking && !site.pad_parent && !QDELETED(site.berth) \
		&& istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station)

/// Resolve the requested assignment against the live registry and reserve it before either console can act again.
/datum/overmap/docking_service/proc/respond(ship_id, token, approve, dock_id)
	if(!istext(ship_id) || !istext(token) || (approve && !istext(dock_id)))
		return FALSE
	var/datum/overmap/docking_request/request = requests_by_ship[ship_id]
	if(QDELETED(request) || request.token != token || !request.is_current())
		return FALSE
	var/datum/stationtrauma_overmap/space/navigation = request.requester
	if(!approve)
		var/notice = request.reservation ? "Разрешение на стыковку с «[target.name]» отозвано." : "Запрос на стыковку с «[target.name]» отклонён."
		qdel(request)
		navigation.navigation_notice(notice)
		return TRUE
	var/datum/stationtrauma_overmap_site/space/site = sector.sites[dock_id]
	if(!request.can_assign(site))
		return FALSE
	request.reservation = site.reserve_berth(request, navigation)
	if(!request.reservation)
		return FALSE
	request.restart_timeout()
	navigation.navigation_notice("Назначен причал «[site.name]». Приблизьтесь, остановитесь и начните манёвр.")
	return TRUE

/// Closing a berth revokes its clearance. Other assignments and pending requests remain with their receiver.
/datum/overmap/docking_service/proc/cancel_berth_requests(datum/stationtrauma_overmap_site/space/site)
	if(!site || site.docking_target != target)
		return
	for(var/ship_id in requests_by_ship.Copy())
		var/datum/overmap/docking_request/request = requests_by_ship[ship_id]
		if(request.assigned_berth() == site)
			qdel(request)

/datum/overmap/docking_request
	var/datum/overmap/docking_service/service
	var/ship_id
	/// Distinguish old console payloads even after a receiver with the same chart ID has been rebuilt.
	var/token
	var/datum/stationtrauma_overmap/space/requester
	/// Exact assignment, transferred to the operation at native commit.
	var/datum/overmap/berth_reservation/reservation
	var/expires_at
	var/timeout_timer
	/// An old automatic response or expiry cannot revoke a clearance renewed on this request.
	var/timer_revision = 0

/datum/overmap/docking_request/New(datum/overmap/docking_service/service, datum/stationtrauma_overmap/space/requester)
	src.service = service
	src.requester = requester
	ship_id = requester.vessel.shuttle_id
	token = GUID()

/datum/overmap/docking_request/Destroy()
	deltimer(timeout_timer)
	timeout_timer = null
	service?.forget_request(src)
	var/datum/overmap/ship/ship = requester?.vessel?.overmap_ship
	if(ship?.berth_request == src)
		ship.berth_request = null
	reservation?.release(src)
	reservation = null
	service = null
	requester = null
	return ..()

/datum/overmap/docking_request/proc/assigned_berth()
	RETURN_TYPE(/datum/stationtrauma_overmap_site/space)
	return reservation?.site

/// Used by both consoles and the server to reject a stale request or expired clearance.
/datum/overmap/docking_request/proc/is_current()
	var/datum/stationtrauma_overmap_sector/space/sector = service?.sector
	var/datum/stationtrauma_overmap_site/space/docking_target/target = service?.target
	var/datum/stationtrauma_overmap_site/space/site = assigned_berth()
	return world.time < expires_at && !QDELETED(sector) && !QDELETED(target) && sector.sites[target.id] == target \
		&& !QDELETED(requester) && !QDELETED(requester.vessel) && requester.vessel.get_navigation() == requester \
		&& requester.vessel.shuttle_id == ship_id && requester.sector == sector && sector.ships[ship_id] == requester \
		&& service.get_request(ship_id) == src && requester.vessel.overmap_ship.berth_request == src \
		&& requester.selected_destination == target.id && requester.knows_site(target) \
		&& (!reservation || (!QDELETED(site) && !site.failed && site.docking_target == target && sector.is_station_berth(site) && site.berth_reservation == reservation && reservation.holder == src))

/// Shared by manual and automatic assignment, and by the dispatcher when listing eligible berths.
/datum/overmap/docking_request/proc/can_assign(datum/stationtrauma_overmap_site/space/site)
	// Carrier movement is checked independently of reservations for its other berths.
	var/datum/stationtrauma_overmap_site/space/docking_target/target = service.target
	if(reservation || !requester.can_request_station_docking(target) || !requester.carrier_arrival_ready(site) \
		|| !requester.station_berth_available(site, target))
		return FALSE
	return istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard) || requester.vessel.check_dock(site.berth, TRUE)

/// Check a berth's live admission and reservations without searching its physical footprint on a console update.
/datum/stationtrauma_overmap/space/proc/station_berth_available(datum/stationtrauma_overmap_site/space/site, datum/stationtrauma_overmap_site/space/docking_target/target, datum/overmap/berth_reservation/held_reservation)
	var/datum/stationtrauma_overmap_sector/space/home = sector
	if(!istype(home) || !home.is_station_berth(site) || site.docking_target != target || site.failed || site.berth_reservation != held_reservation \
		|| site.berth.get_docked() || stationtrauma_berth_unavailable(site.berth) || !vessel.permits_docking(site))
		return FALSE
	var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
	if(istype(slot))
		return !slot.active_berth && slot.accepts(vessel)
	return vessel.canDock(site.berth) == SHUTTLE_CAN_DOCK

/datum/overmap/docking_request/proc/restart_timeout()
	deltimer(timeout_timer)
	timer_revision++
	expires_at = world.time + ST_STATION_DOCKING_REQUEST_TIME
	if(!reservation && service.automatic)
		timeout_timer = addtimer(CALLBACK(src, PROC_REF(respond_automatically), timer_revision), ST_STATION_DOCKING_AUTO_RESPONSE_DELAY, TIMER_STOPPABLE)
		return
	timeout_timer = addtimer(CALLBACK(src, PROC_REF(expire), timer_revision), ST_STATION_DOCKING_REQUEST_TIME, TIMER_STOPPABLE)

/// Prefer the ship's own class to keep larger berths free for ships that need them.
/datum/overmap/docking_request/proc/respond_automatically(revision)
	if(QDELETED(src) || revision != timer_revision || reservation)
		return
	timeout_timer = null
	if(!is_current())
		qdel(src)
		return
	var/datum/stationtrauma_overmap_site/space/chosen
	for(var/datum/stationtrauma_overmap_site/space/site as anything in service.berths)
		if(!can_assign(site))
			continue
		var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
		if(istype(slot) && slot.accepted_ship_class == requester.vessel.ship_class)
			chosen = site
			break
		if(!chosen)
			chosen = site
	if(chosen && service.respond(ship_id, token, TRUE, chosen.id))
		return
	requester.navigation_notice("У «[service.target.name]» сейчас нет свободного подходящего причала. Повторите запрос позже.")
	qdel(src)

/datum/overmap/docking_request/proc/expire(revision)
	if(QDELETED(src) || revision != timer_revision)
		return
	timeout_timer = null
	if(service?.get_request(ship_id) == src && !QDELETED(requester) && !QDELETED(requester.vessel))
		requester.navigation_notice(reservation ? "Срок разрешения на стыковку истёк." : "Срок запроса на стыковку истёк.")
	qdel(src)

/datum/stationtrauma_overmap/space/proc/station_clearance_required(datum/stationtrauma_overmap_site/space/site)
	if(istype(site, /datum/stationtrauma_overmap_site/space/nukeops_base))
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/home = sector
	return istype(home) && (istype(site, /datum/stationtrauma_overmap_site/space/docking_target) || home.is_station_berth(site))

/datum/stationtrauma_overmap/space/proc/has_station_clearance(datum/stationtrauma_overmap_site/space/site)
	if(!station_clearance_required(site))
		return TRUE
	return assigned_station_berth(site.docking_target) == site

/// Resolve a navigator's logical selection into a physical berth while the reservation is still valid.
/datum/stationtrauma_overmap/space/proc/assigned_station_berth(datum/stationtrauma_overmap_site/space/target)
	var/datum/overmap/docking_request/request = get_station_docking_request()
	if(QDELETED(request) || request.service.target != target || !request.is_current())
		return null
	return request.assigned_berth()

/// A request follows a charted object. A busy compatible berth can become free before the dispatcher answers.
/datum/stationtrauma_overmap/space/proc/can_request_station_docking(datum/stationtrauma_overmap_site/space/docking_target/target)
	var/datum/stationtrauma_overmap_sector/space/home = sector
	if(!istype(target) || !istype(home) || target.docking_service?.sector != home || !knows_site(target) || target.failed || QDELETED(vessel) || vessel.get_navigation() != src \
		|| home.ships[vessel.shuttle_id] != src || target.id != selected_destination || docked || preparing || relocating || ship_docking || jump_target \
		|| istype(boarding_attempt, /datum/stationtrauma_boarding_attempt/station))
		return FALSE
	if(target.host && (target.host in carrier_tree()))
		return FALSE
	for(var/datum/stationtrauma_overmap_site/space/site as anything in target.docking_service.berths)
		if(!home.is_station_berth(site) || site.failed || !vessel.permits_docking(site))
			continue
		var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
		if(!istype(slot) || slot.accepts(vessel))
			return TRUE
	return FALSE

/// Submit a request to the selected object's dispatcher or automatic service.
/datum/stationtrauma_overmap/space/proc/request_station_docking(target_id)
	if(!istext(target_id) || target_id != selected_destination)
		return FALSE
	var/datum/stationtrauma_overmap_site/space/docking_target/target = sites[target_id]
	return istype(target) && target.docking_service?.request(src)

/datum/overmap/docking_service/proc/request(datum/stationtrauma_overmap/space/navigation)
	if(QDELETED(navigation) || target?.docking_service != src || !navigation.can_request_station_docking(target))
		return FALSE
	var/datum/overmap/docking_request/old_request = navigation.get_station_docking_request()
	if(old_request)
		if(old_request.is_current())
			return FALSE
		qdel(old_request)
	var/id = navigation.vessel.shuttle_id
	if(requests_by_ship[id])
		return FALSE
	var/datum/overmap/docking_request/request = new(src, navigation)
	requests_by_ship[id] = request
	navigation.vessel.overmap_ship.berth_request = request
	request.restart_timeout()
	announce_request(navigation)
	return TRUE

/// Command radio and operational station-level traffic consoles announce every docking request.
/datum/overmap/docking_service/proc/announce_request(datum/stationtrauma_overmap/space/navigation)
	var/label = navigation.public_ship_label()
	aas_config_announce(/datum/aas_config_entry/stationtrauma_docking_request, list("SHIP" = label), null, list(RADIO_CHANNEL_COMMAND), command_span = TRUE)
	for(var/obj/machinery/computer/stationtrauma_station_traffic/console as anything in SSmachines.get_machines_by_type_and_subtypes(/obj/machinery/computer/stationtrauma_station_traffic))
		if(!is_station_level(console.z) || !console.is_operational)
			continue
		playsound(console, 'sound/machines/ping.ogg', 40, FALSE)
		console.say("Запрос на стыковку: [label].")

/datum/aas_config_entry/stationtrauma_docking_request
	name = "Command Alert: Docking Request"
	announcement_lines_map = list(
		"Message" = "Запрос на стыковку: %SHIP. Решение — в центре управления полётами.")
	vars_and_tooltips_map = list(
		"SHIP" = "will be replaced with the requesting ship: its transponder callsign, or an unknown vessel.",
	)

/**
 * Warn players on the station of an unauthorized approach. A title uses the priority announcement layout.
 * The caller must HTML-encode interpolated names in the message.
 */
/proc/stationtrauma_announce_hostile_approach(message, title)
	var/sender = "Диспетчерская станции"
	var/content = "[span_bold(sender)]<br>[message]"
	if(title)
		var/header = generate_unique_announcement_header(html_encode(title), sender)
		content = span_announcement_header(header) + span_major_announcement_text(message)
	var/announcement = create_announcement_div(content, "red")
	for(var/mob/recipient as anything in GLOB.player_list)
		var/turf/position = get_turf(recipient)
		if(isnewplayer(recipient) || !position || !is_station_level(position.z))
			continue
		to_chat(recipient, announcement)
		// The siren must play immediately even if announcement TTS is unavailable.
		if(!HAS_TRAIT(recipient, TRAIT_DEAF) && recipient.client?.prefs.read_preference(/datum/preference/toggle/sound_announcements))
			SEND_SOUND(recipient, sound('sound/effects/siren.ogg'))

/datum/stationtrauma_overmap/space/proc/cancel_station_docking()
	var/datum/overmap/docking_request/request = get_station_docking_request()
	if(QDELETED(request))
		return FALSE
	qdel(request)
	return TRUE

/// Consume the approval without releasing the reservation now owned by the physical manoeuvre.
/datum/stationtrauma_overmap/space/proc/consume_station_clearance(datum/stationtrauma_overmap_site/space/site, datum/overmap/berth_reservation/expected_reservation)
	var/datum/overmap/docking_request/request = get_station_docking_request()
	if(!request || !expected_reservation || request.reservation != expected_reservation || request.assigned_berth() != site || !request.is_current())
		return FALSE
	if(!expected_reservation.transfer(request, src, src))
		return FALSE
	request.reservation = null
	qdel(request)
	return TRUE

/datum/stationtrauma_overmap/space/proc/get_station_docking_request()
	RETURN_TYPE(/datum/overmap/docking_request)
	var/datum/overmap/docking_request/request = vessel?.overmap_ship?.berth_request
	return !QDELETED(request) && request.requester == src ? request : null

/datum/stationtrauma_overmap/space/proc/station_docking_data(datum/stationtrauma_overmap_site/space/docking_target/target)
	var/required = istype(target) && !QDELETED(target.docking_service)
	var/datum/overmap/docking_request/request = get_station_docking_request()
	var/current = required && !QDELETED(request) && request.service.target == target && request.is_current()
	var/seconds_left
	if(current)
		var/remaining = !request.reservation && target.docking_service.automatic ? timeleft(request.timeout_timer) : request.expires_at - world.time
		seconds_left = ceil(max(0, remaining) / (1 SECONDS))
	return list(
		"required" = required,
		"state" = current ? (request.reservation ? "approved" : "pending") : "none",
		"canRequest" = required && !current && can_request_station_docking(target),
		"canCancel" = current,
		"expiresIn" = seconds_left,
		"dockName" = current ? request.assigned_berth()?.name : null,
		"automatic" = required && target.docking_service.automatic,
	)

#undef ST_STATION_DOCKING_AUTO_RESPONSE_DELAY
#undef ST_STATION_DOCKING_REQUEST_TIME
