/*
 * raven.dmm: adapted from local _maps/shuttles/emergency/emergency_raven.dmm, /tg/ contributors, CC BY-SA 3.0.
 */
/** Mapped ship area: Raven; each compartment has its own labelled mapper icon and runs on the ship's own grid. */
/area/shuttle/overmap_ship/raven
	name = "Raven"
	icon = 'modular_bandastation/overmap_ships/icons/raven_areas.dmi'
	icon_state = "hallway"
	requires_power = TRUE

/area/shuttle/overmap_ship/raven/bridge
	name = "Raven: мостик"
	icon_state = "bridge"

/area/shuttle/overmap_ship/raven/brig
	name = "Raven: изолятор"
	icon_state = "brig"

/area/shuttle/overmap_ship/raven/medbay
	name = "Raven: медотсек"
	icon_state = "medbay"

/area/shuttle/overmap_ship/raven/hallway
	name = "Raven: центральный коридор"
	icon_state = "hallway"

/area/shuttle/overmap_ship/raven/airlock_port_fore
	name = "Raven: левый носовой шлюз"
	icon_state = "airlock_port_fore"

/area/shuttle/overmap_ship/raven/airlock_starboard_fore
	name = "Raven: правый носовой шлюз"
	icon_state = "airlock_starboard_fore"

/area/shuttle/overmap_ship/raven/airlock_port_aft
	name = "Raven: левый кормовой шлюз"
	icon_state = "airlock_port_aft"

/area/shuttle/overmap_ship/raven/airlock_starboard_aft
	name = "Raven: правый кормовой шлюз"
	icon_state = "airlock_starboard_aft"

/area/shuttle/overmap_ship/raven/power
	name = "Raven: энергоузел"
	icon_state = "power"

/area/shuttle/overmap_ship/raven/storage
	name = "Raven: кладовая"
	icon_state = "storage"

/area/shuttle/overmap_ship/raven/fuel
	name = "Raven: топливный отсек"
	icon_state = "fuel"

/area/shuttle/overmap_ship/raven/engine_control
	name = "Raven: пост двигателя"
	icon_state = "engine_control"

/// Shielded fusion core room; it holds no APC, so the core's own equipment runs unmetered.
/area/shuttle/overmap_ship/raven/combustion
	name = "Raven: реакторный отсек"
	icon_state = "combustion"
	sound_environment = SOUND_AREA_SMALL_ENCLOSED
	requires_power = FALSE

/area/shuttle/overmap_ship/raven/life_support
	name = "Raven: жизнеобеспечение"
	icon_state = "life_support"

/area/shuttle/overmap_ship/raven/engineering
	name = "Raven: машинный отсек"
	icon_state = "engineering"

/// Open engine bay with the receivers and nozzles; it takes the exhaust and purge, so it holds no APC.
/area/shuttle/overmap_ship/raven/engines
	name = "Raven: двигатели"
	icon_state = "engines"
	vacuum_by_design = TRUE
	fire_by_design = TRUE
	requires_power = FALSE

/** Transponder preset raven; identity remains on the removable board. */
/obj/item/circuitboard/computer/overmap_transponder/nt/raven
	callsign = "Raven"

/** Transponder preset raven; identity remains on the removable board. */
/obj/machinery/computer/overmap_transponder/raven
	circuit = /obj/item/circuitboard/computer/overmap_transponder/nt/raven
