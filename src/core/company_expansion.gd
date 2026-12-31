class_name CompanyExpansion
extends RefCounted
## Company -> vehicles / squads expansion of a vehicle-level battle (TASK-281, ADR 0046, GDD
## "Units" → "Vehicle-level battle units"): what every company of a BattleSetup becomes when the
## battle starts with `BattleSetup.vehicle_level`, where its units stand, and the
## company strength they report back. Pure and deterministic: no RNG, same setup -> same units in
## the same order.
##
## - Cap factor `k` (ExpansionRules.k_mode): per side `min(1, unit_cap / the side's real total)`,
##   per battle one `min(1, unit_cap / the larger side's real total)` for both. While a side still
##   has more units than the cap, k is lowered by 0.01 (stops when every part is at 1).
## - The TO&E is the company's variant (`BattleSetup.Company.toe`) or its unit type's default.
## - Units per TO&E part `n = max(1, round_half_up(real × k))` (a squad + carrier pair is one
##   slot), below strength `max(1, round_half_up(n × strength / max_hp))`; the command unit only at
##   k = 1 and full strength.
## - Platoons: `ceil(slots / platoon_size)` per part, slots spread evenly, earlier platoons one
##   larger; ids `<company key>/p<n>`, the command unit alone in the last platoon.
## - A detachment (`BattleSetup.Company.detachment`, TASK-345a) is one platoon of its unit type:
##   `platoon_size` slots, no command unit, never scaled by k; below its max strength
##   (`max_strength`) `max(1, round_half_up(platoon_size × strength / max strength))` slots.
## - Losses back (`strength_back`): `max(1, round_half_up(s_in × Σ w·hp/max_hp / Σ w))` over the
##   units the company entered with, 0 when none lives.

## Guards round_half_up against binary fractions just under .5 (e.g. 4.4999999 for 4.5).
const _EPSILON := 1e-9
const _K_STEP := 0.01
## Plan errors of a side of detachments: more units than the cap; detachments and whole companies.
const TOO_MANY_UNITS := "too_many_units"
const MIXED_COMPANY_SIZES := "mixed_company_sizes"


## One unit a company expands into, in spawn order.
class Element:
	extends RefCounted
	var player: int
	## Index of the company in BattleSetup.companies.
	var company_index: int
	## `company_key` of that company.
	var company_key: String
	## `<company key>/p<n>`.
	var platoon: String
	var unit_type: StringName
	## The unit's definition from the player's faction roster; null when the roster lacks it (the
	## carriers of Lithuania and Belarus) – such an element is not fielded.
	var definition: UnitDefinition

	func to_dict() -> Dictionary:
		return {
			"player": player,
			"company_index": company_index,
			"company_key": company_key,
			"platoon": platoon,
			"unit_type": String(unit_type),
		}


## What a setup expands into: the elements in spawn order, the cap factor per player and the
## first problem found ("" = none; then `elements` is empty).
class Plan:
	extends RefCounted
	var elements: Array[Element] = []
	var k: Array[float] = []
	var error := ""


## The expansion of every company of `setup` (`rules` = the shipped ExpansionRules when null).
## Errors: a company of an unknown player, a unit type the player cannot field, or no TO&E;
## MIXED_COMPANY_SIZES, then TOO_MANY_UNITS for a side of detachments (its `k` is 1).
static func plan(setup: BattleSetup, rules: ExpansionRules = null) -> Plan:
	if rules == null:
		rules = ExpansionRules.shipped()
	var result := Plan.new()
	var players := setup.factions.size()
	var toes: Array[CompanyToe] = []
	var max_hps: Array[int] = []
	var totals: Array[int] = []
	totals.resize(players)
	totals.fill(0)
	var detached := {}  # player -> whether the side is made of detachments
	for company in setup.companies:
		if company.player < 0 or company.player >= players:
			result.error = "company of unknown player %d" % company.player
			return result
		var faction := FactionRegistry.get_faction(setup.factions[company.player])
		var definition := faction.find_unit(company.unit_type) if faction != null else null
		if definition == null:
			result.error = ("player %d cannot field '%s'" % [company.player, company.unit_type])
			return result
		var toe := CompanyToe.for_company(company.unit_type, company.toe)
		if toe == null:
			result.error = "no valid TO&E '%s' for '%s'" % [company.toe, company.unit_type]
			return result
		if detached.get_or_add(company.player, company.detachment) != company.detachment:
			result.error = MIXED_COMPANY_SIZES
			return result
		toes.append(toe)
		max_hps.append(definition.max_hp)
		if not company.detachment:
			totals[company.player] += toe.real_total()
	if _detachments_over(setup, toes, max_hps, rules):
		result.error = TOO_MANY_UNITS
		return result
	result.k = _factors(setup, toes, totals, rules)
	for player: int in detached:
		if detached[player]:
			result.k[player] = 1.0
	for i in setup.companies.size():
		var company := setup.companies[i]
		_expand(setup, i, toes[i], result.k[company.player], max_hps[i], result.elements)
	return result


## The elements of `elements` that can be fielded (a definition exists); a skipped unit type is
## reported once with push_warning.
static func fieldable(elements: Array[Element]) -> Array[Element]:
	var result: Array[Element] = []
	var warned := {}
	for element in elements:
		if element.definition != null:
			result.append(element)
		elif not warned.has(element.unit_type):
			warned[element.unit_type] = true
			push_warning(
				(
					"CompanyExpansion: '%s' is not in the faction's roster – that part is skipped"
					% element.unit_type
				)
			)
	return result


## Positions for `elements` (spawn order): the first unit of each company stands on the company's
## `position`, every further one on the nearest free place around it (Deployment.nearest_free) with
## ExpansionRules.deploy_spacing_m to every other unit; every company position is kept for its own
## company. Fewer positions than elements = the map has no room (the caller reports the setup
## error).
static func deploy(
	map: TacticalMap, setup: BattleSetup, elements: Array[Element], rules: ExpansionRules = null
) -> Array[Vector2]:
	if rules == null:
		rules = ExpansionRules.shipped()
	var taken: Array[Vector2] = []
	for company in setup.companies:
		taken.append(company.position)
	var started := {}
	var positions: Array[Vector2] = []
	for element in elements:
		var anchor := setup.companies[element.company_index].position
		if not started.has(element.company_index):
			started[element.company_index] = true
			if not map.in_bounds(anchor):
				return positions
			positions.append(anchor)  # already taken above
			continue
		var place: Variant = Deployment.nearest_free(map, anchor, taken, rules.deploy_spacing_m)
		if place == null:
			return positions
		taken.append(place)
		positions.append(place)
	return positions


## The key of setup company `index`: its `ref`, or `s<player>c<n>` (n = its place among the
## player's companies, from 1) in scenario battles.
static func company_key(setup: BattleSetup, index: int) -> String:
	var company := setup.companies[index]
	if company.ref != "":
		return company.ref
	var n := 0
	for i in index + 1:
		if setup.companies[i].player == company.player:
			n += 1
	return "s%dc%d" % [company.player, n]


## Company strength after the battle from `units`, the units it entered with (destroyed ones
## included): `max(1, round_half_up(s_in × Σ w·hp/element_hp / Σ w))`, 0 when none lives;
## hp is the vehicle-level unit's HP against its `element_hp` (TASK-283);
## w = ExpansionRules.weight_of (squad 2, IFV / APC 1, other 1). No losses -> exactly `s_in`.
static func strength_back(s_in: int, units: Array[Unit], rules: ExpansionRules = null) -> int:
	if rules == null:
		rules = ExpansionRules.shipped()
	var total_weight := 0
	var share := 0.0
	var alive := false
	for unit in units:
		var weight := rules.weight_of(unit.definition)
		var hp := clampi(unit.hp, 0, unit.definition.element_hp)
		total_weight += weight
		share += weight * float(hp) / float(unit.definition.element_hp)
		alive = alive or hp > 0
	if not alive:
		return 0
	return maxi(1, round_half_up(s_in * share / total_weight))


## Most strength `company` can have: the unit type's max_hp, for a detachment its platoon's share.
static func max_strength(company: BattleSetup.Company, definition: UnitDefinition) -> int:
	var toe := CompanyToe.for_company(company.unit_type, company.toe)
	if not company.detachment or toe == null:
		return definition.max_hp
	return detachment_strength(toe, definition.max_hp)


## Max strength of a detachment of `toe`:
## `max(1, round_half_up(max_hp × platoon slots / company slots))`.
static func detachment_strength(toe: CompanyToe, max_hp: int) -> int:
	return _scaled(max_hp, toe.platoon_size, toe.parts[0].count)


## Units of `slots` slots of a detachment of `toe` (a squad + carrier pair is one slot).
static func detachment_units(toe: CompanyToe, slots: int) -> int:
	return slots * (2 if toe.parts[0].pair_with != &"" else 1)


static func round_half_up(x: float) -> int:
	return floori(x + 0.5 + _EPSILON)


## Whether a side of detachments fields more units than the cap.
static func _detachments_over(
	setup: BattleSetup, toes: Array[CompanyToe], max_hps: Array[int], rules: ExpansionRules
) -> bool:
	var units: Array[int] = []
	units.resize(setup.factions.size())
	units.fill(0)
	for i in setup.companies.size():
		var company := setup.companies[i]
		if company.detachment:
			var slots := _detachment_slots(toes[i], company.strength, max_hps[i])
			units[company.player] += detachment_units(toes[i], slots)
	var cap := setup.effective_unit_cap(rules)
	return units.any(func(n: int) -> bool: return n > cap)


## Slots a detachment of `strength` fields.
static func _detachment_slots(toe: CompanyToe, strength: int, max_hp: int) -> int:
	return _scaled(toe.platoon_size, strength, detachment_strength(toe, max_hp))


## The cap factor of each player, from their whole companies.
static func _factors(
	setup: BattleSetup, toes: Array[CompanyToe], totals: Array[int], rules: ExpansionRules
) -> Array[float]:
	var cap := setup.effective_unit_cap(rules)
	var k: Array[float] = []
	k.resize(totals.size())
	if rules.k_mode == ExpansionRules.K_PER_BATTLE:
		var largest := 0
		for total in totals:
			largest = maxi(largest, total)
		var start := _start(cap, largest)
		var factor := start
		var step := 0
		while factor > 0.0 and _any_over(setup, toes, factor, cap):
			step += 1
			factor = start - _K_STEP * step
		k.fill(factor)
		return k
	for player in totals.size():
		var start := _start(cap, totals[player])
		var factor := start
		var step := 0
		while factor > 0.0 and _side_units(setup, toes, player, factor) > cap:
			step += 1
			factor = start - _K_STEP * step
		k[player] = factor
	return k


static func _start(cap: int, total: int) -> float:
	return 1.0 if total <= cap else float(cap) / float(total)


static func _any_over(setup: BattleSetup, toes: Array[CompanyToe], factor: float, cap: int) -> bool:
	for player in setup.factions.size():
		if _side_units(setup, toes, player, factor) > cap:
			return true
	return false


## Units of `player`'s whole companies at full strength with cap factor `factor`.
static func _side_units(
	setup: BattleSetup, toes: Array[CompanyToe], player: int, factor: float
) -> int:
	var units := 0
	for i in setup.companies.size():
		if setup.companies[i].player != player or setup.companies[i].detachment:
			continue
		var toe := toes[i]
		for part in toe.parts:
			units += _part_n(part.count, factor) * (2 if part.pair_with != &"" else 1)
		if toe.command_unit != &"" and factor >= 1.0:
			units += 1
	return units


static func _part_n(count: int, factor: float) -> int:
	return maxi(1, round_half_up(count * factor))


## `n × strength / max_hp` rounded half up, at least 1 (integer arithmetic, exact).
@warning_ignore("integer_division")
static func _scaled(n: int, strength: int, max_hp: int) -> int:
	return maxi(1, (2 * n * strength + max_hp) / (2 * max_hp))


## Appends the elements of setup company `index` to `out`.
@warning_ignore("integer_division")
static func _expand(
	setup: BattleSetup, index: int, toe: CompanyToe, factor: float, max_hp: int, out: Array[Element]
) -> void:
	var company := setup.companies[index]
	var key := company_key(setup, index)
	var faction := FactionRegistry.get_faction(setup.factions[company.player])
	var full := company.strength >= max_hp and not company.detachment
	var parts: Array[ToePart] = toe.parts.slice(0, 1) if company.detachment else toe.parts
	var platoon_no := 0
	for part in parts:
		var slots := (
			_detachment_slots(toe, company.strength, max_hp)
			if company.detachment
			else _scaled(_part_n(part.count, factor), company.strength, max_hp)
		)
		var platoons := (slots + toe.platoon_size - 1) / toe.platoon_size
		for j in platoons:
			platoon_no += 1
			var size := slots / platoons + (1 if j < slots % platoons else 0)
			for slot in size:
				out.append(_element(company, index, key, platoon_no, part.unit, faction))
				if part.pair_with != &"":
					out.append(_element(company, index, key, platoon_no, part.pair_with, faction))
	if toe.command_unit != &"" and factor >= 1.0 and full:
		platoon_no += 1
		out.append(_element(company, index, key, platoon_no, toe.command_unit, faction))


static func _element(
	company: BattleSetup.Company,
	index: int,
	key: String,
	platoon_no: int,
	unit_type: StringName,
	faction: FactionDefinition
) -> Element:
	var element := Element.new()
	element.player = company.player
	element.company_index = index
	element.company_key = key
	element.platoon = "%s/p%d" % [key, platoon_no]
	element.unit_type = unit_type
	element.definition = faction.find_unit(unit_type)
	return element
