/** Persistent obstacle state; only nearby rocks need physical atoms on the flight Z. */
/datum/overmap/terrain/asteroid
	name = "астероид"
	/// Persistent rock integrity shared by its physical projections.
	var/integrity = 200
	/// Each ship has its own physical projection of the same persistent obstacle.
	var/list/markers = list()

/datum/overmap/terrain/asteroid/Destroy()
	for(var/datum/overmap/navigation/space/owner as anything in markers.Copy())
		hide(owner)
	return ..()

/** Delete this ship physical rock projection without destroying the persistent obstacle. */
/datum/overmap/terrain/asteroid/proc/hide(datum/overmap/navigation/space/owner)
	var/obj/structure/overmap_asteroid/marker = markers[owner]
	markers -= owner
	if(marker)
		marker.rock = null
		marker.owner = null
		qdel(marker)

/** Damageable flight-level projection of a persistent sector obstacle. */
/obj/structure/overmap_asteroid
	name = "дрейфующий астероид"
	desc = "Крупный обломок породы. Его можно разбить огнём или добывающим инструментом."
	icon = 'icons/obj/meteor.dmi'
	icon_state = "large"
	anchored = TRUE
	density = TRUE
	max_integrity = 200
	/// Persistent rock represented by this damageable physical projection.
	var/datum/overmap/terrain/asteroid/rock
	/// Navigation instance whose flight level contains this projection.
	var/datum/overmap/navigation/space/owner

/obj/structure/overmap_asteroid/Destroy()
	if(rock)
		rock.markers -= owner
	rock = null
	owner = null
	return ..()

/obj/structure/overmap_asteroid/on_update_integrity(old_value, new_value)
	. = ..()
	if(!rock || rock.integrity == new_value)
		return
	rock.integrity = new_value
	for(var/datum/overmap/navigation/space/navigation as anything in rock.markers)
		var/obj/structure/overmap_asteroid/marker = rock.markers[navigation]
		if(marker != src)
			marker.update_integrity(new_value)

/obj/structure/overmap_asteroid/item_interaction(mob/living/user, obj/item/tool, list/modifiers)
	if(tool.tool_behaviour != TOOL_MINING)
		return ..()
	if(!tool.use_tool(src, user, 2 SECONDS, volume = 50))
		return ITEM_INTERACT_BLOCKING
	if(!QDELETED(src) && !QDELETED(tool) && user.is_holding(tool) && user.can_perform_action(src, NEED_DEXTERITY))
		take_damage(50, BRUTE, MELEE)
	return ITEM_INTERACT_SUCCESS

/obj/structure/overmap_asteroid/atom_destruction(damage_flag)
	if(rock)
		rock.blocking = FALSE
		for(var/datum/overmap/navigation/space/navigation as anything in rock.markers.Copy())
			if(navigation != owner)
				rock.hide(navigation)
	new /obj/item/stack/ore/iron(drop_location(), 2)
	return ..()

/** Project bounded nearby contacts into the stationary ship's current physical orientation. */
/datum/overmap/navigation/space/proc/update_exterior_contacts()
	var/list/bounds = vessel.return_coords()
	var/cx = round((bounds[1] + bounds[3]) / 2)
	var/cy = round((bounds[2] + bounds[4]) / 2)
	var/rotation = motion.heading - dir2angle(vessel.preferred_direction)
	for(var/datum/overmap/terrain/asteroid/rock in contacts)
		var/dx = (rock.sector_x + rock.end_x) / 2 - motion.sector_x
		var/dy = (rock.sector_y + rock.end_y) / 2 - motion.sector_y
		if(!rock.blocking || dx ** 2 + dy ** 2 > 55 ** 2)
			rock.hide(src)
			continue
		var/turf/tile = exterior_contact_turf(cx, cy, rotation, dx, dy)
		if(!tile)
			rock.hide(src)
			continue
		var/obj/structure/overmap_asteroid/marker = rock.markers[src]
		if(!marker)
			marker = new(tile)
			marker.rock = rock
			marker.owner = src
			rock.markers[src] = marker
			marker.update_integrity(rock.integrity)
		else
			marker.forceMove(tile)
	var/datum/overmap/sector/space/here = sector
	for(var/datum/overmap/space_worm/worm as anything in here?.space_worms)
		update_worm_projection(worm, cx, cy, rotation)

/** Rotate a sector offset into the flight deck and reject positions inside the hull. */
/datum/overmap/navigation/space/proc/exterior_contact_turf(cx, cy, rotation, dx, dy)
	var/turf/tile = locate(cx + round(dx * cos(rotation) - dy * sin(rotation)), cy + round(dx * sin(rotation) + dy * cos(rotation)), vessel.z)
	if(isspaceturf(tile) && !vessel.shuttle_areas[get_area(tile)])
		return tile
