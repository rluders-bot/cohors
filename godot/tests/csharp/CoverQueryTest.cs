namespace RTSFramework.Tests;

using GdUnit4;
using RTSFramework.Combat;
using RTSFramework.Movement;
using RTSFramework.Navigation.Grid;
using static GdUnit4.Assertions;

/// <summary>M8-09: directional cover and terrain facts over a grid, and game-owned policies on top.</summary>
[TestSuite]
public class CoverQueryTest
{
	// 20x20 grid, 1 unit cells. Attacker west at (2.5, 5.5), target east at (8.5, 5.5).
	private static (CoverGeometry geo, NavigationWorld world) Make()
	{
		var world = new NavigationWorld(20, 20, 1f, 8);
		return (new CoverGeometry(world), world);
	}

	private static CoverRequest West(float radius = 0f, float aH = 1f, float tH = 1f) =>
		new(new Vec2(2.5f, 5.5f), aH, new Vec2(8.5f, 5.5f), tH, radius);

	private static CoverRequest East(float radius = 0f) =>
		new(new Vec2(8.5f, 5.5f), 1f, new Vec2(2.5f, 5.5f), 1f, radius);

	[TestCase]
	public void OpenGroundIsNoCover()
	{
		var (geo, _) = Make();
		var r = CoverQuery.Evaluate(geo, West(0.4f));
		AssertThat(r.Status).IsEqual(EnvironmentQueryStatus.Ok);
		AssertThat(r.Class).IsEqual(CoverClass.None);
		AssertThat(r.Exposure).IsEqual(1f);
		AssertThat(r.FirstBlockingCellX).IsEqual(-1);
	}

	[TestCase]
	public void HighWallInTheWayIsFullCoverAndReportsTheCell()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 3f);
		var r = CoverQuery.Evaluate(geo, West());
		AssertThat(r.Class).IsEqual(CoverClass.Full);
		AssertThat(r.Exposure).IsEqual(0f);
		AssertThat(r.FirstBlockingCellX).IsEqual(5);
		AssertThat(r.FirstBlockingCellY).IsEqual(5);
	}

	[TestCase]
	public void CoverIsDirectional()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 3f);
		// The wall sits between the pair either way, but a wall behind the attacker's back covers nobody.
		geo.ClearOccluder(5, 5);
		geo.SetOccluder(10, 5, 3f); // beyond the target, west->east
		AssertThat(CoverQuery.Evaluate(geo, West()).Class).IsEqual(CoverClass.None);
		// From the east, the wall at x=10 is behind the attacker; still nothing between them.
		AssertThat(CoverQuery.Evaluate(geo, East()).Class).IsEqual(CoverClass.None);
		// A wall right next to the target on its attacker side covers it from there only.
		geo.SetOccluder(7, 5, 3f);
		AssertThat(CoverQuery.Evaluate(geo, West()).Class).IsEqual(CoverClass.Full);
		// An attacker on the far side is covered by the other wall (x=10), not by the one at x=7.
		var behind = new CoverRequest(new Vec2(12.5f, 5.5f), 1f, new Vec2(8.5f, 5.5f), 1f, 0f);
		var fromBehind = CoverQuery.Evaluate(geo, behind);
		AssertThat(fromBehind.Class).IsEqual(CoverClass.Full);
		AssertThat(fromBehind.FirstBlockingCellX).IsEqual(10);
	}

	[TestCase]
	public void NarrowBlockerPartlyCoversALargeTarget()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 3f);
		var small = CoverQuery.Evaluate(geo, West(0f));
		var large = CoverQuery.Evaluate(geo, West(1.2f));
		AssertThat(small.Class).IsEqual(CoverClass.Full);
		AssertThat(large.BlockedSamples).IsGreater(0);
		AssertThat(large.BlockedSamples).IsLess(large.SampleCount);
		AssertThat(large.Class == CoverClass.Light || large.Class == CoverClass.Heavy).IsTrue();
	}

	[TestCase]
	public void MoreBlockersCoverMore()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 3f);
		var one = CoverQuery.Evaluate(geo, West(1.2f));
		geo.SetOccluder(5, 4, 3f);
		geo.SetOccluder(5, 6, 3f);
		var three = CoverQuery.Evaluate(geo, West(1.2f));
		AssertThat(three.BlockedSamples).IsGreater(one.BlockedSamples);
		AssertThat(three.Exposure).IsLess(one.Exposure);
	}

	[TestCase]
	public void LowCoverOnlyBlocksFlatRays()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 1.5f);
		AssertThat(CoverQuery.Evaluate(geo, West(0f, 1f, 1f)).Class).IsEqual(CoverClass.Full);
		// Shooting from a 3 m vantage down to a 1 m target clears the 1.5 m wall near the attacker.
		AssertThat(CoverQuery.Evaluate(geo, West(0f, 6f, 1f)).Class).IsEqual(CoverClass.None);
	}

	[TestCase]
	public void MissingOccluderDataIsNotCoverAndZeroHeightIsDistinct()
	{
		var (geo, world) = Make();
		world.SetBlocked(new CellCoord(5, 5), true); // blocked for navigation, no occluder data
		AssertThat(CoverQuery.Evaluate(geo, West()).Class).IsEqual(CoverClass.None);
		geo.SetOccluder(5, 5, 0f);
		AssertThat(geo.GetCell(5, 5).HasOccluder).IsTrue();
		AssertThat(CoverQuery.Evaluate(geo, West()).Class).IsEqual(CoverClass.None); // flat occluder at ray height 1
	}

	[TestCase]
	public void MovingBlockerIsSeenAfterTheEditAndRevisionChanges()
	{
		var (geo, _) = Make();
		var before = CoverQuery.Evaluate(geo, West());
		geo.SetOccluder(5, 5, 3f);
		var after = CoverQuery.Evaluate(geo, West());
		AssertThat(after.Revision).IsGreater(before.Revision);
		AssertThat(after.Class).IsEqual(CoverClass.Full);
		geo.SetOccluder(5, 5, 3f); // no-op does not bump the revision
		AssertThat(CoverQuery.Evaluate(geo, West()).Revision).IsEqual(after.Revision);
		geo.ClearOccluder(5, 5);
		AssertThat(CoverQuery.Evaluate(geo, West()).Class).IsEqual(CoverClass.None);
	}

	[TestCase]
	public void InvalidAndOutOfBoundsAreStructuredStatuses()
	{
		var (geo, _) = Make();
		var nan = new CoverRequest(new Vec2(float.NaN, 1f), 0f, new Vec2(3f, 3f), 0f, 0f);
		AssertThat(CoverQuery.Evaluate(geo, nan).Status).IsEqual(EnvironmentQueryStatus.InvalidInput);
		var neg = new CoverRequest(new Vec2(1f, 1f), 0f, new Vec2(3f, 3f), 0f, -1f);
		AssertThat(CoverQuery.Evaluate(geo, neg).Status).IsEqual(EnvironmentQueryStatus.InvalidInput);
		var oob = new CoverRequest(new Vec2(-0.5f, 1f), 0f, new Vec2(3f, 3f), 0f, 0f);
		AssertThat(CoverQuery.Evaluate(geo, oob).Status).IsEqual(EnvironmentQueryStatus.OutOfBounds);
		AssertThat(CoverQuery.GetTerrainFacts(geo, new Vec2(20f, 0f)).Status).IsEqual(EnvironmentQueryStatus.OutOfBounds);
	}

	[TestCase]
	public void BatchPreservesOrderAndIsDeterministic()
	{
		var (geo, _) = Make();
		geo.SetOccluder(5, 5, 3f);
		var reqs = new[] { West(), East(), West(1.2f) };
		var a = new CoverResult[3];
		var b = new CoverResult[3];
		CoverQuery.EvaluateBatch(geo, reqs, a);
		CoverQuery.EvaluateBatch(geo, reqs, b);
		for (var i = 0; i < 3; i++) AssertThat(a[i]).IsEqual(b[i]);
		AssertThat(a[0].Class).IsEqual(CoverQuery.Evaluate(geo, reqs[0]).Class);
	}

	[TestCase]
	public void ThreeDHeightsGiveTheSameResultAsTheFlat2DFixtureShiftedUp()
	{
		// 2D: heights 0, wall top 1. 3D: the same wall on ground at y=10, heights 10 (XZ is the ground vector).
		var (flat, _) = Make();
		flat.SetOccluder(5, 5, 1f);
		var (raised, _) = Make();
		raised.SetOccluder(5, 5, 11f);
		var a = CoverQuery.Evaluate(flat, West(0.4f, 0f, 0f));
		var b = CoverQuery.Evaluate(raised, West(0.4f, 10f, 10f));
		AssertThat(b.Class).IsEqual(a.Class);
		AssertThat(b.Exposure).IsEqual(a.Exposure);
	}

	[TestCase]
	public void TerrainFactsAreGenericAndIndependentOfNavigationCost()
	{
		var (geo, world) = Make();
		world.SetElevation(new CellCoord(4, 4), 2f);
		world.SetElevation(new CellCoord(5, 4), 2f);
		world.SetCost(new CellCoord(4, 4), 400);
		geo.SetTerrainTag(4, 4, "marsh");
		var tagged = CoverQuery.GetTerrainFacts(geo, new Vec2(4.5f, 4.5f));
		AssertThat(tagged.Tag).IsEqual("marsh");
		AssertThat(tagged.Elevation).IsEqual(2f);
		AssertThat(tagged.SlopeDegrees).IsGreater(0f);
		// Cost alone never produces a tag.
		world.SetCost(new CellCoord(10, 10), 400);
		var untagged = CoverQuery.GetTerrainFacts(geo, new Vec2(10.5f, 10.5f));
		AssertThat(untagged.Tag).IsNull();
		AssertThat(untagged.SlopeDegrees).IsEqual(0f);
	}

	private sealed class CautiousGame : ICombatFactsPolicy<float>
	{
		public float Evaluate(in CoverResult cover, in TerrainFacts attacker, in TerrainFacts target) =>
			cover.Class switch { CoverClass.None => 1f, CoverClass.Light => 0.75f, CoverClass.Heavy => 0.5f, _ => 0.1f };
	}

	private sealed class HighGroundGame : ICombatFactsPolicy<string>
	{
		public string Evaluate(in CoverResult cover, in TerrainFacts attacker, in TerrainFacts target) =>
			attacker.Elevation > target.Elevation ? "high-ground" : (target.Tag == "forest" ? "concealed" : "plain");
	}

	[TestCase]
	public void GamePoliciesMapTheSameFactsToTheirOwnModifiers()
	{
		var (geo, world) = Make();
		geo.SetOccluder(5, 5, 3f);
		world.SetElevation(new CellCoord(2, 5), 3f);
		geo.SetTerrainTag(8, 5, "forest");
		var cover = CoverQuery.Evaluate(geo, West());
		var a = CoverQuery.GetTerrainFacts(geo, new Vec2(2.5f, 5.5f));
		var t = CoverQuery.GetTerrainFacts(geo, new Vec2(8.5f, 5.5f));
		AssertThat(new CautiousGame().Evaluate(cover, a, t)).IsEqual(0.1f);
		AssertThat(new HighGroundGame().Evaluate(cover, a, t)).IsEqual("high-ground");
	}
}
