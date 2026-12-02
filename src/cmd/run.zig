const std = @import("std");
const config = @import("../config.zig");

const target_batch_ns: u64 = 50_000_000;
const max_iterations: usize = 1 << 20;
const sample_count = 9;

pub const Options = struct {
    case: ?[]const u8 = null,
    kernels: [config.ks.len]bool = @splat(false),
    has_kernel_filter: bool = false,
};

pub fn parseOptions(
    args: []const [:0]const u8,
    stderr: *std.Io.Writer,
) !Options {
    var options: Options = .{};
    var remaining = args;
    while (remaining.len > 0) {
        const arg = remaining[0];
        remaining = remaining[1..];

        if (std.mem.eql(u8, arg, "--case")) {
            const name = try takeValue(&remaining, arg, stderr);
            for (config.cases) |tc| {
                if (std.mem.eql(u8, tc.name, name)) break;
            } else {
                try stderr.print("unknown test case: {s}\n", .{name});
                return error.InvalidArgument;
            }
            options.case = name;
        } else if (std.mem.eql(u8, arg, "--kernel")) {
            const name = try takeValue(&remaining, arg, stderr);
            var found = false;
            for (config.ks, 0..) |kernel, i| {
                if (kernelMatches(kernel, name)) {
                    options.kernels[i] = true;
                    found = true;
                }
            }
            if (!found) {
                try stderr.print("unknown kernel: {s}\n", .{name});
                return error.InvalidArgument;
            }
            options.has_kernel_filter = true;
        } else {
            try stderr.print("unknown option: {s}\n", .{arg});
            return error.InvalidArgument;
        }
    }
    return options;
}

fn kernelMatches(kernel: config.Kernel, requested: []const u8) bool {
    const slash = std.mem.indexOfScalar(u8, requested, '/') orelse
        return std.mem.eql(u8, kernel.name, requested);
    const accelerator = requested[0..slash];
    const stem = requested[slash + 1 ..];
    const actual_accelerator: []const u8 = if (kernel.get_gpu_time_ns != null)
        "GPU"
    else if (kernel.get_coreml_time_ns != null)
        "ANE"
    else
        "CPU";
    if (!std.mem.eql(u8, accelerator, actual_accelerator)) return false;

    if (std.mem.startsWith(u8, kernel.name, stem)) return true;
    const suffix: []const u8 = if (std.mem.endsWith(u8, kernel.name, "-ane-f32"))
        "-ane-f32"
    else if (std.mem.endsWith(u8, kernel.name, "-f32"))
        "-f32"
    else
        "";
    const short_name = kernel.name[0 .. kernel.name.len - suffix.len];
    return std.mem.startsWith(u8, short_name, stem);
}

fn takeValue(
    remaining: *[]const [:0]const u8,
    flag: []const u8,
    stderr: *std.Io.Writer,
) ![]const u8 {
    if (remaining.len == 0 or remaining.*[0].len == 0 or
        std.mem.startsWith(u8, remaining.*[0], "--"))
    {
        try stderr.print("{s} requires a value\n", .{flag});
        return error.InvalidArgument;
    }
    const value = remaining.*[0];
    remaining.* = remaining.*[1..];
    return value;
}

pub fn execute(
    io: std.Io,
    options: Options,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !void {
    const allocator = std.heap.page_allocator;
    var table: std.Io.Writer.Allocating = .init(allocator);
    defer table.deinit();

    try table.writer.print("\n{s: <6} {s: <24} {s: >4} {s: >6} {s: >6} {s: >12} {s: >12}\n", .{
        "case", "kernel", "M", "N", "K", "ms", "GFLOP/s",
    });

    try run(
        io,
        options,
        allocator,
        &table.writer,
        stderr,
    );

    try stdout.writeAll(table.written());
}

fn run(
    io: std.Io,
    options: Options,
    allocator: std.mem.Allocator,
    table: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !void {
    var index: usize = 0;
    for (config.cases) |tc| {
        if (options.case) |name| {
            if (!std.mem.eql(u8, tc.name, name)) continue;
        }
        index += 1;
        try stderr.print("running case: {s}\n", .{tc.name});
        try runCase(io, tc, options, allocator, table, stderr);
    }
}

fn runCase(
    io: std.Io,
    tc: config.Case,
    options: Options,
    allocator: std.mem.Allocator,
    table: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !void {
    const a = try allocator.alloc(f32, tc.m * tc.p);
    defer allocator.free(a);
    const b = try allocator.alloc(f32, tc.p * tc.n);
    defer allocator.free(b);
    const c = try allocator.alloc(f32, tc.m * tc.n);
    defer allocator.free(c);

    var prng = std.Random.DefaultPrng.init(0xc4ff3111e);
    const random = prng.random();
    fillRandom(a, random);
    fillRandom(b, random);

    for (config.ks, 0..) |kernel, kernel_index| {
        if (options.has_kernel_filter and !options.kernels[kernel_index]) continue;

        try stderr.print("  running kernel: {s}\n", .{kernel.name});

        var iterations: usize = 1;
        while (true) {
            const timing = try runBatch(io, kernel, tc, iterations, a, b, c);
            if (timing.host_ns >= target_batch_ns or iterations >= max_iterations) break;
            iterations *= 2;
        }

        var host_samples: [sample_count]f64 = undefined;
        var gpu_samples: [sample_count]f64 = undefined;
        var coreml_samples: [sample_count]f64 = undefined;
        for (0..sample_count) |i| {
            try stderr.print("    iteration {d}/{d}\n", .{ i + 1, sample_count });
            const timing = try runBatch(io, kernel, tc, iterations, a, b, c);
            host_samples[i] = asFloat(timing.host_ns) / asFloat(iterations);
            gpu_samples[i] = asFloat(timing.gpu_ns) / asFloat(iterations);
            coreml_samples[i] = asFloat(timing.coreml_ns) / asFloat(iterations);
        }
        std.mem.sort(f64, &host_samples, {}, comptime std.sort.asc(f64));
        std.mem.sort(f64, &gpu_samples, {}, comptime std.sort.asc(f64));
        std.mem.sort(f64, &coreml_samples, {}, comptime std.sort.asc(f64));

        const host_ns = host_samples[sample_count / 2];
        const gpu_ns = gpu_samples[sample_count / 2];
        const coreml_ns = coreml_samples[sample_count / 2];
        const operations = 2.0 * asFloat(tc.m) * asFloat(tc.n) * asFloat(tc.p);
        const host_gflops = operations / host_ns;
        const gpu_gflops = if (gpu_ns > 0) operations / gpu_ns else 0;
        const coreml_gflops = if (coreml_ns > 0) operations / coreml_ns else 0;

        if (kernel.get_gpu_time_ns != null) {
            const label = try std.fmt.allocPrint(allocator, "GPU/{s}", .{kernel.name});
            defer allocator.free(label);
            try table.print("{s: <6} {s: <24} {d: >4} {d: >6} {d: >6} {d: >12.4} {d: >12.3}\n", .{
                tc.name, label, tc.m, tc.n, tc.p, gpu_ns / 1e6, gpu_gflops,
            });
        } else if (kernel.get_coreml_time_ns != null) {
            const label = try std.fmt.allocPrint(allocator, "ANE/{s}", .{kernel.name});
            defer allocator.free(label);
            try table.print("{s: <6} {s: <24} {d: >4} {d: >6} {d: >6} {d: >12.4} {d: >12.3}\n", .{
                tc.name, label, tc.m, tc.n, tc.p, coreml_ns / 1e6, coreml_gflops,
            });
        } else {
            const label = try std.fmt.allocPrint(allocator, "CPU/{s}", .{kernel.name});
            defer allocator.free(label);
            try table.print("{s: <6} {s: <24} {d: >4} {d: >6} {d: >6} {d: >12.4} {d: >12.3}\n", .{
                tc.name, label, tc.m, tc.n, tc.p, host_ns / 1e6, host_gflops,
            });
        }
    }
}

fn runBatch(
    io: std.Io,
    kernel: config.Kernel,
    tc: config.Case,
    iterations: usize,
    a: []const f32,
    b: []const f32,
    c: []f32,
) !BatchTiming {
    if (kernel.reset_gpu_time) |reset| reset();
    if (kernel.reset_coreml_time) |reset| reset();
    const start = std.Io.Timestamp.now(io, .awake);
    for (0..iterations) |_| {
        kernel.run(tc.m, tc.n, tc.p, a.ptr, b.ptr, c.ptr);
        asm volatile ("" ::: .{ .memory = true });
    }
    const elapsed = start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds;
    if (elapsed <= 0) return error.InsufficientClockResolution;
    const gpu_ns: u64 = if (kernel.get_gpu_time_ns) |get| get() else 0;
    const coreml_ns: u64 = if (kernel.get_coreml_time_ns) |get| get() else 0;
    return .{ .host_ns = @intCast(elapsed), .gpu_ns = gpu_ns, .coreml_ns = coreml_ns };
}

const BatchTiming = struct { host_ns: u64, gpu_ns: u64, coreml_ns: u64 };

fn fillRandom(matrix: []f32, random: std.Random) void {
    for (matrix) |*value| {
        value.* = random.float(f32);
    }
}

fn asFloat(value: anytype) f64 {
    return @floatFromInt(value);
}
