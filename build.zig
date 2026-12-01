const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const is_macos = target.result.os.tag == .macos;
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{ .name = "bench", .root_module = mod });
    if (target.result.os.tag == .macos) {
        const sdk_path = std.mem.trim(u8, b.run(&.{ "xcrun", "--show-sdk-path" }), "\r\n");
        const frameworks_path = b.fmt("{s}/System/Library/Frameworks", .{sdk_path});
        mod.addSystemFrameworkPath(.{ .cwd_relative = frameworks_path });
        mod.addCSourceFiles(.{ .files = &.{"src/mps_bridge.m"}, .flags = &.{"-fobjc-arc"} });
        mod.linkFramework("Foundation", .{});
        mod.linkFramework("Metal", .{});
        mod.linkFramework("MetalPerformanceShaders", .{});
        mod.linkFramework("Accelerate", .{});
    }
    if (is_macos and target.result.cpu.arch == .aarch64) {
        mod.addCSourceFiles(.{ .files = &.{"src/coreml_bridge.m"}, .flags = &.{"-fobjc-arc"} });
        mod.linkFramework("CoreML", .{});
        mod.linkFramework("Foundation", .{});
        const model_builder = b.addSystemCommand(&.{ "python3", "scripts/build_coreml_models.py" });
        model_builder.setCwd(b.path("."));
        exe.step.dependOn(&model_builder.step);
    }
    b.installArtifact(exe);

    const clock_mod = b.createModule(.{
        .root_source_file = b.path("scripts/clock.zig"),
        .target = target,
        .optimize = optimize,
    });
    const clock_exe = b.addExecutable(.{ .name = "clock", .root_module = clock_mod });

    const run_clock = b.addRunArtifact(clock_exe);
    const clock_step = b.step("clock", "Measure monotonic clock overhead");
    clock_step.dependOn(&run_clock.step);
}
