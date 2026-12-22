#define MOB_KEY "mob"
#define LOADOUT_KEY "loadout"

/datum/deathmatch_lobby
	/// Ckey of the host
	var/host
	/// Assoc list of ckey to list()
	var/list/players = list()
	/// Assoc list of ckey to list()
	var/list/observers = list()
	/// The current chosen map
	var/datum/lazy_template/deathmatch/map
	/// Our turf reservation AKA where the arena is
	var/datum/turf_reservation/location
	/// Whether the lobby is currently playing
	var/playing = DEATHMATCH_NOT_PLAYING
	/// Set once arena effects need cleanup, including an aborted start.
	var/modifiers_started = FALSE
	/// List of loadouts, either gotten from the deathmatch controller or the map
	var/list/loadouts
	/// Current map player spawn locations, cleared after spawning
	var/list/player_spawns = list()
	/// A list of paths of modifiers enabled for the match.
	var/list/modifiers = list()
	/// Is the modifiers modal menu open (for the host)
	var/mod_menu_open = FALSE
	/// artificial time padding when we start loading to give lighting a breather
	var/start_time = 8 SECONDS

/datum/deathmatch_lobby/New(mob/player)
	. = ..()
	if(!player)
		stack_trace("Attempted to create a deathmatch lobby without a host.")
		return qdel(src)
	host = player.ckey
	map = GLOB.deathmatch_game.maps[pick(GLOB.deathmatch_game.maps)]
	log_game("[host] created a deathmatch lobby.")
	if(map.allowed_loadouts)
		loadouts = map.allowed_loadouts
	else
		loadouts = GLOB.deathmatch_game.loadouts
	add_player(player, loadouts[1])
	addtimer(CALLBACK(src, PROC_REF(check_members)), 5 SECONDS, TIMER_LOOP | TIMER_DELETE_ME)
	addtimer(CALLBACK(src, PROC_REF(lobby_afk_probably)), 5 MINUTES) // being generous here

/datum/deathmatch_lobby/Destroy(force, ...)
	SStgui.close_uis(src)
	for(var/key in players)
		var/mob/living/fighter = players[key][MOB_KEY]
		if(!istype(fighter) || QDELETED(fighter))
			continue
		unregister_player_signals(fighter)
		fighter.ghostize()
		qdel(fighter)
	clear_reservation()
	players.Cut()
	observers.Cut()
	map = null
	loadouts = null
	modifiers.Cut()
	return ..()

/// The UI may be closed. Keep membership current independently of UI refreshes.
/datum/deathmatch_lobby/proc/check_members()
	if(QDELETED(src))
		return
	for(var/key in players + observers)
		var/list/info = players[key] || observers[key]
		var/mob/member = info[MOB_KEY]
		if(isliving(member))
			continue // Active fighters have a reconnect grace period.
		if(!isobserver(member) || !member.client || member.ckey != key)
			leave(key)
			if(QDELETED(src))
				return

/datum/deathmatch_lobby/proc/all_ready()
	if(length(players) < map.min_players)
		return FALSE
	for(var/key in players)
		if(!players[key]["ready"])
			return FALSE
	return TRUE

/datum/deathmatch_lobby/proc/start_game(force_start = FALSE)
	if(playing || QDELETED(src))
		return FALSE
	check_members()
	if(QDELETED(src) || !length(players) || (!force_start && !all_ready()))
		return FALSE
	playing = DEATHMATCH_PRE_PLAYING
	mod_menu_open = FALSE
	// Serialize with other lazy loads, but always reserve a separate arena for this match.
	var/datum/lazy_template/deathmatch/loading_map = map
	var/datum/turf_reservation/arena = SSmapping.lazy_load_template(loading_map.key, force = TRUE)
	if(QDELETED(src))
		loading_map.release_arena(arena)
		return FALSE
	if(QDELETED(arena))
		announce(span_warning("Не удалось загрузить арену. Попробуйте другую карту."))
		playing = DEATHMATCH_NOT_PLAYING
		return FALSE
	location = arena
	RegisterSignal(location, COMSIG_QDELETING, PROC_REF(on_arena_deleted))
	for(var/turf/tile as anything in location.reserved_turfs)
		for(var/obj/effect/landmark/deathmatch_player_spawn/point in tile)
			player_spawns += point
	addtimer(CALLBACK(src, PROC_REF(start_game_after_delay), force_start), force_start ? 0 : start_time)
	return TRUE

/datum/deathmatch_lobby/proc/start_game_after_delay(force_start = FALSE)
	if(playing != DEATHMATCH_PRE_PLAYING || QDELETED(location))
		return FALSE
	check_members()
	if(QDELETED(src))
		return FALSE
	if(!length(players) || (!force_start && !all_ready()) || length(player_spawns) < length(players))
		announce(span_warning("Недостаточно игроков или точек появления. Запуск отменён."))
		clear_reservation()
		playing = DEATHMATCH_NOT_PLAYING
		return FALSE

	modifiers_started = TRUE
	var/list/datum/deathmatch_modifier/our_target = GLOB.deathmatch_game.modifiers
	for(var/modpath in modifiers.Copy())
		our_target[modpath].on_start_game(src)

	for(var/key in players.Copy())
		var/obj/effect/landmark/deathmatch_player_spawn/point = pick_n_take(player_spawns)
		spawn_observer_as_player(key, get_turf(point))
		qdel(point)
		if(QDELETED(src))
			return FALSE

	QDEL_LIST(player_spawns)
	for(var/observer_key in observers)
		var/mob/dead/observer/observer = observers[observer_key][MOB_KEY]
		if(observer?.client)
			observer.forceMove(pick(location.reserved_turfs))

	playing = DEATHMATCH_PLAYING
	if(!length(players) || (!force_start && length(players) < map.min_players))
		end_game()
		return FALSE
	addtimer(CALLBACK(src, PROC_REF(game_took_too_long)), initial(map.automatic_gameend_time))
	log_game("Deathmatch game [host] started.")
	announce(span_reallybig("В бой!"))
	if(length(modifiers))
		var/list/modifier_names = list()
		for(var/datum/deathmatch_modifier/modifier as anything in modifiers)
			modifier_names += uppertext(initial(modifier.name))
		announce(span_green("Модификаторы матча: [russian_list(modifier_names)]."))
	return TRUE

/datum/deathmatch_lobby/proc/spawn_observer_as_player(ckey, loc)
	var/list/players_info = players[ckey]
	var/mob/dead/observer/observer = players_info?[MOB_KEY]
	if(!loc || !isobserver(observer) || !observer.client || observer.ckey != ckey)
		remove_ckey_from_play(ckey)
		return

	// equip player
	var/datum/outfit/deathmatch_loadout/loadout = players_info[LOADOUT_KEY]
	if(!(loadout in loadouts))
		loadout = loadouts[1]

	var/mob/living/carbon/human/new_player = new(loc)
	observer.client?.prefs.copy_to(new_player)
	new_player.UpdateAppearance()
	new_player.add_traits(list(TRAIT_TEMPORARY_BODY), INNATE_TRAIT)
	new_player.mind_initialize()
	new_player.mind.offstation_role = TRUE
	new_player.equipOutfit(loadout)
	if(QDELETED(src) || !observer.client || observer.ckey != ckey)
		qdel(new_player)
		if(!QDELETED(src))
			remove_ckey_from_play(ckey)
		return
	new_player.AddComponent(/datum/component/temporary_body, observer.mind, observer.mind?.current, original_ghost = observer)
	players_info[MOB_KEY] = new_player
	new_player.possess_by_player(ckey)

	var/list/datum/deathmatch_modifier/our_target = GLOB.deathmatch_game.modifiers
	for(var/datum/deathmatch_modifier/modifier as anything in modifiers)
		our_target[modifier].apply(new_player, src)

	ADD_TRAIT(new_player.mind, TRAIT_HAS_ANTAG_SKILLS, UNIQUE_TRAIT_SOURCE(src))
	new_player.mind.recalculate_skills()

	// register death handling.
	register_player_signals(new_player)

/datum/deathmatch_lobby/proc/register_player_signals(mob/living/fighter)
	RegisterSignals(fighter, list(COMSIG_LIVING_DEATH, COMSIG_QDELETING), PROC_REF(player_died))
	RegisterSignal(fighter, COMSIG_MOB_GHOSTIZE, PROC_REF(player_ghosted))
	RegisterSignal(fighter, COMSIG_LIVING_ON_WABBAJACKED, PROC_REF(player_wabbajacked))
	RegisterSignals(fighter, list(COMSIG_MOVABLE_Z_CHANGED, COMSIG_MOVABLE_MOVED), PROC_REF(prevent_escaping))
	RegisterSignal(fighter, COMSIG_MOB_LOGOUT, PROC_REF(player_disconnected))

/datum/deathmatch_lobby/proc/unregister_player_signals(mob/living/fighter)
	UnregisterSignal(fighter, list(COMSIG_LIVING_DEATH, COMSIG_QDELETING, COMSIG_MOB_GHOSTIZE, COMSIG_LIVING_ON_WABBAJACKED, COMSIG_MOVABLE_Z_CHANGED, COMSIG_MOVABLE_MOVED, COMSIG_MOB_LOGOUT))

/datum/deathmatch_lobby/proc/player_disconnected(mob/living/fighter)
	SIGNAL_HANDLER
	addtimer(CALLBACK(src, PROC_REF(check_disconnect), fighter), 30 SECONDS, TIMER_UNIQUE | TIMER_OVERRIDE)

/datum/deathmatch_lobby/proc/check_disconnect(mob/living/fighter)
	if(!QDELETED(fighter) && !fighter.client && find_fighter(fighter))
		qdel(fighter)

/datum/deathmatch_lobby/proc/game_took_too_long()
	if(playing != DEATHMATCH_PLAYING || QDELETED(src))
		return
	announce(span_reallybig("Время вышло!"))
	end_game()

/datum/deathmatch_lobby/proc/lobby_afk_probably()
	if(QDELETED(src) || playing)
		return
	announce(span_warning("Лобби закрыто, поскольку игра не началась за 5 минут."))
	GLOB.deathmatch_game.remove_lobby(host)

/datum/deathmatch_lobby/proc/end_game()
	if(playing != DEATHMATCH_PLAYING || QDELETED(src))
		return
	var/mob/living/winner
	if(length(players) == 1)
		winner = players[players[1]][MOB_KEY]
	announce(span_reallybig("Игра окончена.<br>[winner ? "Победитель: [winner.real_name]." : "Ничья."]"))
	log_game("Deathmatch game [host] ended.")
	GLOB.deathmatch_game.remove_lobby(host)

/// After ghosting or polymorph the old body may have neither a key nor a mind.
/datum/deathmatch_lobby/proc/find_fighter(mob/living/fighter)
	for(var/key in players)
		if(players[key][MOB_KEY] == fighter)
			return key

/datum/deathmatch_lobby/proc/player_wabbajacked(mob/living/player, mob/living/new_mob)
	SIGNAL_HANDLER
	var/key = find_fighter(player)
	if(!key || QDELETED(new_mob))
		return
	unregister_player_signals(player)
	new_mob.TakeComponent(player.GetComponent(/datum/component/temporary_body))
	ADD_TRAIT(new_mob, TRAIT_TEMPORARY_BODY, INNATE_TRAIT)
	players[key][MOB_KEY] = new_mob
	register_player_signals(new_mob)

/datum/deathmatch_lobby/proc/player_ghosted(mob/living/player, mob/dead/observer/ghost)
	SIGNAL_HANDLER
	eliminate(player, ghost)
	if(!QDELETED(player) && !isdead(player))
		QDEL_IN(player, 0)

/datum/deathmatch_lobby/proc/player_died(mob/living/player)
	SIGNAL_HANDLER
	eliminate(player)

/datum/deathmatch_lobby/proc/eliminate(mob/living/player, mob/dead/observer/ghost)
	if(QDELETED(src))
		return
	var/key = find_fighter(player)
	if(!key)
		return
	// Death, ghostize and deletion can all occur on the same call stack.
	unregister_player_signals(player)
	players -= key
	if(!ghost)
		ghost = player.ghostize()
	if(ghost?.client && ghost.ckey == key)
		add_observer(ghost)
	else if(host == key && length(players))
		GLOB.deathmatch_game.passoff_lobby(host, players[1])
	announce(span_reallybig("[player.real_name] выбывает. Осталось игроков: [length(players)]."))
	if(length(players) <= 1 && playing == DEATHMATCH_PLAYING)
		// Let simultaneous deaths and the rest of the death signal finish first.
		addtimer(CALLBACK(src, PROC_REF(end_game)), 0, TIMER_UNIQUE)

/datum/deathmatch_lobby/proc/prevent_escaping(mob/living/player)
	SIGNAL_HANDLER
	if(SSmapping.used_turfs[get_turf(player)] != location)
		qdel(player)

/datum/deathmatch_lobby/proc/add_observer(mob/dead/observer/ghost)
	observers[ghost.ckey] = list(MOB_KEY = ghost)

/datum/deathmatch_lobby/proc/add_player(mob/dead/observer/ghost, loadout)
	players[ghost.ckey] = list(MOB_KEY = ghost, "ready" = FALSE, LOADOUT_KEY = loadout)

/datum/deathmatch_lobby/proc/remove_ckey_from_play(ckey)
	players -= ckey
	observers -= ckey

/datum/deathmatch_lobby/proc/announce(message)
	for(var/key in players + observers)
		var/list/info = players[key] || observers[key]
		var/mob/member = info[MOB_KEY]
		if(member?.client && member.ckey == key)
			to_chat(member, message)

/datum/deathmatch_lobby/proc/leave(ckey)
	remove_ckey_from_play(ckey)
	if(host != ckey)
		return
	var/list/remaining = players + observers
	if(!length(remaining))
		GLOB.deathmatch_game.remove_lobby(host)
		return
	GLOB.deathmatch_game.passoff_lobby(host, remaining[1])

/datum/deathmatch_lobby/proc/join(mob/dead/observer/player, spectate = FALSE)
	if(QDELETED(src) || !istype(player) || !player.client)
		return FALSE
	var/datum/deathmatch_lobby/current = GLOB.deathmatch_game.find_lobby_by_user(player.ckey)
	if(current && current != src)
		to_chat(player, span_warning("Сначала покиньте текущее лобби."))
		return FALSE
	if(!current)
		if(playing || spectate || length(players) >= map.max_players)
			add_observer(player)
		else
			add_player(player, loadouts[1])
		log_game("[player.ckey] joined deathmatch lobby [host].")
	if(playing == DEATHMATCH_PLAYING && observers[player.ckey] && length(location?.reserved_turfs))
		player.forceMove(pick(location.reserved_turfs))
	ui_interact(player)
	return TRUE

/datum/deathmatch_lobby/proc/toggle_observer(key)
	var/list/info = players[key] || observers[key]
	var/mob/dead/observer/ghost = info?[MOB_KEY]
	if(!istype(ghost) || ghost.ckey != key || !ghost.client)
		return FALSE
	if(players[key])
		players -= key
		add_observer(ghost)
	else if(length(players) < map.max_players)
		observers -= key
		add_player(ghost, loadouts[1])
	else
		return FALSE
	return TRUE

/datum/deathmatch_lobby/proc/change_map(new_map)
	if(playing || !istext(new_map) || !GLOB.deathmatch_game.maps[new_map])
		return FALSE
	map = GLOB.deathmatch_game.maps[new_map]
	while(length(players) > map.max_players)
		var/key = players[length(players)]
		var/mob/dead/observer/ghost = players[key][MOB_KEY]
		players -= key
		if(ghost?.client && ghost.ckey == key)
			add_observer(ghost)
	loadouts = map.allowed_loadouts || GLOB.deathmatch_game.loadouts
	var/list/datum/deathmatch_modifier/our_target = GLOB.deathmatch_game.modifiers
	for(var/deathmatch_mod in modifiers.Copy())
		our_target[deathmatch_mod].on_map_changed(src)
	reset_ready()
	return TRUE

/datum/deathmatch_lobby/proc/reset_ready()
	for(var/key in players)
		var/list/info = players[key]
		info["ready"] = FALSE
		if(!(info[LOADOUT_KEY] in loadouts))
			info[LOADOUT_KEY] = loadouts[1]

/datum/deathmatch_lobby/proc/on_arena_deleted()
	SIGNAL_HANDLER
	GLOB.deathmatch_game.remove_lobby(host)

/datum/deathmatch_lobby/proc/clear_reservation()
	if(!location)
		return
	UnregisterSignal(location, COMSIG_QDELETING)
	if(modifiers_started)
		var/list/datum/deathmatch_modifier/our_target = GLOB.deathmatch_game.modifiers
		for(var/modpath in modifiers)
			our_target[modpath].on_end_game(src)
		modifiers_started = FALSE
	QDEL_LIST(player_spawns)
	map.release_arena(location)
	location = null

/datum/deathmatch_lobby/Topic(href, href_list) //This handles the chat Join button href, supposedly
	var/mob/dead/observer/ghost = usr
	if(!istype(ghost))
		return
	if(href_list["join"])
		join(ghost)

/datum/deathmatch_lobby/ui_state(mob/user)
	return GLOB.observer_state

/datum/deathmatch_lobby/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, null)
	if(!ui)
		ui = new(user, src, "DeathmatchLobby")
		ui.open()

/datum/deathmatch_lobby/ui_static_data(mob/user)
	. = list()
	.["maps"] = list()
	for(var/map_key in GLOB.deathmatch_game.maps)
		.["maps"] += map_key
	.["maps"] = sort_list(.["maps"])

/datum/deathmatch_lobby/ui_data(mob/user)
	var/list/data = list()
	var/is_player = !isnull(players[user.ckey])
	var/is_host = (user.ckey == host)
	var/is_admin = check_rights_for(user.client, R_ADMIN)
	var/has_auth = (is_host || is_admin)

	data["active_mods"] = ("Модификаторы не выбраны")
	data["admin"] = (is_admin)
	data["host"] = (is_host)
	data["loadouts"] = list("Случайно")

	for(var/datum/outfit/deathmatch_loadout/loadout as anything in loadouts)
		data["loadouts"] += loadout::display_name

	data["map"] = list()
	data["map"]["name"] = map.name
	data["map"]["desc"] = map.desc
	data["map"]["time"] = map.automatic_gameend_time
	data["map"]["min_players"] = map.min_players
	data["map"]["max_players"] = map.max_players

	data["mod_menu_open"] = mod_menu_open
	data["modifiers"] = has_auth ? get_modifier_list(has_auth, mod_menu_open) : list()
	data["observers"] = get_members(observers)
	data["players"] = get_members(players)
	data["playing"] = playing
	data["loading"] = playing == DEATHMATCH_PRE_PLAYING
	data["self"] = user.ckey

	if(length(modifiers))
		var/list/mod_names = list()
		for(var/datum/deathmatch_modifier/modpath as anything in modifiers)
			mod_names += modpath::name
		data["active_mods"] = "Выбранные модификаторы: [russian_list(mod_names)]"

	if(is_player && !isnull(players[user.ckey][LOADOUT_KEY]))
		var/datum/outfit/deathmatch_loadout/loadout = players[user.ckey][LOADOUT_KEY]
		data["loadoutdesc"] = loadout::desc
	else
		data["loadoutdesc"] = "Вы наблюдатель! Вас перебросит на арену в момент начала раунда."

	return data

/datum/deathmatch_lobby/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(. || QDELETED(src) || !isobserver(usr) || !usr.client)
		return FALSE

	var/key = usr.ckey
	var/list/info = players[key] || observers[key]
	var/is_admin = check_rights_for(usr.client, R_ADMIN)
	if((!info || info[MOB_KEY] != usr) && !is_admin)
		return FALSE
	if(action == "leave_game" && info && (!playing || observers[key]))
		ui.close()
		leave(key)
		GLOB.deathmatch_game.ui_interact(usr)
		return TRUE
	if(playing)
		return FALSE

	switch(action)
		if("observe")
			return toggle_observer(key)
		if("ready")
			if(!players[key])
				return FALSE
			info["ready"] = !info["ready"]
			if(all_ready())
				start_game()
			return TRUE
		if("change_loadout")
			if(!players[key] || params["player"] != key)
				return FALSE
			var/choice = params["loadout"]
			if(choice == "Случайно")
				info[LOADOUT_KEY] = pick(loadouts)
				info["ready"] = FALSE
				return TRUE
			for(var/datum/outfit/deathmatch_loadout/loadout as anything in loadouts)
				if(choice == loadout::display_name)
					info[LOADOUT_KEY] = loadout
					info["ready"] = FALSE
					return TRUE
			return FALSE

	if(key != host && !is_admin)
		return FALSE
	switch(action)
		if("start_game")
			return start_game()
		if("host")
			if(params["func"] == "change_map")
				return change_map(params["map"])
			var/target = params["id"]
			if(!istext(target) || target == key)
				return FALSE
			var/list/target_info = players[target] || observers[target]
			if(!target_info)
				return FALSE
			switch(params["func"])
				if("Выгнать")
					var/mob/member = target_info[MOB_KEY]
					var/datum/tgui/member_ui = SStgui.get_open_ui(member, src)
					member_ui?.close()
					leave(target)
					if(isobserver(member) && member.client && member.ckey == target)
						GLOB.deathmatch_game.ui_interact(member)
					return TRUE
				if("Сделать хостом")
					return GLOB.deathmatch_game.passoff_lobby(host, target)
				if("Переключить наблюдение")
					return toggle_observer(target)
		if("open_mod_menu", "exit_mod_menu")
			mod_menu_open = action == "open_mod_menu"
			return TRUE
		if("toggle_modifier")
			if(!istext(params["modpath"]))
				return FALSE
			var/modpath = text2path(params["modpath"])
			if(!ispath(modpath, /datum/deathmatch_modifier))
				return FALSE
			var/datum/deathmatch_modifier/modifier = GLOB.deathmatch_game.modifiers[modpath]
			if(!modifier)
				return FALSE
			if(modpath in modifiers)
				unselect_modifier(modifier)
			else if(modifier.selectable(src))
				select_modifier(modifier)
			else
				return FALSE
			reset_ready()
			return TRUE
		if("admin")
			if(is_admin && params["func"] == "Force start")
				log_admin("[key_name(usr)] force started deathmatch lobby [host].")
				return start_game(TRUE)
	return FALSE

/// Selects the passed modifier.
/datum/deathmatch_lobby/proc/select_modifier(datum/deathmatch_modifier/modifier)
	modifier.on_select(src)
	modifiers += modifier.type

/// Deselects the passed modifier.
/datum/deathmatch_lobby/proc/unselect_modifier(datum/deathmatch_modifier/modifier)
	modifier.unselect(src)
	modifiers -= modifier.type

/datum/deathmatch_lobby/ui_close(mob/user)
	. = ..()
	if(user.ckey == host)
		mod_menu_open = FALSE

/// Helper proc to get modifier data
/datum/deathmatch_lobby/proc/get_modifier_list(has_auth, mod_menu_open)
	var/list/modifier_list = list()

	if(!mod_menu_open)
		return modifier_list

	var/list/our_modifiers = GLOB.deathmatch_game.modifiers
	for(var/modpath in our_modifiers)
		var/datum/deathmatch_modifier/mod = our_modifiers[modpath]

		UNTYPED_LIST_ADD(modifier_list, list(
			"name" = mod.name,
			"desc" = mod.description,
			"modpath" = "[modpath]",
			"loadout_mod" = mod.loadout_mod,
			"selected" = (modpath in modifiers),
			"selectable" = has_auth && mod.selectable(src),
		))

	return modifier_list


/// Rendering must never evict a member or destroy the lobby being rendered.
/datum/deathmatch_lobby/proc/get_members(list/members)
	var/list/result = list()
	for(var/key in members)
		var/list/info = members[key]
		var/list/entry = list("key" = key, "host" = (key == host))
		if(members == players)
			var/datum/outfit/deathmatch_loadout/loadout = info[LOADOUT_KEY]
			entry[LOADOUT_KEY] = loadout::display_name
			entry["ready"] = info["ready"]
		result += list(entry)
	return result

#undef MOB_KEY
#undef LOADOUT_KEY
