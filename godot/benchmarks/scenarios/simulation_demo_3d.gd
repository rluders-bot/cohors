extends SimulationDemoScenario
## The 3D 5,000-unit demo (M4-09): 5,000 units by default through one gap; see SimulationDemoScenario and
## docs/performance/simulation-demo/README.md.
##
## godot --headless --path godot --script res://benchmarks/benchmark_runner.gd -- \
##     --scenario simulation_demo_3d --seed 1 --warmup 30 --frames 300 [--units N]


func get_id() -> String:
	return "simulation_demo_3d"


func get_dimension() -> String:
	return "3d"
