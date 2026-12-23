namespace RTSFramework.Combat;

using System;
using System.Collections.Generic;
using System.Numerics;
using RTSFramework.Core;
using RTSFramework.Movement;
using RTSFramework.Simulation;

/// <summary>
/// Reads where a projectile's target is. Positions are simulation space: X and Z are the ground plane,
/// Y is height (the same axes the presentation adapters use). Returns false when the target is dead or
/// gone. Backed by a snapshot or a plain table, never by a Node, so the simulation stays Node-free.
/// </summary>
public interface IProjectileTargetView
{
	bool TryGetPosition(EntityId target, out Vector3 position);
}

/// <summary>
/// Where a hit goes: the damage model (C-16). Receives one <see cref="DamageSourceKind.Projectile"/>
/// request (raw damage and type of the spec) and returns the health actually removed. The projectile never
/// touches health itself; the host wires this to a <see cref="DamageSystem"/> (which implements it and
/// resolves the request once) or to a Node entity's component.
/// </summary>
public interface IProjectileDamageSink
{
	int Apply(in DamageRequest request);
}

/// <summary>How a projectile ended.</summary>
public enum ProjectileOutcome
{
	/// <summary>Reached the target; damage was handed to the sink (the area sink for a blast).</summary>
	Hit = 0,

	/// <summary>Lifetime ran out before reaching the target; no damage.</summary>
	Timeout = 1,

	/// <summary>The target died or disappeared in flight; no damage.</summary>
	TargetLost = 2,
}

/// <summary>
/// An effect for presentation: a projectile ended at <see cref="Position"/> (hit, timeout or lost).
/// <see cref="Applied"/> is the health removed; for a blast, the total over every target it hit.
/// </summary>
public readonly record struct ProjectileEvent(
	ProjectileOutcome Outcome,
	EntityId Projectile,
	EntityId Source,
	EntityId Target,
	Vector3 Position,
	int Applied);

/// <summary>One live projectile as presentation reads it: this tick and the previous one, for interpolation.</summary>
public readonly record struct ProjectileState(
	EntityId Id,
	Vector3 Position,
	Vector3 PreviousPosition,
	float Facing,
	EntityId Source,
	EntityId Target);

/// <summary>
/// The projectile simulation (C-16, M6-03): spawn, travel, hit test, timeout and resolution through the
/// damage sink. Pure managed code: no Godot types and no Node references, so 2D and 3D share it and the
/// visual only follows <see cref="States"/>. Hit resolution uses the ground plane (X, Z) only; height is
/// presentation, so a 2D and a 3D world resolve identically. Deterministic: no clocks, no randomness.
/// Any number of projectiles may share one target <see cref="EntityId"/>; the target is only a key into
/// the <see cref="IProjectileTargetView"/>. A projectile whose spec has a <see cref="ProjectileSpec.Blast"/>
/// hands its hit to the <see cref="IAreaDamageSink"/> (#341) instead: area damage centred on the target's
/// ground position, sparing the source's team unless the blast hits all teams.
/// </summary>
public sealed class ProjectileSimulation
{
	private sealed class Live
	{
		public EntityId Id;
		public EntityId Source;
		public int SourceTeam;
		public EntityId Target;
		public ProjectileSpec Spec;
		public Vector3 Position;
		public Vector3 Previous;
		public Vector3 Start;
		public float Facing;
		public float Age;
		public float Travelled;
		public bool Cancelled;
	}

	private readonly EntityIdAllocator _ids = new();
	private readonly List<Live> _live = new();
	private readonly List<Live> _batch = new();
	private readonly List<ProjectileEvent> _events = new();
	private readonly List<ProjectileState> _states = new();
	private readonly IProjectileTargetView _targets;
	private readonly IProjectileDamageSink _damage;
	private readonly IAreaDamageSink? _area;

	/// <param name="area">Where blasts go (#341), usually an <see cref="AreaDamage"/> over the same damage sink; null refuses blast specs.</param>
	public ProjectileSimulation(IProjectileTargetView targets, IProjectileDamageSink damage, IAreaDamageSink? area = null)
	{
		_targets = targets ?? throw new ArgumentNullException(nameof(targets));
		_damage = damage ?? throw new ArgumentNullException(nameof(damage));
		_area = area;
	}

	public int Count => _live.Count;

	/// <summary>Hit, timeout and lost events, in resolution order. The host drains them with <see cref="ClearEvents"/>.</summary>
	public IReadOnlyList<ProjectileEvent> Events => _events;

	/// <summary>Live projectiles in spawn order; rebuilt by every <see cref="Step"/> and <see cref="Spawn"/>.</summary>
	public IReadOnlyList<ProjectileState> States => _states;

	public void ClearEvents() => _events.Clear();

	/// <summary>
	/// Starts a projectile at <paramref name="start"/> aimed at <paramref name="target"/>. Returns its ID.
	/// <paramref name="sourceTeam"/> is the team a blast spares (<see cref="AreaTeamFilter.EnemiesOnly"/>).
	/// </summary>
	/// <exception cref="InvalidOperationException">The spec has a blast and the simulation has no area sink.</exception>
	public EntityId Spawn(in ProjectileSpec spec, Vector3 start, EntityId target, EntityId source, int sourceTeam = AreaDamage.NoTeam)
	{
		if (spec.Blast.IsArea && _area == null)
		{
			throw new InvalidOperationException("a projectile with a blast needs an IAreaDamageSink");
		}
		var live = new Live
		{
			Id = _ids.Allocate(),
			Source = source,
			SourceTeam = sourceTeam,
			Target = target,
			Spec = spec,
			Position = start,
			Previous = start,
			Start = start,
		};
		_live.Add(live);
		_states.Add(new ProjectileState(live.Id, live.Position, live.Previous, live.Facing, live.Source, live.Target));
		return live.Id;
	}

	/// <summary>Cancels a projectile without damage or event (for example when its owner is removed).</summary>
	public bool Cancel(EntityId id)
	{
		for (int i = 0; i < _live.Count; i++)
		{
			if (_live[i].Id == id)
			{
				_live[i].Cancelled = true;
				_live.RemoveAt(i);
				_ids.Free(id);
				RebuildStates();
				return true;
			}
		}
		return false;
	}

	/// <summary>Advances every projectile by <paramref name="dt"/> seconds, in spawn order.</summary>
	public void Step(float dt)
	{
		// Iterate a snapshot: the damage sink may cancel projectiles (this one or others) mid-step, which
		// would shift list indexes. Cancelled ones are flagged and skipped; none is advanced twice or skipped.
		_batch.Clear();
		_batch.AddRange(_live);
		foreach (var p in _batch)
		{
			if (p.Cancelled)
			{
				continue;
			}
			if (Advance(p, dt, out var outcome, out int applied))
			{
				_events.Add(new ProjectileEvent(outcome, p.Id, p.Source, p.Target, p.Position, applied));
				if (!p.Cancelled)
				{
					_live.Remove(p);
					_ids.Free(p.Id);
				}
			}
		}
		_batch.Clear();
		RebuildStates();
	}

	// Returns true when the projectile ended this step.
	private bool Advance(Live p, float dt, out ProjectileOutcome outcome, out int applied)
	{
		applied = 0;
		p.Previous = p.Position;
		p.Age += dt;

		if (!_targets.TryGetPosition(p.Target, out var target))
		{
			outcome = ProjectileOutcome.TargetLost;
			return true;
		}

		float dx = target.X - p.Position.X;
		float dz = target.Z - p.Position.Z;
		float distance = MathF.Sqrt(dx * dx + dz * dz);
		float step = p.Spec.Motion == ProjectileMotion.Instant ? distance : p.Spec.Speed * dt;

		if (distance <= p.Spec.HitRadius + step)
		{
			// Reached (or would pass) the target this step: snap onto it so a fast projectile cannot tunnel.
			p.Position = new Vector3(target.X, target.Y, target.Z);
			p.Facing = MathF.Atan2(dx, dz);
			applied = p.Spec.Blast.IsArea
				? _area!.Apply(new AreaDamageRequest(p.Source, p.SourceTeam, new Vec2(target.X, target.Z), p.Spec.Damage,
					p.Spec.DamageType, p.Spec.Blast)).Applied
				: _damage.Apply(new DamageRequest(p.Source, p.Target, p.Spec.Damage, p.Spec.DamageType, DamageSourceKind.Projectile));
			outcome = ProjectileOutcome.Hit;
			return true;
		}

		float t = step / distance;
		float x = p.Position.X + dx * t;
		float z = p.Position.Z + dz * t;
		p.Travelled += step;
		float remaining = distance - step;
		float progress = p.Travelled / (p.Travelled + remaining);
		float y = p.Start.Y + (target.Y - p.Start.Y) * progress;
		if (p.Spec.Motion == ProjectileMotion.Arcing)
		{
			y += p.Spec.ArcHeight * 4f * progress * (1f - progress);
		}
		p.Position = new Vector3(x, y, z);
		p.Facing = MathF.Atan2(dx, dz);

		if (p.Spec.Lifetime > 0f && p.Age >= p.Spec.Lifetime)
		{
			outcome = ProjectileOutcome.Timeout;
			return true;
		}
		outcome = default;
		return false;
	}

	private void RebuildStates()
	{
		_states.Clear();
		foreach (var p in _live)
		{
			_states.Add(new ProjectileState(p.Id, p.Position, p.Previous, p.Facing, p.Source, p.Target));
		}
	}
}
