/// Owns the temporary characters and their role references for music tests.
/datum/unit_test/music_with_test_minds
	abstract_type = /datum/unit_test/music_with_test_minds

/datum/unit_test/music_with_test_minds/Destroy()
	for(var/mob/living/carbon/human/player in allocated)
		var/datum/mind/test_mind = player.mind
		if(test_mind in allocated)
			player.mind = null
			test_mind.assigned_role = null
	return ..()

/// Create a body and mind owned by the test without registering a round participant.
/datum/unit_test/music_with_test_minds/proc/allocate_player()
	var/mob/living/carbon/human/consistent/player = allocate(/mob/living/carbon/human/consistent)
	player.mind = allocate(/datum/mind)
	return player

/// Profession eligibility and the final boundary of a delayed document transfer.
/datum/unit_test/musician_access
	parent_type = /datum/unit_test/music_with_test_minds

/datum/unit_test/musician_access/Run()
	var/datum/job/musician = allocate(/datum/job/donor/musician)
	var/datum/client_interface/player_client = allocate(/datum/client_interface)
	player_client.donator_level = DONATOR_TIER_4
	if(musician.can_access_donor_job(player_client))
		Fail("T4 unlocked Musician.", __FILE__, __LINE__)
	player_client.donator_level = DONATOR_TIER_5
	if(!musician.can_access_donor_job(player_client))
		Fail("T5 did not unlock Musician.", __FILE__, __LINE__)
	var/datum/job/diner_musician = allocate(/datum/job/away_mission/diner/musician)
	player_client.donator_level = 0
	if(!diner_musician.can_access_donor_job(player_client))
		Fail("A player without a subscription could not join as the diner musician.", __FILE__, __LINE__)
	var/obj/item/instrument/guitar/instrument = allocate(/obj/item/instrument/guitar, run_loc_floor_bottom_left)
	var/datum/song/song = instrument.song
	var/mob/living/carbon/human/consistent/player = allocate_player()
	var/list/ordinary_ui = song.ui_data(player)
	if(!islist(ordinary_ui["lines"]) || !("advanced_music_access" in ordinary_ui) || ordinary_ui["advanced_music_access"])
		Fail("The modular UI lost base song data or exposed advanced controls to a normal profession.", __FILE__, __LINE__)
	if(song.can_use_advanced_music(player))
		Fail("A normal profession unlocked advanced music.", __FILE__, __LINE__)
	if(!song.authorize_music_action("select_music_mode", list("mode" = "midi"), player))
		Fail("Notes were locked for a normal profession.", __FILE__, __LINE__)
	if(song.authorize_music_action("set_sequence_document", list(), player))
		Fail("A forged MIDI action bypassed the profession check.", __FILE__, __LINE__)
	for(var/datum/job/performer as anything in list(musician, diner_musician))
		player.mind.assigned_role = performer
		var/list/musician_ui = song.ui_data(player)
		var/list/metadata = song.ui_static_data(player)
		if(!musician_ui["advanced_music_access"] || !islist(metadata["possible_instruments"]) || !islist(metadata["sequence_document"]))
			Fail("[performer.type] could not access the advanced editor and its MIDI document.", __FILE__, __LINE__)
	var/raw = json_encode(list("version" = 1, "title" = "Forbidden upload", "notes" = list(), "tempos" = list(list("time" = 0, "bpm" = 120)), "tracks" = list()))
	var/split = round(length(raw) / 2)
	song.receive_music_document(list("id" = "role-change", "kind" = "sequence", "index" = 0, "count" = 2, "part" = copytext(raw, 1, split)), player)
	if(song.music_document_upload?["next"] != 1)
		Fail("The first upload part was not accepted.", __FILE__, __LINE__)
	player.mind.assigned_role = null
	song.receive_music_document(list("id" = "role-change", "kind" = "sequence", "index" = 1, "count" = 2, "part" = copytext(raw, split)), player)
	if(song.music_document_upload?["state"] != "error")
		Fail("A changed profession did not reject the final upload.", __FILE__, __LINE__)
	if(song.midi_title == "Forbidden upload")
		Fail("The rejected upload changed the composition.", __FILE__, __LINE__)

/// A queued action must check whether the real instrument window still allows interaction.
/datum/unit_test/instrument_ui_interactivity/Run()
	var/mob/living/carbon/human/consistent/player = allocate(/mob/living/carbon/human/consistent)
	ADD_TRAIT(player, TRAIT_PRESERVE_UI_WITHOUT_CLIENT, TRAIT_SOURCE_UNIT_TESTS)
	var/obj/item/instrument/guitar/instrument = allocate(/obj/item/instrument/guitar)
	var/datum/song/song = instrument.song
	var/datum/tgui/ui = allocate(/datum/tgui, player, song, "InstrumentEditor220")
	ui.process_status()
	if(ui.status != UI_INTERACTIVE)
		return Fail("The instrument window must be interactive before the action is queued.", __FILE__, __LINE__)

	player.SetUnconscious(5 SECONDS)
	ui.on_act_message("toggle_multi_sync", list(), ui.state)
	if(song.multi_sync_enabled)
		return Fail("A queued action changed sync settings after the instrument window became non-interactive.", __FILE__, __LINE__)

	player.SetUnconscious(0)
	ui.on_act_message("toggle_multi_sync", list(), ui.state)
	if(!song.multi_sync_enabled)
		Fail("An interactive instrument window could not change sync settings.", __FILE__, __LINE__)
