add_executable(rts_core_tests test_version.cpp test_pathfinding.cpp test_flow_field.cpp test_spatial_hash.cpp test_steering.cpp test_vision.cpp)
target_link_libraries(rts_core_tests PRIVATE cohors::rts_core Catch2::Catch2WithMain)
include(Catch)
catch_discover_tests(rts_core_tests)
# The brute-force reference in test_spatial_hash.cpp rounds like the C# backend too (no contraction).
if(NOT MSVC)
    target_compile_options(rts_core_tests PRIVATE -ffp-contract=off)
endif()
