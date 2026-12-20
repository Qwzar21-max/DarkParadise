/datum/unit_test/room_test/minebot/Run()
	var/turf/start = run_loc_floor_bottom_left
	var/turf/middle = get_step(start, EAST)
	var/turf/end = get_step(middle, EAST)
	var/mob/living/carbon/human/miner = allocate(/mob/living/carbon/human, get_step(start, NORTH))
	var/mob/living/simple_animal/hostile/mining_drone/bot = allocate(/mob/living/simple_animal/hostile/mining_drone, start, miner)
	var/mob/living/simple_animal/hostile/mining_drone/partner = allocate(bot.type, middle, miner)
	bot.receive_order(partner, "mine")
	TEST_ASSERT_EQUAL(bot.order, "wander", "A stranger commanded the bot")
	bot.Hear(miner, null, "[bot.unit_id], Mine!", message_range = 7)
	TEST_ASSERT_EQUAL(bot.order, "mine", "Addressed voice order was ignored")
	TEST_ASSERT(bot.CheckFriendlyFire(end), "Unmodified gun fired through a minebot")
	var/obj/item/borg/upgrade/modkit/minebot_passthrough/kit = allocate(/obj/item/borg/upgrade/modkit/minebot_passthrough, bot.stored_gun)
	TEST_ASSERT(kit.install(bot.stored_gun, miner), "Could not install passthrough")
	TEST_ASSERT_NOT(bot.CheckFriendlyFire(end), "Passthrough did not clear the line of fire")
	var/obj/projectile/kinetic/shot = allocate(/obj/projectile/kinetic, start)
	bot.stored_gun.modify_projectile(shot)
	TEST_ASSERT(is_type_in_typecache(partner, shot.ignored_mob_types), "Projectile could hit partner")
	miner.forceMove(end)
	TEST_ASSERT(bot.CheckFriendlyFire(end), "Passthrough ignored the owner")
	var/obj/item/stack/ore/iron/ore = allocate(/obj/item/stack/ore/iron, get_step(start, NORTH))
	bot.CollectOre()
	TEST_ASSERT_NOT(ore.loc == bot, "Default collector reached an adjacent tile")
	var/obj/item/mine_bot_upgrade/collector/module = allocate(/obj/item/mine_bot_upgrade/collector)
	module.upgrade_bot(bot, miner)
	bot.CollectOre()
	TEST_ASSERT_EQUAL(ore.loc, bot, "Upgraded collector missed adjacent ore")
	bot.receive_order(miner, "выгрузи")
	TEST_ASSERT_EQUAL(ore.loc, start, "Drop failed")
	TEST_ASSERT_NOT(bot.auto_collect, "Drop left the collector active")

	// Fire through the partner using the same click path as a player.
	partner.receive_order(miner, "stop")
	miner.forceMove(get_step(start, NORTH))
	var/floor_type = end.type
	end = end.ChangeTurf(/turf/simulated/mineral)
	bot.RangedAttack(end)
	sleep(1 SECONDS)
	var/rock_broken = !ismineralturf(get_step(middle, EAST))
	end = get_step(middle, EAST)
	end.ChangeTurf(floor_type)
	TEST_ASSERT_EQUAL(bot.stored_gun.shots_counter, 1, "The built-in gun never fired")
	TEST_ASSERT(rock_broken, "The shot failed to drill the rock behind the partner")
	TEST_ASSERT_EQUAL(partner.health, partner.maxHealth, "The passthrough shot damaged the partner")

	partner.forceMove(get_step(middle, NORTH))
	miner.forceMove(get_step(middle, EAST))
	bot.receive_order(miner, "follow me")
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT_EQUAL(bot.loc, middle, "Follow failed to advance towards the owner")
	bot.OnUnarmedAttack(ore, TRUE)
	TEST_ASSERT_EQUAL(ore.loc, bot, "Manual ore pickup failed")

	// Empty rock at the corner of a three-tile square is beyond the KA's reach.
	bot.forceMove(start)
	partner.forceMove(get_step(start, WEST))
	bot.receive_order(miner, "mine")
	bot.next_decision = world.time + 10 SECONDS
	var/turf/corner = locate(start.x + 3, start.y + 3, start.z)
	var/original_type = corner.type
	corner = corner.ChangeTurf(/turf/simulated/mineral)
	bot.work_target = corner
	bot.stored_gun.reload()
	bot.work(view(7, bot))
	var/approached = bot.loc == get_step(start, NORTHEAST) && bot.stored_gun.shots_counter == 1
	bot.work(view(7, bot))
	sleep(1 SECONDS)
	var/empty_rock_broken = !ismineralturf(corner)
	bot.work(view(7, bot))
	var/released = !bot.work_target && bot.activity == "поиск"
	corner.ChangeTurf(original_type)
	TEST_ASSERT(approached, "Drone fired at an unreachable diagonal instead of approaching")
	TEST_ASSERT(empty_rock_broken, "The drone failed to drill empty rock after approaching")
	TEST_ASSERT(released, "Drone kept targeting the mined floor when no ore dropped")

	var/obj/item/minebot_controller/controller = allocate(/obj/item/minebot_controller)
	TEST_ASSERT(icon_exists(controller.icon, controller.icon_state), "Controller sprite is missing")
	var/obj/item/mine_bot_upgrade/mobility/drive = allocate(/obj/item/mine_bot_upgrade/mobility)
	var/old_recharge = bot.stored_gun.overheat_time
	var/old_speed = bot.speed
	drive.upgrade_bot(bot, miner)
	bot.forceMove(start)
	bot.receive_order(miner, "follow me")
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT_EQUAL(bot.loc, middle, "Upgraded drive failed to move")
	TEST_ASSERT_EQUAL(bot.next_decision, world.time + 0.4 SECONDS, "Drive did not shorten the step interval")
	TEST_ASSERT(bot.speed < old_speed, "Drive did not reduce player movement delay")
	TEST_ASSERT_EQUAL(bot.stored_gun.overheat_time, old_recharge, "Drive altered gun recharge")

	bot.forceMove(start)
	bot.receive_order(miner, "mine")
	var/obj/item/mine_bot_upgrade/scanner/scanner = allocate(/obj/item/mine_bot_upgrade/scanner)
	scanner.upgrade_bot(bot, miner)
	TEST_ASSERT(bot.ore_scanner, "Scanner installation failed")
	var/turf/front = get_step(start, NORTH)
	var/turf/simulated/mineral/vein = get_step(front, NORTH)
	vein = vein.ChangeTurf(/turf/simulated/mineral)
	vein.scan_state = "rock_iron"
	front = front.ChangeTurf(/turf/simulated/mineral)
	var/turf/approach = bot.scan_deposits(view(7, bot), list())
	var/respected_claim = !bot.scan_deposits(view(7, bot), list(front))
	front.ChangeTurf(floor_type)
	var/found_vein = bot.scan_deposits(view(7, bot), list()) == vein
	vein.ChangeTurf(floor_type)
	TEST_ASSERT(approach == get_step(start, NORTH), "Scanner did not select the exposed rock in front of a vein")
	TEST_ASSERT(respected_claim, "Scanner targeted a partner's rock")
	TEST_ASSERT(found_vein, "Scanner failed to advance after a tunnel opened")

	var/obj/item/mining_drone_cube/advanced/cube = allocate(/obj/item/mining_drone_cube/advanced, start)
	TEST_ASSERT(icon_exists(cube.icon, cube.icon_state), "Mk II cube sprite missing")
	cube.attack_self(miner)
	var/mob/living/simple_animal/hostile/mining_drone/advanced/advanced = locate() in start
	TEST_ASSERT_NOTNULL(advanced, "Advanced cube deployed the wrong drone")
	allocated += advanced
	TEST_ASSERT_EQUAL(advanced.operator_ref.resolve(), miner, "Mk II owner not linked")
	TEST_ASSERT_EQUAL(bot.stored_gun.max_mod_capacity, 100, "Standard drone capacity changed")
	TEST_ASSERT_EQUAL(advanced.stored_gun.max_mod_capacity, 150, "Mk II did not receive extra capacity")
	for(var/i in 1 to 5)
		var/obj/item/borg/upgrade/modkit/damage/kit_damage = allocate(/obj/item/borg/upgrade/modkit/damage, start)
		TEST_ASSERT(kit_damage.install(advanced.stored_gun, miner), "Could not install damage module [i] on Mk II")
	TEST_ASSERT_EQUAL(advanced.stored_gun.get_remaining_mod_capacity(), 0, "Five damage kits should fill Mk II")
	var/obj/item/borg/upgrade/modkit/range/extension = allocate(/obj/item/borg/upgrade/modkit/range, start)
	TEST_ASSERT_NOT(extension.install(advanced.stored_gun, miner), "Mk II exceeded its capacity")
	advanced.stored_gun.deattach_modkits()
	TEST_ASSERT(extension.install(advanced.stored_gun, miner), "Range kit failed after module removal")
	TEST_ASSERT_EQUAL(advanced.accelerator_range(), /obj/projectile/kinetic::range + extension.modifier, "Drone ignored range module")

	var/mob/living/carbon/human/intruder = allocate(/mob/living/carbon/human, get_step(start, WEST))
	var/list/normal = controller.ui_data(intruder)
	TEST_ASSERT_NOT(length(normal["bots"]) || length(normal["foreignBots"]), "Unmodified controller exposed another miner's drones")
	TEST_ASSERT_NOT(controller.take_over(intruder, bot), "Unmodified controller captured a drone")
	TEST_ASSERT(controller.emag_act(intruder), "Controller rejected EMAG")
	TEST_ASSERT_NOT(controller.emag_act(intruder), "Controller accepted another EMAG")
	var/list/hacked = controller.ui_data(intruder)
	TEST_ASSERT(bot.unit_id in hacked["foreignBots"], "Hacked controller did not find target")
	TEST_ASSERT(controller.take_over(intruder, bot), "In-range takeover failed")
	bot.receive_order(miner, "mine")
	TEST_ASSERT_EQUAL(bot.order, "stop", "Old owner still controls the bot")
	bot.receive_order(intruder, "follow me")
	TEST_ASSERT_EQUAL(bot.order, "follow me", "New owner cannot command the bot")
	TEST_ASSERT_EQUAL(partner.operator_ref.resolve(), miner, "Takeover affected other drones")
	bot.forceMove(locate(1, 1, start.z == 1 ? 2 : 1))
	var/list/disconnected = controller.ui_data(intruder)
	var/offline_count = disconnected["offline"]
	var/remote_capture = controller.take_over(miner, bot)
	bot.forceMove(start)
	TEST_ASSERT_EQUAL(offline_count, 1, "Missing out-of-range indicator")
	TEST_ASSERT_NOT(remote_capture, "Captured drone without signal")
	TEST_ASSERT(controller.take_over(miner, bot), "Could not recover the bot")

	// A temporary wall blocks both diagonal shortcuts to the operator.
	advanced.forceMove(run_loc_floor_top_right)
	partner.forceMove(get_step(start, WEST))
	miner.forceMove(get_step(middle, EAST))
	bot.receive_order(miner, "follow me")
	var/list/walls = list()
	for(var/offset in -1 to 1)
		var/turf/blocker = locate(middle.x, middle.y + offset, start.z)
		walls += blocker.ChangeTurf(/turf/simulated/wall)
	for(var/i in 1 to 8)
		bot.next_decision = 0
		bot.process()
		if(bot.Adjacent(miner))
			break
	var/went_around = bot.Adjacent(miner)
	for(var/turf/wall as anything in walls)
		wall.ChangeTurf(floor_type)
	TEST_ASSERT(went_around, "Drone could not follow around a wall")

	// A second drone queues behind the first, then fills a free neighbouring spot.
	walls.Cut()
	bot.forceMove(start)
	partner.forceMove(middle)
	partner.receive_order(miner, "follow me")
	for(var/x_coord in start.x - 1 to start.x + 3)
		for(var/side in list(-1, 1))
			var/turf/barrier = locate(x_coord, start.y + side, start.z)
			walls += barrier.ChangeTurf(/turf/simulated/wall)
	bot.next_decision = 0
	bot.process()
	var/queued = bot.loc == start && !bot.unreachable[miner.loc]
	for(var/turf/wall as anything in walls)
		wall.ChangeTurf(floor_type)
	TEST_ASSERT(queued, "Drone did not wait in single file")
	for(var/i in 1 to 4)
		bot.next_decision = 0
		bot.process()
	TEST_ASSERT(bot.Adjacent(miner) && bot.loc != partner.loc && bot.loc != miner.loc, "Drones did not spread around the operator")

	// Real module limits and behaviour on wire cuts.
	var/obj/item/mine_bot_upgrade/repair/repair = allocate(/obj/item/mine_bot_upgrade/repair, start)
	TEST_ASSERT_NOT(repair.upgrade_bot(bot, miner), "Standard bot accepted a fourth module")
	TEST_ASSERT(repair.upgrade_bot(advanced, miner), "Repair module installation failed")
	advanced.adjustHealth(10)
	advanced.maintenance()
	TEST_ASSERT_EQUAL(advanced.health, advanced.maxHealth - 10, "Repaired during combat cooldown")
	advanced.next_repair = 0
	advanced.maintenance()
	TEST_ASSERT_EQUAL(advanced.health, advanced.maxHealth - 7, "Self-repair failed")
	advanced.circuit.cut(WIRE_REMOTE_RX)
	TEST_ASSERT_NOT(controller.in_signal_range(miner, advanced), "Cut receiver still accepts orders")
	advanced.circuit.cut(WIRE_REMOTE_RX)
	TEST_ASSERT(controller.in_signal_range(miner, advanced), "Repaired receiver remained offline")

	partner.forceMove(run_loc_floor_top_right)
	bot.forceMove(start)
	bot.receive_order(miner, "follow me")
	// Keep the operator out of the route while comparing drill and bypass time.
	miner.forceMove(run_loc_floor_top_right)
	var/turf/detour = middle.ChangeTurf(/turf/simulated/mineral)
	var/turf/far_goal = locate(start.x + 4, start.y, start.z)
	var/short_bypass = bot.local_route(far_goal, 0, TRUE) && !(detour in bot.route)
	bot.clear_task()
	var/slow_tunnel = partner.local_route(far_goal, 0, FALSE)
	detour.ChangeTurf(floor_type)
	TEST_ASSERT(short_bypass, "Drive should prefer a short bypass over slow drilling")
	TEST_ASSERT(slow_tunnel, "No path found across an open test room")
	walls.Cut()
	for(var/offset in -1 to 3)
		var/turf/blocker = locate(middle.x, middle.y + offset, start.z)
		walls += blocker.ChangeTurf(/turf/simulated/mineral)
	var/tunnel = bot.local_route(far_goal, 0, TRUE) && bot.route[1] == middle
	bot.clear_task()
	for(var/turf/wall as anything in walls)
		wall.ChangeTurf(floor_type)
	TEST_ASSERT(tunnel, "Drive failed to choose a faster tunnel through a long ridge")
	intruder.forceMove(run_loc_floor_top_right)
	var/obj/item/twohanded/required/gibtonite/chunk = allocate(/obj/item/twohanded/required/gibtonite, middle)
	chunk.primed = TRUE
	var/escaped = bot.evade_hazards() && get_dist(bot, chunk) > 1
	// The same escape must also work if another character blocks the direct exit.
	bot.forceMove(start)
	intruder.forceMove(get_step(start, WEST))
	var/escaped_sideways = bot.evade_hazards() && get_dist(bot, chunk) > 1
	chunk.primed = FALSE
	qdel(chunk)
	TEST_ASSERT(escaped, "Drone did not flee primed gibtonite")
	TEST_ASSERT(escaped_sideways, "Drone did not avoid a blocked escape tile")
	bot.hazards.Cut()
	advanced.hazards.Cut()
	partner.hazards.Cut()

	// Temporarily designate the isolated test room as a mining level, without yielding.
	var/datum/space_level/level = GLOB.space_manager.get_zlev(start.z)
	var/list/old_flags = level.flags
	level.flags = old_flags.Copy()
	level.flags[ORE_LEVEL] = TRUE
	var/obj/machinery/door/airlock/mining/gate = allocate(/obj/machinery/door/airlock/mining, get_step(far_goal, EAST))
	gate.req_access = list(ACCESS_MINING, ACCESS_MINING_STATION)
	var/datum/can_pass_info/route_info = new(bot, bot.get_access())
	var/outpost_allowed = gate.allowed(bot) && gate.CanAStarPass(EAST, route_info)
	gate.req_access = list(ACCESS_SECURITY)
	var/security_allowed = gate.allowed(bot)
	qdel(gate)
	var/obj/item/mine_bot_upgrade/logistics/logistics = allocate(/obj/item/mine_bot_upgrade/logistics, start)
	logistics.upgrade_bot(advanced, miner)
	advanced.forceMove(start)
	advanced.receive_order(miner, "set home")
	advanced.forceMove(middle)
	advanced.receive_order(miner, "mine")
	var/obj/item/stack/ore/gold/gold = allocate(/obj/item/stack/ore/gold, advanced)
	advanced.receive_order(miner, "deliver")
	advanced.run_delivery()
	advanced.run_delivery()
	level.flags = old_flags
	TEST_ASSERT(outpost_allowed, "Mining outpost door rejected the drone or its route")
	TEST_ASSERT_NOT(security_allowed, "Drone gained unrelated security access")
	TEST_ASSERT_EQUAL(gold.loc, start, "Delivery did not unload at the marked point")
	TEST_ASSERT(advanced.auto_collect && !advanced.delivery_phase, "Delivery did not resume mining")
	TEST_ASSERT_NOT(advanced.collectible(gold), "Drone attempted to collect its delivery")

	advanced.forceMove(far_goal)
	gold.forceMove(advanced)
	advanced.death(FALSE)
	var/obj/structure/minebot_wreck/wreck = locate() in far_goal
	TEST_ASSERT_NOTNULL(wreck, "No recoverable chassis on death")
	allocated += wreck
	TEST_ASSERT_EQUAL(gold.loc, wreck, "Ore escaped before chassis destruction")
	TEST_ASSERT_NOT(wreck.restore_bot(miner), "Repair succeeded without materials")
	wreck.metal = 0
	wreck.titanium = 0
	wreck.cable = 0
	wreck.needs_board = FALSE
	var/mob/living/simple_animal/hostile/mining_drone/rebuilt = wreck.restore_bot(miner)
	allocated += rebuilt
	TEST_ASSERT(istype(rebuilt, /mob/living/simple_animal/hostile/mining_drone/advanced), "Repair lost Mk II model")
	TEST_ASSERT_EQUAL(gold.loc, rebuilt, "Repair lost ore")
	TEST_ASSERT_EQUAL(length(rebuilt.modules), 2, "Repair lost modules")
	rebuilt.death(FALSE)
	wreck = locate() in far_goal
	TEST_ASSERT_NOTNULL(wreck, "No wreck after second death")
	wreck.take_damage(100, BRUTE, MELEE)
	TEST_ASSERT(QDELETED(wreck), "Wreck survived destruction")
	TEST_ASSERT_EQUAL(gold.loc, far_goal, "Destroyed wreck did not release its ore")

	var/obj/item/mine_bot_upgrade/rescue/rescue = allocate(/obj/item/mine_bot_upgrade/rescue, start)
	rescue.upgrade_bot(partner, miner)
	partner.forceMove(middle)
	partner.home = far_goal
	bot.forceMove(run_loc_floor_top_right)
	miner.forceMove(start)
	TEST_ASSERT_NOT(partner.safe_step(start), "Drone moved into its operator")
	TEST_ASSERT_EQUAL(miner.loc, start, "Drone pushed its operator")
	TEST_ASSERT(miner.Move(middle, EAST), "Operator could not walk through a drone")
	TEST_ASSERT(partner.loc != middle && miner.loc == middle, "Drone failed to yield the operator's tile")
	miner.forceMove(start)
	partner.forceMove(middle)
	bot.forceMove(end)
	miner.set_stat(UNCONSCIOUS)
	TEST_ASSERT_NOT(partner.check_rescue(miner), "Drone took a healthy sleeper")
	miner.set_stat(CONSCIOUS)
	miner.set_health(HEALTH_THRESHOLD_CRIT - 1)
	miner.set_body_position(STANDING_UP)
	TEST_ASSERT_NOT(partner.check_rescue(miner), "Drone took a standing operator")
	miner.set_body_position(LYING_DOWN)
	TEST_ASSERT(partner.check_rescue(miner), "Drone ignored a conscious prone operator in critical condition")
	partner.evacuate(miner)
	TEST_ASSERT(partner.pulling == miner && partner.loc == end && miner.loc == middle, "Drone failed to evacuate through another minebot")
	TEST_ASSERT(bot.loc != end, "Blocking drone did not yield to the rescue drone")
	partner.stop_pulling()
	partner.end_rescue()
	bot.forceMove(run_loc_floor_top_right)
	miner.forceMove(start)
	partner.forceMove(middle)
	miner.set_stat(UNCONSCIOUS)
	var/responded = partner.check_rescue(miner)
	partner.evacuate(miner)
	var/dragging = partner.pulling == miner
	partner.stop_pulling()
	partner.home = null
	partner.rescue_destination = null
	partner.visited.Cut()
	partner.visited[run_loc_floor_top_right] = world.time + 30 SECONDS
	partner.evacuate(miner)
	var/fallback = partner.rescue_destination == run_loc_floor_top_right
	miner.set_health(miner.maxHealth)
	miner.set_stat(CONSCIOUS)
	miner.set_body_position(STANDING_UP)
	partner.check_rescue(miner)
	TEST_ASSERT(responded && dragging, "Rescue bot did not pick up its unconscious owner")
	TEST_ASSERT(fallback, "No rescue fallback when base is unreachable")
	TEST_ASSERT(!partner.pulling && !partner.rescuing, "Rescue continued after recovery")
	var/obj/item/mine_bot_upgrade/beacon/beacon = allocate(/obj/item/mine_bot_upgrade/beacon, start)
	beacon.upgrade_bot(partner, miner)
	TEST_ASSERT_NOTNULL(partner.transmitter, "Missing emergency transmitter")

	// A defensive bot must close on a distant goliath, fire, and move during reload.
	var/turf/firing_pos = locate(start.x + 5, start.y + 1, start.z)
	var/turf/target_pos = locate(firing_pos.x + 3, firing_pos.y, start.z)
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast = allocate(/mob/living/simple_animal/hostile/asteroid/goliath, target_pos)
	beast.reflect_chance = 0
	bot.forceMove(get_step(firing_pos, WEST))
	bot.receive_order(miner, "follow me")
	bot.stored_gun.reload()
	var/shots_before = bot.stored_gun.shots_counter
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT_EQUAL(bot.loc, firing_pos, "Defensive drone failed to close to firing range")
	TEST_ASSERT_EQUAL(bot.stored_gun.shots_counter, shots_before, "Drone wasted a shot outside effective range")
	bot.next_combat_move = 0
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT_EQUAL(bot.stored_gun.shots_counter, shots_before + 1, "Drone did not fire at a goliath in range")
	TEST_ASSERT(get_dist(bot, beast) > 3, "Drone did not retreat after firing")
	bot.next_combat_move = 0
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT(get_dist(bot, beast) > 3, "Drone closed on a goliath while reloading")
	bot.forceMove(firing_pos)
	beast.charge_turf = get_step(get_step(firing_pos, WEST), WEST)
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT(bot.y != firing_pos.y, "Drone did not leave the charge lane during wind-up")
	bot.next_decision = 0
	bot.process()
	TEST_ASSERT(abs(bot.y - firing_pos.y) >= 2, "Drone returned to an active charge lane")
	beast.charge_turf = null
	beast.tame = TRUE
	TEST_ASSERT_NOT(bot.respond_to_threat(list(beast)), "Drone attacked a tame goliath")
	qdel(beast)
	bot.forceMove(start)

	// Dispatch a tightly packed fleet without sharing tiles or deleting units.
	var/list/fleet = list()
	var/list/operators = list(intruder)
	for(var/i in 1 to 3)
		operators += allocate(/mob/living/carbon/human, intruder.loc)
	for(var/row in 0 to 4)
		for(var/column in 0 to 9)
			var/turf/spot = locate(start.x + 2 + column, start.y - 1 + row, start.z)
			var/mob/leader = operators[1 + round(length(fleet) / 15)]
			var/mob/living/simple_animal/hostile/mining_drone/member = allocate(bot.type, spot, leader)
			member.receive_order(leader, "follow me")
			fleet += member
	var/list/positions = list()
	var/start_time = world.timeofday
	for(var/mob/living/simple_animal/hostile/mining_drone/member as anything in fleet)
		member.process()
		positions |= member.loc
	log_world("Minebot test: [length(fleet)] simultaneous follow decisions in [world.timeofday - start_time] ds")
	TEST_ASSERT_EQUAL(length(positions), 50, "Following drones collided")

	var/obj/item/mining_drone_cube/advanced/spare = allocate(/obj/item/mining_drone_cube/advanced, start)
	spare.attack_self(intruder)
	TEST_ASSERT_NOT(QDELETED(spare), "A sixteenth bot consumed the Mk II cube")
	TEST_ASSERT_NOT(controller.take_over(intruder, bot), "EMAG bypassed the operator limit")
	TEST_ASSERT_NOT(bot.bind_operator(intruder, miner), "Service panel bypassed the operator limit")
	TEST_ASSERT_EQUAL(bot.operator_ref.resolve(), miner, "Rejected transfer changed ownership")
	var/mob/living/simple_animal/hostile/mining_drone/retired = fleet[1]
	retired.death(FALSE)
	var/obj/structure/minebot_wreck/shell = locate() in positions[1]
	TEST_ASSERT_NOTNULL(shell, "Missing wreck after freeing a slot")
	allocated += shell
	spare.attack_self(intruder)
	TEST_ASSERT(QDELETED(spare), "Losing one bot did not free a slot")
	var/mob/living/simple_animal/hostile/mining_drone/advanced/replacement = locate() in start
	TEST_ASSERT_NOTNULL(replacement, "Fifteenth bot failed to deploy")
	allocated += replacement
	shell.metal = 0
	shell.cable = 0
	shell.needs_board = FALSE
	TEST_ASSERT_NOT(shell.restore_bot(miner), "Repair bypassed the original owner's limit")
	TEST_ASSERT(!QDELETED(shell) && !shell.restoring, "Rejected repair consumed or locked the wreck")
