namespace RTSFramework.Combat;

using System;
using System.Collections.Generic;
using RTSFramework.Movement;
using RTSFramework.Navigation.Grid;

/// <summary>
/// <see cref="ICoverGeometry"/> over a <see cref="NavigationWorld"/> (grid layout, blocked state and
/// elevation, read-only) plus a sparse overlay of occluder top heights and terrain tags owned here.
/// Navigation cost is never read. The overlay is live: edits show up in the next query, so a moving
/// blocker is a <see cref="SetOccluder"/>/<see cref="ClearOccluder"/> pair applied between ticks, and
/// <see cref="Revision"/> grows with every effective edit of the world or the overlay.
/// </summary>
public sealed class CoverGeometry : ICoverGeometry
{
	private readonly NavigationWorld _world;
	private readonly Dictionary<(int, int), float> _occluders = new();
	private readonly Dictionary<(int, int), string> _tags = new();
	private ulong _overlayRevision;

	public CoverGeometry(NavigationWorld world)
	{
		_world = world ?? throw new ArgumentNullException(nameof(world));
	}

	public ulong Revision => _world.Revision + _overlayRevision;
	public float CellSize => _world.CellSize;

	public (int X, int Y) WorldToCell(Vec2 ground)
	{
		var c = _world.WorldToCell(ground.X, ground.Y);
		return (c.X, c.Y);
	}

	/// <summary>Marks a cell as an occluder with the given top height (≥ 0). Returns false for out-of-bounds cells or an unchanged value.</summary>
	public bool SetOccluder(int x, int y, float topHeight)
	{
		if (!_world.InBounds(new CellCoord(x, y)) || float.IsNaN(topHeight) || topHeight < 0f) return false;
		if (_occluders.TryGetValue((x, y), out var old) && old == topHeight) return false;
		_occluders[(x, y)] = topHeight;
		_overlayRevision++;
		return true;
	}

	public bool ClearOccluder(int x, int y)
	{
		if (!_occluders.Remove((x, y))) return false;
		_overlayRevision++;
		return true;
	}

	/// <summary>Sets the opaque terrain tag of a cell; null or empty clears it.</summary>
	public bool SetTerrainTag(int x, int y, string? tag)
	{
		if (!_world.InBounds(new CellCoord(x, y))) return false;
		if (string.IsNullOrEmpty(tag))
		{
			if (!_tags.Remove((x, y))) return false;
		}
		else
		{
			if (_tags.TryGetValue((x, y), out var old) && old == tag) return false;
			_tags[(x, y)] = tag;
		}
		_overlayRevision++;
		return true;
	}

	public EnvironmentCell GetCell(int x, int y)
	{
		var coord = new CellCoord(x, y);
		if (!_world.InBounds(coord)) return default;
		var cell = _world.GetCell(coord);
		var has = _occluders.TryGetValue((x, y), out var top);
		_tags.TryGetValue((x, y), out var tag);
		return new EnvironmentCell(true, cell.Elevation, cell.Blocked, has, has ? top : 0f, tag);
	}
}
