/** Mapped expedition area: Pocket Rocket. */
/area/shuttle/overmap_ship/pocketrocket
	name = "Pocket Rocket"
	// Every compartment has an APC; the plasma heaters draw real ship power.
	requires_power = TRUE

/** Mapped expedition area: Pocket Rocket: рубка. */
/area/shuttle/overmap_ship/pocketrocket/bridge
	name = "Pocket Rocket: рубка"

/** Mapped expedition area: Pocket Rocket: грузовой отсек. */
/area/shuttle/overmap_ship/pocketrocket/cargo
	name = "Pocket Rocket: грузовой отсек"

/** Mapped expedition area: Pocket Rocket: жилой отсек. */
/area/shuttle/overmap_ship/pocketrocket/crew
	name = "Pocket Rocket: жилой отсек"

/** Mapped expedition area: Pocket Rocket: камбуз. */
/area/shuttle/overmap_ship/pocketrocket/crew/canteen
	name = "Pocket Rocket: камбуз"

/** Mapped expedition area: Pocket Rocket: технический отсек. */
/area/shuttle/overmap_ship/pocketrocket/maintenance/central
	name = "Pocket Rocket: технический отсек"

/** Transponder preset pocketrocket; identity remains on the removable board. */
/obj/item/circuitboard/computer/overmap_transponder/pocketrocket
	registration_faction = "Независимые"
	callsign = "Pocket Rocket"

/** Transponder preset pocketrocket; identity remains on the removable board. */
/obj/machinery/computer/overmap_transponder/pocketrocket
	circuit = /obj/item/circuitboard/computer/overmap_transponder/pocketrocket
