/*
 * Bubble: adapted from the CeladonSS13/Shiptest ship map, Celadon, Shiptest, Whitesands and TG contributors,
 * https://github.com/CeladonSS13/Shiptest/blob/4214796c7289b74779f10dd25df2d695c264aa8f/_maps/_mod_celadon/shuttles/independent/independent_bubble.dmm
 * Layout: CC BY-SA 3.0. Rooms are kept; Shiptest machinery, items and inhabitants use local TG types.
 */
/** Mapped ship area: Bubble. */
/area/shuttle/overmap_ship/bubble
	name = "Bubble"

/** Mapped ship area: Bubble: рубка. */
/area/shuttle/overmap_ship/bubble/bridge
	name = "Bubble: рубка"

/** Mapped ship area: Bubble: грузовой отсек. */
/area/shuttle/overmap_ship/bubble/cargo
	name = "Bubble: грузовой отсек"

/** Mapped ship area: Bubble: каюты. */
/area/shuttle/overmap_ship/bubble/crew/dorm
	name = "Bubble: каюты"

/** Mapped ship area: Bubble: инженерный отсек. */
/area/shuttle/overmap_ship/bubble/engineering
	name = "Bubble: инженерный отсек"

/** Mapped ship area: Bubble: наружный шлюз. */
/area/shuttle/overmap_ship/bubble/external
	name = "Bubble: наружный шлюз"

/** Mapped ship area: Bubble: коридор. */
/area/shuttle/overmap_ship/bubble/hallway/central
	name = "Bubble: коридор"

/** Mapped ship area: Bubble: кормовой техотсек. */
/area/shuttle/overmap_ship/bubble/maintenance/aft
	name = "Bubble: кормовой техотсек"

/** Mapped ship area: Bubble: левый техотсек. */
/area/shuttle/overmap_ship/bubble/maintenance/port
	name = "Bubble: левый техотсек"

/** Mapped ship area: Bubble: правый техотсек. */
/area/shuttle/overmap_ship/bubble/maintenance/starboard
	name = "Bubble: правый техотсек"

/** Mapped ship area: Bubble: лаборатория. */
/area/shuttle/overmap_ship/bubble/science
	name = "Bubble: лаборатория"

/** Transponder preset bubble; identity remains on the removable board. */
/obj/item/circuitboard/computer/overmap_transponder/bubble
	registration_faction = "Независимые"
	callsign = "Bubble"

/** Transponder preset bubble; identity remains on the removable board. */
/obj/machinery/computer/overmap_transponder/bubble
	circuit = /obj/item/circuitboard/computer/overmap_transponder/bubble
