# syntax=docker/dockerfile:1

# If you need help, visit the Dockerfile reference guide at
# https://docs.docker.com/go/dockerfile-reference/

################################################################################
# Pick a base image to serve as the foundation for the other build stages in
# this file.
FROM ubuntu:24.04 AS base

SHELL ["/bin/bash", "-c"]

RUN apt-get update && \
    apt-get install -y \
    build-essential \
    git \
    python3 \
    xz-utils \
    cmake

################################################################################
# Install emscripten
FROM base AS emscripten
WORKDIR /wrkdir
RUN git clone --depth 1 --branch 7.0.1 https://github.com/emscripten-core/emsdk.git
WORKDIR /wrkdir/emsdk
RUN ./emsdk install latest
RUN ./emsdk activate latest
# We want to use static libs, and bzip2 is the only dependency or-tools doesn't build from source
# Use one supplied by emscripten and build it here
RUN source ./emsdk_env.sh && embuilder build bzip2 --wasm64
WORKDIR /wrkdir

################################################################################
# Build OR-Tools
FROM emscripten AS build-ortools
RUN git clone --depth 1 --branch v9.15 https://github.com/google/or-tools.git
WORKDIR /wrkdir/or-tools
# To use static libs, patch the or-tools CMakeLists.txt files to have BUILD_SHARED_LIBS=OFF
# This needs to be done even though we supply -DBUILD_SHARED_LIBS=OFF from the command line
RUN grep -rn "BUILD_SHARED_LIBS" CMakeLists.txt cmake/ && \
    find CMakeLists.txt cmake/ -type f -exec sed -i '/BUILD_SHARED_LIBS/s/ON/OFF/g' {} +
# Patch this flag to avoid compilation error on OR-Tools v9.15
RUN sed -i 's/ORTOOLS_TARGET_OS_SUPPORTS_THREADS 0/ORTOOLS_TARGET_OS_SUPPORTS_THREADS 1/' ortools/port/os.h
# Patch OR-Tools to recognize the Emscripten wasm64 environment as 64-bit
RUN grep -rn "defined(__aarch64__)" ortools/ && \
    find ortools -type f -exec sed -i 's/defined(__aarch64__)/defined(__aarch64__) || defined(__wasm64__)/g' {} +
RUN source ../emsdk/emsdk_env.sh && \
    emcmake cmake -S. -Bbuild \
    -DBUILD_DEPS:BOOL=ON \
    -DBUILD_TESTING=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_FLATZINC:BOOL=OFF \
    -DBUILD_EXAMPLES:BOOL=OFF \
    -DBUILD_SAMPLES=OFF \
    -DUSE_COINOR:BOOL=OFF \
    -DUSE_HIGHS:BOOL=OFF \
    -DUSE_SCIP:BOOL=OFF \
    -DCMAKE_C_FLAGS="-pthread -m64" \
    -DCMAKE_CXX_FLAGS="-pthread -m64" \
# Need this so that the prebuilt bzip2 is found
    -DBUILD_BZIP2=OFF \
    -DBZIP2_INCLUDE_DIR=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/include \
    -DBZIP2_LIBRARIES=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/lib/wasm64-emscripten/libbz2.a \
    -DBZIP2_LIBRARY_RELEASE=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/lib/wasm64-emscripten/libbz2.a
RUN source ../emsdk/emsdk_env.sh && \
    cmake --build build --config Release --target install -j $(nproc)

################################################################################
# Build bindings
FROM build-ortools AS bindings
WORKDIR /wrkdir
RUN source ./emsdk/emsdk_env.sh && \
    npm install -g typescript
# Patch Emscripten's ts type generation to work with 64-bit build
RUN sed -i 's/if settings.MEMORY64:/if False:/g' emsdk/upstream/emscripten/tools/link.py && \
    sed -i "s/if '--enable-memory64' in metadata.features:/if False:/g" emsdk/upstream/emscripten/tools/link.py
COPY . .
RUN source ./emsdk/emsdk_env.sh && \
    emcmake cmake -S . -B build \
# Need to pass these again here
    -DBZIP2_INCLUDE_DIR=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/include \
    -DBZIP2_LIBRARY_RELEASE=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/lib/wasm64-emscripten/libbz2.a \
    -DBZIP2_LIBRARIES=/wrkdir/emsdk/upstream/emscripten/cache/sysroot/lib/wasm64-emscripten/libbz2.a
RUN source ./emsdk/emsdk_env.sh && \
    cmake --build build

################################################################################
# Copy built bindings to host
VOLUME /wrkdir/result

CMD ["cp", "./build/bindings.js", "./build/bindings.d.ts", "/wrkdir/result/"]
