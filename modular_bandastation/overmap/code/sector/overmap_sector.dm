/** A sector owns its persistent geography; registered vessels own their navigation and observations. */
/datum/overmap/sector
	/// Owned stable destination ID to physical destination mapping.
	var/list/sites = list()
	/// Sector-owned persistent terrain and sensor sources.
	var/list/contacts = list()
	/// Sector-local registration IDs, including navigation without a commissioned physical hull.
	VAR_PRIVATE/list/navigation_by_id = list()

/// Look up a registration, including a navigator without a physical hull.
/datum/overmap/sector/proc/get_ship_navigation(id)
	RETURN_TYPE(/datum/overmap/navigation)
	return istext(id) ? navigation_by_id[id] : null

/// Identity matters when a withdrawn ship's ID has already been reused.
/datum/overmap/sector/proc/has_ship_navigation(id, datum/overmap/navigation/navigation)
	return navigation && get_ship_navigation(id) == navigation

/datum/overmap/sector/proc/ship_count()
	return length(navigation_by_id)

/// Ordered snapshots for callers that may retain or modify their selection.
/datum/overmap/sector/proc/get_ship_ids()
	return assoc_to_keys(navigation_by_id)

/datum/overmap/sector/proc/get_ship_navigations()
	return assoc_to_values(navigation_by_id)

/// Passive radar sweeps can visit each registration without allocating a list per observer.
/datum/overmap/sector/proc/get_ship_id_at(index)
	if(isnum(index) && ISINTEGER(index) && ISINRANGE(index, 1, length(navigation_by_id)))
		return navigation_by_id[index]

/** Sector geography in chart order, including sites that a crew has yet to discover. */
/datum/overmap/sector/proc/get_sites()
	return assoc_to_values(sites)

/datum/overmap/sector/Destroy()
	STOP_PROCESSING(SSfastprocess, src)
	for(var/id in get_ship_ids())
		qdel(get_ship_navigation(id))
	QDEL_LIST_ASSOC_VAL(sites)
	QDEL_LIST(contacts)
	return ..()

/** Register a unique hull ID and lend this sector geography to its navigation instance. */
/datum/overmap/sector/proc/register(id, datum/overmap/navigation/navigation)
	advance_to(world.time)
	if(!istext(id) || !length(id) || QDELETED(navigation) || navigation_by_id[id])
		return FALSE
	if(navigation.sector != src && !bind_geography(navigation))
		return FALSE
	navigation_by_id[id] = navigation
	start_motion_interval(navigation)
	wake_simulation()
	return TRUE

/// Give a navigator access to this chart while its hull is being placed.
/datum/overmap/sector/proc/bind_geography(datum/overmap/navigation/navigation)
	if(navigation.sector || length(navigation.sites) || length(navigation.contacts))
		return FALSE
	navigation.sector = src
	navigation.sites = sites
	navigation.contacts = contacts
	return TRUE

/** Release a registered hull and detach its borrowed sector geography. */
/datum/overmap/sector/proc/unregister(datum/overmap/navigation/navigation)
	if(navigation.sector != src)
		return FALSE
	for(var/id in navigation_by_id)
		if(navigation_by_id[id] == navigation)
			withdraw_navigation(id, navigation)
			break
	navigation.sector = null
	navigation.sites = list()
	navigation.contacts = list()
	return TRUE

/// A withdrawing ship may still need the borrowed geography to undo a physical move.
/datum/overmap/sector/proc/withdraw_navigation(id, datum/overmap/navigation/navigation)
	advance_to(world.time)
	if(!has_ship_navigation(id, navigation))
		return
	purge_sensor_traces(id, navigation)
	navigation_by_id -= id

/// Commit a prevalidated hull move without running the normal withdrawal or registration callbacks.
/datum/overmap/sector/proc/transfer_ship_at_boundary(id, datum/overmap/navigation/navigation, datum/overmap/sector/target)
	SHOULD_NOT_SLEEP(TRUE)
	if(!has_ship_navigation(id, navigation) || navigation.sector != src || QDELETED(target) || target.get_ship_navigation(id))
		CRASH("Invalid prevalidated transfer of overmap ship [id]")
	navigation_by_id -= id
	target.navigation_by_id[id] = navigation
	navigation.sector = target
	navigation.sites = target.sites
	navigation.contacts = target.contacts
