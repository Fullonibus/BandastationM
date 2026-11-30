/datum/overmap/operation/berth/departure
	departing = TRUE
	/// Passage interlocks held until native preflight commits or the departure unwinds.
	var/obj/docking_port/stationary/overmap_site/standard/retracting_berth

/datum/overmap/operation/berth/departure/Destroy()
	if(!QDELETED(retracting_berth))
		retracting_berth.cancel_retraction()
	retracting_berth = null
	return ..()

/datum/overmap/operation/berth/departure/perform(instant, station_authorized)
	var/obj/docking_port/stationary/overmap_berth/standard/slot
	if(istype(site.berth, /obj/docking_port/stationary/overmap_berth/standard))
		slot = site.berth
	var/launching = site.landing || slot?.hangar
	if(!instant)
		var/flight_duration = site.landing ? OVERMAP_SPACE_DEPARTURE_DELAY + OVERMAP_PLANET_ASCENT_LENGTH : OVERMAP_SPACE_MOORING_TIME
		var/delay = OVERMAP_SPACE_DEPARTURE_DELAY
		if(length(slot?.active_berth?.gangways))
			delay -= OVERMAP_STANDARD_DOCK_RETRACTION_LEAD
		if(!start_clock(flight_duration) || !is_current())
			return FALSE
		navigation.status = launching ? "Взлёт: [site.name]" : "Расстыковка: [site.name]"
		while(elapsed() < delay || navigation.planet_ascent?.ground_jobs)
			sleep(1 SECONDS)
			if(!is_current())
				return FALSE
			if(cancelled || QDELETED(site) || navigation.docked != site || revision != navigation.control_revision || !navigation.propulsion_available())
				navigation.stop(launching ? "Взлёт прерван" : "Расстыковка прервана")
				return FALSE
	// The manoeuvre lasts until the helm takes over, so the hull keeps moving through gangway retraction, relocation and seam teardown.
	var/obj/docking_port/stationary/overmap_site/standard/standard_berth = slot?.active_berth
	var/has_gangways = length(standard_berth?.gangways)
	var/datum/callback/before_takeoff
	if(has_gangways)
		if(!navigation.vessel.check_dock(navigation.flight_berth, TRUE))
			navigation.stop("Расстыковка прервана: орбитальная стоянка перекрыта")
			return FALSE
		lock_helm()
		var/retraction_failure = standard_berth.prepare_retraction(instant)
		if(!is_current())
			if(!retraction_failure && !QDELETED(standard_berth))
				standard_berth.cancel_retraction()
			return FALSE
		if(retraction_failure)
			unlock_helm()
			navigation.stop("Расстыковка прервана: [retraction_failure]")
			return FALSE
		retracting_berth = standard_berth
		var/ready_to_move = TRUE
		if(!instant)
			ready_to_move = gangway_valid(slot, standard_berth) && navigation.vessel.check_dock(navigation.flight_berth, TRUE) && standard_berth.fold_for_departure()
			if(ready_to_move)
				sleep(1 SECONDS)
				if(!is_current())
					return FALSE
		unlock_helm()
		if(!ready_to_move || !gangway_valid(slot, standard_berth))
			navigation.stop("Расстыковка прервана")
			return FALSE
	before_takeoff = CALLBACK(src, PROC_REF(commit), slot, has_gangways ? standard_berth : null, instant)
	var/physical = site.landing || site.physical_docking
	var/released = physical ? navigation.relocate(navigation.flight_berth, before_takeoff) : before_takeoff.Invoke()
	if(!is_current())
		return FALSE
	if(!released)
		navigation.stop(physical ? navigation.status : "Расстыковка прервана")
		return FALSE
	navigation.vessel.on_departure()
	if(!QDELETED(slot) && slot.hangar)
		slot.show_hangar_glow()
	slot?.clear_berth()
	lock_helm()
	navigation.connection.disconnect_cooperatively(new /datum/overmap/work_budget)
	if(!is_current())
		return FALSE
	navigation.advance()
	claim?.release(navigation)
	navigation.docked = null
	navigation.update_parallax()
	var/datum/overmap/site/space/selected = navigation.sites[navigation.selected_site_id]
	var/left_selected_dock = selected == site || (selected && (selected == site.docking_target || selected == site.pad_parent))
	var/orphaned_dock = site.failed && !site.host && navigation.sites[site.id] != site && !site.berth_reservation?.ship
	// Casting off must not become a new arrival order while the automatic flight opens the distance.
	if(left_selected_dock)
		navigation.selected_site_id = null
		navigation.prepared_site = null
	var/ready = TRUE
	if(!instant)
		ready = fly_clear()
		if(!is_current())
			return FALSE
	navigation.clear_construction_site()
	if(orphaned_dock)
		qdel(site)
	unlock_helm()
	navigation.refresh_engine_audio()
	navigation.update_parallax()
	if(!is_current())
		return FALSE
	if(!ready || cancelled || revision != navigation.control_revision)
		if(revision == navigation.control_revision)
			navigation.stop("Отлёт прерван: нет тяги")
		return FALSE
	navigation.throttle = 50
	. = navigation.sail()
	if(instant && .)
		navigation.status = launching ? "Взлёт завершён" : "Расстыковка завершена"

/** Release the passages and jolt the hull only after native preflight accepts the move. */
/datum/overmap/operation/berth/departure/proc/commit(obj/docking_port/stationary/overmap_berth/standard/slot, obj/docking_port/stationary/overmap_site/standard/berth, instant)
	if(!is_current() || cancelled || QDELETED(site) || navigation.docked != site || site.berth_reservation != claim || revision != navigation.control_revision || !navigation.is_operational() || !navigation.vessel.engines_running || navigation.engine_fraction() <= 0)
		return FALSE
	if(berth && (!gangway_valid(slot, berth) || !berth.finish_retraction()))
		return FALSE
	retracting_berth = null
	if(!instant)
		navigation.play_departure_effects(site.landing)
	if(!QDELETED(slot) && slot.hangar)
		slot.play_hangar_shutters()
	return TRUE

/** The approach must still own the berth and have propulsion at each commit point. */
/datum/overmap/operation/berth/departure/proc/gangway_valid(obj/docking_port/stationary/overmap_berth/standard/slot, obj/docking_port/stationary/overmap_site/standard/berth)
	if(!is_current() || cancelled || QDELETED(site) || navigation.docked != site || site.berth_reservation != claim || claim?.ship != navigation || site.berth != slot || QDELETED(slot) || slot.active_berth != berth || QDELETED(berth) || !length(berth.gangways))
		return FALSE
	return navigation.control_revision == revision && !QDELETED(navigation.vessel) && navigation.vessel.engines_running && navigation.engine_fraction() > 0

/** Fly the remaining departure with normal physics after physical release, keeping manual orders locked until it finishes. */
/datum/overmap/operation/berth/departure/proc/fly_clear()
	if(!is_current())
		return FALSE
	navigation.advance()
	if(cancelled || revision != navigation.control_revision || !navigation.is_operational() || !navigation.vessel.engines_running || navigation.engine_fraction() <= 0)
		return FALSE
	// Public sail() refuses a preparing or coupled hull; this phase has already committed its physical release.
	if(!navigation.sector?.start_motion_interval(navigation))
		return FALSE
	navigation.helm_engaged = TRUE
	navigation.update_parallax()
	while(elapsed() < duration)
		navigation.shake_crew()
		sleep(1 SECONDS)
		if(!is_current() || cancelled || revision != navigation.control_revision || !navigation.is_operational() || !navigation.vessel.engines_running || navigation.engine_fraction() <= 0)
			return FALSE
		navigation.advance()
	return revision == navigation.control_revision
