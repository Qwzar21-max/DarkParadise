/**
 * ##temporary_body
 *
 * Used on living mobs when they are meant to be a 'temporary body'
 * Holds a reference to an old mind & body, to put them back in
 * once the body this component is attached to, is being deleted.
 */
/datum/component/temporary_body
	///The old mind we will be put back into when parent is being deleted.
	var/datum/weakref/old_mind_ref
	///The old body we will be put back into when parent is being deleted.
	var/datum/weakref/old_body_ref
	/// Returns the mind if the parent dies by any means
	var/delete_on_death = FALSE
	var/original_death_time
	var/started_as_observer
	var/can_reenter = TRUE
	var/restored = FALSE

/datum/component/temporary_body/Initialize(datum/mind/old_mind, mob/living/old_body, delete_on_death = FALSE, mob/dead/observer/original_ghost)
	if(!isliving(parent))
		return COMPONENT_INCOMPATIBLE
	if(old_mind)
		src.old_mind_ref = WEAKREF(old_mind)
	if(original_ghost)
		original_death_time = original_ghost.persistent_client?.time_of_death
		started_as_observer = original_ghost.started_as_observer
		can_reenter = original_ghost.can_reenter_corpse
	if(istype(old_body))
		ADD_TRAIT(old_body, TRAIT_MIND_TEMPORARILY_GONE, src.UID())
		src.old_body_ref = WEAKREF(old_body)
	src.delete_on_death = delete_on_death

/datum/component/temporary_body/RegisterWithParent()
	RegisterSignal(parent, COMSIG_QDELETING, PROC_REF(on_parent_destroy))
	RegisterSignal(parent, COMSIG_MOB_GHOSTIZE, PROC_REF(restore_ghost))

	if(delete_on_death)
		RegisterSignal(parent, COMSIG_LIVING_DEATH, PROC_REF(on_parent_destroy))

/datum/component/temporary_body/UnregisterFromParent()
	UnregisterSignal(parent, list(COMSIG_QDELETING, COMSIG_MOB_GHOSTIZE, COMSIG_LIVING_DEATH))

/datum/component/temporary_body/PostTransfer()
	if(!isliving(parent))
		return COMPONENT_INCOMPATIBLE

/**
 * Sends the mind of the temporary body back into their previous host
 * If the previous host is alive, we'll force them into the body.
 * Otherwise we'll let them hang out as a ghost still.
 */
/datum/component/temporary_body/proc/on_parent_destroy()
	SIGNAL_HANDLER
	if(restored)
		return
	var/mob/living/living_parent = parent
	if(!living_parent.ghostize())
		restore_ghost(living_parent, living_parent.get_ghost(TRUE))

/// Restore immediately on voluntary ghosting too. The temporary corpse may persist until cleanup.
/datum/component/temporary_body/proc/restore_ghost(mob/living/source, mob/dead/observer/ghost)
	SIGNAL_HANDLER
	if(restored)
		return
	restored = TRUE
	var/datum/mind/old_mind = old_mind_ref?.resolve()
	var/mob/living/old_body = old_body_ref?.resolve()
	if(old_body)
		REMOVE_TRAIT(old_body, TRAIT_MIND_TEMPORARILY_GONE, src.UID())
	if(!ghost)
		return
	ghost.mind = old_mind
	ghost.started_as_observer = started_as_observer
	ghost.can_reenter_corpse = can_reenter && ghost.can_reenter_corpse
	if(!isnull(original_death_time))
		ghost.persistent_client?.time_of_death = original_death_time
	if(ghost.can_reenter_corpse && old_body && old_body.stat != DEAD && old_mind?.current == old_body && !old_body.key)
		ghost.reenter_corpse()
