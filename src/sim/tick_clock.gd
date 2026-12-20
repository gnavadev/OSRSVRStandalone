extends Node
## Deterministic 0.600-second OSRS server tick clock driven by a fixed physics accumulator.
## Autoloaded as TickClock; exposes step_ticks(count) for instant headless unit testing.

const TICK_DURATION: float = 0.600

signal tick_advanced(tick_number: int)

var current_tick: int = 0
var _accumulator: float = 0.0
var paused: bool = false


func _physics_process(delta: float) -> void:
	if paused:
		return
	advance_delta(delta)


func advance_delta(delta: float) -> void:
	if delta <= 0.0:
		return
	_accumulator += delta
	while _accumulator >= TICK_DURATION:
		_accumulator -= TICK_DURATION
		current_tick += 1
		tick_advanced.emit(current_tick)


func get_tick_progress() -> float:
	return clampf(_accumulator / TICK_DURATION, 0.0, 0.999999)


func get_time_until_next_tick() -> float:
	return maxf(0.0, TICK_DURATION - _accumulator)


func step_ticks(count: int) -> void:
	for _i in range(maxi(0, count)):
		current_tick += 1
		tick_advanced.emit(current_tick)


func reset_clock() -> void:
	current_tick = 0
	_accumulator = 0.0
	paused = false
