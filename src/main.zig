const std = @import("std");
const help = @import("cmd/help.zig");
const list = @import("cmd/list.zig");
const run = @import("cmd/run.zig");

const Command = union(enum) {
    help,
    list: bool,
    run: run.Options,
};

pub fn main(init: std.process.Init) void {
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &.{});
    var stderr = std.Io.File.stderr().writerStreaming(init.io, &.{});
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch |err| exitWithError(&stderr.interface, err);
    const command = parseArgs(args[1..], &stderr.interface) catch |err| exitWithError(&stderr.interface, err);
    const result = switch (command) {
        .help => help.execute(&stdout.interface),
        .list => |json| list.execute(&stdout.interface, json),
        .run => |options| run.execute(init.io, options, &stdout.interface, &stderr.interface),
    };
    result catch |err| exitWithError(&stderr.interface, err);
}

fn exitWithError(stderr: *std.Io.Writer, err: anyerror) noreturn {
    if (err != error.InvalidArgument) {
        stderr.print("bench: {s}\n", .{@errorName(err)}) catch {};
    }
    std.process.exit(1);
}

fn parseArgs(args: []const [:0]const u8, stderr: *std.Io.Writer) !Command {
    if (args.len == 0) return .help;

    const name = args[0];
    const rest = args[1..];

    if (std.mem.eql(u8, name, "run")) {
        return .{ .run = try run.parseOptions(rest, stderr) };
    }

    if (std.mem.eql(u8, name, "list")) {
        if (rest.len == 0) return .{ .list = false };
        if (rest.len == 1 and std.mem.eql(u8, rest[0], "--json")) return .{ .list = true };
        try stderr.writeAll("list accepts only --json\n");
        return error.InvalidArgument;
    }

    const command: Command = if (std.mem.eql(u8, name, "help"))
        .help
    else {
        try stderr.print("unknown command: {s}\n", .{name});
        return error.InvalidArgument;
    };

    if (rest.len != 0) {
        try stderr.print("{s} does not accept arguments\n", .{name});
        return error.InvalidArgument;
    }

    return command;
}
