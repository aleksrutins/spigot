// Intentionally empty: this target only vends the CLibArchive module
// map (declarations for the system libarchive). It links -larchive via
// Package.swift linkerSettings; there is no code to compile here beyond
// satisfying the build system's expectation of a compilable target.
#include "CLibArchive.h"
