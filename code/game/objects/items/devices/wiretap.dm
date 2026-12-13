/obj/item/storage/box/wiretap
	name = "wiretapping kit"
	desc = "A box containing a receiver and three paired surveillance bugs."

/obj/item/storage/box/wiretap/populate_contents()
	var/obj/item/taperecorder/wiretap/receiver = new(src)
	for(var/index in 1 to 3)
		var/obj/item/wiretap_bug/bug = new(src)
		bug.receiver_ref = WEAKREF(receiver)

/obj/item/taperecorder/wiretap
	name = "wiretap receiver"
	desc = "A modified recorder that picks up speech through its paired bugs. Use it in your active hand (Z) to start or stop recording, then Alt-Click to play the tape."
	silent_mode = TRUE
	records_locally = FALSE
	/// Paired bugs in the same area may all pick up the same utterance.
	var/last_speech_time = -1
	var/last_speaker_ref
	var/last_message

/obj/item/taperecorder/wiretap/proc/receive_speech(mob/living/speaker, message)
	if(!recording || !mytape || mytape.ruined)
		return
	var/speaker_ref = UID_of(speaker)
	if(last_speech_time == world.time && last_speaker_ref == speaker_ref && last_message == message)
		return
	last_speech_time = world.time
	last_speaker_ref = speaker_ref
	last_message = message
	record_speech(speaker, message)

/obj/item
	/// A surveillance bug attached to the outside of this item.
	var/obj/item/wiretap_bug/attached_wiretap

/obj/item/proc/can_host_wiretap()
	return !(item_flags & ABSTRACT) && (isclothing(src) || istype(src, /obj/item/storage/backpack) || istype(src, /obj/item/storage/belt) || istype(src, /obj/item/storage/bag))

/obj/item/proc/search_for_wiretap(mob/living/user, atom/reach_target)
	if(!can_host_wiretap() || !user.can_perform_action(reach_target, FORBID_TELEKINESIS_REACH | ALLOW_RESTING))
		return
	var/obj/item/wiretap_bug/bug = attached_wiretap
	var/list/search_targets = list(reach_target) | src
	if(!do_after(user, 4 SECONDS, search_targets, DA_IGNORE_SLOWDOWNS, max_interact_count = 1, cog_icon = null))
		return
	if(QDELETED(src) || QDELETED(reach_target) || !user.can_perform_action(reach_target, FORBID_TELEKINESIS_REACH | ALLOW_RESTING))
		return
	if(QDELETED(bug) || attached_wiretap != bug)
		to_chat(user, span_notice("You find no bug attached to [src]."))
		return
	bug.detach_from_host()
	bug.forceMove(user.drop_location())
	user.put_in_hands(bug)
	to_chat(user, span_notice("You remove [bug] from [src]."))

/obj/item/click_alt_secondary(mob/user)
	if(isliving(user) && can_host_wiretap())
		search_for_wiretap(user, src)

/obj/item/wiretap_bug
	name = "surveillance bug"
	desc = "A miniature microphone. Activate it in your hand (Z), then click a worn item in someone's strip panel to plant it. Alt-Right-Click the gear to search for and remove the bug."
	icon = 'icons/obj/wiretap.dmi'
	icon_state = "bug_off"
	w_class = WEIGHT_CLASS_TINY
	var/active = FALSE
	var/datum/weakref/receiver_ref
	var/obj/item/host

/obj/item/wiretap_bug/attack_self(mob/user)
	active = !active
	update_icon(UPDATE_ICON_STATE)
	to_chat(user, span_notice("You switch [src] [active ? "on" : "off"]."))

/obj/item/wiretap_bug/update_icon_state()
	icon_state = active ? "bug_on" : "bug_off"

/obj/item/wiretap_bug/Destroy()
	detach_from_host()
	receiver_ref = null
	return ..()

/obj/item/wiretap_bug/proc/plant(mob/living/user, mob/living/carbon/human/wearer, obj/item/gear)
	var/slot = wearer.get_slot_by_item(gear)
	if(!slot || (slot & ITEM_SLOT_HANDS) || !can_plant(user, wearer, gear))
		to_chat(user, span_notice("Choose a visible piece of clothing, a bag, or a belt."))
		return
	if(!active)
		to_chat(user, span_warning("Switch [src] on before planting it."))
		return
	if(!do_after(user, 5 SECONDS, list(wearer, gear), DA_IGNORE_SLOWDOWNS, max_interact_count = 1, interaction_key = src, cog_icon = null))
		return
	if(QDELETED(src) || QDELETED(wearer) || QDELETED(gear) || !active || !can_plant(user, wearer, gear))
		return
	if(wearer.get_slot_by_item(gear) != slot)
		return
	if(gear.attached_wiretap)
		to_chat(user, span_warning("There is already a bug attached to [gear]."))
		return
	if(!user.temporarily_remove_item_from_inventory(src))
		return
	// Let the gear receive speech so the bug stays out of storage contents.
	moveToNullspace()
	host = gear
	gear.attached_wiretap = src
	gear.become_hearing_sensitive(UNIQUE_TRAIT_SOURCE(src))
	RegisterSignal(gear, COMSIG_MOVABLE_HEAR, PROC_REF(on_host_hear))
	RegisterSignal(gear, COMSIG_ATOM_EMP_ACT, PROC_REF(on_host_emp))
	RegisterSignal(gear, COMSIG_QDELETING, PROC_REF(on_host_deleted))
	to_chat(user, span_notice("You attach [src] to [gear]."))
	add_attack_logs(user, wearer, "Planted [src] on [gear]")

/obj/item/wiretap_bug/proc/can_plant(mob/living/user, mob/living/carbon/human/wearer, obj/item/gear)
	return !host && user.get_active_hand() == src && gear.loc == wearer && gear.can_host_wiretap() && user.can_perform_action(wearer, FORBID_TELEKINESIS_REACH | ALLOW_RESTING)

/obj/item/wiretap_bug/proc/detach_from_host()
	if(!host)
		return
	UnregisterSignal(host, list(COMSIG_MOVABLE_HEAR, COMSIG_ATOM_EMP_ACT, COMSIG_QDELETING))
	host.lose_hearing_sensitivity(UNIQUE_TRAIT_SOURCE(src))
	host.attached_wiretap = null
	host = null

/obj/item/wiretap_bug/proc/on_host_deleted(obj/item/gear)
	SIGNAL_HANDLER
	qdel(src)

/obj/item/wiretap_bug/proc/on_host_emp(obj/item/gear, severity, protection)
	SIGNAL_HANDLER
	if(!(protection & EMP_PROTECT_CONTENTS))
		qdel(src)

/obj/item/wiretap_bug/proc/on_host_hear(obj/item/gear, list/hearing_args)
	SIGNAL_HANDLER
	var/mob/living/speaker = hearing_args[HEARING_SPEAKER]
	if(!isliving(speaker) || hearing_args[HEARING_RADIO_FREQ])
		return
	var/turf/gear_turf = get_turf(gear)
	var/turf/speaker_turf = get_turf(speaker)
	if(!gear_turf || !speaker_turf || gear_turf.z != speaker_turf.z || get_dist(gear_turf, speaker_turf) > min(3, hearing_args[HEARING_RANGE]))
		return
	var/obj/item/taperecorder/wiretap/receiver = receiver_ref?.resolve()
	receiver?.receive_speech(speaker, hearing_args[HEARING_RAW_MESSAGE])
