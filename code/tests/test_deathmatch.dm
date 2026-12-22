/// No client or UI is needed to exercise lobby state.
/datum/deathmatch_lobby/unit_test/New()
	map = GLOB.deathmatch_game.maps[/datum/lazy_template/deathmatch/ragecage::name]
	loadouts = map.allowed_loadouts

/datum/unit_test/deathmatch/Run()
	if(!GLOB.deathmatch_game)
		new /datum/deathmatch_controller
	var/datum/deathmatch_controller/controller = GLOB.deathmatch_game
	var/datum/deathmatch_lobby/first = allocate(/datum/deathmatch_lobby/unit_test)
	var/datum/deathmatch_lobby/second = allocate(/datum/deathmatch_lobby/unit_test)
	var/datum/deathmatch_modifier/wizards = controller.modifiers[/datum/deathmatch_modifier/special_loadouts/wizards]
	first.select_modifier(wizards)
	second.select_modifier(wizards)
	first.unselect_modifier(wizards)
	TEST_ASSERT(length(second.loadouts), "Deselecting a modifier emptied another lobby's loadouts")
	for(var/datum/outfit/deathmatch_loadout/outfit as anything in second.loadouts)
		TEST_ASSERT(outfit::loadout_type & LOADOUT_WIZARD, "Unexpected wizard outfit [outfit]")

	first.host = "host"
	first.observers["host"] = list()
	first.observers["next"] = list()
	controller.lobbies[first.host] = first
	first.leave("host")
	var/transferred = controller.lobbies["next"] == first && first.host == "next" && !controller.lobbies["host"]
	controller.lobbies -= list("host", "next")
	TEST_ASSERT(transferred, "Observer-only host handoff lost the lobby")

	first.players["one"] = list("ready" = TRUE, "loadout" = first.loadouts[1])
	first.players["two"] = list("ready" = TRUE, "loadout" = first.loadouts[1])
	TEST_ASSERT(first.all_ready(), "Two ready players should be able to start")
	first.change_map(/datum/lazy_template/deathmatch/ragin_mages::name)
	TEST_ASSERT_NOT(first.all_ready(), "A map change must invalidate readiness")
	TEST_ASSERT(first.players["one"]["loadout"] in first.loadouts, "Incompatible loadout after a map change")
	first.get_members(first.players)
	TEST_ASSERT_EQUAL(length(first.players), 2, "Rendering removed offline players")

	// Release two arenas in the same tick. The second packet must survive processing of the first.
	first.location = SSmapping.lazy_load_template(first.map.key, force = TRUE)
	second.location = SSmapping.lazy_load_template(second.map.key, force = TRUE)
	TEST_ASSERT(first.location && second.location, "Could not load the test arenas")
	TEST_ASSERT_EQUAL(second.location.z_size, 1, "Single-level arena reserved extra blocks")
	var/turf/first_tile = first.location.reserved_turfs[1]
	var/turf/second_tile = second.location.reserved_turfs[1]
	var/turf/lava_tile
	for(var/turf/simulated/floor/lava/tile in first.location.reserved_turfs)
		lava_tile = tile
		break
	TEST_ASSERT_NOTNULL(lava_tile, "Expected lava on the wizard arena")
	var/datum/deathmatch_modifier/gravity = controller.modifiers[/datum/deathmatch_modifier/no_gravity]
	second.select_modifier(gravity)
	second.modifiers_started = TRUE
	gravity.on_start_game(second)
	TEST_ASSERT(HAS_TRAIT(second_tile, TRAIT_FORCED_GRAVITY), "Missing arena gravity override")
	first.clear_reservation()
	second.clear_reservation()
	TEST_ASSERT_NOT(HAS_TRAIT(second_tile, TRAIT_FORCED_GRAVITY), "Arena gravity override leaked")
	var/deadline = world.time + 30 SECONDS
	while(length(SSmapping.lists_to_reserve) && world.time < deadline)
		sleep(1)
	TEST_ASSERT(first_tile.turf_flags & UNUSED_RESERVATION_TURF, "First arena was not released")
	TEST_ASSERT(second_tile.turf_flags & UNUSED_RESERVATION_TURF, "Second arena was not released")
	// A stale lava signal used to abort the next map loaded over this tile.
	allocate(/obj/item/crowbar, lava_tile)
