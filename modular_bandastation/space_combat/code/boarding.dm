/datum/overmap/navigation/space
	/// A hostile reservation, separate from helm locks and the eventual physical connection.
	var/datum/overmap/boarding_attempt/boarding_attempt

/** Reuse the voluntary docking footprint checks while retaining both pilots' normal controls. */
/datum/overmap/navigation/space/proc/boarding_problem(datum/overmap/navigation/space/defender, datum/overmap/boarding_attempt/attempt)
	if(QDELETED(defender) || defender == src || sector != defender.sector || !available_for_ship_docking(attempt) || !defender.available_for_ship_docking(attempt) \
		|| jump || defender.jump || berth_operation || defender.berth_operation)
		return "один из кораблей вышел из свободного полёта"
	if(defender.motion.speed > OVERMAP_BOARDING_SPEED)
		return "цель разогналась выше [OVERMAP_BOARDING_SPEED] км/с"
	if(motion.speed > OVERMAP_BOARDING_SPEED)
		return "наш корабль разогнался выше [OVERMAP_BOARDING_SPEED] км/с"
	if((motion.sector_x - defender.motion.sector_x) ** 2 + (motion.sector_y - defender.motion.sector_y) ** 2 > OVERMAP_SPACE_DOCK_RANGE ** 2)
		return "корабли вне дистанции захвата"
	return null

/datum/overmap/navigation/space/proc/boardable_contacts()
	. = list()
	if(!available_for_ship_docking())
		return
	for(var/id in observer.ship_observations)
		var/list/contact = observer.ship_sensor_observation(id)
		if(contact && !boarding_problem(sector.get_ship_navigation(id)))
			. += contact["id"]

/datum/overmap/navigation/space/proc/request_boarding(number)
	if(!ISINTEGER(number) || number < 1 || !available_for_ship_docking())
		return FALSE
	var/datum/overmap/navigation/space/defender
	for(var/id in observer.ship_observations)
		var/list/contact = observer.ship_sensor_observation(id)
		if(contact && contact["id"] == number)
			defender = sector.get_ship_navigation(id)
			break
	if(QDELETED(defender))
		return FALSE
	advance()
	defender.advance()
	var/problem = boarding_problem(defender)
	if(problem)
		navigation_notice("Абордаж недоступен: [problem].")
		return FALSE
	var/datum/overmap/boarding_attempt/attempt = new(src, defender)
	if(!length(vessel.ship_docking_hatches()) || !length(defender.vessel.ship_docking_hatches()))
		navigation_notice("Абордаж недоступен: у обоих бортов нужен свободный внешний шлюз.")
		qdel(attempt)
		return FALSE
	attempt.begin()
	return TRUE

/** Choose a compatible berth at the selected fixed installation, or revalidate the exact berth already claimed. */
/datum/overmap/navigation/space/proc/station_boarding_berth(datum/overmap/site/space/docking_target/target, datum/overmap/boarding_attempt/station/attempt)
	if(!istype(target) || target.host || target.failed || !knows_site(target) || selected_site_id != target.id || !available_for_ship_docking(attempt) \
		|| jump || berth_operation || motion.speed > OVERMAP_BOARDING_SPEED || distance_to(target) > OVERMAP_SPACE_DOCK_RANGE || get_station_docking_request() || carrier_busy())
		return null
	if(attempt)
		var/datum/overmap/site/space/held = attempt.reserved_berth
		return attempt.reservation?.holder == attempt && station_berth_available(held, target, attempt.reservation) && distance_to(held) <= OVERMAP_SPACE_DOCK_RANGE ? held : null
	var/datum/overmap/site/space/fallback
	for(var/datum/overmap/site/space/site as anything in target.docking_service.berths)
		if(!station_berth_available(site, target) || distance_to(site) > OVERMAP_SPACE_DOCK_RANGE)
			continue
		var/obj/docking_port/stationary/overmap_berth/standard/slot = site.berth
		if(istype(slot) && slot.accepted_ship_class == vessel.ship_class)
			return site
		fallback ||= site
	return fallback

/** Address a discovered chart object, never a player-supplied physical port. */
/datum/overmap/navigation/space/proc/request_station_boarding(target_id)
	if(!istext(target_id) || target_id != selected_site_id)
		return FALSE
	advance()
	var/datum/overmap/site/space/site = station_boarding_berth(sites[target_id])
	if(!site)
		return FALSE
	var/datum/overmap/boarding_attempt/station/attempt = new(src)
	attempt.reserved_berth = site
	attempt.reservation = site.reserve_berth(attempt, src)
	if(!attempt.reservation)
		qdel(attempt)
		return FALSE
	attempt.begin()
	return TRUE

/** Reserve both helms against competing capture attempts while both ships still fly independently. */
/datum/overmap/boarding_attempt
	var/datum/overmap/navigation/space/attacker
	var/datum/overmap/navigation/space/defender
	var/end_time
	var/commit_timer
	var/end_notice = "Абордаж отменён."

/datum/overmap/boarding_attempt/New(datum/overmap/navigation/space/source, datum/overmap/navigation/space/target)
	attacker = source
	defender = target
	return ..()

/datum/overmap/boarding_attempt/Destroy()
	if(commit_timer)
		deltimer(commit_timer)
	for(var/datum/overmap/navigation/space/ship as anything in list(attacker, defender))
		if(!QDELETED(ship) && ship.boarding_attempt == src)
			ship.boarding_attempt = null
			if(end_notice)
				ship.navigation_notice(end_notice)
				ship.status = end_notice
	attacker = defender = null
	return ..()

/datum/overmap/boarding_attempt/proc/begin()
	attacker.boarding_attempt = src
	end_time = world.time + OVERMAP_BOARDING_TIME
	commit_timer = addtimer(CALLBACK(src, PROC_REF(complete)), OVERMAP_BOARDING_TIME, TIMER_STOPPABLE)
	if(!defender)
		return
	defender.boarding_attempt = src
	defender.observer.record_ship_observation(attacker.vessel.shuttle_id, attacker, "signal")
	defender.navigation_notice("ВНИМАНИЕ. Начата принудительная стыковка. До захвата [OVERMAP_BOARDING_TIME / (1 SECONDS)] с. Разгон выше [OVERMAP_BOARDING_SPEED] км/с сорвёт абордаж.", 'sound/effects/siren.ogg')
	attacker.navigation_notice("Начат абордаж. Удерживайте оба борта в зоне захвата.")

/datum/overmap/boarding_attempt/proc/display_data(datum/overmap/navigation/space/observer)
	return list("incoming" = observer == defender, "eta" = max(0, end_time - world.time) / (1 SECONDS))

/** Called after motion updates, so a brief excess speed still breaks the reservation. */
/datum/overmap/boarding_attempt/proc/check_approach()
	var/problem = QDELETED(attacker) ? "корабль ушёл" : approach_problem()
	if(!problem)
		return TRUE
	end_notice = "Абордаж сорван: [problem]."
	qdel(src)
	return FALSE

/datum/overmap/boarding_attempt/proc/approach_problem()
	return attacker.boarding_problem(defender, src)

/** Compute the placement while the pilots are still free, then revalidate before taking either helm. */
/datum/overmap/boarding_attempt/proc/complete()
	commit_timer = null
	var/list/matched = list()
	var/obj/docking_port/stationary/berth = attacker.flush_berth(defender, matched)
	if(!QDELETED(src))
		attacker.advance()
	if(!QDELETED(src))
		defender.advance()
	if(QDELETED(src) || !check_approach())
		if(berth)
			qdel(berth, force = TRUE)
		return
	if(!berth)
		end_notice = "Абордаж сорван: нет места совместить внешние шлюзы."
		qdel(src)
		return
	var/obj/machinery/door/airlock/guest = locate() in matched[1]
	var/obj/machinery/door/airlock/host = locate() in matched[2]
	var/datum/overmap/ship_docking/boarding/link = new(attacker, defender)
	link.anchor = berth
	end_notice = null
	qdel(src)
	link.join_hatches(guest, host, matched[3])

/** A fixed installation can be boarded at a free mapped berth without a dispatcher's approval. */
/datum/overmap/boarding_attempt/station
	var/datum/overmap/berth_reservation/reservation
	/// Held through the countdown and native preflight; the docked ship takes ownership on arrival.
	var/datum/overmap/site/space/reserved_berth
	/// Native docking performs the final footprint, order and ownership checks during this phase.
	var/committing = FALSE

/datum/overmap/boarding_attempt/station/begin()
	..()
	attacker.navigation_notice("Начат абордаж объекта «[reserved_berth.docking_target.name]». Удерживайте дистанцию и скорость до [OVERMAP_BOARDING_SPEED] км/с.")
	if(!is_station_level(reserved_berth.berth.z))
		return

	var/message = "Корабль начал стыковку с причалом «[html_encode(reserved_berth.name)]». До захвата причала [OVERMAP_BOARDING_TIME / (1 SECONDS)] с."
	overmap_announce_hostile_approach(message, title = "Несанкционированная стыковка")

/datum/overmap/boarding_attempt/station/Destroy()
	if(reservation && reservation.holder == attacker && reservation.phase == "reserved")
		// A cancellation during native preflight still owns this approach until the physical commit.
		reservation.release(attacker)
	else
		reservation?.release(src)
	reservation = null
	reserved_berth = null
	return ..()

/datum/overmap/boarding_attempt/station/approach_problem()
	if(!committing && !attacker.station_boarding_berth(reserved_berth?.docking_target, src))
		return "цель или причал недоступны, превышена скорость или дистанция захвата"
	return null

/datum/overmap/boarding_attempt/station/complete()
	commit_timer = null
	attacker.advance()
	if(QDELETED(src) || !check_approach())
		return
	committing = TRUE
	attacker.stop("Абордаж: захват причала")
	var/datum/overmap/berth_reservation/claim = reservation
	if(!claim?.transfer(src, attacker, attacker))
		qdel(src)
		return
	var/datum/overmap/navigation/space/arriving = attacker
	var/arrived = attacker.dock(instant = TRUE, station_authorized = TRUE)
	if(!arrived)
		claim?.release(arriving)
	if(QDELETED(src))
		return
	if(arrived)
		end_notice = null
		attacker.navigation_notice("Абордаж завершён. Корабль пришвартован к причалу «[reserved_berth.name]».")
	else if(!QDELETED(attacker))
		end_notice = "Абордаж сорван. [attacker.status]"
	qdel(src)

/** Both hulls share one physical level and one inertial velocity after capture. */
/datum/overmap/ship_docking/boarding
	maneuver_name = "Абордаж"
	arrival_alarm = 'sound/machines/warning-buzzer.ogg'
	/// Only the helm supplying thrust can countermand this order.
	var/datum/overmap/navigation/space/release_helm
	var/release_at
	/// Distinguishes a cancelled order from a new one issued before its sleeping worker wakes.
	var/release_order = 0

/datum/overmap/ship_docking/boarding/New(datum/overmap/navigation/space/a, datum/overmap/navigation/space/b)
	var/a_mass = max(1, a.vessel.hull_mass)
	var/b_mass = max(1, b.vessel.hull_mass)
	var/vx = (a.motion.velocity_x * a_mass + b.motion.velocity_x * b_mass) / (a_mass + b_mass)
	var/vy = (a.motion.velocity_y * a_mass + b.motion.velocity_y * b_mass) / (a_mass + b_mass)
	..(a, b)
	a.sector?.capture_pair(src, vx, vy)

/// Both helms have stopped for docking. Restore the pair's combined momentum at that same boundary.
/datum/overmap/sector/proc/capture_pair(datum/overmap/ship_docking/boarding/pair, vx, vy)
	if(!pair.holds_pair() || pair.first.sector != src)
		return
	var/datum/overmap/motion/first_state = pair.first.motion
	var/datum/overmap/motion/second_state = pair.second.motion
	place_ship_at_boundary(pair.first, first_state.sector_x, first_state.sector_y, first_state.heading, vx, vy)
	place_ship_at_boundary(pair.second, second_state.sector_x, second_state.sector_y, second_state.heading, vx, vy)
	pair.first.sync_passengers()
	pair.second.sync_passengers()

/datum/overmap/ship_docking/boarding/Destroy()
	release_helm = null
	var/list/hulls = list(first, second)
	. = ..()
	for(var/datum/overmap/navigation/space/ship as anything in hulls)
		if(!QDELETED(ship) && !ship.ship_docking)
			ship.helm_engaged = ship.motion.speed > OVERMAP_NAV_STOPPED_SPEED
			ship.sector?.start_motion_interval(ship)
			ship.update_parallax()

/datum/overmap/ship_docking/boarding/proc/can_start_release(datum/overmap/navigation/space/helm)
	return !closing && !release_helm && flush && !collar?.busy && (helm in list(first, second)) && !first.preparing && !second.preparing && releasable(helm, helm.control_revision)

/datum/overmap/ship_docking/boarding/proc/announce_release(message, alarm)
	for(var/datum/overmap/navigation/space/ship as anything in list(first, second))
		ship.status = message
		ship.navigation_notice(message, alarm)

/datum/overmap/ship_docking/boarding/proc/cancel_release(datum/overmap/navigation/space/helm)
	if(closing || !release_helm || helm != release_helm)
		return FALSE
	release_helm = null
	release_at = null
	announce_release("Мостик отменил расстыковку. Абордажные захваты удерживаются.")
	return TRUE

/datum/overmap/ship_docking/boarding/release(datum/overmap/navigation/space/departing, instant = FALSE)
	if(!can_start_release(departing))
		return FALSE
	release_helm = departing
	release_at = world.time + OVERMAP_BOARDING_RELEASE_TIME
	var/order = ++release_order
	var/revision = departing.control_revision
	announce_release("[departing.vessel.name] готовится разорвать абордажный захват. До разъединения [OVERMAP_BOARDING_RELEASE_TIME / (1 SECONDS)] с.", 'sound/machines/warning-buzzer.ogg')
	while(world.time < release_at)
		sleep(min(1 SECONDS, release_at - world.time))
		if(QDELETED(src) || release_helm != departing || order != release_order)
			return FALSE
		if(!releasable(departing, revision))
			release_helm = null
			release_at = null
			announce_release("Расстыковка прервана: потеря тяги или сброс команды на мостике. Захваты удерживаются.")
			return FALSE
	first.advance()
	if(QDELETED(src))
		return FALSE
	closing = TRUE
	var/problem = release_to_flight(departing, revision, CALLBACK(src, PROC_REF(can_commit_release), departing, revision))
	if(QDELETED(src))
		return FALSE
	if(problem)
		closing = FALSE
		release_helm = null
		release_at = null
		announce_release("Расстыковка прервана: [problem]. Захваты удерживаются.")
		return FALSE
	announce_release("Абордажные захваты разомкнуты.")
	qdel(src)
	return TRUE

/// A boarded pair sweeps both footprints to the same fraction of its shared displacement.
/datum/overmap/sector/proc/drift_pair(datum/overmap/ship_docking/boarding/pair, timestamp, list/effects)
	var/datum/overmap/navigation/space/first = pair.first
	var/datum/overmap/navigation/space/second = pair.second
	if(QDELETED(first) || QDELETED(second) || first.sector != src || second.sector != src)
		return
	var/seconds = max(0, timestamp - first.motion.last_update) / (1 SECONDS)
	start_motion_interval(first, timestamp)
	start_motion_interval(second, timestamp)
	if(!pair.flush || pair.closing || !seconds || !first.motion.speed)
		return
	var/dx = first.motion.velocity_x * seconds
	var/dy = first.motion.velocity_y * seconds
	var/fraction = 1
	var/datum/overmap/navigation/space/struck
	var/datum/overmap/terrain/obstacle
	var/list/hulls = list(first, second)
	for(var/datum/overmap/navigation/space/ship as anything in hulls)
		var/list/impact = trace_terrain(ship.motion.sector_x, ship.motion.sector_y, dx, dy, ship.radius)
		if(impact && impact[2] <= fraction)
			fraction = impact[2]
			struck = ship
			obstacle = impact[1]
	if(obstacle)
		fraction = max(0, fraction - 1 / max(1, sqrt(dx ** 2 + dy ** 2)))
		effects += CALLBACK(struck, TYPE_PROC_REF(/datum/overmap/navigation, on_collision), obstacle, first.motion.speed)
	for(var/datum/overmap/navigation/space/ship as anything in hulls)
		var/datum/overmap/motion/state = ship.motion
		place_ship_at_boundary(ship, state.sector_x + dx * fraction, state.sector_y + dy * fraction, state.heading, obstacle ? 0 : state.velocity_x, obstacle ? 0 : state.velocity_y, timestamp)
