namespace RTSFramework.Combat;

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
/// </summary>
public sealed class DamageSystem
{
	private readonly Dictionary<EntityId, DamageModel> _models = new();
	private readonly List<DamageApplied> _applied = new();
	private readonly List<EntityDestroyed> _destroyed = new();

	public int Count => _models.Count;

	/// <summary>Registers (or replaces) the model for <paramref name="id"/> and returns it.</summary>
	public DamageModel Register(EntityId id, int maxHealth, bool isRepairable = true)
	{
		var model = new DamageModel(maxHealth, isRepairable);
		_models[id] = model;
		return model;
	}

	public bool Unregister(EntityId id) => _models.Remove(id);

	public bool TryGetModel(EntityId id, out DamageModel model) => _models.TryGetValue(id, out model!);

	/// <summary>
	/// Applies damage to <paramref name="target"/>. Unknown targets are ignored (default result with
	/// nothing applied). <paramref name="source"/> is the attacker, or <see cref="EntityId.Invalid"/>.
	/// </summary>
	public DamageResult Apply(EntityId target, int amount) => Apply(target, amount, EntityId.Invalid);

	/// <inheritdoc cref="Apply(EntityId, int)"/>
	public DamageResult Apply(EntityId target, int amount, EntityId source)
	{
		if (!_models.TryGetValue(target, out var model))
		{
			return default;
		}
		var result = model.Apply(amount);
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
