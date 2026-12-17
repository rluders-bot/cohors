namespace RTSFramework.Tests;

using System.Collections.Generic;
using GdUnit4;
using RTSFramework.Core;
using RTSFramework.Economy;
using static GdUnit4.Assertions;

/// <summary>M6-04: ResourceEconomy and ResourceStock (C-17) and the E-05 events.</summary>
[TestSuite]
public class ResourceEconomyTest
{
	private static readonly EntityId Node = new(1, 1);
	private static readonly EntityId Other = new(2, 1);
	private static readonly EntityId WorkerA = new(10, 1);
	private static readonly EntityId WorkerB = new(11, 1);

	private static ResourceEconomy Make(int amount = 100, string type = "gold")
	{
		var economy = new ResourceEconomy();
		economy.AddNode(Node, type, amount);
		return economy;
	}

	[TestCase]
	public void PartialCollectionReturnsTheRequestedAmount()
	{
		var economy = Make();
		AssertThat(economy.Collect(Node, 30)).IsEqual(30);
		AssertThat(economy.Remaining(Node)).IsEqual(70);
		AssertThat(economy.IsDepleted(Node)).IsFalse();
	}

	[TestCase]
	public void ExactDepletionEmptiesTheNode()
	{
		var economy = Make();
		AssertThat(economy.Collect(Node, 100)).IsEqual(100);
		AssertThat(economy.Remaining(Node)).IsEqual(0);
		AssertThat(economy.IsDepleted(Node)).IsTrue();
	}

	[TestCase]
	public void OverCollectionReturnsOnlyWhatRemains()
	{
		var economy = Make(40);
		AssertThat(economy.Collect(Node, 1000)).IsEqual(40);
		AssertThat(economy.Collect(Node, 1)).IsEqual(0);
	}

	[TestCase]
	public void ZeroNegativeAndUnknownRequestsGiveNothing()
	{
		var economy = Make();
		AssertThat(economy.Collect(Node, 0)).IsEqual(0);
		AssertThat(economy.Collect(Node, -5)).IsEqual(0);
		AssertThat(economy.Collect(Other, 5)).IsEqual(0);
		AssertThat(economy.Remaining(Node)).IsEqual(100);
	}

	[TestCase]
	public void InvalidNodesAreRejected()
	{
		var economy = new ResourceEconomy();
		AssertThat(economy.AddNode(EntityId.Invalid, "gold", 5)).IsFalse();
		AssertThat(economy.AddNode(Node, "", 5)).IsFalse();
		AssertThat(economy.AddNode(Node, "gold", -1)).IsFalse();
		AssertThat(economy.AddNode(Node, "gold", 5)).IsTrue();
		AssertThat(economy.AddNode(Node, "wood", 9)).IsFalse();
		AssertThat(economy.TypeOf(Node)).IsEqual("gold");
	}

	[TestCase]
	public void TwoCollectorsNeverGetTheSameUnit()
	{
		var economy = Make(100);
		var a = economy.Collect(Node, 70, WorkerA);
		var b = economy.Collect(Node, 70, WorkerB);
		AssertThat(a).IsEqual(70);
		AssertThat(b).IsEqual(30);
		AssertThat(a + b).IsEqual(100);
		AssertThat(economy.Collect(Node, 1, WorkerA)).IsEqual(0);
	}

	[TestCase]
	public void CollectedEventCarriesIdTypeAmountAndCollector()
	{
		var economy = Make(100, "wood");
		var events = new List<ResourceCollected>();
		economy.Collected += events.Add;
		economy.Collect(Node, 30, WorkerA);
		AssertThat(events.Count).IsEqual(1);
		AssertThat(events[0]).IsEqual(new ResourceCollected(Node, "wood", 30, 70, WorkerA));
		economy.Collect(Node, 0);
		AssertThat(events.Count).IsEqual(1);
	}

	[TestCase]
	public void DepletedEmitsOnceAfterTheLastCollection()
	{
		var economy = Make(50);
		var order = new List<string>();
		economy.Collected += e => order.Add($"collected:{e.Amount}");
		economy.Depleted += e => order.Add($"depleted:{e.Node}");
		economy.Collect(Node, 20);
		economy.Collect(Node, 30);
		economy.Collect(Node, 10);
		economy.Deplete(Node);
		AssertThat(string.Join(",", order)).IsEqual("collected:20,collected:30,depleted:1:1");
	}

	[TestCase]
	public void NodeRegisteredAtZeroNeverEmitsDepleted()
	{
		var economy = Make(0);
		var depleted = 0;
		economy.Depleted += _ => depleted++;
		economy.Collect(Node, 5);
		AssertThat(depleted).IsEqual(0);
		AssertThat(economy.IsDepleted(Node)).IsTrue();
	}

	[TestCase]
	public void DepleteReturnsTheRemainder()
	{
		var economy = Make(25);
		AssertThat(economy.Deplete(Node)).IsEqual(25);
		AssertThat(economy.Deplete(Node)).IsEqual(0);
	}

	[TestCase]
	public void StockDepositIsLimitedByCapacity()
	{
		var stock = new ResourceStock(50);
		AssertThat(stock.Deposit("gold", 30)).IsEqual(30);
		AssertThat(stock.Deposit("gold", 30)).IsEqual(20);
		AssertThat(stock.Deposit("gold", 1)).IsEqual(0);
		AssertThat(stock.Deposit("wood", 10)).IsEqual(10);
		AssertThat(stock.Deposit("wood", -3)).IsEqual(0);
		AssertThat(stock.Amount("gold")).IsEqual(50);
	}

	[TestCase]
	public void StockWithdrawIsLimitedByHoldings()
	{
		var stock = new ResourceStock();
		stock.Deposit("gold", 10);
		AssertThat(stock.Withdraw("gold", 4)).IsEqual(4);
		AssertThat(stock.Withdraw("gold", 100)).IsEqual(6);
		AssertThat(stock.Withdraw("gold", 1)).IsEqual(0);
		AssertThat(stock.Withdraw("gold", -1)).IsEqual(0);
	}

	[TestCase]
	public void CollectIntoOnlyRemovesWhatTheStockAccepts()
	{
		var economy = Make(100);
		var stock = new ResourceStock(30);
		stock.Deposit("gold", 10);
		AssertThat(economy.CollectInto(Node, stock, 50)).IsEqual(20);
		AssertThat(economy.Remaining(Node)).IsEqual(80);
		AssertThat(stock.Amount("gold")).IsEqual(30);
		AssertThat(economy.CollectInto(Node, stock, 50)).IsEqual(0);
		AssertThat(economy.Remaining(Node)).IsEqual(80);
	}
}
