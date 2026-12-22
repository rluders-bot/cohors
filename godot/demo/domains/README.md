# Movement domains

Technical feature scenes for movement domains (M11-01). They are not a game. Open them from the
launcher (`demo/launcher.tscn`) or directly.

| Scene | Shows |
|---|---|
| `movement_domains_2d.tscn` | three tanks (ground), two boats (water) and an aircraft (air) on a 40×30 map with a lake, a shore and a landing pad, moved by one `MovementSystem` routed through a `DomainNavigation` |
| `movement_domains_3d.tscn` | the same with `UnitEntity` on the (x, z) plane; the aircraft flies at 6 m. Same script, same movement code |

Each domain has its own grid backend (C-07): ground is blocked over the lake, water is blocked over
land, air is open. Units pick their domain with `navigation_profile.domain`. Their paths and their
walkability clamp come from that domain's backend only, so a tank stops at the shore, a boat never
leaves the lake, and the aircraft flies straight over both. Units of different domains do not
separate from each other. The shore (ground ↔ water) and the landing pad (ground ↔ air) are
`DomainConnector`s: the only places a route may change domain.

**Controls:**
- Left click moves every unit to the point, inside its own domain; the label lists which units
  arrived and which failed (`unreachable`).
- The line is the first tank's cheapest route to the point (`DomainNavigation.find_route`): on the
  lake it runs to the shore on ground (orange) and continues on water (blue).

The scene is built in code by `movement_domains_demo.gd`. See `docs/navigation.md` ("Movement
domains") and `docs/movement.md`.
