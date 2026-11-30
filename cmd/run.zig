const std = @import("std");
const config = @import("../config.zig");

pub const Options = struct {
    case: ?[]const u8 = null,
    kernel: ?[]const u8 = null,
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
                try stderr.print("unknown test case: {s}\navailable test cases:", .{name});
                for (config.cases) |tc| try stderr.print(" {s}", .{tc.name});
                try stderr.writeByte('\n');
                return error.InvalidArgument;
            }
            options.case = name;
        } else if (std.mem.eql(u8, arg, "--kernel")) {
            const name = try takeValue(&remaining, arg, stderr);
            for (config.kernels) |kernel| {
                if (std.mem.eql(u8, kernel.name, name)) break;
            } else {
                try stderr.print("unknown kernel: {s}\navailable kernels:", .{name});
                if (config.kernels.len == 0) try stderr.writeAll(" none");
                for (config.kernels) |kernel| try stderr.print(" {s}", .{kernel.name});
                try stderr.writeByte('\n');
                return error.InvalidArgument;
            }
            options.kernel = name;
        } else {
            try stderr.print("unknown option: {s}\n", .{arg});
            return error.InvalidArgument;
        }
    }
    return options;
}

fn takeValue(
    remaining: *[]const [:0]const u8,
    flag: []const u8,
    stderr: *std.Io.Writer,
) ![]const u8 {
    if (remaining.len == 0 or remaining.*[0].len == 0 or std.mem.startsWith(u8, remaining.*[0], "--")) {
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
    if (config.kernels.len == 0) {
        try stderr.writeAll("bench: no benchmark kernels configured\n");
        return error.NoKernels;
    }

    const allocator = std.heap.page_allocator;
    var table: std.Io.Writer.Allocating = .init(allocator);
    defer table.deinit();
    try table.writer.writeAll("case             kernel            M      N      K    time (ms)    GFLOP/s\n");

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
    const total = if (options.case == null) config.cases.len else 1;
    var index: usize = 0;
    for (config.cases) |tc| {
        if (options.case) |name| {
            if (!std.mem.eql(u8, tc.name, name)) continue;
        }
        index += 1;
        try stderr.print("[{d}/{d}] {s} ({d}x{d}x{d})\n", .{ index, total, tc.name, tc.m, tc.n, tc.p });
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

    for (config.kernels) |kernel| {
        if (options.kernel) |name| {
            if (!std.mem.eql(u8, kernel.name, name)) continue;
        }

        try stderr.print("  running {s} with kernel {s}\n", .{ tc.name, kernel.name });
        const start = std.Io.Timestamp.now(io, .awake);
        kernel.run(tc.m, tc.n, tc.p, a.ptr, b.ptr, c.ptr);
        asm volatile ("" ::: .{ .memory = true });
        const elapsed = start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds;
        if (elapsed == 0) return error.InsufficientClockResolution;
        const ns = asFloat(elapsed);
        const operations = 2.0 * asFloat(tc.m) * asFloat(tc.n) * asFloat(tc.p);
        const ms = ns / 1e6;
        const gflops = operations / ns;

        try table.print("{s: <16} {s: <16} {d: >4} {d: >6} {d: >6} {d: >12.4} {d: >11.3}\n", .{
            tc.name, kernel.name, tc.m, tc.n, tc.p, ms, gflops,
        });
    }
}

fn fillRandom(matrix: []f32, random: std.Random) void {
    for (matrix) |*value| {
        value.* = random.float(f32);
    }
}

fn asFloat(value: anytype) f64 {
    return @floatFromInt(value);
}
