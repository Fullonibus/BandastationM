/// Fraction of the temperature difference available to exchange with chamber air per second.
#define ST_CORE_CHAMBER_EXCHANGE 0.05

/** Circuit board for the ship fusion core. */
/obj/item/circuitboard/machine/stationtrauma_fusion_core
	name = "термоядерное ядро"
	greyscale_colors = CIRCUIT_COLOR_ENGINEERING
	build_path = /obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core
	req_components = list(
		/datum/stock_part/micro_laser = 4,
		/datum/stock_part/capacitor = 2,
		/obj/item/stack/sheet/plasteel = 5,
	)

/**
 * Ship fusion core: burns tritium from its inlet, feeds the cable grid beneath it in place of portable generators,
 * and pushes hot helium from its outlet to the engine converters.
 *
 * The reaction is a fixed rule, not native gas chemistry; only the tritium taken and the helium given are real gas.
 */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core
	name = "термоядерное ядро"
	desc = "Сжигает тритий в магнитной ловушке. Питает сеть корабля через кабель под собой и подаёт горячий гелий к преобразователям двигателей. Работающее ядро излучает нейтроны."
	icon = 'modular_bandastation/space_overmap/icons/fusion_core.dmi'
	icon_state = "core"
	SET_BASE_VISUAL_PIXEL(-ICON_SIZE_X, -ICON_SIZE_Y)
	bound_x = -32
	bound_y = -32
	bound_width = 96
	bound_height = 96
	density = TRUE
	layer = OBJ_LAYER
	resistance_flags = FIRE_PROOF
	max_integrity = 400
	use_power = NO_POWER_USE
	circuit = /obj/item/circuitboard/machine/stationtrauma_fusion_core
	/// Electrical heaters share the ship control contract, but consume rather than generate power.
	var/is_electric = FALSE
	/// Installation-specific hookup instructions shown by examination.
	var/connection_description = "Тритий подаётся во вход, горячий гелий уходит из выхода к преобразователям. Электричество идёт в кабель под ядром."
	/// Icon-space origin of pipe sleeves; the fusion casing uses a centred 96px image.
	var/sleeve_origin = ICON_SIZE_X
	/// Tiles from the centre to the pipe beyond each port: 2 past a three-tile casing, 1 for a single tile.
	var/port_reach = 2
	/// Local machine sound profiles; electrical heaters supply their own recordings.
	var/soundloop_type = /datum/looping_sound/stationtrauma_fusion
	var/overdrive_sound_type = /datum/looping_sound/stationtrauma_fusion/overdrive
	/// Engineer's manual output setting, in percent of the nominal reaction; above 100 is overload.
	var/level = 100
	/// Whether the core follows the grid and engine demand itself instead of the manual setting.
	var/auto = TRUE
	/// Whether the engineer has started the reaction.
	var/active = FALSE
	/// Helm afterburner: more fuel for more output, heating the core fast.
	var/overdrive = FALSE
	/// Core temperature in degrees above the 20 °C reference point.
	var/heat = 0
	/// Nominal electrical rating, in watts.
	var/nominal_power = ST_CORE_POWER
	/// Gas, temperature and flow expected by a converter on the outlet network.
	var/propellant_gas = /datum/gas/helium
	var/propellant_temperature = SHIP_ENGINE_OPERATING_TEMPERATURE
	var/converter_flow = 0.52
	/// Number of converters the source can supply at their full rated flow, if limited.
	var/converter_supply = 0
	/// Thermal energy needed to raise the casing temperature one degree, in J/K.
	var/thermal_capacity = 8000
	/// Fraction of the excess heat dissipated per second independently of the chamber air.
	var/passive_heat_loss = 0.02
	/// Minimum heat for the core to supply propulsion.
	var/working_heat = 35
	/// Heat at which the console warns the crew.
	var/warning_heat = 100
	/// The interlock cuts power and propulsion at this heat.
	var/trip_heat = 130
	/// Heat at which an unprotected casing starts taking damage.
	var/damage_heat = 155
	/// Maximum safe heat for resetting a trip.
	var/restart_heat = 20
	/// Real time available to stop an unprotected reaction once warned.
	var/meltdown_grace = ST_CORE_MELTDOWN_DELAY
	/// Net heat transferred from the casing to the chamber air during the last tick, in watts.
	var/chamber_heat_watts = 0
	/// Actual electrical watts drawn by an electrical block during the last interval.
	var/power_draw = 0
	/// Emergency interlock: trips the core at the configured limit.
	var/interlock = TRUE
	/// Latched heat trip; the core cannot run again until below the reset threshold.
	var/tripped = FALSE
	/// Hot restarts retain the warning deadline; cooling below the unsafe range clears it.
	var/meltdown_deadline = 0
	/// Engineer's cap on the tritium injector, in moles per second.
	var/injection_limit = ST_CORE_FUEL_RATE * ST_CORE_MAX_LEVEL / 100 * ST_CORE_OVERDRIVE_FUEL
	/// Output the reaction aimed for on the last tick, in percent.
	var/target = 0
	/// Share of nominal output delivered on the last tick, after any fuel shortage.
	var/output = 0
	/// Tritium injected on the last tick, in moles per second.
	var/fuel_flow = 0
	/// Hull this core powers and drives.
	var/datum/weakref/vessel_ref
	/// Last applied audiovisual state; steady operation does not rebuild appearances or restart loops.
	var/effects_state
	/// Reactor-owned hum, including the ignition and shutdown sequence.
	var/datum/looping_sound/stationtrauma_fusion/soundloop
	/// Additional stressed-reaction layer, heard only during overdrive.
	var/datum/looping_sound/stationtrauma_fusion/overdrive/overdrive_sound

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/Initialize(mapload)
	if(mapload && sleeve_origin)
		// Existing maps used absolute offsets to centre the old 96px sprite.
		if(pixel_x <= -ICON_SIZE_X / 2)
			pixel_x -= base_pixel_w
		if(pixel_y <= -ICON_SIZE_Y / 2)
			pixel_y -= base_pixel_z
	. = ..()
	soundloop = new soundloop_type(src)
	overdrive_sound = new overdrive_sound_type(src)
	refresh_effects()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/post_machine_initialize()
	. = ..()
	connect_to_shuttle(port = SSshuttle.get_containing_shuttle(src))

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/connect_to_shuttle(mapload, obj/docking_port/mobile/port, obj/docking_port/stationary/dock)
	. = ..()
	var/obj/docking_port/mobile/stationtrauma_space/previous = vessel_ref?.resolve()
	if(previous && previous != port)
		if(previous.fusion_core?.resolve() == src)
			stop_ship_systems(previous)
			previous.fusion_core = null
		vessel_ref = null
	if(!istype(port, /obj/docking_port/mobile/stationtrauma_space) || !port.is_in_shuttle_bounds(src))
		return
	var/obj/docking_port/mobile/stationtrauma_space/ship = port
	if(ship.fusion_core?.resolve() && ship.fusion_core.resolve() != src)
		return
	vessel_ref = WEAKREF(ship)
	ship.fusion_core = WEAKREF(src)
	ship.central_propulsion = TRUE
	bind_converters()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/Destroy()
	QDEL_NULL(soundloop)
	QDEL_NULL(overdrive_sound)
	var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
	if(ship && ship.fusion_core == weak_reference)
		stop_ship_systems(ship)
		ship.fusion_core = null
	vessel_ref = null
	return ..()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/update_icon_nopipes()
	icon_state = operating_state()

/** Draw the native connection sleeves at the two edges of the centred casing. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/update_icon()
	. = ..()
	underlays.Cut()
	if(!underfloor_state)
		return
	var/list/directions = get_node_connects()
	var/uncovered_turf = loc && HAS_TRAIT(loc, TRAIT_UNCOVERED_TURF)
	for(var/index in 1 to device_type)
		var/port_direction = directions[index]
		var/obj/machinery/atmospherics/node = nodes[index]
		var/connection = node ? "intact" : "exposed"
		var/mutable_appearance/sleeve = mutable_appearance('icons/obj/pipes_n_cables/pipe_underlays.dmi', "[connection]_[port_direction]_[piping_layer]", appearance_flags = RESET_COLOR|KEEP_APART)
		sleeve.color = node ? SELECT_ATMOS_NODE_COLOR(src, node) : pipe_color
		sleeve.pixel_x = sleeve_origin - pixel_x + ICON_SIZE_X * (port_reach - 1) * ((port_direction == EAST) - (port_direction == WEST))
		sleeve.pixel_y = sleeve_origin - pixel_y + ICON_SIZE_Y * (port_reach - 1) * ((port_direction == NORTH) - (port_direction == SOUTH))
		if(underfloor_state == UNDERFLOOR_VISIBLE || uncovered_turf)
			sleeve.layer = BELOW_CATWALK_LAYER + get_pipe_layer_offset()
			SET_PLANE_EXPLICIT(sleeve, FLOOR_PLANE, src)
		underlays += sleeve

/** Discover pipes outside the 3x3 footprint; the native pipe side finds this atom in its edge turf's contents. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/atmos_init(list/node_connects)
	if(!node_connects)
		node_connects = get_node_connects()
	for(var/index in 1 to device_type)
		for(var/obj/machinery/atmospherics/target in get_ranged_target_turf(src, node_connects[index], port_reach))
			if(can_be_node(target))
				nodes[index] = target
				break
	update_appearance()

/** Only the middle of each inlet/outlet edge is a port, even though this atom occupies nine turfs. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/is_connectable(obj/machinery/atmospherics/target, given_layer)
	var/turf/target_turf = get_turf(target)
	if(get_dist(get_turf(src), target_turf) != port_reach)
		return FALSE
	var/list/directions = get_node_connects()
	if(target_turf != get_ranged_target_turf(src, directions[1], port_reach) && target_turf != get_ranged_target_turf(src, directions[2], port_reach))
		return FALSE
	return ..()

/** Ventcrawl routing uses the same two exterior ports as gas network discovery. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/find_connecting(direction, prompted_layer)
	for(var/obj/machinery/atmospherics/target in get_ranged_target_turf(src, direction, port_reach))
		if(connection_check(target, prompted_layer))
			return target

/** The native one-tile adjacency check would disconnect both exterior ports after every hull move. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/lateShuttleMove(turf/oldT, list/movement_force, move_dir)
	if(pipe_vision_img)
		pipe_vision_img.loc = loc
	var/list/directions = get_node_connects()
	var/missing_nodes = FALSE
	for(var/index in 1 to device_type)
		var/obj/machinery/atmospherics/node = nodes[index]
		var/turf/port_turf = get_ranged_target_turf(src, directions[index], port_reach)
		if(node && (QDELETED(node) || get_turf(node) != port_turf || !(src in node.nodes) || !can_be_node(node)))
			var/datum/gas_mixture/stored = airs[index]
			nullify_node(index)
			// Disconnect the pipe without losing the core's internal tank.
			airs[index] = stored
		if(!nodes[index])
			missing_nodes = TRUE
	if(!missing_nodes)
		update_appearance()
		return
	atmos_init(directions)
	for(var/index in 1 to device_type)
		var/obj/machinery/atmospherics/node = nodes[index]
		if(!node)
			continue
		if(!(src in node.nodes))
			node.atmos_init()
		if(!(src in node.nodes))
			nodes[index] = null
			continue
		if(!parents[index] && node.return_pipenet(src))
			node.add_member(src)
	SSair.add_to_rebuild_queue(src)
	update_appearance()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/update_overlays()
	. = ..()
	if(is_electric || (icon_state in list("core", "core_open", "core_rotor")))
		return
	. += emissive_appearance(icon, "[icon_state]_glow", src)

/** Select the actual reaction's presentation, with a latched heat trip taking priority over all running modes. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/operating_state()
	if(tripped)
		return "core_emergency"
	if(panel_open)
		return "core_open"
	if(output <= 0)
		return "core"
	if(overdrive || output > 1)
		return "core_overdrive"
	if(output <= 0.25)
		return "core_quiet"
	return "core_normal"

/** Apply mode transitions once; ignition follows real output, while quiet/overdrive changes preserve the hum's playback. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/refresh_effects()
	var/next_state = operating_state()
	if(effects_state == next_state)
		return
	effects_state = next_state
	var/hum_volume = 0
	switch(next_state)
		if("core_normal")
			set_light(6, 2, "#ADFFE1")
			hum_volume = 24
		if("core_overdrive")
			set_light(7, 3, "#92FF52")
			hum_volume = 36
		if("core_quiet")
			set_light(3, 0.7, "#54A9BB")
			hum_volume = 10
		if("core_emergency")
			set_light(3, 1, "#FF4A36")
		else
			set_light(0)
	if(hum_volume)
		soundloop.volume = hum_volume
		soundloop.sound_token_instance?.set_volume(hum_volume)
		soundloop.start()
	else
		soundloop.stop()
	if(next_state == "core_overdrive")
		overdrive_sound.start()
	else
		overdrive_sound.stop()
	update_appearance()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/examine(mob/user)
	. = ..()
	. += span_notice(connection_description)
	. += span_notice("Охлаждение зависит от температуры и плотности воздуха в камере.")

/** Hand the outlet line's converters to this core and pair each with its nozzle; called on hookup and start, never per tick. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/bind_converters()
	var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
	var/datum/pipeline/line = parents[2]
	if(!ship || !line)
		return
	var/list/connected = list()
	for(var/obj/machinery/atmospherics/components/unary/ship_engine_heater/converter in line.other_atmos_machines)
		if(!ship.shuttle_areas[get_area(converter)] || !ship.is_in_shuttle_bounds(converter))
			continue
		converter.core = WEAKREF(src)
		if(converter.bind_nozzle(ship))
			connected += converter
	var/flow_share = converter_supply ? min(1, converter_supply / max(1, length(connected))) : 1
	for(var/obj/machinery/atmospherics/components/unary/ship_engine_heater/converter as anything in connected)
		converter.flow_share = flow_share

/** Whether overdrive is actually raising the output. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/overdrive_active()
	return overdrive && active && output > 0

/** Thrust gain belongs to the supplying installation, not the interchangeable nozzle. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/thrust_multiplier()
	return overdrive_active() ? 1 + SHIP_AFTERBURNER_THRUST : 1

/** An installed core must be intact, running and warm before a converter can use its gas. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/thrust_block_reason()
	if(tripped)
		return "Аварийная остановка ядра"
	if(!active)
		return "Ядро остановлено"
	if(!anchored || panel_open || !is_operational)
		return "Ядро неисправно или разобрано"
	if(is_electric)
		var/obj/structure/cable/cable = locate() in loc
		if(power_draw <= 0 || !cable?.powernet?.avail)
			return "Блок не получает питание"
	else if(output <= 0)
		return "Нет реакции в ядре"
	if(heat < working_heat)
		return "Ядро прогревается"
	return null

/** Temperature follows the real reaction or paid heater work. Cooldown continues with power cut. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/process(seconds_per_tick)
	if(seconds_per_tick <= 0)
		return
	var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
	output = 0
	fuel_flow = 0
	power_draw = 0
	target = 0
	if(active && !tripped && anchored && !panel_open && is_operational)
		target = auto ? auto_level(ship) : level
		if(ship?.get_navigation()?.quiet_running.phase)
			target = ST_CORE_IDLE_LEVEL + (target - ST_CORE_IDLE_LEVEL) * ship.get_navigation().quiet_running.quiet_recovery()
		deliver(seconds_per_tick)
	var/passive_fraction = 1 - ((1 - passive_heat_loss) ** seconds_per_tick)
	var/equilibrium = thermal_watts() / (thermal_capacity * passive_heat_loss)
	heat += (equilibrium - heat) * passive_fraction
	var/chamber_fraction = 1 - ((1 - ST_CORE_CHAMBER_EXCHANGE) ** seconds_per_tick)
	chamber_heat_watts = exchange_room_heat(chamber_fraction) / seconds_per_tick
	cool_casing(seconds_per_tick)
	heat = min(heat, ST_CORE_MELTDOWN_HEAT)

	if(interlock && is_electric && heat >= 100)
		overdrive = FALSE
	if(heat >= trip_heat && interlock && !tripped)
		trip()
	else if(tripped && heat <= restart_heat)
		tripped = FALSE

	if(heat < trip_heat)
		meltdown_deadline = 0
	else if(!interlock && active && (output > 0 || power_draw > 0))
		if(!meltdown_deadline)
			meltdown_deadline = world.time + meltdown_grace
			playsound(src, 'sound/machines/warning-buzzer.ogg', 75, FALSE)
			say("Опасный перегрев ядра! Остановите установку и охладите её.")
		if(heat >= ST_CORE_MELTDOWN_HEAT && world.time >= meltdown_deadline)
			meltdown()
			return
		if(heat >= damage_heat)
			overheat_damage(seconds_per_tick)
			if(QDELETED(src))
				return

	var/radiation = radiation_range()
	if(radiation)
		radiation_pulse(src, max_range = radiation, threshold = RAD_MEDIUM_INSULATION, chance = DEFAULT_RADIATION_CHANCE * (1 + 2 * output), minimum_exposure_time = ST_CORE_RADIATION_EXPOSURE)
		if(ship?.engines_running && overdrive_active() && ship.get_navigation()?.commanded_thrust() > 0)
			rumble_crew(ship)
	refresh_effects()

/** The generator accounts for its own reaction once, including when recharging a loaded SMES. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/thermal_watts()
	var/boosting = overdrive_active()
	// Separate the engineer's overload from the extra reaction already paid for by afterburner heat.
	var/reaction = output / (boosting ? ST_CORE_OVERDRIVE_OUTPUT : 1)
	var/overload = max(0, reaction - 1)
	return nominal_power * (0.042 * min(1, reaction / (ST_CORE_IDLE_LEVEL / 100)) + 0.006 * reaction + 0.16 * overload ** 3 + (boosting ? 0.004 * reaction : 0))

/** Unsafe operation wears down the existing machine integrity. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/overheat_damage(seconds_per_tick)
	take_damage(seconds_per_tick, BURN, sound_effect = FALSE)

/// Optional direct heat transfer after the casing has exchanged heat with chamber air.
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/cool_casing(seconds_per_tick)
	return

/** Neutron reach of the current reaction in tiles; an overheated core reaches further. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/radiation_range()
	return output > 0 ? CEILING(ST_CORE_RADIATION_RANGE * output, 1) + (heat > 100 ? 2 : 0) : 0

/**
 * Output the automatic mode aims for, in percent: enough helium for the commanded thrust and enough power for the batteries still charging.
 *
 * Arguments:
 * * ship - Hull whose helm demand the core follows
 */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/auto_level(obj/docking_port/mobile/stationtrauma_space/ship)
	var/need = ST_CORE_IDLE_LEVEL
	if(ship?.engines_running)
		// Running converters draw at least their idle share of gas.
		need = max(need, 100 * max(0.15, ship.get_navigation()?.commanded_thrust()))
	if(is_electric)
		return need
	var/charging = 0
	for(var/obj/machinery/power/smes/battery as anything in grid_batteries())
		if(battery.input_attempt && battery_fraction(battery) < 1)
			charging += battery.input_level
	return clamp(max(need, 100 * charging / nominal_power), ST_CORE_IDLE_LEVEL, 100)

/** Generators see SMES input terminals, heaters see SMES output connections on their cable. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/grid_batteries()
	. = list()
	var/obj/structure/cable/cable = locate() in loc
	if(is_electric)
		for(var/obj/machinery/power/smes/supply in cable?.powernet?.nodes)
			. += supply
		return
	for(var/obj/machinery/power/terminal/terminal in cable?.powernet?.nodes)
		if(istype(terminal.master, /obj/machinery/power/smes))
			. |= terminal.master

/** Stored share of a battery, read from its cells. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/battery_fraction(obj/machinery/power/smes/battery)
	var/stored = 0
	var/capacity = 0
	for(var/obj/item/stock_parts/power_store/cell in battery.component_parts)
		stored += cell.charge()
		capacity += cell.max_charge()
	return capacity ? stored / capacity : 0

/** Exchange heat with the chamber air and return the signed energy released into it. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/exchange_room_heat(chamber_fraction)
	var/turf/open/room = loc
	var/datum/gas_mixture/air = istype(room) ? room.return_air() : null
	var/capacity = air?.heat_capacity()
	if(!capacity)
		return 0
	var/delta = air.temperature - T20C - heat
	var/energy = max(-heat * thermal_capacity, CALCULATE_CONDUCTION_ENERGY(delta * chamber_fraction, thermal_capacity, capacity))
	if(!energy)
		return 0
	heat += energy / thermal_capacity
	air.temperature -= energy / capacity
	room.air_update_turf(FALSE, FALSE)
	return -energy

/** An unprotected core past its limit tears itself apart. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/meltdown()
	var/turf/ground = get_turf(src)
	message_admins("Fusion core meltdown at [ADMIN_VERBOSEJMP(ground)].")
	log_game("Fusion core meltdown at [AREACOORD(ground)].")
	radiation_pulse(ground, max_range = 10, threshold = RAD_LIGHT_INSULATION, chance = 60)
	qdel(src)
	// A ship reactor catastrophe exceeds the ordinary bomb cap without changing caps for other explosives.
	explosion(ground, devastation_range = 10, heavy_impact_range = 14, light_impact_range = 18, flame_range = 12, ignorecap = TRUE)

/**
 * Burn actual tritium, feed the cable beneath the core and push hot helium to the outlet line.
 *
 * Arguments:
 * * seconds_per_tick - Machine tick length
 */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/deliver(seconds_per_tick)
	// Overdrive spends a third more tritium per unit of output.
	var/fuel_per_output = ST_CORE_FUEL_RATE * (overdrive ? ST_CORE_OVERDRIVE_FUEL / ST_CORE_OVERDRIVE_OUTPUT : 1)
	var/needed = min(fuel_per_output * target / 100 * (overdrive ? ST_CORE_OVERDRIVE_OUTPUT : 1), injection_limit) * seconds_per_tick
	var/datum/gas_mixture/fuel_line = airs[1]
	var/datum/gas_mixture/burned = needed > 0 ? fuel_line.remove_specific(/datum/gas/tritium, needed) : null
	if(!burned)
		return
	fuel_flow = burned.moles[/datum/gas/tritium] / seconds_per_tick
	output = fuel_flow / fuel_per_output
	// shortcut: feeds the cable's grid directly instead of being a grid node, so power monitors do not list the core; make it a power machine with atmos ports if that matters.
	var/obj/structure/cable/cable = locate() in loc
	cable?.add_avail(nominal_power * output * seconds_per_tick)
	var/datum/gas_mixture/exhaust = airs[2]
	if(exhaust.return_pressure() >= ST_CORE_EXHAUST_PRESSURE)
		update_parents()
		return
	var/datum/gas_mixture/helium = new
	helium.temperature = ST_CORE_EXHAUST_TEMPERATURE
	helium.moles[/datum/gas/helium] = ST_CORE_FUEL_RATE * ST_CORE_HELIUM_YIELD * output * seconds_per_tick
	exhaust.merge(helium)
	update_parents()

/** A full core shuts itself down and stays cold-locked; the crew hears and sees it. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/trip()
	tripped = TRUE
	active = FALSE
	overdrive = FALSE
	output = 0
	fuel_flow = 0
	power_draw = 0
	stop_ship_systems(vessel_ref?.resolve())
	playsound(src, 'sound/machines/warning-buzzer.ogg', 75, FALSE)
	say("Перегрев ядра: аварийная остановка.")

/** Drop propulsion and conventional masking immediately, retaining the ship's drift and reserve grid. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/stop_ship_systems(obj/docking_port/mobile/stationtrauma_space/ship)
	if(ship?.engines_running)
		ship.get_navigation()?.set_engines_running(FALSE)
	for(var/obj/machinery/computer/stationtrauma_stealth/device as anything in ship?.stealth_devices)
		if(!device.admin_cloak)
			device.disable_cloak()

/** Crew aboard feel a thrusting overdrive as a steady rumble, renewed every machine tick; the shake is purely visual. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/rumble_crew(obj/docking_port/mobile/stationtrauma_space/ship)
	for(var/mob/crew as anything in SSmobs.clients_by_zlevel[ship.z])
		if(ship.is_in_shuttle_bounds(crew))
			shake_camera(crew, 2 SECONDS, 0.35)

/** Tritium gauge of the inlet supply, including canisters behind inlet pumps. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/fuel_reserve()
	return stationtrauma_fuel_gauges(list(parents[1]), list(/datum/gas/tritium = "Тритий"))

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/ui_interact(mob/user, datum/tgui/ui)
	open_overmap_console(user, ui, "StationTraumaFusionCore")

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/ui_status(mob/user, datum/ui_state/state)
	return overmap_console_status(user, ..())

/** Show the current thermal phase and keep the propulsion veto visible separately. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/thermal_status()
	if(tripped)
		return "Аварийное отключение"
	if(heat >= damage_heat)
		return "Критическое состояние"
	if(heat >= warning_heat)
		return "Перегрев"
	if(!active)
		return heat > restart_heat ? "Охлаждение" : "Выключено"
	if(heat < working_heat)
		return output || power_draw ? "Прогрев" : "Холодное"
	return thrust_block_reason() ? "Ожидание подачи" : "Рабочее состояние"

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/ui_data(mob/user)
	var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
	var/datum/stationtrauma_overmap/space/map = ship?.get_navigation()
	var/list/batteries = list()
	for(var/obj/machinery/power/smes/battery as anything in grid_batteries())
		batteries += list(list(
			"charge" = round(100 * battery_fraction(battery)),
			"charging" = battery.inputting,
			"input" = round(battery.input_level / (1 KILO WATTS), 0.1),
		))
	var/datum/gas_mixture/exhaust = airs[2]
	var/datum/gas_mixture/room = isopenturf(loc) ? loc.return_air() : null
	var/core_fault = thrust_block_reason()
	return list(
		"missing" = FALSE,
		"electric" = is_electric,
		"quiet_phase" = map?.quiet_running.phase,
		"quiet_available" = map?.quiet_running.can_run_quiet(),
		"quiet_seconds" = map ? max(0, (map.quiet_running.deadline - world.time) / (1 SECONDS)) : 0,
		"active" = active, "tripped" = tripped, "overdrive" = overdrive, "interlock" = interlock,
		"auto" = auto, "level" = level, "max_level" = ST_CORE_MAX_LEVEL,
		"target" = round(target), "output" = round(output * 100), "heat" = round(heat),
		"thermal_status" = thermal_status(),
		"thrust_block_reason" = core_fault,
		"temperature" = round(heat + 20, 0.1),
		"working_temperature" = working_heat + 20,
		"warning_temperature" = warning_heat + 20,
		"trip_temperature" = trip_heat + 20,
		"restart_temperature" = restart_heat + 20,
		"damage_temperature" = damage_heat + 20,
		"critical_temperature" = ST_CORE_MELTDOWN_HEAT + 20,
		"chamber_heat" = round(chamber_heat_watts / (1 KILO WATTS), 0.01),
		"power" = round((is_electric ? power_draw : nominal_power * output) / (1 KILO WATTS), 0.1),
		"fuel_flow" = round(fuel_flow, 0.01),
		"injection_limit" = round(injection_limit, 0.1),
		"injection_max" = ST_CORE_FUEL_RATE * ST_CORE_MAX_LEVEL / 100 * ST_CORE_OVERDRIVE_FUEL,
		"grid" = !!(locate(/obj/structure/cable) in loc),
		"batteries" = batteries,
		"exhaust_pressure" = round(exhaust.return_pressure(), 0.1),
		"room_temperature" = room ? round(room.temperature - T0C, 0.1) : null,
		"radiation" = radiation_range(),
		"fuel" = fuel_reserve(),
	)

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(action == "quiet_running" && ui_status(ui.user, state) != UI_INTERACTIVE)
		return FALSE
	return control(action, params, ui.user)

/**
 * Engineer's commands, shared by the core's own panel and the control console.
 *
 * Arguments:
 * * action - Command name
 * * params - Command arguments from the interface
 * * user - Engineer giving the command
 */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/control(action, list/params, mob/user)
	if(panel_open)
		return FALSE
	switch(action)
		if("quiet_running")
			var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
			var/enabled = params?["enabled"]
			if(!isnum(enabled) || !(enabled in list(FALSE, TRUE)))
				return FALSE
			return ship?.get_navigation()?.quiet_running.set_quiet_running(enabled)
		if("power")
			if(tripped || (!active && interlock && heat >= trip_heat))
				balloon_alert(user, "ядро перегрето!")
				return FALSE
			active = !active
			if(active)
				bind_converters()
			else
				overdrive = FALSE
				output = 0
				fuel_flow = 0
				power_draw = 0
				stop_ship_systems(vessel_ref?.resolve())
				refresh_effects()
		if("auto")
			auto = !auto
		if("level")
			var/value = params["value"]
			if(!IS_FINITE(value))
				return FALSE
			level = clamp(round(value), 0, ST_CORE_MAX_LEVEL)
		if("injection")
			var/value = params["value"]
			if(!IS_FINITE(value))
				return FALSE
			injection_limit = clamp(value, 0, ST_CORE_FUEL_RATE * ST_CORE_MAX_LEVEL / 100 * ST_CORE_OVERDRIVE_FUEL)
		if("interlock")
			interlock = !interlock
			log_game("[key_name(user)] turned [name] interlock [interlock ? "on" : "off"] at [AREACOORD(src)].")
			if(!interlock)
				message_admins("[ADMIN_LOOKUPFLW(user)] turned off [name] interlock at [ADMIN_VERBOSEJMP(src)].")
			else if(active && heat >= trip_heat)
				trip()
				refresh_effects()
		else
			return FALSE
	return TRUE

/** Helm afterburner switch; the core must be running and not tripped. */
/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/proc/toggle_overdrive()
	var/obj/docking_port/mobile/stationtrauma_space/ship = vessel_ref?.resolve()
	if(!overdrive && (ship?.get_navigation()?.quiet_running.phase || thrust_block_reason() || (is_electric && interlock && heat >= 100)))
		return FALSE
	overdrive = !overdrive
	ship?.get_navigation()?.update_stealth_field()
	return TRUE

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/screwdriver_act(mob/living/user, obj/item/tool)
	if(active)
		balloon_alert(user, "остановите ядро!")
		return ITEM_INTERACT_BLOCKING
	. = default_deconstruction_screwdriver(user, tool)
	update_appearance()

/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/crowbar_act(mob/living/user, obj/item/tool)
	return crowbar_deconstruction_act(user, tool)

/** Circuit board for the fusion core control console. */
/obj/item/circuitboard/computer/stationtrauma_fusion_monitor
	name = "пульт управления ядром"
	greyscale_colors = CIRCUIT_COLOR_ENGINEERING
	build_path = /obj/machinery/computer/stationtrauma_fusion_monitor

/** Engineer's control post for the hull's fusion core, outside the shielded core room. */
/obj/machinery/computer/stationtrauma_fusion_monitor
	name = "пульт управления ядром"
	desc = "Управление термоядерным ядром корабля: пуск, мощность, впрыск трития, аварийная блокировка и электросеть."
	icon_state = MAP_SWITCH("computer", "/obj/machinery/computer/vaultcontroller")
	icon_screen = "power"
	icon_keyboard = "power_key"
	power_channel = AREA_USAGE_ENVIRON
	circuit = /obj/item/circuitboard/computer/stationtrauma_fusion_monitor

/** The core of the hull this console stands in, resolved on demand so a rebuilt console needs no linking. */
/obj/machinery/computer/stationtrauma_fusion_monitor/proc/reactor()
	var/obj/docking_port/mobile/stationtrauma_space/ship = SSshuttle.get_containing_shuttle(src)
	return istype(ship) ? ship.fusion_core?.resolve() : null

/obj/machinery/computer/stationtrauma_fusion_monitor/ui_interact(mob/user, datum/tgui/ui)
	. = ..()
	open_overmap_console(user, ui, "StationTraumaFusionCore")

/obj/machinery/computer/stationtrauma_fusion_monitor/ui_status(mob/user, datum/ui_state/state)
	return overmap_console_status(user, ..())

/obj/machinery/computer/stationtrauma_fusion_monitor/ui_data(mob/user)
	var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = reactor()
	if(core)
		return core.ui_data(user)
	var/obj/docking_port/mobile/stationtrauma_space/ship = SSshuttle.get_containing_shuttle(src)
	return list("missing" = TRUE, "quiet_phase" = istype(ship) ? ship.get_navigation()?.quiet_running.phase : null)

/obj/machinery/computer/stationtrauma_fusion_monitor/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	var/obj/machinery/atmospherics/components/binary/stationtrauma_fusion_core/core = reactor()
	if(action == "quiet_running")
		if(panel_open || !is_operational || ui_status(ui.user, state) != UI_INTERACTIVE)
			return FALSE
		var/enabled = params?["enabled"]
		if(isnum(enabled) && enabled == FALSE)
			var/obj/docking_port/mobile/stationtrauma_space/ship = SSshuttle.get_containing_shuttle(src)
			return istype(ship) && ship.get_navigation()?.quiet_running.set_quiet_running(FALSE)
	return core?.control(action, params, ui.user)

/** Local fusion-machine sequence, using the build's existing ignition, low hum and shutdown recordings. */
/datum/looping_sound/stationtrauma_fusion
	start_sound = 'sound/machines/sm/loops/calm_start.ogg'
	start_length = 1.6 SECONDS
	mid_sounds = list('sound/machines/hypertorus/loops/hypertorus_nominal.ogg')
	mid_length = 6 SECONDS
	end_sound = 'sound/machines/sm/loops/calm_end.ogg'
	volume = 24
	// Heard about nine tiles out, around the engine room rather than across the ship.
	extra_range = -6
	falloff_exponent = 2
	falloff_distance = 2
	use_sound_tokens = TRUE

/** Stressed-reaction layer over the continuous hum; changing modes never plays a second ignition. */
/datum/looping_sound/stationtrauma_fusion/overdrive
	start_sound = null
	end_sound = null
	mid_sounds = list('sound/machines/sm/loops/delamming.ogg')
	volume = 18

#undef ST_CORE_CHAMBER_EXCHANGE
