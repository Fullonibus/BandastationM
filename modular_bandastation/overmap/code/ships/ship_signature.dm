/// Cold hull return by existing ship class, before allowing for the actual hull area.
#define OVERMAP_RADAR_SMALL_HULL_RETURN 0.55
#define OVERMAP_RADAR_MEDIUM_HULL_RETURN 0.65
#define OVERMAP_RADAR_CAPITAL_HULL_RETURN 0.75
/// Maximum extra return from hull area, reached at the reference hull mass.
#define OVERMAP_RADAR_HULL_AREA_RETURN 0.12
/// Thermal returns at the core trip temperature and nominal core output.
#define OVERMAP_RADAR_CORE_HEAT_RETURN 0.18
#define OVERMAP_RADAR_CORE_OUTPUT_RETURN 0.06
/// Thermal returns at full delivered thrust and the reference ship load.
#define OVERMAP_RADAR_THRUST_RETURN 0.12
#define OVERMAP_RADAR_LOAD_HEAT_RETURN 0.05
/// Ship load at which the continuous load contribution saturates.
#define OVERMAP_RADAR_LOAD_REFERENCE (60 KILO WATTS)
/// Half-life of the heat left by the thrusters and ship equipment.
#define OVERMAP_RADAR_SYSTEM_HEAT_HALF_LIFE (8 SECONDS)
/// Electromagnetic returns from ship load, a projected shield and recent emissions.
#define OVERMAP_RADAR_LOAD_EM_RETURN 0.08
#define OVERMAP_RADAR_SHIELD_RETURN 0.12
#define OVERMAP_RADAR_PULSE_RETURN 0.10
#define OVERMAP_RADAR_SHOT_RETURN 0.10
/// Active thermal/EM signature below which a quiet-running hull reads only as an unknown object, not a ship.
#define OVERMAP_RADAR_QUIET_OBJECT_HEAT 0.12

/datum/overmap/ship
	var/datum/overmap/ship_signature/signature = new

/datum/overmap/navigation/space
	/// The target's physical signature persists independently of whether this receiver is online.
	var/datum/overmap/ship_signature/signature

/datum/overmap/ship_signature
	/// Cached cold hull return.
	var/radar_hull_return = 1
	/// Cached thermal return from casing temperature, output and ship systems.
	var/radar_thermal_return = 0
	/// Part of the thermal return that lingers after the thrusters and electronics shut down.
	var/radar_system_heat = 0
	/// Cached electromagnetic return from continuous loads and shielding.
	var/radar_electromagnetic_return = 0
	/// Time of the last steady signature sample.
	var/radar_signature_at
	/// Expiration of the additional return after a transmitted scan.
	var/radar_pulse_until = 0
	/// Expiration of the additional return after a successful shot.
	var/radar_shot_until = 0

/** Sample once per sensor cycle, including when our own receiver is unpowered. */
/datum/overmap/ship_signature/proc/sample(datum/overmap/navigation/space/navigation)
	var/obj/docking_port/mobile/overmap_ship/vessel = navigation.vessel
	var/static/list/class_return = list(
		OVERMAP_SHIP_SMALL = OVERMAP_RADAR_SMALL_HULL_RETURN,
		OVERMAP_SHIP_MEDIUM = OVERMAP_RADAR_MEDIUM_HULL_RETURN,
		OVERMAP_SHIP_CAPITAL = OVERMAP_RADAR_CAPITAL_HULL_RETURN,
	)
	var/hull_tiles = vessel.hull_mass || (vessel.width * vessel.height)
	radar_hull_return = class_return[vessel.ship_class] + OVERMAP_RADAR_HULL_AREA_RETURN * clamp(hull_tiles / OVERMAP_SPACE_REFERENCE_MASS, 0, 1)

	var/obj/machinery/atmospherics/components/binary/overmap_fusion_core/core = vessel.fusion_core?.resolve()
	var/core_heat = core ? clamp(core.heat / core.trip_heat, 0, 1) : 0
	var/core_output = core?.active ? (core.is_electric ? core.power_draw / core.nominal_power : core.output) : 0
	var/thrust = vessel.engines_running ? navigation.commanded_thrust() * navigation.engine_fraction() : 0

	// APCs have already aggregated the compartment loads. The distributor runs after the APC sample.
	var/compartment_energy = 0
	for(var/area/compartment as anything in vessel.shuttle_areas)
		var/obj/machinery/power/apc/apc = compartment.apc
		if(compartment.requires_power && apc?.operating && apc.is_operational && !apc.failure_timer)
			compartment_energy += apc.lastused_total
	var/watts = energy_to_power(compartment_energy)
	var/obj/machinery/overmap_combat_power/distributor = vessel.combat_power_ref?.resolve()
	if(distributor?.can_route(vessel))
		watts += distributor.shield_watts + distributor.system_watts + distributor.weapon_watts
	if(core?.active && core.is_electric)
		watts += core.power_draw
	var/load = clamp(watts / OVERMAP_RADAR_LOAD_REFERENCE, 0, 1)

	var/decay = isnull(radar_signature_at) ? 0 : 0.5 ** ((world.time - radar_signature_at) / OVERMAP_RADAR_SYSTEM_HEAT_HALF_LIFE)
	radar_signature_at = world.time
	radar_system_heat = max(radar_system_heat * decay, thrust * OVERMAP_RADAR_THRUST_RETURN + load * OVERMAP_RADAR_LOAD_HEAT_RETURN)
	radar_thermal_return = core_heat * OVERMAP_RADAR_CORE_HEAT_RETURN + core_output * OVERMAP_RADAR_CORE_OUTPUT_RETURN + radar_system_heat
	radar_electromagnetic_return = load * OVERMAP_RADAR_LOAD_EM_RETURN + (vessel.combat_shield_active() ? OVERMAP_RADAR_SHIELD_RETURN : 0)

/datum/overmap/navigation/space/radar_signature()
	return signature.effective_return(vessel)

/datum/overmap/ship_signature/proc/effective_return(obj/docking_port/mobile/overmap_ship/vessel)
	var/pulse = world.time < radar_pulse_until ? OVERMAP_RADAR_PULSE_RETURN : 0
	var/shot = world.time < radar_shot_until ? OVERMAP_RADAR_SHOT_RETURN : 0
	var/strength = radar_hull_return + radar_thermal_return + radar_electromagnetic_return + pulse + shot
	for(var/obj/machinery/computer/overmap_stealth/device as anything in vessel?.stealth_devices)
		if(device.cloaked && device.field_disruption == "thrust")
			return strength * device.full_thrust_signature
	return strength

/datum/overmap/navigation/space/radar_visual_contact(distance_squared)
	return distance_squared <= OVERMAP_SPACE_DOCK_RANGE ** 2

/** A cold hull with the engines switched off loses its outline in quiet running. */
/datum/overmap/navigation/space/proc/radar_quiet_object()
	return quiet_running.phase == "quiet" && !vessel?.engines_running && signature.radar_thermal_return < OVERMAP_RADAR_QUIET_OBJECT_HEAT

#undef OVERMAP_RADAR_SMALL_HULL_RETURN
#undef OVERMAP_RADAR_MEDIUM_HULL_RETURN
#undef OVERMAP_RADAR_CAPITAL_HULL_RETURN
#undef OVERMAP_RADAR_HULL_AREA_RETURN
#undef OVERMAP_RADAR_CORE_HEAT_RETURN
#undef OVERMAP_RADAR_CORE_OUTPUT_RETURN
#undef OVERMAP_RADAR_THRUST_RETURN
#undef OVERMAP_RADAR_LOAD_HEAT_RETURN
#undef OVERMAP_RADAR_LOAD_REFERENCE
#undef OVERMAP_RADAR_SYSTEM_HEAT_HALF_LIFE
#undef OVERMAP_RADAR_LOAD_EM_RETURN
#undef OVERMAP_RADAR_SHIELD_RETURN
#undef OVERMAP_RADAR_PULSE_RETURN
#undef OVERMAP_RADAR_SHOT_RETURN
#undef OVERMAP_RADAR_QUIET_OBJECT_HEAT
