/// Powered operation and engineering deck of the scenario shuttle.
/area/shuttle/stationtrauma_space/droid_relay
	name = "Шаттл реле: рабочая палуба"
	requires_power = TRUE

/// The shuttle's bridge is powered by its own APC.
/area/shuttle/stationtrauma_space/droid_relay/bridge
	name = "Шаттл реле: рубка"

/// The engine mounts are open to space and move with the ship.
/area/shuttle/stationtrauma_space/droid_relay/exterior
	name = "Шаттл реле: наружная обшивка"
	requires_power = FALSE
	vacuum_by_design = TRUE

/// The only hull of this type is the round's admin-loaded relay shuttle.
/obj/docking_port/mobile/stationtrauma_space/droid_relay
	name = "НТ «Дозор»"
	shuttle_id = "overmap_droid_relay"
	area_type = /area/shuttle/stationtrauma_space/droid_relay
	ship_class = ST_SHIP_SMALL

/// Transponder registration for the scenario shuttle.
/obj/item/circuitboard/computer/stationtrauma_transponder/nt/droid_relay
	callsign = "Дозор"

/// Keep the map template alive until the hull and its relay have been published together.
/datum/map_template/stationtrauma_space/ship/droid_relay
	name = "НТ «Дозор»"
	mappath = '_maps/map_files/overmap_ships/droid_relay.dmm'

/// The scenario verb creates one relay. A catalog load of the same map already satisfies this limit.
/datum/controller/subsystem/overmap/proc/load_droid_relay(client/administrator, datum/stationtrauma_overmap_sector/space/home/sector)
	return run_ship_load(CALLBACK(src, PROC_REF(create_droid_relay), administrator, sector))

/datum/controller/subsystem/overmap/proc/create_droid_relay(client/administrator, datum/stationtrauma_overmap_sector/space/home/sector)
	PRIVATE_PROC(TRUE)
	if(!check_rights_for(administrator, R_ADMIN) || QDELETED(sector) || get_sector(sector.id) != sector || !are_sectors_ready())
		return null
	if(locate(/obj/docking_port/mobile/stationtrauma_space/droid_relay) in SSshuttle.mobile_docking_ports)
		return null
	var/list/result = list()
	var/map_path = "[/datum/map_template/stationtrauma_space/ship/droid_relay::mappath]"
	var/datum/callback/validate = CALLBACK(src, PROC_REF(validate_droid_relay), administrator, sector, result)
	if(load_new_ship(map_path, attach_to_sector = TRUE, validate_ship = validate))
		return result[1]

/// Verify the original administrator, sector and mapped equipment at the end of preparation.
/datum/controller/subsystem/overmap/proc/validate_droid_relay(client/administrator, datum/stationtrauma_overmap_sector/space/home/sector, list/result, obj/docking_port/mobile/stationtrauma_space/droid_relay/vessel)
	PRIVATE_PROC(TRUE)
	if(!istype(vessel) || QDELETED(vessel) || QDELETED(sector) || !sector.ready || get_sector(vessel.overmap_sector) != sector || !check_rights_for(administrator, R_ADMIN))
		return FALSE
	for(var/obj/docking_port/mobile/stationtrauma_space/droid_relay/other in SSshuttle.mobile_docking_ports)
		if(other != vessel && !QDELETED(other))
			return FALSE
	for(var/area/ship_area as anything in vessel.shuttle_areas)
		for(var/obj/machinery/overmap_droid_relay/relay in ship_area)
			if(!QDELETED(relay) && vessel.is_in_shuttle_bounds(relay))
				relay.connect_peripherals()
				result += relay
				return check_rights_for(administrator, R_ADMIN)
	return FALSE

ADMIN_VERB(load_droid_relay_shuttle, R_ADMIN, "Реле дроидов — загрузить шаттл", "Разместить отдельный шаттл реле дроидов в домашнем секторе овермапы.", ADMIN_CATEGORY_EVENTS)
	if(!check_rights_for(user, R_ADMIN))
		return
	var/datum/stationtrauma_overmap_sector/space/home/sector = SSovermap.get_sector("epsilon_eridani")
	if(!SSovermap.are_sectors_ready() || QDELETED(sector))
		to_chat(user, span_warning("Шаттлу нужен готовый сектор овермапы. На этой карте можно разместить реле отдельно и занять его через контекстное меню."), confidential = TRUE)
		return
	if(locate(/obj/docking_port/mobile/stationtrauma_space/droid_relay) in SSshuttle.mobile_docking_ports)
		to_chat(user, span_warning("Шаттл реле уже загружен."), confidential = TRUE)
		return
	if(SSovermap.is_loading_ship())
		to_chat(user, span_warning("Другой корабль уже загружается."), confidential = TRUE)
		return
	var/obj/machinery/overmap_droid_relay/relay = SSovermap.load_droid_relay(user, sector)
	if(!check_rights_for(user, R_ADMIN))
		return
	if(QDELETED(relay))
		to_chat(user, span_warning("Не удалось загрузить шаттл реле дроидов."), confidential = TRUE)
		return
	log_admin("[key_name(user)] loaded the droid relay shuttle at [AREACOORD(relay)].")
	message_admins("[key_name_admin(user)] загрузил шаттл реле дроидов [ADMIN_VERBOSEJMP(relay)].")

ADMIN_VERB_ONLY_CONTEXT_MENU(claim_droid_relay, R_ADMIN, "Реле дроидов — занять", /obj/machinery/overmap_droid_relay)
	VERB_ARG_TYPED(target, VERB_ARG_TYPE_OBJ, VERB_ARG_SOURCE_WORLD, /obj/machinery/overmap_droid_relay)
	if(!check_rights_for(user, R_ADMIN))
		return
	if(!istype(target) || QDELETED(target) || !isturf(target.loc))
		to_chat(user, span_warning("Выбранное реле недоступно."), confidential = TRUE)
		return
	if(!isobserver(user.mob))
		to_chat(user, span_warning("Чтобы занять реле, перейдите в наблюдатели."), confidential = TRUE)
		return
	if(!target.claim(user))
		to_chat(user, span_warning("Не удалось занять реле. Оно занято или недоступно."), confidential = TRUE)
		return
	to_chat(user, span_notice("Вы заняли реле дроидов."), confidential = TRUE)
