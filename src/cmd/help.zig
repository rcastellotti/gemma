const std = @import("std");
const Io = std.Io;

const help =
    \\GEMMA3 benchmark - by rcastellotti.dev
    \\usage: bench
    \\       bench <help|list|run>
    \\
    \\commands:
    \\  help             show this help
    \\  run              guess what, it runs benchmarks
    \\  list             list test cases and available kernels
    \\
;

pub fn execute(writer: *Io.Writer) !void {
    try writer.writeAll(help);
}
