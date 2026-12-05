cmake_minimum_required(VERSION 3.22.1)
project(folia_vulkan)

add_library(folia_vulkan SHARED vulkan_stage.cpp)

target_compile_features(folia_vulkan PRIVATE cxx_std_17)
target_compile_options(folia_vulkan PRIVATE
    $<$<CONFIG:Debug>:-O1>
    $<$<NOT:$<CONFIG:Debug>>:-O3>
    -ffunction-sections
    -fdata-sections
    -fvisibility=hidden
    -fvisibility-inlines-hidden
)

find_library(vulkan-lib vulkan)
find_library(android-lib android)
find_library(log-lib log)

target_link_libraries(folia_vulkan ${vulkan-lib} ${android-lib} ${log-lib}
    -Wl,--gc-sections
)
