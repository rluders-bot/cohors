#pragma warning disable IDE1006 // Method names are snake_case so GDScript can call them.
using System;
using System.Collections.Generic;
using Godot;

namespace RTSFramework.Formation;

/// <summary>
/// The Godot face of <see cref="FormationSlots"/> (C-11, M3-06). FormationLayout (GDScript) loads it by
/// path and passes itself: one call reads the layout's exported values and returns every slot at once,
/// so nothing crosses the language boundary per slot.
/// </summary>
public partial class FormationSlotGenerator : RefCounted
{
	/// <summary>The local slot offsets on the movement plane (x right, forward -y), in slot order.</summary>
	public Vector2[] generate(Resource layout, int count) => ToVectors(FormationSlots.Generate(Read(layout), count));

	/// <summary>
	/// Slots and warnings from one call, for previews: { "slots": Vector2[], "warnings": string[] }.
	/// </summary>
	public Godot.Collections.Dictionary describe(Resource layout, int count)
	{
		var parameters = Read(layout);
		return new Godot.Collections.Dictionary
		{
			["slots"] = ToVectors(FormationSlots.Generate(parameters, count)),
			["warnings"] = FormationSlots.Validate(parameters).ToArray(),
		};
	}

	public int slot_count(Resource layout, int requested) => FormationSlots.SlotCount(Read(layout), requested);

	public int slot_capacity(Resource layout) => FormationSlots.SlotCapacity(Read(layout));

	public string[] validate(Resource layout) => FormationSlots.Validate(Read(layout)).ToArray();

	public int hard_slot_limit() => FormationSlots.HardSlotLimit;

	private static Vector2[] ToVectors(SlotOffset[] slots)
	{
		var result = new Vector2[slots.Length];
		for (var i = 0; i < slots.Length; i++)
		{
			result[i] = new Vector2(slots[i].X, slots[i].Y);
		}
		return result;
	}

	private static FormationParameters Read(Resource layout)
	{
		if (layout is null)
		{
			return new FormationParameters((FormationKind)(-1), 0f, 0, 0f, FormationAnchor.Center, 0, Array.Empty<SlotOffset>());
		}
		var authored = layout.Get("slot_offsets").AsVector2Array();
		var offsets = new List<SlotOffset>(authored.Length);
		foreach (var offset in authored)
		{
			offsets.Add(new SlotOffset(offset.X, offset.Y));
		}
		return new FormationParameters(
			(FormationKind)layout.Get("kind").AsInt32(),
			layout.Get("spacing").AsSingle(),
			layout.Get("ranks").AsInt32(),
			layout.Get("orientation_degrees").AsSingle(),
			(FormationAnchor)layout.Get("anchor").AsInt32(),
			layout.Get("max_slots").AsInt32(),
			offsets);
	}
}
