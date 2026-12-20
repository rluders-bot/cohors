namespace RTSFramework.Gameplay;

using System;
using System.Collections.Generic;
using RTSFramework.Core;

/// <summary>What the host wants a contained entity to be while inside. The core only reports it; it never removes the entity from the simulation.</summary>
public enum OccupantMode
{
	/// <summary>The occupant keeps being simulated (a garrisoned unit that can still shoot, for example).</summary>
	Active,

	/// <summary>The host's systems should skip the occupant (cargo). It stays in the world and keeps its identity and ownership.</summary>
	Suspended,
}

/// <summary>What happens to the occupants when their container is destroyed.</summary>
public enum ContainerDestroyedOutcome
{
	/// <summary>Occupants leave the relationship alive; the host places them (game-specific).</summary>
	Eject,

	/// <summary>Occupants are lost with the container; the host destroys them (the registry cascades the notification).</summary>
	Destroy,
}

/// <summary>Host-authored capacity and acceptance policy of one container (M9-02).</summary>
public interface IContainmentRules
{
	int Capacity { get; }
	OccupantMode OccupantMode { get; }
	ContainerDestroyedOutcome OnContainerDestroyed { get; }

	/// <summary>Eligibility (ownership, faction, size...). Called after the registry's own checks and before any mutation.</summary>
	bool Accepts(EntityId container, EntityId occupant);
}

/// <summary>Default <see cref="IContainmentRules"/>: fixed values plus an optional acceptance callback.</summary>
public sealed class ContainmentRules : IContainmentRules
{
	public int Capacity { get; init; }
	public OccupantMode OccupantMode { get; init; } = OccupantMode.Active;
	public ContainerDestroyedOutcome OnContainerDestroyed { get; init; } = ContainerDestroyedOutcome.Eject;
	public Func<EntityId, EntityId, bool>? Acceptance { get; init; }

	public bool Accepts(EntityId container, EntityId occupant) => Acceptance == null || Acceptance(container, occupant);
}

public enum ContainmentResult
{
	Ok,
	UnknownContainer,
	StaleContainer,
	StaleOccupant,
	SelfContainment,
	AlreadyContained,
	WouldCreateCycle,
	CapacityExceeded,
	Rejected,
	NotContained,
	DuplicateInBatch,

	/// <summary>An all-or-nothing batch was not applied because another item failed.</summary>
	BatchAborted,
}

public enum ContainmentEventKind
{
	Entered,
	Exited,

	/// <summary>Forced removal (host request or container destroyed with <see cref="ContainerDestroyedOutcome.Eject"/>).</summary>
	Ejected,

	/// <summary>Moved atomically between containers: <see cref="ContainmentEvent.Container"/> is the source, <see cref="ContainmentEvent.Other"/> the destination.</summary>
	Transferred,

	OccupantDestroyed,

	/// <summary>The container was destroyed (<see cref="ContainmentEvent.Occupant"/> is invalid); its occupants follow as events.</summary>
	ContainerDestroyed,

	/// <summary>The occupant is lost with its destroyed container (<see cref="ContainerDestroyedOutcome.Destroy"/>); the host destroys it.</summary>
	OccupantLost,
}

public readonly record struct ContainmentEvent(ContainmentEventKind Kind, EntityId Container, EntityId Occupant, EntityId Other);

/// <summary>An immutable copy of one container's state; later changes do not affect it.</summary>
public sealed record ContainerSnapshot(
	EntityId Container,
	int Capacity,
	OccupantMode OccupantMode,
	IReadOnlyList<EntityId> Occupants);

/// <summary>
/// Containment (M9-02): an explicit container-to-occupant relationship over entity IDs, separate
/// from squads. It owns membership and nothing else: it never touches SimulationWorld, positions,
/// ownership or Nodes (parenting is an adapter concern). Every operation validates before it mutates,
/// so enter, exit and transfer are atomic; the registry is single-threaded, so same-tick attempts are
/// serialised in call order and capacity cannot be exceeded. Occupants keep join order. Events are
/// buffered for the host to drain, and each transition emits exactly once.
/// </summary>
public sealed class ContainmentRegistry
{
	private sealed class Container
	{
		public IContainmentRules Rules = null!;
		public readonly List<EntityId> Occupants = new();
	}

	private readonly Dictionary<EntityId, Container> _containers = new();
	private readonly List<EntityId> _containerOrder = new();
	private readonly Dictionary<EntityId, EntityId> _containerOf = new();
	private readonly List<ContainmentEvent> _events = new();
	private readonly Func<EntityId, bool> _isAlive;

	/// <param name="isAlive">Liveness lookup (read-only entity lookup, stale IDs are not alive); null treats every valid ID as alive.</param>
	public ContainmentRegistry(Func<EntityId, bool>? isAlive = null)
	{
		_isAlive = isAlive ?? (id => id.IsValid);
	}

	public IReadOnlyList<ContainmentEvent> Events => _events;

	/// <summary>Clears the buffered events once the host has delivered them.</summary>
	public void ClearEvents() => _events.Clear();

	/// <summary>Registers a container. Returns false for an invalid, stale or already registered ID, or negative capacity.</summary>
	public bool RegisterContainer(EntityId container, IContainmentRules rules)
	{
		if (!container.IsValid || !_isAlive(container) || _containers.ContainsKey(container) || rules.Capacity < 0)
		{
			return false;
		}
		_containers.Add(container, new Container { Rules = rules });
		_containerOrder.Add(container);
		return true;
	}

	public bool IsContainer(EntityId id) => _containers.ContainsKey(id);

	public bool IsContained(EntityId occupant) => _containerOf.ContainsKey(occupant);

	/// <summary>The container holding <paramref name="occupant"/>, or <see cref="EntityId.Invalid"/>.</summary>
	public EntityId ContainerOf(EntityId occupant) => _containerOf.TryGetValue(occupant, out var c) ? c : EntityId.Invalid;

	/// <summary>True when the occupant is inside a container whose rules suspend it; hosts use this to skip it.</summary>
	public bool IsSuspended(EntityId occupant) =>
		_containerOf.TryGetValue(occupant, out var c) && _containers[c].Rules.OccupantMode == OccupantMode.Suspended;

	/// <summary>An immutable snapshot, or null for an unknown container.</summary>
	public ContainerSnapshot? Snapshot(EntityId container)
	{
		if (!_containers.TryGetValue(container, out var state))
		{
			return null;
		}
		return new ContainerSnapshot(container, state.Rules.Capacity, state.Rules.OccupantMode, state.Occupants.ToArray());
	}

	/// <summary>Immutable snapshots of every container, in registration order.</summary>
	public IReadOnlyList<ContainerSnapshot> SnapshotAll()
	{
		var all = new List<ContainerSnapshot>(_containerOrder.Count);
		foreach (var id in _containerOrder)
		{
			all.Add(Snapshot(id)!);
		}
		return all.ToArray();
	}

	public ContainmentResult Enter(EntityId container, EntityId occupant)
	{
		var result = ValidateEnter(container, occupant, 0, null);
		if (result == ContainmentResult.Ok)
		{
			AddOccupant(container, occupant);
			Emit(ContainmentEventKind.Entered, container, occupant);
		}
		return result;
	}

	/// <summary>
	/// Enters <paramref name="occupants"/> in order and returns one result per item. With
	/// <paramref name="allOrNothing"/> nothing changes unless every item is valid (capacity counts the whole batch).
	/// </summary>
	public ContainmentResult[] EnterBatch(EntityId container, IReadOnlyList<EntityId> occupants, bool allOrNothing = false)
	{
		var results = new ContainmentResult[occupants.Count];
		var pending = new List<EntityId>(occupants.Count);
		var seen = new HashSet<EntityId>();
		var failed = false;
		for (var i = 0; i < occupants.Count; i++)
		{
			results[i] = seen.Add(occupants[i])
				? ValidateEnter(container, occupants[i], pending.Count, pending)
				: ContainmentResult.DuplicateInBatch;
			if (results[i] == ContainmentResult.Ok)
			{
				pending.Add(occupants[i]);
			}
			else
			{
				failed = true;
			}
		}
		if (allOrNothing && failed)
		{
			for (var i = 0; i < results.Length; i++)
			{
				if (results[i] == ContainmentResult.Ok)
				{
					results[i] = ContainmentResult.BatchAborted;
				}
			}
			return results;
		}
		foreach (var occupant in pending)
		{
			AddOccupant(container, occupant);
			Emit(ContainmentEventKind.Entered, container, occupant);
		}
		return results;
	}

	/// <summary>A voluntary exit. Returns <see cref="ContainmentResult.NotContained"/> when the entity is not inside anything.</summary>
	public ContainmentResult Exit(EntityId occupant)
	{
		if (!_containerOf.TryGetValue(occupant, out var container))
		{
			return ContainmentResult.NotContained;
		}
		RemoveOccupant(container, occupant);
		Emit(ContainmentEventKind.Exited, container, occupant);
		return ContainmentResult.Ok;
	}

	public ContainmentResult[] ExitBatch(IReadOnlyList<EntityId> occupants)
	{
		var results = new ContainmentResult[occupants.Count];
		for (var i = 0; i < occupants.Count; i++)
		{
			results[i] = Exit(occupants[i]);
		}
		return results;
	}

	/// <summary>Forced ejection of one occupant (host request). Same state change as <see cref="Exit"/>, reported as <see cref="ContainmentEventKind.Ejected"/>.</summary>
	public ContainmentResult Eject(EntityId occupant)
	{
		if (!_containerOf.TryGetValue(occupant, out var container))
		{
			return ContainmentResult.NotContained;
		}
		RemoveOccupant(container, occupant);
		Emit(ContainmentEventKind.Ejected, container, occupant);
		return ContainmentResult.Ok;
	}

	/// <summary>Forced ejection of every occupant, in join order. Returns how many left.</summary>
	public int EjectAll(EntityId container)
	{
		if (!_containers.TryGetValue(container, out var state))
		{
			return 0;
		}
		var count = state.Occupants.Count;
		foreach (var occupant in state.Occupants.ToArray())
		{
			Eject(occupant);
		}
		return count;
	}

	/// <summary>Moves an occupant to another container atomically: on any failure it stays where it was.</summary>
	public ContainmentResult Transfer(EntityId occupant, EntityId destination)
	{
		if (!_containerOf.TryGetValue(occupant, out var source))
		{
			return ContainmentResult.NotContained;
		}
		if (source == destination)
		{
			return ContainmentResult.AlreadyContained;
		}
		var result = ValidateEnter(destination, occupant, 0, null, ignoreMembership: true);
		if (result != ContainmentResult.Ok)
		{
			return result;
		}
		RemoveOccupant(source, occupant);
		AddOccupant(destination, occupant);
		_events.Add(new ContainmentEvent(ContainmentEventKind.Transferred, source, occupant, destination));
		return ContainmentResult.Ok;
	}

	/// <summary>
	/// The entity was destroyed. As an occupant it leaves its container (<see cref="ContainmentEventKind.OccupantDestroyed"/>);
	/// as a container it is unregistered and its occupants are ejected or lost per its rules. Returns false when the
	/// ID was unknown, so repeated notifications are no-ops (exactly once).
	/// </summary>
	public bool NotifyDestroyed(EntityId id)
	{
		var known = false;
		if (_containerOf.TryGetValue(id, out var parent))
		{
			RemoveOccupant(parent, id);
			Emit(ContainmentEventKind.OccupantDestroyed, parent, id);
			known = true;
		}
		if (_containers.TryGetValue(id, out var state))
		{
			_containers.Remove(id);
			_containerOrder.Remove(id);
			Emit(ContainmentEventKind.ContainerDestroyed, id, EntityId.Invalid);
			var lose = state.Rules.OnContainerDestroyed == ContainerDestroyedOutcome.Destroy;
			foreach (var occupant in state.Occupants)
			{
				_containerOf.Remove(occupant);
			}
			foreach (var occupant in state.Occupants)
			{
				Emit(lose ? ContainmentEventKind.OccupantLost : ContainmentEventKind.Ejected, id, occupant);
				if (lose)
				{
					NotifyDestroyed(occupant);
				}
			}
			known = true;
		}
		return known;
	}

	/// <summary>Removes every registered container and occupant that is no longer alive (stale IDs). Returns how many IDs were removed.</summary>
	public int Sweep()
	{
		var dead = new List<EntityId>();
		foreach (var id in _containerOrder)
		{
			if (!_isAlive(id))
			{
				dead.Add(id);
			}
		}
		foreach (var kv in _containerOf)
		{
			if (!_isAlive(kv.Key))
			{
				dead.Add(kv.Key);
			}
		}
		var removed = 0;
		foreach (var id in dead)
		{
			if (NotifyDestroyed(id))
			{
				removed++;
			}
		}
		return removed;
	}

	private ContainmentResult ValidateEnter(EntityId container, EntityId occupant, int pendingCount, List<EntityId>? pending, bool ignoreMembership = false)
	{
		if (!_containers.TryGetValue(container, out var state))
		{
			return ContainmentResult.UnknownContainer;
		}
		if (!_isAlive(container))
		{
			return ContainmentResult.StaleContainer;
		}
		if (!occupant.IsValid || !_isAlive(occupant))
		{
			return ContainmentResult.StaleOccupant;
		}
		if (occupant == container)
		{
			return ContainmentResult.SelfContainment;
		}
		if (!ignoreMembership && _containerOf.ContainsKey(occupant))
		{
			return ContainmentResult.AlreadyContained;
		}
		if (Encloses(occupant, container))
		{
			return ContainmentResult.WouldCreateCycle;
		}
		if (state.Occupants.Count + pendingCount >= state.Rules.Capacity)
		{
			return ContainmentResult.CapacityExceeded;
		}
		return state.Rules.Accepts(container, occupant) ? ContainmentResult.Ok : ContainmentResult.Rejected;
	}

	/// <summary>True when <paramref name="outer"/> is (transitively) inside <paramref name="inner"/>.</summary>
	private bool Encloses(EntityId inner, EntityId outer)
	{
		var current = outer;
		while (_containerOf.TryGetValue(current, out var parent))
		{
			if (parent == inner)
			{
				return true;
			}
			current = parent;
		}
		return false;
	}

	private void AddOccupant(EntityId container, EntityId occupant)
	{
		_containers[container].Occupants.Add(occupant);
		_containerOf[occupant] = container;
	}

	private void RemoveOccupant(EntityId container, EntityId occupant)
	{
		_containers[container].Occupants.Remove(occupant);
		_containerOf.Remove(occupant);
	}

	private void Emit(ContainmentEventKind kind, EntityId container, EntityId occupant) =>
		_events.Add(new ContainmentEvent(kind, container, occupant, EntityId.Invalid));
}
