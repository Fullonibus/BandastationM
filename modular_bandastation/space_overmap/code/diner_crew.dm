#define ACCESS_DINER_STAFF "diner_staff"
#define ACCESS_DINER_OFFICE "diner_office"

/// Crew of the independent diner.
/datum/job/away_mission/diner
	abstract_type = /datum/job/away_mission/diner
	paycheck_department = null
	supervisors = "управляющим рестораном"

/datum/job/away_mission/diner/get_spawn_message_information()
	. = ..()
	.[1] = "<b>Закусочная «[/datum/roundstart_away_mission/diner::name]». Ваша должность — [title].</b>\n"

/// Runs the diner's shift and coordinates the staff.
/datum/job/away_mission/diner/manager
	title = "Управляющий рестораном"
	description = "Руководите сменой в закусочной «Хряк Форсаж», распределяйте работу и договаривайтесь с экипажами кораблей о заказах."
	supervisors = null
	tgui_icon = FA_ICON_CLIPBOARD_LIST
	outfit = /datum/outfit/job/diner/manager
	plasmaman_outfit = /datum/outfit/plasmaman/diner/manager

/// Cooks meals and keeps the diner stocked.
/datum/job/away_mission/diner/chef
	title = "Шеф-повар закусочной"
	description = "Жарьте бургеры и стейки, составляйте меню и следите за запасами на кухне."
	tgui_icon = FA_ICON_UTENSILS
	outfit = /datum/outfit/job/diner/chef
	plasmaman_outfit = /datum/outfit/plasmaman/diner/chef

/// Takes orders and serves visitors.
/datum/job/away_mission/diner/waiter
	title = "Официант закусочной"
	description = "Встречайте гостей за стойкой, принимайте заказы в зале и по телефону, подавайте еду и напитки."
	tgui_icon = FA_ICON_COCKTAIL
	outfit = /datum/outfit/job/diner/waiter
	plasmaman_outfit = /datum/outfit/plasmaman/diner/waiter

/// Plays live music for the diner's guests.
/datum/job/away_mission/diner/musician
	title = "Музыкант закусочной"
	description = "Выступайте в закусочной «Хряк Форсаж» с гитарой и синтезатором. Готовьте аранжировки в секвенсоре и записывайте музыку на диски для концертного проигрывателя."
	tgui_icon = FA_ICON_MUSIC
	outfit = /datum/outfit/job/diner/musician
	plasmaman_outfit = /datum/outfit/plasmaman/diner/musician

/// Keeps the dining room and staff areas clean.
/datum/job/away_mission/diner/janitor
	title = "Уборщик закусочной"
	description = "Держите в чистоте зал и кухню, убирайте пролитые напитки и выносите мусор после наплыва гостей."
	tgui_icon = FA_ICON_SOAP
	outfit = /datum/outfit/job/diner/janitor
	plasmaman_outfit = /datum/outfit/plasmaman/diner/janitor

/// Manager's starting position in the office.
/obj/effect/landmark/away_mission/diner/manager
	job_type = /datum/job/away_mission/diner/manager

/// Chef's starting position in the kitchen.
/obj/effect/landmark/away_mission/diner/chef
	job_type = /datum/job/away_mission/diner/chef

/// Waiter's starting position by the dining room.
/obj/effect/landmark/away_mission/diner/waiter
	job_type = /datum/job/away_mission/diner/waiter

/// Musician's starting position in the dining room.
/obj/effect/landmark/away_mission/diner/musician
	job_type = /datum/job/away_mission/diner/musician

/// Janitor's starting position near cleaning supplies.
/obj/effect/landmark/away_mission/diner/janitor
	job_type = /datum/job/away_mission/diner/janitor

/// Roadside sign outside the staffed overmap diner.
/obj/structure/billboard/hog_overdrive
	name = "вывеска закусочной «Хряк Форсаж»"
	desc = "Розовый хряк мчится вперёд, оставляя за собой облачко пыли. Рядом крупными буквами написано «Хряк Форсаж», а сверху — «Бургеры, стейки, BBQ»."
	icon = 'modular_bandastation/space_overmap/icons/diner_billboard.dmi'
	icon_state = "hog_overdrive"

/// Restricts a diner door to the staff.
/obj/effect/mapping_helpers/airlock/access/all/diner_staff/get_access()
	return list(ACCESS_DINER_STAFF)

/// Restricts the diner's office to the manager and chef.
/obj/effect/mapping_helpers/airlock/access/all/diner_office/get_access()
	return list(ACCESS_DINER_OFFICE)

/// Branded credential issued to the diner staff.
/obj/item/card/id/advanced/diner
	name = "пропуск закусочной «Хряк Форсаж»"
	desc = "Пропуск закусочной «Хряк Форсаж». На тёмно-бирюзовом пластике красуются розовый хряк с облачком и значок должности владельца."
	icon = 'modular_bandastation/space_overmap/icons/diner_id.dmi'
	icon_state = "card_diner"

/// Credentials valid only within the diner.
/datum/id_trim/diner
	access = list(ACCESS_DINER_STAFF)
	trim_icon = 'modular_bandastation/space_overmap/icons/diner_id.dmi'
	department_color = "#203C4A"
	subdepartment_color = "#D96060"

/datum/id_trim/diner/manager
	assignment = /datum/job/away_mission/diner/manager::title
	trim_state = "trim_manager"
	access = list(ACCESS_DINER_STAFF, ACCESS_DINER_OFFICE)

/datum/id_trim/diner/chef
	assignment = /datum/job/away_mission/diner/chef::title
	trim_state = "trim_chef"
	access = list(ACCESS_DINER_STAFF, ACCESS_DINER_OFFICE)

/datum/id_trim/diner/waiter
	assignment = /datum/job/away_mission/diner/waiter::title
	trim_state = "trim_waiter"

/datum/id_trim/diner/musician
	assignment = /datum/job/away_mission/diner/musician::title
	trim_state = "trim_musician"

/datum/id_trim/diner/janitor
	assignment = /datum/job/away_mission/diner/janitor::title
	trim_state = "trim_janitor"

/// Diner uniforms and equipment.
/datum/outfit/job/diner
	name = /datum/roundstart_away_mission/diner::name
	id = /obj/item/card/id/advanced/diner
	ear_right = null
	belt = null
	pda_slot = null

/datum/outfit/job/diner/manager
	name = /datum/job/away_mission/diner/manager::title
	jobtype = /datum/job/away_mission/diner/manager
	id_trim = /datum/id_trim/diner/manager
	uniform = /obj/item/clothing/under/suit/burgundy/diner
	shoes = /obj/item/clothing/shoes/laceup

/datum/outfit/job/diner/chef
	name = /datum/job/away_mission/diner/chef::title
	jobtype = /datum/job/away_mission/diner/chef
	id_trim = /datum/id_trim/diner/chef
	uniform = /obj/item/clothing/under/costume/buttondown/diner
	suit = /obj/item/clothing/suit/toggle/chef/diner
	head = /obj/item/clothing/head/utility/chefhat/diner
	skillchips = list(/obj/item/skillchip/job/chef)

/datum/outfit/job/diner/waiter
	name = /datum/job/away_mission/diner/waiter::title
	jobtype = /datum/job/away_mission/diner/waiter
	id_trim = /datum/id_trim/diner/waiter
	uniform = /obj/item/clothing/under/misc/assistantformal/diner
	belt = /obj/item/storage/bag/tray

/datum/outfit/job/diner/musician
	name = /datum/job/away_mission/diner/musician::title
	jobtype = /datum/job/away_mission/diner/musician
	id_trim = /datum/id_trim/diner/musician
	uniform = /obj/item/clothing/under/suit/tuxedo/diner
	shoes = /obj/item/clothing/shoes/laceup
	l_hand = /obj/item/instrument/guitar
	backpack_contents = list(
		/obj/item/instrument/piano_synth = 1,
		/obj/item/concert_disk = 1,
	)

/datum/outfit/job/diner/janitor
	name = /datum/job/away_mission/diner/janitor::title
	jobtype = /datum/job/away_mission/diner/janitor
	id_trim = /datum/id_trim/diner/janitor
	uniform = /obj/item/clothing/under/rank/civilian/janitor/diner
	backpack_contents = list(/obj/item/reagent_containers/spray/cleaner = 1)
	skillchips = list(/obj/item/skillchip/job/janitor)

#undef ACCESS_DINER_STAFF
#undef ACCESS_DINER_OFFICE
