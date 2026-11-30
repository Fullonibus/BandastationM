// Navigation distances are independent of turf coordinates.
/// Hull turn rate, degrees per second.
#define ST_NAV_TURN_RATE 15
/// Extra clearance in sector units for approaching a destination or another hull.
#define ST_NAV_APPROACH 40
/// How long a ship observation stays on the chart.
#define ST_NAV_SHIP_MEMORY (1 MINUTES)
#define ST_RADAR_ACTIVE_FIX (8 SECONDS)
#define ST_RADAR_REFRESH (2 SECONDS)

/** First swept point-circle contact, or null for a clear path. */
/proc/stationtrauma_circle_hit(px, py, dx, dy, cx, cy, radius)
	var/length_squared = dx * dx + dy * dy
	if(!length_squared)
		return null
	var/offset_x = px - cx
	var/offset_y = py - cy
	var/projection = offset_x * dx + offset_y * dy
	var/separation = offset_x * offset_x + offset_y * offset_y - radius * radius
	if(separation <= 0)
		return projection < 0 ? 0 : null
	var/discriminant = projection * projection - length_squared * separation
	if(discriminant < 0)
		return null
	var/contact = (-projection - sqrt(discriminant)) / length_squared
	return contact >= 0 && contact <= 1 ? contact : null

/** Swept circle-segment contact, including rounded ends. */
/proc/stationtrauma_terrain_hit(px, py, dx, dy, ax, ay, bx, by, radius)
	var/length = sqrt((bx - ax) ** 2 + (by - ay) ** 2)
	if(!length)
		return stationtrauma_circle_hit(px, py, dx, dy, ax, ay, radius)
	var/tangent_x = (bx - ax) / length
	var/tangent_y = (by - ay) / length
	var/normal_offset = (py - ay) * tangent_x - (px - ax) * tangent_y
	var/normal_motion = dy * tangent_x - dx * tangent_y
	var/along = (px - ax) * tangent_x + (py - ay) * tangent_y
	var/nearest = clamp(along, 0, length)
	var/offset_x = px - ax - nearest * tangent_x
	var/offset_y = py - ay - nearest * tangent_y
	if(offset_x ** 2 + offset_y ** 2 <= radius ** 2)
		return offset_x * dx + offset_y * dy < 0 ? 0 : null
	var/contact = stationtrauma_circle_hit(px, py, dx, dy, ax, ay, radius)
	var/end_contact = stationtrauma_circle_hit(px, py, dx, dy, bx, by, radius)
	if(!isnull(end_contact) && (isnull(contact) || end_contact < contact))
		contact = end_contact
	if(!normal_motion)
		return contact
	for(var/side in list(-1, 1))
		var/fraction = (side * radius - normal_offset) / normal_motion
		if(fraction < 0 || fraction > 1 || (!isnull(contact) && fraction >= contact))
			continue
		var/projected = along + fraction * (dx * tangent_x + dy * tangent_y)
		if(projected >= 0 && projected <= length)
			contact = fraction
	return contact

/** Virtual vessel motion and observations. */
/datum/stationtrauma_overmap
	/// Registered sector; geography remains owned by the sector.
	var/datum/stationtrauma_overmap_sector/sector
	/// Crew-local destination IDs revealed by detection.
	var/list/discovered_sites = list()
	/// Crew-local destination IDs successfully reached.
	var/list/visited_sites = list()
	/// Stable selected location ID, independent of its physical map.
	var/selected_destination
	/// Navigation status shared by attached displays.
	var/status = "На стоянке"
	/// Initial distance to the current destination, in metres.
	var/trip_distance = 0
	/// Distance travelled since selecting the destination, in metres.
	var/travelled = 0
	/// Stable berth ID -> mapped site; unloaded sites have metadata but no physical levels.
	var/list/sites = list()
	/// Small authored contact registry, independent of the contents of any z-level.
	var/list/contacts = list()
	/// Position in metres, with north at positive Y.
	var/pos_x = 0
	/// Virtual northing; physical turf coordinates are independent.
	var/pos_y = 0
	/// Current and ordered compass course, degrees clockwise from north.
	var/course = 90
	/// Requested compass heading in degrees clockwise from north.
	var/ordered_course = 90
	/// Speed in navigation metres per second.
	var/speed = 0
	/// Persistent manual thrust order; zero thrust does not erase velocity.
	var/throttle = 100
	/// Active braking may also be requested by the autopilot before a turn.
	var/braking = FALSE
	/// Velocity components retain inertia when the hull turns or powered thrust changes.
	var/velocity_x = 0
	/// Northward component of virtual velocity per second.
	var/velocity_y = 0
	/// Propulsion order survives a loading hold, but never an explicit stop.
	var/helm_engaged = FALSE
	/// Last integrated server time; UI refreshes never advance simulation time twice.
	var/last_update = 0
	/// Conservative physical footprint used by both collision detection and the display.
	var/radius = 12
	/// Loading and seam construction have a single worker, separate from movement.
	var/preparing = FALSE
	/// Destination whose inactive physical connection has been prepared.
	var/datum/stationtrauma_overmap_site/prepared_site
	/// Arrival awaiting publication of a fully prepared connection.
	var/arrival_pending = FALSE
	/// Manual helm, stop and site changes invalidate any yielded pathfinding request.
	var/control_revision = 0
	/// A yielding course search is in progress.
	var/planning = FALSE
	/// Whether the current path is driven automatically.
	var/autopilot = FALSE
	/// Ordered virtual coordinate pairs remaining in the current path.
	var/list/autopilot_path
	/// Direction changes alone notify native parallax listeners.
	var/parallax_direction = NONE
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

/datum/stationtrauma_overmap/proc/passive_radar_range()
	return 0

/datum/stationtrauma_overmap/New(process_movement = TRUE)
	last_update = world.time
	if(process_movement)
		START_PROCESSING(SSfastprocess, src)

/datum/stationtrauma_overmap/Destroy()
	STOP_PROCESSING(SSfastprocess, src)
	sector?.unregister(src)
	QDEL_LIST_ASSOC_VAL(sites)
	QDEL_LIST(contacts)
	discovered_sites.Cut()
	visited_sites.Cut()
	ship_observations.Cut()
	prepared_site = null
	return ..()

/** Whether this registered destination is public or discovered by this crew. */
/datum/stationtrauma_overmap/proc/knows_site(datum/stationtrauma_overmap_site/site)
	return !QDELETED(site) && sites[site.id] == site && (site.discovered || discovered_sites[site.id])

/** Record a destination in the current crew chart without revealing it to peers. */
/datum/stationtrauma_overmap/proc/discover_site(datum/stationtrauma_overmap_site/site)
	discovered_sites[site.id] = TRUE

/** Current helm destination, including a crew-private waypoint supplied by an environment. */
/datum/stationtrauma_overmap/proc/flight_destination()
	RETURN_TYPE(/datum/stationtrauma_overmap_site)
	return sites[selected_destination]

/** Integrate motion with swept collision detection. */
/datum/stationtrauma_overmap/proc/advance()
	var/seconds = max(0, world.time - last_update) / (1 SECONDS)
	last_update = world.time
	if(!seconds || !helm_engaged || arrival_pending)
		return
	var/datum/stationtrauma_overmap_site/site = flight_destination()
	var/turn = WRAP(ordered_course - course + 180, 0, 360) - 180
	if(autopilot)
		if(QDELETED(site))
			stop("Точка назначения недоступна")
			return
		steer_autopilot()
		if(!helm_engaged)
			return
		turn = WRAP(ordered_course - course + 180, 0, 360) - 180
	course = WRAP(course + clamp(turn, -turn_rate() * seconds, turn_rate() * seconds), 0, 360)
	var/available = get_target_speed()
	if(autopilot && length(autopilot_path))
		var/list/node = autopilot_path[1]
		var/distance = sqrt((node[1] - pos_x) ** 2 + (node[2] - pos_y) ** 2)
		var/margin = length(autopilot_path) == 1 ? max(0, radius + site.radius - 2) : 10
		if(length(autopilot_path) == 1 && (prepared_site != site || preparing))
			margin += ST_NAV_APPROACH + 4
		var/remaining = max(0, distance - margin)
		available = min(available, 0.7 * sqrt(2 * get_braking_acceleration() * remaining), remaining)
		if(abs(turn) > 5 || remaining == 0)
			available = 0
	if(braking)
		available = 0
	var/list/displacement = integrate_velocity(seconds, available)
	var/dx = displacement[1]
	var/dy = displacement[2]
	speed = sqrt(velocity_x ** 2 + velocity_y ** 2)
	var/fraction = 1
	var/datum/stationtrauma_overmap_terrain/obstacle
	for(var/datum/stationtrauma_overmap_terrain/terrain as anything in contacts)
		if(!terrain.blocking)
			continue
		var/hit = stationtrauma_terrain_hit(pos_x, pos_y, dx, dy, terrain.pos_x, terrain.pos_y, terrain.end_x, terrain.end_y, radius)
		if(!isnull(hit) && hit <= fraction)
			fraction = hit
			obstacle = terrain
	// Stop just outside a contact, avoiding repeated impacts from float rounding.
	var/step_length = sqrt(dx * dx + dy * dy)
	var/travel_fraction = fraction < 1 ? max(0, fraction - 1 / max(1, step_length)) : 1
	pos_x += dx * travel_fraction
	pos_y += dy * travel_fraction
	travelled += step_length * travel_fraction
	if(obstacle)
		var/impact_speed = speed
		stop("Столкновение: [obstacle.name]")
		on_collision(obstacle, impact_speed)
	else
		if(site && speed <= ST_NAV_STOPPED_SPEED && (!braking || autopilot) && prepared_site == site && !preparing && in_arrival_range(site))
			arrival_pending = TRUE
			INVOKE_ASYNC(src, PROC_REF(arrive), site)
		else if(braking && !autopilot && speed <= ST_NAV_STOPPED_SPEED)
			stop("Движение остановлено")
		else
			status = braking ? "Торможение" : "В пути"
	update_parallax()

/** Degrees per second the heading can change; environment adapters may scale it by hull mass. */
/datum/stationtrauma_overmap/proc/turn_rate()
	return ST_NAV_TURN_RATE

/** Immediate stop; pilot controls use request_brake() for gradual braking. */
/datum/stationtrauma_overmap/proc/stop(reason = "Стоп-машина")
	control_revision++
	autopilot = FALSE
	autopilot_path = null
	braking = FALSE
	helm_engaged = FALSE
	speed = 0
	velocity_x = 0
	velocity_y = 0
	last_update = world.time
	if(!is_operational())
		return
	status = reason
	update_parallax()

/** Engage the helm; environment adapters own departure and physical map preparation. */
/datum/stationtrauma_overmap/proc/sail()
	if(arrival_pending || !is_operational() || !propulsion_available())
		return FALSE
	var/datum/stationtrauma_overmap_site/site = flight_destination()
	if(site && (!knows_site(site) || site.failed))
		return FALSE
	helm_engaged = TRUE
	last_update = world.time
	return TRUE

/** Select registered IDs only; never retarget an in-flight preparation or arrival. */
/datum/stationtrauma_overmap/proc/select_site(id)
	var/datum/stationtrauma_overmap_site/site = sites[id]
	if(!site || !knows_site(site) || preparing || arrival_pending || site.failed)
		return FALSE
	control_revision++
	autopilot = FALSE
	autopilot_path = null
	selected_destination = id
	trip_distance = distance_to(site)
	travelled = 0
	// picking a destination never turns the hull: the autopilot or the pilot does
	return TRUE

/** Recheck after any yielded preparation; a stop invalidates pending arrival. */
/datum/stationtrauma_overmap/proc/can_arrive(datum/stationtrauma_overmap_site/site)
	return knows_site(site) && is_operational() && helm_engaged && arrival_pending && (!braking || autopilot) && speed <= ST_NAV_STOPPED_SPEED && !preparing && prepared_site == site && flight_destination() == site && in_arrival_range(site)

/** Environment adapters must validate and activate their physical connection before calling the parent. */
/datum/stationtrauma_overmap/proc/arrive(datum/stationtrauma_overmap_site/site)
	if(can_arrive(site))
		pos_x = site.pos_x
		pos_y = site.pos_y
		visited_sites[site.id] = TRUE
		selected_destination = null
		stop("Стоянка: [site.name]")
	arrival_pending = FALSE

/** Distance to a virtual destination. */
/datum/stationtrauma_overmap/proc/distance_to(datum/stationtrauma_overmap_site/site)
	var/list/position = site_position(site)
	return position ? sqrt((position[1] - pos_x) ** 2 + (position[2] - pos_y) ** 2) : INFINITY

/** Position available to this navigator; mobile destinations may supply a sensor measurement. */
/datum/stationtrauma_overmap/proc/site_position(datum/stationtrauma_overmap_site/site)
	return QDELETED(site) ? null : list(site.pos_x, site.pos_y)

/** Whether the hull is close enough to enter a prepared destination. */
/datum/stationtrauma_overmap/proc/in_arrival_range(datum/stationtrauma_overmap_site/site)
	return distance_to(site) <= radius + site.radius + 2

/** Whether the owning vessel can still be processed. */
/datum/stationtrauma_overmap/proc/is_operational()
	return TRUE

/** Whether propulsion can engage. */
/datum/stationtrauma_overmap/proc/propulsion_available()
	return TRUE

/** Unpowered by default; a vessel adapter supplies its currently available target speed. */
/datum/stationtrauma_overmap/proc/get_target_speed()
	return 0

/** Advance velocity by one step under the `available` target speed and return list(dx, dy); the environment adapter supplies the dynamics. */
/datum/stationtrauma_overmap/proc/integrate_velocity(seconds, available)
	return list(0, 0)

/** Update visual motion for the environment. */
/datum/stationtrauma_overmap/proc/update_parallax()
	return

/** Physical damage is applied by the vessel adapter after the virtual collision stops motion. */
/datum/stationtrauma_overmap/proc/on_collision(datum/stationtrauma_overmap_terrain/obstacle, impact_speed)
	return
