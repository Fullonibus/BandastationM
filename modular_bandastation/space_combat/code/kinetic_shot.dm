/** Sector-side travel for a single ship weapon projectile. */
/datum/stationtrauma_kinetic_shot
	/// Round profile retained even if the firing mount is destroyed in flight.
	var/obj/projectile/bullet/stationtrauma_kinetic/projectile_type = /obj/projectile/bullet/stationtrauma_kinetic
	/// Sector at launch, also used to reject an invalidated departure.
	var/datum/weakref/sector_ref
	/// Firing hull or animal, excluded from collisions and able to track its own shot.
	var/datum/weakref/source_ref
	/// Crew attribution retained through the transfer between maps.
	var/datum/weakref/gunner_ref
	/// Weapon for physical hit attribution.
	var/datum/weakref/weapon_ref
	/// Unique marker number within the sector.
	var/number
	/// Virtual easting of the projectile.
	var/pos_x
	/// Virtual northing of the projectile.
	var/pos_y
	/// Normalized eastward direction of travel.
	var/direction_x
	/// Normalized northward direction of travel.
	var/direction_y
	/// Remaining sector distance, set from the mount’s range at launch.
	var/remaining
	/// Last integrated time. The final step may use less than the full tick.
	var/last_update
	/// Terminal plot echo outlives the simulation until the next UI update.
	var/finished_at

/datum/stationtrauma_kinetic_shot/Destroy()
	var/datum/stationtrauma_overmap_sector/space/sector = sector_ref?.resolve()
	if(sector)
		sector.kinetic_shots -= src
	sector_ref = source_ref = gunner_ref = weapon_ref = null
	return ..()

/datum/stationtrauma_overmap_sector/space
	/// Only rounds currently in the sector participate in tracking and collision.
	var/list/kinetic_shots = list()
	/// Monotonic identifier for projectile chart labels.
	var/next_kinetic_shot = 0
	/// Confirmed shell impacts available to the chart during its next refresh.
	var/list/kinetic_impacts = list()
	/// Gives each pulse its own identity, including rounds hitting in the same tick.
	var/next_kinetic_impact = 0

/datum/stationtrauma_overmap_sector/space/proc/prune_kinetic_impacts()
	var/expired = 0
	for(var/list/impact as anything in kinetic_impacts)
		if(world.time - impact["time"] < ST_KINETIC_IMPACT_MEMORY)
			break
		expired++
	if(expired)
		kinetic_impacts.Cut(1, expired + 1)

/datum/stationtrauma_overmap_sector/space/proc/record_kinetic_impact(datum/stationtrauma_overmap/space/ship, x, y, shielded = FALSE)
	prune_kinetic_impacts()
	next_kinetic_impact++
	kinetic_impacts += list(list(
		"id" = next_kinetic_impact,
		"time" = world.time,
		"ship" = ship ? WEAKREF(ship) : null,
		"shielded" = shielded,
		"x" = x,
		"y" = y,
		"offset_x" = ship ? x - ship.motion.pos_x : 0,
		"offset_y" = ship ? y - ship.motion.pos_y : 0,
	))

/** A vessel remains exposed during approach preparation and jump warmup. */
/datum/stationtrauma_overmap/space/proc/kinetic_exposed()
	return !QDELETED(vessel) && !QDELETED(sector) && !QDELETED(flight_berth) && sector.ships[vessel.shuttle_id] == src \
		&& !relocating && !docked && jump_phase < HYPERSPACE_LAUNCH && !connection?.active \
		&& vessel.z == flight_berth.z

/** Launch only while the firing hull is in free flight. */
/datum/stationtrauma_overmap/space/proc/kinetic_flight_ready()
	return kinetic_exposed() && !preparing && !ship_docking && !jump_target

/** Distance from the fired-on chart origin to the start of a shell's sector path. */
/datum/stationtrauma_overmap/space/proc/kinetic_launch_offset()
	return radius + 1

/** Consume the outgoing physical segment and start sector travel on its fixed firing line. */
/datum/stationtrauma_kinetic_shot/proc/enter_sector()
	var/datum/stationtrauma_overmap/space/source = source_ref?.resolve()
	var/datum/stationtrauma_overmap_sector/space/sector = sector_ref?.resolve()
	if(QDELETED(source) || QDELETED(sector) || source.sector != sector || !source.kinetic_flight_ready())
		return FALSE
	source.advance()
	if(source.sector != sector || !source.kinetic_flight_ready())
		return FALSE
	start_sector_travel(sector)
	source.queue_salvo_display()
	return TRUE

/** Start a round in sector space after its physical muzzle or natural emitter has released it. */
/datum/stationtrauma_kinetic_shot/proc/start_sector_travel(datum/stationtrauma_overmap_sector/space/sector, released_at = world.time)
	sector.next_kinetic_shot++
	number = sector.next_kinetic_shot
	sector.kinetic_shots += src
	last_update = released_at
	sector.wake_simulation()

/datum/stationtrauma_overmap_sector/space/has_spatial_activity()
	if(..() || length(kinetic_shots))
		return TRUE
	for(var/datum/stationtrauma_space_worm/worm as anything in space_worms)
		if(worm.health > 0)
			return TRUE
	return FALSE

/datum/stationtrauma_overmap_sector/space/needs_motion_segments()
	return length(kinetic_shots)

/// Hulls have committed their endpoints. Move fauna on the same clock before sweeping any shot.
/datum/stationtrauma_overmap_sector/space/step_kinetics(from_time, to_time, list/ship_starts)
	if(to_time <= from_time || (!length(kinetic_shots) && (!length(space_worms) || !length(ships))))
		return
	var/list/worm_starts
	if(length(kinetic_shots))
		worm_starts = list()
	for(var/datum/stationtrauma_space_worm/worm as anything in space_worms)
		if(worm.health <= 0)
			continue
		if(worm_starts)
			worm_starts[worm] = list(worm.pos_x, worm.pos_y)
		worm.advance_in_sector((to_time - from_time) / (1 SECONDS), to_time)
	if(!length(kinetic_shots))
		return
	var/list/impacts = list()
	for(var/datum/stationtrauma_kinetic_shot/shot as anything in kinetic_shots.Copy())
		shot.advance_in_sector(src, from_time, to_time, ship_starts, worm_starts, impacts)
	// All positions are published. Charge shared shields in contact-time order; equal times retain launch order.
	if(length(impacts) > 1)
		sortTim(impacts, GLOBAL_PROC_REF(cmp_numeric_asc), associative = TRUE)
	for(var/datum/callback/impact as anything in impacts)
		impact.InvokeAsync()

/** Swept point-circle collision in the hull's moving frame. */
/datum/stationtrauma_kinetic_shot/proc/contact_fraction(dx, dy, hull_x, hull_y, hull_dx, hull_dy, radius)
	return stationtrauma_circle_hit(pos_x, pos_y, dx - hull_dx, dy - hull_dy, hull_x, hull_y, radius)

/** Advance to the earliest terrain, fauna, installation or hull on the firing line. */
/datum/stationtrauma_kinetic_shot/proc/advance_in_sector(datum/stationtrauma_overmap_sector/space/sector, from_time, to_time, list/ship_starts, list/worm_starts, list/impacts)
	if(!isnull(finished_at))
		if(to_time >= finished_at + 1.2 SECONDS)
			qdel(src)
		return
	var/starts_at = max(last_update, from_time)
	if(to_time <= starts_at)
		return
	var/speed = initial(projectile_type.sector_speed)
	// Clamp in distance units so the last step consumes the exact remaining range.
	var/distance = min(remaining, speed * (to_time - starts_at) / (1 SECONDS))
	if(distance <= 0)
		finished_at = to_time
		return
	// Both the muzzle release and the end of the round's range can fall between the hull samples.
	var/start_fraction = (starts_at - from_time) / (to_time - from_time)
	var/travel_fraction = distance / speed * (1 SECONDS) / (to_time - from_time)
	var/dx = direction_x * distance
	var/dy = direction_y * distance
	var/list/terrain_hit = sector.trace_terrain(pos_x, pos_y, dx, dy, 0)
	var/fraction = terrain_hit?[2]

	var/datum/emitter = source_ref?.resolve()
	var/datum/stationtrauma_space_worm/worm_target
	for(var/datum/stationtrauma_space_worm/worm as anything in worm_starts)
		if(worm == emitter || worm.health <= 0)
			continue
		var/list/start = worm_starts[worm]
		var/worm_dx = worm.pos_x - start[1]
		var/worm_dy = worm.pos_y - start[2]
		var/contact = contact_fraction(dx, dy,
			start[1] + worm_dx * start_fraction, start[2] + worm_dy * start_fraction,
			worm_dx * travel_fraction, worm_dy * travel_fraction, worm.radius,
		)
		if(!isnull(contact) && (isnull(fraction) || contact < fraction))
			worm_target = worm
			fraction = contact

	var/datum/stationtrauma_overmap_site/space/docking_target/fixed_target
	var/datum/stationtrauma_overmap_site/space/fixed_berth
	var/datum/stationtrauma_overmap/space/target
	var/offset_x
	var/offset_y
	for(var/datum/stationtrauma_overmap_site/space/docking_target/site as anything in sector.fixed_combat_sites)
		// Resolve impacts at the charted position. The approach radius only gives the station's width across the shot.
		var/site_x = site.pos_x - pos_x
		var/site_y = site.pos_y - pos_y
		var/along = site_x * direction_x + site_y * direction_y
		if(along < 0 || along > distance || abs(site_x * direction_y - site_y * direction_x) > site.radius)
			continue
		var/contact = along / distance
		if(!isnull(fraction) && contact >= fraction)
			continue
		var/datum/stationtrauma_overmap_site/space/berth = site.combat_berth(sector)
		if(!berth)
			continue
		fixed_target = site
		fixed_berth = berth
		fraction = contact
		offset_x = pos_x + dx * fraction - site.pos_x
		offset_y = pos_y + dy * fraction - site.pos_y
	for(var/datum/stationtrauma_overmap/space/candidate as anything in ship_starts)
		if(QDELETED(candidate) || candidate == emitter || candidate.sector != sector || !candidate.kinetic_exposed())
			continue
		var/list/start = ship_starts[candidate]
		var/hull_dx = candidate.motion.pos_x - start[1]
		var/hull_dy = candidate.motion.pos_y - start[2]
		var/hull_x = start[1] + hull_dx * start_fraction
		var/hull_y = start[2] + hull_dy * start_fraction
		hull_dx *= travel_fraction
		hull_dy *= travel_fraction
		var/contact = contact_fraction(dx, dy, hull_x, hull_y, hull_dx, hull_dy, candidate.radius)
		if(isnull(contact) || (!isnull(fraction) && contact >= fraction))
			continue
		target = candidate
		fraction = contact
		offset_x = pos_x - hull_x + (dx - hull_dx) * contact
		offset_y = pos_y - hull_y + (dy - hull_dy) * contact

	if(isnull(fraction) && distance < remaining)
		pos_x += dx
		pos_y += dy
		remaining -= distance
		last_update = to_time
		return
	pos_x += dx * (isnull(fraction) ? 1 : fraction)
	pos_y += dy * (isnull(fraction) ? 1 : fraction)
	finished_at = to_time
	if(!isnull(fraction))
		var/datum/callback/impact = CALLBACK(src, PROC_REF(apply_impact), sector, target, fixed_target, fixed_berth, worm_target, offset_x, offset_y)
		impacts[impact] = starts_at + fraction * distance / speed * (1 SECONDS)

/// Deliver the resolved contact after all rounds have published their positions for this interval.
/datum/stationtrauma_kinetic_shot/proc/apply_impact(datum/stationtrauma_overmap_sector/space/sector, datum/stationtrauma_overmap/space/target, datum/stationtrauma_overmap_site/space/docking_target/fixed_target, datum/stationtrauma_overmap_site/space/fixed_berth, datum/stationtrauma_space_worm/worm_target, offset_x, offset_y)
	if(QDELETED(sector))
		return
	if(target)
		if(QDELETED(target) || QDELETED(target.vessel))
			return
		var/obj/machinery/stationtrauma_ship_shield/shield = target.vessel.combat_shield_ref?.resolve()
		var/impact = initial(projectile_type.shield_impact)
		var/absorbed = shield?.absorb(impact) || 0
		if(absorbed)
			sector.record_kinetic_impact(target, target.motion.pos_x + offset_x, target.motion.pos_y + offset_y, shielded = TRUE)
		var/strength = 1 - absorbed / impact
		if(strength > 0)
			project_into_hull(target, offset_x, offset_y, strength)
	else if(fixed_target)
		if(!QDELETED(fixed_target) && !QDELETED(fixed_berth) && !QDELETED(fixed_berth.berth))
			project_into_site(fixed_target, fixed_berth, offset_x, offset_y)
	else
		worm_target?.take_damage(initial(projectile_type.damage))
		sector.record_kinetic_impact(null, pos_x, pos_y)

/** Map the point and angle of approach into the target map, keeping the lateral offset. */
/datum/stationtrauma_kinetic_shot/proc/project_into_hull(datum/stationtrauma_overmap/space/target, offset_x, offset_y, strength)
	var/obj/docking_port/mobile/stationtrauma_space/hull = target.vessel
	var/rotation = target.motion.course - dir2angle(hull.preferred_direction)
	var/flight_angle = delta_to_angle(direction_x, direction_y) - rotation
	var/list/corners = hull.return_coords()
	var/list/bounds = list(
		min(corners[1], corners[3]), min(corners[2], corners[4]), hull.z,
		max(corners[1], corners[3]), max(corners[2], corners[4]), hull.z,
	)
	var/turf/entry = deck_entry(bounds, flight_angle, offset_x, offset_y, target.radius)
	if(!isspaceturf(entry) || entry.is_transition_turf() || hull.shuttle_areas[get_area(entry)])
		return
	var/obj/projectile/bullet/stationtrauma_kinetic/round = new projectile_type(entry)
	round.target_hull_ref = WEAKREF(hull)
	fire_incoming(round, flight_angle, strength, ceil(target.radius * 2 + 8), offset_x, offset_y)

/// Map the signed distance from the centre line of the sector hitbox to the same fraction of the deck's projected width.
/datum/stationtrauma_kinetic_shot/proc/deck_entry(list/bounds, flight_angle, offset_x, offset_y, radius)
	var/half_x = (bounds[MAP_MAXX] - bounds[MAP_MINX]) / 2
	var/half_y = (bounds[MAP_MAXY] - bounds[MAP_MINY]) / 2
	var/local_dx = sin(flight_angle)
	var/local_dy = cos(flight_angle)
	var/fraction = clamp((offset_x * direction_y - offset_y * direction_x) / radius, -1, 1)
	var/lateral = fraction * (abs(local_dy) * half_x + abs(local_dx) * half_y)
	var/x = bounds[MAP_MINX] + half_x + local_dy * lateral
	var/y = bounds[MAP_MINY] + half_y - local_dx * lateral
	var/back = INFINITY
	if(local_dx)
		var/edge_x = local_dx > 0 ? max(TRANSITIONEDGE + 2, bounds[MAP_MINX] - 2) : min(world.maxx - TRANSITIONEDGE - 1, bounds[MAP_MAXX] + 2)
		back = (x - edge_x) / local_dx
	if(local_dy)
		var/edge_y = local_dy > 0 ? max(TRANSITIONEDGE + 2, bounds[MAP_MINY] - 2) : min(world.maxy - TRANSITIONEDGE - 1, bounds[MAP_MAXY] + 2)
		back = min(back, (y - edge_y) / local_dy)
	return locate(round(x - local_dx * back, 1), round(y - local_dy * back, 1), bounds[MAP_MINZ])

/// Both native maps receive the same projectile, damage profile and firing attribution.
/datum/stationtrauma_kinetic_shot/proc/fire_incoming(obj/projectile/bullet/stationtrauma_kinetic/round, flight_angle, strength, distance, offset_x = 0, offset_y = 0)
	round.contact_offset_x = offset_x
	round.contact_offset_y = offset_y
	round.impact_strength *= strength
	round.damage *= strength
	round.range = round.maximum_range = distance
	round.firer = gunner_ref?.resolve()
	round.fired_from = weapon_ref?.resolve()
	round.fire(WRAP(flight_angle, 0, 360))

/** Only the firing hull and nearby observers receive a mark on their plot. */
/datum/stationtrauma_overmap/space/proc/kinetic_echo_data()
	. = list()
	var/datum/stationtrauma_overmap_sector/space/here = sector
	for(var/datum/stationtrauma_kinetic_shot/shot as anything in here?.kinetic_shots)
		if(shot.source_ref?.resolve() != src && (shot.pos_x - motion.pos_x) ** 2 + (shot.pos_y - motion.pos_y) ** 2 > (sensor_range / 2) ** 2)
			continue
		. += list(list(
			"id" = shot.number,
			"x" = shot.pos_x, "y" = shot.pos_y,
			"heading" = delta_to_angle(shot.direction_x, shot.direction_y),
			"color" = initial(shot.projectile_type.plot_color),
			"finished" = !isnull(shot.finished_at),
		))

/** Report ship impacts on existing chart marks, without revealing live target coordinates. */
/datum/stationtrauma_overmap/space/proc/kinetic_impact_data()
	. = list()
	var/datum/stationtrauma_overmap_sector/space/here = sector
	if(QDELETED(here))
		return
	here.prune_kinetic_impacts()
	for(var/list/impact as anything in here.kinetic_impacts)
		var/kind = impact["shielded"] ? "shield" : "ship"
		var/datum/weakref/ship_ref = impact["ship"]
		var/datum/stationtrauma_overmap/space/target = ship_ref?.resolve()
		if(target == src)
			. += list(list("id" = impact["id"], "kind" = kind, "contact" = null, "offset_x" = impact["offset_x"], "offset_y" = impact["offset_y"]))
			continue
		if((impact["x"] - motion.pos_x) ** 2 + (impact["y"] - motion.pos_y) ** 2 > (sensor_range / 2) ** 2)
			continue
		if(!ship_ref)
			. += list(list("id" = impact["id"], "kind" = "terrain", "x" = impact["x"], "y" = impact["y"]))
			continue
		if(QDELETED(target) || target.sector != here || QDELETED(target.vessel))
			continue
		var/list/observation = ship_observations[target.vessel.shuttle_id]
		if(has_contact_observation(target.vessel.shuttle_id, observation))
			. += list(list("id" = impact["id"], "kind" = kind, "contact" = observation["id"], "offset_x" = impact["offset_x"], "offset_y" = impact["offset_y"]))

/** A physical segment of a naval round. */
/obj/projectile/bullet/stationtrauma_kinetic
	name = "кинетический снаряд"
	icon = 'modular_bandastation/space_combat/icons/patrol_tracers.dmi'
	icon_state = "light"
	damage = 55
	speed = ST_AUTOCANNON_LOCAL_SPEED
	sharpness = NONE
	/// Owned by the outgoing projectile until a successful departure.
	var/datum/stationtrauma_kinetic_shot/outgoing_shot
	/// Limits incoming damage to the hull selected by the sector collision.
	var/datum/weakref/target_hull_ref
	/// Fixed installation and sector notified on the first physical hit.
	var/datum/weakref/target_site_ref
	var/datum/weakref/target_sector_ref
	/// Sector contact relative to the target centre, reported upon physical impact.
	var/contact_offset_x = 0
	var/contact_offset_y = 0
	/// One pulse for the first physical contact of this incoming round.
	var/recorded_impact = FALSE
	/// Amount of field charge needed to intercept a complete shell.
	var/shield_impact = ST_SHIP_SHIELD_KINETIC_IMPACT
	/// Wall damage after passing through a depleted shield.
	var/impact_strength = 1
	/// Sector units per second, including after transfer from the physical map.
	var/sector_speed = ST_AUTOCANNON_SPEED
	/// Optional track color on the fire-control plot.
	var/plot_color

/obj/projectile/bullet/stationtrauma_kinetic/heavy
	name = "тяжёлый кинетический снаряд"
	icon_state = "heavy"
	damage = 165
	shield_impact = 3 * ST_SHIP_SHIELD_KINETIC_IMPACT
	impact_strength = 3

/obj/projectile/bullet/stationtrauma_kinetic/Initialize(mapload)
	. = ..()
	add_overlay(emissive_appearance(icon, icon_state, src))

/obj/projectile/bullet/stationtrauma_kinetic/Destroy()
	QDEL_NULL(outgoing_shot)
	target_hull_ref = target_site_ref = target_sector_ref = null
	return ..()

/obj/projectile/bullet/stationtrauma_kinetic/Move(atom/newloc, direction, glide_size_override = 0, update_dir = TRUE)
	var/turf/next = newloc
	if(istype(next) && (next.is_transition_turf() || next.x == 1 || next.x == world.maxx || next.y == 1 || next.y == world.maxy))
		if(outgoing_shot && isspaceturf(next) && next.z == z && outgoing_shot.enter_sector())
			outgoing_shot = null
		qdel(src)
		return FALSE
	return ..()

/obj/projectile/bullet/stationtrauma_kinetic/can_hit_target(atom/target, direct_target, ignore_loc, cross_failed)
	if(target_hull_ref)
		var/obj/docking_port/mobile/stationtrauma_space/hull = target_hull_ref.resolve()
		var/turf/point = get_turf(target)
		if(QDELETED(hull) || !hull.get_navigation()?.kinetic_exposed() || !point || !hull.is_in_shuttle_bounds(point) || !hull.shuttle_areas[get_area(point)])
			return FALSE
	return ..()

/obj/projectile/bullet/stationtrauma_kinetic/on_hit(atom/target, blocked = 0, pierce_hit)
	if(target_site_ref && !recorded_impact)
		var/datum/stationtrauma_overmap_site/space/docking_target/site = target_site_ref.resolve()
		var/datum/stationtrauma_overmap_sector/space/here = target_sector_ref?.resolve()
		if(site && here?.sites[site.id] == site)
			recorded_impact = TRUE
			here.record_kinetic_impact(null, site.pos_x + contact_offset_x, site.pos_y + contact_offset_y)
	if(target_hull_ref && !recorded_impact)
		var/obj/docking_port/mobile/stationtrauma_space/hull = target_hull_ref.resolve()
		var/datum/stationtrauma_overmap/space/ship = hull?.get_navigation()
		if(!QDELETED(ship?.sector))
			recorded_impact = TRUE
			var/datum/stationtrauma_overmap_sector/space/here = ship.sector
			here.record_kinetic_impact(ship, ship.motion.pos_x + contact_offset_x, ship.motion.pos_y + contact_offset_y)
	if(blocked < 100 && iswallturf(target) && !isindestructiblewall(target))
		damage_wall(target)
	return ..()

/// Apply the portion of the hull hit that made it through the target's shield.
/obj/projectile/bullet/stationtrauma_kinetic/proc/damage_wall(turf/closed/wall/wall)
	wall.AddComponent(/datum/component/torn_wall, null, impact_strength)
