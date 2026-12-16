namespace RTSFramework.Simulation;

using System;
using System.Collections.Generic;
using System.Diagnostics;
using RTSFramework.Core;
using RTSFramework.Movement;
using RTSFramework.Navigation.Grid;

/// <summary>
/// The simulation facade (C-12, M4-01): creates units, accepts batched commands, advances one fixed
/// tick per <see cref="Step"/>, and exposes a snapshot. It is plain C#: no Godot types, no SceneTree
/// or Node, no clock. The time step is <see cref="StepSeconds"/> every time; the host owns frame time
/// (<see cref="FixedStepAccumulator"/>, <c>SimulationDriver</c>). Services (navigation) are injected
/// through <see cref="SimulationConfig"/>.
///
/// Pipeline of one step, in order, each stage timed in <see cref="LastTimings"/>:
/// <list type="number">
/// <item>Commands: the batches submitted since the previous step are applied, in submission order.</item>
/// <item>Navigation intent: each new move order becomes a path (C-07 grid pathfinder when navigation
/// is injected, a straight line otherwise).</item>
/// <item>Steering: path cursor and desired velocity per unit (C-09 <see cref="SteeringPipeline"/>).</item>
/// <item>Movement: integration of velocity and position (<see cref="MovementIntegrator"/>).</item>
/// <item>Post-step: arrival clean-up and the tick counter.</item>
/// </list>
/// Commands submitted during a step (or between steps) wait for the next step, so a batch is visible
/// at the start of the next step and never mid-step: at most one tick of latency. Units are processed in
/// creation order, which keeps results stable. Storage is the simplest that fits (arrays, brute-force
/// neighbours); M4-02 replaces it with SoA storage. Combat and vision stages plug in later.
/// </summary>
public sealed class SimulationWorld
{
	private struct Unit
	{
		public uint Generation;
		public Vec2 Position;
		public Vec2 Velocity;
		public Vec2 Facing;
		public Vec2[]? Path;
		public int Cursor;
		public bool HasIntent;
		public Vec2 IntentTarget;
	}

	private readonly SimulationConfig _config;
	private readonly GridPathfinder _pathfinder = new();
	private List<SimCommand> _pending = new();
	private List<SimCommand> _applying = new();
	private Unit[] _units = new Unit[16];
	private EntityId[] _ids = new EntityId[16];
	private Vec2[] _positions = new Vec2[16];
	private Vec2[] _velocities = new Vec2[16];
	private Vec2[] _desired = new Vec2[16];
	private SteeringNeighbor[] _neighbors = new SteeringNeighbor[64];
	private readonly StageTimings _lastTimings = new();
	private readonly StageTimings _totalTimings = new();
	private bool _stepping;
	private readonly SimRandom _random;

	public SimulationWorld(SimulationConfig? config = null)
	{
		_config = config ?? new SimulationConfig();
		var errors = _config.Steering.Validate();
		if (errors.Count > 0)
		{
			throw new ArgumentException("invalid steering configuration: " + string.Join("; ", errors), nameof(config));
		}
		if (!(_config.TickRate > 0.0) || !double.IsFinite(_config.TickRate))
		{
			throw new ArgumentException("tick rate must be a positive finite number", nameof(config));
		}
		StepSeconds = 1.0 / _config.TickRate;
		_random = new SimRandom(_config.Seed);
	}

	/// <summary>
	/// Optional command log (M4-07). When set, every <see cref="SubmitCommands"/> batch is recorded with
	/// the tick it was submitted at, keeping batch boundaries. Not a snapshot of units: creation is replayed
	/// by the caller (see <see cref="SimulationReplay"/>).
	/// </summary>
	public CommandLog? Log { get; set; }

	/// <summary>
	/// The world-owned RNG. Simulation code draws from here only, in a fixed order (command order, unit
	/// index order); never from a global random function. Callers must not draw from it outside the simulation: an unlogged
	/// draw shifts later Wander targets and replay cannot reproduce it.
	/// </summary>
	public SimRandom Random => _random;

	/// <summary>A hash of position, facing and live ids at this tick (see <see cref="StateHasher"/>).</summary>
	public ulong ComputeStateHash()
	{
		var hasher = new StateHasher();
		hasher.Add(Tick);
		hasher.Add((uint)UnitCount);
		for (var i = 0; i < UnitCount; i++)
		{
			hasher.Add(_ids[i].Packed);
			hasher.Add(_units[i].Position);
			hasher.Add(_units[i].Facing);
		}
		return hasher.Value;
	}

	/// <summary>The fixed time step of every <see cref="Step"/>, in seconds.</summary>
	public double StepSeconds { get; }

	/// <summary>Steps completed so far.</summary>
	public ulong Tick { get; private set; }

	public int UnitCount { get; private set; }

	/// <summary>Commands rejected so far: unknown or stale unit, or an invalid target.</summary>
	public long RejectedCommands { get; private set; }

	/// <summary>Move orders that found no path (blocked or unreachable target, or over the search budget).</summary>
	public long UnroutableCommands { get; private set; }

	/// <summary>Per-stage time of the last step.</summary>
	public StageTimings LastTimings => _lastTimings;

	/// <summary>Per-stage time summed over every step.</summary>
	public StageTimings TotalTimings => _totalTimings;

	/// <summary>Creates one unit per position, standing still. Not allowed during a step.</summary>
	public EntityId[] CreateUnits(ReadOnlySpan<Vec2> positions)
	{
		if (_stepping)
		{
			throw new InvalidOperationException("units cannot be created during a step");
		}
		var created = new EntityId[positions.Length];
		Reserve(UnitCount + positions.Length);
		for (var i = 0; i < positions.Length; i++)
		{
			var index = UnitCount++;
			_units[index] = new Unit { Generation = EntityId.FirstGeneration, Position = positions[i], Facing = new Vec2(1f, 0f) };
			created[i] = new EntityId((uint)index, EntityId.FirstGeneration);
			_ids[index] = created[i];
			_positions[index] = positions[i];
			_velocities[index] = Vec2.Zero;
		}
		return created;
	}

	/// <summary>Queues a batch; it is applied by the next step's command stage. Call it from the simulation thread, between steps (not from inside a step or another thread): the log records the current tick, which is the step that applies the batch.</summary>
	public void SubmitCommands(ReadOnlySpan<SimCommand> commands)
	{
		Log?.Record(Tick, commands);
		foreach (var command in commands)
		{
			_pending.Add(command);
		}
	}

	/// <summary>Advances the world by exactly one fixed step.</summary>
	public void Step()
	{
		if (_stepping)
		{
			throw new InvalidOperationException("Step is not re-entrant");
		}
		_stepping = true;
		try
		{
			var dt = (float)StepSeconds;
			Run(SimStage.Commands, ApplyCommands);
			Run(SimStage.NavigationIntent, PlanPaths);
			Run(SimStage.Steering, Steer);
			Run(SimStage.Movement, () => Integrate(dt));
			Run(SimStage.PostStep, PostStep);
			_totalTimings.Add(_lastTimings);
		}
		finally
		{
			_stepping = false;
		}
	}

	/// <summary>A temporary view of the current state; see <see cref="SimulationSnapshot"/>.</summary>
	public SimulationSnapshot GetSnapshot() => new(Tick, UnitCount, _ids, _positions, _velocities);

	/// <summary>The current position of a unit, or false for an unknown or stale id.</summary>
	public bool TryGetPosition(EntityId id, out Vec2 position)
	{
		if (IsLive(id))
		{
			position = _units[id.Index].Position;
			return true;
		}
		position = Vec2.Zero;
		return false;
	}

	private void Run(SimStage stage, Action body)
	{
		var start = Stopwatch.GetTimestamp();
		body();
		_lastTimings.Set(stage, Stopwatch.GetTimestamp() - start);
	}

	private bool IsLive(EntityId id) =>
		id.IsValid && id.Index < (uint)UnitCount && _units[id.Index].Generation == id.Generation;

	private void ApplyCommands()
	{
		(_applying, _pending) = (_pending, _applying);
		_pending.Clear();
		foreach (var command in _applying)
		{
			if (!IsLive(command.Unit))
			{
				RejectedCommands++;
				continue;
			}
			ref var unit = ref _units[command.Unit.Index];
			switch (command.Kind)
			{
				case SimCommandKind.Move when float.IsFinite(command.Target.X) && float.IsFinite(command.Target.Y):
					unit.HasIntent = true;
					unit.IntentTarget = command.Target;
					break;
				case SimCommandKind.Wander when float.IsFinite(command.Target.X) && float.IsFinite(command.Target.Y)
					&& float.IsFinite(command.Radius) && command.Radius >= 0f:
					unit.HasIntent = true;
					unit.IntentTarget = command.Target + _random.NextInDisc(command.Radius);
					break;
				case SimCommandKind.Stop:
					unit.HasIntent = false;
					unit.Path = null;
					unit.Cursor = 0;
					break;
				default:
					RejectedCommands++;
					break;
			}
		}
		_applying.Clear();
	}

	private void PlanPaths()
	{
		for (var i = 0; i < UnitCount; i++)
		{
			ref var unit = ref _units[i];
			if (!unit.HasIntent)
			{
				continue;
			}
			unit.HasIntent = false;
			unit.Path = FindPath(unit.Position, unit.IntentTarget);
			if (unit.Path == null)
			{
				UnroutableCommands++;
			}
			unit.Cursor = 0;
		}
	}

	private Vec2[]? FindPath(Vec2 from, Vec2 to)
	{
		var nav = _config.Navigation;
		if (nav == null)
		{
			return new[] { to };
		}
		var result = _pathfinder.Find(nav, nav.WorldToCell(from.X, from.Y), nav.WorldToCell(to.X, to.Y),
			GridSearchAlgorithm.AStar, DiagonalPolicy.NoCornerCutting, _config.PathBudget);
		if (!result.Found)
		{
			return null;
		}
		var cells = result.Cells;
		var skip = cells.Length > 1 ? 1 : 0;
		var path = new Vec2[cells.Length - skip];
		for (var i = skip; i < cells.Length; i++)
		{
			var (x, y) = nav.CellToWorld(cells[i]);
			path[i - skip] = new Vec2(x, y);
		}
		path[^1] = to;
		return path;
	}

	private void Steer()
	{
		var config = _config.Steering;
		var radiusSquared = config.SeparationRadius * config.SeparationRadius;
		var useNeighbors = config.SeparationWeight > 0f;
		for (var i = 0; i < UnitCount; i++)
		{
			ref var unit = ref _units[i];
			var target = Vec2.Zero;
			var mode = TargetMode.None;
			if (unit.Path is { } path)
			{
				unit.Cursor = PathCursor.Advance(path, unit.Cursor, unit.Position, config.WaypointTolerance);
				mode = PathCursor.ModeAt(path.Length, unit.Cursor);
				target = path[unit.Cursor];
			}
			var count = 0;
			if (useNeighbors)
			{
				for (var j = 0; j < UnitCount; j++)
				{
					if (j != i && (_units[j].Position - unit.Position).LengthSquared <= radiusSquared)
					{
						if (count == _neighbors.Length)
						{
							Array.Resize(ref _neighbors, count * 2);
						}
						_neighbors[count++] = new SteeringNeighbor(_units[j].Position, j);
					}
				}
			}
			_desired[i] = SteeringPipeline.DesiredVelocity(unit.Position, unit.Velocity, i, target, mode,
				_neighbors.AsSpan(0, count), ReadOnlySpan<SteeringObstacle>.Empty, config);
		}
	}

	private void Integrate(float dt)
	{
		for (var i = 0; i < UnitCount; i++)
		{
			ref var unit = ref _units[i];
			var r = MovementIntegrator.Step(unit.Position, unit.Velocity, unit.Facing, _desired[i], _config.Steering, dt);
			var before = unit.Position;
			var position = ClampToWalkable(before, r.Position);
			unit.Position = position;
			// A clamped unit's velocity is the step it really made (as MovementSystem does).
			unit.Velocity = position == r.Position ? r.Velocity : (position - before) * (1f / dt);
			unit.Facing = r.Facing;
		}
	}

	/// <summary>
	/// Keeps a step on walkable ground, the clamp_moves rule (C-07, M3-02) in pure C#: the straight step
	/// when every sample (every half cell) is walkable, else a slide along x only, then along y only,
	/// else the start. A start already off walkable ground is not held, so a unit can leave a cell
	/// that was blocked under it. Without navigation the step is kept.
	/// </summary>
	private Vec2 ClampToWalkable(Vec2 from, Vec2 to)
	{
		var nav = _config.Navigation;
		if (nav == null || to == from)
		{
			return to;
		}
		if (StepIsWalkable(nav, from, to) || !PointIsWalkable(nav, from))
		{
			return to;
		}
		var alongX = new Vec2(to.X, from.Y);
		if (StepIsWalkable(nav, from, alongX))
		{
			return alongX;
		}
		var alongY = new Vec2(from.X, to.Y);
		return StepIsWalkable(nav, from, alongY) ? alongY : from;
	}

	private static bool PointIsWalkable(NavigationWorld nav, Vec2 point) => nav.IsWalkable(nav.WorldToCell(point.X, point.Y));

	private static bool StepIsWalkable(NavigationWorld nav, Vec2 from, Vec2 to)
	{
		var spacing = Math.Max(0.001f, nav.CellSize * 0.5f);
		var samples = Math.Max(1, (int)Math.Ceiling((to - from).Length / spacing));
		for (var k = 1; k <= samples; k++)
		{
			var t = (float)k / samples;
			if (!PointIsWalkable(nav, new Vec2(from.X + (to.X - from.X) * t, from.Y + (to.Y - from.Y) * t)))
			{
				return false;
			}
		}
		return true;
	}

	private void PostStep()
	{
		var config = _config.Steering;
		for (var i = 0; i < UnitCount; i++)
		{
			ref var unit = ref _units[i];
			if (unit.Path is { } path && unit.Cursor == path.Length - 1
				&& (path[^1] - unit.Position).Length <= Math.Max(config.ArrivalTolerance, Vec2.Epsilon))
			{
				unit.Path = null;
			}
			_positions[i] = unit.Position;
			_velocities[i] = unit.Velocity;
		}
		Tick++;
	}

	private void Reserve(int capacity)
	{
		if (capacity <= _units.Length)
		{
			return;
		}
		var size = Math.Max(capacity, _units.Length * 2);
		Array.Resize(ref _units, size);
		Array.Resize(ref _ids, size);
		Array.Resize(ref _positions, size);
		Array.Resize(ref _velocities, size);
		Array.Resize(ref _desired, size);
	}
}
