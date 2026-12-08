const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = .{
        .cpu_model = .native,
    } });
    const optimize = b.option(
        std.builtin.Optimize,
        "optimize",
        "Prioritize performance, safety, or binary size",
    ) orelse .fast;
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{ .name = "bench", .root_module = mod });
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
