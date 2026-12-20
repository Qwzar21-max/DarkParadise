/// Local A* compares movement time with time spent drilling. The global
/// pathfinder still handles long trips across open terrain.
/mob/living/simple_animal/hostile/mining_drone/proc/local_route(turf/goal, distance, allow_drilling)
	var/static/list/directions = list(NORTH, SOUTH, EAST, WEST)
	var/datum/can_pass_info/info = new(src, get_access())
	var/priority_queue/frontier = new
	var/list/cost = list()
	var/list/previous = list()
	var/list/closed = list()
	cost[loc] = 0
	frontier.enqueue(loc, 0)
	var/turf/best = loc
	var/step_time = boosted_drive ? move_to_delay : 1 SECONDS
	var/drill_time = stored_gun.overheat_time
	var/iterations = 0
	while(!frontier.is_empty() && ++iterations <= 160)
		var/turf/current = frontier.dequeue()
		if(closed[current])
			continue
		closed[current] = TRUE
		if(get_dist(current, goal) <= distance && (distance != 1 || current.Adjacent(goal)))
			best = current
			break
		if(get_dist_euclidean(current, goal) < get_dist_euclidean(best, goal))
			best = current
		for(var/direction in directions)
			var/turf/tile = get_step(current, direction)
			if(!tile || closed[tile] || unreachable[tile] > world.time || traffic_blocked(tile))
				continue
			var/next_cost = cost[current] + step_time
			if(ismineralturf(tile))
				var/turf/simulated/mineral/rock = tile
				if(!allow_drilling || !can_mine(rock) || istype(rock, /turf/simulated/mineral/ancient))
					continue
				next_cost += max(1, rock.hardness) * drill_time
			else if(!safe_ground(tile) || current.LinkBlockedWithAccess(tile, info))
				continue
			if(!isnull(cost[tile]) && cost[tile] <= next_cost)
				continue
			cost[tile] = next_cost
			previous[tile] = current
			frontier.enqueue(tile, next_cost + step_time * (abs(tile.x - goal.x) + abs(tile.y - goal.y)))
	if(best == loc || (get_dist(best, goal) > distance && get_dist(src, goal) <= 10))
		return FALSE
	route = list()
	while(best != loc)
		route.Insert(1, best)
		best = previous[best]
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/drive_route(turf/goal)
	var/turf/tile = route[1]
	if(!tile || get_dist(src, tile) != 1 || tile.z != z)
		return FALSE
	if(ismineralturf(tile))
		if(!is_mining_level(z) || !can_mine(tile) || CheckFriendlyFire(tile) || circuit.is_cut(WIRE_FOCUS))
			return FALSE
		set_activity("прокладка тоннеля")
		if(stored_gun.can_shoot(src) && !OpenFire(tile))
			reject_goal(tile)
		return TRUE
	if(tile == goal && order == "follow me" && !delivery_phase && !rescuing)
		return FALSE
	if(!safe_step(tile))
		return waiting_for_door(tile)
	route.Cut(1, 2)
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/remember_danger(turf/center)
	if(!center || hazards[center] > world.time + 5 SECONDS)
		return
	hazards[center] = world.time + 10 SECONDS
	for(var/mob/living/simple_animal/hostile/mining_drone/peer in range(7, src))
		if(peer != src && peer.operator_ref?.resolve() == operator_ref?.resolve())
			peer.hazards[center] = world.time + 10 SECONDS

/mob/living/simple_animal/hostile/mining_drone/proc/dangerous(turf/tile)
	for(var/turf/point as anything in hazards)
		if(point && point.z == tile.z && get_dist(tile, point) <= 2 && hazards[point] > world.time)
			return TRUE
	return FALSE

/// Check both the active wall and a primed chunk, including a carried one.
/mob/living/simple_animal/hostile/mining_drone/proc/evade_hazards()
	var/turf/danger
	for(var/atom/thing as anything in range(7, src))
		if(istype(thing, /turf/simulated/mineral/gibtonite))
			var/turf/simulated/mineral/gibtonite/deposit = thing
			if(deposit.is_detonating())
				danger = deposit
				break
		else if(istype(thing, /obj/item/twohanded/required/gibtonite))
			var/obj/item/twohanded/required/gibtonite/chunk = thing
			if(chunk.primed)
				danger = get_turf(chunk)
				break
		else if(isliving(thing))
			var/obj/item/twohanded/required/gibtonite/held = locate() in thing
			if(held?.primed)
				danger = get_turf(thing)
				break
		else if(istype(thing, /obj/effect/temp_visual/goliath_tentacle) && get_dist(src, thing) <= 1)
			danger = get_turf(thing)
	if(!danger)
		return FALSE
	clear_task()
	remember_danger(danger)
	set_activity("отступление")
	// Gain distance immediately. A far endpoint alone can send the first step
	// towards the blast when the bot is close to the edge of a room.
	next_decision = world.time + 0.4 SECONDS
	var/away = get_dir(danger, src)
	if(!away)
		away = NORTH
	for(var/angle in list(0, 45, -45, 90, -90))
		var/turf/escape = get_step(src, turn(away, angle))
		if(escape && get_dist(src, danger) < get_dist(escape, danger) && !(locate(/mob/living) in escape) && safe_step(escape, TRUE))
			return TRUE
	// A cornered drone may have to move sideways first.
	var/static/list/directions = list(NORTH, SOUTH, EAST, WEST)
	var/list/queue = list(loc)
	var/list/first = list()
	first[loc] = loc
	var/datum/can_pass_info/info = new(src, get_access())
	var/turf/best = loc
	var/i = 1
	while(i <= length(queue) && i <= 72)
		var/turf/tile = queue[i++]
		if(get_dist_euclidean(tile, danger) > get_dist_euclidean(best, danger))
			best = tile
		for(var/direction in directions)
			var/turf/next = get_step(tile, direction)
			if(!safe_ground(next, TRUE) || first[next] || next == danger || traffic_blocked(next) || tile.LinkBlockedWithAccess(next, info))
				continue
			first[next] = tile == loc ? next : first[tile]
			queue += next
	if(best != loc)
		safe_step(first[best], TRUE)
	next_decision = world.time + 0.4 SECONDS
	return TRUE

/mob/living/simple_animal/hostile/mining_drone/proc/hostile_fauna(mob/living/creature)
	if(!is_lavaland_fauna(creature) && !istype(creature, /mob/living/simple_animal/hostile/megafauna))
		return FALSE
	var/mob/living/simple_animal/beast = creature
	return !beast.tame && !beast.master_commander && creature != operator_ref?.resolve() && CanAttack(creature)

/mob/living/simple_animal/hostile/mining_drone/proc/explore()
	var/turf/best
	var/best_score = -INFINITY
	for(var/direction in shuffle(GLOB.alldirs))
		var/turf/tile = get_step(src, direction)
		if(!safe_ground(tile) || traffic_blocked(tile))
			continue
		var/score = (direction == dir ? 3 : 0) - (visited[tile] > world.time ? 12 : 0)
		if(score > best_score)
			best_score = score
			best = tile
	if(!best || !safe_step(best))
		steer()

/// Prefer two tiles of clearance. Never step back into a live charge to fire.
/mob/living/simple_animal/hostile/mining_drone/proc/dodge_charge(list/lane)
	var/clearance = INFINITY
	for(var/turf/point as anything in lane)
		clearance = min(clearance, get_dist(src, point))
	if(clearance > 2)
		return FALSE
	next_decision = world.time + 0.3 SECONDS
	set_activity("уклонение")
	var/turf/best
	var/best_score = -INFINITY
	for(var/direction in GLOB.alldirs)
		var/turf/spot = get_step(src, direction)
		if(!safe_ground(spot) || (locate(/mob/living) in spot) || (locate(/obj/effect/temp_visual/goliath_tentacle) in spot) || !Adjacent(spot))
			continue
		var/gap = INFINITY
		for(var/turf/point as anything in lane)
			gap = min(gap, get_dist(spot, point))
		var/score = gap * 10 - !!ISDIAGONALDIR(direction)
		if(gap > clearance && score > best_score)
			best_score = score
			best = spot
	if(best && clearance < 2)
		safe_step(best)
	return TRUE

/// Advance to the edge of effective range, then use the reload to open a gap.
/mob/living/simple_animal/hostile/mining_drone/proc/combat_step(mob/living/enemy, reach, reloading)
	var/distance = get_dist_euclidean(src, enemy)
	var/desired = reloading ? reach + 1 : reach
	var/blocked = distance <= reach && CheckFriendlyFire(enemy)
	if(reloading && distance >= desired && !blocked)
		return
	var/turf/best
	var/best_score = -INFINITY
	for(var/direction in GLOB.alldirs)
		var/turf/spot = get_step(src, direction)
		if(!safe_ground(spot) || (locate(/mob/living) in spot) || (locate(/obj/effect/temp_visual/goliath_tentacle) in spot) || !Adjacent(spot))
			continue
		var/gap = get_dist_euclidean(spot, enemy)
		if(get_dist(spot, enemy) <= 1 && get_dist(src, enemy) > 1)
			continue
		if(reloading && gap < distance)
			continue
		var/score = -abs(gap - desired)
		if(!reloading && gap <= reach)
			score += 2
		if(blocked && get_dir(spot, enemy) != get_dir(src, enemy))
			score += 3
		if(score > best_score)
			best_score = score
			best = spot
	if(best && safe_step(best))
		return
	if(!reloading && distance > reach)
		navigate_to_goal(enemy, max(1, reach - 1))

/mob/living/simple_animal/hostile/mining_drone/get_access()
	. = ..()
	if(. != IGNORE_ACCESS && is_mining_level(z))
		. |= list(ACCESS_MINING, ACCESS_MINING_STATION)

// The operator may walk through us, but we must never push them out of the way.
/mob/living/simple_animal/hostile/mining_drone/MobBump(mob/living/bumped_mob)
	if(bumped_mob == operator_ref?.resolve() || istype(bumped_mob, /mob/living/simple_animal/hostile/mining_drone))
		return TRUE
	return ..()

/mob/living/simple_animal/hostile/mining_drone/proc/traffic_priority()
	if(!(/obj/item/mine_bot_upgrade/rescue in modules))
		return 0
	if(pulling && pulling == operator_ref?.resolve())
		return 3
	return rescuing ? 2 : 1

/mob/living/simple_animal/hostile/mining_drone/proc/yields_to(mob/living/traveller)
	if(traveller == operator_ref?.resolve())
		return TRUE
	var/mob/living/simple_animal/hostile/mining_drone/medic = traveller
	if(istype(medic))
		return medic.traffic_priority() > traffic_priority()
	medic = traveller.pulledby
	return istype(medic) && medic.pulling == traveller && medic.traffic_priority() == 3

/mob/living/simple_animal/hostile/mining_drone/proc/traffic_blocked(turf/tile)
	for(var/mob/living/simple_animal/hostile/mining_drone/other in tile)
		if(other != src && !other.yields_to(src))
			return TRUE
	var/mob/living/owner = operator_ref?.resolve()
	return owner && owner.loc == tile && owner != pulling && owner.density && owner.body_position != LYING_DOWN

/// Move aside after entry succeeds. Leave the trailing tile clear for a patient.
/// In a full corridor the pair can still pass without breaking the pull.
/mob/living/simple_animal/hostile/mining_drone/proc/yield_tile(datum/source, atom/movable/arrived, atom/old_loc)
	SIGNAL_HANDLER
	if(!isliving(arrived) || arrived == src || !isturf(old_loc) || get_dist(src, old_loc) != 1 || !yields_to(arrived))
		return
	if(client || stat || anchored || pulledby || pulling || buckled || !circuit || circuit.is_cut(WIRE_MAIN_POWER1) || circuit.is_cut(WIRE_MOTOR1))
		return
	var/back = get_dir(src, old_loc)
	for(var/angle in list(0, 90, -90, 45, -45, 135, -135))
		if(!angle && arrived.pulling)
			continue
		var/turf/spot = get_step(src, turn(back, angle))
		if(!safe_ground(spot) || !Adjacent(spot) || (locate(/mob/living) in spot) || (locate(/obj/effect/temp_visual/goliath_tentacle) in spot))
			continue
		if(safe_step(spot))
			route = null
			return

/// A bump starts an asynchronous opening cycle. Keep the route until the door opens.
/mob/living/simple_animal/hostile/mining_drone/proc/waiting_for_door(turf/tile)
	var/obj/machinery/door/door = locate() in tile
	return door && door.density && door.operating && door.allowed(src)
