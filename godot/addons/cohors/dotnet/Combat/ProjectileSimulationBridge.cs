namespace RTSFramework.Combat;

using Godot;
using Godot.Collections;
using RTSFramework.Core;
using NumVector3 = System.Numerics.Vector3;

/// <summary>
/// GDScript-facing handle on one <see cref="ProjectileSimulation"/> (M6-03). The host pushes target
/// positions as data (<see cref="set_targets"/>), steps it, and reads states and events as packed arrays:
/// nothing here holds a Node, and the visual never calls into damage. Damage leaves through the
/// <c>damage_sink</c> callable: <c>func(target: int, amount: int, source: int) -> int</c> returning the
/// health removed (a <c>DamageableComponent</c> or a C# <c>DamageSystem</c> behind it).
/// </summary>
[GlobalClass]
public partial class ProjectileSimulationBridge : RefCounted
{
	private sealed class TargetTable : IProjectileTargetView
	{
		public readonly System.Collections.Generic.Dictionary<EntityId, NumVector3> Positions = new();

		public bool TryGetPosition(EntityId target, out NumVector3 position) =>
			Positions.TryGetValue(target, out position);
	}

	private sealed class CallableSink : IProjectileDamageSink
	{
		public Callable Callable;
		public bool IsSet;

		public int Apply(EntityId target, int amount, EntityId source)
		{
			if (!IsSet)
			{
				return 0;
			}
			return Callable.Call(target.ToGodot(), amount, source.ToGodot()).AsInt32();
		}
	}

	private readonly TargetTable _targets = new();
	private readonly CallableSink _sink = new();
	private readonly ProjectileSimulation _sim;

	public ProjectileSimulationBridge()
	{
		_sim = new ProjectileSimulation(_targets, _sink);
	}

	public int count => _sim.Count;

	public void set_damage_sink(Callable sink)
	{
		_sink.Callable = sink;
		_sink.IsSet = true;
	}

	/// <summary>Replaces the live target table. An ID missing from it counts as dead or gone.</summary>
	public void set_targets(long[] ids, Vector3[] positions)
	{
		_targets.Positions.Clear();
		int n = System.Math.Min(ids.Length, positions.Length);
		for (int i = 0; i < n; i++)
		{
			var p = positions[i];
			_targets.Positions[EntityId.FromGodot(ids[i])] = new NumVector3(p.X, p.Y, p.Z);
		}
	}

	/// <summary>Spawns a projectile and returns its ID, or <c>EntityId.INVALID</c> for an invalid target.</summary>
	public long spawn(long source, long target, Vector3 start, int motion, float speed, float hitRadius,
		float lifetime, int damage, float arcHeight)
	{
		var targetId = EntityId.FromGodot(target);
		if (!targetId.IsValid)
		{
			return EntityId.Invalid.ToGodot();
		}
		var spec = new ProjectileSpec((ProjectileMotion)motion, speed, hitRadius, lifetime, damage, arcHeight);
		return _sim.Spawn(spec, new NumVector3(start.X, start.Y, start.Z), targetId, EntityId.FromGodot(source)).ToGodot();
	}

	public bool cancel(long id) => _sim.Cancel(EntityId.FromGodot(id));

	public void step(double dt) => _sim.Step((float)dt);

	/// <summary>
	/// Live projectiles as parallel packed arrays: <c>ids</c>, <c>positions</c>, <c>previous</c>,
	/// <c>facings</c>, in spawn order.
	/// </summary>
	public Dictionary get_states()
	{
		var states = _sim.States;
		var ids = new long[states.Count];
		var positions = new Vector3[states.Count];
		var previous = new Vector3[states.Count];
		var facings = new float[states.Count];
		for (int i = 0; i < states.Count; i++)
		{
			var s = states[i];
			ids[i] = s.Id.ToGodot();
			positions[i] = new Vector3(s.Position.X, s.Position.Y, s.Position.Z);
			previous[i] = new Vector3(s.PreviousPosition.X, s.PreviousPosition.Y, s.PreviousPosition.Z);
			facings[i] = s.Facing;
		}
		return new Dictionary { ["ids"] = ids, ["positions"] = positions, ["previous"] = previous, ["facings"] = facings };
	}

	/// <summary>
	/// Returns and clears the end-of-flight effects: <c>outcome</c> ("hit", "timeout", "target_lost"),
	/// <c>projectile</c>, <c>source</c>, <c>target</c>, <c>position</c>, <c>applied</c>.
	/// </summary>
	public Godot.Collections.Array<Dictionary> drain_events()
	{
		var result = new Godot.Collections.Array<Dictionary>();
		foreach (var e in _sim.Events)
		{
			result.Add(new Dictionary
			{
				["outcome"] = e.Outcome switch
				{
					ProjectileOutcome.Hit => "hit",
					ProjectileOutcome.Timeout => "timeout",
					_ => "target_lost",
				},
				["projectile"] = e.Projectile.ToGodot(),
				["source"] = e.Source.ToGodot(),
				["target"] = e.Target.ToGodot(),
				["position"] = new Vector3(e.Position.X, e.Position.Y, e.Position.Z),
				["applied"] = e.Applied,
			});
		}
		_sim.ClearEvents();
		return result;
	}
}
