const std = @import("std");
const Io = std.Io;

const help =
    \\GEMMA3 benchmark - by rcastellotti.dev
    \\usage: bench
    \\       bench <help|list [--json]>
    \\       bench run [--case NAME] [--kernel NAME] [--once] [--json]
    \\
    \\commands:
    \\  help             show this help
    \\  list             list test cases
    \\  run              benchmark selected cases and kernels
    \\    --once         collect one timed sample instead of nine
    \\    --json         write machine-readable JSON to stdout
    \\
;

pub fn execute(writer: *Io.Writer) !void {
    try writer.writeAll(help);
}
