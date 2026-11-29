#define ACCESS_DINER_STAFF "diner_staff"
#define ACCESS_DINER_OFFICE "diner_office"

/// Crew of the independent All-American Diner.
/datum/job/away_mission/diner
	abstract_type = /datum/job/away_mission/diner
	paycheck_department = null

/datum/job/away_mission/diner/get_spawn_message_information()
	. = ..()
	.[1] = "<b>Ваша роль в закусочной: [title].</b>\n"

/// Cooks meals and keeps the diner stocked.
/datum/job/away_mission/diner/chef
	title = "Шеф-повар закусочной"
	description = "Готовьте бургеры и другие блюда, следите за запасами и руководите сменой."
	tgui_icon = FA_ICON_UTENSILS
	outfit = /datum/outfit/job/diner/chef
	plasmaman_outfit = /datum/outfit/plasmaman/chef

/// Takes orders and serves visitors.
/datum/job/away_mission/diner/waiter
	title = "Официант закусочной"
	description = "Встречайте гостей, принимайте заказы и подавайте еду и напитки."
	tgui_icon = FA_ICON_COCKTAIL
	outfit = /datum/outfit/job/diner/waiter
	plasmaman_outfit = /datum/outfit/plasmaman/bar

/// Keeps the dining room and staff areas clean.
/datum/job/away_mission/diner/janitor
	title = "Уборщик закусочной"
	description = "Убирайте зал и кухню, выносите мусор и следите за запасами чистящих средств."
	tgui_icon = FA_ICON_SOAP
	outfit = /datum/outfit/job/diner/janitor
	plasmaman_outfit = /datum/outfit/plasmaman/janitor

/// Chef's starting position in the kitchen.
/obj/effect/landmark/away_mission/diner/chef
	job_type = /datum/job/away_mission/diner/chef

/// Waiter's starting position by the dining room.
/obj/effect/landmark/away_mission/diner/waiter
	job_type = /datum/job/away_mission/diner/waiter

/// Janitor's starting position near cleaning supplies.
/obj/effect/landmark/away_mission/diner/janitor
	job_type = /datum/job/away_mission/diner/janitor

/// Restricts a diner door to the staff.
/obj/effect/mapping_helpers/airlock/access/all/diner_staff/get_access()
	return list(ACCESS_DINER_STAFF)

/// Restricts the diner's office to its chef.
/obj/effect/mapping_helpers/airlock/access/all/diner_office/get_access()
	return list(ACCESS_DINER_OFFICE)

/// Credentials valid only within the diner.
/datum/id_trim/diner
	access = list(ACCESS_DINER_STAFF)
	department_color = COLOR_SERVICE_LIME
	subdepartment_color = COLOR_SERVICE_LIME

/datum/id_trim/diner/chef
	assignment = /datum/job/away_mission/diner/chef::title
	trim_state = "trim_cook"
	access = list(ACCESS_DINER_STAFF, ACCESS_DINER_OFFICE)

/datum/id_trim/diner/waiter
	assignment = /datum/job/away_mission/diner/waiter::title
	trim_state = "trim_bartender"

/datum/id_trim/diner/janitor
	assignment = /datum/job/away_mission/diner/janitor::title
	trim_state = "trim_janitor"

/// Diner uniforms and equipment.
/datum/outfit/job/diner
	name = "All-American Diner"
	ear_right = null
	belt = null
	pda_slot = null

/datum/outfit/job/diner/chef
	name = /datum/job/away_mission/diner/chef::title
	jobtype = /datum/job/away_mission/diner/chef
	id_trim = /datum/id_trim/diner/chef
	uniform = /obj/item/clothing/under/costume/buttondown/slacks/service
	suit = /obj/item/clothing/suit/toggle/chef
	head = /obj/item/clothing/head/utility/chefhat
	skillchips = list(/obj/item/skillchip/job/chef)

/datum/outfit/job/diner/waiter
	name = /datum/job/away_mission/diner/waiter::title
	jobtype = /datum/job/away_mission/diner/waiter
	id_trim = /datum/id_trim/diner/waiter
	uniform = /obj/item/clothing/under/misc/assistantformal
	belt = /obj/item/storage/bag/tray

/datum/outfit/job/diner/janitor
	name = /datum/job/away_mission/diner/janitor::title
	jobtype = /datum/job/away_mission/diner/janitor
	id_trim = /datum/id_trim/diner/janitor
	uniform = /obj/item/clothing/under/rank/civilian/janitor
	backpack_contents = list(/obj/item/reagent_containers/spray/cleaner = 1)
	skillchips = list(/obj/item/skillchip/job/janitor)

#undef ACCESS_DINER_STAFF
#undef ACCESS_DINER_OFFICE
