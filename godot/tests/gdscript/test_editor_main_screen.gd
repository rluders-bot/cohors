extends GdUnitTestSuite
## #410: the Cohors main-screen tab that editor modules fill, through EditorModuleRegistry with a fake
## host Control standing in for the plugin's main-screen EditorDock.

const EditorModules := preload("res://addons/cohors/editor/editor_modules.gd")
const OverviewPage := preload("res://addons/cohors/editor/modules/overview_page.gd")
const OVERVIEW_MODULE := "res://addons/cohors/editor/modules/overview_editor_module.gd"
const NO_PAGE_MODULES: Array[String] = [
	"res://addons/cohors/editor/modules/inspector_editor_module.gd",
	"res://addons/cohors/editor/modules/module_graph_editor_module.gd",
]


class PageModule extends EditorModule:
	static var built: Array[Control] = []
	var _id: StringName
	var _title: String

	func _init(module_id: StringName, title := "") -> void:
		_id = module_id
		_title = title

	func id() -> StringName:
		return _id

	func main_screen_page() -> Control:
		var page := Control.new()
		page.name = String(_id)
		built.append(page)
		return page

	func main_screen_title() -> String:
		return _title


class NoPageModule extends EditorModule:
	func id() -> StringName:
		return &"no_page"


var _host: Control


func before_test() -> void:
	PageModule.built.clear()
	_host = auto_free(Control.new())


func after_test() -> void:
	ProjectSettings.set_setting(EditorModuleRegistry.SETTING_PREFIX + "page_b", null)


func _tab_titles(screen: TabContainer) -> PackedStringArray:
	var titles := PackedStringArray()
	for tab in screen.get_tab_count():
		titles.append(screen.get_tab_title(tab))
	return titles


func test_pages_are_added_in_module_order_to_one_tab_container() -> void:
	var registry := EditorModuleRegistry.new()
	registry.enter_modules([PageModule.new(&"page_a", "First"), NoPageModule.new(), PageModule.new(&"page_b")], null)
	var screen := registry.mount_main_screen(_host)
	assert_object(screen).is_not_null()
	assert_int(_host.get_child_count()).is_equal(1)
	assert_object(_host.get_child(0)).is_same(screen)
	assert_array(_tab_titles(screen)).contains_exactly(["First", "page_b"])
	assert_array(registry.page_ids()).contains_exactly([&"page_a", &"page_b"])
	registry.exit_all(null)


func test_exit_removes_the_tab_and_frees_every_page() -> void:
	var registry := EditorModuleRegistry.new()
	registry.enter_modules([PageModule.new(&"page_a"), PageModule.new(&"page_b")], null)
	var screen := registry.mount_main_screen(_host)
	var pages := PageModule.built.duplicate()
	registry.exit_all(null)
	assert_int(_host.get_child_count()).is_equal(0)
	assert_bool(is_instance_valid(screen)).is_false()
	for page in pages:
		assert_bool(is_instance_valid(page)).is_false()
	assert_object(registry.main_screen()).is_null()
	assert_array(registry.page_ids()).is_empty()


func test_reloading_does_not_duplicate_the_tab_or_pages() -> void:
	var registry := EditorModuleRegistry.new()
	for cycle in 2:
		registry.enter_modules([PageModule.new(&"page_a")], null)
		registry.mount_main_screen(_host)
		# A second enter and mount, as a plugin reload without exit would do, changes nothing.
		registry.enter_modules([PageModule.new(&"page_a")], null)
		var screen := registry.mount_main_screen(_host)
		assert_int(_host.get_child_count()).is_equal(1)
		assert_int(screen.get_tab_count()).is_equal(1)
		registry.exit_all(null)
		assert_int(_host.get_child_count()).is_equal(0)
	assert_int(PageModule.built.size()).is_equal(2)
	for page in PageModule.built:
		assert_bool(is_instance_valid(page)).is_false()


func test_pages_that_were_never_mounted_are_freed_too() -> void:
	var registry := EditorModuleRegistry.new()
	registry.enter_modules([PageModule.new(&"page_a")], null)
	var page: Control = PageModule.built[0]
	registry.exit_all(null)
	assert_bool(is_instance_valid(page)).is_false()


func test_no_page_means_no_tab() -> void:
	var registry := EditorModuleRegistry.new()
	registry.enter_modules([NoPageModule.new()], null)
	assert_object(registry.mount_main_screen(_host)).is_null()
	assert_int(_host.get_child_count()).is_equal(0)
	registry.exit_all(null)
	assert_array(registry.page_ids()).is_empty()


func test_the_built_in_modules_without_a_page_add_no_tab() -> void:
	for path in NO_PAGE_MODULES:
		var module: EditorModule = (load(path) as Script).new()
		assert_object(module.main_screen_page()).is_null()


func test_a_disabled_module_adds_no_page() -> void:
	ProjectSettings.set_setting(EditorModuleRegistry.SETTING_PREFIX + "page_b", false)
	var registry := EditorModuleRegistry.new()
	registry.enter_modules([PageModule.new(&"page_a"), PageModule.new(&"page_b")], null)
	var screen := registry.mount_main_screen(_host)
	assert_array(_tab_titles(screen)).contains_exactly(["page_a"])
	registry.exit_all(null)


func test_the_plugin_table_has_the_overview_page() -> void:
	assert_array(EditorModules.MODULES).contains([OVERVIEW_MODULE])
	# The inspector module needs the editor (EditorInspectorPlugin), so enter the overview alone.
	var registry := EditorModuleRegistry.new()
	assert_array(registry.enter_all([OVERVIEW_MODULE], null)).is_empty()
	var screen := registry.mount_main_screen(_host)
	assert_array(_tab_titles(screen)).contains_exactly(["Overview"])
	assert_object(screen.get_child(0)).is_instanceof(OverviewPage)
	registry.exit_all(null)
	assert_int(_host.get_child_count()).is_equal(0)


func test_overview_shows_the_modules_and_the_validate_project_results() -> void:
	var page: Control = auto_free(OverviewPage.new())
	var broken := ModuleSpec.create(&"overview_test", [&"nothing"])
	var specs: Array = BuiltinModules.specs()
	specs.append(broken)
	var results := CohorsValidation.validate_module_specs(specs)
	page.show_data({"paths": PackedStringArray(), "specs": specs, "results": results})
	assert_array(page.module_ids()).contains(["overview_test"])
	assert_int(page.module_ids().size()).is_equal(ModuleGraphModel.rows(specs).size())
	assert_array(page.problem_messages()).contains(["module 'overview_test' depends on missing module 'nothing'"])
	assert_str(page.summary()).contains("(errors)")


func test_overview_collects_what_validate_project_checks() -> void:
	var data: Dictionary = OverviewPage.collect()
	var paths: PackedStringArray = data["paths"]
	assert_array(paths).is_equal(CohorsValidation.find_resource_paths())
	var expected := CohorsValidation.validate_paths(paths, BuiltinModules.specs())
	expected.append_array(CohorsProjectSetup.new().problems(false))
	assert_array(data["results"]).is_equal(expected)

