#pragma warning disable IDE1006 // Method and signal names are snake_case so GDScript can use them.
namespace RTSFramework.Gameplay;

using System.Collections.Generic;
using Godot;
using RTSFramework.Core;
using RTSFramework.Formation;

/// <summary>
/// GDScript-facing handle on one squad of a <see cref="SquadRegistry"/> (C-19, issue #211). Membership, leader
/// succession and fan-out rules stay in <see cref="SquadRegistry"/> and <see cref="SquadOrders"/>; this class
/// converts IDs and positions and turns the registry's membership events into signals. Orders are delivered as
/// <c>move_requested</c> / <c>attack_requested</c> signals (one per live member), so the host decides how a member obeys.
/// Each bridge owns a private registry, so the one-squad-per-entity rule holds inside one bridge only: two bridges
/// may hold the same entity. Hosts with several squads share one <see cref="SquadRegistry"/> from C#. A member
/// marked down by <c>set_alive</c> cannot lead and cannot join.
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
	private SquadRegistry _registry = new();
	private GodotObject? _channel;
	private Callable _listener;
	private SquadId _squad;
	private int _id;

	public SquadBridge()
	{
		_listener = Callable.From<GodotObject>(OnEntityEvent);
		Reset(0);
	}

	/// <summary>
	/// Despawn adapter: subscribes to an <c>EventChannel</c> (the one assigned to <c>EntityRegistry.events</c>) and
	/// removes a member when <c>entity_despawned</c> names it, so a despawned entity never leaves a stale membership.
	/// Returns false when the channel is null or refuses the subscription.
	/// </summary>
	public bool bind_entity_events(GodotObject channel)
	{
		unbind_entity_events();
		if (channel == null || !(bool)channel.Call("subscribe", _listener))
		{
			return false;
		}
		_channel = channel;
		return true;
	}

	public void unbind_entity_events()
	{
		if (_channel != null && GodotObject.IsInstanceValid(_channel))
		{
			_channel.Call("unsubscribe", _listener);
		}
		_channel = null;
	}

	private void OnEntityEvent(GodotObject gameEvent)
	{
		if ((StringName)gameEvent.Get("name") == "entity_despawned")
		{
			notify_destroyed((long)gameEvent.Get("subject"));
		}
	}

	private sealed class SignalSink : ISquadOrderSink
	{
		private readonly SquadBridge _owner;
		public SignalSink(SquadBridge owner) => _owner = owner;

		public bool Move(EntityId member, PlanePoint destination)
		{
			_owner.EmitSignal(SignalName.move_requested, member.ToGodot(), new Vector2(destination.X, destination.Y));
			return true;
		}

		public bool Attack(EntityId member, EntityId target)
		{
			_owner.EmitSignal(SignalName.attack_requested, member.ToGodot(), target.ToGodot());
			return true;
		}
	}

	private void Reset(int id)
	{
		_id = id;
		_registry = new SquadRegistry(IsAlive);
		_squad = _registry.Create();
		_registry.DrainEvents();
	}

	private bool IsAlive(EntityId member) => !_down.Contains(member);

	/// <summary>Starts an empty squad; every member counts as alive until <see cref="set_alive"/> says otherwise.</summary>
	public void configure(int id)
	{
		_down.Clear();
		Reset(id);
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

	private SquadSnapshot Current => _registry.Get(_squad)!;

	public int get_id() => _id;
	public long get_leader() => Current.Leader.ToGodot();
	public int get_size() => Current.Count;
	public bool contains(long member) => Current.Contains(EntityId.FromGodot(member));

	/// <summary>Members in join order.</summary>
	public long[] get_members()
	{
		var members = Current.Members;
		var result = new long[members.Count];
		for (var i = 0; i < result.Length; i++)
		{
			result[i] = members[i].Id.ToGodot();
		}
		return result;
	}

	public bool add(long member) => Flush(_registry.Add(_squad, EntityId.FromGodot(member)).Applied);
	public bool remove(long member) => Flush(_registry.Remove(_squad, EntityId.FromGodot(member)).Applied);
	public bool notify_destroyed(long member) => Flush(_registry.Despawn(EntityId.FromGodot(member)));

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
		var result = SquadOrders.Move(Current, IsAlive, new SignalSink(this), new PlanePoint(anchor.X, anchor.Y), points, member =>
		{
			var p = positions.TryGetValue(member.ToGodot(), out var v) ? v.AsVector2() : Vector2.Zero;
			return new PlanePoint(p.X, p.Y);
		});
		return Ordered(result);
	}

	/// <summary>Orders every live member to attack <paramref name="target"/>. Returns the recipients.</summary>
	public int issue_attack(long target) =>
		Ordered(SquadOrders.Attack(Current, IsAlive, new SignalSink(this), EntityId.FromGodot(target)));

	private int Ordered(SquadOrderResult result)
	{
		var recipients = result.Accepted.Count;
		EmitSignal(SignalName.order_issued, _id, result.Kind, recipients);
		return recipients;
	}

	/// <summary>Emits the registry's membership events as signals, in sequence order.</summary>
	private bool Flush(bool result)
	{
		foreach (var e in _registry.DrainEvents())
		{
			switch (e.Kind)
			{
				case SquadEventKind.MemberAdded:
					EmitSignal(SignalName.member_added, _id, e.Member.ToGodot());
					break;
				case SquadEventKind.MemberRemoved:
					EmitSignal(SignalName.member_removed, _id, e.Member.ToGodot());
					break;
				case SquadEventKind.LeaderChanged:
					EmitSignal(SignalName.leader_changed, _id, e.Member.ToGodot());
					break;
			}
		}
		return result;
	}
}
