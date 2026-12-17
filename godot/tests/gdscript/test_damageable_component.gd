extends GdUnitTestSuite
## M6-01: DamageableComponent delegates to the C# damage model and keeps the old signals.

var entity: BaseEntity
var damageable: DamageableComponent
var channel: EventChannel
var events: Array[GameEvent] = []
var damage_signals: Array[int] = []
var destroyed_count := 0


func before_test() -> void:
	events.clear()
	damage_signals.clear()
	destroyed_count = 0
	entity = BaseEntity.new()
	entity._entity_id = EntityId.pack(3, 1)
	damageable = DamageableComponent.new()
	damageable.max_health = 10
	channel = EventChannel.new()
	channel.warn_without_listeners = false
	channel.subscribe(func(event: GameEvent) -> void: events.append(event))
	damageable.event_channel = channel
	damageable.on_damage.connect(func(amount: int) -> void: damage_signals.append(amount))
	damageable.on_destroyed.connect(func() -> void: destroyed_count += 1)
	entity.add_child(damageable)
	damageable.owner = entity
	add_child(entity)  # _ready runs with the owner set


func after_test() -> void:
	remove_child(entity)
	entity.free()


func test_overkill_returns_remaining_health_and_destroys_once() -> void:
	assert_int(damageable.apply_damage(4)).is_equal(4)
	assert_int(damageable.apply_damage(100)).is_equal(6)
	assert_int(damageable.apply_damage(5)).is_equal(0)
	assert_int(damageable.current_health).is_equal(0)
	assert_bool(damageable.is_alive()).is_false()
	assert_int(destroyed_count).is_equal(1)
	assert_array(damage_signals).contains_exactly([4, 6])


func test_events_carry_amount_and_destruction() -> void:
	damageable.apply_damage(30, EntityId.pack(9, 1))
	damageable.apply_damage(5)
	assert_int(events.size()).is_equal(2)
	assert_str(events[0].name).is_equal(GameEvents.DAMAGE_APPLIED)
	assert_int(events[0].subject).is_equal(EntityId.pack(3, 1))
	assert_int(events[0].other).is_equal(EntityId.pack(9, 1))
	assert_int(events[0].payload["amount"]).is_equal(10)
	assert_int(events[0].payload["overkill"]).is_equal(20)
	assert_str(events[1].name).is_equal(GameEvents.ENTITY_DESTROYED)


func test_zero_negative_and_repair() -> void:
	assert_int(damageable.apply_damage(0)).is_equal(0)
	assert_int(damageable.apply_damage(-3)).is_equal(0)
	assert_int(events.size()).is_equal(0)
	damageable.apply_damage(3)
	assert_int(damageable.repair(100)).is_equal(3)
	assert_int(damageable.current_health).is_equal(10)
