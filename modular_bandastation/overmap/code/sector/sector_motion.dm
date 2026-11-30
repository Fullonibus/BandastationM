/// Ship kinematics, in metres and metres per second. The bound sector writes this record.
/datum/overmap/motion
	var/sector_x = 0
	var/sector_y = 0
	var/heading = 90
	var/velocity_x = 0
	var/velocity_y = 0
	var/speed = 0
	/// Start of the next movement interval, in world.time units.
	var/last_update

/datum/overmap/motion/New()
	last_update = world.time

/// Place a hull without treating its previous sector coordinates as a flight path.
/datum/overmap/sector/proc/place_ship(datum/overmap/navigation/ship, x, y, heading, vx = 0, vy = 0)
	if(!owns_motion(ship))
		return FALSE
	advance_to(world.time)
	if(!owns_motion(ship) || ship.carrier_host() || !place_ship_at_boundary(ship, x, y, heading, vx, vy))
		return FALSE
	ship.sync_passengers()
	return TRUE

/// Apply an impulse after integrating the previous velocity to the time of the command.
/datum/overmap/sector/proc/set_ship_velocity(datum/overmap/navigation/ship, vx, vy)
	if(!owns_motion(ship))
		return FALSE
	advance_to(world.time)
	if(!owns_motion(ship) || ship.carrier_host())
		return FALSE
	write_velocity(ship.motion, vx, vy, world.time)
	ship.sync_passengers()
	return TRUE

/// Publish a position within an already synchronized sector tick or an atomic fleet transfer.
/datum/overmap/sector/proc/place_ship_at_boundary(datum/overmap/navigation/ship, x, y, heading, vx = 0, vy = 0, timestamp = world.time)
	SHOULD_NOT_SLEEP(TRUE)
	if(!owns_motion(ship))
		return FALSE
	var/datum/overmap/motion/state = ship.motion
	state.sector_x = x
	state.sector_y = y
	state.heading = heading
	write_velocity(state, vx, vy, timestamp)
	return TRUE

/// A hull must not accrue travel time while waiting for a physical manoeuvre or registration.
/datum/overmap/sector/proc/start_motion_interval(datum/overmap/navigation/ship, timestamp = world.time)
	SHOULD_NOT_SLEEP(TRUE)
	if(!owns_motion(ship))
		return FALSE
	ship.motion.last_update = timestamp
	return TRUE

/// A loader binds geography before it publishes a ship in the resident registry.
/datum/overmap/sector/proc/owns_motion(datum/overmap/navigation/ship)
	PRIVATE_PROC(TRUE)
	return !QDELETED(src) && !QDELETED(ship) && ship.sector == src && !QDELETED(ship.motion)

/datum/overmap/sector/proc/write_velocity(datum/overmap/motion/state, vx, vy, timestamp)
	PRIVATE_PROC(TRUE)
	state.velocity_x = vx
	state.velocity_y = vy
	state.speed = sqrt(vx ** 2 + vy ** 2)
	state.last_update = timestamp

/datum/overmap/sector
	/// End of the last common interval, shared by hulls and projectiles.
	var/simulated_until

/datum/overmap/sector/proc/wake_simulation()
	if(!(datum_flags & DF_ISPROCESSING))
		simulated_until = world.time
		START_PROCESSING(SSfastprocess, src)

/datum/overmap/sector/proc/has_spatial_activity()
	return ship_count()

/datum/overmap/sector/process(seconds_per_tick)
	if(!has_spatial_activity())
		return PROCESS_KILL
	advance_to(world.time)
	for(var/id in navigation_by_id)
		var/datum/overmap/navigation/ship = get_ship_navigation(id)
		if(!QDELETED(ship) && ship.is_operational())
			ship.update_instruments(seconds_per_tick)

/// Close the common interval before any instrument can sample it or a new order can alter it.
/datum/overmap/sector/proc/advance_to(timestamp)
	if(QDELETED(src) || isnull(simulated_until) || timestamp <= simulated_until)
		return
	var/start = simulated_until
	simulated_until = timestamp
	var/list/members = get_ship_navigations()
	var/list/ship_starts
	if(needs_motion_segments())
		ship_starts = list()
		for(var/datum/overmap/navigation/ship as anything in members)
			if(!QDELETED(ship) && ship.sector == src)
				ship_starts[ship] = list(ship.motion.sector_x, ship.motion.sector_y)
	var/list/effects = list()
	for(var/datum/overmap/navigation/ship as anything in members)
		if(!QDELETED(ship) && ship.sector == src && ship.is_operational())
			ship.step_in_sector(src, timestamp, effects)
	for(var/datum/overmap/navigation/ship as anything in members)
		if(!QDELETED(ship) && ship.sector == src)
			ship.sync_passengers()
	step_kinetics(start, timestamp, ship_starts, members)
	for(var/datum/callback/effect as anything in effects)
		effect.InvokeAsync()
	for(var/datum/overmap/navigation/ship as anything in members)
		if(!QDELETED(ship) && ship.sector == src)
			ship.motion_published()

/datum/overmap/sector/proc/needs_motion_segments()
	return FALSE

/datum/overmap/sector/proc/step_kinetics(from_time, to_time, list/ship_starts, list/members)
	return

/// Ships supply orders and available thrust. The sector applies their displacement against its terrain.
/datum/overmap/sector/proc/fly_ship(datum/overmap/navigation/ship, timestamp, list/effects)
	if(!owns_motion(ship))
		return
	var/datum/overmap/motion/state = ship.motion
	var/seconds = max(0, timestamp - state.last_update) / (1 SECONDS)
	state.last_update = timestamp
	if(!seconds || !ship.helm_engaged || ship.arrival_pending)
		return
	var/datum/overmap/site/site = ship.flight_destination()
	if(ship.autopilot.is_active())
		if(QDELETED(site))
			effects += CALLBACK(ship, TYPE_PROC_REF(/datum/overmap/navigation, stop), "Точка назначения недоступна")
			return
		ship.autopilot.steer(ship)
		if(!ship.helm_engaged)
			return
	var/turn = WRAP(ship.requested_heading - state.heading + 180, 0, 360) - 180
	state.heading = WRAP(state.heading + clamp(turn, -ship.turn_rate() * seconds, ship.turn_rate() * seconds), 0, 360)
	var/available = ship.flight_speed_order(site, turn)
	var/list/step = ship.propulsion_step(seconds, available)
	var/list/impact = trace_terrain(state.sector_x, state.sector_y, step[1], step[2], ship.radius)
	var/distance = sqrt(step[1] ** 2 + step[2] ** 2)
	var/fraction = impact && impact[2] < 1 ? max(0, impact[2] - 1 / max(1, distance)) : 1
	place_ship_at_boundary(ship, state.sector_x + step[1] * fraction, state.sector_y + step[2] * fraction, state.heading, step[3], step[4], timestamp)
	ship.travelled += distance * fraction
	if(impact)
		effects += CALLBACK(ship, TYPE_PROC_REF(/datum/overmap/navigation, finish_collision), impact[1], state.speed)
		write_velocity(state, 0, 0, timestamp)
	else if(site && state.speed <= OVERMAP_NAV_STOPPED_SPEED && (!ship.braking || ship.autopilot.is_active()) && ship.prepared_site == site && !ship.preparing && ship.in_arrival_range(site))
		ship.arrival_pending = TRUE
		effects += CALLBACK(ship, TYPE_PROC_REF(/datum/overmap/navigation, arrive), site)
	else if(ship.braking && !ship.autopilot.is_active() && state.speed <= OVERMAP_NAV_STOPPED_SPEED)
		effects += CALLBACK(ship, TYPE_PROC_REF(/datum/overmap/navigation, stop), "Движение остановлено")
	else
		ship.status = ship.braking ? "Торможение" : "В пути"

/// First solid obstacle and contact fraction for a swept hull (also used by coupled ships).
/datum/overmap/sector/proc/trace_terrain(x, y, dx, dy, clearance)
	return overmap_terrain_contact(contacts, x, y, dx, dy, clearance)

/proc/overmap_terrain_contact(list/terrain_field, x, y, dx, dy, clearance)
	var/fraction = 1
	var/datum/overmap/terrain/obstacle
	for(var/datum/overmap/terrain/terrain as anything in terrain_field)
		if(!terrain.blocking)
			continue
		var/hit = overmap_terrain_hit(x, y, dx, dy, terrain.sector_x, terrain.sector_y, terrain.end_x, terrain.end_y, clearance)
		if(!isnull(hit) && hit <= fraction)
			fraction = hit
			obstacle = terrain
	return obstacle ? list(obstacle, fraction) : null

/**
 * Return displacement and final velocity without mutating the live ship, also used by the chart forecast.
 *
 * Arguments:
 * * damping - Deceleration per second that acts whatever the engines do
 * * acceleration - Acceleration available from the engines at the time of the step or forecast
 * * speed_limit - Maximum powered speed for manual flight at that same time
 */
/datum/overmap/motion/proc/thrust_step(seconds, available, direction, heading, vx, vy, damping, acceleration, speed_limit, autopilot, braking)
	var/heading_x = sin(heading)
	var/heading_y = cos(heading)
	var/change_x = heading_x * available - vx
	var/change_y = heading_y * available - vy
	if(!autopilot && !braking)
		var/forward_speed = heading_x * vx + heading_y * vy
		var/budget = acceleration * seconds
		var/forward_change = clamp(available - forward_speed, -budget, budget)
		var/side_change = budget * (!!(direction & EAST) - !!(direction & WEST))
		var/requested = sqrt(forward_change ** 2 + side_change ** 2)
		var/budget_scale = requested > budget ? budget / requested : 1
		var/next_x = vx + (heading_x * forward_change + heading_y * side_change) * budget_scale
		var/next_y = vy + (heading_y * forward_change - heading_x * side_change) * budget_scale
		var/next_speed = sqrt(next_x ** 2 + next_y ** 2)
		// Permit steering at the cap, and preserve existing drift after engine damage.
		var/limit = max(speed_limit, sqrt(vx ** 2 + vy ** 2))
		var/scale = next_speed > limit ? limit / next_speed : 1
		change_x = next_x * scale - vx
		change_y = next_y * scale - vy
	else
		if(braking)
			change_x = -vx
			change_y = -vy
	var/change_length = sqrt(change_x ** 2 + change_y ** 2)
	var/duration = acceleration ? min(seconds, change_length / acceleration) : 0
	var/fraction = change_length ? acceleration * duration / change_length : 0
	if(autopilot || braking)
		change_x *= fraction
		change_y *= fraction
	var/next_x = vx + change_x
	var/next_y = vy + change_y
	var/step_x = vx * seconds + change_x * (seconds - duration / 2)
	var/step_y = vy * seconds + change_y * (seconds - duration / 2)
	var/next_speed = sqrt(next_x ** 2 + next_y ** 2)
	if(damping > 0 && next_speed > 0)
		var/loss = min(next_speed, damping * seconds)
		step_x -= next_x / next_speed * loss * seconds / 2
		step_y -= next_y / next_speed * loss * seconds / 2
		next_x *= (next_speed - loss) / next_speed
		next_y *= (next_speed - loss) / next_speed
	return list(step_x, step_y, next_x, next_y)
