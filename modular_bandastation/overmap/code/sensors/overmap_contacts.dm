/** Persistent virtual destination and its physical berth. */
/datum/overmap/site
	/// Stable mapped docking ID, independent of display name and storage z.
	var/id
	/// Crew-facing name of the destination or sensed source.
	var/name
	/// Virtual easting; physical turf coordinates are independent.
	var/sector_x
	/// Virtual northing; physical turf coordinates are independent.
	var/sector_y
	/// Unknown sites cannot be selected or disclosed by a navigation display until detected.
	var/discovered = TRUE
	/// Set only after the physical arrival guard succeeds, retained for subsequent visits.
	var/visited = FALSE
	/// Radius at which a fully prepared location may be entered.
	var/radius = 80
	/// Physical arrival point; null until the environment adapter finishes loading.
	var/obj/docking_port/stationary/berth
	/// Failed partial native loads must not allocate another copy on a repeated click.
	var/failed = FALSE

/datum/overmap/site/Destroy()
	berth = null
	return ..()

/** Terrain is a line segment; collision, the sensor chart and hull impacts share exactly these coordinates. */
/datum/overmap/terrain
	/// Crew-facing name of the obstacle.
	var/name = "скальный массив"
	/// Easting of the first line segment endpoint.
	var/sector_x = 0
	/// Northing of the first line segment endpoint.
	var/sector_y = 0
	/// Easting of the blocking line segment endpoint.
	var/end_x
	/// Northing of the blocking line segment endpoint.
	var/end_y
	/// Destroyed physical obstacles remain chart records, but no longer block movement or planning.
	var/blocking = TRUE

/datum/overmap/terrain/New(ax, ay, bx, by)
	sector_x = ax
	sector_y = ay
	end_x = bx
	end_y = by

/** Nearest point gives both sensor range and the actual side of a hull impact. */
/datum/overmap/terrain/proc/nearest(px, py)
	var/length_squared = (end_x - sector_x) ** 2 + (end_y - sector_y) ** 2
	var/fraction = length_squared ? clamp(((px - sector_x) * (end_x - sector_x) + (py - sector_y) * (end_y - sector_y)) / length_squared, 0, 1) : 0
	return list(sector_x + fraction * (end_x - sector_x), sector_y + fraction * (end_y - sector_y))

/** Serialize only discovered destinations; hidden names, IDs and coordinates stay server-side. */
/datum/overmap/navigation/proc/known_sites()
	var/list/known = list()
	for(var/id in sites)
		var/datum/overmap/site/site = sites[id]
		if(!knows_site(site))
			continue
		known += list(list("id" = id, "name" = site.name, "x" = site.sector_x, "y" = site.sector_y, "distance" = round(distance_to(site)), "failed" = site.failed, "visited" = (site.visited || visited_sites[site.id])))
	return known

/** Return this vessel identification reply; environment adapters supply the transmitter. */
/datum/overmap/navigation/proc/transponder_identity()
	return null

/** An overmap object normally leaves the chart while its destination is prepared. */
/datum/overmap/navigation/proc/sensor_observable()
	return !preparing

/** Sensor returns do not identify a target until a transponder answers. */
/datum/overmap/navigation/proc/radar_visibility()
	return OVERMAP_RADAR_VISIBLE

/** Fraction of the receiver's maximum range that this target's signature can reach. */
/datum/overmap/navigation/proc/radar_signature()
	return 1

/** A powered observer can use its most recent passive or active fix. */
/datum/overmap/navigation/proc/radar_online()
	return is_operational()

/// One receiver owns its sampled chart, contact numbers and transmitter schedule.
/datum/overmap/observer
	/// A mobile installation reads its live position and installed hardware from this navigator.
	var/datum/overmap/navigation/navigation
	/// world.time of the last active emission, or null before emission.
	var/last_ping
	/// Earliest world.time for refreshing passive contacts.
	var/next_listen = 0
	/// Sector IDs remain server-side; each crew numbers its own position snapshots.
	var/list/ship_observations = list()
	/// Monotonic crew-local contact number; does not expose shuttle IDs.
	var/next_contact_number = 0
	/// Anonymous fixes received in the observer's current sector.
	var/list/radar_emissions = list()

/datum/overmap/observer/New(datum/overmap/navigation/mobile)
	navigation = mobile

/datum/overmap/observer/Destroy()
	navigation = null
	ship_observations.Cut()
	radar_emissions.Cut()
	return ..()

/datum/overmap/observer/proc/get_sector()
	RETURN_TYPE(/datum/overmap/sector)
	return navigation?.sector

/datum/overmap/observer/proc/position_x()
	return navigation.motion.sector_x

/datum/overmap/observer/proc/position_y()
	return navigation.motion.sector_y

/** Whether the target is in this observer's sector and exposed to observation. */
/datum/overmap/observer/proc/radar_target_available(datum/overmap/navigation/target)
	return !QDELETED(target) && target != navigation && target.sector == get_sector() && target.is_operational() && target.sensor_observable()

/** Whether this object's outline can be discerned at the given squared separation. */
/datum/overmap/navigation/proc/radar_visual_contact(distance_squared)
	return FALSE

/** Environment does not hide the target from this observer; nebulae and cold quiet hulls override it. */
/datum/overmap/observer/proc/radar_environment_visible(datum/overmap/navigation/target, distance_squared)
	var/datum/overmap/sector/space/space_sector = get_sector()
	if(!istype(space_sector))
		return TRUE
	if(target.radar_visual_contact(distance_squared))
		return TRUE
	var/target_kind = space_sector.zone_kind_at(target.motion.sector_x, target.motion.sector_y)
	var/observer_kind = space_sector.zone_kind_at(position_x(), position_y())
	if(target_kind == "nebula" || observer_kind == "nebula")
		return FALSE
	if(target_kind == "asteroids" || target_kind == "meteors")
		var/datum/overmap/navigation/space/ship = target
		if(istype(ship) && ship.radar_quiet_object())
			return FALSE
	return TRUE

/** Compare a position against the receiver's hard range limit, masking and the target's signature. */
/datum/overmap/observer/proc/radar_sees(datum/overmap/navigation/target, reach, passive)
	if(reach <= 0 || !radar_target_available(target))
		return FALSE
	var/distance_squared = (target.motion.sector_x - position_x()) ** 2 + (target.motion.sector_y - position_y()) ** 2
	if(distance_squared > reach ** 2)
		return FALSE
	if(!radar_environment_visible(target, distance_squared))
		return FALSE
	var/visibility = target.radar_visibility()
	if(visibility == OVERMAP_RADAR_HIDDEN)
		return FALSE
	var/visual_contact = target.radar_visual_contact(distance_squared)
	if(visibility == OVERMAP_RADAR_VISUAL_ONLY)
		return passive && visual_contact
	if(visual_contact)
		return TRUE
	var/effective_range = reach * clamp(target.radar_signature(), 0, 1)
	return effective_range > 0 && distance_squared <= effective_range ** 2

/** Measurements retain sampled motion and copied registration, never live target references. */
/datum/overmap/observer/proc/observe_ships(reach, passive = FALSE)
	var/datum/overmap/sector/sector = get_sector()
	if(!sector)
		return 0
	var/found = 0
	for(var/index in 1 to sector.ship_count())
		var/id = sector.get_ship_id_at(index)
		var/datum/overmap/navigation/other = sector.get_ship_navigation(id)
		if(radar_sees(other, reach, passive))
			found += record_ship_observation(id, other, passive ? "passive" : "active")
	return found

/** Whether a sampled return can remain on the chart, including its historical position. */
/datum/overmap/observer/proc/has_contact_observation(id, list/record)
	if(!record || world.time - record["seen"] >= OVERMAP_NAV_SHIP_MEMORY)
		return FALSE
	if(record["fauna"])
		return TRUE
	var/datum/weakref/target_ref = record["target_ref"]
	var/datum/overmap/navigation/target = get_sector()?.get_ship_navigation(id)
	return !QDELETED(target) && target_ref?.resolve() == target && target.radar_visibility() != OVERMAP_RADAR_HIDDEN

/** Last unexpired sensor fix. A radio packet alone cannot acquire or maintain a track. */
/datum/overmap/observer/proc/ship_sensor_observation(id)
	var/list/record = ship_observations[id]
	if(record && record["mode"] != "active" && record["mode"] != "passive")
		record = record["sensor_sample"]
	return has_contact_observation(id, record) ? record : null

/** Record a sensor or radio observation under its crew-local contact number. */
/datum/overmap/observer/proc/record_ship_observation(id, datum/overmap/navigation/other, mode)
	var/datum/overmap/sector/sector = get_sector()
	if(QDELETED(other) || !sector || other == navigation || !sector.has_ship_navigation(id, other))
		return 0
	var/visibility = other.radar_visibility()
	if(visibility == OVERMAP_RADAR_HIDDEN)
		return 0
	var/datum/weakref/target_ref = WEAKREF(other)
	var/list/previous = ship_observations[id]
	if(previous && previous["target_ref"] != target_ref)
		ship_observations -= id
	var/datum/overmap/navigation/space/ship = other
	var/list/identity = visibility == OVERMAP_RADAR_VISIBLE ? other.transponder_identity() : null
	var/unknown_object = FALSE
	if(istype(ship))
		unknown_object = !identity && ship.radar_quiet_object() && !ship.radar_visual_contact((ship.motion.sector_x - position_x()) ** 2 + (ship.motion.sector_y - position_y()) ** 2)
	var/is_new = record_contact_observation(id, other.motion.sector_x, other.motion.sector_y, mode, identity)
	var/list/observation = ship_observations[id]
	observation["target_ref"] = target_ref
	var/sensor_fix = mode == "active" || mode == "passive"
	if(sensor_fix && visibility == OVERMAP_RADAR_VISIBLE)
		radar_emissions -= REF(other.observer)
	observation["visual_only"] = visibility == OVERMAP_RADAR_VISUAL_ONLY
	observation["unknown_object"] = unknown_object
	if(istype(ship) && ship.vessel && sensor_fix \
		&& (identity || ship.radar_visual_contact((ship.motion.sector_x - position_x()) ** 2 + (ship.motion.sector_y - position_y()) ** 2) || (ship.quiet_running.phase && !unknown_object)))
		observation["outline"] = ship.vessel.radar_hull_outline()
		observation["heading"] = ship.motion.heading
	return is_new

/** Store a sampled position under the crew's contact number, independent of what produced the echo. */
/datum/overmap/observer/proc/record_contact_observation(id, sample_x, sample_y, mode, list/identity, list/fauna)
	var/list/previous = ship_observations[id]
	if(previous && world.time - previous["seen"] >= OVERMAP_NAV_SHIP_MEMORY)
		previous = null
	var/number
	if(previous)
		number = previous["id"]
	else
		next_contact_number++
		number = next_contact_number
	var/fresh_for = 0
	switch(mode)
		if("active")
			fresh_for = OVERMAP_RADAR_ACTIVE_FIX
		if("passive")
			fresh_for = OVERMAP_RADAR_REFRESH * 2
	var/list/observation = list("id" = number, "x" = sample_x, "y" = sample_y, "seen" = world.time, "mode" = mode, "fresh_for" = fresh_for)
	if(previous)
		var/list/motion_sample = previous
		if(mode != "active" && mode != "passive")
			if(previous["mode"] == "active" || previous["mode"] == "passive")
				observation["sensor_sample"] = previous
			else if(previous["sensor_sample"])
				observation["sensor_sample"] = previous["sensor_sample"]
		else if(previous["mode"] != "active" && previous["mode"] != "passive")
			motion_sample = previous["sensor_sample"]
		if(motion_sample)
			var/seconds = (world.time - motion_sample["seen"]) / (1 SECONDS)
			if(seconds > 0)
				observation["vx"] = (sample_x - motion_sample["x"]) / seconds
				observation["vy"] = (sample_y - motion_sample["y"]) / seconds
			else if(!isnull(motion_sample["vx"]))
				observation["vx"] = motion_sample["vx"]
				observation["vy"] = motion_sample["vy"]
	if(fauna)
		observation["fauna"] = fauna
	if(identity)
		observation["identity"] = identity.Copy()
	ship_observations[id] = observation
	chart_changed()
	return !previous

/** Find the recorded fix that is still valid for a combat track. */
/datum/overmap/observer/proc/radar_track(id, online = radar_online())
	if(!online || ship_observations[id]?["unknown_object"])
		return null
	var/list/sample = ship_sensor_observation(id)
	var/datum/overmap/navigation/target = get_sector()?.get_ship_navigation(id)
	if(!sample || world.time - sample["seen"] >= sample["fresh_for"] || !radar_target_available(target))
		return null
	if(sample["unknown_object"])
		return null
	var/visibility = target.radar_visibility()
	if(sample["mode"] == "active")
		var/distance_squared = (target.motion.sector_x - position_x()) ** 2 + (target.motion.sector_y - position_y()) ** 2
		return visibility == OVERMAP_RADAR_VISIBLE && radar_environment_visible(target, distance_squared) ? sample : null
	if(radar_sees(target, passive_radar_range(), TRUE) \
		&& (visibility == OVERMAP_RADAR_VISIBLE || sample["visual_only"]))
		return sample
	return null

/** Remove all measurements identifying a hull when it leaves the sector or vanishes from sensors. */
/datum/overmap/sector/proc/purge_sensor_traces(id, datum/overmap/navigation/source)
	var/emitter = REF(source.observer)
	for(var/datum/overmap/observer/receiver as anything in get_observers())
		receiver.forget_radar_contact(id, emitter)

/// All observer capabilities on this chart, in registered ship order.
/datum/overmap/sector/proc/get_observers()
	var/list/result = list()
	for(var/id in navigation_by_id)
		var/datum/overmap/navigation/receiver = get_ship_navigation(id)
		result += receiver.observer
	return result

/datum/overmap/observer/proc/forget_radar_contact(id, emitter)
	var/had_observation = ship_observations.Remove(id)
	var/had_emission = radar_emissions.Remove(emitter)
	var/datum/overmap/navigation/space/ship = navigation
	if(istype(ship) && ship.radar_lock_id == id)
		ship.clear_radar_lock(lost = TRUE)
		had_observation = TRUE
	if(had_observation || had_emission)
		chart_changed()
	return had_observation || had_emission

/** Drop expired measurements during sensor processing, even with every console closed. */
/datum/overmap/observer/proc/prune_radar_contacts()
	for(var/index = length(ship_observations), index >= 1, index--)
		var/id = ship_observations[index]
		if(!has_contact_observation(id, ship_observations[id]))
			ship_observations -= id

/** Publish copies of recorded data and current tracking eligibility. */
/datum/overmap/observer/proc/ship_echo_data()
	var/list/observations = list()
	var/online = radar_online()
	for(var/index = length(ship_observations), index >= 1, index--)
		var/id = ship_observations[index]
		var/list/record = ship_observations[id]
		if(!has_contact_observation(id, record))
			continue
		var/age = world.time - record["seen"]
		var/list/echo = list("id" = record["id"], "x" = record["x"], "y" = record["y"], "age" = age / (1 SECONDS), "mode" = record["mode"], "trackable" = !!radar_track(id, online))
		if(!isnull(record["vx"]))
			echo["vx"] = record["vx"]
			echo["vy"] = record["vy"]
		if(record["fauna"])
			echo["fauna"] = record["fauna"]
		var/list/identity = record["identity"]
		if(identity)
			echo["identity"] = identity.Copy()
		if(record["unknown_object"])
			echo["unknown_object"] = TRUE
		if(record["outline"])
			echo["outline"] = record["outline"]
			echo["heading"] = record["heading"]
		observations += list(echo)
	return observations
