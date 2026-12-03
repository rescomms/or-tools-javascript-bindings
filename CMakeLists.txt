cmake_minimum_required(VERSION 3.24)
project(bindings)

set(CMAKE_SIZEOF_VOID_P 8) # Override 32bit pointer that Emscripten sets with 64bit
find_package(ortools CONFIG REQUIRED)

add_executable(bindings bindings.cpp)
target_compile_options(bindings PUBLIC -pthread -m64 -O3)
set_target_properties(bindings PROPERTIES LINK_FLAGS "-lembind -pthread -m64 -O3 --no-entry --emit-tsd bindings.d.ts -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web,webview,worker -sSINGLE_FILE=1 -sINITIAL_MEMORY=3584MB -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=8GB -sPTHREAD_POOL_SIZE_STRICT=1 -sPTHREAD_POOL_SIZE='2 * navigator.hardwareConcurrency + 2'")

target_link_libraries(bindings ortools::ortools)