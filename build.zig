const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const mod = b.addModule("zsafe", .{
        .root_source_file = b.path("src/zsafe.zig"),
        .target = target,
        .optimize = optimize,
    });

    const analyzer_rules_mod = b.createModule(.{
        .root_source_file = b.path("analyzer/src/rules.zig"),
        .target = target,
        .optimize = optimize,
    });

    const analyzer_mod = b.createModule(.{
        .root_source_file = b.path("analyzer/src/main.zig"),
        .target = target,
        .optimize = optimize,
    });

    const analyzer_exe = b.addExecutable(.{
        .name = "zsafe-analyzer",
        .root_module = analyzer_mod,
    });
    b.installArtifact(analyzer_exe);

    const lsp_mod = b.createModule(.{
        .root_source_file = b.path("lsp/src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "analyzer_rules", .module = analyzer_rules_mod },
        },
    });

    const lsp_exe = b.addExecutable(.{
        .name = "zsafe-lsp",
        .root_module = lsp_mod,
    });
    b.installArtifact(lsp_exe);

    // Runnable examples
    const examples_step = b.step("examples", "Build and run zsafe examples");
    const example_files = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "example-ownership", .path = "examples/ownership.zig" },
        .{ .name = "example-scope", .path = "examples/scope.zig" },
        .{ .name = "example-safe-array", .path = "examples/safe_array.zig" },
        .{ .name = "example-sync", .path = "examples/sync.zig" },
    };
    for (example_files) |ex| {
        const ex_mod = b.createModule(.{
            .root_source_file = b.path(ex.path),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "zsafe", .module = mod }},
        });
        const ex_exe = b.addExecutable(.{ .name = ex.name, .root_module = ex_mod });
        const run_ex = b.addRunArtifact(ex_exe);
        examples_step.dependOn(&run_ex.step);
    }

    // Benchmark
    const bench_mod = b.createModule(.{
        .root_source_file = b.path("bench/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zsafe", .module = mod }},
    });
    const bench_exe = b.addExecutable(.{ .name = "zsafe-bench", .root_module = bench_mod });
    const run_bench = b.addRunArtifact(bench_exe);
    const bench_step = b.step("bench", "Run zsafe micro-benchmarks");
    bench_step.dependOn(&run_bench.step);

    // Tests
    const lib_tests = b.addTest(.{ .root_module = mod });
    const analyzer_tests = b.addTest(.{ .root_module = analyzer_mod });
    const lsp_tests = b.addTest(.{ .root_module = lsp_mod });

    const test_step = b.step("test", "Run zsafe unit tests");
    test_step.dependOn(&b.addRunArtifact(lib_tests).step);
    test_step.dependOn(&b.addRunArtifact(analyzer_tests).step);
    test_step.dependOn(&b.addRunArtifact(lsp_tests).step);
}
