/obj/item/mine_bot_upgrade/repair
	name = "minebot self-repair module"
	module_name = "Саморемонт"
	visual_state = "repair"
	desc = "Восстанавливает по 3 единицы прочности каждые две секунды после десяти секунд вне боя."

/obj/item/mine_bot_upgrade/logistics
	name = "minebot logistics module"
	module_name = "Логистика"
	visual_state = "logistics"
	desc = "Доставляет каждые 100 единиц руды к точке разгрузки на Лаваленде. Команды: set home, deliver."

/obj/item/mine_bot_upgrade/beacon
	name = "minebot emergency beacon"
	module_name = "Аварийный маяк"
	visual_state = "beacon"
	desc = "Передаёт координаты повреждённого бота по каналу снабжения при отказе корпуса."

/obj/item/mine_bot_upgrade/rescue
	name = "minebot rescue module"
	module_name = "Спасательный модуль"
	visual_state = "rescue"
	desc = "Вызывает помощь и эвакуирует оператора в критическом состоянии, если он лежит, спит или потерял сознание."

/obj/item/mine_bot_upgrade/repair/get_ru_names()
	return alist(
		NOMINATIVE = "модуль саморемонта шахтёрского бота",
		GENITIVE = "модуля саморемонта шахтёрского бота",
		DATIVE = "модулю саморемонта шахтёрского бота",
		ACCUSATIVE = "модуль саморемонта шахтёрского бота",
		INSTRUMENTAL = "модулем саморемонта шахтёрского бота",
		PREPOSITIONAL = "модуле саморемонта шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/beacon/get_ru_names()
	return alist(
		NOMINATIVE = "модуль аварийной связи шахтёрского бота",
		GENITIVE = "модуля аварийной связи шахтёрского бота",
		DATIVE = "модулю аварийной связи шахтёрского бота",
		ACCUSATIVE = "модуль аварийной связи шахтёрского бота",
		INSTRUMENTAL = "модулем аварийной связи шахтёрского бота",
		PREPOSITIONAL = "модуле аварийной связи шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/logistics/get_ru_names()
	return alist(
		NOMINATIVE = "модуль доставки руды шахтёрского бота",
		GENITIVE = "модуля доставки руды шахтёрского бота",
		DATIVE = "модулю доставки руды шахтёрского бота",
		ACCUSATIVE = "модуль доставки руды шахтёрского бота",
		INSTRUMENTAL = "модулем доставки руды шахтёрского бота",
		PREPOSITIONAL = "модуле доставки руды шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/rescue/get_ru_names()
	return alist(
		NOMINATIVE = "модуль эвакуации шахтёрского бота",
		GENITIVE = "модуля эвакуации шахтёрского бота",
		DATIVE = "модулю эвакуации шахтёрского бота",
		ACCUSATIVE = "модуль эвакуации шахтёрского бота",
		INSTRUMENTAL = "модулем эвакуации шахтёрского бота",
		PREPOSITIONAL = "модуле эвакуации шахтёрского бота",
	)

/obj/item/mine_bot_upgrade/proc/upgrade_bot(mob/living/simple_animal/hostile/mining_drone/bot, mob/user)
	if(type in bot.modules)
		balloon_alert(user, "модуль уже установлен!")
		return FALSE
	if(length(bot.modules) >= bot.module_limit)
		balloon_alert(user, "нет свободных разъёмов!")
		return FALSE
	if(loc == user && !user.drop_transfer_item_to_loc(src, bot))
		return FALSE
	bot.modules += type
	bot.apply_module(type, TRUE)
	balloon_alert(user, "установлено: [module_name]")
	qdel(src)
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/module_names()
	var/list/names = list()
	for(var/obj/item/mine_bot_upgrade/path as anything in modules)
		names += initial(path.module_name)
	return names

/mob/living/simple_animal/hostile/mining_drone/proc/apply_module(path, installing)
	var/sign = installing ? 1 : -1
	switch(path)
		if(/obj/item/mine_bot_upgrade)
			melee_damage_lower += 7 * sign
			melee_damage_upper += 7 * sign
		if(/obj/item/mine_bot_upgrade/health)
			maxHealth += 45 * sign
			updatehealth()
			if(QDELETED(src))
				return
		if(/obj/item/mine_bot_upgrade/collector)
			expanded_collector = installing
		if(/obj/item/mine_bot_upgrade/mobility)
			boosted_drive = installing
			move_to_delay = installing ? 0.4 SECONDS : initial(move_to_delay)
			set_varspeed(installing ? initial(speed) * 0.5 : initial(speed))
		if(/obj/item/mine_bot_upgrade/scanner)
			ore_scanner = installing
			clear_task()
		if(/obj/item/mine_bot_upgrade/logistics)
			cancel_delivery()
		if(/obj/item/mine_bot_upgrade/rescue)
			end_rescue()
	if(path == /obj/item/mine_bot_upgrade/beacon || path == /obj/item/mine_bot_upgrade/rescue)
		if(installing && !transmitter)
			transmitter = new(src)
			transmitter.set_listening(FALSE)
		else if(!(/obj/item/mine_bot_upgrade/beacon in modules) && !(/obj/item/mine_bot_upgrade/rescue in modules))
			QDEL_NULL(transmitter)
	update_icon(UPDATE_OVERLAYS)

/mob/living/simple_animal/hostile/mining_drone/update_overlays()
	. = ..()
	for(var/obj/item/mine_bot_upgrade/path as anything in modules)
		. += mutable_appearance('icons/obj/devices/minebot_parts.dmi', initial(path.visual_state))

/mob/living/simple_animal/hostile/mining_drone/proc/remove_module(mob/user)
	if(user != authorized_tech?.resolve())
		balloon_alert(user, "предъявите ID-карту!")
		return
	var/list/names = module_names()
	if(!length(names))
		balloon_alert(user, "нет модулей!")
		return
	var/list/paths = modules.Copy()
	var/choice = tgui_input_list(user, "Выберите модуль", "Демонтаж", names)
	if(!choice || QDELETED(src) || !service_open || user != authorized_tech?.resolve() || !user.Adjacent(src) || user.incapacitated)
		return
	var/path = paths[names.Find(choice)]
	if(!(path in modules))
		return
	if(path == /obj/item/mine_bot_upgrade/health && health <= 45)
		balloon_alert(user, "сначала отремонтируйте корпус!")
		return
	modules -= path
	apply_module(path, FALSE)
	new path(drop_location())

/mob/living/simple_animal/hostile/mining_drone/screwdriver_act(mob/user, obj/item/tool)
	if(!tool.use_tool(src, user, 0, volume = tool.tool_volume))
		return TRUE
	service_open = !service_open
	authorized_tech = null
	balloon_alert(user, service_open ? "панель открыта" : "панель закрыта")
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/wirecutter_act(mob/user, obj/item/tool)
	if(!service_open)
		return FALSE
	circuit.Interact(user)
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/multitool_act(mob/user, obj/item/tool)
	to_chat(user, span_notice("[unit_id] • Корпус [health]/[maxHealth]. Занято разъёмов: [length(modules)]/[module_limit]. Руды: [ore_count()]."))
	if(!service_open)
		return TRUE
	if(authorized_tech?.resolve() == user)
		var/list/options = list("Проводка", "Перепривязать ко мне")
		for(var/mob/living/carbon/human/person in range(1, src))
			if(person != user)
				options += person
		var/choice = tgui_input_list(user, "Выберите нового оператора или откройте схему.", "Обслуживание", options)
		if(!choice || QDELETED(src) || !user.Adjacent(src) || !service_open || user != authorized_tech?.resolve() || user.incapacitated)
			return TRUE
		if(choice != "Проводка")
			var/mob/new_owner = choice == "Перепривязать ко мне" ? user : choice
			if(isliving(new_owner) && new_owner.Adjacent(src) && bind_operator(new_owner, user))
				authorized_tech = null
				balloon_alert(user, "оператор изменён")
			return TRUE
	circuit.Interact(user)
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/emag_act(mob/user, obj/item/card/emag/emag_card)
	if(..())
		return TRUE
	if(!service_open || circuit.is_cut(WIRE_IDSCAN))
		return FALSE
	circuit.cut(WIRE_IDSCAN)
	balloon_alert(user, "проверка ID отключена")
	return TRUE

/datum/wires/minebot
	holder_type = /mob/living/simple_animal/hostile/mining_drone
	proper_name = "Minebot"
	randomize = TRUE
	wire_count = 6

/datum/wires/minebot/New(atom/owner)
	wires = list(WIRE_MAIN_POWER1, WIRE_MOTOR1, WIRE_FOCUS, WIRE_IDSCAN, WIRE_REMOTE_RX, WIRE_SAFETY)
	return ..()

/datum/wires/minebot/interactable(mob/user)
	var/mob/living/simple_animal/hostile/mining_drone/bot = holder
	return bot.service_open

/datum/wires/minebot/on_cut(wire, mend)
	var/mob/living/simple_animal/hostile/mining_drone/bot = holder
	bot.authorized_tech = null
	bot.clear_task()
	bot.end_rescue()
	if(wire == WIRE_MAIN_POWER1)
		bot.set_light_on(mend)
		bot.set_activity(mend ? "ожидание" : "нет питания")
	if(wire == WIRE_MOTOR1 || wire == WIRE_MAIN_POWER1)
		bot.anchored = is_cut(WIRE_MAIN_POWER1) || is_cut(WIRE_MOTOR1)

/datum/wires/minebot/on_pulse(wire)
	var/mob/living/simple_animal/hostile/mining_drone/bot = holder
	playsound(bot, 'sound/machines/ping.ogg', 30, TRUE)
	if(wire == WIRE_REMOTE_RX)
		bot.notify_operator("Проверка радиосвязи.")
	if(wire == WIRE_MAIN_POWER1 && !is_cut(wire))
		bot.set_light_on(!bot.light_on)

/obj/structure/minebot_wreck
	name = "damaged minebot"
	desc = "Смятый корпус шахтёрского бота. Состояние можно проверить при осмотре."
	icon = 'icons/obj/devices/minebot_parts.dmi'
	icon_state = "wreck"
	density = FALSE
	anchored = FALSE
	max_integrity = 45
	var/model
	var/serial
	var/datum/weakref/operator_ref
	var/list/modules
	var/obj/item/gun/energy/kinetic_accelerator/minebot/accelerator
	var/metal = 3
	var/cable = 5
	var/titanium = 0
	var/needs_board = TRUE
	var/restoring = FALSE

/obj/structure/minebot_wreck/get_ru_names()
	return alist(
		NOMINATIVE = "повреждённый шахтёрский бот",
		GENITIVE = "повреждённого шахтёрского бота",
		DATIVE = "повреждённому шахтёрскому боту",
		ACCUSATIVE = "повреждённого шахтёрского бота",
		INSTRUMENTAL = "повреждённым шахтёрским ботом",
		PREPOSITIONAL = "повреждённом шахтёрском боте",
	)

/obj/structure/minebot_wreck/proc/store_bot(mob/living/simple_animal/hostile/mining_drone/bot)
	model = bot.type
	serial = bot.unit_id
	operator_ref = bot.operator_ref
	modules = bot.modules.Copy()
	if(istype(bot, /mob/living/simple_animal/hostile/mining_drone/advanced))
		titanium = 1
		color = bot.color
	accelerator = bot.stored_gun
	bot.stored_gun = null
	accelerator.forceMove(src)
	for(var/obj/item/stack/ore/ore in bot.contents)
		ore.forceMove(src)

/obj/structure/minebot_wreck/examine(mob/user)
	. = ..()
	. += span_notice("[serial]. Для ремонта осталось установить: металл — [metal], кабель — [cable], титан — [titanium], манипулятор — [needs_board ? 1 : 0]. Заварите корпус после установки. Монтировка позволяет извлечь модуль.")
	. += span_warning("Если разбить корпус, уцелеет только руда.")

/obj/structure/minebot_wreck/attackby(obj/item/item, mob/user, list/modifiers)
	if(user.a_intent == INTENT_HARM || restoring)
		return ..()
	if(needs_board && istype(item, /obj/item/stock_parts/manipulator))
		needs_board = FALSE
		qdel(item)
	else if(istype(item, /obj/item/stack))
		var/obj/item/stack/stack = item
		var/count
		if(istype(stack, /obj/item/stack/sheet/metal) && metal)
			count = min(metal, stack.amount)
			if(stack.use(count))
				metal -= count
		else if(istype(stack, /obj/item/stack/cable_coil) && cable)
			count = min(cable, stack.amount)
			if(stack.use(count))
				cable -= count
		else if(istype(stack, /obj/item/stack/sheet/mineral/titanium) && titanium)
			count = min(titanium, stack.amount)
			if(stack.use(count))
				titanium -= count
		else
			return ..()
	else
		return ..()
	balloon_alert(user, "детали установлены")
	return ATTACK_CHAIN_BLOCKED_ALL

/obj/structure/minebot_wreck/crowbar_act(mob/user, obj/item/tool)
	if(!length(modules) || !tool.use_tool(src, user, 2 SECONDS, volume = tool.tool_volume) || QDELETED(src) || !length(modules) || restoring)
		return TRUE
	var/path = modules[length(modules)]
	modules -= path
	new path(drop_location())
	return TRUE

/obj/structure/minebot_wreck/welder_act(mob/user, obj/item/tool)
	if(metal || cable || titanium || needs_board || !model)
		balloon_alert(user, "не хватает деталей!")
		return TRUE
	if(!restoring && minebot_slot_available(operator_ref?.resolve() || user, user) && tool.use_tool(src, user, 4 SECONDS, 2, volume = tool.tool_volume) && !QDELETED(src))
		restore_bot(user)
	return TRUE

/obj/structure/minebot_wreck/proc/restore_bot(mob/user)
	if(restoring || !model || metal || cable || titanium || needs_board)
		return
	var/mob/owner = operator_ref?.resolve() || user
	if(!minebot_slot_available(owner, user))
		return
	restoring = TRUE
	var/mob/living/simple_animal/hostile/mining_drone/bot = new model(get_turf(src), owner)
	bot.unit_id = serial
	bot.order = "stop"
	QDEL_NULL(bot.stored_gun)
	bot.stored_gun = accelerator
	accelerator.forceMove(bot)
	accelerator = null
	bot.modules = modules.Copy()
	for(var/path in modules)
		bot.apply_module(path, TRUE)
	for(var/obj/item/stack/ore/ore in contents)
		ore.forceMove(bot)
	bot.notify_operator("Корпус восстановлен. Ожидаю приказов.")
	qdel(src)
	return bot

/obj/structure/minebot_wreck/Destroy()
	// Transfer actual stacks exactly once, even when the wreck is finished by an explosion.
	if(get_turf(src))
		for(var/obj/item/stack/ore/ore in contents)
			ore.forceMove(get_turf(src))
	QDEL_NULL(accelerator)
	return ..()

/obj/effect/temp_visual/minebot_unfold
	icon = 'icons/obj/devices/minebot_parts.dmi'
	icon_state = "unfold"
	duration = 4

/obj/effect/temp_visual/minebot_unload
	icon = 'icons/obj/devices/minebot_parts.dmi'
	icon_state = "unload"
	duration = 4

/obj/effect/temp_visual/minebot_spark
	icon = 'icons/obj/devices/minebot_parts.dmi'
	icon_state = "spark"
	duration = 3
