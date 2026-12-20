using System;
using System.Collections.Generic;
using System.Linq;
using RTSFramework.Core;

namespace RTSFramework.Economy;

/// <summary>E-05: a collector took <see cref="Amount"/> from a node. Raised after the node changed.</summary>
public readonly record struct ResourceCollected(EntityId Node, string Type, int Amount, int Remaining, EntityId Collector);

/// <summary>E-05: a node reached zero. Raised exactly once per node, right after its last collection.</summary>
public readonly record struct ResourceDepleted(EntityId Node, string Type);

/// <summary>An amount of one resource type: a source's yield or a quantity it holds. Types are game-authored strings.</summary>
public readonly record struct ResourceQuantity(string Type, int Amount);

/// <summary>M11-03: how a source's quantities change over its lifetime. The economy never decides this by itself.</summary>
public enum SourcePolicy
{
	/// <summary>Only ever shrinks: a natural deposit that runs out, or a wreck. <see cref="ResourceEconomy.Replenish"/> is refused.</summary>
	Finite,
	/// <summary>The host refills it (<see cref="ResourceEconomy.Replenish"/>), never above the amount it was registered with.</summary>
	Renewable,
	/// <summary>The host refills it with no ceiling (a spawner, a trade route). The economy only does the accounting.</summary>
	ExternallyReplenished,
}

/// <summary>
/// ResourceEconomy (C-17, M6-04, M11-03): the authoritative amounts of resource sources, keyed by EntityId.
/// A source is an entity holding one or more resource quantities under a <see cref="SourcePolicy"/>; a classic
/// node is a single-type finite source (<see cref="AddNode"/>), salvage is a finite multi-type source the host
/// registers when it decides an entity leaves a wreck (<see cref="AddSalvage"/>). Every extraction, from either,
/// goes through the same path: it removes from the source and returns the amount actually taken (never more
/// than remains, never negative). Because every call mutates the source before it returns, two collectors can
/// never receive the same unit. Destroying an entity never creates a source: the host must register one.
/// Works for Node entities and simulation entities alike: it only needs an <see cref="EntityId"/>.
/// <para>
/// Removing a source (<see cref="RemoveNode"/>) drops what is left without events; later extractions give 0.
/// Depletion is raised once each time every quantity reaches zero; a replenishable source that is refilled
/// after depleting can deplete (and raise it) again.
/// </para>
/// </summary>
public sealed class ResourceEconomy
{
	private sealed class Node
	{
		public SourcePolicy Policy;
		public List<string> Types = new();
		public Dictionary<string, int> Amounts = new();
		public Dictionary<string, int> Ceilings = new();
		public bool Depleted;
		public long Revision;

		public int Total()
		{
			var sum = 0L;
			foreach (var amount in Amounts.Values)
			{
				sum += amount;
			}
			return (int)Math.Min(sum, int.MaxValue);
		}
	}

	private readonly Dictionary<EntityId, Node> _nodes = new();

	public event Action<ResourceCollected>? Collected;
	public event Action<ResourceDepleted>? Depleted;

	public int NodeCount => _nodes.Count;

	/// <summary>
	/// Registers a single-type finite node. Returns false for an invalid or already registered ID, an empty type
	/// or a negative amount. A node registered at 0 is depleted already and never emits <see cref="Depleted"/>.
	/// </summary>
	public bool AddNode(EntityId id, string type, int amount) =>
		AddSource(id, new[] { new ResourceQuantity(type, amount) }, SourcePolicy.Finite);

	/// <summary>
	/// Registers a source holding the given quantities. Returns false for an invalid or already registered ID, an
	/// empty list, an empty or repeated type or a negative amount. A source registered with everything at 0 is
	/// depleted already and never emits <see cref="Depleted"/>. The registered amounts are the ceiling of a
	/// <see cref="SourcePolicy.Renewable"/> source.
	/// </summary>
	public bool AddSource(EntityId id, IReadOnlyList<ResourceQuantity> quantities, SourcePolicy policy = SourcePolicy.Finite)
	{
		if (!id.IsValid || quantities.Count == 0 || _nodes.ContainsKey(id))
		{
			return false;
		}
		var node = new Node { Policy = policy };
		foreach (var quantity in quantities)
		{
			if (string.IsNullOrEmpty(quantity.Type) || quantity.Amount < 0 || node.Amounts.ContainsKey(quantity.Type))
			{
				return false;
			}
			node.Types.Add(quantity.Type);
			node.Amounts[quantity.Type] = quantity.Amount;
			node.Ceilings[quantity.Type] = quantity.Amount;
		}
		node.Depleted = node.Total() == 0;
		_nodes[id] = node;
		return true;
	}

	/// <summary>
	/// Salvage adapter: registers a finite source for a wreck with a host-chosen yield. The core never calls this
	/// on destruction. Zeroes in the yield are dropped; returns false (no source) when nothing positive is left.
	/// </summary>
	public bool AddSalvage(EntityId wreck, IReadOnlyList<ResourceQuantity> yield)
	{
		var kept = new List<ResourceQuantity>();
		foreach (var quantity in yield)
		{
			if (quantity.Amount > 0)
			{
				kept.Add(quantity);
			}
			else if (quantity.Amount < 0)
			{
				return false;
			}
		}
		return kept.Count > 0 && AddSource(wreck, kept, SourcePolicy.Finite);
	}

	public bool RemoveNode(EntityId id) => _nodes.Remove(id);

	public bool HasNode(EntityId id) => _nodes.ContainsKey(id);

	/// <summary>The unit left in the node (summed over its types); 0 for an unknown node.</summary>
	public int Remaining(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Total() : 0;

	/// <summary>The unit of <paramref name="type"/> left in the source; 0 for an unknown source or type.</summary>
	public int Remaining(EntityId id, string type) =>
		_nodes.TryGetValue(id, out var node) && node.Amounts.TryGetValue(type, out var amount) ? amount : 0;

	/// <summary>The node's (first) resource type, or "" for an unknown node.</summary>
	public string TypeOf(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Types[0] : "";

	/// <summary>The resource types a source holds, in registration order; empty for an unknown source.</summary>
	public IReadOnlyList<string> TypesOf(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Types : Array.Empty<string>();

	/// <summary>The source's policy; <see cref="SourcePolicy.Finite"/> for an unknown source.</summary>
	public SourcePolicy PolicyOf(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Policy : SourcePolicy.Finite;

	/// <summary>Counts every change of the source's amounts; -1 for an unknown source. For optimistic extraction.</summary>
	public long Revision(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Revision : -1;

	public bool IsDepleted(EntityId id) => _nodes.TryGetValue(id, out var node) && node.Depleted;

	/// <summary>
	/// Takes up to <paramref name="requested"/> of the node's first type and returns what it gave: the request
	/// when enough remains, the rest otherwise, 0 for zero, negative or unknown nodes and depleted nodes.
	/// </summary>
	public int Collect(EntityId node, int requested, EntityId collector = default) =>
		_nodes.TryGetValue(node, out var state) ? Extract(node, state, state.Types[0], requested, null, null, collector) : 0;

	/// <summary>Like <see cref="Collect(EntityId,int,EntityId)"/> for one named type of a multi-type source.</summary>
	public int Collect(EntityId node, string type, int requested, EntityId collector = default) =>
		_nodes.TryGetValue(node, out var state) ? Extract(node, state, type, requested, null, null, collector) : 0;

	/// <summary>
	/// Collects into a stock as one step: the amount is limited by the node and by the stock's room, and the
	/// node only loses what the stock accepted. Returns the amount moved.
	/// </summary>
	public int CollectInto(EntityId node, ResourceStock stock, int requested, EntityId collector = default) =>
		_nodes.TryGetValue(node, out var state) ? Extract(node, state, state.Types[0], requested, stock, null, collector) : 0;

	/// <summary>
	/// The extraction API for any source: moves up to <paramref name="requested"/> of <paramref name="type"/> into
	/// <paramref name="stock"/>, limited by the source and the stock's room, and the source loses exactly what the
	/// stock accepted (a full stock leaves the source untouched). When <paramref name="expectedRevision"/> is given
	/// and no longer matches <see cref="Revision"/>, nothing moves and 0 is returned.
	/// </summary>
	public int ExtractInto(EntityId source, string type, ResourceStock stock, int requested, EntityId collector = default, long? expectedRevision = null) =>
		_nodes.TryGetValue(source, out var state) ? Extract(source, state, type, requested, stock, expectedRevision, collector) : 0;

	/// <summary>
	/// Host-driven refill of a <see cref="SourcePolicy.Renewable"/> (capped at its registered amount) or
	/// <see cref="SourcePolicy.ExternallyReplenished"/> source. Returns what was added; 0 for finite or unknown
	/// sources. Refilling a depleted source re-arms <see cref="Depleted"/>.
	/// </summary>
	public int Replenish(EntityId source, string type, int amount)
	{
		if (amount <= 0 || !_nodes.TryGetValue(source, out var state) || state.Policy == SourcePolicy.Finite
			|| !state.Amounts.TryGetValue(type, out var current))
		{
			return 0;
		}
		var room = state.Policy == SourcePolicy.Renewable ? state.Ceilings[type] - current : int.MaxValue - current;
		var added = Math.Min(amount, Math.Max(room, 0));
		if (added <= 0)
		{
			return 0;
		}
		state.Amounts[type] = current + added;
		state.Revision++;
		state.Depleted = false;
		return added;
	}

	/// <summary>Empties the node; returns what it held. Emits Collected only for types that held something.</summary>
	public int Deplete(EntityId node, EntityId collector = default)
	{
		if (!_nodes.TryGetValue(node, out var state))
		{
			return 0;
		}
		var taken = 0;
		foreach (var type in state.Types.ToArray())
		{
			taken += Extract(node, state, type, state.Amounts[type], null, null, collector);
		}
		return taken;
	}

	private int Extract(EntityId id, Node state, string type, int requested, ResourceStock? stock, long? expectedRevision, EntityId collector)
	{
		if (requested <= 0 || !state.Amounts.TryGetValue(type, out var held) || held == 0
			|| (expectedRevision.HasValue && expectedRevision.Value != state.Revision))
		{
			return 0;
		}
		var amount = Math.Min(requested, held);
		if (stock != null)
		{
			// The stock decides what fits; the source loses exactly what it accepted, so nothing is lost or minted.
			amount = stock.Deposit(type, Math.Min(amount, stock.Room(type)));
			if (amount <= 0)
			{
				return 0;
			}
		}
		state.Amounts[type] = held - amount;
		state.Revision++;
		Collected?.Invoke(new ResourceCollected(id, type, amount, state.Amounts[type], collector.IsValid ? collector : EntityId.Invalid));
		if (!state.Depleted && state.Total() == 0)
		{
			state.Depleted = true;
			Depleted?.Invoke(new ResourceDepleted(id, type));
		}
		return amount;
	}
}
