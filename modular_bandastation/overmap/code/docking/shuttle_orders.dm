/datum/overmap/shuttle_supply
	/// The station that accepts this service's orders and owns its allowance.
	var/datum/overmap/station/station
	/// One Raven dispatch is paid for at round start. Failed delivery restores it.
	var/free_raven_dispatch = TRUE

/datum/overmap/shuttle_supply/New(datum/overmap/station/station)
	src.station = station

/datum/overmap/shuttle_supply/Destroy()
	station = null
	return ..()

/** Declared port profiles for the three purchasable maps. The native port still validates the loaded hull. */
/datum/overmap/shuttle_supply/proc/shuttle_offers()
	var/static/list/offers = list(
		"cargo" = list("name" = "Грузовой челнок", "price" = 5000, "class" = OVERMAP_SHIP_SMALL, "map" = "_maps/map_files/overmap_ships/cargo_s.dmm", "width" = 7, "height" = 15, "dwidth" = 3, "dheight" = 6),
		"raven" = list("name" = "Raven", "price" = 15000, "class" = OVERMAP_SHIP_MEDIUM, "map" = "_maps/map_files/overmap_ships/raven.dmm", "width" = 19, "height" = 25, "dwidth" = 0, "dheight" = 10),
		"pocketrocket" = list("name" = "Pocket Rocket", "price" = 4500, "class" = OVERMAP_SHIP_SMALL, "map" = "_maps/map_files/overmap_ships/pocketrocket.dmm", "width" = 16, "height" = 10, "dwidth" = 0, "dheight" = 2),
	)
	return offers

/datum/overmap/shuttle_supply/proc/shuttle_price(offer_id, list/offer)
	return offer_id == "raven" && free_raven_dispatch ? 0 : offer["price"]

/** Dispatch is a station service. Outposts and moving carriers have their own berths. */
/datum/overmap/shuttle_supply/proc/is_shuttle_order_dock(datum/overmap/site/space/site)
	if(QDELETED(station) || !station.is_charted() || station.shuttle_supply != src || !station.sector.ready || !station.sector.is_station_berth(site) || site.host)
		return FALSE
	var/datum/overmap/docking_service/service = station.site?.docking_service
	var/obj/docking_port/stationary/overmap_berth/port = site.berth
	return !QDELETED(service) && service.sector == station.sector && site.docking_target == station.site && (site in service.berths) && !port.host_ship_id

/** A standard slot may choose the orientation. A native bay fixes it at its port anchor. */
/datum/overmap/site/space/proc/fits_shuttle_offer(list/offer)
	var/obj/docking_port/stationary/overmap_berth/standard/slot = berth
	if(istype(slot))
		var/compatible_class = offer["class"] == slot.accepted_ship_class || (slot.hangar && offer["class"] == OVERMAP_SHIP_SMALL)
		return compatible_class && min(offer["width"], offer["height"]) <= slot.width && max(offer["width"], offer["height"]) <= slot.height
	return offer["dwidth"] <= berth.dwidth && offer["width"] - offer["dwidth"] <= berth.width - berth.dwidth \
		&& offer["dheight"] <= berth.dheight && offer["height"] - offer["dheight"] <= berth.height - berth.dheight

/datum/overmap/site/space/proc/shuttle_order_dock_status(datum/overmap/shuttle_order/current_order)
	var/obj/docking_port/stationary/overmap_berth/standard/slot = berth
	var/obj/docking_port/mobile/moored = istype(slot) ? slot.active_berth?.get_docked() : berth.get_docked()
	if(moored)
		return "occupied"
	if((berth_reservation && berth_reservation.holder != current_order) || (istype(slot) && slot.active_berth))
		return "reserved"
	if(failed || overmap_berth_unavailable(berth))
		return "unavailable"
	return "free"

/** Avoid loading a hull when a standard bay's footprint is blocked. */
/datum/overmap/site/space/proc/shuttle_order_dock_problem()
	var/obj/docking_port/stationary/overmap_berth/standard/slot = berth
	if(istype(slot))
		return overmap_standard_dock_problem(get_turf(slot), slot.dir, slot.width, slot.height, slot)
	return null

/** Accept the exact quote the operator saw and reserve the dock before any async work. */
/datum/overmap/shuttle_supply/proc/order_shuttle(mob/user, offer_id, dock_id, expected_price)
	if(!istext(offer_id) || !istext(dock_id) || !isnum(expected_price))
		return "Выберите корабль и причал заново."
	var/list/offers = shuttle_offers()
	var/list/offer = offers[offer_id]
	var/datum/overmap/site/space/site = station?.sector?.sites[dock_id]
	if(!offer || !is_shuttle_order_dock(site))
		return "Корабль или причал недоступен. Выберите другой вариант."
	if(!site.fits_shuttle_offer(offer))
		return "Этот корабль не подходит к выбранному причалу."
	if(site.shuttle_order_dock_status() != "free")
		return "Причал больше не свободен. Выберите другой причал."
	var/price = shuttle_price(offer_id, offer)
	if(price != expected_price)
		return "Цена изменилась. Проверьте стоимость перед заказом."
	if(price && user?.uses_patrol_budget())
		return "Патруль не уполномочен заказывать корабли за счёт карго."
	var/problem = site.shuttle_order_dock_problem()
	if(problem)
		return problem
	var/datum/bank_account/department/account = SSeconomy.get_dep_account(ACCOUNT_CAR)
	var/ship_name = offer["name"]
	if(price && (QDELETED(account) || !account.adjust_money(-price, "Заказ корабля «[ship_name]»")))
		return "В бюджете карго недостаточно средств для заказа."
	if(!price)
		free_raven_dispatch = FALSE
	var/datum/overmap/shuttle_order/order = new(src, site, offer, price, account, user)
	order.reservation = site.reserve_berth(order)
	if(!order.reservation)
		qdel(order)
		return "Причал больше не свободен. Выберите другой причал."
	site.berth.investigate_log("Shuttle dispatch: [key_name(user)] ordered [ship_name] to [site.id] for [price] credits from cargo.", INVESTIGATE_CARGO)
	return null

/datum/overmap/shuttle_order
	var/datum/overmap/berth_reservation/reservation
	/// Service which accepted the quote and owns its free dispatch allowance.
	var/datum/overmap/shuttle_supply/supply
	/// Exact destination reserved by this order.
	var/datum/overmap/site/space/site
	/// Static catalog record for the ordered hull.
	var/list/offer
	/// Amount withdrawn, or zero for the round-start Raven.
	var/price
	/// Account to refund if the delivery fails.
	var/datum/bank_account/department/account
	/// Operator receives the outcome even if the console was closed.
	var/datum/weakref/operator_ref
	/// Stoppable timer until delivery starts.
	var/delivery_timer
	/// World time at which the delivery timer expires.
	var/delivery_at
	/// The hull is physically docked and payment is final.
	var/delivered = FALSE

/datum/overmap/shuttle_order/New(datum/overmap/shuttle_supply/owner, datum/overmap/site/space/destination, list/ordered_offer, amount, datum/bank_account/department/payer, mob/operator)
	. = ..()
	supply = owner
	RegisterSignal(supply, COMSIG_QDELETING, PROC_REF(cancel_order))
	site = destination
	offer = ordered_offer
	price = amount
	account = payer
	operator_ref = WEAKREF(operator)
	delivery_at = world.time + OVERMAP_SHUTTLE_DELIVERY_TIME
	delivery_timer = addtimer(CALLBACK(src, PROC_REF(deliver)), OVERMAP_SHUTTLE_DELIVERY_TIME, TIMER_STOPPABLE)

/datum/overmap/shuttle_order/Destroy()
	UnregisterSignal(supply, COMSIG_QDELETING)
	deltimer(delivery_timer)
	delivery_timer = null
	reservation?.release(src)
	reservation = null
	var/ship_name = offer["name"]
	var/mob/operator = operator_ref?.resolve()
	if(delivered)
		to_chat(operator, span_notice("«[ship_name]» пристыкован. Причал: [site.name]."))
	else if(price)
		if(!QDELETED(account))
			account.adjust_money(price, "Возврат за корабль «[ship_name]»")
		to_chat(operator, span_warning("Доставка «[ship_name]» сорвалась. Кредиты возвращены в бюджет карго."))
	else
		if(!QDELETED(supply))
			supply.free_raven_dispatch = TRUE
		to_chat(operator, span_warning("Доставка Raven сорвалась. Бесплатный вызов снова доступен."))
	supply = null
	site = null
	offer = null
	account = null
	operator_ref = null
	return ..()

/datum/overmap/shuttle_order/proc/cancel_order()
	SIGNAL_HANDLER
	qdel(src)

/** Check the same reservation after the timer and again after the map loader yields. */
/datum/overmap/shuttle_order/proc/can_deliver()
	return !QDELETED(src) && !QDELETED(supply) && supply.is_shuttle_order_dock(site) && site.berth_reservation == reservation && reservation?.holder == src \
		&& site.shuttle_order_dock_status(src) == "free" && site.fits_shuttle_offer(offer)

/datum/overmap/shuttle_order/proc/deliver()
	if(!delivery_timer)
		return FALSE
	deltimer(delivery_timer)
	delivery_timer = null
	UNTIL(QDELETED(src) || !SSovermap.is_loading_ship())
	if(QDELETED(src))
		return FALSE
	var/obj/docking_port/mobile/overmap_ship/vessel
	if(can_deliver() && !site.shuttle_order_dock_problem())
		try
			vessel = SSovermap.create_ship_from_template(offer["map"], attach_to_sector = TRUE, place_ship = CALLBACK(src, PROC_REF(dock_ordered_ship)), destination_sector_id = supply.station.sector.id)
		catch(var/exception/failure)
			stack_trace("Shuttle dispatch failed: [failure]")
	if(QDELETED(src))
		return FALSE
	delivered = !QDELETED(vessel)
	var/success = delivered
	qdel(src)
	return success

/** Transfer the reserved berth to native navigation without yielding between owners. */
/datum/overmap/shuttle_order/proc/dock_ordered_ship(obj/docking_port/mobile/overmap_ship/vessel)
	var/datum/overmap/navigation/space/navigation = vessel.overmap_ship?.navigation
	if(!can_deliver() || QDELETED(navigation) || navigation.sector != supply.station.sector || !navigation.select_site(site.id))
		return FALSE
	navigation.sector.place_ship(navigation, site.sector_x, site.sector_y, navigation.motion.heading)
	navigation.encounter_x = navigation.motion.sector_x
	navigation.encounter_y = navigation.motion.sector_y
	var/datum/overmap/berth_reservation/claim = reservation
	if(!claim.transfer(src, navigation, navigation))
		return FALSE
	if(!navigation.dock(instant = TRUE, station_authorized = TRUE))
		claim?.release(navigation)
		return FALSE
	var/datum/overmap/sector/space/receiving_sector = supply?.station?.sector
	return !QDELETED(src) && !QDELETED(site) && !site.failed && supply?.is_shuttle_order_dock(site) \
		&& !QDELETED(receiving_sector) && navigation?.sector == receiving_sector && SSovermap.get_sector(receiving_sector.id) == receiving_sector \
		&& site.berth_reservation == claim && claim?.holder == navigation && navigation.docked == site
