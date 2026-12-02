const std = @import("std");
const Io = std.Io;
const config = @import("../config.zig");

pub fn execute(writer: *Io.Writer) !void {
    try writer.writeAll("test cases (M x N x K):\n");
    for (config.cases) |tc| {
        try writer.print("  {s}: {d} x {d} x {d}\n", .{ tc.name, tc.m, tc.n, tc.p });
    }
    try writer.writeAll("\navailable kernels:\n");
    for (config.ks) |kernel| {
        const accelerator = if (kernel.get_gpu_time_ns != null)
            "GPU"
        else if (kernel.get_coreml_time_ns != null)
            "ANE"
        else
            "CPU";
        try writer.print("  {s}/{s}\n", .{ accelerator, kernel.name });
    }
}
