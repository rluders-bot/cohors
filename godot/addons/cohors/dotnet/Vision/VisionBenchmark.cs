using System;
using Godot;
using RTSFramework.Core;
using RTSFramework.Navigation.Grid;

namespace RTSFramework.Vision;

/// <summary>
/// GDScript handle for the <c>vision_grid</c> benchmark (M5-01): a walled grid, two teams, and N
/// wandering viewers, so one <see cref="step"/> is one batched viewer update plus one Compute. Not
/// part of the vision API.
/// </summary>
public partial class VisionBenchmark : RefCounted
{
	private readonly GridVisionBackend _vision = new();
	private VisionViewer[] _viewers = Array.Empty<VisionViewer>();
	private Random _rng = new(1);
	private int _size;
	private ulong _tick;

	/// <summary>Builds a size × size grid (with scattered walls) and <paramref name="viewers"/> viewers; returns the viewer count.</summary>
	public int populate(int viewers, int size, float radius, int seed)
	{
		_rng = new Random(seed);
		_size = size;
		_tick = 0;
		var world = new NavigationWorld(size, size, 1f, 16);
		for (var i = 0; i < size * size / 25; i++)
		{
			world.SetBlocked(new CellCoord(_rng.Next(size), _rng.Next(size)), true);
		}
		_vision.Configure(world, 2);
		_viewers = new VisionViewer[viewers];
		for (var i = 0; i < viewers; i++)
		{
			_viewers[i] = new VisionViewer(new EntityId((uint)i, 1), (ushort)(i & 1),
				(float)_rng.NextDouble() * size, (float)_rng.NextDouble() * size, radius);
		}
		return _vision.UpdateViewers(_viewers);
	}

	/// <summary>Moves every viewer a little, then computes; returns the number of changed cells.</summary>
	public int step()
	{
		for (var i = 0; i < _viewers.Length; i++)
		{
			var v = _viewers[i];
			_viewers[i] = v with
			{
				X = Math.Clamp(v.X + (float)(_rng.NextDouble() - 0.5) * 1.0f, 0f, _size - 0.01f),
				Y = Math.Clamp(v.Y + (float)(_rng.NextDouble() - 0.5) * 1.0f, 0f, _size - 0.01f),
			};
		}
		_vision.UpdateViewers(_viewers);
		var batch = _vision.Compute(++_tick);
		var changed = 0;
		foreach (var c in batch.VisionChanged)
		{
			changed += c.RevealedCells.Length + c.HiddenCells.Length;
		}
		return changed;
	}

	public Godot.Collections.Dictionary get_stats() => new()
	{
		["viewers"] = _viewers.Length,
		["grid_width"] = _vision.WidthCells,
		["grid_height"] = _vision.HeightCells,
		["teams"] = _vision.TeamCount,
	};
}
