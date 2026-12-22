/datum/deathmatch_controller
	/// Assoc list of all lobbies (ckey = lobby)
	var/list/datum/deathmatch_lobby/lobbies = list()
	/// All deathmatch map templates
	var/list/datum/lazy_template/deathmatch/maps = list()
	/// All loadouts
	var/list/datum/outfit/loadouts
	/// All modifiers
	var/list/datum/deathmatch_modifier/modifiers

/datum/deathmatch_controller/New()
	. = ..()
	if(GLOB.deathmatch_game)
		qdel(src)
		CRASH("A deathmatch controller already exists.")
	GLOB.deathmatch_game = src

	for(var/datum/lazy_template/deathmatch/template as anything in subtypesof(/datum/lazy_template/deathmatch))
		var/map_name = initial(template.name)
		maps[map_name] = GLOB.lazy_templates[initial(template.key)]
	loadouts = subtypesof(/datum/outfit/deathmatch_loadout)
	modifiers = sortTim(init_subtypes_w_path_keys(/datum/deathmatch_modifier), GLOBAL_PROC_REF(cmp_deathmatch_mods), associative = TRUE)

/datum/deathmatch_controller/proc/create_new_lobby(mob/host)
	if(!isobserver(host) || !host.client || lobbies[host.ckey] || find_lobby_by_user(host.ckey))
		return
	var/datum/deathmatch_lobby/lobby = new(host)
	lobbies[host.ckey] = lobby
	lobby.ui_interact(host)
	for(var/mob/dead/observer/ghost in GLOB.player_list)
		if(ghost.client?.prefs?.minigames_notifications)
			to_chat(ghost, span_ghostalert("Открыто новое лобби дезматча. <a href='byond://?src=[lobby.UID()];join=1'>Подключиться</a>"))

/datum/deathmatch_controller/proc/remove_lobby(ckey)
	var/datum/deathmatch_lobby/lobby = lobbies[ckey]
	lobbies -= ckey
	qdel(lobby)

/datum/deathmatch_controller/proc/passoff_lobby(host, new_host)
	var/datum/deathmatch_lobby/lobby = lobbies[host]
	if(!lobby || lobbies[new_host] || !(lobby.players[new_host] || lobby.observers[new_host]))
		return FALSE
	lobbies -= host
	lobby.host = new_host
	lobbies[new_host] = lobby
	return TRUE

/datum/deathmatch_controller/ui_state(mob/user)
	return GLOB.observer_state

/datum/deathmatch_controller/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, null)
	if(!ui)
		ui = new(user, src, "DeathmatchPanel")
		ui.open()

/datum/deathmatch_controller/ui_data(mob/user)
	. = ..()
	.["lobbies"] = list()
	.["hosting"] = FALSE
	.["admin"] = check_rights_for(user.client, R_ADMIN)
	var/target_ckey = user.ckey
	for(var/ckey in lobbies)
		var/datum/deathmatch_lobby/lobby = lobbies[ckey]
		if(target_ckey == ckey)
			.["hosting"] = TRUE
		if(lobby.observers[target_ckey] || lobby.players[target_ckey])
			.["playing"] = ckey
		.["lobbies"] += list(list(
			name = ckey,
			players = lobby.players.len,
			max_players = initial(lobby.map.max_players),
			map = initial(lobby.map.name),
			playing = lobby.playing
		))

/datum/deathmatch_controller/proc/find_lobby_by_user(ckey)
	for(var/lobbykey in lobbies)
		var/datum/deathmatch_lobby/lobby = lobbies[lobbykey]
		if(lobby.players[ckey] || lobby.observers[ckey])
			return lobby

/datum/deathmatch_controller/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(. || !isobserver(usr) || !usr.client)
		return

	switch(action)
		if("host")
			if(find_lobby_by_user(usr.ckey))
				return
			if(!SSticker.HasRoundStarted())
				tgui_alert(usr, "Раунд еще не начался!")
				return
			ui.close()
			create_new_lobby(usr)
			return TRUE
		if("join", "spectate")
			var/id = params["id"]
			if(!istext(id))
				return FALSE
			var/datum/deathmatch_lobby/chosen_lobby = lobbies[id]
			return chosen_lobby?.join(usr, action == "spectate")
		if("admin")
			if(!check_rights(R_ADMIN))
				message_admins("[usr.key] has attempted to use admin functions in the deathmatch panel!")
				log_admin("[key_name(usr)] tried to use the deathmatch panel admin functions without authorization.")
				return
			var/lobby = params["id"]
			if(!istext(lobby) || !lobbies[lobby])
				return FALSE
			switch(params["func"])
				if("Закрыть лобби")
					remove_lobby(lobby)
					log_admin("[key_name(usr)] removed deathmatch lobby [lobby].")
					return TRUE
				if("Просмотр")
					lobbies[lobby].ui_interact(usr)
