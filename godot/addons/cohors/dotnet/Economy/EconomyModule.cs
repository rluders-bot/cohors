#pragma warning disable IDE1006 // Method names are snake_case so GDScript can call them.
using Godot;
using RTSFramework.Core;

namespace RTSFramework.Economy;

/// <summary>
/// The Godot face of <see cref="ResourceEconomy"/> (C-17, M6-04). GDScript (CollectableComponent) creates
/// one by path, registers nodes with their packed EntityId and connects the two signals, which carry the
/// E-05 payloads. Stocks are created here and addressed by an int handle.
/// </summary>
public partial class EconomyModule : RefCounted
{
	[Signal] public delegate void resource_collectedEventHandler(long node, string type, int amount, int remaining, long collector);

	[Signal] public delegate void resource_depletedEventHandler(long node, string type);

	private readonly ResourceEconomy _economy = new();
	private readonly System.Collections.Generic.List<ResourceStock> _stocks = new();

	public EconomyModule()
	{
		_economy.Collected += e => EmitSignal(SignalName.resource_collected, e.Node.ToGodot(), e.Type, e.Amount, e.Remaining, e.Collector.ToGodot());
		_economy.Depleted += e => EmitSignal(SignalName.resource_depleted, e.Node.ToGodot(), e.Type);
	}

	public bool add_node(long id, string type, int amount) => _economy.AddNode(EntityId.FromGodot(id), type, amount);

	public bool remove_node(long id) => _economy.RemoveNode(EntityId.FromGodot(id));

	public bool has_node(long id) => _economy.HasNode(EntityId.FromGodot(id));

	public int remaining(long id) => _economy.Remaining(EntityId.FromGodot(id));

	public string type_of(long id) => _economy.TypeOf(EntityId.FromGodot(id));

	public bool is_depleted(long id) => _economy.IsDepleted(EntityId.FromGodot(id));

	public int collect(long node, int requested, long collector) =>
		_economy.Collect(EntityId.FromGodot(node), requested, EntityId.FromGodot(collector));

	public int deplete(long node, long collector) =>
		_economy.Deplete(EntityId.FromGodot(node), EntityId.FromGodot(collector));

	/// <summary>Creates a stock and returns its handle.</summary>
	public int create_stock(int capacity)
	{
		_stocks.Add(new ResourceStock(capacity < 0 ? ResourceStock.Unlimited : capacity));
		return _stocks.Count - 1;
	}

	public int stock_amount(int stock, string type) => Stock(stock)?.Amount(type) ?? 0;

	public int deposit(int stock, string type, int amount) => Stock(stock)?.Deposit(type, amount) ?? 0;

	public int withdraw(int stock, string type, int amount) => Stock(stock)?.Withdraw(type, amount) ?? 0;

	public int collect_into(long node, int stock, int requested, long collector) =>
		Stock(stock) is { } s ? _economy.CollectInto(EntityId.FromGodot(node), s, requested, EntityId.FromGodot(collector)) : 0;

	private ResourceStock? Stock(int handle) => handle >= 0 && handle < _stocks.Count ? _stocks[handle] : null;
}
