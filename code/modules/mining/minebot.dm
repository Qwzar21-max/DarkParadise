GLOBAL_LIST_EMPTY(active_minebots)

#define MINEBOT_OPERATOR_LIMIT 15

/// Count deployed units, including powered-down and piloted bots. A new body
/// must not give the same account a second fleet.
/proc/minebot_slot_available(mob/owner, mob/user, mob/living/simple_animal/hostile/mining_drone/exclude)
	var/owner_key = owner.ckey || ckey(owner.mind?.key)
	var/count = 0
	for(var/mob/living/simple_animal/hostile/mining_drone/bot as anything in GLOB.active_minebots)
		if(bot == exclude || QDELETED(bot) || bot.stat == DEAD)
			continue
		if((owner_key && bot.operator_ckey == owner_key) || bot.operator_ref?.resolve() == owner || (owner.mind && bot.operator_mind?.resolve() == owner.mind))
			if(++count >= MINEBOT_OPERATOR_LIMIT)
				to_chat(user, span_warning("Синхронизация отклонена. Все [MINEBOT_OPERATOR_LIMIT] частот блюспейс-передатчика оператора заняты. Подключение ещё одного бота вызовет помехи в сети управления."))
				return FALSE
	return TRUE

#undef MINEBOT_OPERATOR_LIMIT

/**********************Mining drone**********************/
/mob/living/simple_animal/hostile/mining_drone
	name = "nanotrasen minebot"
	desc = "Автономный шахтёрский бот с кинетическим акселератором и отсеком для руды. Распознаёт голос владельца. Корпус можно отремонтировать сварочным аппаратом."
	wander = FALSE
	ranged = TRUE
	gender = NEUTER
	icon = 'icons/obj/aibots.dmi'
	icon_state = "mining_drone"
	icon_living = "mining_drone"
	status_flags = CANSTUN|CANWEAKEN|CANKNOCKDOWN|CANPUSH
	faction = list("neutral")
	atmos_requirements = list("min_oxy" = 0, "max_oxy" = 0, "min_tox" = 0, "max_tox" = 0, "min_co2" = 0, "max_co2" = 0, "min_n2" = 0, "max_n2" = 0)
	move_to_delay = 10
	health = 125
	maxHealth = 125
	melee_damage_lower = 15
	melee_damage_upper = 15
	obj_damage = 10
	environment_smash = 0
	check_friendly_fire = TRUE
	stop_automated_movement_when_pulled = TRUE
	attacktext = "сверлит"
	attack_sound = 'sound/weapons/circsawhit.ogg'
	sentience_type = SENTIENCE_MINEBOT
	speak_emote = list("констатирует")
	healable = FALSE
	loot = list(/obj/effect/decal/cleanable/blood/gibs/robot)
	del_on_death = TRUE
	light_system = OVERLAY_LIGHT
	light_range = 6
	light_on = TRUE
	weather_immunities = list(TRAIT_ASHSTORM_IMMUNE)
	var/datum/weakref/operator_ref
	var/datum/weakref/operator_mind
	var/operator_ckey
	var/list/modules = list()
	var/module_limit = 3
	var/datum/wires/minebot/circuit
	var/service_open = FALSE
	var/datum/weakref/authorized_tech
	var/next_repair = 0
	var/next_alert = 0
	var/next_rescue = 0
	var/obj/item/radio/headset/headset_cargo/transmitter
	var/callsign
	var/team = 0
	var/list/priorities = list("rock_diamond" = 2, "rock_bscrystal" = 2, "rock_gold" = 2)
	var/list/visited = list()
	var/list/hazards = list()
	var/next_combat_move = 0
	var/next_route = 0
	var/turf/delivery_point
	var/turf/resume_point
	var/delivery_phase
	var/rescuing = FALSE
	var/turf/rescue_destination
	var/next_effect = 0
	var/unit_id
	var/order = "wander"
	var/stance = "defensive"
	var/turf/anchor_point
	var/turf/home
	var/expanded_collector = FALSE
	var/boosted_drive = FALSE
	var/ore_scanner = FALSE
	var/next_scan_pulse = 0
	var/next_drill_attack = 0
	var/auto_collect = TRUE
	var/next_decision = 0
	var/atom/work_target
	/// Hardness before the last mining shot. An unchanged value means we missed.
	var/shot_hardness
	var/list/route
	var/turf/destination
	var/list/unreachable = list()
	var/path_pending = FALSE
	var/formation_distance = 4
	var/activity
	var/obj/item/gun/energy/kinetic_accelerator/minebot/stored_gun

/mob/living/simple_animal/hostile/mining_drone/get_ru_names()
	return alist(
		NOMINATIVE = "шахтёрский бот",
		GENITIVE = "шахтёрского бота",
		DATIVE = "шахтёрскому боту",
		ACCUSATIVE = "шахтёрский бот",
		INSTRUMENTAL = "шахтёрским ботом",
		PREPOSITIONAL = "шахтёрском боте",
	)

/mob/living/simple_animal/hostile/mining_drone/advanced
	module_limit = 5
	name = "Nanotrasen Minebot Mk II"
	desc = "Шахтёрский бот второго поколения. Под синей обшивкой установлен расширенный блок модификаций кинетического акселератора."
	// Shift the copper panels towards steel blue while retaining neutral tracks.
	color = list(
		0.10, 0.40, 1.10, 0,
		0.15, 0.60, -0.10, 0,
		0.75, 0, 0, 0,
		0, 0, 0, 1,
		0, 0, 0, 0,
	)

/mob/living/simple_animal/hostile/mining_drone/advanced/get_ru_names()
	return alist(
		NOMINATIVE = "улучшенный шахтёрский бот",
		GENITIVE = "улучшенного шахтёрского бота",
		DATIVE = "улучшенному шахтёрскому боту",
		ACCUSATIVE = "улучшенного шахтёрского бота",
		INSTRUMENTAL = "улучшенным шахтёрским ботом",
		PREPOSITIONAL = "улучшенном шахтёрском боте",
	)

/mob/living/simple_animal/hostile/mining_drone/advanced/Initialize(mapload, mob/operator)
	. = ..()
	stored_gun.max_mod_capacity = 150

/mob/living/simple_animal/hostile/mining_drone/Initialize(mapload, mob/operator)
	. = ..()
	stored_gun = new(src)
	circuit = new(src)
	GLOB.active_minebots += src
	var/static/serial = 0
	unit_id = "Minebot-[++serial]"
	if(operator && !bind_operator(operator))
		return INITIALIZE_HINT_QDEL
	anchor_point = get_turf(src)
	home = anchor_point
	become_hearing_sensitive(INNATE_TRAIT)
	var/static/list/loc_connections = list(COMSIG_ATOM_ENTERED = PROC_REF(yield_tile))
	AddElement(/datum/element/connect_loc, loc_connections)
	START_PROCESSING(SSfastprocess, src)
	var/static/list/action_paths = list(
		/datum/action/innate/minedrone/toggle_light,
		/datum/action/innate/minedrone/toggle_meson_vision,
		/datum/action/innate/minedrone/toggle_mode,
		/datum/action/innate/minedrone/dump_ore,
	)
	for(var/action_path in action_paths)
		var/datum/action/act = new action_path
		act.Grant(src)
	set_activity("ожидание")

/mob/living/simple_animal/hostile/mining_drone/Destroy()
	GLOB.active_minebots -= src
	STOP_PROCESSING(SSfastprocess, src)
	work_target = null
	route = null
	unreachable = null
	QDEL_NULL(circuit)
	QDEL_NULL(transmitter)
	QDEL_NULL(stored_gun)
	return ..()

/mob/living/simple_animal/hostile/mining_drone/ComponentInitialize()
	AddComponent( \
		/datum/component/animal_temperature, \
		minbodytemp = 0, \
	)

/mob/living/simple_animal/hostile/mining_drone/emp_act(severity)
	. = ..()
	adjustHealth(100 / severity)
	to_chat(src, span_userdanger("ВНИМАНИЕ: Обнаружен ЭМИ, системы повреждены!"))
	visible_message(span_warning("[DECLENT_RU_CAP(src, NOMINATIVE)] яростно трещит и искрит!"))

/mob/living/simple_animal/hostile/mining_drone/sentience_act()
	..()
	can_have_ai = TRUE

/mob/living/simple_animal/hostile/mining_drone/Login()
	. = ..()
	clear_task()
	auto_collect = TRUE
	set_activity("ручное управление")
	to_chat(src, span_notice("Клик по породе или фауне — выстрел. Клик по руде рядом — подбор. Автосбор переключается на панели действий."))

/mob/living/simple_animal/hostile/mining_drone/Logout()
	. = ..()
	auto_collect = TRUE
	set_activity("ожидание")

/mob/living/simple_animal/hostile/mining_drone/examine(mob/user)
	. = ..()
	if(health < maxHealth)
		if(health >= maxHealth * 0.5)
			. += span_warning("[GEND_HE_SHE_CAP(src)] выгляд[PLUR_IT_YAT(src)] слегка помято.")
		else
			. += span_boldwarning("[GEND_HE_SHE_CAP(src)] выгляд[PLUR_IT_YAT(src)] серьёзно повреждённо!")
	. += span_notice("[unit_id] • [activity] • приказ: [order] • [stance]. Руды: [ore_count()]. Сбор: [expanded_collector ? "3×3" : "1×1"].")
	. += span_notice("Корпусные модули ([length(modules)]/[module_limit]): [length(modules) ? jointext(module_names(), ", ") : "нет"].")
	if(service_open)
		. += span_notice("Панель открыта. Для обслуживания предъявите ID-карту. Мультитул позволяет сменить оператора, монтировка — извлечь модуль.")
	if(stored_gun?.max_mod_capacity)
		. += "Свободная ёмкость акселератора: <b>[stored_gun.get_remaining_mod_capacity()]% из [stored_gun.max_mod_capacity]%</b>."
		for(var/A in stored_gun.get_modkits())
			var/obj/item/borg/upgrade/modkit/M = A
			. += span_notice("Установлен [M.declent_ru(NOMINATIVE)], занимающий <b>[M.cost]%</b> ёмкости.")

/mob/living/simple_animal/hostile/mining_drone/attackby(obj/item/I, mob/user, list/modifiers)
	if(service_open && istype(I, /obj/item/card/id))
		var/obj/item/card/id/card = I
		if(card.registered_name == user.real_name && (!operator_ref?.resolve() || user == operator_ref?.resolve() || circuit.is_cut(WIRE_IDSCAN)))
			authorized_tech = WEAKREF(user)
			balloon_alert(user, "доступ разрешён")
		else
			balloon_alert(user, "доступ запрещён")
		return ATTACK_CHAIN_BLOCKED_ALL
	if(istype(I, /obj/item/borg/upgrade/modkit))
		I.melee_attack_chain(user, stored_gun, modifiers)
		return ATTACK_CHAIN_BLOCKED_ALL

	return ..()

/mob/living/simple_animal/hostile/mining_drone/crowbar_act(mob/user, obj/item/I)
	if(user.a_intent != INTENT_HELP)
		return
	. = TRUE
	if(!I.tool_start_check(src, user, 0))
		return
	if(service_open)
		remove_module(user)
		return
	I.melee_attack_chain(user, stored_gun)

/mob/living/simple_animal/hostile/mining_drone/welder_act(mob/user, obj/item/I)
	if(user.a_intent != INTENT_HELP)
		return
	. = TRUE
	if(health == maxHealth)
		to_chat(user, span_notice("[DECLENT_RU_CAP(src, NOMINATIVE)] не требует ремонта!"))
		return
	if(!I.tool_use_check(user, 1))
		return
	if(AIStatus == AI_ON && !(order in list("stop", "stay", "shutdown")))
		to_chat(user, span_notice("[DECLENT_RU_CAP(src, NOMINATIVE)] слишком активно двигается для ремонта!"))
		return
	WELDER_ATTEMPT_REPAIR_MESSAGE
	if(I.use_tool(src, user, 15, TRUE, volume = I.tool_volume) && health != maxHealth)
		adjustBruteLoss(-20)
		WELDER_REPAIR_SUCCESS_MESSAGE
	return

/mob/living/simple_animal/hostile/mining_drone/death(gibbed)
	if(stat == DEAD || QDELETED(src))
		return FALSE
	if(/obj/item/mine_bot_upgrade/beacon in modules)
		send_distress("Авария корпуса. Последние координаты: [x], [y].")
	notify_operator("Сигнал потерян. Последние координаты: [x], [y].")
	if(gibbed || !get_turf(src))
		DropOre(FALSE)
	else
		var/obj/structure/minebot_wreck/wreck = new(get_turf(src))
		wreck.store_bot(src)
	deathmessage = "с треском отключается!"
	return ..()

/mob/living/simple_animal/hostile/mining_drone/CanAllowThrough(atom/movable/mover, border_dir)
	. = ..()

	if(isliving(mover) && yields_to(mover))
		return TRUE

	if(istype(mover, /obj/projectile/kinetic))
		var/obj/projectile/kinetic/projectile = mover
		if(projectile.kinetic_gun)
			for(var/obj/item/borg/upgrade/modkit/minebot_passthrough/MK in projectile.kinetic_gun.get_modkits())
				return TRUE

	if(istype(mover, /obj/projectile/destabilizer))
		return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/ore_count()
	. = 0
	for(var/obj/item/stack/ore/ore in contents)
		. += ore.amount

/mob/living/simple_animal/hostile/mining_drone/proc/CollectOre()
	for(var/obj/item/stack/ore/ore in range(expanded_collector ? 1 : 0, src))
		if(collectible(ore) && (ore.loc == loc || Adjacent(ore)))
			ore.forceMove(src)

/mob/living/simple_animal/hostile/mining_drone/proc/DropOre(message = TRUE, turf/output)
	auto_collect = FALSE
	if(!output)
		output = drop_location()
	if(ore_count())
		new /obj/effect/temp_visual/minebot_unload(output)
	if(message)
		to_chat(src, span_notice("Автосбор выключен. Выгружено руды: [ore_count()]."))
	for(var/obj/item/stack/ore/ore in contents)
		ore.forceMove(output)

/mob/living/simple_animal/hostile/mining_drone/proc/set_activity(new_activity)
	if(activity == new_activity)
		return
	activity = new_activity
	icon_state = activity == "бой" ? "mining_drone_offense" : "mining_drone"
	switch(activity)
		if("бой")
			set_light_color("#ff4949")
		if("отступление")
			set_light_color("#ff872e")
		if("добыча", "сбор")
			set_light_color("#ffdb53")
		if("ручное управление")
			set_light_color("#cc88ff")
		if("следование")
			set_light_color("#64bcff")
		else
			set_light_color("#86ff98")

/mob/living/simple_animal/hostile/mining_drone/proc/clear_task()
	work_target = null
	shot_hardness = null
	route = null
	destination = null

/mob/living/simple_animal/hostile/mining_drone/Hear(atom/movable/speaker, datum/language/message_language, raw_message, radio_freq, radio_freq_name, radio_freq_color, list/spans, list/message_mods = list(), message_range = 0)
	. = ..()
	if(circuit.is_cut(WIRE_MAIN_POWER1) || radio_freq || !speaker || speaker != operator_ref?.resolve() || !isturf(loc) || speaker.z != z || get_dist(src, speaker) > message_range)
		return
	var/command = lowertext(trim(raw_message))
	command = replacetext(command, regex("\[.!?\]+$", "g"), "")
	if(callsign && findtext(command, "[lowertext(callsign)], ") == 1)
		command = trim(copytext(command, length(callsign) + 2))
	else if(findtext(command, "[lowertext(unit_id)], ") == 1)
		command = trim(copytext(command, length(unit_id) + 2))
	receive_order(speaker, command)

/mob/living/simple_animal/hostile/mining_drone/proc/receive_order(mob/operator, command)
	if(!operator || operator != operator_ref?.resolve() || stat != CONSCIOUS)
		return
	var/static/list/aliases = list(
		"за мной" = "follow me", "копай" = "mine", "стоп" = "stop", "выгрузи" = "drop",
		"стой" = "stay", "ко мне" = "come here", "собирай" = "collect", "охраняй" = "guard",
		"защищай меня" = "protect me", "отступай" = "retreat", "гуляй" = "wander",
		"статус" = "status", "помощь" = "help", "копай здесь" = "mine here", "домой" = "return",
		"доставь" = "deliver", "база" = "set home", "сбор" = "regroup", "разойдись" = "spread out",
		"агрессивный" = "aggressive", "защитный" = "defensive", "пассивный" = "passive", "выключись" = "shutdown",
	)
	if(aliases[command])
		command = aliases[command]
	var/static/list/orders = list("follow me", "mine", "stop", "stay", "come here", "collect", "guard", "protect me", "retreat", "wander", "mine here", "return", "regroup", "shutdown")
	var/static/list/settings = list("aggressive", "defensive", "passive", "spread out", "set home", "drop", "deliver")
	if(command == "help")
		to_chat(operator, span_notice("[unit_id] • [jointext(orders, ", ")], [jointext(settings, ", ")], status. Пример: [unit_id], mine"))
		return
	if(command == "status")
		to_chat(operator, span_notice("[unit_id] • [activity], [order], [stance]. Корпус: [health]/[maxHealth]. Руды: [ore_count()]."))
		return
	if(!(command in orders) && !(command in settings))
		return
	if(client)
		to_chat(src, span_notice("[operator] передаёт приказ: [command]."))
		to_chat(operator, span_notice("[unit_id] • приказ передан пилоту."))
		return
	if(command in orders)
		end_rescue()
		cancel_delivery()
		clear_task()
		unreachable.Cut()
		order = command
		anchor_point = get_turf(src)
		auto_collect = (order in list("mine", "mine here", "collect"))
		if(order != "shutdown" && !light_on)
			set_light_on(TRUE)
		if(order == "regroup")
			formation_distance = 4
		set_activity(order == "shutdown" ? "отключён" : "ожидание")
		if(order == "shutdown")
			set_light_on(FALSE)
	else
		switch(command)
			if("deliver")
				if(!begin_delivery())
					return
			if("drop")
				cancel_delivery()
				DropOre()
				if(order in list("mine", "mine here", "collect"))
					clear_task()
					order = "stop"
					set_activity("ожидание")
			if("set home")
				home = get_turf(src)
				delivery_point = home
			if("spread out")
				formation_distance = 8
			else
				stance = command
	to_chat(operator, span_notice("[unit_id] • принято: [command]."))

// Use the same safety checks for digging, fighting and player clicks.
/mob/living/simple_animal/hostile/mining_drone/CheckFriendlyFire(atom/aim)
	var/list/mods = stored_gun.get_modkits()
	var/pass_bots = locate(/obj/item/borg/upgrade/modkit/minebot_passthrough) in mods
	var/turf/end = get_turf(aim)
	for(var/turf/tile as anything in get_line(src, end))
		if(istype(tile, /turf/simulated/mineral/gibtonite) || (tile != end && tile.density))
			return TRUE
		for(var/mob/living/bystander in tile)
			if(bystander == src || (pass_bots && istype(bystander, /mob/living/simple_animal/hostile/mining_drone)))
				continue
			if(!hostile_fauna(bystander))
				return TRUE
	for(var/obj/item/borg/upgrade/modkit/aoe/blast in mods)
		if(blast.turf_aoe && (locate(/turf/simulated/mineral/gibtonite) in range(1, end)))
			return TRUE
		if(!blast.modifier)
			continue
		for(var/mob/living/nearby in range(1, end))
			if(nearby != src && !hostile_fauna(nearby))
				return TRUE
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/proc/accelerator_range()
	. = /obj/projectile/kinetic::range
	for(var/obj/item/borg/upgrade/modkit/range/extension in stored_gun.get_modkits())
		. += extension.modifier

/mob/living/simple_animal/hostile/mining_drone/OpenFire(atom/aim, params)
	if(!circuit || circuit.is_cut(WIRE_MAIN_POWER1) || circuit.is_cut(WIRE_FOCUS) || !aim || aim == src || istype(aim, /mob/living/simple_animal/hostile/mining_drone) || !isturf(loc) || !stored_gun || stat || GLOB.pacifism_after_gt || HAS_TRAIT(src, TRAIT_PACIFISM))
		return FALSE
	var/turf/end = get_turf(aim)
	if(!end || end.z != z || CheckFriendlyFire(aim))
		if(client)
			balloon_alert(src, "линия огня занята!")
		return FALSE
	if(!stored_gun.can_shoot(src))
		return FALSE
	dir = get_dir(src, end)
	return stored_gun.fast_fire(aim, src)

/mob/living/simple_animal/hostile/mining_drone/RangedAttack(atom/aim, params)
	return OpenFire(aim, params)

/mob/living/simple_animal/hostile/mining_drone/OnUnarmedAttack(atom/aim, proximity_flag, list/modifiers)
	if(istype(aim, /obj/item/stack/ore) && isturf(aim.loc) && Adjacent(aim))
		var/obj/item/stack/ore/ore = aim
		if(ore.anchored)
			return FALSE
		ore.forceMove(src)
		return TRUE
	if(ismineralturf(aim) || isliving(aim))
		return OpenFire(aim)
	return ..()

/mob/living/simple_animal/hostile/mining_drone/Moved(atom/old_loc, movement_dir, forced, list/old_locs, momentum_change = TRUE)
	. = ..()
	if(isturf(loc) && visited)
		visited[loc] = world.time + 30 SECONDS
		if(length(visited) > 48)
			visited.Cut(1, 2)
	if(auto_collect && !rescuing && !delivery_phase && isturf(loc) && !stat && (client || (order in list("mine", "mine here", "collect"))))
		CollectOre()

// NPC Pool runs too infrequently for a three-tile weapon. Keep movement and
// decisions on one clock, including after a projectile hits the drone.
/mob/living/simple_animal/hostile/mining_drone/handle_automated_action()
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/FindTarget(list/possible_targets)
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/Goto(target, delay, minimum_distance, timeout)
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/proc/safe_ground(turf/tile, emergency = FALSE)
	return tile && (emergency || !dangerous(tile)) && tile.z == z && !tile.density && !islava(tile) && !ischasm(tile) && !is_space_or_openspace(tile)

/mob/living/simple_animal/hostile/mining_drone/proc/safe_step(turf/tile, emergency = FALSE)
	if(circuit.is_cut(WIRE_MOTOR1) || !safe_ground(tile, emergency) || get_dist(src, tile) != 1 || traffic_blocked(tile))
		return FALSE
	if(!step_with_glide(tile, get_dir(src, tile)))
		return FALSE
	// Only shorten the interval after a successful step, not while drilling.
	if(boosted_drive)
		next_decision = world.time + move_to_delay
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/steer(atom/away_from)
	var/list/directions = shuffle(GLOB.alldirs)
	for(var/direction in directions)
		var/turf/tile = get_step(src, direction)
		if(!tile || (away_from && get_dist(tile, away_from) <= get_dist(src, away_from)))
			continue
		if(safe_step(tile, !!away_from))
			route = null
			return TRUE
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/proc/plan_route(turf/goal, distance, turf/blocked)
	set waitfor = FALSE
	path_pending = TRUE
	var/turf/origin = loc
	var/list/new_route = get_path_to(src, goal, access = get_access(), max_distance = 100, mintargetdist = distance, exclude = blocked, diagonal_handling = DIAGONAL_REMOVE_CLUNKY)
	path_pending = FALSE
	if(QDELETED(src) || destination != goal || client || loc != origin)
		return
	if(length(new_route))
		route = new_route
		next_decision = world.time
	else if(work_target && get_turf(work_target) == goal)
		reject_goal(goal)
	else
		unreachable[goal] = world.time + 1 SECONDS
		set_activity("нет маршрута")

/mob/living/simple_animal/hostile/mining_drone/proc/reject_goal(turf/goal)
	if(goal)
		unreachable[goal] = world.time + 8 SECONDS
	clear_task()

/// Search nearby floor space for a free position around the operator. Other
/// drones are obstacles. If every approach is occupied, close up behind them.
/mob/living/simple_animal/hostile/mining_drone/proc/follow_step(turf/goal)
	var/static/list/cardinal_steps = list(NORTH, SOUTH, EAST, WEST)
	var/datum/can_pass_info/pass_info = new(src, get_access())
	var/list/queue = list(loc)
	var/list/previous = list()
	previous[loc] = loc
	var/turf/waiting_spot
	var/best_distance = INFINITY
	var/index = 1
	while(index <= length(queue) && index <= 64)
		var/turf/current = queue[index++]
		if(current != goal && current.Adjacent(goal))
			waiting_spot = current
			break
		for(var/direction in cardinal_steps)
			var/turf/tile = get_step(current, direction)
			if(!safe_ground(tile) || tile == goal || previous[tile] || current.LinkBlockedWithAccess(tile, pass_info))
				continue
			var/mob/living/simple_animal/hostile/mining_drone/other = locate() in tile
			if(other && !other.yields_to(src))
				var/distance = get_dist_euclidean(current, goal)
				if(other.order == "follow me" && other.operator_ref?.resolve() == operator_ref?.resolve() && get_dist_euclidean(other, goal) < distance && distance < best_distance)
					waiting_spot = current
					best_distance = distance
				continue
			previous[tile] = current
			queue += tile
	if(!waiting_spot)
		return FALSE
	if(waiting_spot == loc)
		return TRUE
	// Keep the full detour so a step away from the owner isn't undone next tick.
	route = list()
	while(previous[waiting_spot] != loc)
		route.Insert(1, waiting_spot)
		waiting_spot = previous[waiting_spot]
	if(safe_step(waiting_spot))
		return TRUE
	route = null
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/proc/navigate_to_goal(atom/goal, distance = 1)
	var/turf/end = get_turf(goal)
	if(!end || end.z != z || path_pending || unreachable[end] > world.time)
		return
	var/following = order == "follow me" && activity == "следование"
	var/remaining = get_dist(src, end)
	if(remaining <= distance && (distance != 1 || Adjacent(end)) && (!following || loc != end))
		route = null
		destination = null
		return
	// Keep following the detour while the operator moves a few tiles.
	if(destination != end && (!following || !destination || get_dist(end, destination) > 5))
		route = null
	var/turf/blocked
	if(length(route))
		var/turf/next_tile = route[1]
		if(drive_route(end))
			return
		if(next_tile && next_tile != end && get_dist(src, next_tile) == 1)
			blocked = next_tile
		route = null
	destination = end
	var/turf/direct = get_step(src, get_dir(src, end))
	if(direct && direct != blocked && (!following || direct != end) && get_dist(direct, end) < remaining && (safe_step(direct) || waiting_for_door(direct)))
		return
	if(following && remaining <= 7 && direct && (locate(/mob/living/simple_animal/hostile/mining_drone) in direct) && follow_step(end))
		return
	if(world.time < next_route)
		return
	next_route = world.time + 0.5 SECONDS
	var/dig = is_mining_level(z) && !pulling && !circuit.is_cut(WIRE_FOCUS) && order != "collect"
	if((dig || remaining <= 10) && local_route(end, distance, dig) && drive_route(end))
		return
	if(!blocked && direct != end && direct != loc)
		blocked = direct
	plan_route(end, following ? 0 : distance, blocked)

/mob/living/simple_animal/hostile/mining_drone/proc/can_mine(turf/simulated/mineral/rock)
	if(!ore_setting(rock) || dangerous(rock) || istype(rock, /turf/simulated/mineral/gibtonite) || istype(rock, /turf/simulated/mineral/ancient) || istype(get_area(rock), /area/ruin))
		return FALSE
	return order != "mine here" || (anchor_point?.z == z && get_dist(rock, anchor_point) <= 5)

/// Trace the nearest scan signature back to an exposed rock. Never target a hidden
/// tile directly. After each shot opens a passage, the next search advances into it.
/mob/living/simple_animal/hostile/mining_drone/proc/scan_deposits(list/visible, list/reserved)
	var/turf/simulated/mineral/best_rock
	var/best_distance = INFINITY
	for(var/turf/simulated/mineral/deposit in range(7, src))
		if(!deposit.scan_state || !can_mine(deposit))
			continue
		var/distance = get_dist_euclidean(src, deposit) - 10 * (ore_setting(deposit) - 1)
		if(distance >= best_distance)
			continue
		var/turf/simulated/mineral/first_rock
		for(var/turf/tile as anything in get_line(src, deposit))
			if(ismineralturf(tile))
				if(!can_mine(tile) || unreachable[tile] > world.time || (tile in reserved))
					first_rock = null
					break
				if(!first_rock)
					first_rock = tile
			else if(tile.density || islava(tile) || ischasm(tile) || is_space_or_openspace(tile))
				first_rock = null
				break
		if(first_rock && (first_rock in visible))
			best_rock = first_rock
			best_distance = distance
	return best_rock

/mob/living/simple_animal/hostile/mining_drone/proc/other_target_near(mob/living/simple_animal/hostile/mining_drone/partner, turf/tile)
	return partner.work_target && get_dist(partner.work_target, tile) <= 1

/mob/living/simple_animal/hostile/mining_drone/proc/find_work(list/visible)
	var/list/reserved = list()
	var/mob/living/simple_animal/hostile/mining_drone/partner
	for(var/mob/living/simple_animal/hostile/mining_drone/other in visible)
		if(other == src || other.client || other.stat || other.operator_ref?.resolve() != operator_ref?.resolve())
			continue
		if(other.work_target)
			reserved |= other.work_target
		if(other.order == order && (!partner || get_dist(src, other) < get_dist(src, partner)))
			partner = other
	var/allow_mining = order != "collect" && is_mining_level(z)
	var/best_score = INFINITY
	for(var/atom/candidate as anything in visible)
		if(!ismineralturf(candidate) && !istype(candidate, /obj/item/stack/ore))
			continue
		var/turf/tile = get_turf(candidate)
		if(unreachable[tile] > world.time || (candidate in reserved))
			continue
		if(order == "mine here" && get_dist(tile, anchor_point) > 5)
			continue
		var/score = get_dist(src, tile)
		if(ismineralturf(candidate))
			if(!allow_mining || !can_mine(tile))
				continue
			score += 8
			if(visited[tile] > world.time)
				score += 4
			if(partner && other_target_near(partner, tile))
				score += 2
		else
			var/obj/item/stack/ore/ore = candidate
			if(!collectible(ore))
				continue
		if(partner)
			score += max(0, get_dist(partner, tile) - formation_distance)
		if(score < best_score)
			best_score = score
			work_target = candidate
	// Pick up loose ore before drilling a new tunnel.
	if(allow_mining && ore_scanner && (!work_target || ismineralturf(work_target)))
		var/turf/simulated/mineral/rock = scan_deposits(visible, reserved)
		if(rock)
			work_target = rock
	if(!work_target && partner && get_dist(src, partner) > formation_distance)
		navigate_to_goal(partner, formation_distance)
		return TRUE
	return FALSE

/mob/living/simple_animal/hostile/mining_drone/proc/work(list/visible)
	if(auto_collect)
		CollectOre()
	if(work_target && (QDELETED(work_target) || work_target.z != z || (isturf(work_target) ? !ismineralturf(work_target) : !isturf(work_target.loc))))
		clear_task()
	if(!work_target && find_work(visible))
		return
	if(!work_target)
		set_activity("поиск")
		if(order == "mine here" && get_dist(src, anchor_point) >= 5)
			navigate_to_goal(anchor_point)
		else
			explore()
		return
	if(!ismineralturf(work_target))
		set_activity("сбор")
		navigate_to_goal(work_target, 0)
		return

	set_activity("добыча")
	var/turf/simulated/mineral/rock = work_target
	// Projectiles travel in pixels. get_dist() alone includes unreachable corners.
	if(!(rock in visible) || get_dist_euclidean(src, rock) > accelerator_range() || shot_hardness == rock.hardness)
		shot_hardness = null
		if(get_dist(src, rock) > 1)
			navigate_to_goal(rock)
		else
			reject_goal(rock)
			steer()
		return
	if(CheckFriendlyFire(rock))
		reject_goal(rock)
		steer()
		return
	var/before_shot = rock.hardness
	if(OpenFire(rock))
		shot_hardness = before_shot

/mob/living/simple_animal/hostile/mining_drone/proc/respond_to_threat(list/visible)
	var/mob/living/enemy
	var/list/charge_lane
	var/distance = INFINITY
	var/best_score = INFINITY
	var/count = 0
	for(var/mob/living/creature in visible)
		if(!hostile_fauna(creature))
			continue
		if(istype(creature, /mob/living/simple_animal/hostile/asteroid/goliath) && !circuit.is_cut(WIRE_SAFETY))
			var/mob/living/simple_animal/hostile/asteroid/goliath/goliath = creature
			if(goliath.charge_turf && goliath.charge_turf.z == z)
				LAZYINITLIST(charge_lane)
				charge_lane |= get_line(goliath, goliath.charge_turf)
		var/range_to_target = get_dist(src, creature)
		var/score = range_to_target
		if(istype(creature, /mob/living/simple_animal/hostile/megafauna))
			score -= 100
		else if(istype(creature, /mob/living/simple_animal/hostile/asteroid/hivelordbrood/legion) && range_to_target <= accelerator_range())
			score -= 5
		else if(istype(creature, /mob/living/simple_animal/hostile/asteroid/goldgrub) && range_to_target > 4)
			continue
		count++
		if(score < best_score)
			distance = range_to_target
			best_score = score
			enemy = creature
	if(!enemy)
		return FALSE
	next_repair = world.time + 10 SECONDS
	var/boss = istype(enemy, /mob/living/simple_animal/hostile/megafauna)
	if(boss || count > 1)
		remember_danger(get_turf(enemy))
	if(work_target || (destination && activity != "бой"))
		clear_task()
	if(length(charge_lane) && dodge_charge(charge_lane))
		return TRUE
	var/avoid = stance == "passive" || order == "retreat" || health < maxHealth * 0.3 || boss || count >= 3
	if(order == "guard" && get_dist(enemy, anchor_point) > 6)
		return FALSE
	var/reach = accelerator_range()
	var/in_range = get_dist_euclidean(src, enemy) <= reach
	var/mobile_enemy = istype(enemy, /mob/living/simple_animal/hostile/asteroid/goliath) || istype(enemy, /mob/living/simple_animal/hostile/asteroid/basilisk/watcher)
	if(!avoid && (in_range || mobile_enemy || stance == "aggressive" || (order in list("guard", "protect me")) || istype(enemy, /mob/living/simple_animal/hostile/asteroid/goldgrub)))
		set_activity("бой")
		next_decision = world.time + 0.4 SECONDS
		var/fired = in_range && OpenFire(enemy)
		if(!fired && !circuit.is_cut(WIRE_FOCUS) && distance == 1 && world.time >= next_drill_attack && !GLOB.pacifism_after_gt && !HAS_TRAIT(src, TRAIT_PACIFISM) && Adjacent(enemy))
			next_drill_attack = world.time + 1 SECONDS
			enemy.attack_animal(src)
		if(order != "stay" && !QDELETED(enemy) && enemy.stat != DEAD && world.time >= next_combat_move)
			next_combat_move = world.time + (boosted_drive ? 0.4 SECONDS : 0.8 SECONDS)
			if(mobile_enemy || distance <= 2 || in_range)
				combat_step(enemy, reach, fired || !stored_gun.can_shoot(src))
			else
				navigate_to_goal(enemy, 2)
	else if(order != "stay" || boss)
		set_activity("отступление")
		if(count >= 3)
			var/mob/owner = operator_ref?.resolve()
			if(owner && owner.z == z && get_dist(owner, enemy) > distance)
				navigate_to_goal(owner)
				return TRUE
		steer(enemy)
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/process()
	if(world.time < next_decision || !isturf(loc) || stat || incapacitated)
		return
	next_decision = world.time + 1 SECONDS
	if(circuit.is_cut(WIRE_MAIN_POWER1))
		return
	var/datum/mind/bound_mind = operator_mind?.resolve()
	if(isliving(bound_mind?.current) && bound_mind.current != operator_ref?.resolve() && bound_mind.current.stat != DEAD)
		operator_ref = WEAKREF(bound_mind.current)
	if(client)
		maintenance()
		if(ore_scanner && world.time >= next_scan_pulse)
			next_scan_pulse = world.time + 4 SECONDS
			mineral_scan_pulse(get_turf(src), 7)
		if(auto_collect)
			CollectOre()
		return
	if(AIStatus != AI_ON || pulledby || !(mobility_flags & MOBILITY_MOVE) || order == "shutdown")
		return
	for(var/turf/tile as anything in unreachable)
		if(unreachable[tile] <= world.time)
			unreachable -= tile
	for(var/turf/tile as anything in hazards)
		if(hazards[tile] <= world.time)
			hazards -= tile
	if(!circuit.is_cut(WIRE_SAFETY) && evade_hazards())
		return
	var/mob/operator = operator_ref?.resolve()
	var/needs_rescue = check_rescue(operator)
	if(order == "stop" && !delivery_phase && !needs_rescue)
		maintenance()
		return
	var/list/visible = view(7, src)
	if(needs_rescue && (pulling == operator || get_dist(src, operator) > 3 || Adjacent(operator)))
		evacuate(operator)
		return
	if(respond_to_threat(visible))
		return
	maintenance()
	if(needs_rescue)
		evacuate(operator)
		return
	if(run_delivery())
		return
	switch(order)
		if("mine", "mine here", "collect")
			work(visible)
		if("follow me", "come here", "regroup", "protect me", "retreat", "return")
			var/turf/goal = order == "return" ? home : get_turf(operator)
			if(!goal || goal.z != z || (order != "return" && operator?.stat == DEAD))
				clear_task()
				set_activity("нет сигнала")
				return
			if(unreachable[goal] > world.time)
				set_activity("нет маршрута")
				return
			set_activity("следование")
			if(Adjacent(goal) && !(order in list("follow me", "protect me")))
				order = "stay"
			else
				navigate_to_goal(goal)
		if("wander")
			set_activity("патруль")
			if(anchor_point?.z != z)
				anchor_point = get_turf(src)
			if(get_dist(src, anchor_point) >= 4)
				navigate_to_goal(anchor_point)
			else if(prob(40))
				steer()
		if("guard")
			set_activity("охрана")
			navigate_to_goal(anchor_point)
		else
			set_activity("ожидание")


//Actions for sentient minebots

/datum/action/innate/minedrone
	check_flags = AB_CHECK_CONSCIOUS|AB_CHECK_INCAPACITATED

/datum/action/innate/minedrone/toggle_light
	name = "Переключить фонарик"
	button_icon_state = "mech_lights_off"

/datum/action/innate/minedrone/toggle_light/Activate()
	owner.set_light_on(!owner.light_on)
	to_chat(owner, span_notice("Вы [owner.light_on ? "включили" : "выключили"] фонарик."))

/datum/action/innate/minedrone/toggle_meson_vision
	name = "Переключить мезонное зрение"
	button_icon_state = "meson"
	var/sight_flags = SEE_TURFS
	var/lighting_cutoff = LIGHTING_CUTOFF_MEDIUM

/datum/action/innate/minedrone/toggle_meson_vision/Activate()
	var/mob/living/user = owner
	var/is_active = user.sight & SEE_TURFS

	if(is_active)
		UnregisterSignal(user, COMSIG_MOB_UPDATE_SIGHT)
		user.update_sight()
	else
		RegisterSignal(user, COMSIG_MOB_UPDATE_SIGHT, PROC_REF(update_user_sight))
		user.update_sight()

	to_chat(user, span_notice("Вы [!is_active ? "включили" : "выключили"] мезонное зрение.</span>"))

/datum/action/innate/minedrone/toggle_meson_vision/proc/update_user_sight(mob/living/user)
	user.add_sight(sight_flags)
	if(!isnull(lighting_cutoff))
		user.lighting_cutoff = max(user.lighting_cutoff, lighting_cutoff)

/datum/action/innate/minedrone/toggle_mode
	name = "Переключить автосбор"
	button_icon_state = "mech_cycle_equip_off"

/datum/action/innate/minedrone/toggle_mode/Activate()
	var/mob/living/simple_animal/hostile/mining_drone/user = owner
	user.auto_collect = !user.auto_collect
	if(user.auto_collect)
		user.CollectOre()
	to_chat(user, span_notice("Автосбор [user.auto_collect ? "включён" : "отключён"]."))

/datum/action/innate/minedrone/dump_ore
	name = "Сбросить руду"
	button_icon_state = "mech_eject"

/datum/action/innate/minedrone/dump_ore/Activate()
	var/mob/living/simple_animal/hostile/mining_drone/user = owner
	user.DropOre()

/**********************Minebot Upgrades**********************/

//Melee

/obj/item/mine_bot_upgrade
	var/module_name = "Ближний бой"
	var/visual_state = "drill"
	name = "minebot melee upgrade"
	desc = "Апгрейд для шахтёрского бота."
	icon_state = "door_electronics"
	icon = 'icons/obj/doors/door_assembly.dmi'

/obj/item/mine_bot_upgrade/get_ru_names()
	return alist(
		NOMINATIVE = "модуль ближнего боя для шахтёрского бота",
		GENITIVE = "модуля ближнего боя для шахтёрского бота",
		DATIVE = "модулю ближнего боя для шахтёрского бота",
		ACCUSATIVE = "модуль ближнего боя для шахтёрского бота",
		INSTRUMENTAL = "модулем ближнего боя для шахтёрского бота",
		PREPOSITIONAL = "модуле ближнего боя для шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/afterattack(mob/living/simple_animal/hostile/mining_drone/target, mob/user, proximity_flag, list/modifiers, status)
	if(!istype(target) || !proximity_flag)
		return
	upgrade_bot(target, user)

//Health

/obj/item/mine_bot_upgrade/health
	module_name = "Броня"
	visual_state = "armor"
	name = "minebot armor upgrade"

/obj/item/mine_bot_upgrade/health/get_ru_names()
	return alist(
		NOMINATIVE = "модуль брони для шахтёрского бота",
		GENITIVE = "модуля брони для шахтёрского бота",
		DATIVE = "модулю брони для шахтёрского бота",
		ACCUSATIVE = "модуль брони для шахтёрского бота",
		INSTRUMENTAL = "модулем брони для шахтёрского бота",
		PREPOSITIONAL = "модуле брони для шахтёрского бота",
	)

//AI

/obj/item/slimepotion/sentience/mining
	name = "minebot AI upgrade"
	desc = "Может использоваться для наделения шахтёрских ботов самосознанием."
	icon_state = "door_electronics"
	icon = 'icons/obj/doors/door_assembly.dmi'
	sentience_type = SENTIENCE_MINEBOT
	origin_tech = "programming=6"
	var/base_health_add = 5
	var/base_damage_add = 1
	var/base_speed_add = 1
	var/base_cooldown_add = 10 //base cooldown isn't reset to normal, it's just added on, since it's not practical to disable the cooldown module

/obj/item/slimepotion/sentience/mining/get_ru_names()
	return alist(
		NOMINATIVE = "модуль ИИ для шахтёрского бота",
		GENITIVE = "модуля ИИ для шахтёрского бота",
		DATIVE = "модулю ИИ для шахтёрского бота",
		ACCUSATIVE = "модуль ИИ для шахтёрского бота",
		INSTRUMENTAL = "модулем ИИ для шахтёрского бота",
		PREPOSITIONAL = "модуле ИИ для шахтёрского бота",
	)

/obj/item/slimepotion/sentience/mining/after_success(mob/living/user, mob/living/simple_animal/SM)
	if(istype(SM, /mob/living/simple_animal/hostile/mining_drone))
		var/mob/living/simple_animal/hostile/mining_drone/M = SM
		M.maxHealth += base_health_add
		M.melee_damage_lower += base_damage_add
		M.melee_damage_upper += base_damage_add
		if(!M.boosted_drive)
			M.move_to_delay = initial(M.move_to_delay) + base_speed_add
		if(M.stored_gun)
			M.stored_gun.overheat_time += base_cooldown_add
		if(M.mind)
			M.mind.offstation_role = TRUE

/**********************Mining drone cube**********************/

/obj/item/mining_drone_cube
	name = "mining drone cube"
	desc = "Сжатый шахтёрский дрон, готовый к развёртыванию. Просто нажмите кнопку для активации!"
	w_class = WEIGHT_CLASS_SMALL
	icon = 'icons/obj/aibots.dmi'
	icon_state = "minedronecube"
	item_state = "electronic"
	var/drone_type = /mob/living/simple_animal/hostile/mining_drone

/obj/item/mining_drone_cube/advanced
	name = "advanced mining drone cube"
	desc = "Синий куб шахтёрского бота Mk II. Ёмкость блока модификаций акселератора увеличена со 100% до 150%."
	icon = 'icons/obj/devices/minebot_controller.dmi'
	icon_state = "minebot_cube_mk2"
	drone_type = /mob/living/simple_animal/hostile/mining_drone/advanced

/obj/item/mining_drone_cube/advanced/get_ru_names()
	return alist(
		NOMINATIVE = "куб улучшенного шахтёрского бота",
		GENITIVE = "куба улучшенного шахтёрского бота",
		DATIVE = "кубу улучшенного шахтёрского бота",
		ACCUSATIVE = "куб улучшенного шахтёрского бота",
		INSTRUMENTAL = "кубом улучшенного шахтёрского бота",
		PREPOSITIONAL = "кубе улучшенного шахтёрского бота",
	)

/obj/item/mining_drone_cube/get_ru_names()
	return alist(
		NOMINATIVE = "куб шахтёрского бота",
		GENITIVE = "куба шахтёрского бота",
		DATIVE = "кубу шахтёрского бота",
		ACCUSATIVE = "куб шахтёрского бота",
		INSTRUMENTAL = "кубом шахтёрского бота",
		PREPOSITIONAL = "кубе шахтёрского бота",
	)

/obj/item/mining_drone_cube/attack_self(mob/user)
	if(!minebot_slot_available(user, user))
		return
	user.visible_message(
		span_warning("[DECLENT_RU_CAP(src, NOMINATIVE)] раскрывается в полнофункционального шахтёрского бота!"),
		span_warning("Вы нажимаете центральную кнопку на [declent_ru(PREPOSITIONAL)]. Устройство внезапно раскрывается в полнофункционального шахтёрского бота!")
	)
	new /obj/effect/temp_visual/minebot_unfold(get_turf(src))
	var/mob/living/simple_animal/hostile/mining_drone/bot = new drone_type(get_turf(src), user)
	to_chat(user, span_notice("[bot.unit_id] издаёт короткий сигнал. Голос владельца зарегистрирован."))
	qdel(src)

/obj/item/mine_bot_upgrade/collector
	module_name = "Сборщик"
	visual_state = "collector"
	name = "minebot ore collector upgrade"
	desc = "Расширяет область автоматического сбора руды до 3×3."

/obj/item/mine_bot_upgrade/collector/get_ru_names()
	return alist(
		NOMINATIVE = "магнитный сборщик руды",
		GENITIVE = "магнитного сборщика руды",
		DATIVE = "магнитному сборщику руды",
		ACCUSATIVE = "магнитный сборщик руды",
		INSTRUMENTAL = "магнитным сборщиком руды",
		PREPOSITIONAL = "магнитном сборщике руды",
	)

/obj/item/mine_bot_upgrade/mobility
	module_name = "Привод"
	visual_state = "drive"
	name = "minebot mobility upgrade"
	desc = "Усиленный привод ускоряет передвижение шахтёрского бота."

/obj/item/mine_bot_upgrade/mobility/get_ru_names()
	return alist(
		NOMINATIVE = "усиленный привод шахтёрского бота",
		GENITIVE = "усиленного привода шахтёрского бота",
		DATIVE = "усиленному приводу шахтёрского бота",
		ACCUSATIVE = "усиленный привод шахтёрского бота",
		INSTRUMENTAL = "усиленным приводом шахтёрского бота",
		PREPOSITIONAL = "усиленном приводе шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/scanner
	module_name = "Сканер"
	visual_state = "scanner"
	name = "minebot mineral scanner upgrade"
	desc = "Обнаруживает рудные жилы в радиусе семи клеток. В режиме добычи бот прокладывает к ним тоннель."

/obj/item/mine_bot_upgrade/scanner/get_ru_names()
	return alist(
		NOMINATIVE = "геологический сканер шахтёрского бота",
		GENITIVE = "геологического сканера шахтёрского бота",
		DATIVE = "геологическому сканеру шахтёрского бота",
		ACCUSATIVE = "геологический сканер шахтёрского бота",
		INSTRUMENTAL = "геологическим сканером шахтёрского бота",
		PREPOSITIONAL = "геологическом сканере шахтёрского бота",
	)

/obj/item/minebot_controller
	name = "minebot controller"
	desc = "Портативный передатчик для управления шахтёрскими ботами в зоне радиосвязи."
	icon = 'icons/obj/devices/minebot_controller.dmi'
	icon_state = "minebot_controller"
	item_state = "signaler"
	lefthand_file = 'icons/mob/inhands/devices_lefthand.dmi'
	righthand_file = 'icons/mob/inhands/devices_righthand.dmi'
	w_class = WEIGHT_CLASS_SMALL

/obj/item/minebot_controller/get_ru_names()
	return alist(
		NOMINATIVE = "пульт шахтёрских ботов",
		GENITIVE = "пульта шахтёрских ботов",
		DATIVE = "пульту шахтёрских ботов",
		ACCUSATIVE = "пульт шахтёрских ботов",
		INSTRUMENTAL = "пультом шахтёрских ботов",
		PREPOSITIONAL = "пульте шахтёрских ботов",
	)

/obj/item/minebot_controller/emag_act(mob/user, obj/item/card/emag/emag_card)
	if(..())
		return TRUE
	if(obj_flags & EMAGGED)
		return FALSE
	obj_flags |= EMAGGED
	balloon_alert(user, "защита привязки отключена")
	return TRUE

/obj/item/minebot_controller/proc/in_signal_range(mob/user, mob/living/simple_animal/hostile/mining_drone/bot)
	var/turf/source = get_turf(user)
	var/turf/receiver = get_turf(bot)
	return source && receiver && source.z == receiver.z && !bot.circuit.is_cut(WIRE_REMOTE_RX)

/// A compromised remote can rewrite a single receiver, never the entire fleet.
/obj/item/minebot_controller/proc/take_over(mob/user, mob/living/simple_animal/hostile/mining_drone/bot)
	if(!(obj_flags & EMAGGED) || !isliving(user) || QDELETED(bot) || !in_signal_range(user, bot))
		return FALSE
	var/mob/previous = bot.operator_ref?.resolve()
	if(previous == user)
		return FALSE
	if(!bot.bind_operator(user))
		return FALSE
	bot.unreachable.Cut()
	bot.home = get_turf(bot)
	bot.anchor_point = bot.home
	bot.order = "stop"
	bot.stance = "defensive"
	bot.formation_distance = initial(bot.formation_distance)
	if(bot.client)
		to_chat(bot, span_warning("Перезапись привязки. Новый оператор — [user]."))
	else
		bot.auto_collect = FALSE
		bot.set_activity("ожидание")
	log_game("[key_name(user)] hijacked [bot.unit_id] from [key_name(previous)] using an emagged controller.")
	to_chat(user, span_notice("[bot.unit_id] • привязка изменена."))
	return TRUE

/obj/item/minebot_controller/attack_self(mob/user)
	ui_interact(user)

/obj/item/minebot_controller/ui_state(mob/user)
	return GLOB.inventory_state

/obj/item/minebot_controller/ui_interact(mob/user, datum/tgui/ui = null)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "MinebotController", "Шахтёрские боты")
		ui.open()

/obj/item/minebot_controller/ui_data(mob/user)
	var/list/bots = list()
	var/list/foreign_bots = list()
	var/offline = 0
	for(var/mob/living/simple_animal/hostile/mining_drone/bot as anything in GLOB.active_minebots)
		if(bot.operator_ref?.resolve() != user)
			if((obj_flags & EMAGGED) && in_signal_range(user, bot))
				foreign_bots += bot.unit_id
			continue
		if(!in_signal_range(user, bot))
			offline++
			continue
		var/list/cargo = list()
		for(var/obj/item/stack/ore/ore in bot.contents)
			var/label = ore.declent_ru(NOMINATIVE)
			cargo[label] += ore.amount
		var/list/kits = list()
		for(var/obj/item/borg/upgrade/modkit/kit in bot.stored_gun.get_modkits())
			kits += "[kit.declent_ru(NOMINATIVE)] ([kit.cost]%)"
		var/list/settings = list()
		if(bot.ore_scanner)
			for(var/key in GLOB.minebot_ores)
				settings += list(list("key" = key, "name" = GLOB.minebot_ores[key], "value" = isnull(bot.priorities[key]) ? 1 : bot.priorities[key]))
		bots += list(list(
			"id" = bot.unit_id,
			"callsign" = bot.callsign,
			"team" = bot.team,
			"cargo" = cargo,
			"modules" = bot.module_names(),
			"slots" = bot.module_limit,
			"kits" = kits,
			"priorities" = settings,
			"distance" = get_dist(get_turf(user), get_turf(bot)),
			"direction" = get_dir(get_turf(user), get_turf(bot)),
			"logistics" = (/obj/item/mine_bot_upgrade/logistics in bot.modules),
			"home" = bot.delivery_point ? "[bot.delivery_point.x], [bot.delivery_point.y]" : null,
			"advanced" = istype(bot, /mob/living/simple_animal/hostile/mining_drone/advanced),
			"freeCapacity" = bot.stored_gun.get_remaining_mod_capacity(),
			"capacity" = bot.stored_gun.max_mod_capacity,
			"hp" = bot.health,
			"maxHp" = bot.maxHealth,
			"ore" = bot.ore_count(),
			"collector" = bot.expanded_collector,
			"drive" = bot.boosted_drive,
			"scanner" = bot.ore_scanner,
			"activity" = bot.activity,
			"order" = bot.order,
			"stance" = bot.stance,
			"position" = "[bot.x], [bot.y]",
		))
	return list("bots" = bots, "offline" = offline, "foreignBots" = foreign_bots)

/obj/item/minebot_controller/ui_act(action, list/params)
	if(..())
		return TRUE
	if(action == "takeover")
		for(var/mob/living/simple_animal/hostile/mining_drone/bot as anything in GLOB.active_minebots)
			if(bot.unit_id == params["id"])
				return take_over(usr, bot)
		return FALSE
	for(var/mob/living/simple_animal/hostile/mining_drone/bot as anything in GLOB.active_minebots)
		if(bot.operator_ref?.resolve() != usr || !in_signal_range(usr, bot))
			continue
		if(action == "command" && istext(params["command"]))
			if(params["id"] == bot.unit_id || (params["id"] == "all" && (!params["team"] || params["team"] == bot.team)))
				bot.receive_order(usr, params["command"])
			continue
		if(params["id"] != bot.unit_id)
			continue
		switch(action)
			if("team")
				if(params["value"] in list(0, 1, 2, 3, 4))
					bot.team = params["value"]
			if("rename")
				var/mob/user = usr
				var/new_name = tgui_input_text(user, "Позывной бота", bot.unit_id, bot.callsign, max_length = 20)
				if(!isnull(new_name) && !QDELETED(bot) && !QDELETED(src) && loc == user && bot.operator_ref?.resolve() == user && in_signal_range(user, bot))
					bot.callsign = trim(strip_html(new_name))
					bot.name = bot.callsign ? "[initial(bot.name)] ([bot.callsign])" : initial(bot.name)
			if("priority")
				var/key = params["key"]
				if(bot.ore_scanner && (key in GLOB.minebot_ores) && (params["value"] in list(0, 1, 2)))
					bot.priorities[key] = params["value"]
					bot.clear_task()
			if("copy")
				if(bot.ore_scanner)
					for(var/mob/living/simple_animal/hostile/mining_drone/peer as anything in GLOB.active_minebots)
						if(peer.ore_scanner && peer.operator_ref?.resolve() == usr && in_signal_range(usr, peer))
							peer.priorities = bot.priorities.Copy()
							peer.clear_task()
		return TRUE
	return action == "command"
