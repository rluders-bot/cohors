#pragma warning disable IDE1006 // Contract method names are snake_case so GDScript can call them.
using Godot;
using RTSFramework.Core;

namespace RTSFramework.Production;

/// <summary>
/// GDScript-facing handle on one <see cref="ProductionQueue"/> (C-18, M6-05). Items are opaque
/// integer handles: the GDScript side keeps what each handle means (a PackedScene) and spawns it when
/// <c>completed</c> fires. This class never instantiates a scene. Signals mirror E-06 and fire once per
/// event, in queue order.
/// </summary>
[GlobalClass]
public partial class ProductionModel : RefCounted
{
	[Signal] public delegate void queuedEventHandler(long handle, int index);
	[Signal] public delegate void startedEventHandler(long handle);
	[Signal] public delegate void progressEventHandler(long handle, double progress);
	[Signal] public delegate void completedEventHandler(long handle);

	private ProductionQueue _queue;

	public ProductionModel()
	{
		_queue = new ProductionQueue(EntityId.Invalid, null, OnEvent);
	}

	/// <summary>Sets the producer and rules; replaces any queued items. Returns false for bad rules.</summary>
	public bool configure(long producer, int max_queue_size, double cancel_refund_fraction)
	{
		var policy = new ProductionPolicy { MaxQueueSize = max_queue_size, CancelRefundFraction = cancel_refund_fraction };
		if (policy.Validate().Length > 0)
		{
			GD.PushWarning($"ProductionModel: {policy.Validate()}");
			return false;
		}
		_queue = new ProductionQueue(EntityId.FromGodot(producer), policy, OnEvent);
		return true;
	}

	/// <summary>Queues an item. False (with a warning) when the queue is full or the item is invalid.</summary>
	public bool enqueue(long handle, string kind, double duration_seconds, long cost)
	{
		var status = _queue.Enqueue(new ProductionItem((int)handle, kind, duration_seconds, cost));
		switch (status)
		{
			case EnqueueStatus.Full:
				GD.PushWarning("Production queue is full.");
				return false;
			case EnqueueStatus.InvalidItem:
				GD.PushWarning("Production item has an invalid duration or cost.");
				return false;
			default:
				return true;
		}
	}

	/// <summary>Advances the item in progress; returns items completed.</summary>
	public int advance(double seconds) => _queue.Advance(seconds);

	/// <summary>Cancels the item at <paramref name="index"/> (0 = in progress); returns the refund amount, -1 when no such item.</summary>
	public long cancel(int index)
	{
		var result = _queue.Cancel(index);
		return result.Cancelled ? result.RefundAmount : -1;
	}

	public long clear() => _queue.Clear();
	public int get_count() => _queue.Count;
	public int get_max_size() => _queue.MaxQueueSize;
	public bool is_full() => _queue.IsFull;
	public bool is_empty() => _queue.IsEmpty;
	public bool is_producing() => _queue.IsProducing;
	public double get_progress() => _queue.Progress;

	/// <summary>Handle at <paramref name="index"/>, or -1.</summary>
	public long get_handle(int index) => index >= 0 && index < _queue.Count ? _queue[index].Handle : -1;

	private void OnEvent(in ProductionEvent e)
	{
		switch (e.Kind)
		{
			case ProductionEventKind.Queued:
				EmitSignal(SignalName.queued, e.Item.Handle, e.Index);
				break;
			case ProductionEventKind.Started:
				EmitSignal(SignalName.started, e.Item.Handle);
				break;
			case ProductionEventKind.Progress:
				EmitSignal(SignalName.progress, e.Item.Handle, e.Progress);
				break;
			case ProductionEventKind.Completed:
				EmitSignal(SignalName.completed, e.Item.Handle);
				break;
		}
	}
}
