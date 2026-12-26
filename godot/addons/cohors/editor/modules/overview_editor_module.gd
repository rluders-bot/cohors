@tool
extends EditorModule
## The "Overview" page of the Cohors main screen (#410): the project's Cohors modules and the
## validate_project results. It adds nothing else to the editor.

const OverviewPage := preload("res://addons/cohors/editor/modules/overview_page.gd")


func id() -> StringName:
	return &"overview"


func main_screen_page() -> Control:
	return OverviewPage.new()


func main_screen_title() -> String:
	return "Overview"
