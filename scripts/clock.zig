const std = @import("std");

const sample_count = 1_000_000;
const monotonic_raw: c_int = 4; // CLOCK_MONOTONIC_RAW on Linux.

const Timespec = extern struct {
    tv_sec: c_long,
    tv_nsec: c_long,
};

extern "c" fn clock_gettime(clock_id: c_int, tp: *Timespec) c_int;
extern "c" fn clock_getres(clock_id: c_int, res: *Timespec) c_int;

fn nowNs() u64 {
    var ts: Timespec = undefined;
    if (clock_gettime(monotonic_raw, &ts) != 0) {
        @panic("clock_gettime(CLOCK_MONOTONIC_RAW) failed");
    }
    return @as(u64, @intCast(ts.tv_sec)) * 1_000_000_000 + @as(u64, @intCast(ts.tv_nsec));
}

fn lessThan(_: void, a: u64, b: u64) bool {
    return a < b;
}

pub fn main() void {
    var samples: [sample_count]u64 = undefined;

    var resolution: Timespec = undefined;
    if (clock_getres(monotonic_raw, &resolution) != 0) {
        @panic("clock_getres(CLOCK_MONOTONIC_RAW) failed");
    }
    const resolution_ns = @as(u64, @intCast(resolution.tv_sec)) * 1_000_000_000 +
        @as(u64, @intCast(resolution.tv_nsec));
    std.debug.print("Nominal resolution: {d} ns\n", .{resolution_ns});

    // Warm up the clock.
    for (0..10_000) |_| {
        _ = nowNs();
    }

    for (&samples) |*sample| {
        const start = nowNs();
        asm volatile ("" ::: .{ .memory = true });
        const end = nowNs();
        sample.* = end - start;
    }

    std.mem.sort(u64, &samples, {}, lessThan);

    var identical_readings: usize = 0;
    while (identical_readings < samples.len and samples[identical_readings] == 0) : (identical_readings += 1) {}

    if (identical_readings < samples.len) {
        std.debug.print("Minimum nonzero:    {d} ns\n", .{samples[identical_readings]});
    }
    std.debug.print("Median overhead:    {d} ns\n", .{samples[sample_count / 2]});
    std.debug.print("P99 overhead:       {d} ns\n", .{samples[sample_count * 99 / 100]});
    std.debug.print("Maximum overhead:   {d} ns\n", .{samples[sample_count - 1]});
    std.debug.print("Identical readings: {d}\n", .{identical_readings});
}
