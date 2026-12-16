#pragma warning disable IDE1006 // Contract method names are snake_case so GDScript can call them.
using System;
using Godot;
using RTSFramework.Core;
using RTSFramework.Movement;
using RTSFramework.Simulation;

namespace RTSFramework.Simulation.Hosting;

/// <summary>
/// The Node that hosts a <see cref="SimulationWorld"/> (C-12, M4-01) and the only place that knows
/// frame time: <c>_Process</c> feeds the delta to a <see cref="FixedStepAccumulator"/> and runs the
/// world that many fixed steps. The world itself never touches the SceneTree.
///
/// GDScript surface (batches only, ADR-009): <see cref="create_units"/> takes a PackedVector2Array
/// (3D callers pass x, z) and returns packed EntityIds; <see cref="submit_moves"/> and
/// <see cref="submit_stops"/> take packed ids; <see cref="get_snapshot"/> returns a
/// <see cref="SimulationSnapshotHandle"/>. Catch-up is capped (<see cref="MaxCatchUpSteps"/>) and reported
/// through <see cref="get_last_dropped_steps"/>, <see cref="get_total_dropped_steps"/> and the
/// <c>stepped</c> signal.
/// </summary>
[GlobalClass]
public partial class SimulationDriver : Node
{
	[Signal]
	public delegate void SteppedEventHandler(long tick, int stepsRun, int droppedSteps);

	private SimulationWorld? _world;
	private FixedStepAccumulator? _accumulator;

	[Export(PropertyHint.Range, "1,240,1")] public double TickRate { get; set; } = FixedStepAccumulator.DefaultTickRate;
	[Export(PropertyHint.Range, "1,30,1")] public int MaxCatchUpSteps { get; set; } = FixedStepAccumulator.DefaultMaxCatchUpSteps;

	/// <summary>Stops the automatic stepping from <c>_Process</c>; <see cref="step_once"/> still works.</summary>
	[Export] public bool Paused { get; set; }

	public SimulationWorld World => _world ??= CreateWorld(null);

	public FixedStepAccumulator Accumulator => _accumulator ??= new FixedStepAccumulator(TickRate, MaxCatchUpSteps);

	/// <summary>Replaces the world (before units exist) with one using <paramref name="config"/>; the tick rate comes from the config.</summary>
	public void Use(SimulationConfig config)
	{
		_world = CreateWorld(config);
		_accumulator = new FixedStepAccumulator(config.TickRate, MaxCatchUpSteps);
	}

	/// <summary>Binds a MovementProfile (or any Resource with its properties) as the steering configuration.</summary>
	public bool prepare(Resource? profile)
	{
		if (profile == null)
		{
			return false;
		}
		var steering = MovementBackend.ConfigFrom(profile);
		if (steering.Validate().Count > 0)
		{
			return false;
		}
		Use(new SimulationConfig { TickRate = TickRate, Steering = steering });
		return true;
	}

	public override void _Process(double delta)
	{
		if (Paused)
		{
			return;
		}
		var steps = Accumulator.Advance(delta);
		for (var i = 0; i < steps; i++)
		{
			World.Step();
		}
		if (steps > 0 || Accumulator.LastDroppedSteps > 0)
		{
			EmitSignal(SignalName.Stepped, (long)World.Tick, steps, Accumulator.LastDroppedSteps);
		}
	}

	/// <summary>Runs exactly one world step, regardless of frame time.</summary>
	public void step_once() => World.Step();

	public long get_tick() => (long)World.Tick;
	public int get_unit_count() => World.UnitCount;
	public double get_alpha() => Accumulator.Alpha;
	public int get_last_dropped_steps() => Accumulator.LastDroppedSteps;
	public long get_total_dropped_steps() => Accumulator.TotalDroppedSteps;
	public long get_rejected_commands() => World.RejectedCommands;

	/// <summary>The last step's time in milliseconds, one entry per stage in pipeline order.</summary>
	public double[] get_stage_milliseconds()
	{
		var result = new double[StageTimings.StageCount];
		for (var i = 0; i < result.Length; i++)
		{
			result[i] = World.LastTimings.Milliseconds((SimStage)i);
		}
		return result;
	}

	public long[] create_units(Vector2[] positions)
	{
		var points = new Vec2[positions.Length];
		for (var i = 0; i < points.Length; i++)
		{
			points[i] = new Vec2(positions[i].X, positions[i].Y);
		}
		var ids = World.CreateUnits(points);
		var result = new long[ids.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			result[i] = ids[i].ToGodot();
		}
		return result;
	}

	/// <summary>One move order per id/target pair. Mismatched sizes submit nothing and push an error.</summary>
	public bool submit_moves(long[] ids, Vector2[] targets)
	{
		if (ids.Length != targets.Length)
		{
			GD.PushError($"SimulationDriver.submit_moves: {ids.Length} ids but {targets.Length} targets");
			return false;
		}
		var commands = new SimCommand[ids.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			commands[i] = SimCommand.Move(EntityId.FromGodot(ids[i]), new Vec2(targets[i].X, targets[i].Y));
		}
		World.SubmitCommands(commands);
		return true;
	}

	public void submit_stops(long[] ids)
	{
		var commands = new SimCommand[ids.Length];
		for (var i = 0; i < ids.Length; i++)
		{
			commands[i] = SimCommand.Stop(EntityId.FromGodot(ids[i]));
		}
		World.SubmitCommands(commands);
	}

	/// <summary>A copy of the current state as packed arrays; independent of later steps.</summary>
	public SimulationSnapshotHandle get_snapshot()
	{
		var snapshot = World.GetSnapshot();
		var ids = new long[snapshot.Count];
		var positions = new Vector2[snapshot.Count];
		var velocities = new Vector2[snapshot.Count];
		for (var i = 0; i < snapshot.Count; i++)
		{
			ids[i] = snapshot.Ids[i].ToGodot();
			positions[i] = new Vector2(snapshot.Positions[i].X, snapshot.Positions[i].Y);
			velocities[i] = new Vector2(snapshot.Velocities[i].X, snapshot.Velocities[i].Y);
		}
		return new SimulationSnapshotHandle((long)snapshot.Tick, ids, positions, velocities);
	}

	private SimulationWorld CreateWorld(SimulationConfig? config) =>
		new(config ?? new SimulationConfig { TickRate = TickRate });
}

/// <summary>The GDScript read handle of one snapshot (temporary until M4-03): packed copies, one entry per unit in creation order.</summary>
public partial class SimulationSnapshotHandle : RefCounted
{
	private readonly long _tick;
	private readonly long[] _ids;
	private readonly Vector2[] _positions;
	private readonly Vector2[] _velocities;

	public SimulationSnapshotHandle()
	{
		_ids = Array.Empty<long>();
		_positions = Array.Empty<Vector2>();
		_velocities = Array.Empty<Vector2>();
	}

	public SimulationSnapshotHandle(long tick, long[] ids, Vector2[] positions, Vector2[] velocities)
	{
		_tick = tick;
		_ids = ids;
		_positions = positions;
		_velocities = velocities;
	}

	public long get_tick() => _tick;
	public int get_count() => _ids.Length;
	public long[] get_ids() => _ids;
	public Vector2[] get_positions() => _positions;
	public Vector2[] get_velocities() => _velocities;
}
