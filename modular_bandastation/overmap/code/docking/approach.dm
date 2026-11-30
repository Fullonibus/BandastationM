/datum/overmap/operation/berth/approach
	var/obj/docking_port/stationary/overmap_berth/standard/fitted_slot
	var/obj/docking_port/stationary/overmap_site/standard/fitted_berth

/// Keep the exact technical port even if its clearance disappears before the worker wakes.
/datum/overmap/operation/berth/approach/proc/fit(obj/docking_port/stationary/overmap_berth/standard/slot, list/diagnostic)
	RETURN_TYPE(/obj/docking_port/stationary/overmap_site/standard)
	if(!is_current() || cancelled || QDELETED(slot))
		return null
	if(fitted_slot == slot && fitted_berth && slot.active_berth == fitted_berth)
		return fitted_berth
	if(fitted_slot)
		return null
	fitted_berth = slot.prepare_berth(navigation.vessel, diagnostic)
	if(fitted_berth)
		fitted_slot = slot
	return fitted_berth

/datum/overmap/operation/berth/approach/proc/release_fit()
	if(fitted_berth && fitted_slot?.active_berth == fitted_berth)
		fitted_slot.clear_berth()
	fitted_slot = null
	fitted_berth = null

/datum/overmap/operation/berth/approach/Destroy()
	release_fit()
	if(navigation?.berth_operation == src && !QDELETED(claim) && claim.phase == "reserved" && site?.berth_reservation == claim)
		if(claim.holder == navigation)
			claim.release(navigation)
		else if(claim.holder == navigation.get_station_docking_request())
			navigation.cancel_station_docking()
	return ..()

/datum/overmap/operation/berth/approach/perform(instant, station_authorized)
	var/datum/overmap/sector/chart = navigation.sector
	var/controlled = navigation.station_clearance_required(site)
	if(controlled && !station_authorized && !navigation.has_station_clearance(site))
		return FALSE
	if(!controlled || station_authorized)
		navigation.cancel_station_docking()
	claim = site.berth_reservation || site.reserve_berth(navigation, navigation)
	if(!claim || claim.ship != navigation || ((!controlled || station_authorized) && claim.holder != navigation))
		return FALSE
	navigation.clear_encounters()
	var/obj/docking_port/stationary/overmap_berth/standard/slot
	if(istype(site.berth, /obj/docking_port/stationary/overmap_berth/standard))
		slot = site.berth
	var/hangar = slot?.hangar
	navigation.stop(hangar ? "Посадка: [navigation.site_label(site)]" : "Стыковка: [navigation.site_label(site)]")
	revision = navigation.control_revision
	lock_helm()
	var/datum/overmap/work_budget/budget = new
	var/list/diagnostic = list()
	var/ready = FALSE
	var/passage_revision
	var/physical_docking = site.landing || site.physical_docking
	var/datum/overmap/site/space/distress/casualty/rescue = site
	var/obj/docking_port/stationary/target_berth = site.berth
	var/datum/callback/before_takeoff
	if(controlled || hangar)
		before_takeoff = CALLBACK(src, PROC_REF(commit_arrival), controlled, station_authorized)
	else
		// Ordinary native bays can finish moving after a helm stop; a revoked claim still aborts.
		before_takeoff = CALLBACK(src, PROC_REF(commit_ordinary_berth))
	var/obj/docking_port/stationary/overmap_site/standard/standard_berth
	try
		if(slot)
			standard_berth = fit(slot, diagnostic)
			target_berth = standard_berth
		if(!is_current())
			return FALSE
		var/approached = (!slot || target_berth) && ((site.physical_docking && instant) || wait_for_site())
		if(!is_current())
			return FALSE
		if(!slot && !QDELETED(site))
			target_berth = site.berth
			// The planet's clearing only becomes available once its first approach loads it.
			if(istype(target_berth, /obj/docking_port/stationary/overmap_berth/standard))
				slot = target_berth
				if(slot.active_berth?.ship == navigation.vessel)
					standard_berth = slot.active_berth
				else if(approached)
					standard_berth = fit(slot, diagnostic)
				target_berth = standard_berth
		if(!is_current())
			return FALSE
		if(!approached && standard_berth && !QDELETED(slot) && !slot.accepts(navigation.vessel))
			diagnostic["reason"] = "причал стал недоступен во время сближения"
		if(approached && target_berth)
			navigation.connection.direction = !physical_docking && site.ruin_id ? REVERSE_DIR(target_berth.dir) : WEST
			if(istype(rescue))
				navigation.connection.direction = rescue.passage_direction(rescue.rescue_turf(), get_turf(target_berth))
			if(physical_docking)
				ready = navigation.relocate(target_berth, before_takeoff, claim)
				if(!ready)
					diagnostic["reason"] = standard_berth?.preflight_problem || "перемещение к месту стыковки не выполнено"
			else
				// Castaways can drift all the way to the last tile. Keep the borders of their shared rescue level traversable.
				var/link_borders = !istype(site, /datum/overmap/site/space/distress)
				ready = navigation.connection.connect(target_berth, budget, CALLBACK(src, PROC_REF(can_connect)), link_borders, 1, 1)
				if(ready)
					passage_revision = navigation.connection.opening_revision
	catch(var/exception/failure)
		diagnostic["reason"] = "ошибка при выполнении манёвра"
		stack_trace("Space prototype docking failed: [failure]")
	if(ready && !QDELETED(chart))
		chart.advance_to(world.time)
	if(!is_current())
		return FALSE
	// Relocation has already verified this exact destination. Publish occupation before ending its visual effects.
	ready = ready && !QDELETED(chart) && navigation.sector == chart && (physical_docking || can_connect()) && claim?.occupy(navigation)
	if(ready)
		// The physically occupied slot retains its port until the hull leaves.
		fitted_slot = null
		fitted_berth = null
	var/clearance_lost = controlled && !station_authorized && site?.berth_reservation != claim
	if(!ready)
		if(controlled && !QDELETED(claim) && claim.holder == navigation.get_station_docking_request() && site?.berth_reservation == claim)
			navigation.cancel_station_docking()
		release_fit()
		if(passage_revision && navigation.connection?.opening_revision == passage_revision)
			navigation.connection.disconnect_cooperatively(budget)
		if(!is_current())
			return FALSE
		claim?.release(navigation)
		if(!QDELETED(site) && site.failed && !site.berth && !site.berth_reservation && navigation.sites[site.id] != site)
			qdel(site)
	if(!is_current())
		return FALSE
	unlock_helm()
	if(!ready)
		if(revision == navigation.control_revision && !QDELETED(site) && !site.failed)
			if(clearance_lost)
				navigation.status = hangar ? "Посадка отменена: нет действующего разрешения" : "Стыковка отменена: нет действующего разрешения"
			else if(hangar)
				navigation.status = "Посадка в ангар отменена: площадка занята или перекрыта"
			else if(site.landing && slot && !standard_berth)
				navigation.status = "Посадка отменена: площадка перекрыта"
			else if(site.landing)
				navigation.status = "Посадка прервана"
			else if(slot)
				var/reason = diagnostic["reason"] || "сближение прервано"
				navigation.status = "Стыковка [slot.dock_class] отменена: [reason]"
			else if(istype(site, /datum/overmap/site/space/nukeops_berth/eva))
				navigation.status = "Внешняя высадка отменена: площадка перекрыта или сближение прервано"
			else
				navigation.status = "Стыковка не выполнена: переход перекрыт"
		return FALSE
	navigation.docked = site
	if(site.host)
		navigation.carrier_heading_offset = WRAP(navigation.motion.heading - site.host.motion.heading, 0, 360)
		site.host.sync_carrier()
	else
		chart.place_ship(navigation, site.sector_x, site.sector_y, navigation.motion.heading)
	navigation.visited_sites[site.id] = TRUE
	if(!QDELETED(site.docking_target))
		navigation.visited_sites[site.docking_target.id] = TRUE
	if(!QDELETED(site.pad_parent))
		navigation.visited_sites[site.pad_parent.id] = TRUE
	navigation.status = (site.landing || hangar) ? "Посадка: [site.name]" : "Стыковка: [site.name]"
	navigation.report_rescue_bearing(site)
	// the station hears which berth a hull has come to; ships set at their berths before the round are not news
	if(slot && is_station_level(slot.z) && SSticker.HasRoundStarted())
		minor_announce("Причал «[site.name]» — прибытие: [navigation.public_ship_label()].", "Диспетчерская станции")
	if(hangar)
		if(!QDELETED(slot))
			slot.show_hangar_glow(navigation)
	else
		if(standard_berth)
			var/deployed = standard_berth.deploy_gangways(diagnostic)
			if(!is_current())
				return FALSE
			if(deployed < length(standard_berth.routes))
				navigation.status = deployed ? "Корабль пришвартован, часть трапов не развёрнута" : "Корабль пришвартован, трапы не развёрнуты"
				var/reason = diagnostic["reason"]
				if(reason)
					navigation.status += " — [reason]"
		navigation.play_maneuver_audio(target_berth)
	navigation.refresh_engine_audio()
	navigation.update_parallax()
	return TRUE

/** Verify the approach after native preflight before consuming clearance and opening hangar shutters. */
/datum/overmap/operation/berth/approach/proc/commit_arrival(controlled, station_authorized)
	if(!is_current() || cancelled || QDELETED(site) || !navigation.can_dock(site, revision, claim) || site.berth_reservation != claim)
		return FALSE
	if(controlled && (!navigation.station_clearance_required(site) || (!station_authorized && !navigation.consume_station_clearance(site, claim))))
		return FALSE
	if(!claim.commit(navigation))
		return FALSE
	var/obj/docking_port/stationary/overmap_berth/standard/slot = site.berth
	if(istype(slot) && slot.hangar)
		slot.play_hangar_shutters(navigation.vessel)
	return TRUE

/// A stop cannot reverse an ordinary native arrival already admitted to preflight.
/datum/overmap/operation/berth/approach/proc/commit_ordinary_berth()
	return is_current() && !cancelled && claim?.commit(navigation)

/datum/overmap/operation/berth/approach/proc/can_connect()
	return is_current() && !cancelled && navigation.can_dock(site, revision, claim)

/**
 * Hold the hull on its approach, loading an uncharted destination meanwhile; returns whether docking may proceed.
 *
 * The planetary sequence waits in orbit for the loaded map and its pictures, then runs through atmospheric entry.
 */
/datum/overmap/operation/berth/approach/proc/wait_for_site()
	var/hostile_eva = istype(site, /datum/overmap/site/space/nukeops_berth/eva)
	// Check the footprint before alerting the station; native docking checks it again before moving.
	if(hostile_eva && !navigation.vessel.check_dock(site.berth, TRUE))
		return FALSE
	// An open-space rescue stops alongside immediately; the approach clock needs a non-zero duration.
	var/rescue = istype(site, /datum/overmap/site/space/distress/casualty) || length(site.distress_callsigns())
	var/approach_time = rescue ? 1 SECONDS : site.landing ? OVERMAP_SPACE_LANDING_TIME : site.physical_docking ? OVERMAP_SPACE_MOORING_TIME : OVERMAP_SPACE_APPROACH_TIME
	if(!start_clock(approach_time) || !is_current())
		return FALSE
	var/obj/docking_port/stationary/overmap_berth/standard/slot = site.berth
	var/illuminate_pad = istype(slot) && slot.hangar
	navigation.status = (site.landing || illuminate_pad) ? "Посадка: [site.name]" : "Сближение: [navigation.site_label(site)]"
	if(hostile_eva && SSticker.HasRoundStarted())
		overmap_announce_hostile_approach("Враждебный корабль начал сближение для внешней высадки. До прибытия [duration / (1 SECONDS)] с.")
	site.request_map()
	while(TRUE)
		if(planet_flight)
			var/scene_ready = planet_flight.update()
			if(!is_current() || QDELETED(site))
				return FALSE
			if(scene_ready)
				if(planet_flight.failed && !site.failed)
					navigation.status = "Посадка отменена: площадка перекрыта"
					return FALSE
				break
		else if(elapsed() >= duration && !site.loading_map)
			break
		if(illuminate_pad && elapsed() >= duration - 2 SECONDS)
			illuminate_pad = FALSE
			if(!QDELETED(slot) && !QDELETED(slot.active_berth) && navigation.can_dock(site, revision, claim) && navigation.vessel.check_dock(slot.active_berth, TRUE))
				slot.show_hangar_glow()
		navigation.shake_crew()
		sleep(1 SECONDS)
		if(!is_current() || cancelled || QDELETED(site) || site.berth_reservation != claim)
			return FALSE
		if(site.landing && (!navigation.is_operational() || !navigation.vessel.engines_running || navigation.engine_fraction() <= 0))
			navigation.status = "Посадка прервана: нет тяги"
			return FALSE
		if(revision != navigation.control_revision)
			return FALSE
	if(site.failed)
		navigation.status = site.landing ? "Посадка отменена: поверхность не картографирована" : "Стыковка отменена: объект не обнаружен"
		return FALSE
	return navigation.can_dock(site, revision, claim)
