/datum/overmap/navigation/space
	/// Crew-local number of the biosignature chosen for approach.
	var/selected_biosignature
	/// Last local EVA measurement for one numbered human contact, shared by this ship's navigation consoles.
	var/list/rescue_bearing
	/// Private sonar fix used by the autopilot when the contact has no physical berth.
	var/datum/overmap/site/space/biosignature_waypoint

/** Sample the life state and position together, only when this ship's sensors reach the body. */
/datum/overmap/navigation/space/proc/observe_biosignatures(reach, mode)
	var/datum/overmap/sector/space/here = sector
	if(!here)
		return 0
	var/found = 0
	var/reach_squared = reach ** 2
	for(var/datum/overmap/space_worm/worm as anything in here.space_worms)
		if((worm.sector_x - motion.sector_x) ** 2 + (worm.sector_y - motion.sector_y) ** 2 > reach_squared)
			continue
		var/datum/weakref/key = WEAKREF(worm)
		var/list/signature = list("kind" = "worm", "name" = "Космический глист", "dead" = worm.health <= 0)
		found += observer.record_contact_observation(key, worm.sector_x, worm.sector_y, mode, fauna = signature)
		if(biosignature_waypoint && !selected_site_id && observer.ship_observations[key]["id"] == selected_biosignature)
			biosignature_waypoint.sector_x = worm.sector_x
			biosignature_waypoint.sector_y = worm.sector_y
			if(autopilot && length(autopilot_path))
				autopilot_path[length(autopilot_path)] = list(worm.sector_x, worm.sector_y)
	for(var/datum/overmap/lost_space/loss as anything in SSovermap.get_sector_rescue_levels(here.id))
		if((loss.sector_x - motion.sector_x) ** 2 + (loss.sector_y - motion.sector_y) ** 2 > reach_squared)
			continue
		for(var/mob/living/carbon/human/person as anything in loss.casualties)
			if(!loss.has_casualty(person))
				continue
			var/list/signature = list("kind" = "human", "name" = "Человек за бортом", "dead" = person.stat == DEAD)
			found += observer.record_contact_observation(WEAKREF(person), loss.sector_x, loss.sector_y, mode, fauna = signature)
	return found

/** The helm uses the normal engine and manoeuvre interlocks for a sonar approach. */
/datum/overmap/navigation/space/proc/can_approach_biosignature()
	return is_operational() && !relocating && !planning && !arrival_pending && !approach_started && !jump_target && throttle > 0 && propulsion_available() && !carrier_busy()

/** Resolve a crew-local sensor fix, then fly to the animal or the real rescue berth. */
/datum/overmap/navigation/space/proc/approach_biosignature(number)
	var/datum/overmap/sector/space/here = sector
	if(!here || !isnum(number) || !can_approach_biosignature())
		return FALSE
	for(var/datum/weakref/key in observer.ship_observations)
		var/list/record = observer.ship_sensor_observation(key)
		if(!record || record["id"] != number || !record["fauna"])
			continue
		var/datum/source = key.resolve()
		if(ishuman(source))
			var/datum/overmap/site/space/distress/casualty/rescue
			for(var/datum/overmap/lost_space/loss as anything in SSovermap.get_sector_rescue_levels(here.id))
				if(loss.sector_x == record["x"] && loss.sector_y == record["y"] && loss.has_casualty(source))
					rescue = loss.rescue_site(source)
					break
			if(QDELETED(rescue) || docked == rescue)
				return FALSE
			discover_site(rescue)
			if(!select_site(rescue.id))
				return FALSE
		else
			var/datum/overmap/space_worm/worm = source
			if(!istype(worm) || worm.sector != sector)
				return FALSE
			clear_biosignature_course()
			cancel_station_docking()
			control_revision++
			autopilot = FALSE
			autopilot_path = null
			selected_site_id = null
			biosignature_waypoint = new
			biosignature_waypoint.name = record["fauna"]["name"]
			biosignature_waypoint.id = "biosignature_[number]"
			// Stop outside the hull, close enough for the crew to see the body on its flight deck.
			biosignature_waypoint.radius = 6
			biosignature_waypoint.sector_x = record["x"]
			biosignature_waypoint.sector_y = record["y"]
			prepared_site = biosignature_waypoint
			trip_distance = distance_to(prepared_site)
			travelled = 0
		selected_biosignature = number
		return engage_autopilot()
	return FALSE

/** Give the crew a local EVA fix from the crossing abreast of midships. The passage preserves the crossing row. */
/datum/overmap/navigation/space/proc/report_rescue_bearing(datum/overmap/site/space/distress/casualty/rescue, announce = TRUE)
	if(!istype(rescue))
		return
	var/list/observation = observer.ship_sensor_observation(rescue.person_ref)
	rescue_bearing = observation ? list("contact_id" = observation["id"]) : null
	var/turf/target = rescue.rescue_turf()
	if(!target || !observation)
		var/message = "Пеленг потерян. Биосигнатура в зоне поиска не обнаружена."
		if(rescue_bearing)
			rescue_bearing["route"] = message
		if(announce)
			navigation_notice(message)
		return

	var/turf/landing = get_turf(rescue.berth) || rescue.berth_location(target)
	var/exit_direction = docked == rescue ? connection.direction : rescue.passage_direction(target, landing)
	var/list/bounds = vessel.return_coords()
	var/dx = target.x - landing.x
	var/dy = target.y - round((bounds[2] + bounds[4]) / 2)
	if(docked == rescue && dx && exit_direction != rescue.passage_direction(target, landing))
		rescue_bearing["route"] = "Цель сместилась. Отстыкуйтесь и повторите подлёт к биосигнатуре."
		if(announce)
			navigation_notice(rescue_bearing["route"])
		return
	var/list/offsets = list()
	if(dx)
		offsets += "[abs(dx)] кл. на [dx > 0 ? "восток" : "запад"]"
	if(dy)
		offsets += "[abs(dy)] кл. на [dy > 0 ? "север" : "юг"]"
	var/side = exit_direction == EAST ? "восточного" : "западного"
	rescue_bearing["exit"] = "Выход с середины [side] борта"
	rescue_bearing["route"] = length(offsets) ? jointext(offsets, " и ") : "Цель у самого борта"
	var/route_notice = length(offsets) ? "От точки выхода до цели [rescue_bearing["route"]]" : rescue_bearing["route"]
	if(announce)
		navigation_notice("Пеленг К[observation["id"]]. [rescue_bearing["exit"]]. [route_notice]. [docked == rescue ? "Следующий импульс обновит пеленг при включённом радаре." : "Для выхода выполните стыковку."]")

/** A lost contact can still be checked at its occupied berth until the crew leaves or selects another target. */
/datum/overmap/navigation/space/proc/local_rescue_site()
	if(approach_departing || jump_target)
		return null
	var/datum/overmap/site/space/distress/casualty/rescue = docked || flight_destination()
	if(!istype(rescue) || (selected_site_id && selected_site_id != rescue.id))
		return null
	if(docked == rescue || (in_arrival_range(rescue) && distance_to(rescue) <= sensor_range))
		return rescue
	return null

/** Publish the last measurement only while its original numbered echo remains on the local chart. */
/datum/overmap/navigation/space/proc/rescue_bearing_data()
	if(!rescue_bearing)
		return null
	var/datum/overmap/site/space/distress/casualty/rescue = local_rescue_site()
	if(!rescue)
		return null
	var/list/observation = observer.ship_sensor_observation(rescue.person_ref)
	return observation?["id"] == rescue_bearing["contact_id"] ? rescue_bearing : null

/datum/overmap/navigation/space/flight_destination()
	RETURN_TYPE(/datum/overmap/site/space)
	return selected_site_id ? ..() : biosignature_waypoint

/** Drop this helm's private fix on retarget or sector transfer. */
/datum/overmap/navigation/space/proc/clear_biosignature_course()
	selected_biosignature = null
	if(biosignature_waypoint && prepared_site == biosignature_waypoint)
		prepared_site = null
	QDEL_NULL(biosignature_waypoint)
