namespace RTSFramework.Simulation;

using System;
using RTSFramework.Core;
using RTSFramework.Movement;
using RTSFramework.Navigation.Grid;

public enum SimCommandKind : byte
{
	/// <summary>Walk to <see cref="SimCommand.Target"/>.</summary>
	Move = 1,
	/// <summary>Drop the current order and decelerate.</summary>
	Stop = 2,
}

/// <summary>One order for one unit. Targets are ground-plane world units (3D callers use x, z).</summary>
public readonly record struct SimCommand(SimCommandKind Kind, EntityId Unit, Vec2 Target)
{
	public static SimCommand Move(EntityId unit, Vec2 target) => new(SimCommandKind.Move, unit, target);
	public static SimCommand Stop(EntityId unit) => new(SimCommandKind.Stop, unit, Vec2.Zero);
}

/// <summary>
/// World configuration. <see cref="Navigation"/> is injected (C-06): without it, a move order is a
/// straight line to the target. Unit state does not depend on the SceneTree.
/// </summary>
public sealed record SimulationConfig
{
	public double TickRate { get; init; } = FixedStepAccumulator.DefaultTickRate;
	public SteeringConfig Steering { get; init; } = SteeringConfig.Default;
	public NavigationWorld? Navigation { get; init; }
	/// <summary>Search budget for one path query; a query over budget leaves the unit without a path.</summary>
	public int PathBudget { get; init; } = 20_000;
}

/// <summary>The pipeline stages, in execution order.</summary>
public enum SimStage
{
	Commands = 0,
	NavigationIntent = 1,
	Steering = 2,
	Movement = 3,
	PostStep = 4,
}

/// <summary>Stopwatch ticks spent per stage (see <see cref="System.Diagnostics.Stopwatch.Frequency"/>).</summary>
public sealed class StageTimings
{
	public const int StageCount = 5;

	private readonly long[] _ticks = new long[StageCount];

	public long this[SimStage stage] => _ticks[(int)stage];

	public long Total
	{
		get
		{
			long sum = 0;
			foreach (var t in _ticks)
			{
				sum += t;
			}
			return sum;
		}
	}

	internal void Set(SimStage stage, long ticks) => _ticks[(int)stage] = ticks;

	internal void Add(StageTimings other)
	{
		for (var i = 0; i < StageCount; i++)
		{
			_ticks[i] += other._ticks[i];
		}
	}

	public double Milliseconds(SimStage stage) => this[stage] * 1000.0 / System.Diagnostics.Stopwatch.Frequency;
}

/// <summary>
/// A temporary read-only view of the world after a step (M4-03 replaces it with the double-buffered
/// snapshot). It aliases the world's arrays: valid only until the next <c>Step</c> or <c>CreateUnits</c>.
/// Entries are in unit creation order.
/// </summary>
public readonly struct SimulationSnapshot
{
	public SimulationSnapshot(ulong tick, int count, EntityId[] ids, Vec2[] positions, Vec2[] velocities)
	{
		Tick = tick;
		Count = count;
		_ids = ids;
		_positions = positions;
		_velocities = velocities;
	}

	private readonly EntityId[] _ids;
	private readonly Vec2[] _positions;
	private readonly Vec2[] _velocities;

	public ulong Tick { get; }
	public int Count { get; }
	public ReadOnlySpan<EntityId> Ids => _ids.AsSpan(0, Count);
	public ReadOnlySpan<Vec2> Positions => _positions.AsSpan(0, Count);
	public ReadOnlySpan<Vec2> Velocities => _velocities.AsSpan(0, Count);
}
