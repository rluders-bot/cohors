namespace RTSFramework.Combat;

using System;
using System.Collections.Generic;
using RTSFramework.Core;

/// <summary>E-04 <c>DamageApplied</c>: emitted once per application that removed health.</summary>
public readonly record struct DamageApplied(EntityId Target, EntityId Source, int Amount, int Overkill, int Remaining);

/// <summary>E-04 <c>EntityDestroyed</c>: emitted once, by the application that took health to zero.</summary>
public readonly record struct EntityDestroyed(EntityId Entity, EntityId Killer);

/// <summary>
/// How damage reaches a simulation entity (M6-01): simulation code calls
/// <see cref="Apply"/> with the target <see cref="EntityId"/>; the system looks up that entity's
/// <see cref="DamageModel"/> and appends E-04 events to a buffer the host drains after the tick
/// (and forwards to the event channel). Node entities reach the same model through
/// <see cref="DamageModelBridge"/>. Deterministic: no clocks, no randomness; events keep call order.
/// Every source (attack, projectile, ability, area) goes through <see cref="Apply"/> with a
/// <see cref="DamageRequest"/>, so the optional <see cref="Resolver"/> (#337) runs exactly once per request.
/// The system is also the armor-class registry: each registered entity has an <see cref="ArmorClassId"/>.
/// </summary>
public sealed class DamageSystem : IArmorClassSource, IProjectileDamageSink
{
	private readonly Dictionary<EntityId, DamageModel> _models = new();
	private readonly Dictionary<EntityId, ArmorClassId> _armor = new();
	private readonly List<DamageApplied> _applied = new();
	private readonly List<EntityDestroyed> _destroyed = new();

	public int Count => _models.Count;

	/// <summary>
	/// Turns a raw request into the health to remove, once, before the model subtracts it. Null (the
	/// default) applies the raw amount unchanged.
	/// </summary>
	public IDamageResolver? Resolver { get; set; }

	/// <summary>Registers (or replaces) the model and armor class for <paramref name="id"/> and returns the model.</summary>
	public DamageModel Register(EntityId id, int maxHealth, bool isRepairable = true, ArmorClassId armor = default)
	{
		var model = new DamageModel(maxHealth, isRepairable);
		_models[id] = model;
		SetArmorClass(id, armor);
		return model;
	}

	public bool Unregister(EntityId id)
	{
		_armor.Remove(id);
		return _models.Remove(id);
	}

	/// <summary>Changes the armor class of a registered entity. Returns false for an unknown entity.</summary>
	public bool SetArmorClass(EntityId id, ArmorClassId armor)
	{
		if (!_models.ContainsKey(id))
		{
			return false;
		}
		if (armor.IsNone)
		{
			_armor.Remove(id);
		}
		else
		{
			_armor[id] = armor;
		}
		return true;
	}

	/// <summary>The armor class given at registration; <see cref="ArmorClassId.None"/> for unknown entities.</summary>
	public ArmorClassId ArmorClassOf(EntityId id) => _armor.TryGetValue(id, out var armor) ? armor : ArmorClassId.None;

	public bool TryGetModel(EntityId id, out DamageModel model) => _models.TryGetValue(id, out model!);

	/// <summary>
	/// Resolves <paramref name="request"/> through <see cref="Resolver"/> (once) and applies the result to
	/// its target. Unknown targets are ignored (default result, the resolver is not called).
	/// <see cref="DamageRequest.Attacker"/> becomes the source of the E-04 events.
	/// </summary>
	public DamageResult Apply(in DamageRequest request)
	{
		if (!_models.TryGetValue(request.Target, out var model))
		{
			return default;
		}
		var target = request.Target;
		var source = request.Attacker;
		var result = model.Apply(Resolver == null ? request.Amount : Resolver.Resolve(request));
		if (result.Applied > 0)
		{
			_applied.Add(new DamageApplied(target, source, result.Applied, result.Overkill, result.Remaining));
		}
		if (result.Destroyed)
		{
			_destroyed.Add(new EntityDestroyed(target, source));
		}
		return result;
	}

	/// <summary>Deprecated: use <see cref="Apply(in DamageRequest)"/>. Sends an untyped <see cref="DamageSourceKind.Attack"/> request (resolved like any other).</summary>
	[Obsolete("Use Apply(in DamageRequest): it carries the damage type and source kind.")]
	public DamageResult Apply(EntityId target, int amount) =>
		Apply(new DamageRequest(EntityId.Invalid, target, amount, DamageTypeId.Untyped, DamageSourceKind.Attack));

	/// <inheritdoc cref="Apply(EntityId, int)"/>
	[Obsolete("Use Apply(in DamageRequest): it carries the damage type and source kind.")]
	public DamageResult Apply(EntityId target, int amount, EntityId source) =>
		Apply(new DamageRequest(source, target, amount, DamageTypeId.Untyped, DamageSourceKind.Attack));

	/// <summary>A projectile simulation can use the system as its sink: hits resolve like every other source.</summary>
	int IProjectileDamageSink.Apply(in DamageRequest request) => Apply(request).Applied;

	public int Repair(EntityId target, int amount) =>
		_models.TryGetValue(target, out var model) ? model.Repair(amount) : 0;

	public IReadOnlyList<DamageApplied> AppliedEvents => _applied;
	public IReadOnlyList<EntityDestroyed> DestroyedEvents => _destroyed;

	/// <summary>Clears both buffers once the host has delivered them.</summary>
	public void ClearEvents()
	{
		_applied.Clear();
		_destroyed.Clear();
	}
}
