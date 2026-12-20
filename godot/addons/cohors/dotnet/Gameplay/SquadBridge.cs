#pragma warning disable IDE1006 // Method and signal names are snake_case so GDScript can use them.
namespace RTSFramework.Gameplay;

using System.Collections.Generic;
using Godot;
using RTSFramework.Core;
using RTSFramework.Formation;

/// <summary>
/// GDScript-facing handle on one <see cref="Squad"/> (C-19, issue #211). All membership, leader and
/// fan-out rules stay in <see cref="Squad"/>; this class converts IDs and positions and turns the
/// buffered <c>Squad*</c> events into signals. Orders are delivered as <c>move_requested</c> /
/// <c>attack_requested</c> signals (one per live member), so the host decides how a member obeys.
/// </summary>
[GlobalClass]
public partial class SquadBridge : RefCounted
{
	[Signal] public delegate void member_addedEventHandler(long squad, long member);
	[Signal] public delegate void member_removedEventHandler(long squad, long member);
	/// <summary><c>leader</c> is <c>EntityId.INVALID</c> when the squad has none.</summary>
	[Signal] public delegate void leader_changedEventHandler(long squad, long leader);
	[Signal] public delegate void order_issuedEventHandler(long squad, string kind, int recipients);
	[Signal] public delegate void move_requestedEventHandler(long member, Vector2 destination);
	[Signal] public delegate void attack_requestedEventHandler(long member, long target);

	private readonly HashSet<EntityId> _down = new();
	private Squad _squad;

	public SquadBridge() => _squad = NewSquad(0);

	private sealed class SignalSink : ISquadOrderSink
	{
		private readonly SquadBridge _owner;
		public SignalSink(SquadBridge owner) => _owner = owner;

		public void Move(EntityId member, PlanePoint destination) =>
			_owner.EmitSignal(SignalName.move_requested, member.ToGodot(), new Vector2(destination.X, destination.Y));

		public void Attack(EntityId member, EntityId target) =>
			_owner.EmitSignal(SignalName.attack_requested, member.ToGodot(), target.ToGodot());
	}

	private Squad NewSquad(int id) => new(id, member => !_down.Contains(member));

	/// <summary>Starts an empty squad; every member counts as alive until <see cref="set_alive"/> says otherwise.</summary>
	public void configure(int id)
	{
		_down.Clear();
		_squad = NewSquad(id);
	}

	/// <summary>Marks a member alive or not; orders skip members that are not alive (liveness is the host's, for example from a damage model).</summary>
	public void set_alive(long member, bool alive)
	{
		var id = EntityId.FromGodot(member);
		if (alive)
		{
			_down.Remove(id);
		}
		else
		{
			_down.Add(id);
		}
	}

	public int get_id() => _squad.Id;
	public long get_leader() => _squad.Leader.ToGodot();
	public int get_size() => _squad.Members.Count;
	public bool contains(long member) => _squad.Contains(EntityId.FromGodot(member));

	/// <summary>Members in join order.</summary>
	public long[] get_members()
	{
		var members = new long[_squad.Members.Count];
		for (var i = 0; i < members.Length; i++)
		{
			members[i] = _squad.Members[i].ToGodot();
		}
		return members;
	}

	public bool add(long member) => Flush(_squad.Add(EntityId.FromGodot(member)));
	public bool remove(long member) => Flush(_squad.Remove(EntityId.FromGodot(member)));
	public bool notify_destroyed(long member) => Flush(_squad.NotifyDestroyed(EntityId.FromGodot(member)));

	/// <summary>
	/// Sends each live member to its slot (<paramref name="slots"/> are world points; members without a slot
	/// go to <paramref name="anchor"/>). <paramref name="positions"/> maps member ID to its Vector2 ground
	/// position (a missing member counts as the origin). Returns the recipients.
	/// </summary>
	public int issue_move(Vector2 anchor, Vector2[] slots, Godot.Collections.Dictionary positions)
	{
		var points = new PlanePoint[slots.Length];
		for (var i = 0; i < slots.Length; i++)
		{
			points[i] = new PlanePoint(slots[i].X, slots[i].Y);
		}
		var recipients = _squad.IssueMove(new SignalSink(this), new PlanePoint(anchor.X, anchor.Y), points, member =>
		{
			var key = member.ToGodot();
			var p = positions.TryGetValue(key, out var v) ? v.AsVector2() : Vector2.Zero;
			return new PlanePoint(p.X, p.Y);
		});
		Flush(true);
		return recipients;
	}

	/// <summary>Orders every live member to attack <paramref name="target"/>. Returns the recipients.</summary>
	public int issue_attack(long target)
	{
		var recipients = _squad.IssueAttack(new SignalSink(this), EntityId.FromGodot(target));
		Flush(true);
		return recipients;
	}

	/// <summary>Emits the buffered squad events as signals, in the order they are grouped, then clears them.</summary>
	private bool Flush(bool result)
	{
		var added = new List<SquadMemberAdded>(_squad.AddedEvents);
		var removed = new List<SquadMemberRemoved>(_squad.RemovedEvents);
		var leader = new List<SquadLeaderChanged>(_squad.LeaderEvents);
		var orders = new List<SquadOrderIssued>(_squad.OrderEvents);
		_squad.ClearEvents();
		foreach (var e in added)
		{
			EmitSignal(SignalName.member_added, e.Squad, e.Member.ToGodot());
		}
		foreach (var e in removed)
		{
			EmitSignal(SignalName.member_removed, e.Squad, e.Member.ToGodot());
		}
		foreach (var e in leader)
		{
			EmitSignal(SignalName.leader_changed, e.Squad, e.Leader.ToGodot());
		}
		foreach (var e in orders)
		{
			EmitSignal(SignalName.order_issued, e.Squad, e.Kind, e.Recipients);
		}
		return result;
	}
}
