/** Vessel-local encounter state. */
/datum/stationtrauma_overmap/space
	/// Sector encounter regions borrowed while this ship is registered.
	var/list/zones = list()
	/// Encounter region to next permitted effect time in world.time.
	var/list/zone_timers = list()
	/// Crew-local set of detected encounter regions.
	var/list/charted_zones = list()
	/// Starlight alpha the hull's compartments are lit with in the corona; 0 outside it
	var/solar_glow = 0
	/// Owned in-flight meteors cancelled before physical relocation.
	var/list/live_meteors = list()
	/// Easting used as the start of the next swept encounter check.
	var/encounter_x = 0
	/// Northing used as the start of the next swept encounter check.
	var/encounter_y = 0
	/// Baseline passive detection reach in virtual sector units.
	var/sensor_range = 600
	/// Current crew-facing navigation hazard status.
	var/encounter_status = "Маршрут свободен"
	/// Sensor noise from 0 to 1 the crew sees on the chart.
	var/interference = 0

/** Spawn on the usual orbital band, or inside the working sensors of a selected ship. */
/datum/stationtrauma_overmap_sector/space/proc/spawn_space_worm(datum/stationtrauma_overmap/space/ship)
	if(ship)
		if(QDELETED(ship) || ship.sector != src || !ship.radar_online() || ships[ship.vessel.shuttle_id] != ship)
			return null
		var/active_available = ship.observer.radar_can_emit() && ship.observer.radar_active_fraction() >= ST_RADAR_MIN_ACTIVE_POWER
		var/reach = active_available ? ship.sensor_range : ship.passive_radar_range() / 2
		var/clearance = ship.radius + /datum/stationtrauma_space_worm::radius
		if(clearance >= reach)
			return null
		var/distance = clearance + (reach - clearance) * rand(50, 75) / 100
		var/bearing = rand(0, 359)
		return new /datum/stationtrauma_space_worm(src, ship.motion.pos_x + sin(bearing) * distance, ship.motion.pos_y + cos(bearing) * distance)
	var/list/point = random_position(700, 1400, 180, reserve = FALSE)
	return new /datum/stationtrauma_space_worm(src, point[1], point[2])

/** Create round-local encounter regions and persistent obstacles at random points of the system. */
/datum/stationtrauma_overmap_sector/space/proc/build_encounters()
	zones += new /datum/stationtrauma_overmap_zone("Корона звезды", "corona", 0, 0, ST_STAR_CORONA_RADIUS)
	zones += new /datum/stationtrauma_overmap_zone("Астероидный пояс / обломки", "asteroids", belt_x, belt_y, 360)
	for(var/index in 1 to rand(3, 5))
		var/list/point = random_position(500, 1900, 450)
		// A central full-speed crossing must outlast the warning instead of making every storm harmless.
		var/datum/stationtrauma_overmap_zone/stream = new("Метеорный поток", "meteors", point[1], point[2], rand(260, 340))
		stream.direction = pick(45, 90, 135, 225, 270, 315)
		zones += stream
	for(var/index in 1 to rand(1, 2))
		var/list/point = random_position(500, 1900, 400)
		zones += new /datum/stationtrauma_overmap_zone("Плотная туманность", "nebula", point[1], point[2], rand(200, 280))
	for(var/list/offset as anything in list(list(0, 200), list(-180, 60), list(-170, -130), list(50, -190), list(210, -50), list(150, 150)))
		var/cx = belt_x + offset[1] + rand(-15, 15)
		var/cy = belt_y + offset[2] + rand(-15, 15)
		contacts += new /datum/stationtrauma_overmap_terrain/asteroid(cx - 4, cy, cx + 4, cy)

/** Leaving the region cancels future emissions; already launched objects retain their bounded flight. */
/datum/stationtrauma_overmap/space/proc/process_encounters()
	if(docked || ship_docking || relocating || preparing)
		clear_encounters()
		return
	sensor_range = 600
	interference = 0
	encounter_status = "Маршрут свободен"
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		var/inside = zone.crosses(encounter_x, encounter_y, motion.pos_x, motion.pos_y)
		if(!inside)
			zone_timers -= zone
			if(zone.kind == "corona")
				set_solar_glow(0)
			continue
		encounter_status = zone.name
		if(zone.kind == "nebula")
			sensor_range = 180
			continue
		if(zone.kind == "corona")
			solar_heat(zone)
			continue
		if(isnull(zone_timers[zone]))
			zone_timers[zone] = world.time + 8 SECONDS
			navigation_notice("[zone.name]. Ожидаются обломки через восемь секунд.")
			for(var/mob/crew as anything in GLOB.player_list)
				if(vessel.is_in_shuttle_bounds(crew))
					SEND_SOUND(crew, sound('sound/machines/warning-buzzer.ogg'))
		if(world.time >= zone_timers[zone])
			var/is_stream = zone.kind == "meteors"
			// a hull crawling through the belt rarely meets a rock; at full speed (5 units/s) every pass throws one
			if(is_stream || prob(clamp(20 + motion.speed * 16, 20, 100)))
				launch_debris(is_stream || prob(10), is_stream ? zone.direction : motion.course)
			var/interval = is_stream ? rand(35, 70) : rand(60, 110) / clamp(1 + motion.speed / 5, 1, 3)
			zone_timers[zone] = world.time + interval SECONDS
		encounter_status = "[zone.name]: опасность столкновения с обломками"
	encounter_x = motion.pos_x
	encounter_y = motion.pos_y
	update_exterior_contacts()

/** Notify the crew. Optional shipboard alarms play in the vessel's own compartments. */
/datum/stationtrauma_overmap/space/proc/navigation_notice(message, alarm_sound)
	for(var/mob/crew as anything in GLOB.player_list)
		if(!vessel.is_in_shuttle_bounds(crew))
			continue
		to_chat(crew, span_warning("Навигация: [message]"))
		if(alarm_sound && vessel.shuttle_areas[get_area(crew)])
			crew.playsound_local(get_turf(crew), alarm_sound, 60, pressure_affected = FALSE, use_reverb = FALSE)

/** Both regions and close terrain are charted, without exposing undiscovered salvage. */
/datum/stationtrauma_overmap/space/proc/encounter_data()
	var/list/chart = list()
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		// The corona is plain to see around the star.
		if(!charted_zones[zone] && zone.kind != "corona")
			continue
		chart += list(list("name" = zone.name, "kind" = zone.kind, "x" = zone.pos_x, "y" = zone.pos_y, "radius" = zone.radius, "direction" = zone.direction))
	return chart

/** Serialize nearby blocking terrain within the active sensor range. */
/datum/stationtrauma_overmap/space/proc/terrain_data()
	var/list/chart = list()
	for(var/datum/stationtrauma_overmap_terrain/terrain as anything in contacts)
		var/list/point = terrain.nearest(motion.pos_x, motion.pos_y)
		if(terrain.blocking && (point[1] - motion.pos_x) ** 2 + (point[2] - motion.pos_y) ** 2 <= sensor_range ** 2)
			chart += list(list("x" = terrain.pos_x, "y" = terrain.pos_y, "end_x" = terrain.end_x, "end_y" = terrain.end_y))
	return chart

/** Cancel objects before a native relocation or safe docking, retaining chart and salvage state. */
/datum/stationtrauma_overmap/space/proc/clear_encounters(list/departing_contacts = contacts)
	clear_worm_projections()
	for(var/obj/effect/meteor/meteor as anything in live_meteors)
		UnregisterSignal(meteor, COMSIG_QDELETING)
	QDEL_LIST(live_meteors)
	for(var/datum/stationtrauma_overmap_terrain/asteroid/rock in departing_contacts)
		rock.hide(src)
	zone_timers.Cut()
	set_solar_glow(0)
	encounter_x = motion.pos_x
	encounter_y = motion.pos_y
	sensor_range = 600
	interference = 0
	encounter_status = "Маршрут свободен"

/**
 * Starlight scorches the sun-facing plating, heats the air aboard and drowns the sensors, all growing towards the star.
 * The plating takes the native weldable wall tearing, so three scorches on one plate open a breach.
 */
/datum/stationtrauma_overmap/space/proc/solar_heat(datum/stationtrauma_overmap_zone/corona)
	var/dx = corona.pos_x - motion.pos_x
	var/dy = corona.pos_y - motion.pos_y
	var/heat = clamp(1 - sqrt(dx ** 2 + dy ** 2) / corona.radius, 0, 1)
	// the light floods in long before the heat bites: blinding at a third of the way in
	set_solar_glow(min(255, round(255 * heat * 3, 15)))
	interference = max(interference, heat)
	sensor_range = min(sensor_range, round(600 * (1 - 0.6 * heat)))
	encounter_status = "[corona.name]: перегрев корпуса"
	if(isnull(zone_timers[corona]))
		zone_timers[corona] = world.time + ST_STAR_HEAT_INTERVAL
		navigation_notice("[corona.name]. Перегрев корпуса и помехи сенсоров, уходите от звезды.")
		return
	if(world.time < zone_timers[corona] || heat <= 0)
		return
	zone_timers[corona] = world.time + ST_STAR_HEAT_INTERVAL
	var/limit = T20C + 400 * heat
	for(var/turf/open/tile in vessel.return_turfs())
		if(isspaceturf(tile) || !vessel.shuttle_areas[get_area(tile)])
			continue
		var/datum/gas_mixture/air = tile.air
		if(!air || air.temperature >= limit)
			continue
		air.temperature = min(limit, air.temperature + 20 * heat)
		tile.air_update_turf(FALSE, FALSE)
	if(!prob(50 * heat))
		return
	// Starlight falls on the whole sun-facing side, so the scorched plate wanders along it.
	var/spread = rand(-35, 35)
	var/atom/plate = stationtrauma_navigation_hull_target(vessel, motion.course, 1, dx * cos(spread) - dy * sin(spread), dx * sin(spread) + dy * cos(spread), vessel.preferred_direction)
	if(iswallturf(plate))
		plate.AddComponent(/datum/component/torn_wall)
	else if(isobj(plate))
		var/obj/barrier = plate
		barrier.take_damage(40, BURN, FIRE)
	if(plate)
		stationtrauma_ship_jolt(get_turf(plate), "ОБШИВКА ПЛАВИТСЯ ОТ ЖАРА ЗВЕЗДЫ!", heat > 0.6, FALSE, SFX_HULL_CREAKING)

/** Release a deleted meteor from the encounter-owned set. */
/datum/stationtrauma_overmap/space/proc/forget_meteor(datum/source)
	SIGNAL_HANDLER
	live_meteors -= source

/** Native movement, projectile interception and turf damage; six objects maximum per ship. */
/datum/stationtrauma_overmap/space/proc/launch_debris(dangerous, bearing)
	if(docked || relocating || preparing || length(live_meteors) >= 6)
		return null
	var/list/bounds = vessel.return_coords()
	var/cx = round((bounds[1] + bounds[3]) / 2)
	var/cy = round((bounds[2] + bounds[4]) / 2)
	var/rotation = bearing - motion.course + dir2angle(vessel.preferred_direction)
	var/dx = sin(rotation)
	var/dy = cos(rotation)
	var/reach = max(vessel.width, vessel.height) / 2 + 10
	// Aim across the narrow side of the hull and a little beyond, so most fragments strike it but some pass by.
	var/spread = round(min(vessel.width, vessel.height) / 3)
	var/offset = rand(-spread, spread)
	var/turf/start = locate(cx + round(dx * reach - dy * offset), cy + round(dy * reach + dx * offset), vessel.z)
	var/turf/goal = locate(cx - round(dx * reach + dy * offset), cy - round(dy * reach - dx * offset), vessel.z)
	if(!isspaceturf(start) || !goal)
		return null
	var/meteor_type = dangerous ? /obj/effect/meteor/stationtrauma : /obj/effect/meteor/sand/stationtrauma
	var/obj/effect/meteor/meteor = new meteor_type(start, goal)
	if(QDELETED(meteor))
		return null
	live_meteors += meteor
	RegisterSignal(meteor, COMSIG_QDELETING, PROC_REF(forget_meteor))
	return meteor

/** Single-hit damaging asteroid fragment emitted by sector encounters. */
/obj/effect/meteor/stationtrauma
	name = "обломок астероида"
	hits = 1
	// tears straight through the plating: a breach to patch
	hitpwr = EXPLODE_DEVASTATE
	// Long enough to cross the widest hull from its launch point; it dies on the first hit anyway.
	lifetime = 5 SECONDS
	dropamt = 1

/** Single-hit small debris used for lower-intensity sector encounters. */
/obj/effect/meteor/sand/stationtrauma
	name = "мелкий космический обломок"
	hits = 1
	lifetime = 5 SECONDS

/// Floods the hull's compartments with starlight of [alpha], or gives them back their own light at 0
/datum/stationtrauma_overmap/space/proc/set_solar_glow(alpha)
	if(alpha == solar_glow || QDELETED(vessel))
		return
	solar_glow = alpha
	for(var/area/ship_area as anything in vessel.shuttle_areas)
		if(alpha)
			ship_area.set_base_lighting("#fff2cf", alpha)
		else
			ship_area.set_base_lighting(initial(ship_area.base_lighting_color), initial(ship_area.base_lighting_alpha))

/// Courses keep out of the star's corona; a hull already inside may still head outwards
/datum/stationtrauma_overmap/space/path_clear(ax, ay, bx, by)
	. = ..()
	if(!.)
		return
	for(var/datum/stationtrauma_overmap_zone/zone as anything in zones)
		if(zone.kind != "corona")
			continue
		var/reach = zone.radius + radius
		var/start = sqrt((ax - zone.pos_x) ** 2 + (ay - zone.pos_y) ** 2)
		var/finish = sqrt((bx - zone.pos_x) ** 2 + (by - zone.pos_y) ** 2)
		if(start < reach && finish > start)
			continue
		// nearest point of the leg to the star
		var/dx = bx - ax
		var/dy = by - ay
		var/along = (dx || dy) ? clamp(((zone.pos_x - ax) * dx + (zone.pos_y - ay) * dy) / (dx ** 2 + dy ** 2), 0, 1) : 0
		if(sqrt((ax + dx * along - zone.pos_x) ** 2 + (ay + dy * along - zone.pos_y) ** 2) < reach)
			return FALSE

// The fragment bursts on the space tile before the plating it rams, outside the hull: the jolt goes to the hull it struck.
/obj/effect/meteor/stationtrauma/Bump(atom/struck)
	stationtrauma_ship_jolt(get_turf(struck), "МЕТЕОРИТ ПРОБИЛ ОБШИВКУ!", TRUE)
	return ..()

/obj/effect/meteor/sand/stationtrauma/Bump(atom/struck)
	stationtrauma_ship_jolt(get_turf(struck), "УДАР ОБЛОМКА ПО КОРПУСУ!", FALSE)
	return ..()

/**
 * A hit on a hull at [impact], felt at once all over the ship: the deck shakes to [impact_sound], the crew reads [message],
 * and with [knockdown] everyone standing and unbuckled goes off their feet. A [heavy] hit shakes harder and floors longer.
 */
/proc/stationtrauma_ship_jolt(turf/impact, message, heavy, knockdown = TRUE, impact_sound = 'sound/effects/meteorimpact.ogg')
	var/obj/docking_port/mobile/ship = impact && SSshuttle.get_containing_shuttle(impact)
	if(!ship)
		return
	for(var/mob/living/crew in GLOB.player_list)
		if(!ship.is_in_shuttle_bounds(crew))
			continue
		shake_camera(crew, heavy ? 2 SECONDS : 1 SECONDS, heavy ? 4 : 2)
		crew.playsound_local(get_turf(crew), impact_sound, heavy ? 100 : 75, TRUE, pressure_affected = FALSE)
		to_chat(crew, span_userdanger(message))
		if(knockdown && !crew.buckled && crew.body_position == STANDING_UP)
			crew.Knockdown(heavy ? 2 SECONDS : 1 SECONDS)
