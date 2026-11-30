/// Invalidate both the retained course and any search that yielded to another helm order.
/datum/overmap/navigation/proc/cancel_autopilot()
	control_revision++
	autopilot.cancel()

/datum/overmap/navigation/proc/engage_autopilot()
	return autopilot.engage(src)

/** Manual steering always takes control back from the autopilot. */
/datum/overmap/navigation/proc/command_course(heading)
	advance()
	cancel_autopilot()
	requested_heading = WRAP(heading, 0, 360)

/** Pilot throttle changes a command, never the existing velocity. */
/datum/overmap/navigation/proc/command_throttle(value)
	if(!IS_FINITE(value) || value < 0 || value > 100)
		return FALSE
	command_course(requested_heading)
	braking = FALSE
	throttle = value
	return TRUE

/** Cancel automation and brake with available propulsion and drag. */
/datum/overmap/navigation/proc/request_brake()
	advance()
	cancel_autopilot()
	throttle = 0
	if(motion.speed <= OVERMAP_NAV_STOPPED_SPEED)
		stop()
		return
	braking = TRUE
	helm_engaged = TRUE
	status = "Торможение"

/** Available braking acceleration per second; propulsion adapters supply actual engine capability. */
/datum/overmap/navigation/proc/get_braking_acceleration()
	return 0

/** Stopping distance at the current speed, or null without braking capability. */
/datum/overmap/navigation/proc/get_braking_distance()
	return null
