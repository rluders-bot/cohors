namespace RTSFramework.Gameplay;

using System;
using System.Collections.Generic;
using RTSFramework.Core;
using RTSFramework.Formation;

/// <summary>Where a squad delivers one member's share of an order (the command layer, C-06, or a test double).</summary>
public interface ISquadOrderSink
{
	/// <summary>Move <paramref name="member"/> to <paramref name="destination"/>.</summary>
	void Move(EntityId member, PlanePoint destination);

	/// <summary>Make <paramref name="member"/> attack <paramref name="target"/>.</summary>
	void Attack(EntityId member, EntityId target);
}

public readonly record struct SquadMemberAdded(int Squad, EntityId Member);
public readonly record struct SquadMemberRemoved(int Squad, EntityId Member);

/// <summary>The leader changed. <see cref="Leader"/> is <see cref="EntityId.Invalid"/> when the squad has none.</summary>
public readonly record struct SquadLeaderChanged(int Squad, EntityId Leader);

/// <summary>An order fanned out to <see cref="Recipients"/> live members.</summary>
public readonly record struct SquadOrderIssued(int Squad, string Kind, int Recipients);

/// <summary>
/// A squad (C-19, M6-06): a grouping layer over entity IDs. It owns membership, a leader and the
/// fan-out of one shared order to every live member; it does no movement, pathing or combat itself.
/// </summary>
public interface ISquad
{
	int Id { get; }
	IReadOnlyList<EntityId> Members { get; }

	/// <summary>The leader, or <see cref="EntityId.Invalid"/> when the squad is empty.</summary>
	EntityId Leader { get; }

	bool Add(EntityId member);
	bool Remove(EntityId member);
	bool Contains(EntityId member);

	/// <summary>Removes a destroyed member; re-elects the leader when it was the leader.</summary>
	bool NotifyDestroyed(EntityId member);

	/// <summary>Sends each live member to its slot; members without a slot go to <paramref name="anchor"/>. Returns the recipients.</summary>
	int IssueMove(ISquadOrderSink sink, PlanePoint anchor, IReadOnlyList<PlanePoint> slots, Func<EntityId, PlanePoint> positionOf);

	/// <summary>Orders every live member to attack <paramref name="target"/>. Returns the recipients.</summary>
	int IssueAttack(ISquadOrderSink sink, EntityId target);
}

/// <summary>
/// Default <see cref="ISquad"/>. Members keep join order, so the leader after a death is the earliest
/// remaining member: deterministic, no randomness. Formation placement reuses M3-07
/// (<see cref="FormationAssignment"/>); the caller supplies the world slots (for example from
/// <see cref="FormationAssignment.PlaceSlots"/>). Events are buffered for the host to drain.
/// </summary>
public sealed class Squad : ISquad
{
	private readonly List<EntityId> _members = new();
	private readonly Func<EntityId, bool> _isAlive;
	private readonly List<SquadMemberAdded> _added = new();
	private readonly List<SquadMemberRemoved> _removed = new();
	private readonly List<SquadLeaderChanged> _leader = new();
	private readonly List<SquadOrderIssued> _orders = new();

	/// <param name="isAlive">Liveness lookup (for example through the damage system); null treats every member as alive.</param>
	public Squad(int id, Func<EntityId, bool>? isAlive = null)
	{
		Id = id;
		_isAlive = isAlive ?? (_ => true);
	}

	public int Id { get; }
	public IReadOnlyList<EntityId> Members => _members;
	public EntityId Leader { get; private set; } = EntityId.Invalid;

	public IReadOnlyList<SquadMemberAdded> AddedEvents => _added;
	public IReadOnlyList<SquadMemberRemoved> RemovedEvents => _removed;
	public IReadOnlyList<SquadLeaderChanged> LeaderEvents => _leader;
	public IReadOnlyList<SquadOrderIssued> OrderEvents => _orders;

	public bool Contains(EntityId member) => _members.Contains(member);

	public bool Add(EntityId member)
	{
		if (!member.IsValid || _members.Contains(member))
		{
			return false;
		}
		_members.Add(member);
		_added.Add(new SquadMemberAdded(Id, member));
		if (!Leader.IsValid)
		{
			SetLeader(member);
		}
		return true;
	}

	public bool Remove(EntityId member)
	{
		if (!_members.Remove(member))
		{
			return false;
		}
		_removed.Add(new SquadMemberRemoved(Id, member));
		if (member == Leader)
		{
			SetLeader(FirstLive());
		}
		return true;
	}

	public bool NotifyDestroyed(EntityId member) => Remove(member);

	public int IssueMove(ISquadOrderSink sink, PlanePoint anchor, IReadOnlyList<PlanePoint> slots, Func<EntityId, PlanePoint> positionOf)
	{
		var live = LiveMembers();
		var ids = new long[live.Count];
		var positions = new PlanePoint[live.Count];
		for (var i = 0; i < live.Count; i++)
		{
			ids[i] = live[i].ToGodot();
			positions[i] = positionOf(live[i]);
		}
		var destination = new Dictionary<long, PlanePoint>();
		foreach (var a in FormationAssignment.Assign(ids, positions, slots, FormationAssignment.DefaultFacing))
		{
			destination[a.EntityId] = a.Position;
		}
		foreach (var member in live)
		{
			sink.Move(member, destination.TryGetValue(member.ToGodot(), out var point) ? point : anchor);
		}
		_orders.Add(new SquadOrderIssued(Id, "move", live.Count));
		return live.Count;
	}

	public int IssueAttack(ISquadOrderSink sink, EntityId target)
	{
		var live = LiveMembers();
		foreach (var member in live)
		{
			sink.Attack(member, target);
		}
		_orders.Add(new SquadOrderIssued(Id, "attack", live.Count));
		return live.Count;
	}

	/// <summary>Clears the buffered events once the host has delivered them.</summary>
	public void ClearEvents()
	{
		_added.Clear();
		_removed.Clear();
		_leader.Clear();
		_orders.Clear();
	}

	private List<EntityId> LiveMembers()
	{
		var live = new List<EntityId>(_members.Count);
		foreach (var member in _members)
		{
			if (_isAlive(member))
			{
				live.Add(member);
			}
		}
		return live;
	}

	private EntityId FirstLive()
	{
		foreach (var member in _members)
		{
			if (_isAlive(member))
			{
				return member;
			}
		}
		return EntityId.Invalid;
	}

	private void SetLeader(EntityId leader)
	{
		Leader = leader;
		_leader.Add(new SquadLeaderChanged(Id, leader));
	}
}
