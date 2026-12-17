#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "cohors_grid_pathfinder.hpp"
#include "cohors_native.hpp"
#include "cohors_spatial_hash.hpp"
#include "cohors_steering.hpp"
#include "cohors_vision.hpp"

using namespace godot;

namespace {

void initialize_cohors_native(ModuleInitializationLevel level) {
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
        return;
    }
    GDREGISTER_CLASS(cohors::CohorsNative);
    GDREGISTER_CLASS(cohors::CohorsFlowField);
    GDREGISTER_CLASS(cohors::CohorsGridPathfinder);
    GDREGISTER_CLASS(cohors::CohorsSpatialHash);
    GDREGISTER_CLASS(cohors::CohorsSteering);
    GDREGISTER_CLASS(cohors::CohorsVision);
}

void uninitialize_cohors_native(ModuleInitializationLevel level) {
    (void)level;
}

}  // namespace

extern "C" {
GDExtensionBool GDE_EXPORT cohors_native_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize_cohors_native);
    init.register_terminator(uninitialize_cohors_native);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
}
