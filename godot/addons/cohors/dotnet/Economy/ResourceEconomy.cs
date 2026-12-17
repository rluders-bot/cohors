using System;
using System.Collections.Generic;
using RTSFramework.Core;

namespace RTSFramework.Economy;

/// <summary>E-05: a collector took <see cref="Amount"/> from a node. Raised after the node changed.</summary>
public readonly record struct ResourceCollected(EntityId Node, string Type, int Amount, int Remaining, EntityId Collector);

/// <summary>E-05: a node reached zero. Raised exactly once per node, right after its last collection.</summary>
public readonly record struct ResourceDepleted(EntityId Node, string Type);

/// <summary>
/// ResourceEconomy (C-17, M6-04): the authoritative amounts of resource nodes, keyed by EntityId. A node is
/// an entity with a resource type and an amount; collection removes from the node and returns the amount
/// actually taken (never more than remains, never negative). Because every call mutates the node before it
/// returns, two collectors can never receive the same unit. Works for Node entities and simulation
/// entities alike: it only needs an <see cref="EntityId"/>, not a scene node.
/// </summary>
public sealed class ResourceEconomy
{
	private sealed class Node
	{
		public string Type = "";
		public int Amount;
		public bool Depleted;
	}

	private readonly Dictionary<EntityId, Node> _nodes = new();

	public event Action<ResourceCollected>? Collected;
	public event Action<ResourceDepleted>? Depleted;

	public int NodeCount => _nodes.Count;

	/// <summary>
	/// Registers a node. Returns false for an invalid or already registered ID, an empty type or a negative
	/// amount. A node registered at 0 is depleted already and never emits <see cref="Depleted"/>.
	/// </summary>
	public bool AddNode(EntityId id, string type, int amount)
	{
		if (!id.IsValid || string.IsNullOrEmpty(type) || amount < 0 || _nodes.ContainsKey(id))
		{
			return false;
		}
		_nodes[id] = new Node { Type = type, Amount = amount, Depleted = amount == 0 };
		return true;
	}

	public bool RemoveNode(EntityId id) => _nodes.Remove(id);

	public bool HasNode(EntityId id) => _nodes.ContainsKey(id);

	/// <summary>The unit left in the node; 0 for an unknown node.</summary>
	public int Remaining(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Amount : 0;

	/// <summary>The node's resource type, or "" for an unknown node.</summary>
	public string TypeOf(EntityId id) => _nodes.TryGetValue(id, out var node) ? node.Type : "";

	public bool IsDepleted(EntityId id) => _nodes.TryGetValue(id, out var node) && node.Depleted;

	/// <summary>
	/// Takes up to <paramref name="requested"/> from the node and returns what it gave: the request when
	/// enough remains, the rest otherwise, 0 for zero, negative or unknown nodes and depleted nodes.
	/// </summary>
	public int Collect(EntityId node, int requested, EntityId collector = default)
	{
		if (requested <= 0 || !_nodes.TryGetValue(node, out var state) || state.Amount == 0)
		{
			return 0;
		}
		return Take(node, state, Math.Min(requested, state.Amount), collector);
	}

	/// <summary>
	/// Collects into a stock as one step: the amount is limited by the node and by the stock's room, and the
	/// node only loses what the stock accepted. Returns the amount moved.
	/// </summary>
	public int CollectInto(EntityId node, ResourceStock stock, int requested, EntityId collector = default)
	{
		if (requested <= 0 || !_nodes.TryGetValue(node, out var state) || state.Amount == 0)
		{
			return 0;
		}
		var moved = Math.Min(Math.Min(requested, state.Amount), stock.Room(state.Type));
		if (moved <= 0)
		{
			return 0;
		}
		stock.Deposit(state.Type, moved);
		return Take(node, state, moved, collector);
	}

	/// <summary>Empties the node; returns what it held. Emits Collected only when something was taken.</summary>
	public int Deplete(EntityId node, EntityId collector = default) =>
		_nodes.TryGetValue(node, out var state) ? Collect(node, state.Amount, collector) : 0;

	private int Take(EntityId id, Node state, int amount, EntityId collector)
	{
		state.Amount -= amount;
		Collected?.Invoke(new ResourceCollected(id, state.Type, amount, state.Amount, collector.IsValid ? collector : EntityId.Invalid));
		if (state.Amount == 0 && !state.Depleted)
		{
			state.Depleted = true;
			Depleted?.Invoke(new ResourceDepleted(id, state.Type));
		}
		return amount;
	}
}
