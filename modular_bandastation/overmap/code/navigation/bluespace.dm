/datum/overmap/navigation/space
	/// Only the initiating helm can cancel this operation. Guests read it through their actual moorings.
	var/datum/overmap/operation/jump/jump

/// One intersector manoeuvre retains the exact order, fleet and destination that began its warmup.
/datum/overmap/operation/jump
	var/datum/overmap/navigation/space/leader
	var/datum/overmap/sector/space/origin
	var/datum/overmap/sector/space/target
	var/revision
	var/list/members
	var/phase = NONE
	var/completion_timer
	var/list/effect_timers = list()
	var/finishing = FALSE

/datum/overmap/operation/jump/New(datum/overmap/navigation/space/initiator, datum/overmap/sector/space/destination)
	leader = initiator
	origin = initiator.sector
	target = destination
	revision = initiator.control_revision
	members = initiator.carrier_tree()
	RegisterSignal(origin, COMSIG_QDELETING, PROC_REF(on_dependency_deleted))
	RegisterSignal(target, COMSIG_QDELETING, PROC_REF(on_dependency_deleted))
	for(var/datum/overmap/navigation/space/member as anything in members)
		if(member != leader)
			RegisterSignal(member, COMSIG_QDELETING, PROC_REF(on_dependency_deleted))

/datum/overmap/operation/jump/proc/on_dependency_deleted(datum/source)
	SIGNAL_HANDLER
	if(!QDELETED(leader) && leader.jump == src)
		leader.stop("Блюспейс-прыжок отменён")
	else
		qdel(src)

/datum/overmap/operation/jump/Destroy()
	if(completion_timer)
		deltimer(completion_timer)
		completion_timer = null
	for(var/timer in effect_timers)
		deltimer(timer)
	effect_timers.Cut()
	UnregisterSignal(origin, COMSIG_QDELETING)
	UnregisterSignal(target, COMSIG_QDELETING)
	for(var/datum/overmap/navigation/space/member as anything in members)
		if(member != leader)
			UnregisterSignal(member, COMSIG_QDELETING)
	if(leader.jump == src)
		leader.jump = null
		leader.preparing = FALSE
		if(phase)
			if(phase == HYPERSPACE_LAUNCH && leader.is_operational())
				leader.vessel.hyperspace_sound(HYPERSPACE_END, leader.vessel.shuttle_areas)
			leader.vessel?.remove_ripples()
		if(leader.is_operational())
			leader.update_parallax()
			leader.sync_carrier()
	phase = NONE
	leader = null
	origin = target = null
	members = null
	return ..()

/** Only charted links between resident sectors can be used; a physical dock must first be released. */
/datum/overmap/navigation/space/proc/can_jump(id, completing = FALSE, list/assembly, list/moving_sites)
	if(quiet_running.phase)
		return FALSE
	if(!istext(id))
		return FALSE
	var/datum/overmap/sector/space/origin = sector
	var/datum/overmap/sector/space/target = SSovermap.get_sector(id)
	return istype(origin) && !QDELETED(target) && target != origin && origin.ready && target.ready \
		&& SSovermap.get_sector(origin.id) == origin && (id in origin.jump_routes) \
		&& is_operational() && (completing ? preparing && jump?.target == target : !preparing && !jump) \
		&& !relocating && !docked && !ship_docking && !berth_operation && !connection.active && !carrier_busy() \
		&& SSovermap.can_transfer_ships(origin, target, assembly || carrier_tree(), moving_sites) \
		&& !QDELETED(flight_berth) && vessel.z == flight_berth.z && jump_drive()

/** Serialize charted resident sectors available from the current jump network node. */
/datum/overmap/navigation/space/proc/jump_data()
	var/list/routes = list()
	var/datum/overmap/sector/space/current = sector
	for(var/id in current?.jump_routes)
		var/datum/overmap/sector/space/target = SSovermap.get_sector(id)
		if(!QDELETED(target) && target.ready)
			routes += list(list("id" = id, "name" = target.name, "available" = jump_ready(id)))
	return routes

/** Reserve a valid inter-sector jump and start its stoppable hyperspace effect sequence. */
/datum/overmap/navigation/space/proc/request_jump(id)
	advance()
	if(!jump_ready(id))
		return FALSE
	command_course(requested_heading)
	braking = FALSE
	arrival_pending = FALSE
	preparing = TRUE
	jump = new(src, SSovermap.get_sector(id))
	if(jump.begin())
		return TRUE
	cancel_jump()
	return FALSE

/datum/overmap/operation/jump/proc/begin()
	if(!set_phase(HYPERSPACE_WARMUP))
		return FALSE
	for(var/datum/overmap/navigation/space/member as anything in members)
		origin.purge_sensor_traces(member.vessel.shuttle_id, member)
	leader.start_bluespace_ambience()
	effect_timers += addtimer(CALLBACK(src, PROC_REF(set_phase), HYPERSPACE_LAUNCH), OVERMAP_SPACE_JUMP_WARMUP, TIMER_STOPPABLE)
	effect_timers += addtimer(CALLBACK(src, PROC_REF(set_phase), HYPERSPACE_END), OVERMAP_SPACE_JUMP_TIME - HYPERSPACE_END_TIME, TIMER_STOPPABLE)
	completion_timer = addtimer(CALLBACK(src, PROC_REF(finish)), OVERMAP_SPACE_JUMP_TIME, TIMER_STOPPABLE)
	return TRUE

/** Reuse native shuttle audio, ripples and acceleration feedback on the current hull only. */
/datum/overmap/operation/jump/proc/set_phase(next_phase)
	if(QDELETED(src) || QDELETED(leader) || leader.jump != src || revision != leader.control_revision || !leader.is_operational() || next_phase <= phase)
		return FALSE
	phase = next_phase
	switch(phase)
		if(HYPERSPACE_WARMUP)
			leader.status = "Зарядка блюспейс-привода"
		if(HYPERSPACE_LAUNCH)
			leader.status = "Полёт в блюспейсе"
		if(HYPERSPACE_END)
			leader.status = "Выход из блюспейса"
	var/obj/docking_port/mobile/overmap_ship/vessel = leader.vessel
	vessel.remove_ripples()
	if(phase != HYPERSPACE_LAUNCH)
		vessel.create_ripples(leader.flight_berth, phase == HYPERSPACE_WARMUP ? OVERMAP_SPACE_JUMP_WARMUP : HYPERSPACE_END_TIME)
	vessel.hyperspace_sound(phase, vessel.shuttle_areas)
	if(phase != HYPERSPACE_WARMUP)
		for(var/mob/crew as anything in SSmobs.clients_by_zlevel[vessel.z])
			if(vessel.is_in_shuttle_bounds(crew))
				shake_camera(crew, 1 SECONDS, 1)
	leader.update_parallax()
	leader.sync_carrier()
	return TRUE

/**
 * The bluespace ambience plays once, to its end, for everyone aboard from the drive's start. It goes out as admin music does:
 * streamed as it is, in stereo, with no position aboard and none of the station's acoustics.
 */
/datum/overmap/navigation/space/proc/start_bluespace_ambience()
	var/sound/ambience = new
	ambience.file = 'modular_bandastation/overmap/sound/bluespace_ambience.ogg'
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
/datum/overmap/navigation/space/proc/cancel_jump()
	if(jump)
		qdel(jump)

/// Timer and administrator completion must still own the exact live order.
/datum/overmap/operation/jump/proc/finish()
	if(QDELETED(src) || QDELETED(leader) || leader.jump != src || finishing)
		return FALSE
	finishing = TRUE
	if(SSovermap.transfer_ships(src))
		return TRUE
	if(!QDELETED(leader) && leader.jump == src)
		leader.stop("Блюспейс-прыжок отменён")
	return FALSE

/// Only an initiator owns timers. A moored helm follows its physical carrier chain for telemetry.
/datum/overmap/navigation/space/proc/current_jump()
	RETURN_TYPE(/datum/overmap/operation/jump)
	if(jump || !docked?.host)
		return jump
	var/datum/overmap/navigation/space/owner = carrier_host()
	while(owner && !owner.jump)
		owner = owner.carrier_host()
	return owner?.jump

/** Powered, charged bluespace drive aboard the hull, or null. */
/datum/overmap/navigation/space/proc/jump_drive()
	var/obj/machinery/overmap_bluespace_drive/drive = vessel.bluespace_drive?.resolve()
	if(QDELETED(drive) || !drive.charges || (drive.machine_stat & (NOPOWER|BROKEN)) || !vessel.is_in_shuttle_bounds(drive))
		return null
	return drive

/**
 * Folds space around the hull for inter-system jumps; each bluespace anomaly core fed into it charges a fixed number of jumps.
 * The jump itself is ordered from the bluespace terminal and spends a charge only on arrival.
 */
/obj/machinery/overmap_bluespace_drive
	name = "блюспейс-привод"
	desc = "Складывает пространство вокруг корпуса для межсистемного перехода. Заряжается ядром блюспейс-аномалии."
	icon = 'icons/obj/machines/teleporter.dmi'
	icon_state = "controller"
	density = TRUE
	anchored = TRUE
	idle_power_usage = BASE_MACHINE_IDLE_CONSUMPTION * 5
	circuit = /obj/item/circuitboard/machine/overmap_bluespace_drive
	/// Jumps left before the drive needs another core; lost with the machine.
	var/charges = 0

/obj/item/circuitboard/machine/overmap_bluespace_drive
	name = "блюспейс-привод"
	greyscale_colors = CIRCUIT_COLOR_SCIENCE
	build_path = /obj/machinery/overmap_bluespace_drive
	req_components = list(
		/obj/item/stack/ore/bluespace_crystal = 1,
		/datum/stock_part/capacitor = 2,
	)

/datum/design/board/stationtrauma_bluespace_drive
	name = "Плата блюспейс-привода"
	desc = "Плата межсистемного привода корабля."
	build_path = /obj/item/circuitboard/machine/overmap_bluespace_drive
	build_type = IMPRINTER
	category = list(
		RND_CATEGORY_MACHINE + RND_SUBCATEGORY_MACHINE_ENGINEERING
	)
	departmental_flags = DEPARTMENT_BITFLAG_CARGO | DEPARTMENT_BITFLAG_SCIENCE | DEPARTMENT_BITFLAG_ENGINEERING

/obj/machinery/overmap_bluespace_drive/screwdriver_act(mob/living/user, obj/item/tool)
	return default_deconstruction_screwdriver(user, tool)

/obj/machinery/overmap_bluespace_drive/crowbar_act(mob/living/user, obj/item/tool)
	return default_deconstruction_crowbar(user, tool)

/obj/machinery/overmap_bluespace_drive/post_machine_initialize()
	. = ..()
	connect_to_shuttle(FALSE, SSshuttle.get_containing_shuttle(src))

/obj/machinery/overmap_bluespace_drive/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/overmap_ship/ship = port
	if(istype(ship) && ship.is_in_shuttle_bounds(src))
		ship.bluespace_drive = WEAKREF(src)

/obj/machinery/overmap_bluespace_drive/update_icon_state()
	icon_state = charges && !(machine_stat & (NOPOWER|BROKEN)) ? "controller-p" : "controller"
	return ..()

/obj/machinery/overmap_bluespace_drive/examine(mob/user)
	. = ..()
	. += span_notice("Запас переходов: [charges] из [OVERMAP_BLUESPACE_DRIVE_CAPACITY]. Одно ядро блюспейс-аномалии даёт [OVERMAP_BLUESPACE_CORE_JUMPS].")

/obj/machinery/overmap_bluespace_drive/item_interaction(mob/living/user, obj/item/tool, list/modifiers)
	if(!istype(tool, /obj/item/assembly/signaler/anomaly/bluespace))
		return NONE
	if(charges + OVERMAP_BLUESPACE_CORE_JUMPS > OVERMAP_BLUESPACE_DRIVE_CAPACITY)
		balloon_alert(user, "привод заряжен")
		return ITEM_INTERACT_BLOCKING
	if(!user.temporarilyRemoveItemFromInventory(tool))
		return ITEM_INTERACT_BLOCKING
	qdel(tool)
	charges += OVERMAP_BLUESPACE_CORE_JUMPS
	update_appearance(UPDATE_ICON_STATE)
	playsound(src, 'sound/effects/phasein.ogg', 50, TRUE)
	balloon_alert(user, "ядро загружено")
	return ITEM_INTERACT_SUCCESS

/** Spend one jump of charge after a completed jump. */
/obj/machinery/overmap_bluespace_drive/proc/spend_charge()
	charges = max(0, charges - 1)
	update_appearance(UPDATE_ICON_STATE)

/// How far the current jump has got, 0-1, or null outside one
/datum/overmap/operation/jump/proc/progress()
	var/left = completion_timer ? timeleft(completion_timer) : null
	return isnull(left) ? null : clamp(1 - left / OVERMAP_SPACE_JUMP_TIME, 0, 1)

/// Console countdowns use seconds, while the native drive timer measures deciseconds.
/datum/overmap/operation/jump/proc/seconds_left()
	return completion_timer ? max(0, timeleft(completion_timer)) / (1 SECONDS) : null
