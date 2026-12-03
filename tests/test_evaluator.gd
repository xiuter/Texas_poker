extends SceneTree

const E = preload("res://scripts/core/hand_evaluator.gd")
const C = preload("res://scripts/core/cards.gd")

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func c(rank_value: int, suit_value: int = 0) -> int:
	return suit_value * 13 + rank_value - 2

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + label)

func category(hole: Array, board: Array, expected: int, label: String, passives: Array = [], bans: Array = [], overrides: Dictionary = {}) -> Dictionary:
	var result := E.evaluate(hole, board, passives, bans, overrides)
	check(result.category == expected, label + " got " + str(result))
	check(result.used.size() == result.effective.size(), label + " effective cardinality")
	var unique: Dictionary = {}
	for id in result.used:
		check(id in hole or id in board, label + " result references physical card")
		unique[id] = true
	check(unique.size() == result.used.size(), label + " no duplicate physical card")
	return result

func _run() -> void:
	check(C.rank(0) == 2 and C.rank(12) == 14, "integer rank encoding")
	check(C.suit(13) == 1 and C.suit(51) == 3, "integer suit encoding")
	check(C.text(c(14)) == "♠A" and C.text(c(10, 3)) == "♦10", "card text")
	category([c(14), c(9, 1)], [c(2, 2), c(5, 3), c(7), c(11, 1), c(3, 2)], 0, "high card")
	category([c(14), c(14, 1)], [c(2, 2), c(5, 3), c(7), c(11, 1), c(3, 2)], 1, "pair")
	category([c(14), c(14, 1)], [c(13, 2), c(13, 3), c(7), c(11, 1), c(3, 2)], 2, "two pairs")
	category([c(14), c(14, 1)], [c(14, 2), c(5, 3), c(7), c(11, 1), c(3, 2)], 3, "trips")
	category([c(4), c(5, 1)], [c(6, 2), c(7, 3), c(8), c(13, 1), c(3, 2)], 4, "straight")
	category([c(14), c(9)], [c(2), c(5), c(7), c(11, 1), c(3, 2)], 5, "flush")
	category([c(14), c(14, 1)], [c(14, 2), c(5, 3), c(5), c(11, 1), c(3, 2)], 6, "full house")
	var quads := category([c(14), c(14, 1)], [c(14, 2), c(14, 3), c(7), c(11, 1), c(3, 2)], 7, "quads")
	check(quads.value == [7, 14, 11], "quad kicker")
	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 8, "straight flush")
	var wheel := category([c(14), c(2, 1)], [c(3, 2), c(4, 3), c(5), c(12, 1), c(9, 2)], 4, "wheel")
	check(wheel.value == [4, 5], "wheel high card is five")
	var six := E.evaluate([c(6), c(2, 1)], [c(3, 2), c(4, 3), c(5), c(12, 1), c(9, 2)])
	check(E.compare(six, wheel) == 1 and E.compare(wheel, six) == -1, "straight comparison")
	var board := [c(10), c(11), c(12), c(13), c(14)]
	check(E.compare(E.evaluate([c(2, 1), c(3, 2)], board), E.evaluate([c(8, 1), c(9, 2)], board)) == 0, "board plays tie")
	var pair_board := [c(7), c(7, 1), c(3, 2), c(9, 3), c(2)]
	check(E.compare(E.evaluate([c(14, 1), c(12, 2)], pair_board), E.evaluate([c(14, 2), c(11, 1)], pair_board)) == 1, "pair second kicker")
	var full := category([c(14), c(14, 1)], [c(14, 2), c(13), c(13, 1), c(13, 2), c(4, 3)], 6, "two triples full house")
	check(full.value == [6, 14, 13], "two triples correct ordering")

	var four_low := category([c(14), c(2, 1)], [c(3, 2), c(4, 3), c(9)], 4, "four wheel", ["four_straight"])
	check(four_low.value == [4, 4] and four_low.used.size() == 4, "four wheel values")
	var four_high := category([c(11), c(12, 1)], [c(13, 2), c(14, 3), c(3)], 4, "four broadway", ["four_straight"])
	check(four_high.value == [4, 14], "four broadway ace high")
	category([c(12), c(13, 1)], [c(14, 2), c(2, 3), c(7)], 0, "no wrapping QKA2", ["four_straight"])
	var four_sf := category([c(11), c(12)], [c(13), c(14), c(3, 1)], 8, "four straight flush", ["four_straight"])
	check(four_sf.used.size() == 4, "four straight flush physical count")
	category([c(2), c(5)], [c(8), c(12), c(3, 1)], 0, "four flush does not count", ["four_straight"])
	var four_q := E.evaluate([c(9), c(10, 1)], [c(11, 2), c(12, 3), c(2)], ["four_straight"])
	var five_q := E.evaluate([c(8), c(9, 1)], [c(10, 2), c(11, 3), c(12)])
	check(E.compare(four_q, five_q) == 0, "same top four/five straight tie")
	var five_preferred := E.evaluate([c(8), c(9, 1)], [c(10, 2), c(11, 3), c(12)], ["four_straight"])
	check(five_preferred.used.size() == 5, "prefer five cards for display on tied straight")

	category([c(14), c(9, 2)], [c(2), c(5, 2), c(7), c(11, 1), c(3, 3)], 5, "black suits", ["black_suits"])
	category([c(14, 1), c(9, 3)], [c(2, 1), c(5, 3), c(7, 1), c(11), c(3, 2)], 5, "red suits", ["red_suits"])
	category([c(9), c(10, 2)], [c(11), c(12, 2), c(13), c(2, 1), c(3, 3)], 8, "merged suit straight flush", ["black_suits"])
	var face := category([c(12, 1), c(3, 3)], [c(2), c(5), c(9), c(13), c(7, 2)], 5, "face wild suit", ["face_wild_suit"])
	check(not face.explanation.is_empty(), "face wildcard explanation")
	category([c(11, 1), c(12, 3)], [c(2), c(5), c(9), c(13, 2), c(7, 2)], 0, "only one face can change", ["face_wild_suit"])
	category([c(3, 1), c(8, 3)], [c(2), c(5), c(9), c(13), c(7, 2)], 5, "low wild suit", ["low_wild_suit"])
	category([c(3, 1), c(4, 3)], [c(2), c(7), c(9), c(13, 2), c(11, 2)], 0, "only one low can change", ["low_wild_suit"])
	category([c(12, 1), c(3, 3)], [c(2), c(7), c(9), c(13, 2), c(11, 2)], 5, "face and low each change one", ["face_wild_suit", "low_wild_suit"])
	category([c(14, 1), c(8, 3)], [c(2), c(5), c(9), c(13), c(7, 2)], 0, "aces are not face wildcard", ["face_wild_suit"])
	category([c(8, 1), c(6, 3)], [c(2), c(5), c(9), c(13), c(12, 2)], 0, "board face cannot become wildcard", ["face_wild_suit"])
	var two := category([c(2), c(8, 1)], [c(10), c(11), c(12), c(13), c(3, 3)], 8, "wild two royal", ["two_wild_rank"])
	check(two.value == [8, 14], "two wildcard best rank")
	var two_twos := category([c(2), c(2, 1)], [c(14, 2), c(14, 3), c(9), c(4, 1), c(7, 2)], 7, "both twos independently wild", ["two_wild_rank"])
	check(two_twos.value == [7, 14, 9], "two wild quad values")
	category([c(8), c(6, 1)], [c(2, 1), c(10, 2), c(11, 3), c(12), c(13, 1)], 0, "board two cannot become wildcard", ["two_wild_rank"])
	category([c(2, 1), c(8, 2)], [c(10), c(11), c(13), c(14), c(4, 3)], 4, "rank change cannot create face suit eligibility", ["two_wild_rank", "face_wild_suit"])
	category([c(2, 1), c(8, 2)], [c(10), c(11), c(13), c(14), c(4, 3)], 8, "original two retains low suit eligibility after rank change", ["two_wild_rank", "low_wild_suit"])
	var no_five := category([c(2), c(2, 1)], [c(14), c(14, 1), c(14, 2)], 7, "no five of a kind", ["two_wild_rank"])
	check(no_five.value == [7, 14, 13], "fifth wildcard optimally becomes king kicker")

	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 5, "straight ban permits flush", [], ["straight"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 4, "flush ban permits straight", [], ["flush"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(9, 1), c(3, 2)], 1, "both bans find lower pair", [], ["straight", "flush"])
	category([c(11), c(12)], [c(13), c(14), c(3, 1)], 0, "four straight flush banned by straight ban", ["four_straight"], ["straight"])
	category([c(11), c(12)], [c(13), c(14), c(3, 1)], 4, "four straight flush degrades to four straight", ["four_straight"], ["flush"])

	_random_standard_comparison()
	_random_wildcard_comparison()
	_updated_rules()
	var start := Time.get_ticks_usec()
	for iteration in range(20):
		E.evaluate([c(2), c(2, 1)], [c(14, 2), c(14, 3), c(9), c(4, 1), c(7, 2)], ["two_wild_rank", "low_wild_suit", "four_straight"])
	print("Evaluator worst-case average: %.2f ms" % ((Time.get_ticks_usec() - start) / 20000.0))
	print("Evaluator checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)

func _updated_rules() -> void:
	var faces := category([c(11), c(12, 1)], [c(13, 2), c(13, 3), c(2), c(3, 1), c(6, 3)], 7, "both face holes independently choose king", ["face_wild_rank"])
	check(faces.value == [7, 13, 6], "face rank wildcard optimal quad")
	category([c(11), c(12, 1)], [c(14, 2), c(14, 3), c(2), c(6, 1), c(9, 3)], 2, "face rank cannot become ace", ["face_wild_rank"])
	category([c(9), c(8, 1)], [c(11), c(12, 1), c(13, 3), c(2), c(5, 2)], 0, "board faces not rank wildcards", ["face_wild_rank"])
	var three_faces := category([c(11), c(12, 1), c(13, 2)], [c(13, 3), c(2), c(5, 1), c(8, 2), c(3, 3)], 7, "three face holes all participate", ["face_wild_rank"])
	check(three_faces.value == [7, 13, 8], "third face rank wildcard counted")
	category([c(14), c(14, 1), c(14, 2)], [c(3, 3), c(7), c(9, 1), c(5, 2), c(2, 3)], 3, "three ordinary hole cards supported")

	var adjusted := category([c(4), c(9, 1)], [c(5, 2), c(6, 3), c(7), c(13, 1), c(2, 2)], 4, "active rank override creates straight", [], [], {c(9, 1): 8})
	check(adjusted.value == [4, 8] and c(9, 1) in adjusted.used, "override preserves physical id")
	var adjustment_found := false
	for card in adjusted.effective:
		if card.id == c(9, 1):
			adjustment_found = card.rank == 8
	check(adjustment_found and not adjusted.explanation.is_empty(), "override effective rank and explanation")
	category([c(3), c(5, 1)], [c(14, 2), c(14, 3), c(8), c(9, 1), c(11, 2)], 3, "adjusted three becomes eligible wild two", ["two_wild_rank"], [], {c(3): 2})
	category([c(2), c(9, 1)], [c(14, 2), c(14, 3), c(5), c(7, 1), c(10, 2)], 1, "adjusted two loses wildcard eligibility", ["two_wild_rank"], [], {c(2): 3})
	category([c(10), c(12, 1)], [c(13, 2), c(13, 3), c(2), c(5, 1), c(8, 2)], 7, "adjusted ten becomes face wildcard", ["face_wild_rank"], [], {c(10): 11})
	category([c(11), c(12, 1)], [c(13, 2), c(13, 3), c(2), c(5, 1), c(8, 2)], 3, "adjusted jack loses face wildcard", ["face_wild_rank"], [], {c(11): 10})
	category([c(2, 1), c(8, 3)], [c(14), c(13), c(9), c(7), c(3, 2)], 0, "adjusted low card loses suit wildcard", ["low_wild_suit"], [], {c(2, 1): 5})
	category([c(10, 1), c(8, 3)], [c(14), c(13), c(9), c(7), c(3, 2)], 5, "adjusted jack gains suit wildcard", ["face_wild_suit"], [], {c(10, 1): 11})

	var high_upgrade := category([c(13), c(11, 1)], [c(9, 2), c(7, 3), c(4), c(2, 1), c(3, 2)], 0, "upgrade high card remains high card", ["upgrade_aces"])
	check(high_upgrade.value == [0, 14, 11, 9, 7, 4] and high_upgrade.effective[0].rank == 14, "upgrade only top high-card point")
	var pair_upgrade := category([c(5), c(5, 1)], [c(14, 2), c(13, 3), c(12), c(9, 1), c(2, 2)], 1, "upgrade pair must not create ace trips", ["upgrade_aces"])
	check(pair_upgrade.value == [1, 14, 14, 13, 12], "upgrade pair retains ace kicker without recombination")
	check(pair_upgrade.effective[0].rank == 14 and pair_upgrade.effective[1].rank == 14 and not pair_upgrade.explanation.is_empty(), "upgraded pair display and explanation")
	var full_before := E.evaluate([c(5), c(5, 1)], [c(5, 2), c(13, 3), c(13), c(9, 1), c(2, 2)])
	var full_after := E.evaluate([c(5), c(5, 1)], [c(5, 2), c(13, 3), c(13), c(9, 1), c(2, 2)], ["upgrade_aces"])
	check(full_before == full_after, "upgrade leaves higher categories unchanged")
	var pick_then_upgrade := category([c(12), c(3, 1)], [c(11, 2), c(13, 3), c(8), c(5, 1), c(2, 2)], 1, "choose natural best before upgrade", ["face_wild_rank", "upgrade_aces"])
	check(pick_then_upgrade.value == [1, 14, 11, 8, 5], "upgrade cannot alter wildcard hand selection")

	category([c(14), c(14, 1)], [c(14, 2), c(14, 3), c(7), c(11, 1), c(3, 2)], 3, "ban five removes quads", [], ["ban_five"])
	category([c(14), c(14, 1)], [c(14, 2), c(5, 3), c(5), c(11, 1), c(3, 2)], 3, "ban five removes full house", [], ["ban_five"])
	category([c(14), c(9)], [c(2), c(5), c(7), c(11, 1), c(3, 2)], 0, "ban five removes flush", [], ["ban_five"])
	category([c(4), c(5, 1)], [c(6, 2), c(7, 3), c(8), c(13, 1), c(3, 2)], 0, "ban five removes five-card straight", [], ["ban_five"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 0, "ban five removes five-card straight flush", [], ["ban_five"])
	var banned_four := category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 0, "ban five removes four-card straight flush exception", ["four_straight"], ["ban_five"])
	check(banned_four.value == [0, 13, 12, 11, 10, 9], "banned four-card hand finds highest legal lower category")
	category([c(11), c(12)], [c(13), c(14), c(3, 1)], 0, "ban five removes exactly four-card straight flush", ["four_straight"], ["ban_five"])
	category([c(11), c(12, 1)], [c(13, 2), c(14, 3), c(3)], 0, "ban five removes exactly four-card straight", ["four_straight"], ["ban_five"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 0, "ban five and flush ban cannot restore four-card straight", ["four_straight"], ["ban_five", "flush"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(2, 1), c(3, 2)], 0, "straight ban disables four-card exception", ["four_straight"], ["ban_five", "straight"])
	category([c(9), c(10)], [c(11), c(12), c(13), c(9, 1), c(3, 2)], 1, "ban five falls back to pair despite four-straight passive", ["four_straight"], ["ban_five"])
	category([c(14), c(14, 1)], [c(13, 2), c(13, 3), c(7), c(11, 1), c(3, 2)], 2, "ban five keeps two pairs legal", ["four_straight"], ["ban_five"])
	category([c(11), c(12, 1)], [c(13, 2), c(13, 3), c(2), c(3, 1), c(6, 3)], 3, "face wildcard respects five-card category ban", ["face_wild_rank"], ["ban_five"])

	var input_hole: Array = [c(3), c(12, 1), c(11, 2)]
	var input_board: Array = [c(13, 2), c(13, 3), c(2), c(5, 1), c(8, 2)]
	var input_passives: Array = ["two_wild_rank", "face_wild_rank", "four_straight", "upgrade_aces"]
	var input_bans: Array = ["ban_five"]
	var input_overrides: Dictionary = {c(3): 2}
	var before: Array = [input_hole.duplicate(true), input_board.duplicate(true), input_passives.duplicate(true), input_bans.duplicate(true), input_overrides.duplicate(true)]
	E.evaluate(input_hole, input_board, input_passives, input_bans, input_overrides)
	check(before == [input_hole, input_board, input_passives, input_bans, input_overrides], "all caller inputs remain immutable")

# Independent, five-card reference classifier for randomized ordinary hands.
func _reference_five(ids: Array, bans: Array = []) -> Array:
	var counts: Dictionary = {}
	var ranks: Array = []
	var flush := true
	for id in ids:
		var r := C.rank(id)
		ranks.append(r)
		counts[r] = counts.get(r, 0) + 1
		flush = flush and C.suit(id) == C.suit(ids[0])
	ranks.sort()
	ranks.reverse()
	var distinct: Array = counts.keys()
	distinct.sort()
	var straight_high := 0
	if distinct.size() == 5:
		if distinct[4] - distinct[0] == 4:
			straight_high = distinct[4]
		elif distinct == [2, 3, 4, 5, 14]:
			straight_high = 5
	var groups: Array = []
	for r in counts:
		groups.append([counts[r], r])
	groups.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] > b[1]))
	if groups[0][0] > 4:
		return [-1]
	if straight_high and flush and not "straight" in bans and not "flush" in bans:
		return [8, straight_high]
	if groups[0][0] == 4:
		return [7, groups[0][1], groups[1][1]]
	if groups[0][0] == 3 and groups[1][0] == 2:
		return [6, groups[0][1], groups[1][1]]
	if flush and not "flush" in bans:
		return [5] + ranks
	if straight_high and not "straight" in bans:
		return [4, straight_high]
	var values: Array = []
	for group in groups:
		values.append(group[1])
	if groups[0][0] == 3:
		return [3] + values
	if groups[0][0] == 2 and groups[1][0] == 2:
		return [2] + values
	if groups[0][0] == 2:
		return [1] + values
	return [0] + ranks

func _random_standard_comparison() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4077
	for trial in range(160):
		var deck: Array = range(52)
		for i in range(7):
			var j := random.randi_range(i, 51)
			var old: int = deck[i]
			deck[i] = deck[j]
			deck[j] = old
		var seven := deck.slice(0, 7)
		var expected: Dictionary = {"value": []}
		for omit_a in range(7):
			for omit_b in range(omit_a + 1, 7):
				var five: Array = []
				for i in range(7):
					if i != omit_a and i != omit_b:
						five.append(seven[i])
				var candidate := {"value": _reference_five(five)}
				if E.compare(candidate, expected) > 0:
					expected = candidate
		var actual := E.evaluate(seven.slice(0, 2), seven.slice(2))
		check(E.compare(actual, expected) == 0, "random reference trial %d: %s vs %s" % [trial, actual.value, expected.value])

func _reference_all(ids: Array, bans: Array) -> Dictionary:
	var best := {"value": [-1]}
	for mask in range(128):
		var subset: Array = []
		for i in range(7):
			if mask & (1 << i):
				subset.append(ids[i])
		var value: Array = [-1]
		if subset.size() == 5:
			value = _reference_five(subset, bans)
		elif subset.size() == 4 and not "straight" in bans:
			var ranks: Array = []
			var flush := true
			for id in subset:
				if not C.rank(id) in ranks:
					ranks.append(C.rank(id))
				flush = flush and C.suit(id) == C.suit(subset[0])
			ranks.sort()
			var high := 0
			if ranks.size() == 4:
				if ranks[3] - ranks[0] == 3:
					high = ranks[3]
				elif ranks == [2, 3, 4, 14]:
					high = 4
			if high:
				value = [8 if flush and not "flush" in bans else 4, high]
		var candidate := {"value": value}
		if E.compare(candidate, best) > 0:
			best = candidate
	return best

func _random_wildcard_comparison() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 81029
	for trial in range(6):
		var hole: Array = [c(2, random.randi_range(0, 3)), c(random.randi_range(11, 13), random.randi_range(0, 3))]
		var board: Array = []
		while board.size() < 5:
			var id := random.randi_range(0, 51)
			if not id in hole and not id in board:
				board.append(id)
		var bans: Array = []
		if trial % 3 == 1:
			bans = ["straight"]
		elif trial % 3 == 2:
			bans = ["flush"]
		var expected := {"value": [-1]}
		# Both color merges leave two effective suits. Each hole has a separate
		# wildcard budget (original 2 is low; original J/Q/K is face).
		for wild_rank in range(2, 15):
			for low_suit in range(2):
				for face_suit in range(2):
					var effective: Array = [c(wild_rank, low_suit), c(C.rank(hole[1]), face_suit)]
					for id in board:
						effective.append(c(C.rank(id), C.suit(id) % 2))
					var candidate := _reference_all(effective, bans)
					if E.compare(candidate, expected) > 0:
						expected = candidate
		var actual := E.evaluate(hole, board, ["two_wild_rank", "low_wild_suit", "face_wild_suit", "black_suits", "red_suits", "four_straight"], bans)
		check(E.compare(actual, expected) == 0, "wildcard reference trial %d: %s vs %s" % [trial, actual.value, expected.value])
