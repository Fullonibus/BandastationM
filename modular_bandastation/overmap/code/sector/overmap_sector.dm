/** A sector owns its persistent geography; registered vessels own their navigation and observations. */
/datum/overmap/sector
	/// Owned stable destination ID to physical destination mapping.
	var/list/sites = list()
	/// Sector-owned persistent terrain and sensor sources.
	var/list/contacts = list()
	/// Native, unique shuttle IDs are independent of crew type and display names.
	var/list/ships = list()

/** Sector geography in chart order, including sites that a crew has yet to discover. */
/datum/overmap/sector/proc/get_sites()
	return assoc_to_values(sites)

/datum/overmap/sector/Destroy()
	STOP_PROCESSING(SSfastprocess, src)
	for(var/id in ships.Copy())
		qdel(ships[id])
	QDEL_LIST_ASSOC_VAL(sites)
	QDEL_LIST(contacts)
	return ..()

/** Register a unique hull ID and lend this sector geography to its navigation instance. */
/datum/overmap/sector/proc/register(id, datum/overmap/navigation/navigation)
	advance_to(world.time)
	if(!istext(id) || !length(id) || QDELETED(navigation) || ships[id])
		return FALSE
	if(navigation.sector != src && !bind_geography(navigation))
		return FALSE
	ships[id] = navigation
	navigation.motion.last_update = world.time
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
	for(var/id in ships)
		if(ships[id] == navigation)
			withdraw_navigation(id, navigation)
			break
	navigation.sector = null
	navigation.sites = list()
	navigation.contacts = list()
	return TRUE

/// A withdrawing ship may still need the borrowed geography to undo a physical move.
/datum/overmap/sector/proc/withdraw_navigation(id, datum/overmap/navigation/navigation)
	advance_to(world.time)
	if(ships[id] != navigation)
		return
	purge_sensor_traces(id, navigation)
	ships -= id
