class_name ReadinessController
extends RefCounted
## Tick-Paced Readiness Bar state machine decoupling 72-144 Hz VR swings from
## OSRS's discrete 0.600 s tick clock.
## Includes 150 ms Early-Swing Input Buffer and Active Swing / Rhythm Assist toggle.

enum State {
	CHARGING,
	BUFFERED_READY,
	READY,
	DISCHARGED,
}

enum Mode {
	ACTIVE_SWING,
	RHYTHM_ASSIST,
}

signal readiness_ready()
signal strike_buffered(target_id: String)
signal strike_discharged(target_id: String, was_auto_or_buffered: bool)
signal mode_changed(new_mode: Mode)
signal rhythm_cancelled()

var required_ticks: int = 4
var min_tip_velocity_mps: float = 1.80
var min_swing_arc_deg: float = 25.0
var early_swing_buffer_sec: float = 0.150

var state: State = State.READY
var mode: Mode = Mode.ACTIVE_SWING
var elapsed_ticks: int = 4
var pending_buffered_strike: bool = false
var buffered_target_id: String = ""

var rhythm_engaged: bool = false
var rhythm_target_id: String = ""
var tool_in_proximity: bool = false


func configure_from_dict(cfg: Dictionary) -> void:
	min_tip_velocity_mps = float(cfg.get("min_tip_velocity_mps", min_tip_velocity_mps))
	min_swing_arc_deg = float(cfg.get("min_swing_arc_deg", min_swing_arc_deg))
	early_swing_buffer_sec = float(cfg.get("early_swing_buffer_sec", early_swing_buffer_sec))


func set_required_ticks(ticks: int, start_ready: bool = true) -> void:
	required_ticks = maxi(1, ticks)
	pending_buffered_strike = false
	buffered_target_id = ""
	if start_ready:
		elapsed_ticks = required_ticks
		state = State.READY
	else:
		elapsed_ticks = 0
		state = State.CHARGING


func set_mode(new_mode: Mode) -> void:
	if mode == new_mode:
		return
	mode = new_mode
	if mode == Mode.ACTIVE_SWING:
		cancel_rhythm_assist()
	mode_changed.emit(mode)


func toggle_mode() -> Mode:
	set_mode(Mode.RHYTHM_ASSIST if mode == Mode.ACTIVE_SWING else Mode.ACTIVE_SWING)
	return mode


func cancel_rhythm_assist() -> void:
	if rhythm_engaged:
		rhythm_engaged = false
		rhythm_target_id = ""
		rhythm_cancelled.emit()


func get_readiness_ratio(tick_progress: float) -> float:
	if state == State.READY:
		return 1.0
	var num: float = float(elapsed_ticks) + clampf(tick_progress, 0.0, 0.999999)
	return clampf(num / float(maxi(1, required_ticks)), 0.0, 1.0)


func get_remaining_seconds(tick_progress: float, tick_duration: float = SimConstants.TICK_DURATION) -> float:
	if state == State.READY:
		return 0.0
	var remaining_ticks_f: float = float(required_ticks - elapsed_ticks) - clampf(tick_progress, 0.0, 0.999999)
	return maxf(0.0, remaining_ticks_f * tick_duration)


func is_valid_physical_swing(linear_tip_velocity_mps: float, swing_arc_deg: float) -> bool:
	return linear_tip_velocity_mps >= min_tip_velocity_mps and swing_arc_deg >= min_swing_arc_deg


func register_physical_strike(
	target_id: String,
	linear_tip_velocity_mps: float,
	swing_arc_deg: float,
	tick_progress: float,
	tick_duration: float = SimConstants.TICK_DURATION
) -> bool:
	if target_id.is_empty():
		return false
	if not is_valid_physical_swing(linear_tip_velocity_mps, swing_arc_deg):
		return false

	if state == State.READY:
		_discharge(target_id, false)
		return true

	# Early-Swing Input Buffer: final 150 ms before gauge reaches 1.0
	var rem_sec: float = get_remaining_seconds(tick_progress, tick_duration)
	if rem_sec <= early_swing_buffer_sec:
		pending_buffered_strike = true
		buffered_target_id = target_id
		state = State.BUFFERED_READY
		strike_buffered.emit(target_id)
		return true

	return false


func update_rhythm_proximity(in_proximity: bool, target_id: String = "") -> void:
	tool_in_proximity = in_proximity
	if not in_proximity:
		cancel_rhythm_assist()
	elif rhythm_engaged and not target_id.is_empty() and target_id != rhythm_target_id:
		cancel_rhythm_assist()


func on_tick_advanced() -> void:
	if state != State.READY:
		elapsed_ticks += 1
		if elapsed_ticks >= required_ticks:
			if pending_buffered_strike and not buffered_target_id.is_empty():
				var tid: String = buffered_target_id
				_discharge(tid, true)
				return
			elapsed_ticks = required_ticks
			state = State.READY
			readiness_ready.emit()

	# Rhythm Assist auto-discharge on beat after 1 real opening physical chop
	if (
		state == State.READY
		and mode == Mode.RHYTHM_ASSIST
		and rhythm_engaged
		and tool_in_proximity
		and not rhythm_target_id.is_empty()
	):
		_discharge(rhythm_target_id, true)


func _discharge(target_id: String, was_auto_or_buffered: bool) -> void:
	state = State.DISCHARGED
	pending_buffered_strike = false
	buffered_target_id = ""
	elapsed_ticks = 0
	if mode == Mode.RHYTHM_ASSIST:
		rhythm_engaged = true
		rhythm_target_id = target_id
	state = State.CHARGING
	strike_discharged.emit(target_id, was_auto_or_buffered)
