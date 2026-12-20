class_name RunEnergySystem
extends RefCounted
## Exact January 2025 OSRS Run Energy Rebalance system on internal [0.0, 10000.0] scale.
## Drain/tick = (60 + 67*W/64) * (1 - Agility/300), W = clamp(TotalWeight, 0, 64)
## Regen/tick = floor(Agility / 10) + 15 (+30% with full Graceful)

const MAX_ENERGY: float = 10000.0

signal run_energy_changed(current_energy: float, display_percent: int, is_running: bool)
signal run_toggled(enabled: bool)

var energy: float = MAX_ENERGY
var run_enabled: bool = true
var wearing_full_graceful: bool = false


static func calculate_drain_per_tick(total_weight_kg: float, agility_level: int) -> float:
	var effective_weight: float = clampf(total_weight_kg, 0.0, 64.0)
	var agi: float = clampf(float(agility_level), 1.0, 99.0)
	return (60.0 + (67.0 * effective_weight) / 64.0) * (1.0 - agi / 300.0)


static func calculate_regen_per_tick(agility_level: int, full_graceful: bool = false) -> float:
	var agi: float = clampf(float(agility_level), 1.0, 99.0)
	var base_regen: float = floor(agi / 10.0) + 15.0
	if full_graceful:
		return base_regen * 1.30
	return base_regen


func toggle_run() -> bool:
	if not run_enabled and energy <= 0.0:
		run_enabled = false
	else:
		run_enabled = not run_enabled
	run_toggled.emit(run_enabled)
	run_energy_changed.emit(energy, get_display_percent(), is_actively_running())
	return run_enabled


func set_run_enabled(enabled: bool) -> void:
	var next_state: bool = enabled and (energy > 0.0)
	if run_enabled != next_state:
		run_enabled = next_state
		run_toggled.emit(run_enabled)
	run_energy_changed.emit(energy, get_display_percent(), is_actively_running())


func is_actively_running() -> bool:
	return run_enabled and energy > 0.0


func get_display_percent() -> int:
	return clampi(floori((energy / MAX_ENERGY) * 100.0), 0, 100)


func get_speed_cap_mps(walk_mps: float = SimConstants.WALK_SPEED_MPS, run_mps: float = SimConstants.RUN_SPEED_MPS) -> float:
	return run_mps if is_actively_running() else walk_mps


func process_tick(
	net_displacement_meters: float,
	total_weight_kg: float,
	agility_level: int,
	drain_threshold_meters: float = SimConstants.TILE_SIZE_METERS
) -> void:
	if is_actively_running() and net_displacement_meters > drain_threshold_meters:
		var drain: float = calculate_drain_per_tick(total_weight_kg, agility_level)
		energy = maxf(0.0, energy - drain)
		if energy <= 0.0 and run_enabled:
			run_enabled = false
			run_toggled.emit(false)
	else:
		var regen: float = calculate_regen_per_tick(agility_level, wearing_full_graceful)
		energy = minf(MAX_ENERGY, energy + regen)

	run_energy_changed.emit(energy, get_display_percent(), is_actively_running())
