/datum/stationtrauma_overmap_sector/space
	/// Public stationary contacts, once per installation regardless of its number of berths.
	var/list/datum/stationtrauma_overmap_site/space/docking_target/fixed_combat_sites = list()

/// A fixed site is charted while the receiver has at least one live published slot.
/datum/stationtrauma_overmap_site/space/docking_target/proc/has_combat_territory(datum/stationtrauma_overmap_sector/space/sector)
	return !failed && !host && territory && !QDELETED(sector) && sector.sites[id] == src && length(docking_service?.berths)

/// Enter the near edge of the physical map along the shot's bearing and fractional lateral offset.
/datum/stationtrauma_kinetic_shot/proc/project_into_site(datum/stationtrauma_overmap_site/space/docking_target/target, offset_x, offset_y)
	var/list/bounds = target.territory.projection_bounds()
	if(!bounds)
		return
	var/half_x = (bounds[MAP_MAXX] - bounds[MAP_MINX]) / 2
	var/half_y = (bounds[MAP_MAXY] - bounds[MAP_MINY]) / 2
	var/flight_angle = delta_to_angle(direction_x, direction_y)
	var/turf/entry = deck_entry(bounds, flight_angle, offset_x, offset_y, target.radius)
	if(!entry || entry.is_transition_turf())
		return
	var/obj/projectile/bullet/stationtrauma_kinetic/round = new projectile_type(entry)
	round.target_site_ref = WEAKREF(target)
	round.target_sector_ref = sector_ref
	fire_incoming(round, flight_angle, 1, ceil(2 * sqrt(half_x ** 2 + half_y ** 2)) + 6, offset_x, offset_y)
