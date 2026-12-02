const std = @import("std");
const Io = std.Io;

const help =
    \\GEMMA3 benchmark - by rcastellotti.dev
    \\usage: bench
    \\       bench <help|list>
    \\       bench run [--case NAME] [--kernel NAME] [--once]
    \\
    \\commands:
    \\  help             show this help
    \\  list             list test cases
    \\  run              benchmark selected cases and kernels
    \\    --once         collect one timed sample instead of nine
    \\
;

pub fn execute(writer: *Io.Writer) !void {
    try writer.writeAll(help);
}
