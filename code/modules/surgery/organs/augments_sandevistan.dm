// Sandevistan and its Cybersun variant, ported from DarkParadise PR #204.
#define SANDEVISTAN_FILTER "sandevistan"
#define SANDEVISTAN_STAMINA_MOD 0.1
#define SANDEVISTAN_CLICK_MOD 0.4
#define SANDEVISTAN_FULLSCREEN "sandevistan"
#define SANDEVISTAN_FLASH "sandevistan_flash"
#define SANDEVISTAN_EMP_GLITCH_CHANCE 50
#define SANDEVISTAN_HEAT_STRAIN 70
#define SANDEVISTAN_HEAT_CRITICAL 100
#define SANDEVISTAN_HEAT_LETHAL 120
#define SANDEVISTAN_HEAT_MAX 150
#define SANDEVISTAN_COOLING_TICK (1 SECONDS)
#define SANDEVISTAN_DASH_RANGE 2
#define SANDEVISTAN_MELEE_DODGE_CHANCE 50
#define SANDEVISTAN_ECHO_DELAY (0.2 SECONDS)
#define SANDEVISTAN_FINISHER_WINDOW (5 SECONDS)
#define SANDEVISTAN_FINISHER_KNOCKDOWN (3 SECONDS)
#define SANDEVISTAN_STRAIN_DAMAGE 20
#define SANDEVISTAN_STRAIN_BLOOD_LOSS 150
#define SANDEVISTAN_CRITICAL_TOX_DAMAGE 60
#define SANDEVISTAN_CRITICAL_BRAIN_DAMAGE 40
#define SANDEVISTAN_CRITICAL_BLEEDING_LIMBS 4
#define SANDEVISTAN_CRITICAL_BLOOD_LOSS 200
#define SANDEVISTAN_CRITICAL_CYANIDE 15
#define SANDEVISTAN_LETHAL_BRAIN_DAMAGE 70
#define SANDEVISTAN_LETHAL_TOX_DAMAGE 100
#define SANDEVISTAN_LETHAL_BLOOD_LOSS 300
#define SANDEVISTAN_LETHAL_OXY_DAMAGE 50

/datum/movespeed_modifier/sandevistan
	flags = IGNORE_NOSLOW
	blacklisted_movetypes = FLOATING
	multiplicative_slowdown = -1.1

/datum/actionspeed_modifier/sandevistan
	multiplicative_slowdown = -0.5

/atom/movable/screen/fullscreen/sandevistan
	icon = 'icons/mob/screen_gen.dmi'
	screen_loc = "WEST,SOUTH to EAST,NORTH"
	icon_state = "flash"
	plane = LIGHTING_PLANE
	layer = LIGHTING_ABOVE_ALL + 1
	blend_mode = BLEND_MULTIPLY
	color = "#9FFFD9"

/obj/effect/temp_visual/decoy/fading/sandevistan
	duration = 3

/obj/effect/temp_visual/decoy/fading/sandevistan/Initialize(mapload, atom/mimiced_atom, trail_color)
	. = ..()
	if(trail_color)
		color = trail_color

/obj/item/organ/internal/cyberimp/brain/sandevistan
	name = "Sandevistan"
	desc = "Нейроимплант, на несколько секунд разгоняющий нервную систему: носитель срывается с места, уходит от пуль и ударов, а его остаточный образ бьёт вслед за ним. Перезарядки нет, предел задаёт только перегрев, и перегретое тело рано или поздно не выдерживает."
	icon = 'icons/obj/augments_extra.dmi'
	icon_state = "qian-ti_sandevistan"
	implant_overlay = null
	slot = INTERNAL_ORGAN_BRAIN_SANDEVISTAN
	origin_tech = "materials=5;programming=5;biotech=5;combat=4"
	actions_types = list(/datum/action/item_action/organ_action/use)
	augment_icon = 'icons/mob/cyberware.dmi'
	augment_state = "sandevistan"
	var/indicator_color = "#00FFFF"
	var/duration = 6 SECONDS
	var/heat_per_use = 40
	var/cooling_rate = 1
	var/echo_damage_mod = 0.4
	var/outline_color = "#00FFFF"
	var/trail_color
	var/active = FALSE
	var/overheat = 0
	var/finisher_ready = FALSE
	var/active_timer
	var/cooling_timer
	var/finisher_timer

/obj/item/organ/internal/cyberimp/brain/sandevistan/get_ru_names()
	return alist(
		NOMINATIVE = "Сандевистан",
		GENITIVE = "Сандевистана",
		DATIVE = "Сандевистану",
		ACCUSATIVE = "Сандевистан",
		INSTRUMENTAL = "Сандевистаном",
		PREPOSITIONAL = "Сандевистане",
	)

/obj/item/organ/internal/cyberimp/brain/sandevistan/render()
	var/mutable_appearance/hardware = ..()
	if(!hardware)
		return null
	var/mutable_appearance/indicator = mutable_appearance(augment_icon, "sandevistan_lights", layer = -INTORGAN_LAYER)
	indicator.color = indicator_color
	indicator.alpha = active ? 255 : 70
	hardware.overlays += indicator
	return hardware

/obj/item/organ/internal/cyberimp/brain/sandevistan/remove(mob/living/carbon/target, special = ORGAN_MANIPULATION_DEFAULT)
	if(owner && target == owner)
		stop_activation()
		deltimer(cooling_timer)
		cooling_timer = null
		overheat = 0
		update_heat_display()
	return ..()

/obj/item/organ/internal/cyberimp/brain/sandevistan/on_owner_death()
	. = ..()
	stop_activation()

/obj/item/organ/internal/cyberimp/brain/sandevistan/emp_act(severity)
	. = ..()
	if(!. || (. & EMP_PROTECT_SELF) || !owner || owner.stat == DEAD)
		return
	stop_activation()
	if(!prob(SANDEVISTAN_EMP_GLITCH_CHANCE / severity))
		return
	add_heat(max(SANDEVISTAN_HEAT_STRAIN - overheat, 0))
	to_chat(owner, span_warning("[DECLENT_RU_CAP(src, NOMINATIVE)] бешено сбоит от ЭМИ!"))

/obj/item/organ/internal/cyberimp/brain/sandevistan/ui_action_click(mob/user, datum/action/action, leftclick)
	if(!owner || user != owner || owner.stat == DEAD)
		return
	if(active)
		owner.balloon_alert(owner, "уже работает!")
		return
	add_heat(heat_per_use)
	set_active(TRUE)
	active_timer = addtimer(CALLBACK(src, PROC_REF(end_activation)), duration, TIMER_STOPPABLE)
	dash()
	if(overheat >= SANDEVISTAN_HEAT_CRITICAL)
		critical_overload()
	else if(overheat >= SANDEVISTAN_HEAT_STRAIN)
		strain()

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/set_active(new_state)
	if(active == new_state)
		return
	active = new_state
	var/mob/living/carbon/human/human_owner = owner
	if(active)
		disarm_finisher()
		owner.add_movespeed_modifier(/datum/movespeed_modifier/sandevistan)
		owner.add_filter(SANDEVISTAN_FILTER, 2, outline_filter(1, outline_color))
		if(istype(human_owner))
			human_owner.physiology.stamina_mod *= SANDEVISTAN_STAMINA_MOD
			human_owner.update_int_organs()
		RegisterSignal(owner, COMSIG_MOVABLE_MOVED, PROC_REF(leave_trail))
		owner.add_actionspeed_modifier(/datum/actionspeed_modifier/sandevistan)
		owner.next_move_modifier *= SANDEVISTAN_CLICK_MOD
		RegisterSignal(owner, COMSIG_HUMAN_TRY_DEFLECT_BULLET, PROC_REF(slip_projectile))
		RegisterSignal(owner, COMSIG_HUMAN_CHECK_SHIELDS, PROC_REF(dodge_melee))
		RegisterSignal(owner, COMSIG_MOB_ITEM_ATTACK, PROC_REF(on_item_attack), override = TRUE)
		RegisterSignal(owner, COMSIG_LIVING_UNARMED_ATTACK, PROC_REF(on_unarmed_attack), override = TRUE)
		owner.overlay_fullscreen(SANDEVISTAN_FLASH, /atom/movable/screen/fullscreen/flash)
		owner.clear_fullscreen(SANDEVISTAN_FLASH, 3)
		owner.overlay_fullscreen(SANDEVISTAN_FULLSCREEN, /atom/movable/screen/fullscreen/sandevistan)
		playsound(owner, 'sound/effects/sandevistan/activate.ogg', 60, TRUE)
		to_chat(owner, span_notice("Зрение обостряется, и время вокруг будто замедляется."))
		return
	owner.remove_movespeed_modifier(/datum/movespeed_modifier/sandevistan)
	owner.remove_filter(SANDEVISTAN_FILTER)
	if(istype(human_owner))
		human_owner.physiology.stamina_mod /= SANDEVISTAN_STAMINA_MOD
		human_owner.update_int_organs()
	UnregisterSignal(owner, list(COMSIG_MOVABLE_MOVED, COMSIG_HUMAN_TRY_DEFLECT_BULLET, COMSIG_HUMAN_CHECK_SHIELDS))
	owner.remove_actionspeed_modifier(/datum/actionspeed_modifier/sandevistan)
	owner.next_move_modifier /= SANDEVISTAN_CLICK_MOD
	owner.clear_fullscreen(SANDEVISTAN_FULLSCREEN, 5)
	playsound(owner, 'sound/effects/sandevistan/deactivate.ogg', 50, TRUE)
	to_chat(owner, span_warning("Мир снова обретает обычную скорость: [declent_ru(NOMINATIVE)] отключается."))

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/add_heat(amount)
	overheat = clamp(overheat + amount, 0, SANDEVISTAN_HEAT_MAX)
	update_heat_display()
	if(overheat && !cooling_timer)
		cooling_timer = addtimer(CALLBACK(src, PROC_REF(cool_tick)), SANDEVISTAN_COOLING_TICK, TIMER_STOPPABLE)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/cool_tick()
	cooling_timer = null
	if(!active)
		overheat = max(overheat - cooling_rate, 0)
		update_heat_display()
	if(overheat)
		cooling_timer = addtimer(CALLBACK(src, PROC_REF(cool_tick)), SANDEVISTAN_COOLING_TICK, TIMER_STOPPABLE)
	else if(owner)
		to_chat(owner, span_notice("[DECLENT_RU_CAP(src, NOMINATIVE)] остывает."))

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/update_heat_display()
	var/heat_color = "#00FFFF"
	if(overheat >= SANDEVISTAN_HEAT_CRITICAL)
		heat_color = "#FF3C46"
	else if(overheat >= SANDEVISTAN_HEAT_STRAIN)
		heat_color = "#FFA53C"
	for(var/datum/action/action as anything in actions)
		action.status_text = overheat ? "<b><font color='[heat_color]'>[round(overheat)]%</font></b>" : null
		action.build_all_button_icons(UPDATE_BUTTON_STATUS)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/dash()
	if(owner.buckled || owner.pulledby || owner.legcuffed || owner.body_position == LYING_DOWN || owner.incapacitated || HAS_TRAIT(owner, TRAIT_IMMOBILIZED))
		return
	for(var/i in 1 to SANDEVISTAN_DASH_RANGE)
		if(!step(owner, owner.dir))
			return

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/slip_projectile(mob/living/carbon/human/source, obj/projectile/hitting_projectile, def_zone)
	SIGNAL_HANDLER
	if(hitting_projectile && has_active_sandevistan(hitting_projectile.firer))
		return NONE
	new /obj/effect/temp_visual/decoy/fading/sandevistan(get_turf(source), source, trail_color || outline_color)
	playsound(source, 'sound/effects/sandevistan/dodge.ogg', 40, TRUE)
	return COMPONENT_BULLET_DEFLECTED

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/dodge_melee(mob/living/carbon/human/source, atom/movable/hitby, attack_text, armour_penetration, damage, attack_type)
	SIGNAL_HANDLER
	if(!(attack_type & (ITEM_ATTACK|UNARMED_ATTACK|LEAP_ATTACK)) || source.body_position == LYING_DOWN || source.incapacitated)
		return NONE
	if(has_active_sandevistan(get_attacker(hitby)) || !prob(SANDEVISTAN_MELEE_DODGE_CHANCE))
		return NONE
	new /obj/effect/temp_visual/decoy/fading/sandevistan(get_turf(source), source, trail_color || outline_color)
	playsound(source, 'sound/effects/sandevistan/dodge.ogg', 40, TRUE)
	source.visible_message(span_danger("[DECLENT_RU_CAP(source, NOMINATIVE)] смазыва[PLUR_ET_YUT(source)]ся в движении, и удар проходит сквозь остаточный образ!"))
	return SHIELD_BLOCK

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/get_attacker(atom/movable/hitby)
	if(isprojectile(hitby))
		var/obj/projectile/projectile = hitby
		return projectile.firer
	if(isitem(hitby))
		return hitby.loc
	return hitby

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/has_active_sandevistan(mob/living/carbon/attacker)
	if(!iscarbon(attacker))
		return FALSE
	var/obj/item/organ/internal/cyberimp/brain/sandevistan/other = attacker.get_organ_slot(INTERNAL_ORGAN_BRAIN_SANDEVISTAN)
	return istype(other) && other.active

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/on_item_attack(mob/living/source, atom/target, list/modifiers, def_zone)
	SIGNAL_HANDLER
	if(!isliving(target) || target == source)
		return
	var/obj/item/weapon = source.get_active_hand()
	if(weapon)
		melee_hit(target, weapon.force, weapon.damtype, weapon.hitsound || 'sound/weapons/genhit1.ogg')

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/on_unarmed_attack(mob/living/carbon/source, atom/target, proximity_flag, list/modifiers)
	SIGNAL_HANDLER
	if(!proximity_flag || source.a_intent != INTENT_HARM || !isliving(target) || target == source || source.can_grab_attack(target, proximity_flag))
		return NONE
	var/mob/living/carbon/human/human_source = source
	var/damage = istype(human_source) ? rand(human_source.dna.species.punchdamagelow, human_source.dna.species.punchdamagehigh) : 0
	melee_hit(target, damage, BRUTE, 'sound/weapons/punch1.ogg')
	return NONE

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/melee_hit(mob/living/target, damage, damage_type, hit_sound)
	if(damage <= 0 || HAS_TRAIT(owner, TRAIT_PACIFISM) || GLOB.pacifism_after_gt)
		return
	if(active)
		addtimer(CALLBACK(src, PROC_REF(echo_strike), owner, target, round(damage * echo_damage_mod), damage_type, hit_sound), SANDEVISTAN_ECHO_DELAY)
		return
	if(!finisher_ready)
		return
	disarm_finisher()
	addtimer(CALLBACK(src, PROC_REF(finish_strike), owner, target), SANDEVISTAN_ECHO_DELAY)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/echo_strike(mob/living/attacker, mob/living/target, damage, damage_type, hit_sound)
	if(owner != attacker || QDELETED(target) || QDELETED(owner) || owner.stat == DEAD || !owner.Adjacent(target))
		return
	new /obj/effect/temp_visual/decoy/fading/sandevistan(get_turf(owner), owner, trail_color || outline_color)
	owner.do_attack_animation(target)
	if(is_strike_blocked(target, damage))
		return
	var/zone = owner.zone_selected
	target.apply_damage(damage, damage_type, zone, target.run_armor_check(zone, MELEE))
	playsound(target, hit_sound, 40, TRUE)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/is_strike_blocked(mob/living/target, damage)
	var/mob/living/carbon/human/human_target = target
	return istype(human_target) && human_target.check_shields(owner, damage, "удар остаточного образа", UNARMED_ATTACK)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/finish_strike(mob/living/attacker, mob/living/target)
	if(owner != attacker || QDELETED(target) || QDELETED(owner) || owner.stat == DEAD || !owner.Adjacent(target))
		return
	if(is_strike_blocked(target, 0))
		return
	target.Knockdown(SANDEVISTAN_FINISHER_KNOCKDOWN)
	shake_camera(target, 3, 2)
	playsound(target, 'sound/effects/sandevistan/dodge.ogg', 50, TRUE)
	owner.visible_message(span_danger("[DECLENT_RU_CAP(owner, NOMINATIVE)] выход[PLUR_IT_YAT(owner)] из разгона сокрушительным ударом и сбива[PLUR_ET_YUT(owner)] [target.declent_ru(ACCUSATIVE)] с ног!"))

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/arm_finisher()
	finisher_ready = TRUE
	finisher_timer = addtimer(CALLBACK(src, PROC_REF(disarm_finisher)), SANDEVISTAN_FINISHER_WINDOW, TIMER_STOPPABLE)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/disarm_finisher()
	finisher_ready = FALSE
	deltimer(finisher_timer)
	finisher_timer = null
	if(owner && !active)
		UnregisterSignal(owner, list(COMSIG_MOB_ITEM_ATTACK, COMSIG_LIVING_UNARMED_ATTACK))

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/stop_activation()
	deltimer(active_timer)
	active_timer = null
	set_active(FALSE)
	disarm_finisher()

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/end_activation()
	deltimer(active_timer)
	active_timer = null
	if(!active)
		return
	set_active(FALSE)
	arm_finisher()
	if(overheat >= SANDEVISTAN_HEAT_LETHAL)
		flatline()

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/leave_trail(mob/living/source, atom/old_loc, movement_dir)
	SIGNAL_HANDLER
	if(!isturf(old_loc))
		return
	var/obj/effect/temp_visual/decoy/fading/sandevistan/afterimage = new(old_loc, source, trail_color)
	afterimage.setDir(movement_dir)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/strain()
	var/mob/living/carbon/human/human_owner = owner
	if(!istype(human_owner))
		return
	to_chat(human_owner, span_warning("Тело ломит от повторного разгона!"))
	shake_camera(human_owner, 5, 3)
	human_owner.Jitter(15 SECONDS)
	human_owner.drop_from_hands()
	var/obj/item/organ/external/chest = human_owner.get_organ(BODY_ZONE_CHEST)
	chest?.internal_bleeding()
	human_owner.apply_damage(SANDEVISTAN_STRAIN_DAMAGE, BRUTE, BODY_ZONE_CHEST)
	human_owner.blood_volume = max(human_owner.blood_volume - SANDEVISTAN_STRAIN_BLOOD_LOSS, 0)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/critical_overload()
	var/mob/living/carbon/human/human_owner = owner
	if(!istype(human_owner))
		return
	to_chat(human_owner, span_userdanger("Кибернетика уходит в критическую перегрузку!"))
	shake_camera(human_owner, 10, 6)
	human_owner.Jitter(30 SECONDS)
	human_owner.EyeBlurry(10 SECONDS)
	human_owner.adjustToxLoss(SANDEVISTAN_CRITICAL_TOX_DAMAGE)
	human_owner.adjustBrainLoss(SANDEVISTAN_CRITICAL_BRAIN_DAMAGE)
	for(var/i in 1 to SANDEVISTAN_CRITICAL_BLEEDING_LIMBS)
		var/obj/item/organ/external/limb = safepick(human_owner.bodyparts)
		limb?.internal_bleeding()
	human_owner.blood_volume = max(human_owner.blood_volume - SANDEVISTAN_CRITICAL_BLOOD_LOSS, 0)
	human_owner.reagents.add_reagent(/datum/reagent/cyanide, SANDEVISTAN_CRITICAL_CYANIDE)

/obj/item/organ/internal/cyberimp/brain/sandevistan/proc/flatline()
	var/mob/living/carbon/human/human_owner = owner
	if(!istype(human_owner) || human_owner.stat == DEAD)
		return
	human_owner.adjustBrainLoss(SANDEVISTAN_LETHAL_BRAIN_DAMAGE)
	human_owner.adjustToxLoss(SANDEVISTAN_LETHAL_TOX_DAMAGE)
	human_owner.blood_volume = max(human_owner.blood_volume - SANDEVISTAN_LETHAL_BLOOD_LOSS, 0)
	human_owner.visible_message(
		span_danger("[DECLENT_RU_CAP(human_owner, NOMINATIVE)] вдруг пада[PLUR_ET_YUT(human_owner)] без сил: кибернетика отключается с треском!"),
		span_userdanger("Тело не выдерживает катастрофической перегрузки!"),
	)
	human_owner.Weaken(10 SECONDS)
	if(human_owner.blood_volume <= BLOOD_VOLUME_SURVIVE)
		human_owner.adjustOxyLoss(SANDEVISTAN_LETHAL_OXY_DAMAGE)

/obj/item/organ/internal/cyberimp/brain/sandevistan/cybersun
	name = "Cybersun Sandevistan"
	desc = "Военный Сандевистан Cybersun. Греется медленнее и остывает быстрее, а остаточный образ бьёт сильнее, но конец у перегрева тот же."
	icon_state = "militech_sandevistan"
	origin_tech = "materials=6;programming=6;biotech=6;combat=6;syndicate=3"
	indicator_color = "#C2185B"
	heat_per_use = 25
	cooling_rate = 1.5
	echo_damage_mod = 0.6
	outline_color = "#C2185B"
	trail_color = "#C2185B"

/obj/item/organ/internal/cyberimp/brain/sandevistan/cybersun/get_ru_names()
	return alist(
		NOMINATIVE = "Сандевистан Cybersun",
		GENITIVE = "Сандевистана Cybersun",
		DATIVE = "Сандевистану Cybersun",
		ACCUSATIVE = "Сандевистан Cybersun",
		INSTRUMENTAL = "Сандевистаном Cybersun",
		PREPOSITIONAL = "Сандевистане Cybersun",
	)

#undef SANDEVISTAN_FILTER
#undef SANDEVISTAN_STAMINA_MOD
#undef SANDEVISTAN_CLICK_MOD
#undef SANDEVISTAN_FULLSCREEN
#undef SANDEVISTAN_FLASH
#undef SANDEVISTAN_EMP_GLITCH_CHANCE
#undef SANDEVISTAN_HEAT_STRAIN
#undef SANDEVISTAN_HEAT_CRITICAL
#undef SANDEVISTAN_HEAT_LETHAL
#undef SANDEVISTAN_HEAT_MAX
#undef SANDEVISTAN_COOLING_TICK
#undef SANDEVISTAN_DASH_RANGE
#undef SANDEVISTAN_MELEE_DODGE_CHANCE
#undef SANDEVISTAN_ECHO_DELAY
#undef SANDEVISTAN_FINISHER_WINDOW
#undef SANDEVISTAN_FINISHER_KNOCKDOWN
#undef SANDEVISTAN_STRAIN_DAMAGE
#undef SANDEVISTAN_STRAIN_BLOOD_LOSS
#undef SANDEVISTAN_CRITICAL_TOX_DAMAGE
#undef SANDEVISTAN_CRITICAL_BRAIN_DAMAGE
#undef SANDEVISTAN_CRITICAL_BLEEDING_LIMBS
#undef SANDEVISTAN_CRITICAL_BLOOD_LOSS
#undef SANDEVISTAN_CRITICAL_CYANIDE
#undef SANDEVISTAN_LETHAL_BRAIN_DAMAGE
#undef SANDEVISTAN_LETHAL_TOX_DAMAGE
#undef SANDEVISTAN_LETHAL_BLOOD_LOSS
#undef SANDEVISTAN_LETHAL_OXY_DAMAGE
