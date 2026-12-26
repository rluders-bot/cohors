namespace Cohors.Tests;

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using GdUnit4;
using Cohors.Core;
using Cohors.Navigation.Grid;
using Cohors.Vision;
using static GdUnit4.Assertions;

/// <summary>
/// #454: cost of one <see cref="TeamMemory.Update"/> with N entities in two teams that wander over a 128 × 128 grid,
/// every entity a viewer and a target, plus one danger add per 10 entities per update. Always runs a small smoke
/// case. Set COHORS_MEMORY_BENCH=1 (and optionally COHORS_MEMORY_BENCH_OUT=path) to time 1,000 entities and print
/// p50/p95/p99 per update of the memory alone, of the vision compute it reads, and allocations per update.
/// </summary>
[TestSuite]
public class TeamMemoryBenchmarkTest
{
	private const int Size = 128;

	private static string Run(int entities, int iterations, int warmup, bool print)
	{
		var rng = new Random(454);
		var world = new NavigationWorld(Size, Size, 1f, 16);
		for (var i = 0; i < Size * Size / 25; i++)
		{
			world.SetBlocked(new CellCoord(rng.Next(Size), rng.Next(Size)), true);
		}
		var vision = new GridVisionBackend();
		vision.Configure(world, 2);
		var sight = new VisionBackendSight(vision, world);
		var memory = new TeamMemory(2, new TeamMemoryOptions(Size / 4, Size / 4, 4f, SightingExpiryTicks: 600, DangerFadePerTick: 0.01f));
		var viewers = new VisionViewer[entities];
		var targets = new VisionTarget[entities];
		var observations = new MemoryObservation[entities];
		for (var i = 0; i < entities; i++)
		{
			var team = (ushort)(i & 1);
			// Each team starts in its own half, so the halves meet in the middle and see part of each other.
			var x = (float)rng.NextDouble() * Size * 0.6f + (team == 0 ? 0f : Size * 0.4f);
			var y = (float)rng.NextDouble() * Size;
			viewers[i] = new VisionViewer(new EntityId((uint)i, 1), team, x, y, 6f);
		}
		var visionSamples = new double[iterations];
		var memorySamples = new double[iterations];
		long allocated = 0;
		for (var step = 0; step < warmup + iterations; step++)
		{
			for (var i = 0; i < entities; i++)
			{
				var v = viewers[i];
				viewers[i] = v with
				{
					X = Math.Clamp(v.X + (float)(rng.NextDouble() - 0.5), 0f, Size - 0.01f),
					Y = Math.Clamp(v.Y + (float)(rng.NextDouble() - 0.5), 0f, Size - 0.01f),
				};
				targets[i] = new VisionTarget(viewers[i].Id, viewers[i].X, viewers[i].Y);
				observations[i] = new MemoryObservation(viewers[i].Id, viewers[i].Team, i % 5, viewers[i].X, viewers[i].Y, i % 50 == 0);
			}
			vision.UpdateViewers(viewers);
			vision.UpdateTargets(targets);
			var tick = (ulong)step + 1;
			var t0 = Stopwatch.GetTimestamp();
			vision.Compute(tick);
			var visionMs = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
			var alloc0 = GC.GetAllocatedBytesForCurrentThread();
			var t1 = Stopwatch.GetTimestamp();
			memory.Update(tick, sight, observations);
			for (var i = 0; i < entities; i += 10)
			{
				memory.AddDanger(viewers[i].Team, viewers[i].X, viewers[i].Y, 1f, 8f);
			}
			var memoryMs = Stopwatch.GetElapsedTime(t1).TotalMilliseconds;
			var alloc = GC.GetAllocatedBytesForCurrentThread() - alloc0;
			if (step >= warmup)
			{
				visionSamples[step - warmup] = visionMs;
				memorySamples[step - warmup] = memoryMs;
				allocated += alloc;
			}
		}
		Array.Sort(visionSamples);
		Array.Sort(memorySamples);
		double P(double[] s, double q) => s[Math.Min(s.Length - 1, (int)(q * s.Length))];
		var line = $"team_memory entities={entities} teams=2 grid={Size}x{Size} danger={Size / 4}x{Size / 4} iterations={iterations} " +
			$"sightings_team0={memory.SightingCount(0)} sightings_team1={memory.SightingCount(1)} " +
			$"memory_p50={P(memorySamples, 0.5):F4}ms memory_p95={P(memorySamples, 0.95):F4}ms memory_p99={P(memorySamples, 0.99):F4}ms " +
			$"vision_p50={P(visionSamples, 0.5):F4}ms vision_p95={P(visionSamples, 0.95):F4}ms " +
			$"alloc_per_update={allocated / iterations}B";
		if (print)
		{
			Console.WriteLine("MEMBENCH " + line);
		}
		return line;
	}

	[TestCase]
	public void SmokeCaseRuns() => AssertThat(Run(100, 10, 2, false).Length).IsGreater(0);

	[TestCase]
	public void FullBenchmarkWhenRequested()
	{
		if (Environment.GetEnvironmentVariable("COHORS_MEMORY_BENCH") != "1")
		{
			return;
		}
		var lines = new List<string>();
		foreach (var n in new[] { 100, 1000 })
		{
			lines.Add(Run(n, 300, 30, true));
		}
		var path = Environment.GetEnvironmentVariable("COHORS_MEMORY_BENCH_OUT");
		if (!string.IsNullOrEmpty(path))
		{
			File.WriteAllLines(path, lines);
		}
	}
}
