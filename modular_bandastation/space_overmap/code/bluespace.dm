/datum/stationtrauma_overmap/space
	/// Stoppable completion timer for the current bluespace jump.
	var/jump_timer
	/// Destination sector ID while a bluespace jump is pending.
	var/jump_target
	/// Native hyperspace effect phase, or NONE outside a jump.
	var/jump_phase = NONE
	/// Owned stoppable timers for intermediate hyperspace effects.
	var/list/jump_effect_timers = list()

/** Only charted links between resident sectors can be used; a physical dock must first be released. */
/datum/stationtrauma_overmap/space/proc/can_jump(id)
	if(quiet_phase)
		return FALSE
	if(!istext(id))
		return FALSE
	var/datum/stationtrauma_overmap_sector/space/origin = sector
	var/datum/stationtrauma_overmap_sector/space/target = SSstationtrauma_space_voyage.sectors[id]
	return istype(origin) && !QDELETED(target) && target != origin && origin.ready && target.ready \
		&& SSstationtrauma_space_voyage.sectors[origin.id] == origin && (id in origin.jump_routes) \
		&& is_operational() && origin.ships[vessel.shuttle_id] == src && !target.ships[vessel.shuttle_id] \
		&& !preparing && !relocating && !docked && !ship_docking && !connection.active && carrier_transfer_ready(target) \
		&& !QDELETED(flight_berth) && vessel.z == flight_berth.z && jump_drive()

/** Serialize charted resident sectors available from the current jump network node. */
/datum/stationtrauma_overmap/space/proc/jump_data()
	var/list/routes = list()
	var/datum/stationtrauma_overmap_sector/space/current = sector
	for(var/id in current?.jump_routes)
		var/datum/stationtrauma_overmap_sector/space/target = SSstationtrauma_space_voyage.sectors[id]
		if(!QDELETED(target) && target.ready)
			routes += list(list("id" = id, "name" = target.name, "available" = jump_ready(id)))
	return routes

/** Reserve a valid inter-sector jump and start its stoppable hyperspace effect sequence. */
/datum/stationtrauma_overmap/space/proc/request_jump(id)
	if(!jump_ready(id))
		return FALSE
	command_course(ordered_course)
	braking = FALSE
	arrival_pending = FALSE
	status = "Зарядка блюспейс-привода"
	preparing = TRUE
	jump_target = id
	set_jump_phase(HYPERSPACE_WARMUP, id, control_revision)
	for(var/datum/stationtrauma_overmap/space/member as anything in carrier_tree())
		sector.purge_sensor_traces(member.vessel.shuttle_id, member)
	start_bluespace_ambience()
	jump_effect_timers += addtimer(CALLBACK(src, PROC_REF(set_jump_phase), HYPERSPACE_LAUNCH, id, control_revision), ST_SPACE_JUMP_WARMUP, TIMER_STOPPABLE)
	jump_effect_timers += addtimer(CALLBACK(src, PROC_REF(set_jump_phase), HYPERSPACE_END, id, control_revision), ST_SPACE_JUMP_TIME - HYPERSPACE_END_TIME, TIMER_STOPPABLE)
	jump_timer = addtimer(CALLBACK(src, PROC_REF(finish_jump), id, control_revision), ST_SPACE_JUMP_TIME, TIMER_STOPPABLE)
	return TRUE

/** Reuse native shuttle audio, ripples and acceleration feedback on the current hull only. */
/datum/stationtrauma_overmap/space/proc/set_jump_phase(phase, id, revision)
	if(jump_target != id || revision != control_revision || !is_operational())
		return FALSE
	jump_phase = phase
	vessel.remove_ripples()
	if(phase != HYPERSPACE_LAUNCH)
		vessel.create_ripples(flight_berth, phase == HYPERSPACE_WARMUP ? ST_SPACE_JUMP_WARMUP : HYPERSPACE_END_TIME)
	vessel.hyperspace_sound(phase, vessel.shuttle_areas)
	if(phase != HYPERSPACE_WARMUP)
		for(var/mob/crew as anything in SSmobs.clients_by_zlevel[vessel.z])
			if(vessel.is_in_shuttle_bounds(crew))
				shake_camera(crew, 1 SECONDS, 1)
	update_parallax()
	sync_carrier()
	return TRUE

/**
 * The bluespace ambience plays once, to its end, for everyone aboard from the drive's start. It goes out as admin music does:
 * streamed as it is, in stereo, with no position aboard and none of the station's acoustics.
 */
/datum/stationtrauma_overmap/space/proc/start_bluespace_ambience()
	var/sound/ambience = new
	ambience.file = 'modular_bandastation/space_overmap/sound/bluespace_ambience.ogg'
	ambience.status = SOUND_STREAM
	ambience.repeat = FALSE
	for(var/mob/crew as anything in SSmobs.clients_by_zlevel[vessel.z])
		if(!vessel.is_in_shuttle_bounds(crew))
			continue
		var/preference = crew.client?.prefs.read_preference(/datum/preference/numeric/volume/sound_ambience_volume)
		if(!preference)
			continue
		ambience.volume = 40 * preference / 100
		SEND_SOUND(crew, ambience)

/** Cancel owned jump timers and restore the current hull visual state. */
/datum/stationtrauma_overmap/space/proc/cancel_jump()
	if(jump_timer)
		deltimer(jump_timer)
		jump_timer = null
	for(var/timer in jump_effect_timers)
		deltimer(timer)
	jump_effect_timers.Cut()
	if(jump_phase)
		if(jump_phase == HYPERSPACE_LAUNCH && is_operational())
			vessel.hyperspace_sound(HYPERSPACE_END, vessel.shuttle_areas)
		vessel?.remove_ripples()
		jump_phase = NONE
	if(jump_target)
		jump_target = null
		preparing = FALSE
	if(is_operational())
		update_parallax()

/** No yield between registry removal and arrival: peers can never see the hull in both sectors. */
/datum/stationtrauma_overmap/space/proc/finish_jump(id, revision)
	if(jump_target != id)
		return FALSE
	jump_timer = null
	preparing = FALSE
	if(control_revision != revision || !can_jump(id))
		stop("Блюспейс-прыжок отменён")
		return FALSE
	cancel_jump()
	var/datum/stationtrauma_overmap_sector/space/target = SSstationtrauma_space_voyage.sectors[id]
	var/list/arrival = target.arrival_point(sector)
	clear_encounters()
	if(!transfer_carrier_sector(target))
		stop("Блюспейс-прыжок не выполнен")
		return FALSE
	var/obj/machinery/stationtrauma_bluespace_drive/drive = jump_drive()
	drive?.spend_charge()
	selected_destination = null
	prepared_site = null
	pos_x = encounter_x = arrival ? arrival[1] : target.entry_x
	pos_y = encounter_y = arrival ? arrival[2] : target.entry_y
	trip_distance = travelled = 0
	stop("Блюспейс-переход завершён: [target.name]")
	sync_carrier()
	for(var/datum/stationtrauma_overmap/space/member as anything in carrier_tree())
		for(var/obj/machinery/console as anything in member.vessel.overmap_consoles)
			console.update_static_data_for_all_viewers()
	navigation_notice("Прибытие в систему: [target.name].")
	return TRUE

/** Powered, charged bluespace drive aboard the hull, or null. */
/datum/stationtrauma_overmap/space/proc/jump_drive()
	var/obj/machinery/stationtrauma_bluespace_drive/drive = vessel.bluespace_drive?.resolve()
	if(QDELETED(drive) || !drive.charges || (drive.machine_stat & (NOPOWER|BROKEN)) || !vessel.is_in_shuttle_bounds(drive))
		return null
	return drive

/**
 * Folds space around the hull for inter-system jumps; each bluespace anomaly core fed into it charges a fixed number of jumps.
 * The jump itself is ordered from the bluespace terminal and spends a charge only on arrival.
 */
/obj/machinery/stationtrauma_bluespace_drive
	name = "блюспейс-привод"
	desc = "Складывает пространство вокруг корпуса для межсистемного перехода. Заряжается ядром блюспейс-аномалии."
	icon = 'icons/obj/machines/teleporter.dmi'
	icon_state = "controller"
	density = TRUE
	anchored = TRUE
	idle_power_usage = BASE_MACHINE_IDLE_CONSUMPTION * 5
	circuit = /obj/item/circuitboard/machine/stationtrauma_bluespace_drive
	/// Jumps left before the drive needs another core; lost with the machine.
	var/charges = 0

/obj/item/circuitboard/machine/stationtrauma_bluespace_drive
	name = "блюспейс-привод"
	greyscale_colors = CIRCUIT_COLOR_SCIENCE
	build_path = /obj/machinery/stationtrauma_bluespace_drive
	req_components = list(
		/obj/item/stack/ore/bluespace_crystal = 1,
		/datum/stock_part/capacitor = 2,
	)

/datum/design/board/stationtrauma_bluespace_drive
	name = "Плата блюспейс-привода"
	desc = "Плата межсистемного привода корабля."
	build_path = /obj/item/circuitboard/machine/stationtrauma_bluespace_drive
	build_type = IMPRINTER
	category = list(
		RND_CATEGORY_MACHINE + RND_SUBCATEGORY_MACHINE_ENGINEERING
	)
	departmental_flags = DEPARTMENT_BITFLAG_CARGO | DEPARTMENT_BITFLAG_SCIENCE | DEPARTMENT_BITFLAG_ENGINEERING

/obj/machinery/stationtrauma_bluespace_drive/screwdriver_act(mob/living/user, obj/item/tool)
	return default_deconstruction_screwdriver(user, tool)

/obj/machinery/stationtrauma_bluespace_drive/crowbar_act(mob/living/user, obj/item/tool)
	return default_deconstruction_crowbar(user, tool)

/obj/machinery/stationtrauma_bluespace_drive/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/stationtrauma_bluespace_drive/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/ship = port
	if(istype(ship) && ship.is_in_shuttle_bounds(src))
		ship.bluespace_drive = WEAKREF(src)

/obj/machinery/stationtrauma_bluespace_drive/update_icon_state()
	icon_state = charges && !(machine_stat & (NOPOWER|BROKEN)) ? "controller-p" : "controller"
	return ..()

/obj/machinery/stationtrauma_bluespace_drive/examine(mob/user)
	. = ..()
	. += span_notice("Запас переходов: [charges] из [ST_BLUESPACE_DRIVE_CAPACITY]. Одно ядро блюспейс-аномалии даёт [ST_BLUESPACE_CORE_JUMPS].")

/obj/machinery/stationtrauma_bluespace_drive/item_interaction(mob/living/user, obj/item/tool, list/modifiers)
	if(!istype(tool, /obj/item/assembly/signaler/anomaly/bluespace))
		return NONE
	if(charges + ST_BLUESPACE_CORE_JUMPS > ST_BLUESPACE_DRIVE_CAPACITY)
		balloon_alert(user, "привод заряжен")
		return ITEM_INTERACT_BLOCKING
	if(!user.temporarilyRemoveItemFromInventory(tool))
		return ITEM_INTERACT_BLOCKING
	qdel(tool)
	charges += ST_BLUESPACE_CORE_JUMPS
	update_appearance(UPDATE_ICON_STATE)
	playsound(src, 'sound/effects/phasein.ogg', 50, TRUE)
	balloon_alert(user, "ядро загружено")
	return ITEM_INTERACT_SUCCESS

/** Spend one jump of charge after a completed jump. */
/obj/machinery/stationtrauma_bluespace_drive/proc/spend_charge()
	charges = max(0, charges - 1)
	update_appearance(UPDATE_ICON_STATE)

/// How far the current jump has got, 0-1, or null outside one
/datum/stationtrauma_overmap/space/proc/jump_progress()
	var/left = jump_timer ? timeleft(jump_timer) : null
	return isnull(left) ? null : clamp(1 - left / ST_SPACE_JUMP_TIME, 0, 1)
