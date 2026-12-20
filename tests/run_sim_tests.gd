extends SceneTree
## Headless CLI entry point:
##   godot --headless --path . -s res://tests/run_sim_tests.gd

func _init() -> void:
	call_deferred("_execute")


func _execute() -> void:
	var suite := SimTestSuite.new()
	var ok: bool = suite.run_all()
	quit(0 if ok else 1)
