// A side order recovers salvage from the destination planet or a charted ruin in its sector.

/// Things already lying in ruins that a side task may ask for.
GLOBAL_LIST_INIT(expedition_side_found_types, list(
	/obj/item/folder/syndicate,
	/obj/item/disk/data,
))

/// The customer's own items, left in the ruins when nothing fitting lies there.
GLOBAL_LIST_INIT(expedition_side_own_types, list(
	/obj/item/expedition_flight_recorder,
	/obj/item/disk/expedition_data,
	/obj/item/expedition_cargo,
))

/// A side task: bring a thing out of the destination's ruins and have it catalogued.
/datum/expedition_contract/side
	name = "Побочное задание"
	research_reward = 100
	credit_reward = 500
	fails_on_loss = TRUE
	/// Stable chart containing the planet and every possible salvage destination.
	var/sector_id
	var/planet_id

/datum/expedition_contract/side/build_steps(datum/stationtrauma_overmap_site/space/site)
	steps += new /datum/expedition_contract_step/salvage(target_name)
	steps += new /datum/expedition_contract_step/catalogue("каталогизировать этот предмет на сканирующей площадке станции")

/// The journal follows the actual local ruin where the crew will recover the item.
/datum/expedition_contract/side/proc/retarget(datum/stationtrauma_overmap_site/space/site)
	target_id = site.id
	target_name = site.name
	target_x = site.pos_x
	target_y = site.pos_y
	var/datum/expedition_contract_step/salvage/step = steps[1]
	step.place = site.name
	step.text = "найти и забрать предмет в руинах на [site.name]"
	GLOB.expedition_contracts.notify("[summary()]: разведка указывает на объект [site.name] ([site.pos_x], [site.pos_y]).")

/// Prefer a confirmed planetary ruin, then the nearest charted ruin in this same sector.
/datum/expedition_contract/side/proc/salvage_target()
	RETURN_TYPE(/datum/stationtrauma_overmap_site/space)
	var/datum/stationtrauma_overmap_sector/space/sector = SSovermap.get_sector(sector_id)
	var/datum/stationtrauma_overmap_site/space/planet/planet = sector?.sites[planet_id]
	if(!istype(planet))
		return null
	if(planet.can_supply_salvage())
		return planet
	var/datum/stationtrauma_overmap_site/space/ruin/best
	var/best_distance = INFINITY
	for(var/id in sector.sites)
		var/datum/stationtrauma_overmap_site/space/ruin/site = sector.sites[id]
		if(!istype(site))
			continue
		var/distance = (site.pos_x - planet.pos_x) ** 2 + (site.pos_y - planet.pos_y) ** 2
		if(distance < best_distance && site.can_supply_salvage())
			best = site
			best_distance = distance
	return best

/// A planet may already have confirmed template placements while the ruin chunks are still building.
/datum/stationtrauma_overmap_site/space/planet/can_supply_salvage()
	if(!ruins_ready())
		return !failed && length(ruin_ids)
	return ..()

/// Only a charted ruin template can promise a space salvage site before its first approach.
/datum/stationtrauma_overmap_site/space/ruin/can_supply_salvage()
	if(!ruins_ready())
		return !failed && awaits_map()
	return ..()

/datum/stationtrauma_overmap_site/space/proc/can_supply_salvage()
	return length(salvage_candidates(first_only = TRUE)) > 0

/datum/stationtrauma_overmap_site/space/proc/salvage_bounds()
	return null

/datum/stationtrauma_overmap_site/space/ruin/salvage_bounds()
	var/list/bounds = get_territory()?.footprint
	return bounds ? list(bounds) : null

/datum/stationtrauma_overmap_site/space/planet/salvage_bounds()
	return loaded_ruin_bounds

/// Prefer existing loot (including closet contents) over creating an item on an accessible floor.
/datum/stationtrauma_overmap_site/space/proc/salvage_candidates(first_only = FALSE)
	var/list/found = list()
	var/list/floors = list()
	for(var/list/bounds as anything in salvage_bounds())
		for(var/turf/tile as anything in block(bounds[MAP_MINX], bounds[MAP_MINY], bounds[MAP_MINZ], bounds[MAP_MAXX], bounds[MAP_MAXY], bounds[MAP_MAXZ]))
			if(!istype(get_area(tile), /area/ruin))
				continue
			for(var/obj/item/candidate in tile)
				if(is_type_in_list(candidate, GLOB.expedition_side_found_types) && !HAS_TRAIT(candidate, TRAIT_EXPEDITION_ORDER_ITEM))
					if(first_only)
						return list(candidate)
					found += candidate
			for(var/obj/structure/closet/closet in tile)
				for(var/obj/item/candidate in closet)
					if(is_type_in_list(candidate, GLOB.expedition_side_found_types) && !HAS_TRAIT(candidate, TRAIT_EXPEDITION_ORDER_ITEM))
						if(first_only)
							return list(candidate)
						found += candidate
			if(isopenturf(tile) && !tile.is_blocked_turf(exclude_mobs = TRUE))
				if(first_only)
					return list(tile)
				floors += tile
	return length(found) ? found : floors

/// Recover a single item once its native ruin is ready.
/datum/expedition_contract_step/salvage
	event_signal = COMSIG_GLOB_EXPEDITION_RUINS_RESOLVED
	var/place

/datum/expedition_contract_step/salvage/New(new_place)
	place = new_place
	text = "найти и забрать предмет в руинах на [place]"

/datum/expedition_contract_step/salvage/activate()
	deactivate()
	. = ..()
	if(length(contract.bound))
		RegisterSignal(contract.bound[1], COMSIG_ITEM_PICKUP, PROC_REF(on_pickup))
	else
		place_item()

/datum/expedition_contract_step/salvage/deactivate()
	. = ..()
	for(var/atom/movable/thing as anything in contract?.bound)
		UnregisterSignal(thing, COMSIG_ITEM_PICKUP)

/datum/expedition_contract_step/salvage/on_event(datum/source, datum/stationtrauma_overmap_site/space/site)
	var/datum/expedition_contract/side/order = contract
	if(length(order.bound) || (site.id != order.planet_id && site.id != order.target_id))
		return
	var/datum/stationtrauma_overmap_sector/space/sector = SSovermap.get_sector(order.sector_id)
	if(sector?.sites[site.id] == site)
		place_item()

/datum/expedition_contract_step/salvage/proc/place_item()
	var/datum/expedition_contract/side/order = contract
	if(order.state != EXPEDITION_CONTRACT_ACTIVE || length(order.bound))
		return
	var/datum/stationtrauma_overmap_site/space/site = order.salvage_target()
	if(!site)
		order.fail("в секторе больше нет подходящей руины")
		return
	if(order.target_id != site.id)
		order.retarget(site)
	if(!site.ruins_ready())
		return
	var/list/candidates = site.salvage_candidates()
	if(!length(candidates))
		return
	var/atom/target = pick(candidates)
	var/obj/item/thing
	if(isturf(target))
		var/item_type = pick(GLOB.expedition_side_own_types)
		thing = new item_type(target)
	else
		thing = target
	order.bind(thing, src)
	ADD_TRAIT(thing, TRAIT_EXPEDITION_ORDER_ITEM, EXPEDITION_ORDER_TRAIT)
	RegisterSignal(thing, COMSIG_ITEM_PICKUP, PROC_REF(on_pickup))
	text = "найти «[thing.name]» в руинах на [place] и забрать"
	GLOB.expedition_contracts.notify("[order.summary()]: разведка указывает на «[thing.name]» в руинах на [place].")

/datum/expedition_contract_step/salvage/proc/on_pickup(obj/item/source, mob/user)
	SIGNAL_HANDLER
	add_progress(user)


// ===== The customer's own items =====

/// A flight recorder off a wreck.
/obj/item/expedition_flight_recorder
	name = "бортовой самописец"
	desc = "Защищённый бортовой самописец потерянного судна. Его данные нужны заказчику."
	icon = 'icons/obj/machines/telecomms.dmi'
	icon_state = "blackcube"
	inhand_icon_state = "blackcube"
	lefthand_file = 'icons/mob/inhands/items_lefthand.dmi'
	righthand_file = 'icons/mob/inhands/items_righthand.dmi'
	w_class = WEIGHT_CLASS_NORMAL

/// A data store with the records of an abandoned expedition.
/obj/item/disk/expedition_data
	name = "накопитель данных экспедиции"
	desc = "Накопитель с записями заброшенной экспедиции. Заказчику нужны сами записи."

/// A sealed consignment bolted to the floor; it has to be unbolted before it can be carried off.
/obj/item/expedition_cargo
	name = "закреплённый груз"
	desc = "Опечатанный контейнер, привинченный к полу. Открутите крепления гаечным ключом, чтобы забрать его."
	icon = 'modular_bandastation/expedition_contracts/icons/recovery.dmi'
	icon_state = "recovery_anchored"
	inhand_icon_state = "recovery"
	lefthand_file = 'modular_bandastation/expedition_contracts/icons/recovery_lefthand.dmi'
	righthand_file = 'modular_bandastation/expedition_contracts/icons/recovery_righthand.dmi'
	w_class = WEIGHT_CLASS_BULKY
	anchored = TRUE

/obj/item/expedition_cargo/wrench_act(mob/living/user, obj/item/tool)
	if(!anchored)
		return NONE
	balloon_alert(user, "откручиваем...")
	if(!tool.use_tool(src, user, 3 SECONDS, volume = 50) || !anchored)
		return ITEM_INTERACT_BLOCKING
	set_anchored(FALSE)
	name = "груз заказчика"
	icon_state = "recovery"
	balloon_alert(user, "откручено")
	return ITEM_INTERACT_SUCCESS
