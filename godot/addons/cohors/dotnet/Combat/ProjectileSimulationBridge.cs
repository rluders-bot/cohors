namespace RTSFramework.Combat;

using Godot;
using Godot.Collections;
using RTSFramework.Core;
using NumVector3 = System.Numerics.Vector3;

/// <summary>
/// GDScript-facing handle on one <see cref="ProjectileSimulation"/> (M6-03). The host pushes target
/// positions as data (<see cref="set_targets"/>), steps it, and reads states and events as packed arrays:
/// nothing here holds a Node, and the visual never calls into damage. Damage leaves through the
/// <c>damage_sink</c> callable: <c>func(target: int, amount: int, source: int, damage_type: StringName) -> int</c>
/// returning the health removed (a <c>DamageableComponent</c>, which resolves the damage type, or a C#
/// <c>DamageSystem</c> behind it). <c>amount</c> is the raw damage; the damage type is the name given to
/// <see cref="spawn_typed"/> (&amp;"" for untyped), carried by the bridge as an opaque id. A blast projectile
/// (<see cref="spawn_blast"/>, #341) hands its hit to an <see cref="AreaDamageBridge"/> instead
/// (<see cref="set_area_damage"/>), which damages every target in the area through its own sink.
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
		public readonly System.Collections.Generic.List<StringName> TypeNames = new() { new StringName("") };

		public int Apply(in DamageRequest request)
		{
			if (!IsSet)
			{
				return 0;
			}
			var type = TypeNames[request.Type.Value];
			return Callable.Call(request.Target.ToGodot(), request.Amount, request.Attacker.ToGodot(), type).AsInt32();
		}
	}

	// Blasts go to the AreaDamageBridge with the damage type name, which it maps to its own ids.
	private sealed class AreaSink : IAreaDamageSink
	{
		public AreaDamageBridge? Area;
		public System.Collections.Generic.List<StringName> TypeNames = null!;

		public AreaDamageResult Apply(in AreaDamageRequest request) =>
			Area == null ? default : Area.ApplyNamed(request, TypeNames[request.DamageType.Value]);
	}

	private readonly TargetTable _targets = new();
	private readonly CallableSink _sink = new();
	private readonly AreaSink _area = new();
	private readonly ProjectileSimulation _sim;
	private readonly System.Collections.Generic.Dictionary<StringName, DamageTypeId> _typeIds = new();

	public ProjectileSimulationBridge()
	{
		_area.TypeNames = _sink.TypeNames;
		_sim = new ProjectileSimulation(_targets, _sink, _area);
	}

	/// <summary>The area damage blasts go to (#341); null refuses <see cref="spawn_blast"/>.</summary>
	public void set_area_damage(AreaDamageBridge area) => _area.Area = area;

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

	/// <summary>Spawns an untyped projectile and returns its ID, or <c>EntityId.INVALID</c> for an invalid target.</summary>
	public long spawn(long source, long target, Vector3 start, int motion, float speed, float hitRadius,
		float lifetime, int damage, float arcHeight) =>
		spawn_typed(source, target, start, motion, speed, hitRadius, lifetime, damage, arcHeight, new StringName(""));

	/// <summary>
	/// <see cref="spawn"/> with a damage type: <paramref name="damageType"/> is handed back to the damage sink
	/// on a hit (&amp;"" = untyped).
	/// </summary>
	public long spawn_typed(long source, long target, Vector3 start, int motion, float speed, float hitRadius,
		float lifetime, int damage, float arcHeight, StringName damageType)
	{
		var targetId = EntityId.FromGodot(target);
		if (!targetId.IsValid)
		{
			return EntityId.Invalid.ToGodot();
		}
		var spec = new ProjectileSpec((ProjectileMotion)motion, speed, hitRadius, lifetime, damage, arcHeight,
			TypeIdOf(damageType));
		return _sim.Spawn(spec, new NumVector3(start.X, start.Y, start.Z), targetId, EntityId.FromGodot(source)).ToGodot();
	}

	/// <summary>
	/// <see cref="spawn_typed"/> with a blast (#341): on impact, <paramref name="damage"/> is applied as area
	/// damage around the target's ground position (x, z), shaped by <paramref name="blast"/> (the
	/// <see cref="AreaDamageBridge"/> area dictionary). <paramref name="sourceTeam"/> is the team an
	/// <c>"enemies"</c> blast spares. Returns <c>EntityId.INVALID</c> (with <c>push_error</c>) for an invalid
	/// target or blast, or without <see cref="set_area_damage"/>.
	/// </summary>
	public long spawn_blast(long source, int sourceTeam, long target, Vector3 start, int motion, float speed,
		float hitRadius, float lifetime, int damage, float arcHeight, StringName damageType, Dictionary blast)
	{
		var targetId = EntityId.FromGodot(target);
		if (!targetId.IsValid)
		{
			return EntityId.Invalid.ToGodot();
		}
		if (_area.Area == null)
		{
			GD.PushError("ProjectileSimulationBridge: spawn_blast needs set_area_damage first.");
			return EntityId.Invalid.ToGodot();
		}
		if (!AreaDamageBridge.TryParseArea(blast, out var effect))
		{
			return EntityId.Invalid.ToGodot();
		}
		var spec = new ProjectileSpec((ProjectileMotion)motion, speed, hitRadius, lifetime, damage, arcHeight,
			TypeIdOf(damageType), effect);
		return _sim.Spawn(spec, new NumVector3(start.X, start.Y, start.Z), targetId, EntityId.FromGodot(source), sourceTeam).ToGodot();
	}

	// Names become small ids in first-seen order; the sink maps them back. Only this bridge reads them.
	private DamageTypeId TypeIdOf(StringName name)
	{
		if (name == null || name.IsEmpty)
		{
			return DamageTypeId.Untyped;
		}
		if (!_typeIds.TryGetValue(name, out var id))
		{
			if (_sink.TypeNames.Count > ushort.MaxValue)
			{
				GD.PushWarning($"ProjectileSimulationBridge: too many damage type names; \"{name}\" is untyped.");
				return DamageTypeId.Untyped;
			}
			id = new DamageTypeId((ushort)_sink.TypeNames.Count);
			_sink.TypeNames.Add(name);
			_typeIds[name] = id;
		}
		return id;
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
