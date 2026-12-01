// replace runtimestation with another valid _maps .json if not present
#define VALID_TEST_MAP "runtimestation"

/// Tests to ensure we can load a map from a whitelisted directory (_maps), but not a non-whitelisted directory (i.e "fartyShitPants")
/datum/unit_test/maptest_load_map_security

/datum/unit_test/maptest_load_map_security/Run()

	// Copy our valid map into a bad directory
	// We can technically load from /unitTestTempDir by passing it in our map name
	// But it should fail when passed as a directory
	fcopy("[MAP_DIRECTORY_MAPS]/[VALID_TEST_MAP].json", "data/load_map_security_temp/[VALID_TEST_MAP].json")

	//Attempt to load our configs

	// test load from _maps - this should pass
	var/datum/map_config/maps_config = load_map_config(VALID_TEST_MAP, MAP_DIRECTORY_MAPS)

	// test load from data - this should pass
	// this also confirms that our fcopy worked for our bad_config test
	var/datum/map_config/data_config = load_map_config("load_map_security_temp/[VALID_TEST_MAP]", MAP_DIRECTORY_DATA)

	// data/load_map_security_temp/ is not in our whitelist, this should fail
	var/datum/map_config/bad_config = load_map_config(VALID_TEST_MAP,"data/load_map_security_temp")


	// Check we can load from _maps
	TEST_ASSERT(!maps_config.defaulted, "Failed to load: _maps/[VALID_TEST_MAP]")

	// Check we can load from data and ensure that our fcopy setup worked
	TEST_ASSERT(!data_config.defaulted, "Failed to load: data/load_map_security_temp/[VALID_TEST_MAP]")

	// Check we can't load from "bad directory"
	TEST_ASSERT(bad_config.defaulted, "Loaded from non-whitelisted directory: data/load_map_security_temp/[VALID_TEST_MAP]")


/datum/unit_test/maptest_load_map_security/Destroy()
	// Clean up our temp directory
	fdel("data/load_map_security_temp/")
	return ..()

#undef VALID_TEST_MAP

/// Interrupt a real load after it has claimed both gates and before it changes the first turf.
/datum/parsed_map/unit_test_interrupted
	var/interrupted_while_loading = FALSE

/datum/parsed_map/unit_test_interrupted/build_cache(no_changeturf, bad_paths)
	interrupted_while_loading = loading && Master.map_loading && SSatoms.get_initialized_source() == REF(src)
	throw EXCEPTION("Unit test interruption while loading a map")

/datum/unit_test/parsed_map_load_recovery/Run()
	var/map_path = "_maps/templates/hilbertshotelstorage.dmm"
	var/datum/map_template/template = allocate(/datum/map_template, map_path)
	var/datum/turf_reservation/room = SSmapping.request_turf_block_reservation(template.width, template.height)
	TEST_ASSERT(room, "The test needs a fresh reservation for the recovery load.")
	allocated += room
	var/turf/corner = room.bottom_left_turfs[1]
	var/datum/parsed_map/unit_test_interrupted/interrupted = allocate(/datum/parsed_map/unit_test_interrupted, file(map_path))
	var/loaded = interrupted.load(corner.x, corner.y, corner.z, crop_map = TRUE)
	if(Master.map_loading)
		// Release the test's lock so a regression cannot hang subsequent map tests.
		Master.StopLoadingMap()
		TEST_FAIL("The failed load left the master map gate locked.")
		return
	TEST_ASSERT(interrupted.interrupted_while_loading && !loaded, "The map load must report failure after taking both gates.")
	TEST_ASSERT(!interrupted.loading && isnull(interrupted.bounds), "A failed map must discard its partial bounds and loading state.")
	TEST_ASSERT_NOTEQUAL(SSatoms.get_initialized_source(), REF(interrupted), "The failed map must release its atom initialization gate.")
	qdel(interrupted)
	TEST_ASSERT(template.load(corner), "The next template must load normally after the failure.")
	TEST_ASSERT(istype(locate(corner.x + 1, corner.y + 1, corner.z), /turf/open/indestructible/hotelwood), "The new map must place its room in the reserved footprint.")

/// Both generations of deployed map profiles must reach the same native map_config property.
/datum/unit_test/overmap_map_config
	var/config_path

/datum/unit_test/overmap_map_config/Run()
	var/datum/map_config/loaded_map = allocate(/datum/map_config)
	var/profile_path = "[MAP_DIRECTORY_MAPS]/space_overmap.json"
	TEST_ASSERT(loaded_map.LoadConfig(profile_path), "The shipped Cyberiad Overmap profile must load.")
	var/list/expected = loaded_map.overmap
	TEST_ASSERT_EQUAL(expected?["station_id"], "cyberiad", "The shipped profile must configure the home station.")
	var/list/config = json_decode(file2text(profile_path))
	var/legacy_key = "space_overmap"
	TEST_ASSERT(("overmap" in config) && !(legacy_key in config), "Shipped map profiles must use the canonical key.")

	config_path = "data/overmap_map_config_[REF(src)].json"
	config -= "overmap"
	config[legacy_key] = expected
	TEST_ASSERT(reload(loaded_map, config) && deep_compare_list(loaded_map.overmap, expected), "A deployed legacy profile must keep its fleet, slots and station.")

	config["overmap"] = list("station_id" = "canonical")
	TEST_ASSERT(reload(loaded_map, config) && loaded_map.overmap?["station_id"] == "canonical", "An explicit canonical profile must win over the legacy profile.")
	config["overmap"] = null
	TEST_ASSERT(reload(loaded_map, config) && isnull(loaded_map.overmap), "A null canonical profile must disable the legacy profile.")
	config["overmap"] = "invalid"
	TEST_ASSERT(reload(loaded_map, config) && isnull(loaded_map.overmap), "An invalid canonical profile must not enable an obsolete deployment.")

	TEST_ASSERT(loaded_map.LoadConfig("[MAP_DIRECTORY_MAPS]/space_overmap_trurl.json") && length(loaded_map.overmap?["ships"]) > length(expected["ships"]), "The Trurl scenario must retain its additional fleet entry.")
	TEST_ASSERT(loaded_map.LoadConfig("[MAP_DIRECTORY_MAPS]/cyberiad.json") && isnull(loaded_map.overmap), "Loading an ordinary station must clear the previous Overmap profile.")

/datum/unit_test/overmap_map_config/proc/reload(datum/map_config/loaded_map, list/config)
	rustg_file_write(json_encode(config), config_path)
	return loaded_map.LoadConfig(config_path)

/datum/unit_test/overmap_map_config/Destroy()
	if(config_path)
		fdel(config_path)
	return ..()
