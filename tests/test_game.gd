extends SceneTree

const Game = preload("res://scripts/core/poker_game.gd")
const Catalog = preload("res://scripts/core/generals.gd")

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	_test_start_and_blinds()
	_test_full_raise_and_short_all_in()
	_test_dry_side_pot()
	_test_uncalled_and_uncontested()
	_test_heads_up()
	_test_short_blinds()
	_test_cumulative_short_raises()
	_test_ai_information_boundary()
	_test_all_in_runout()
	_test_side_pots()
	_test_split_odd_chip()
	_test_skill_validation_and_secrecy()
	_test_replace_board_leftmost()
	_test_replace_hole_cards()
	_test_removal_minimum_and_order()
	_test_bans_and_duplicates()
	_test_seed_replay()
	_test_draw_settings_validation()
	_test_draw_settings_combinations()
	_test_draw_settings_snapshot()
	_test_draw_settings_all_in()
	_test_no_draw_complete_match()
	_test_fixed_mode_validation_and_reveal()
	_test_fixed_mode_streets_and_next_hand()
	_test_fixed_mode_skill_timing_and_order()
	_test_fixed_mode_settings_isolation()
	_test_fixed_mode_all_in()
	_test_fixed_mode_complete_matches()
	_test_complete_matches()
	if failures.is_empty():
		print("PASS game: %d checks (betting, pots, all six active skills, secrecy, complete matches)" % checks)
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		print("FAIL game: %d failures / %d checks" % [failures.size(), checks])
		quit(1)

func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		print("FAIL: " + message)

func _new_game(seed_value: int = 42):
	var game = Game.new()
	game.start_match(Catalog.ids().slice(0, 6), seed_value)
	return game

func _test_start_and_blinds() -> void:
	var game = _new_game()
	_expect(game.phase == "betting" and game.hand_number == 1, "match starts first betting hand")
	_expect(game.dealer == 0 and game.sb == 1 and game.bb == 2 and game.actor == 3, "four-handed blind and action positions")
	_expect(game.pot == 30 and game.current_bet == 20 and game.min_raise == 20, "initial pot and minimum bet")
	_expect(game.players[1].stack == 990 and game.players[2].stack == 980, "blinds deducted")
	_expect(game.debug_validate().is_empty(), "initial chips and 52 cards conserved")
	_expect(not game.act("check"), "cannot check facing blind")
	_expect(not game.act("raise", 30), "cannot raise below minimum 40")
	_expect(game.actor == 3 and game.pot == 30, "illegal action does not mutate state")
	for _i in range(3):
		_expect(game.act("call"), "preflop call")
	_expect(game.actor == 2 and game.legal_actions().can_check, "big blind retains checking option")
	_expect(game.act("check"), "big blind checks")
	_expect(game.street == 1 and game.actor == 1 and game.board.size() == 3, "flop begins left of dealer")
	for p in game.players:
		_expect(p.generals.size() == 1 and p.draw_pile.size() == 5, "one general drawn without replacement")
	_expect(game.debug_validate().is_empty(), "flop cards/chips conserved")

func _test_full_raise_and_short_all_in() -> void:
	var game = _new_game()
	_expect(game.act("raise", 100), "full raise to 100 accepted")
	_expect(game.current_bet == 100 and game.min_raise == 80, "full raise tracks last increment 80")
	game.players[0].stack = 150
	game.players[1].stack += 850
	_expect(game.legal_actions().min_raise_to == 180, "next full raise minimum is 180")
	_expect(not game.legal_actions().can_raise and game.legal_actions().can_all_in, "short stack can only short all-in raise")
	_expect(game.act("all_in"), "short all-in to 150 accepted")
	_expect(game.current_bet == 150 and game.min_raise == 80, "short all-in does not change minimum increment")
	_expect(game.legal_actions().can_raise and game.legal_actions().min_raise_to == 230, "unacted player retains raise rights")
	_expect(game.act("call") and game.act("call"), "remaining players call short raise")
	_expect(game.actor == 3, "original raiser receives call decision")
	_expect(not game.legal_actions().can_raise and not game.legal_actions().can_all_in, "short all-in does not reopen original raiser's raise rights")
	_expect(not game.act("raise", 230), "closed action cannot raise")
	_expect(game.act("call"), "original raiser can call extra 50")
	_expect(game.street == 1 and game.players[0].all_in, "street advances with all-in player retained")
	_expect(game.debug_validate().is_empty(), "short all-in conservation")

func _test_dry_side_pot() -> void:
	var game = _new_game()
	# One remaining stack faces the last all-in wager; betting into an empty side pot is prohibited.
	for id in [0, 1, 2]:
		game.players[id].all_in = true
		game.players[id].stack = 0
		game.players[id].street_bet = 100
		game.players[id].total_bet = 100
	game.players[3].street_bet = 20
	game.players[3].total_bet = 20
	game.players[3].stack = 3680
	game.pot = 320
	game.current_bet = 100
	game.actor = 3
	game._pending = [3]
	_expect(not game.legal_actions().can_raise and not game.legal_actions().can_all_in, "no raising or excess all-in into dry side pot")
	_expect(game.legal_actions().call_amount == 80, "dry side pot still offers outstanding call")
	_expect(game.act("call"), "lone stack calls existing wager")
	_expect(game.phase == "skill_commit" and game.board.size() == 5, "dry side pot auto-runs remaining streets")
	_expect(game.debug_validate().is_empty(), "dry side pot preserves cards/chips")

func _test_uncalled_and_uncontested() -> void:
	var game = _new_game()
	for _i in range(3):
		_expect(game.act("fold"), "fold accepted")
	_expect(game.phase == "showdown" and game.pot == 0, "all folds immediately award pot")
	_expect(game.players[2].stack == 1010 and game.players[1].stack == 990, "big blind recovers uncalled 10 and wins small blind")
	_expect(game.payouts[0].amount == 20, "uncalled blind returned separately from contested pot")
	_expect(not game.showdown_revealed, "uncontested winner does not reveal hole cards")
	_expect(game.debug_validate().is_empty(), "uncontested conservation")
	game.next_hand()
	_expect(game.hand_number == 2 and game.dealer == 1 and game.sb == 2 and game.bb == 3, "dealer rotates next hand")
	var refund_game = _skill_game([[], [], [], []])
	_set_contributions(refund_game, [100, 300, 500, 0])
	refund_game.players[2].all_in = true
	refund_game._refund_uncalled()
	_expect(refund_game.pot == 700 and refund_game.players[2].total_bet == 300, "uncalled excess refunded before side pots")
	_expect(refund_game.players[2].stack == 700 and not refund_game.players[2].all_in, "refund restores chips and clears all-in state")

func _test_heads_up() -> void:
	var game = _new_game()
	game.players[0].stack = 2000
	game.players[1].stack = 2000
	game.players[2].stack = 0
	game.players[3].stack = 0
	game.pot = 0
	game.phase = "showdown"
	game.next_hand()
	_expect(game.dealer == 1 and game.sb == 1 and game.bb == 0 and game.actor == 1, "heads-up dealer is small blind and acts first preflop")
	_expect(game.players[2].hole.is_empty() and game.players[3].folded, "busted seats receive no cards")
	game.act("call")
	game.act("check")
	_expect(game.actor == 0 and game.street == 1, "heads-up big blind acts first postflop")
	_expect(game.debug_validate().is_empty(), "heads-up conservation")
	game.phase = "showdown"
	game.players[0].stack = 0
	game.next_hand()
	_expect(game.phase == "match_over" and "耗尽" in game.final_message, "human bust ends match on next-hand transition")

func _test_all_in_runout() -> void:
	var game = _new_game(5)
	_expect(game.act("all_in"), "opening shove")
	for _i in range(3):
		_expect(game.act("call"), "all-in call")
	_expect(game.phase == "skill_commit" and game.board.size() == 5 and game.pot == 4000, "all-in automatically deals all five board cards")
	for p in game.players:
		_expect(p.all_in and p.generals.size() == 3, "all-in player still draws three generals")
	_expect(game.submit_skill_plan(0, []), "all-in human can lock skill plan")
	_finish_skills(game)
	_expect(game.phase == "showdown" and game.pot == 0, "all-in hand settles")
	_expect(game.debug_validate().is_empty(), "all-in runout conservation")

func _test_short_blinds() -> void:
	var game = _new_game()
	game.phase = "showdown"
	game.pot = 0
	game.players[0].stack = 5
	game.players[1].stack = 3995
	game.players[2].stack = 0
	game.players[3].stack = 0
	game.next_hand()
	_expect(game.dealer == 1 and game.bb == 0, "heads-up short blind fixture")
	_expect(game.phase == "skill_commit" and game.board.size() == 5, "covering small blind does not need to call a nominal unposted big blind")
	_expect(game.players[1].total_bet == 5 and game.pot == 10, "short blind gets exact covered contribution and refund")
	_expect(game.debug_validate().is_empty(), "short blind runout conserves chips and cards")
	var multi = _new_game()
	multi.phase = "showdown"
	multi.pot = 0
	multi.players[0].stack = 1000
	multi.players[1].stack = 1995
	multi.players[2].stack = 1000
	multi.players[3].stack = 5
	multi.next_hand()
	_expect(multi.bb == 3 and multi.current_bet == 20, "multiway short big blind retains full nominal bring-in")
	_expect(multi.legal_actions().call_amount == 20 and multi.legal_actions().min_raise_to == 40, "multiple live stacks must call full big blind")
	_expect(multi.debug_validate().is_empty(), "multiway short blind conservation")

func _test_cumulative_short_raises() -> void:
	var game = _new_game()
	game.act("raise", 100)
	game.players[0].stack = 140
	game.players[1].stack = 170
	game.players[2].stack += 1680
	_expect(game.act("all_in") and game.current_bet == 140, "first short raise to 140")
	_expect(game.act("all_in") and game.current_bet == 180, "second short raise to 180")
	game.act("call")
	_expect(game.actor == 3 and game.legal_actions().can_raise, "cumulative 80 increase reopens original raiser")
	_expect(game.legal_actions().min_raise_to == 260, "cumulative short raises preserve original 80 increment")
	_expect(game.act("raise", 260), "reopened full raise accepted")
	_expect(game.debug_validate().is_empty(), "cumulative short raise conservation")

func _test_ai_information_boundary() -> void:
	var game = _new_game(2048)
	var rng_state: int = game._rng.state
	var decision: Dictionary = game._ai_bet(game.view_for(game.actor))
	for id in range(4):
		if id != game.actor:
			game.players[id].hole = [12, 25]
	game._rng.state = rng_state
	_expect(game._ai_bet(game.view_for(game.actor)) == decision, "AI bet is unchanged by unobserved opponent cards")

func _test_side_pots() -> void:
	var game = _skill_game([[], [], [], []])
	_set_cards(game, [[12, 25], [11, 24], [10, 23], [9, 22]], [0, 15, 31, 46, 8])
	_set_contributions(game, [100, 300, 500, 500])
	game._settle_showdown()
	_expect(game.payouts.size() == 3, "three contribution levels create three pots")
	_expect(game.payouts[0].amount == 400 and game.payouts[0].winners == [0], "AA wins 400 main pot only")
	_expect(game.payouts[1].amount == 600 and game.payouts[1].winners == [1], "KK wins 600 first side pot")
	_expect(game.payouts[2].amount == 400 and game.payouts[2].winners == [2], "QQ wins 400 second side pot")
	_expect(game.players[0].stack == 1300 and game.players[1].stack == 1300 and game.players[2].stack == 900 and game.players[3].stack == 500, "side pot stack totals")
	_expect(game.debug_validate().is_empty(), "side pot cards/chips conserved")

func _test_split_odd_chip() -> void:
	var game = _skill_game([[], [], [], []])
	_set_cards(game, [[13, 14], [15, 16], [17, 18], [19, 20]], [8, 9, 10, 11, 12])
	_set_contributions(game, [5, 5, 5, 0])
	game.players[2].folded = true
	game.players[3].folded = true
	game._settle_showdown()
	_expect(game.payouts.size() == 1 and game.payouts[0].winners == [0, 1], "equal board splits pot, folded contribution retained")
	_expect(game.payouts[0].shares[1] == 8 and game.payouts[0].shares[0] == 7, "odd chip goes clockwise from dealer's left")
	_expect(game.debug_validate().is_empty(), "split pot conservation")

func _test_skill_validation_and_secrecy() -> void:
	var game = _skill_game([["replace_self", "ban_flush", "four_straight"], ["replace_enemy"], [], []])
	var view: Dictionary = game.view_for(0)
	_expect(view.players[0].hole.size() == 2 and view.players[1].hole.is_empty(), "player view hides opponent hole cards")
	_expect(not view.players[1].has("deck") and not view.players[1].has("draw_pile"), "view hides opponent general deck and draw order")
	_expect(not view.has("_deck") and not view.has("_skill_plans"), "view does not expose private deck or plans")
	view.players[0].hole[0] = 51
	_expect(game.players[0].hole[0] != 51, "views are detached copies")
	_expect(not game.submit_skill_plan(0, [{"skill": "four_straight"}]), "passive skill cannot be submitted")
	_expect(not game.submit_skill_plan(0, [{"skill": "replace_self", "slot": 2}]), "invalid hole slot rejected")
	_expect(not game.submit_skill_plan(0, [{"skill": "ban_flush", "target": 0}]), "cannot target self with opponent skill")
	_expect(not game.submit_skill_plan(0, [{"skill": "replace_self", "slot": 0}, {"skill": "replace_self", "slot": 1}]), "cannot submit same skill twice")
	_expect(not game.submit_skill_plan(0, [{"skill": "ban_straight", "target": 1}]), "cannot submit unowned skill")
	_expect(game.submit_skill_plan(0, [{"skill": "replace_self", "slot": 0}]), "valid skill accepted")
	_expect(game.phase == "skill_commit" and game.resolution_queue.is_empty(), "partial submission keeps queue private")
	_expect(game.view_for(1).resolution_queue.is_empty(), "other player cannot see pending human plan")
	_expect(not game.submit_skill_plan(0, []), "locked plan cannot be changed")
	for id in [1, 2, 3]:
		_expect(game.submit_skill_plan(id, []), "other player commits empty plan")
	_expect(game.phase == "skill_resolve" and game.resolution_queue[0].player_id == 0, "all plans reveal together")
	_finish_skills(game)
	var blocked = _skill_game([["remove_board"], [], [], []])
	_set_cards(blocked, [[0, 13], [1, 14], [2, 15], [3, 16]], [10, 11, 12])
	_expect(not blocked.submit_skill_plan(0, [{"skill": "remove_board"}]), "known invalid removal at three board cards rejected")
	var auto_game = _new_game(99)
	var guard := 0
	while auto_game.phase == "betting" and guard < 30:
		auto_game.act("check" if auto_game.legal_actions().can_check else "call")
		guard += 1
	_expect(auto_game.phase == "skill_commit" and auto_game._skill_plans.size() == 3, "AI locks all plans before human choice")
	var ai_snapshot: Dictionary = auto_game._skill_plans.duplicate(true)
	auto_game.submit_skill_plan(0, [])
	for id in [1, 2, 3]:
		_expect(auto_game._skill_plans[id] == ai_snapshot[id], "human submission cannot alter already locked AI plan")

func _test_replace_board_leftmost() -> void:
	var game = _skill_game([[], ["replace_board"], [], []])
	_set_cards(game, [[0, 13], [1, 14], [2, 15], [3, 16]], [12, 25, 10, 9, 8])
	_force_next_card(game, 4)
	_commit_all(game, {1: [{"skill": "replace_board"}]})
	game.resolve_next_skill()
	_expect(game.board[0] == 4 and game.board[1] == 25 and 12 in game._discard, "replace highest board picks leftmost ace on tie")
	_expect(game.debug_validate().is_empty(), "board replacement discards old physical card")

func _test_replace_hole_cards() -> void:
	var game = _skill_game([[], ["replace_self", "replace_enemy"], [], []])
	var before_self: Array = game.players[1].hole.duplicate()
	var before_enemy: Array = game.players[0].hole.duplicate()
	_force_next_card(game, 4)
	_commit_all(game, {1: [{"skill": "replace_self", "slot": 1}, {"skill": "replace_enemy", "target": 0}]})
	game.resolve_next_skill()
	_expect(game.players[1].hole[0] == before_self[0] and game.players[1].hole[1] == 4, "own replacement follows locked slot")
	game.resolve_next_skill()
	var count := 0
	for i in range(2):
		if game.players[0].hole[i] != before_enemy[i]:
			count += 1
	_expect(count == 1, "enemy replacement changes exactly one random hole card")
	_expect(game._discard.size() == 2 and before_self[1] in game._discard, "replaced holes go permanently to discard")
	_expect(game.debug_validate().is_empty(), "hole replacements conserve unique physical cards")
	var replacement_logs: Array[String] = []
	for entry in game.logs:
		if "替换自己的" in entry or "随机替换" in entry:
			replacement_logs.append(entry)
	_expect(replacement_logs.size() == 2 and "牌面保密" in replacement_logs[0] and "牌面保密" in replacement_logs[1], "replacement logs do not reveal hidden faces")

func _test_removal_minimum_and_order() -> void:
	var game = _skill_game([["remove_board"], ["remove_board"], ["remove_board"], ["remove_board"]])
	_set_cards(game, [[0, 13], [1, 14], [2, 15], [3, 16]], [12, 25, 10, 9, 8])
	var plan := [{"skill": "remove_board"}]
	_commit_all(game, {0: plan, 1: plan, 2: plan, 3: plan})
	var queue_order: Array = []
	for entry in game.resolution_queue:
		queue_order.append(entry.player_id)
	_expect(queue_order == [1, 2, 3, 0], "skill queue starts dealer-left clockwise")
	game.resolve_next_skill()
	_expect(game.board.size() == 4 and 12 not in game.board and 25 in game.board, "first removal uses leftmost maximum")
	game.resolve_next_skill()
	_expect(game.board.size() == 3 and 25 not in game.board, "next removal uses updated board")
	game.resolve_next_skill()
	_expect(game.board.size() == 3 and game.resolution_index == 3, "runtime-invalid skill is consumed and skipped")
	game.resolve_next_skill()
	_expect(game.board.size() == 3 and game.phase == "showdown", "further removals cannot reduce board below three")
	_expect(game._discard.size() == 2 and game.debug_validate().is_empty(), "removal keeps physical card accounting")

func _test_bans_and_duplicates() -> void:
	var game = _skill_game([[], ["ban_straight", "ban_flush"], ["ban_straight"], []])
	_commit_all(game, {1: [{"skill": "ban_straight", "target": 0}, {"skill": "ban_flush", "target": 2}], 2: [{"skill": "ban_straight", "target": 0}]})
	game.resolve_next_skill()
	_expect(game.players[0].bans == ["straight"], "straight ban applied")
	game.resolve_next_skill()
	_expect(game.players[2].bans == ["flush"], "flush ban applied")
	game.resolve_next_skill()
	_expect(game.players[0].bans.size() == 1 and game.resolution_index == 3, "duplicate runtime ban skips without stacking")
	_expect(game.players[0].result.category != 4 and game.players[0].result.category != 8, "banned player cannot show straight or straight flush")
	_expect(game.players[2].result.category != 5 and game.players[2].result.category != 8, "banned player cannot show flush or straight flush")
	game.next_hand()
	for p in game.players:
		_expect(p.bans.is_empty() and p.generals.is_empty(), "new hand clears bans and drawn generals")

func _test_seed_replay() -> void:
	var first = _new_game(20261010)
	var second = _new_game(20261010)
	for _i in range(100):
		_expect(JSON.stringify(first.view_for(0)) == JSON.stringify(second.view_for(0)), "seeded replay has same public and own-card state")
		if first.phase == "match_over":
			break
		_step_automatic(first)
		_step_automatic(second)
	_expect(first._rng.state == second._rng.state, "seeded replay retains identical RNG state")

func _test_complete_matches() -> void:
	for seed_value in [1, 7, 29, 42, 2026, 8888]:
		var game = _new_game(seed_value)
		var steps := 0
		while game.phase != "match_over" and steps < 16000:
			var errors: Array = game.debug_validate()
			if not errors.is_empty():
				_expect(false, "seed %d step %d invariants: %s" % [seed_value, steps, str(errors)])
				break
			if not _step_automatic(game):
				_expect(false, "seed %d stalled at %s: %s" % [seed_value, game.phase, game.last_error])
				break
			steps += 1
		_expect(game.phase == "match_over", "seed %d complete match terminates (%d hands, %d steps)" % [seed_value, game.hand_number, steps])
		_expect(game.debug_validate().is_empty(), "seed %d final chips/cards conserved" % seed_value)
		print("Seed %d: %d hands, %d steps, %s" % [seed_value, game.hand_number, steps, game.final_message])

func _test_draw_settings_validation() -> void:
	var game = Game.new()
	var defaults := {"flop": true, "turn": true, "river": true}
	_expect(game.draw_settings == defaults and game.hand_draw_settings == defaults, "default settings enable all three draws")
	for invalid in [{}, {"flop": true, "turn": true}, {"flop": true, "turn": 0, "river": true}, {"flop": true, "turn": false, "river": "false"}, {"flop": true, "turn": true, "river": true, "extra": false}]:
		_expect(not game.set_draw_settings(invalid), "invalid draw settings rejected: %s" % str(invalid))
		_expect(game.draw_settings == defaults, "invalid draw settings do not change configuration")
	var selected := {"flop": false, "turn": true, "river": false}
	_expect(game.set_draw_settings(selected), "valid draw settings accepted before match")
	selected.flop = true
	_expect(not game.draw_settings.flop, "draw settings copied instead of referenced")
	game.start_match(Catalog.ids().slice(0, 6), 71)
	_expect(game.hand_draw_settings == {"flop": false, "turn": true, "river": false}, "start_match preserves configured settings")
	var view: Dictionary = game.view_for(0)
	view.hand_draw_settings.turn = false
	view.draw_settings.turn = false
	_expect(game.hand_draw_settings.turn and game.draw_settings.turn, "view snapshots cannot mutate draw settings")

func _test_draw_settings_combinations() -> void:
	for mask in range(8):
		var game = Game.new()
		var selected := {"flop": (mask & 1) != 0, "turn": (mask & 2) != 0, "river": (mask & 4) != 0}
		game.set_draw_settings(selected)
		game.start_match(Catalog.ids().slice(0, 6), 31415)
		var expected_streets: Array = []
		var turns := 0
		var last_street := -1
		while game.phase == "betting" and turns < 24:
			if game.street != last_street:
				last_street = game.street
				if game.street > 0 and selected[["", "flop", "turn", "river"][game.street]]:
					expected_streets.append(game.street)
				_expect(game.board.size() == [0, 3, 4, 5][game.street], "mask %d street %d retains standard public-card count" % [mask, game.street])
				for p in game.players:
					_expect(p.general_streets == expected_streets, "mask %d player %d draws only at enabled streets" % [mask, p.id])
					_expect(p.generals.size() == expected_streets.size() and p.draw_pile.size() == 6 - expected_streets.size(), "disabled draws do not consume general cards")
					_expect(game._unique(p.generals).size() == p.generals.size(), "enabled draws remain without replacement")
			game.act("check" if game.legal_actions().can_check else "call")
			turns += 1
		_expect(turns == 16 and game.phase == "skill_commit", "mask %d preserves all four betting rounds" % mask)
		var public_view: Dictionary = game.view_for(0)
		_expect(public_view.players[1].general_streets == expected_streets, "draw street positions are public")
		public_view.players[0].general_streets.append(99)
		_expect(99 not in game.players[0].general_streets, "draw street view is a detached copy")
		_expect(game.submit_skill_plan(0, []), "mask %d accepts empty human skill plan" % mask)
		_finish_skills(game)
		_expect(game.debug_validate().is_empty(), "mask %d conserves cards and chips through showdown" % mask)

func _test_draw_settings_snapshot() -> void:
	var game = _new_game(55)
	game.set_draw_settings({"flop": false, "turn": false, "river": false})
	_expect(game.hand_draw_settings == {"flop": true, "turn": true, "river": true}, "mid-hand settings edit leaves current snapshot unchanged")
	_call_through_betting(game)
	for p in game.players:
		_expect(p.general_streets == [1, 2, 3], "first hand uses original three-draw snapshot")
	game.submit_skill_plan(0, [])
	_finish_skills(game)
	game.next_hand()
	_expect(game.hand_draw_settings == {"flop": false, "turn": false, "river": false}, "new settings become active at next hand")
	for p in game.players:
		_expect(p.general_streets.is_empty(), "new hand clears previous draw slot positions")
	# Re-enable next-hand settings mid-hand; skipped stages must not catch up this hand.
	for _i in range(4):
		game.act("check" if game.legal_actions().can_check else "call")
	game.set_draw_settings({"flop": true, "turn": true, "river": true})
	_call_through_betting(game)
	for p in game.players:
		_expect(p.generals.is_empty() and p.general_streets.is_empty() and p.draw_pile.size() == 6, "reenabling settings does not backfill skipped draws")
	game.submit_skill_plan(0, [])
	_finish_skills(game)
	_expect(game.debug_validate().is_empty(), "mid-hand settings edits preserve card and chip invariants")

func _test_draw_settings_all_in() -> void:
	var game = Game.new()
	game.set_draw_settings({"flop": false, "turn": true, "river": false})
	game.start_match(Catalog.ids().slice(0, 6), 90)
	game.set_draw_settings({"flop": true, "turn": false, "river": true})
	game.act("all_in")
	for _i in range(3):
		game.act("call")
	_expect(game.phase == "skill_commit" and game.board.size() == 5, "selective draws do not block all-in board runout")
	for p in game.players:
		_expect(p.all_in and p.generals.size() == 1 and p.general_streets == [2] and p.draw_pile.size() == 5, "all-in players use the current hand snapshot for general draws")
	game.submit_skill_plan(0, [])
	_finish_skills(game)
	_expect(game.debug_validate().is_empty(), "selective all-in runout conserves cards/chips")

func _test_no_draw_complete_match() -> void:
	var game = Game.new()
	game.set_draw_settings({"flop": false, "turn": false, "river": false})
	game.start_match(Catalog.ids().slice(0, 6), 2030)
	var steps := 0
	while game.phase != "match_over" and steps < 16000:
		for p in game.players:
			if not p.generals.is_empty() or not p.general_streets.is_empty() or p.draw_pile.size() != 6:
				_expect(false, "all-disabled complete match must never draw a general")
				return
		if not game.debug_validate().is_empty() or not _step_automatic(game):
			_expect(false, "all-disabled complete match failed: " + game.last_error)
			return
		steps += 1
	_expect(game.phase == "match_over", "all-disabled match can finish normally")
	_expect(game.debug_validate().is_empty(), "all-disabled final card/chip invariants")
	print("All-disabled seed 2030: %d hands, %d steps" % [game.hand_number, steps])

func _call_through_betting(game) -> void:
	var steps := 0
	while game.phase == "betting" and steps < 30:
		game.act("check" if game.legal_actions().can_check else "call")
		steps += 1
	_expect(game.phase == "skill_commit", "check/call fixture reaches skill phase")

func _new_fixed_game(skill: String = "four_straight", seed_value: int = 42):
	var game = Game.new()
	game.start_match([skill], seed_value, Game.MODE_FIXED)
	return game

func _test_fixed_mode_validation_and_reveal() -> void:
	var game = _new_fixed_game("two_wild_rank", 101)
	_expect(Game.FIXED_SKILL_COUNT == 1 and game.mode == Game.MODE_FIXED, "fixed mode uses exactly one skill per player")
	_expect(game.phase == "betting" and game.street == 0, "fixed mode starts standard preflop betting")
	var view: Dictionary = game.view_for(0)
	_expect(view.mode == Game.MODE_FIXED, "player view includes current mode")
	var ai_skills: Array = []
	for p in game.players:
		_expect(p.deck.size() == 1 and p.generals == p.deck and p.general_streets == [0], "fixed skill is revealed at hand start")
		_expect(p.draw_pile.is_empty(), "fixed mode has no skill draw pile")
		_expect(view.players[p.id].generals == p.generals and view.players[p.id].general_streets == [0], "all fixed skills are publicly visible before flop")
		if p.id != 0:
			ai_skills.append(p.generals[0])
			_expect(view.players[p.id].hole.is_empty() and not view.players[p.id].has("deck"), "fixed skill visibility does not reveal opponent hole cards")
	_expect(game._unique(ai_skills).size() == 3, "fixed AI players use three distinct presets")
	var fixed_logs := 0
	for entry in game.logs:
		if "固定技能" in entry:
			fixed_logs += 1
	_expect(fixed_logs == 4, "opening log explains each player's public fixed skill")
	_set_cards(game, [[0, 12], [1, 14], [2, 15], [3, 16]], [])
	var preflop_result: Dictionary = game.Evaluator.evaluate(game.players[0].hole, game.board, game.players[0].generals)
	_expect(preflop_result.category == 1, "fixed wild-two passive works on preflop hole cards")
	_expect(game.debug_validate().is_empty(), "fixed opening cards/chips and skill layout are valid")
	var before: String = JSON.stringify(game.view_for(0))
	for invalid_deck in [[], ["black_suits", "red_suits"], ["black_suits", "black_suits"], ["nonexistent"]]:
		game.start_match(invalid_deck, 1, Game.MODE_FIXED)
		_expect(not game.last_error.is_empty() and JSON.stringify(game.view_for(0)) == before, "invalid fixed deck does not replace running match")
	game.start_match(["black_suits"], 1, "unsupported_mode")
	_expect(not game.last_error.is_empty() and JSON.stringify(game.view_for(0)) == before, "unknown mode rejected without mutating match")
	var selected: Array = ["replace_self"]
	game.start_match(selected, 101, Game.MODE_FIXED)
	selected[0] = "ban_flush"
	_expect(game.players[0].deck == ["replace_self"], "fixed selected deck is copied")
	game.start_match(Catalog.ids().slice(0, 6), 101)
	_expect(game.mode == Game.MODE_RANDOM and game.players[0].generals.is_empty(), "omitting mode preserves original random-mode API")

func _test_fixed_mode_streets_and_next_hand() -> void:
	var game = _new_fixed_game("four_straight", 23)
	var decks: Array = []
	for p in game.players:
		decks.append(p.deck.duplicate())
	var previous_street := -1
	var actions := 0
	while game.phase == "betting" and actions < 24:
		if game.street != previous_street:
			previous_street = game.street
			_expect(game.board.size() == [0, 3, 4, 5][game.street], "fixed mode keeps standard public-card deal")
			for p in game.players:
				_expect(p.generals == decks[p.id] and p.general_streets == [0] and p.draw_pile.is_empty(), "fixed skill remains unchanged on every street")
		game.act("check" if game.legal_actions().can_check else "call")
		actions += 1
	_expect(actions == 16 and game.phase == "skill_commit", "fixed mode retains four full betting rounds")
	var any_midhand_draw := false
	for entry in game.logs:
		if "亮出" in entry or "本阶段不抽取" in entry:
			any_midhand_draw = true
	_expect(not any_midhand_draw, "fixed mode never attempts scheduled random draws")
	game.submit_skill_plan(0, [])
	_finish_skills(game)
	game.next_hand()
	_expect(game.hand_number == 2 and game.phase == "betting", "fixed mode starts next hand")
	for p in game.players:
		_expect(p.deck == decks[p.id] and p.generals == decks[p.id] and p.general_streets == [0], "fixed player and AI selections persist across hands")
		_expect(p.bans.is_empty() and p.draw_pile.is_empty(), "fixed hand reset clears transient effects without rebuilding a draw pile")
	_expect(game.debug_validate().is_empty(), "fixed next hand maintains invariants")

func _test_fixed_mode_skill_timing_and_order() -> void:
	var game = _new_fixed_game("replace_self", 303)
	var plan := [{"skill": "replace_self", "slot": 0}]
	_expect(not game.submit_skill_plan(0, plan), "fixed active skill cannot activate preflop")
	for _i in range(4):
		game.act("check" if game.legal_actions().can_check else "call")
	_expect(game.street == 1 and not game.submit_skill_plan(0, plan), "fixed active skill cannot activate on flop")
	_call_through_betting(game)
	_expect(game.phase == "skill_commit" and game._skill_plans.size() == 3, "fixed AI locks plans after final betting round")
	_expect(game.resolution_queue.is_empty() and game.view_for(0).resolution_queue.is_empty(), "fixed AI plans stay secret before human submission")
	_expect(game.submit_skill_plan(0, plan), "fixed active skill accepts final-round plan")
	var ids: Array = []
	for action in game.resolution_queue:
		ids.append(action.player_id)
	_expect(ids == [2, 3, 0], "fixed active skill queue preserves dealer-left ordering")
	_expect(not game.submit_skill_plan(0, plan), "fixed active skill cannot be resubmitted after locking")
	_finish_skills(game)
	_expect(game.debug_validate().is_empty(), "fixed active skills resolve with unique physical cards and conserved chips")

func _test_fixed_mode_settings_isolation() -> void:
	var first = Game.new()
	var second = Game.new()
	var preserved := {"flop": false, "turn": true, "river": false}
	first.set_draw_settings(preserved)
	second.set_draw_settings({"flop": true, "turn": false, "river": true})
	first.start_match(["replace_self"], 250, Game.MODE_FIXED)
	second.start_match(["replace_self"], 250, Game.MODE_FIXED)
	for _step in range(80):
		_expect(first.phase == second.phase and first.actor == second.actor and first.board == second.board and first.players == second.players, "fixed draws and actions do not depend on random-mode draw switches")
		if first.phase == "match_over":
			break
		_step_automatic(first)
		_step_automatic(second)
	_expect(first.draw_settings == preserved and first._rng.state == second._rng.state, "fixed mode preserves original draw settings and deterministic RNG")
	first.start_match(Catalog.ids().slice(0, 6), 250, Game.MODE_RANDOM)
	_expect(first.hand_draw_settings == preserved, "returning to random mode restores saved draw switches")
	_call_through_betting(first)
	for p in first.players:
		_expect(p.general_streets == [2] and p.generals.size() == 1, "restored random mode obeys preserved turn-only drawing")

func _test_fixed_mode_all_in() -> void:
	var game = _new_fixed_game("ban_straight", 144)
	game.set_draw_settings({"flop": false, "turn": false, "river": false})
	game.act("all_in")
	for _i in range(3):
		game.act("call")
	_expect(game.phase == "skill_commit" and game.board.size() == 5, "fixed all-in hand automatically deals remaining public cards")
	for p in game.players:
		_expect(p.all_in and p.generals == p.deck and p.general_streets == [0] and p.draw_pile.is_empty(), "all-in player keeps only opening fixed skill")
	_expect(game.submit_skill_plan(0, [{"skill": "ban_straight", "target": 1}]), "all-in player can still submit fixed active skill")
	_finish_skills(game)
	_expect(game.debug_validate().is_empty(), "fixed all-in showdown conserves cards/chips")

func _test_fixed_mode_complete_matches() -> void:
	var scenarios := [["two_wild_rank", 1], ["replace_self", 7], ["four_straight", 42], ["ban_straight", 2026]]
	for scenario in scenarios:
		var game = _new_fixed_game(scenario[0], scenario[1])
		var decks: Array = []
		for p in game.players:
			decks.append(p.deck.duplicate())
		var steps := 0
		while game.phase != "match_over" and steps < 16000:
			for p in game.players:
				if p.deck != decks[p.id]:
					_expect(false, "fixed mode altered match-long skill choice")
					return
			var errors: Array = game.debug_validate()
			if not errors.is_empty() or not _step_automatic(game):
				_expect(false, "fixed seed %d failed (%s): %s" % [scenario[1], game.phase, str(errors) + game.last_error])
				break
			steps += 1
		_expect(game.phase == "match_over", "fixed seed %d completes match (%d hands, %d steps)" % [scenario[1], game.hand_number, steps])
		_expect(game.debug_validate().is_empty(), "fixed seed %d final invariants" % scenario[1])
		print("Fixed %s seed %d: %d hands, %d steps" % [scenario[0], scenario[1], game.hand_number, steps])

func _step_automatic(game) -> bool:
	match game.phase:
		"betting":
			return game.play_ai_turn()
		"skill_commit":
			return game.submit_skill_plan(0, game._ai_skill_plan(game.view_for(0)))
		"skill_resolve":
			return game.resolve_next_skill()
		"showdown":
			game.next_hand()
			return true
	return false

func _skill_game(generals: Array):
	var game = _new_game(17)
	game._auto_ai_skills = false
	game.pot = 0
	game.current_bet = 0
	game.street = 3
	game.dealer = 0
	for i in range(4):
		var p: Dictionary = game.players[i]
		p.stack = 1000
		p.street_bet = 0
		p.total_bet = 0
		p.folded = false
		p.all_in = false
		p.generals = generals[i].duplicate()
		p.bans = []
		p.result = {}
	_set_cards(game, [[0, 13], [1, 14], [2, 15], [3, 16]], [12, 11, 10, 9, 8])
	game._begin_skill_commit()
	return game

func _set_cards(game, holes: Array, community: Array) -> void:
	game.board = community.duplicate()
	game._discard = []
	game._deck = range(52)
	for i in range(4):
		game.players[i].hole = holes[i].duplicate()
		for card in holes[i]:
			game._deck.erase(card)
	for card in community:
		game._deck.erase(card)

func _set_contributions(game, contributions: Array) -> void:
	game.pot = 0
	for i in range(4):
		game.players[i].total_bet = contributions[i]
		game.players[i].street_bet = contributions[i]
		game.players[i].stack = 1000 - contributions[i]
		game.pot += contributions[i]

func _force_next_card(game, card: int) -> void:
	_expect(card in game._deck, "forced replacement exists in undealt deck")
	game._deck.erase(card)
	game._deck.append(card)

func _commit_all(game, plans: Dictionary) -> void:
	for id in range(4):
		_expect(game.submit_skill_plan(id, plans.get(id, [])), "player %d submits fixture skill plan: %s" % [id, game.last_error])
	_expect(game.phase == "skill_resolve", "all fixture skill plans lock")

func _finish_skills(game) -> void:
	var steps := 0
	while game.phase == "skill_resolve" and steps < 20:
		game.resolve_next_skill()
		steps += 1
	_expect(game.phase == "showdown", "skill queue finishes within twelve skills")
