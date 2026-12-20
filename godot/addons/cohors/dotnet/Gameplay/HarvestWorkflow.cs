namespace RTSFramework.Gameplay;

using System.Collections.Generic;
using RTSFramework.Core;
using RTSFramework.Economy;

/// <summary>Where a harvest workflow is. Advances only inside <see cref="HarvestWorkflow.Step"/>.</summary>
public enum HarvestPhase { Selecting, MovingToNode, Gathering, MovingToDropOff, Delivering, Done }

/// <summary>How a workflow ended (<see cref="HarvestWorkflow.Result"/>); <see cref="None"/> while it runs.</summary>
public enum HarvestResult
{
	None,
	/// <summary>The game's <see cref="IHarvestPolicy.ShouldContinue"/> said stop after a delivery.</summary>
	Completed,
	/// <summary>Cancelled by the caller; whatever was carried is still in <see cref="HarvestWorkflow.Carried"/>.</summary>
	Cancelled,
	/// <summary>No node is left (all depleted, destroyed or excluded) and nothing more can be gathered.</summary>
	NoNodeAvailable,
	/// <summary>Every candidate node was unreachable.</summary>
	NodeUnreachable,
	/// <summary>No valid drop-off exists, or every one was unreachable or full. The load is kept.</summary>
	NoDropOffAvailable,
}

public enum HarvestEventKind { NodeAssigned, Gathered, Delivered, Finished }

/// <summary>
/// A workflow event. Gathering and depletion are not repeated here: they are the economy's own E-05
/// events (<see cref="ResourceCollected"/>, <see cref="ResourceDepleted"/>), raised by <see cref="ResourceEconomy"/>.
/// </summary>
public readonly record struct HarvestEvent(HarvestEventKind Kind, EntityId Collector, EntityId Node, EntityId DropOff, string Type, int Amount, HarvestResult Result);

/// <summary>Movement and entity capability the workflow requests; it never moves or queries entities itself.</summary>
public interface IHarvestHost
{
	/// <summary>False for a destroyed or despawned entity.</summary>
	bool IsAlive(EntityId entity);

	/// <summary>Asks movement to take <paramref name="collector"/> to <paramref name="target"/>. False means unreachable.</summary>
	bool MoveTo(EntityId collector, EntityId target);

	/// <summary>Whether the collector is close enough to interact with <paramref name="target"/>.</summary>
	bool InRange(EntityId collector, EntityId target, float range);
}

/// <summary>Every game decision of the workflow. Nothing here assumes workers, gold or a town hall.</summary>
public interface IHarvestPolicy
{
	/// <summary>Picks a node, or <see cref="EntityId.Invalid"/>. <paramref name="excluded"/> holds nodes already found unreachable.</summary>
	EntityId SelectNode(EntityId collector, string carriedType, ISet<EntityId> excluded);

	/// <summary>The most the collector carries.</summary>
	int Capacity(EntityId collector);

	/// <summary>How much to take in one step; the workflow bounds it by free capacity and by the node.</summary>
	int CollectAmount(EntityId collector, EntityId node);

	float InteractionRange(EntityId collector, EntityId target);

	/// <summary>Picks a drop-off for <paramref name="type"/>, or <see cref="EntityId.Invalid"/>; skips <paramref name="excluded"/>.</summary>
	EntityId SelectDropOff(EntityId collector, string type, ISet<EntityId> excluded);

	/// <summary>The stock behind a drop-off, or null when it is not (or no longer) a valid target.</summary>
	ResourceStock? StockOf(EntityId dropOff, string type);

	/// <summary>Called after each delivery; false ends the workflow as <see cref="HarvestResult.Completed"/>.</summary>
	bool ShouldContinue(EntityId collector, int deliveries);
}

/// <summary>
/// The gather-and-deliver loop of one collector (M8-03): choose a node, move into range, collect a bounded
/// amount into the collector's load, move to a drop-off, deposit, then repeat or finish as the policy says.
/// It orchestrates only: amounts stay in <see cref="ResourceEconomy"/> and <see cref="ResourceStock"/>,
/// movement behind <see cref="IHarvestHost"/>. It has no scheduler dependency: a task wrapper calls
/// <see cref="Step"/> once per simulation tick, and maps <see cref="Result"/> to its terminal state.
/// <para>
/// Accounting: <see cref="Carried"/> is the only place a collected amount lives between node and stock.
/// A deposit subtracts exactly what the stock accepted, so a collector never deposits more than it carries
/// and a refused remainder is kept. <see cref="Cancel"/> and failures keep the load; the caller delivers it
/// through a new workflow (<see cref="Resume"/>) or <see cref="TakeCarried"/>s it.
/// </para>
/// </summary>
public sealed class HarvestWorkflow
{
	private readonly ResourceEconomy _economy;
	private readonly IHarvestHost _host;
	private readonly IHarvestPolicy _policy;
	private readonly HashSet<EntityId> _badNodes = new();
	private readonly HashSet<EntityId> _badDropOffs = new();
	private readonly List<HarvestEvent> _events = new();
	private bool _moving;
	// Set when no node is left but a load must still be delivered; the workflow then ends with this result.
	private HarvestResult _pendingEnd = HarvestResult.None;

	public HarvestWorkflow(EntityId collector, ResourceEconomy economy, IHarvestHost host, IHarvestPolicy policy)
	{
		Collector = collector;
		_economy = economy;
		_host = host;
		_policy = policy;
	}

	public EntityId Collector { get; }
	public HarvestPhase Phase { get; private set; } = HarvestPhase.Selecting;
	public HarvestResult Result { get; private set; } = HarvestResult.None;
	public bool IsDone => Phase == HarvestPhase.Done;
	public EntityId Node { get; private set; } = EntityId.Invalid;
	public EntityId DropOff { get; private set; } = EntityId.Invalid;

	/// <summary>What the collector holds, taken from a node and not yet in a stock.</summary>
	public int Carried { get; private set; }
	public string CarriedType { get; private set; } = "";
	public int Deliveries { get; private set; }

	/// <summary>Events since the last <see cref="DrainEvents"/>.</summary>
	public IReadOnlyList<HarvestEvent> Events => _events;

	public IReadOnlyList<HarvestEvent> DrainEvents()
	{
		var copy = _events.ToArray();
		_events.Clear();
		return copy;
	}

	/// <summary>
	/// Points the collector at <paramref name="node"/> (reassignment). The load is kept; a load of another
	/// type is delivered first. Ignored once the workflow is done.
	/// </summary>
	public bool Assign(EntityId node)
	{
		if (IsDone || !IsGatherable(node))
		{
			return false;
		}
		_badNodes.Clear();
		_pendingEnd = HarvestResult.None;
		SetNode(node);
		_moving = false;
		Phase = Carried > 0 && CarriedType != _economy.TypeOf(node) ? HarvestPhase.MovingToDropOff : HarvestPhase.MovingToNode;
		return true;
	}

	/// <summary>Stops the workflow. The load stays in <see cref="Carried"/>: nothing is deposited or dropped.</summary>
	public void Cancel() => Finish(HarvestResult.Cancelled);

	/// <summary>Hands the load to the caller (for example to drop it elsewhere) and empties it.</summary>
	public int TakeCarried(out string type)
	{
		type = CarriedType;
		var amount = Carried;
		Carried = 0;
		CarriedType = "";
		return amount;
	}

	/// <summary>Restarts a done workflow, keeping its load, so a failed or cancelled run can be retried.</summary>
	public void Resume()
	{
		if (!IsDone)
		{
			return;
		}
		Result = HarvestResult.None;
		Phase = Carried > 0 ? HarvestPhase.MovingToDropOff : HarvestPhase.Selecting;
		_badNodes.Clear();
		_badDropOffs.Clear();
		_pendingEnd = HarvestResult.None;
		_moving = false;
	}

	/// <summary>Advances one simulation tick. Returns true while the workflow is still running.</summary>
	public bool Step()
	{
		if (IsDone)
		{
			return false;
		}
		if (!_host.IsAlive(Collector))
		{
			Finish(HarvestResult.Cancelled);
			return false;
		}
		switch (Phase)
		{
			case HarvestPhase.Selecting: Select(); break;
			case HarvestPhase.MovingToNode: MoveToNode(); break;
			case HarvestPhase.Gathering: Gather(); break;
			case HarvestPhase.MovingToDropOff: MoveToDropOff(); break;
			case HarvestPhase.Delivering: Deliver(); break;
		}
		return !IsDone;
	}

	private bool IsGatherable(EntityId node) =>
		node.IsValid && _economy.HasNode(node) && !_economy.IsDepleted(node) && _host.IsAlive(node);

	private void SetNode(EntityId node)
	{
		Node = node;
		_events.Add(new HarvestEvent(HarvestEventKind.NodeAssigned, Collector, node, EntityId.Invalid, _economy.TypeOf(node), 0, HarvestResult.None));
	}

	private void Select()
	{
		// A node the policy offers but that is depleted or destroyed is skipped, not an unreachable one.
		var skipped = new HashSet<EntityId>(_badNodes);
		var node = _policy.SelectNode(Collector, CarriedType, skipped);
		while (node.IsValid && !skipped.Contains(node) && !IsGatherable(node))
		{
			skipped.Add(node);
			node = _policy.SelectNode(Collector, CarriedType, skipped);
		}
		if (node.IsValid && !skipped.Contains(node))
		{
			SetNode(node);
			_moving = false;
			Phase = Carried > 0 && CarriedType != _economy.TypeOf(node) ? HarvestPhase.MovingToDropOff : HarvestPhase.MovingToNode;
			return;
		}
		// Nothing to gather: deliver what is held first, then end with the reason.
		var reason = _badNodes.Count > 0 ? HarvestResult.NodeUnreachable : HarvestResult.NoNodeAvailable;
		if (Carried > 0)
		{
			_pendingEnd = reason;
			_moving = false;
			Phase = HarvestPhase.MovingToDropOff;
			return;
		}
		Finish(reason);
	}

	private void MoveToNode()
	{
		if (!IsGatherable(Node))
		{
			Phase = HarvestPhase.Selecting;
			return;
		}
		if (_host.InRange(Collector, Node, _policy.InteractionRange(Collector, Node)))
		{
			Phase = HarvestPhase.Gathering;
			return;
		}
		if (!_moving)
		{
			_moving = true;
			if (!_host.MoveTo(Collector, Node))
			{
				_badNodes.Add(Node);
				_moving = false;
				Phase = HarvestPhase.Selecting;
			}
		}
	}

	private void Gather()
	{
		if (!IsGatherable(Node))
		{
			Phase = HarvestPhase.Selecting;
			return;
		}
		var room = _policy.Capacity(Collector) - Carried;
		var got = room > 0 ? _economy.Collect(Node, System.Math.Min(_policy.CollectAmount(Collector, Node), room), Collector) : 0;
		if (got > 0)
		{
			CarriedType = _economy.TypeOf(Node);
			Carried += got;
			_events.Add(new HarvestEvent(HarvestEventKind.Gathered, Collector, Node, EntityId.Invalid, CarriedType, got, HarvestResult.None));
		}
		if (_policy.Capacity(Collector) - Carried <= 0)
		{
			_moving = false;
			Phase = HarvestPhase.MovingToDropOff;
		}
		else if (!IsGatherable(Node))
		{
			Phase = HarvestPhase.Selecting;
		}
	}

	private void MoveToDropOff()
	{
		if (Carried <= 0)
		{
			Phase = HarvestPhase.Selecting;
			return;
		}
		if (!DropOff.IsValid || _badDropOffs.Contains(DropOff) || _policy.StockOf(DropOff, CarriedType) == null)
		{
			DropOff = _policy.SelectDropOff(Collector, CarriedType, _badDropOffs);
			_moving = false;
			if (!DropOff.IsValid || _badDropOffs.Contains(DropOff) || _policy.StockOf(DropOff, CarriedType) == null)
			{
				DropOff = EntityId.Invalid;
				Finish(HarvestResult.NoDropOffAvailable);
				return;
			}
		}
		if (_host.InRange(Collector, DropOff, _policy.InteractionRange(Collector, DropOff)))
		{
			Phase = HarvestPhase.Delivering;
			return;
		}
		if (!_moving)
		{
			_moving = true;
			if (!_host.MoveTo(Collector, DropOff))
			{
				_badDropOffs.Add(DropOff);
				_moving = false;
			}
		}
	}

	private void Deliver()
	{
		var stock = _policy.StockOf(DropOff, CarriedType);
		if (stock == null)
		{
			_badDropOffs.Add(DropOff);
			_moving = false;
			Phase = HarvestPhase.MovingToDropOff;
			return;
		}
		var accepted = stock.Deposit(CarriedType, Carried);
		if (accepted > 0)
		{
			Carried -= accepted;
			_events.Add(new HarvestEvent(HarvestEventKind.Delivered, Collector, Node, DropOff, CarriedType, accepted, HarvestResult.None));
		}
		if (Carried > 0)
		{
			// The stock was full: keep the remainder and look for another drop-off.
			_badDropOffs.Add(DropOff);
			_moving = false;
			Phase = HarvestPhase.MovingToDropOff;
			return;
		}
		CarriedType = "";
		_badDropOffs.Clear();
		Deliveries++;
		if (_pendingEnd != HarvestResult.None)
		{
			Finish(_pendingEnd);
			return;
		}
		if (!_policy.ShouldContinue(Collector, Deliveries))
		{
			Finish(HarvestResult.Completed);
			return;
		}
		_moving = false;
		Phase = HarvestPhase.Selecting;
	}

	private void Finish(HarvestResult result)
	{
		Result = result;
		Phase = HarvestPhase.Done;
		_events.Add(new HarvestEvent(HarvestEventKind.Finished, Collector, Node, DropOff, CarriedType, Carried, result));
	}
}
