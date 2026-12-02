const std = @import("std");
const Io = std.Io;
const config = @import("../config.zig");

pub fn execute(writer: *Io.Writer, json: bool) !void {
    if (json) {
        try writer.writeAll("[\n");
        for (config.cases, 0..) |tc, i| {
            if (i != 0) try writer.writeAll(",\n");
            try writer.print("  {{\"name\":\"{s}\",\"m\":{d},\"n\":{d},\"k\":{d}}}", .{ tc.name, tc.m, tc.n, tc.p });
        }
        try writer.writeAll("\n]\n");
        return;
    }
    try writer.writeAll("test cases (M x N x K):\n");
    for (config.cases) |tc| {
        try writer.print("  {s}: {d} x {d} x {d}\n", .{ tc.name, tc.m, tc.n, tc.p });
    }
}
