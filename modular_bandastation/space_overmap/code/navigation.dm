/** Vacuum propulsion and physical vessel navigation. */
/datum/stationtrauma_overmap/space
	throttle = 0
	/// Physical hull controlled by this navigation instance or console.
	var/obj/docking_port/mobile/stationtrauma_space/vessel
	/// Flight-level space area with a stationary parallax background.
	/// Last star scroll sent to the viewing areas.
	var/published_parallax_direction = NONE
	var/area/space/stationtrauma_space_home/exterior
	/// Physical seam used for traversal between hull and destination; its gates show the far side.
	var/datum/stationtrauma_map_connection/connection
	/// Currently connected destination; null in free flight.
	var/datum/stationtrauma_overmap_site/space/docked
	/// Manual lateral thrust order, retained until release or an explicit propulsion command.
	var/maneuver_direction = NONE
	/// Emergency manoeuvring thrusters are braking; they need ship power, not the main engines.
	var/emergency_braking = FALSE

/datum/stationtrauma_overmap/space/New(obj/docking_port/mobile/stationtrauma_space/owner)
	vessel = owner
	radius = max(12, sqrt(owner.width ** 2 + owner.height ** 2) / 2)
	preparing = TRUE
	connection = new(owner, 1, WEST)
	prepare_flight_berth()
	refresh_radar_signature()
	return ..(TRUE)

/datum/stationtrauma_overmap/space/Destroy()
	restore_quiet_channels()
	clear_biosignature_course()
	QDEL_LIST_ASSOC_VAL(planet_surveys)
	chosen_pads = null
	QDEL_NULL(planet_flight)
	QDEL_NULL(planet_ascent)
	QDEL_NULL(planet_hover)
	release_carrier_docks()
	if(docked?.docking_owner == src)
		var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = docked.berth
		if(istype(slot) && !QDELETED(slot))
			slot.clear_berth()
		docked.docking_owner = null
		if(docked.failed && sites[docked.id] != docked)
			qdel(docked)
	docking_request = null
	approach_site = null
	QDEL_NULL(boarding_attempt)
	QDEL_NULL(ship_docking)
	QDEL_NULL(interior_audio)
	QDEL_NULL(engine_sound)
	cancel_station_docking()
	clear_construction_site()
	cancel_jump()
	clear_encounters()
	zones = null
	charted_zones.Cut()
	for(var/id in sites)
		var/datum/stationtrauma_overmap_site/space/site = sites[id]
		if(site.docking_owner == src)
			if(istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
				var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
				slot.clear_berth()
			site.docking_owner = null
	QDEL_NULL(connection)
	if(flight_berth)
		qdel(flight_berth, force = TRUE)
		flight_berth = null
	if(vessel?.overmap == src)
		vessel.overmap = null
	vessel = null
	exterior = null
	docked = null
	console_snapshot = null
	return ..()

/datum/stationtrauma_overmap/space/process(seconds_per_tick)
	if(!is_operational())
		engine_sound?.silence()
		return PROCESS_KILL
	if(quiet_phase)
		process_quiet_running()
	if(carrier_host())
		// The parent's processing advances the whole assembly, including its passengers.
		last_update = world.time
		refresh_engine_audio(seconds_per_tick)
		if(!preparing && !relocating && world.time >= next_listen)
			listen()
		return
	var/datum/stationtrauma_overmap_site/space/target = sites[selected_destination]
	if(selected_destination && (QDELETED(target) || (target.host && !knows_site(target))))
		clear_biosignature_course()
		selected_destination = null
		prepared_site = null
		cancel_station_docking()
		if(autopilot || !QDELETED(target))
			stop(QDELETED(target) ? "Точка назначения недоступна" : "Контакт с носителем потерян")
	advance()
	sync_carrier()
	// Drag or the emergency thrusters ended an unpowered drift.
	if(helm_engaged && !vessel.engines_running && !arrival_pending && !jump_target && speed <= ST_NAV_STOPPED_SPEED)
		stop("Дрейф погашен")
	refresh_engine_audio(seconds_per_tick)
	process_encounters()
	if(!preparing && !relocating && world.time >= next_listen)
		listen()

/** Passive ship observations within sensor range, refreshed every two seconds. */
/datum/stationtrauma_overmap/space/proc/listen()
	next_listen = world.time + ST_RADAR_REFRESH
	update_stealth_field()
	refresh_radar_signature()
	if(radar_online())
		var/reach = passive_radar_range()
		observe_ships(reach, passive = TRUE)
		observe_radar_sites(reach)
		observe_biosignatures(reach / 2, "passive")
		if(active_radar_enabled)
			scan_sector(automatic = TRUE)
	prune_radar_contacts()
	update_radar_lock()
	prune_radar_emissions()
	invalidate_console_snapshot()

/datum/stationtrauma_overmap/space/is_operational()
	return !QDELETED(vessel)

/** Apply the single ship-wide regulator to the combined output of the working nozzles. */
/datum/stationtrauma_overmap/space/proc/delivered_engine_power(regulated = TRUE)
	var/limit = regulated ? vessel.combat_engine_limit(available = !vessel.engines_running) : 1
	if(!limit)
		return 0
	var/power = 0
	for(var/obj/machinery/power/shuttle_engine/engine as anything in vessel.engine_list)
		power += engine.engine_power * engine_output(engine, regulated = FALSE)
	return power * limit

/** Available fraction of the native engine registry's nominal power. */
/datum/stationtrauma_overmap/space/proc/engine_fraction(regulated = TRUE)
	return clamp(delivered_engine_power(regulated) / max(1, vessel.initial_engine_power), 0, 1)

/** Engine power actually delivered per hull tile: the heavier the hull, the weaker the same engines. */
/datum/stationtrauma_overmap/space/proc/thrust_ratio()
	return delivered_engine_power() / max(1, vessel.hull_mass)

/** Top speed from the delivered thrust ratio; it grows with its square root and is capped. */
/datum/stationtrauma_overmap/space/proc/max_speed()
	return min(ST_SPACE_MAX_SPEED, ST_SPACE_REFERENCE_SPEED * sqrt(thrust_ratio() / ST_SPACE_REFERENCE_THRUST))

/datum/stationtrauma_overmap/space/turn_rate()
	return ST_NAV_TURN_RATE * clamp(sqrt(ST_SPACE_REFERENCE_MASS / max(1, vessel.hull_mass)), 0.5, 2)

/** Share of one intact engine's nominal power; gas-fed nozzles depend on their delivered feed. */
/datum/stationtrauma_overmap/space/proc/engine_output(obj/machinery/power/shuttle_engine/engine, regulated = TRUE)
	if(QDELETED(engine) || !engine.crew_enabled || !engine.anchored || engine.engine_state != initial(engine.engine_state) || (engine.machine_stat & BROKEN) || engine.get_integrity() <= 0)
		return 0
	var/limit = regulated ? vessel.combat_engine_limit(available = !vessel.engines_running) : 1
	if(!engine.requires_combustion)
		return limit
	var/obj/machinery/atmospherics/components/unary/ship_engine_heater/feed = engine.combustion_feed?.resolve()
	return (feed?.propulsion_fraction() || 0) * limit

/datum/stationtrauma_overmap/space/propulsion_available()
	return !preparing && !ship_docking && vessel.engines_running && engine_fraction() > 0

/datum/stationtrauma_overmap/space/get_target_speed()
	var/demand = approach_departing ? commanded_thrust() : throttle / 100
	if(quiet_phase)
		var/limit = quiet_throttle_limit() / 100
		demand = clamp(demand, -limit, limit)
	return vessel.engines_running ? max_speed() * demand : 0

/datum/stationtrauma_overmap/space/get_braking_acceleration()
	return vessel.engines_running ? min(1, (ST_SPACE_REFERENCE_SPEED / 15) * thrust_ratio() / ST_SPACE_REFERENCE_THRUST) * (quiet_throttle_limit() / 100) : 0

/datum/stationtrauma_overmap/space/get_braking_distance()
	var/acceleration = get_braking_acceleration() + drift_damping()
	return acceleration ? speed ** 2 / (2 * acceleration) : null

/** Deceleration applied regardless of the main engines: constant drag plus powered emergency thrusters. */
/datum/stationtrauma_overmap/space/proc/drift_damping()
	return ST_SPACE_DRAG + (emergency_braking && vessel.has_power() ? ST_SPACE_RCS_DECELERATION : 0)

/** Brake on the powered emergency thrusters; works with the main engines off or destroyed. */
/datum/stationtrauma_overmap/space/proc/command_emergency_brake()
	if(preparing || relocating || docked || ship_docking || speed <= ST_NAV_STOPPED_SPEED || !vessel.has_power())
		return FALSE
	request_brake()
	emergency_braking = TRUE
	return TRUE

/** Manual thrust retains lateral drift; the autopilot uses the same bounded acceleration to brake. */
/datum/stationtrauma_overmap/space/integrate_velocity(seconds, available)
	var/list/step = thrust_step(seconds, available, maneuver_direction, course, velocity_x, velocity_y, drift_damping())
	velocity_x = step[3]
	velocity_y = step[4]
	return step

/** Retain a validated lateral thrust order independently of navigation window focus. */
/datum/stationtrauma_overmap/space/proc/command_maneuver(direction)
	if(!(direction in list(NONE, EAST, WEST)) || !vessel.engines_running || preparing || relocating || docked || ship_docking || autopilot || braking)
		return FALSE
	if(direction && !helm_engaged && !sail())
		return FALSE
	command_course(ordered_course)
	maneuver_direction = direction
	update_stealth_field()
	return TRUE

/** Successful automation replaces the retained manual lateral thrust order. */
/datum/stationtrauma_overmap/space/engage_autopilot()
	. = ..()
	if(. && !QDELETED(src))
		maneuver_direction = NONE
		emergency_braking = FALSE
		update_stealth_field()

/** Thrust resumes manual flight without requiring another undocking order. */
/datum/stationtrauma_overmap/space/command_throttle(value)
	if(!IS_FINITE(value) || !vessel.engines_running || ship_docking)
		return FALSE
	if(quiet_phase && abs(value) > quiet_throttle_limit())
		return FALSE
	. = ..(abs(value))
	if(!.)
		return FALSE
	throttle = value
	if(value != 0)
		emergency_braking = FALSE
	if(value == 0)
		request_brake()
	if(value != 0 && !helm_engaged && !docked && !preparing && !relocating)
		. = sail()
	update_stealth_field()

/datum/stationtrauma_overmap/space/stop(reason = "Корабль остановлен")
	if(biosignature_waypoint)
		clear_biosignature_course()
	cancel_jump()
	throttle = 0
	maneuver_direction = NONE
	emergency_braking = FALSE
	. = ..()
	update_stealth_field()
	sync_carrier()
	refresh_engine_audio()

/datum/stationtrauma_overmap/space/request_brake()
	cancel_jump()
	maneuver_direction = NONE
	. = ..()
	update_stealth_field()

/**
 * Return displacement and final velocity without mutating the live ship, also used by the chart forecast.
 *
 * Arguments:
 * * damping - Deceleration per second that acts whatever the engines do
 * * acceleration - Acceleration available from the engines at the time of the step or forecast
 * * speed_limit - Maximum powered speed for manual flight at that same time
 */
/datum/stationtrauma_overmap/space/proc/thrust_step(seconds, available, direction, heading, vx, vy, damping = 0, acceleration = get_braking_acceleration(), speed_limit = (autopilot || braking) ? 0 : max_speed())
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

/** Forecast 20/40/60 seconds under the present thrust order; do not advance time or reveal terrain. */
/datum/stationtrauma_overmap/space/proc/predict_trajectory()
	var/list/points = list()
	if(!helm_engaged || docked || ship_docking || relocating || jump_target)
		return points
	var/x = pos_x
	var/y = pos_y
	var/vx = velocity_x
	var/vy = velocity_y
	var/heading = course
	var/available = braking ? 0 : get_target_speed()
	var/damping = drift_damping()
	var/rate = turn_rate()
	// Hardware and power do not change during a synchronous forecast.
	var/acceleration = get_braking_acceleration()
	var/speed_limit = (autopilot || braking) ? 0 : max_speed()
	// Forecast holds the current order; future autopilot decisions and collisions can change it.
	for(var/second in 1 to 60)
		var/turn = WRAP(ordered_course - heading + 180, 0, 360) - 180
		heading = WRAP(heading + clamp(turn, -rate, rate), 0, 360)
		var/list/step = thrust_step(1, available, maneuver_direction, heading, vx, vy, damping, acceleration, speed_limit)
		x += step[1]
		y += step[2]
		vx = step[3]
		vy = step[4]
		if(second % 20 == 0)
			points += list(list("x" = x, "y" = y, "seconds" = second))
	return points

/datum/stationtrauma_overmap/space/select_site(id)
	if(relocating)
		return FALSE
	var/previous_destination = selected_destination
	. = ..()
	if(.)
		if(id != previous_destination)
			cancel_station_docking()
			rescue_bearing = null
		clear_biosignature_course()
		prepared_site = sites[id]

/** Leave virtual docks in place; planetary departures first return the real hull to its flight berth. */
/** Casting off takes time, so a moored hull departs asynchronously and engages the helm once clear. */
/datum/stationtrauma_overmap/space/sail()
	var/datum/stationtrauma_overmap/space/owner = carrier_host()
	if((owner && (owner.preparing || owner.relocating || owner.jump_target)) || carrier_busy())
		return FALSE
	if(docked || ship_docking)
		if(approach_started || preparing || relocating || arrival_pending || !vessel.engines_running || engine_fraction() <= 0)
			return FALSE
		INVOKE_ASYNC(src, PROC_REF(depart))
		return TRUE
	if(!propulsion_available() || arrival_pending || relocating)
		return FALSE
	. = ..()
	if(.)
		rescue_bearing = null

/**
 * Cast off from the current berth or hull, then engage the helm.
 *
 * The hull leaves after a brief preparation, then completes the ascent or departure in flight space.
 * Losing thrust before the native move keeps it moored; afterwards it stops in space.
 *
 * Arguments:
 * * instant - Leave at once, for admin repositioning
 */
/datum/stationtrauma_overmap/space/proc/depart(instant = FALSE)
	if(ship_docking)
		if(!ship_docking.release(src, instant))
			return FALSE
		throttle = 50
		return sail()
	var/datum/stationtrauma_overmap_site/space/old_dock = docked
	var/datum/stationtrauma_overmap/space/owner = carrier_host()
	if(!old_dock || approach_started || !propulsion_available() || arrival_pending || relocating || (owner && (owner.preparing || owner.relocating || owner.jump_target)))
		return FALSE
	var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot
	if(istype(old_dock.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
		slot = old_dock.berth
	var/launching = old_dock.landing || slot?.hangar
	var/revision = control_revision
	if(!instant)
		var/duration = old_dock.landing ? ST_SPACE_DEPARTURE_DELAY + ST_PLANET_ASCENT_LENGTH : ST_SPACE_MOORING_TIME
		var/delay = ST_SPACE_DEPARTURE_DELAY
		if(length(slot?.active_berth?.gangways))
			delay -= ST_STANDARD_DOCK_RETRACTION_LEAD
		begin_approach(old_dock, duration, departing = TRUE)
		status = launching ? "Взлёт: [old_dock.name]" : "Расстыковка: [old_dock.name]"
		while(world.time - approach_started < delay || planet_ascent?.ground_jobs)
			sleep(1 SECONDS)
			if(QDELETED(src))
				return FALSE
			if(QDELETED(old_dock) || docked != old_dock || revision != control_revision || !propulsion_available())
				end_approach()
				stop(launching ? "Взлёт прерван" : "Расстыковка прервана")
				return FALSE
	// The manoeuvre lasts until the helm takes over, so the hull keeps moving through gangway retraction, relocation and seam teardown.
	var/obj/docking_port/stationary/stationtrauma_space_site/standard/standard_berth = slot?.active_berth
	var/has_gangways = length(standard_berth?.gangways)
	var/datum/callback/before_takeoff
	if(has_gangways)
		if(!vessel.check_dock(flight_berth, TRUE))
			end_approach()
			stop("Расстыковка прервана: орбитальная стоянка перекрыта")
			return FALSE
		preparing = TRUE
		var/retraction_failure = standard_berth.prepare_retraction(instant)
		if(QDELETED(src))
			return FALSE
		if(retraction_failure)
			preparing = FALSE
			end_approach()
			stop("Расстыковка прервана: [retraction_failure]")
			return FALSE
		var/ready_to_move = TRUE
		if(!instant)
			ready_to_move = departure_gangway_valid(old_dock, slot, standard_berth, revision) && vessel.check_dock(flight_berth, TRUE) && standard_berth.fold_for_departure()
			if(ready_to_move)
				sleep(1 SECONDS)
				if(QDELETED(src))
					return FALSE
		preparing = FALSE
		if(!ready_to_move || !departure_gangway_valid(old_dock, slot, standard_berth, revision))
			if(!QDELETED(standard_berth))
				standard_berth.cancel_retraction()
			end_approach()
			stop("Расстыковка прервана")
			return FALSE
	before_takeoff = CALLBACK(src, PROC_REF(commit_departure), old_dock, slot, has_gangways ? standard_berth : null, revision, instant)
	if((old_dock.landing || old_dock.physical_docking) && !relocate(flight_berth, before_takeoff))
		if(has_gangways && !QDELETED(standard_berth))
			standard_berth.cancel_retraction()
		end_approach()
		stop(status)
		return FALSE
	if(!old_dock.landing && !old_dock.physical_docking && !before_takeoff.Invoke())
		end_approach()
		stop("Расстыковка прервана")
		return FALSE
	vessel.on_departure()
	if(!QDELETED(slot) && slot.hangar)
		slot.show_hangar_glow()
	slot?.clear_berth()
	preparing = TRUE
	connection.disconnect_cooperatively(new /datum/stationtrauma_work_budget)
	if(QDELETED(src))
		return FALSE
	if(old_dock.docking_owner == src)
		old_dock.docking_owner = null
	docked = null
	update_parallax()
	var/datum/stationtrauma_overmap_site/space/selected = sites[selected_destination]
	var/left_selected_dock = selected == old_dock || (selected && (selected == old_dock.docking_target || selected == old_dock.pad_parent))
	var/orphaned_dock = old_dock.failed && !old_dock.host && sites[old_dock.id] != old_dock && !old_dock.docking_owner
	// Casting off must not become a new arrival order while the automatic flight opens the distance.
	if(left_selected_dock)
		selected_destination = null
		prepared_site = null
	var/ready = TRUE
	if(!instant)
		ready = departure_flight(revision)
		if(QDELETED(src))
			return FALSE
	clear_construction_site()
	if(orphaned_dock)
		qdel(old_dock)
	preparing = FALSE
	refresh_engine_audio()
	update_parallax()
	if(QDELETED(src))
		return FALSE
	if(!ready || revision != control_revision)
		end_approach()
		if(revision == control_revision)
			stop("Отлёт прерван: нет тяги")
		return FALSE
	throttle = 50
	. = sail()
	if(instant && .)
		status = launching ? "Взлёт завершён" : "Расстыковка завершена"
	end_approach()

/** Release the passages and jolt the hull only after native preflight accepts the move. */
/datum/stationtrauma_overmap/space/proc/commit_departure(datum/stationtrauma_overmap_site/space/site, obj/docking_port/stationary/stationtrauma_space_station/standard/slot, obj/docking_port/stationary/stationtrauma_space_site/standard/berth, revision, instant)
	if(QDELETED(site) || docked != site || revision != control_revision || !is_operational() || !vessel.engines_running || engine_fraction() <= 0)
		return FALSE
	if(berth && (!departure_gangway_valid(site, slot, berth, revision) || !berth.finish_retraction()))
		return FALSE
	if(!instant)
		play_departure_effects(site.landing)
	if(!QDELETED(slot) && slot.hangar)
		slot.play_hangar_shutters()
	return TRUE

/// Called after a successful departure from a berth.
/obj/docking_port/mobile/stationtrauma_space/proc/on_departure()
	return

/** The approach must still own the berth and have propulsion at each commit point. */
/datum/stationtrauma_overmap/space/proc/departure_gangway_valid(datum/stationtrauma_overmap_site/space/site, obj/docking_port/stationary/stationtrauma_space_station/standard/slot, obj/docking_port/stationary/stationtrauma_space_site/standard/berth, revision)
	if(QDELETED(site) || docked != site || site.docking_owner != src || site.berth != slot || QDELETED(slot) || slot.active_berth != berth || QDELETED(berth) || !length(berth.gangways))
		return FALSE
	return control_revision == revision && !QDELETED(vessel) && vessel.engines_running && engine_fraction() > 0

/** Stop the autopilot at its destination; manual flight remains unrestricted. */
/datum/stationtrauma_overmap/space/arrive(datum/stationtrauma_overmap_site/site)
	if(autopilot && can_arrive(site))
		stop("Точка назначения достигнута: [site_label(site)]")
		report_rescue_bearing(site)
	arrival_pending = FALSE

/** Resolve the berth for the selected object, keeping that object selected throughout docking. */
/datum/stationtrauma_overmap/space/proc/selected_docking_site()
	var/datum/stationtrauma_overmap_site/space/site = sites[selected_destination]
	if(istype(site, /datum/stationtrauma_overmap_site/space/docking_target))
		var/datum/stationtrauma_boarding_attempt/station/capture = boarding_attempt
		if(istype(capture) && capture.committing && capture.reserved_berth?.docking_target == site)
			return capture.reserved_berth
		return assigned_station_berth(site)
	if(site?.docking_owner == src)
		return site
	// A surveyed planet takes the pad the pilot chose on its chart, and only that one.
	var/datum/stationtrauma_overmap_site/space/planet/planet = site
	if(istype(planet))
		for(var/datum/stationtrauma_overmap_site/space/pad as anything in planet.pads)
			if(pad.docking_owner == src)
				return pad
		var/datum/stationtrauma_overmap_site/space/chosen = planet_pad_site(planet, LAZYACCESS(chosen_pads, planet.id))
		return chosen && pad_available(chosen) ? chosen : null
	var/datum/stationtrauma_overmap_site/space/pad = free_pad(site)
	if(pad)
		return pad
	// When a ruin's moorings are full, standard hulls wait for a berth on the ruin's level.
	if(!site?.landing && length(site?.pads) && min(vessel.width, vessel.height) <= ST_STANDARD_M_WIDTH \
		&& max(vessel.width, vessel.height) <= ST_STANDARD_M_HEIGHT && vessel.permits_docking(site.pads[1]))
		return null
	if(site?.landing && (site.docking_owner || site.berth?.get_docked()))
		return null
	return site

/** The pad this hull holds at a ruin or planet, else the first free pad it fits; null keeps the site's own berth or seam. */
/datum/stationtrauma_overmap/space/proc/free_pad(datum/stationtrauma_overmap_site/space/site)
	if(!length(site?.pads) || !vessel.permits_docking(site.pads[1]))
		return null
	for(var/datum/stationtrauma_overmap_site/space/pad as anything in site.pads)
		if(pad.docking_owner == src)
			return pad
	for(var/datum/stationtrauma_overmap_site/space/pad as anything in site.pads)
		if(pad.docking_owner || pad.failed)
			continue
		if(pad.awaits_map() || pad_available(pad))
			return pad
	return null

/** Revalidate the selected site, berth ownership, proximity and helm order revision. */
/datum/stationtrauma_overmap/space/proc/can_dock(datum/stationtrauma_overmap_site/space/site, revision)
	var/datum/stationtrauma_overmap_site/space/selected = sites[selected_destination]
	if(!selected || (site != selected && site?.docking_target != selected && site?.pad_parent != selected) || !carrier_arrival_ready(site) || carrier_busy())
		return FALSE
	if(site?.landing && (!vessel.engines_running || engine_fraction() <= 0))
		return FALSE
	// A planet is landed on only once this ship has surveyed and mapped it.
	var/datum/stationtrauma_overmap_site/space/planet/planet = site?.pad_parent || site
	if(istype(planet) && !surveyed(planet))
		return FALSE
	if(site?.host && sqrt((site.pos_x - pos_x) ** 2 + (site.pos_y - pos_y) ** 2) > ST_SPACE_DOCK_RANGE)
		return FALSE
	if(!is_operational() || ship_docking || !knows_site(site) || (QDELETED(site.berth) && !site.awaits_map()) || site.failed || !vessel.permits_docking(site) || site.shuttle_order || (site.docking_owner && site.docking_owner != src) || revision != control_revision || helm_engaged || distance_to(site) > ST_SPACE_DOCK_RANGE)
		return FALSE
	// Loaded berths are sized for the prototype hull; the approach revalidates them once they exist.
	if(site.awaits_map())
		return TRUE
	if(site.landing || site.physical_docking)
		if(istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
			var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
			return slot.accepts(vessel) && (!slot.active_berth || slot.active_berth.ship == vessel)
		var/compatibility = vessel.canDock(site.berth)
		return compatibility == SHUTTLE_CAN_DOCK || compatibility == SHUTTLE_ALREADY_DOCKED
	return TRUE

/**
 * Build inactive seams cooperatively and revalidate stop/selection before publishing them.
 *
 * Arguments:
 * * instant - Skip the approach at a physical berth.
 * * station_authorized - Trusted round-start placement or station-initiated delivery.
 */
/datum/stationtrauma_overmap/space/proc/dock(instant = FALSE, station_authorized = FALSE)
	var/datum/stationtrauma_overmap_site/space/site = selected_docking_site()
	if(preparing || docked || helm_engaged || speed > ST_NAV_STOPPED_SPEED || !can_dock(site, control_revision))
		return FALSE
	var/controlled = station_clearance_required(site)
	if(controlled && !station_authorized && !has_station_clearance(site))
		return FALSE
	if(!controlled || station_authorized)
		cancel_station_docking()
	// Reserve before native movement or seam construction can yield to another ship.
	site.docking_owner = src
	clear_encounters()
	var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot
	if(istype(site.berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
		slot = site.berth
	var/hangar = slot?.hangar
	stop(hangar ? "Посадка: [site_label(site)]" : "Стыковка: [site_label(site)]")
	var/revision = control_revision
	preparing = TRUE
	var/datum/stationtrauma_work_budget/budget = new
	var/list/diagnostic = list()
	var/ready = FALSE
	var/physical_docking = site.landing || site.physical_docking
	var/datum/stationtrauma_overmap_site/space/distress/casualty/rescue = site
	var/obj/docking_port/stationary/target_berth = site.berth
	var/datum/callback/before_takeoff
	if(controlled || hangar)
		before_takeoff = CALLBACK(src, PROC_REF(commit_physical_arrival), site, revision, controlled, station_authorized)
	var/obj/docking_port/stationary/stationtrauma_space_site/standard/standard_berth
	try
		if(slot)
			standard_berth = slot.prepare_berth(vessel, diagnostic)
			target_berth = standard_berth
		var/approached = (!slot || target_berth) && ((site.physical_docking && instant) || approach(site, revision))
		if(!slot && !QDELETED(site))
			target_berth = site.berth
			// The planet's clearing only becomes available once its first approach loads it.
			if(istype(target_berth, /obj/docking_port/stationary/stationtrauma_space_station/standard))
				slot = target_berth
				if(slot.active_berth?.ship == vessel)
					standard_berth = slot.active_berth
				else if(approached)
					standard_berth = slot.prepare_berth(vessel, diagnostic)
				target_berth = standard_berth
		if(!approached && standard_berth && !QDELETED(slot) && !slot.accepts(vessel))
			diagnostic["reason"] = "причал стал недоступен во время сближения"
		if(approached && target_berth)
			connection.direction = !physical_docking && site.ruin_id ? REVERSE_DIR(target_berth.dir) : WEST
			if(istype(rescue))
				connection.direction = rescue.passage_direction(rescue.rescue_turf(), get_turf(target_berth))
			if(physical_docking)
				ready = relocate(target_berth, before_takeoff)
				if(!ready)
					diagnostic["reason"] = standard_berth?.preflight_problem || "перемещение к месту стыковки не выполнено"
			else
				// Castaways can drift all the way to the last tile. Keep the borders of their shared rescue level traversable.
				var/link_borders = !istype(site, /datum/stationtrauma_overmap_site/space/distress)
				ready = connection.connect(target_berth, budget, FALSE, 1, 1) && connection.activate(budget, CALLBACK(src, PROC_REF(can_dock), site, revision), link_borders)
	catch(var/exception/failure)
		diagnostic["reason"] = "ошибка при выполнении манёвра"
		stack_trace("Space prototype docking failed: [failure]")
	if(QDELETED(src))
		return FALSE
	end_approach()
	// Native relocation has committed the hull; an engine stop cannot roll that movement back.
	ready = ready && (physical_docking ? vessel.get_docked() == target_berth : can_dock(site, revision))
	var/clearance_lost = controlled && !station_authorized && (QDELETED(site) || site.docking_owner != src)
	if(!ready)
		if(controlled)
			cancel_station_docking()
		if(standard_berth && slot?.active_berth == standard_berth)
			slot.clear_berth()
		connection.disconnect_cooperatively(budget)
		if(site.docking_owner == src)
			site.docking_owner = null
	preparing = FALSE
	if(!ready)
		if(revision == control_revision && !site.failed)
			if(clearance_lost)
				status = hangar ? "Посадка отменена: нет действующего разрешения" : "Стыковка отменена: нет действующего разрешения"
			else if(hangar)
				status = "Посадка в ангар отменена: площадка занята или перекрыта"
			else if(site.landing && slot && !standard_berth)
				status = "Посадка отменена: площадка перекрыта"
			else if(site.landing)
				status = "Посадка прервана"
			else if(slot)
				var/reason = diagnostic["reason"] || "сближение прервано"
				status = "Стыковка [slot.dock_class] отменена: [reason]"
			else if(istype(site, /datum/stationtrauma_overmap_site/space/nukeops_berth/eva))
				status = "Внешняя высадка отменена: площадка перекрыта или сближение прервано"
			else
				status = "Стыковка не выполнена: переход перекрыт"
		return FALSE
	docked = site
	if(site.host)
		carrier_heading_offset = WRAP(course - site.host.course, 0, 360)
		site.host.sync_carrier()
	visited_sites[site.id] = TRUE
	if(!QDELETED(site.docking_target))
		visited_sites[site.docking_target.id] = TRUE
	if(!QDELETED(site.pad_parent))
		visited_sites[site.pad_parent.id] = TRUE
	pos_x = site.pos_x
	pos_y = site.pos_y
	status = (site.landing || hangar) ? "Посадка: [site.name]" : "Стыковка: [site.name]"
	report_rescue_bearing(site)
	// the station hears which berth a hull has come to; ships set at their berths before the round are not news
	if(slot && is_station_level(slot.z) && SSticker.HasRoundStarted())
		minor_announce("Причал «[site.name]» — прибытие: [public_ship_label()].", "Диспетчерская станции")
	if(hangar)
		if(!QDELETED(slot))
			slot.show_hangar_glow(src)
	else
		if(standard_berth)
			var/deployed = standard_berth.deploy_gangways(diagnostic)
			if(deployed < length(standard_berth.routes))
				status = deployed ? "Корабль пришвартован, часть трапов не развёрнута" : "Корабль пришвартован, трапы не развёрнуты"
				var/reason = diagnostic["reason"]
				if(reason)
					status += " — [reason]"
		play_maneuver_audio(target_berth)
	refresh_engine_audio()
	update_parallax()
	return TRUE

/** Verify the approach after native preflight before consuming clearance and opening hangar shutters. */
/datum/stationtrauma_overmap/space/proc/commit_physical_arrival(datum/stationtrauma_overmap_site/space/site, revision, controlled, station_authorized)
	if(QDELETED(src) || QDELETED(site) || site.docking_owner != src || !can_dock(site, revision))
		return FALSE
	if(controlled && (!station_clearance_required(site) || (!station_authorized && !consume_station_clearance(site))))
		return FALSE
	var/obj/docking_port/stationary/stationtrauma_space_station/standard/slot = site.berth
	if(istype(slot) && slot.hangar)
		slot.play_hangar_shutters(vessel)
	return TRUE

/datum/stationtrauma_overmap/space/update_parallax()
	var/background = parallax_background()
	update_planet_hover()
	var/planet = parallax_planet() == /atom/movable/screen/parallax_layer/expedition_planet/station ? /atom/movable/screen/parallax_layer/expedition_planet/station : null
	var/moored = docked || (ship_docking && !helm_engaged)
	if(!moored && (approach_site?.landing || approach_site?.physical_docking))
		var/obj/docking_port/stationary/physical_berth = vessel.get_docked()
		moored = physical_berth && physical_berth != flight_berth
	// Spooling up does not move the hull; departure flight starts only after the physical release.
	var/moving = speed > ST_NAV_STOPPED_SPEED || (approach_started && !approach_departing) || (helm_engaged && (approach_departing || throttle > 0)) || jump_phase >= HYPERSPACE_LAUNCH
	var/direction = !moored && moving ? vessel.preferred_direction : NONE
	// Keep real drift independent of the camera effect shown during landings and jumps.
	parallax_direction = direction
	var/visual_direction = (jump_phase || planet_hover || planet_flight || planet_ascent) ? NONE : direction
	var/bluespace_stage = min(jump_phase, HYPERSPACE_LAUNCH)
	var/bluespace_heading = bluespace_stage ? vessel.preferred_direction : NONE
	var/motion_changed = visual_direction != published_parallax_direction
	if(!motion_changed && background == space_background && planet == space_planet && bluespace_stage == published_bluespace_stage \
		&& bluespace_heading == published_bluespace_heading)
		return
	space_background = background
	space_planet = planet
	published_parallax_direction = visual_direction
	published_bluespace_stage = bluespace_stage
	published_bluespace_heading = bluespace_heading
	for(var/area/ship_area as anything in vessel.shuttle_areas)
		ship_area.set_space_parallax_background(background, planet, bluespace_stage, bluespace_heading)
		if(motion_changed)
			ship_area.set_parallax_movedir(visual_direction)
	exterior?.set_space_parallax_background(background, planet, bluespace_stage, bluespace_heading)
	exterior?.set_parallax_movedir(NONE)
