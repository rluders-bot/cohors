# rts_core: the engine-independent C++20 core. It must never include Godot headers; the extension
# is the only place that converts types (M2-08).
add_library(rts_core STATIC src/version.cpp src/grid.cpp src/pathfinding.cpp src/flow_field.cpp src/spatial_hash.cpp src/steering.cpp src/vision.cpp)
add_library(cohors::rts_core ALIAS rts_core)
target_include_directories(rts_core PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_compile_features(rts_core PUBLIC cxx_std_20)
set_target_properties(rts_core PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_compile_definitions(rts_core PRIVATE RTS_CORE_VERSION="${PROJECT_VERSION}")
# No floating-point contraction: every multiply and add rounds on its own, as in the C# backend, so
# the spatial hash's squared distances (and so radius tests and tie order) match it bit for bit
# (docs/spatial-index.md, rule 1). MSVC's /fp:precise does not contract unless /fp:contract is given.
if(MSVC)
    target_compile_options(rts_core PRIVATE /W4 /WX /fp:precise)
else()
    target_compile_options(rts_core PRIVATE -Wall -Wextra -Wpedantic -Werror -ffp-contract=off)
endif()
