GLOBAL_LIST_INIT(minebot_ores, list(
	"rock_iron" = "Железо", "rock_gold" = "Золото", "rock_silver" = "Серебро",
	"rock_plasma" = "Плазма", "rock_uranium" = "Уран", "rock_titanium" = "Титан",
	"rock_diamond" = "Алмазы", "rock_bscrystal" = "Блюспейс", "rock_clown" = "Бананиум",
	"rock_mime" = "Транквиллит", "rock_Gem" = "Самоцветы", "rock_Magmite" = "Магмит",
))

/mob/living/simple_animal/hostile/mining_drone/proc/bind_operator(mob/user, mob/technician)
	if(!minebot_slot_available(user, technician || user, src))
		return FALSE
	operator_ckey = user.ckey || ckey(user.mind?.key)
	end_rescue()
	cancel_delivery()
	clear_task()
	operator_ref = WEAKREF(user)
	operator_mind = user.mind ? WEAKREF(user.mind) : null
	authorized_tech = null
	home = get_turf(src)
	delivery_point = null
	anchor_point = home
	team = 0
	if(unit_id && activity)
		order = "stop"
		auto_collect = FALSE
		set_activity("ожидание")
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/notify_operator(message)
	var/mob/owner = operator_ref?.resolve()
	if(owner && !circuit?.is_cut(WIRE_REMOTE_RX))
		to_chat(owner, span_notice("[unit_id] • [message]"))

/mob/living/simple_animal/hostile/mining_drone/proc/send_distress(message)
	if(transmitter && !circuit.is_cut(WIRE_REMOTE_RX))
		transmitter.talk_into(src, "[unit_id]. [message]", SUP_FREQ_NAME, list(), null, list())

/mob/living/simple_animal/hostile/mining_drone/adjustHealth(amount = 0, updating_health = TRUE, blocked = 0, damage_type = BRUTE, forced = FALSE)
	. = ..()
	if(QDELETED(src) || !. || amount <= 0)
		return
	next_repair = world.time + 10 SECONDS
	if(health <= maxHealth * 0.3 && next_alert <= world.time)
		next_alert = world.time + 30 SECONDS
		notify_operator("Критическое повреждение корпуса! Координаты: [x], [y].")

/mob/living/simple_animal/hostile/mining_drone/proc/maintenance()
	if(health < maxHealth * 0.3 && world.time >= next_effect)
		next_effect = world.time + 4 SECONDS
		if(health < maxHealth * 0.15)
			new /obj/effect/temp_visual/small_smoke(loc)
		else
			new /obj/effect/temp_visual/minebot_spark(loc)
	if(health < maxHealth && world.time >= next_repair && (/obj/item/mine_bot_upgrade/repair in modules))
		next_repair = world.time + 2 SECONDS
		adjustHealth(-3)

/mob/living/simple_animal/hostile/mining_drone/proc/cancel_delivery()
	delivery_phase = null
	resume_point = null

/mob/living/simple_animal/hostile/mining_drone/proc/begin_delivery()
	if(!(/obj/item/mine_bot_upgrade/logistics in modules) || !delivery_point || delivery_point.z != z || !is_mining_level(z) || !ore_count())
		notify_operator("Для доставки нужны модуль логистики, груз и точка разгрузки на Лаваленде.")
		return FALSE
	if(delivery_phase || order == "shutdown")
		return FALSE
	clear_task()
	resume_point = get_turf(src)
	delivery_phase = "outbound"
	auto_collect = FALSE
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/run_delivery()
	if(!delivery_phase)
		if(!delivery_point || !(/obj/item/mine_bot_upgrade/logistics in modules) || !(order in list("mine", "mine here", "collect")) || !is_mining_level(z) || delivery_point.z != z || ore_count() < 100)
			return FALSE
		if(!begin_delivery())
			return FALSE
	var/turf/goal = delivery_phase == "outbound" ? delivery_point : resume_point
	if(!goal || goal.z != z || !is_mining_level(z))
		cancel_delivery()
		auto_collect = (order in list("mine", "mine here", "collect"))
		return FALSE
	set_activity(delivery_phase == "outbound" ? "доставка" : "возвращение")
	if(loc != goal && !Adjacent(goal))
		navigate_to_goal(goal)
		return TRUE
	clear_task()
	if(delivery_phase == "outbound")
		if(!safe_ground(goal))
			set_activity("разгрузка недоступна")
			return TRUE
		DropOre(FALSE, goal)
		delivery_phase = "returning"
	else
		cancel_delivery()
		auto_collect = (order in list("mine", "mine here", "collect"))
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/end_rescue()
	if(!rescuing)
		return
	if(pulling == operator_ref?.resolve())
		stop_pulling()
	rescuing = FALSE
	rescue_destination = null
	clear_task()

/mob/living/simple_animal/hostile/mining_drone/proc/check_rescue(mob/living/owner)
	if(!(/obj/item/mine_bot_upgrade/rescue in modules) || !istype(owner) || owner.stat == DEAD || owner.health > HEALTH_THRESHOLD_CRIT || owner.z != z || !isturf(owner.loc) || (owner.body_position != LYING_DOWN && owner.stat != UNCONSCIOUS && !owner.IsSleeping()))
		end_rescue()
		return FALSE
	if(!rescuing)
		clear_task()
		rescuing = TRUE
	if(world.time >= next_rescue)
		next_rescue = world.time + 1 MINUTES
		send_distress("Оператор [owner.real_name] в критическом состоянии! Координаты: [owner.x], [owner.y]. Требуется эвакуация.")
		for(var/mob/living/simple_animal/hostile/mining_drone/peer as anything in GLOB.active_minebots)
			if(peer.operator_ref?.resolve() == owner)
				peer.next_rescue = next_rescue
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/evacuate(mob/living/owner)
	set_activity("эвакуация")
	if(!safe_ground(rescue_destination))
		rescue_destination = safe_ground(home) ? home : null
		// If the base is on the other side of a shuttle flight, retrace the approach.
		if(!rescue_destination)
			for(var/turf/spot as anything in visited)
				if(safe_ground(spot) && get_dist(spot, owner) >= 5 && !unreachable[spot])
					rescue_destination = spot
					break
	if(pulling != owner)
		if(!Adjacent(owner))
			navigate_to_goal(owner)
			return
		if(owner.pulledby || owner.buckled || !rescue_destination || get_dist(src, rescue_destination) <= 1)
			return
		start_pulling(owner)
	if(pulling != owner)
		return
	if(!rescue_destination || get_dist(src, rescue_destination) <= 1)
		stop_pulling()
		return
	navigate_to_goal(rescue_destination)

/mob/living/simple_animal/hostile/mining_drone/proc/ore_setting(turf/simulated/mineral/rock)
	if(!ore_scanner || !rock.scan_state || isnull(priorities[rock.scan_state]))
		return 1
	return priorities[rock.scan_state]

/mob/living/simple_animal/hostile/mining_drone/proc/collectible(obj/item/stack/ore/ore)
	if(!isturf(ore.loc) || ore.anchored || !safe_ground(ore.loc))
		return FALSE
	if(delivery_point && ore.loc == delivery_point && (/obj/item/mine_bot_upgrade/logistics in modules))
		return FALSE
	if(!ore_scanner)
		return TRUE
	var/static/list/signatures = list(
		/obj/item/stack/ore/iron = "rock_iron", /obj/item/stack/ore/gold = "rock_gold",
		/obj/item/stack/ore/silver = "rock_silver", /obj/item/stack/ore/uranium = "rock_uranium",
		/obj/item/stack/ore/plasma = "rock_plasma", /obj/item/stack/ore/titanium = "rock_titanium",
		/obj/item/stack/ore/diamond = "rock_diamond", /obj/item/stack/ore/bluespace_crystal = "rock_bscrystal",
		/obj/item/stack/ore/bananium = "rock_clown", /obj/item/stack/ore/tranquillite = "rock_mime",
	)
	var/key = signatures[ore.type]
	return !key || isnull(priorities[key]) || priorities[key] > 0
