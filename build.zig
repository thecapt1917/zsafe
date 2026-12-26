const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const mod = b.addModule("zsafe", .{
        .root_source_file = b.path("src/zsafe.zig"),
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

    const run_analyzer = b.addRunArtifact(analyzer_exe);
    const run_analyzer_step = b.step("analyzer", "Run zsafe-analyzer CLI");
    run_analyzer_step.dependOn(&run_analyzer.step);

    const lib_tests = b.addTest(.{
        .root_module = mod,
    });
    const analyzer_tests = b.addTest(.{
        .root_module = analyzer_mod,
    });

    const run_lib_tests = b.addRunArtifact(lib_tests);
    const run_analyzer_tests = b.addRunArtifact(analyzer_tests);
    const test_step = b.step("test", "Run zsafe unit tests");
    test_step.dependOn(&run_lib_tests.step);
    test_step.dependOn(&run_analyzer_tests.step);
}
