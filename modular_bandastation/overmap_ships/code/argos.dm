/** Powered compartments of the independent M-class Argos. */
/area/shuttle/overmap_ship/argos
	name = "Argos"
	requires_power = TRUE

/** Argos command bridge. */
/area/shuttle/overmap_ship/argos/bridge
	name = "Argos: рубка"

/** Argos private cabin and office. */
/area/shuttle/overmap_ship/argos/cabin
	name = "Argos: каюта"

/** Argos medical compartment. */
/area/shuttle/overmap_ship/argos/medbay
	name = "Argos: медотсек"

/** Argos security compartment and isolation cell. */
/area/shuttle/overmap_ship/argos/security
	name = "Argos: изолятор"

/** Argos passenger lounge and bar. */
/area/shuttle/overmap_ship/argos/crew
	name = "Argos: салон"

/** Argos EVA equipment compartment. */
/area/shuttle/overmap_ship/argos/eva
	name = "Argos: EVA"

/** Argos central passage and boarding access. */
/area/shuttle/overmap_ship/argos/hallway
	name = "Argos: коридор"

/** Argos generators, storage and bluespace drive. */
/area/shuttle/overmap_ship/argos/engineering/power
	name = "Argos: энергоотсек"

/** Argos finite air supply and waste collection equipment. */
/area/shuttle/overmap_ship/argos/engineering/life_support
	name = "Argos: жизнеобеспечение"

/** Exterior hull trim and nozzles belong to the ship without being sealed compartments. */
/area/shuttle/overmap_ship/argos/exterior
	name = "Argos: наружная обшивка"
	monitored_compartment = FALSE
	requires_power = FALSE
	vacuum_by_design = TRUE

/** Argos's uprated bluespace drive fits a standard single-tile engine mount. */
/obj/machinery/power/shuttle_engine/propulsion/argos
	name = "усиленный блюспейс-двигатель «Аргоса»"
	desc = "Корабельный двигатель с удвоенной тягой."
	engine_power = 2
	circuit = /obj/item/circuitboard/machine/engine/propulsion/argos

/** Rebuilds the uprated engine when its original board is installed in a new frame. */
/obj/item/circuitboard/machine/engine/propulsion/argos
	name = /obj/machinery/power/shuttle_engine/propulsion/argos::name
	build_path = /obj/machinery/power/shuttle_engine/propulsion/argos

/** Argos helm board preserves the restricted console preset through rebuilding. */
/obj/item/circuitboard/computer/overmap_navigation/argos
	build_path = /obj/machinery/computer/overmap_navigation/argos

/** Argos helm uses the onboard power grid and Central Command crew access. */
/obj/machinery/computer/overmap_navigation/argos
	circuit = /obj/item/circuitboard/computer/overmap_navigation/argos
	req_access = list(ACCESS_CENT_GENERAL)
	use_power = IDLE_POWER_USE

/** Apply the helm's crew access after the standard machinery interaction checks. */
/obj/machinery/computer/overmap_navigation/argos/can_interact(mob/user)
	return ..() && allowed(user)

/** Argos jump terminal board preserves the restricted console preset through rebuilding. */
/obj/item/circuitboard/computer/overmap_bluespace/argos
	build_path = /obj/machinery/computer/overmap_bluespace/argos

/** Argos jump terminal uses the onboard power grid and Central Command crew access. */
/obj/machinery/computer/overmap_bluespace/argos
	circuit = /obj/item/circuitboard/computer/overmap_bluespace/argos
	req_access = list(ACCESS_CENT_GENERAL)
	use_power = IDLE_POWER_USE

/** Apply crew access to jump selection and its post-input revalidation. */
/obj/machinery/computer/overmap_bluespace/argos/can_interact(mob/user)
	return ..() && allowed(user)

/** Argos registration stays on its removable NT board. */
/obj/item/circuitboard/computer/overmap_transponder/nt/argos
	build_path = /obj/machinery/computer/overmap_transponder/argos
	callsign = "Argos"

/** Argos transponder preset retains its NT identity and Central Command crew access. */
/obj/machinery/computer/overmap_transponder/argos
	circuit = /obj/item/circuitboard/computer/overmap_transponder/nt/argos
	req_access = list(ACCESS_CENT_GENERAL)

/** Apply crew access before transmitter controls can be changed. */
/obj/machinery/computer/overmap_transponder/argos/can_interact(mob/user)
	return ..() && allowed(user)
