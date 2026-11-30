/// Owns the helm's berth manoeuvre from admission through native movement and cleanup.
/datum/overmap/operation/berth
	var/datum/overmap/navigation/space/navigation
	var/datum/overmap/site/space/site
	var/datum/overmap/berth_reservation/claim
	/// Pilot order captured before the first wait.
	var/revision
	/// Null while fitting the berth and during instant placement.
	var/started
	var/duration = 0
	var/departing = FALSE
	var/datum/overmap/planet_flight/planet_flight
	/// Only the operation that blocked the helm may release it on an error.
	var/blocks_helm = FALSE
	/// A running worker retains its native move and cleanup until they return.
	var/executing = FALSE
	var/cancelled = FALSE

/datum/overmap/operation/berth/New(datum/overmap/navigation/space/navigation, datum/overmap/site/space/site, datum/overmap/berth_reservation/claim)
	src.navigation = navigation
	src.site = site
	src.claim = claim
	revision = navigation.control_revision
	return ..()

/datum/overmap/operation/berth/proc/begin()
	if(QDELETED(src) || QDELETED(navigation) || navigation.berth_operation || navigation.jump)
		return FALSE
	navigation.berth_operation = src
	return TRUE

/datum/overmap/operation/berth/proc/is_current()
	return !QDELETED(src) && !QDELETED(navigation) && navigation.berth_operation == src

/datum/overmap/operation/berth/proc/elapsed()
	return isnull(started) ? 0 : world.time - started

/datum/overmap/operation/berth/proc/start_clock(length_of_manoeuvre)
	if(!is_current() || cancelled || !isnull(started))
		return FALSE
	started = world.time
	duration = length_of_manoeuvre
	var/datum/overmap/site/space/planet/planet = site?.pad_parent || site
	if(site?.landing && istype(planet))
		planet_flight = new(src, planet)
		planet_flight.update()
		if(!is_current())
			return FALSE
	navigation.update_parallax()
	navigation.refresh_engine_audio()
	return TRUE

/datum/overmap/operation/berth/proc/lock_helm()
	if(is_current())
		blocks_helm = TRUE
		navigation.preparing = TRUE

/datum/overmap/operation/berth/proc/unlock_helm()
	if(is_current() && blocks_helm)
		blocks_helm = FALSE
		navigation.preparing = FALSE

/datum/overmap/operation/berth/proc/finish()
	if(executing && !QDELETED(navigation))
		cancelled = TRUE
		return
	if(!QDELETED(src))
		qdel(src)

/datum/overmap/operation/berth/Destroy()
	QDEL_NULL(planet_flight)
	if(navigation?.berth_operation == src)
		navigation.berth_operation = null
		if(blocks_helm)
			navigation.preparing = FALSE
		if(!QDELETED(navigation))
			navigation.update_parallax()
			navigation.refresh_engine_audio()
	navigation = null
	site = null
	claim = null
	return ..()

/// The caller retains the operation across every yielding call, including native preflight.
/datum/overmap/operation/berth/proc/execute(instant, station_authorized = FALSE)
	if(!begin())
		if(!is_current())
			finish()
		return FALSE
	executing = TRUE
	try
		. = perform(instant, station_authorized)
	catch(var/exception/failure)
		executing = FALSE
		finish()
		throw failure
	executing = FALSE
	finish()

/datum/overmap/operation/berth/proc/perform(instant, station_authorized)
	return FALSE

/** Strength of atmospheric flight from 0 to 1: it builds through the middle half of a descent or ascent and peaks halfway. */
/datum/overmap/operation/berth/proc/entry_heat()
	if(isnull(started) || !site?.landing || duration <= 0)
		return 0
	if(planet_flight)
		var/touchdown = planet_flight.descent?.touchdown_time
		if(!touchdown || departing)
			return 0
		var/remaining = touchdown - world.time
		if(remaining >= LANDING_ENTRY_LEAD || remaining <= LANDING_ENTRY_END)
			return 0
		return sin(180 * (LANDING_ENTRY_LEAD - remaining) / (LANDING_ENTRY_LEAD - LANDING_ENTRY_END))
	var/progress = elapsed() / duration
	if(progress <= 0.25 || progress >= 0.75)
		return 0
	return sin(180 * (progress - 0.25) / 0.5)
