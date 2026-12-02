const kernels = @import("./kernels.zig");

pub const Case = struct {
    name: []const u8,
    m: usize,
    n: usize,
    p: usize,
};

pub const cases = [_]Case{
    .{ .name = "xs", .m = 16, .n = 16, .p = 16 }, // ~0.003 MiB
    .{ .name = "s", .m = 64, .n = 64, .p = 64 }, // ~0.047 MiB
    .{ .name = "m", .m = 128, .n = 128, .p = 128 }, // 0.1875 MiB
    .{ .name = "l", .m = 256, .n = 256, .p = 256 }, // 0.75 MiB
    .{ .name = "xl", .m = 512, .n = 512, .p = 512 }, // 3 MiB
    .{ .name = "2xl", .m = 1024, .n = 1024, .p = 1024 }, // 12 MiB
    .{ .name = "3xl", .m = 2048, .n = 2048, .p = 2048 }, // 48 MiB
    .{ .name = "4xl", .m = 4096, .n = 4096, .p = 4096 }, // 192 MiB
    .{ .name = "5xl", .m = 8192, .n = 8192, .p = 8192 }, // 192 MiB
    // Non-square matrices and awkward SIMD/tile tails.
    // .{ .name = "tall", .m = 512, .n = 64, .k = 256 },
    // .{ .name = "wide", .m = 64, .n = 256, .k = 512 },
    // .{ .name = "irregular", .m = 127, .n = 131, .k = 129 },
};

pub const KernelFn = *const fn (
    usize,
    usize,
    usize,
    [*]const f32,
    [*]const f32,
    [*]f32,
) void;

pub const Kernel = struct {
    name: []const u8,
    run: KernelFn,
    reset_gpu_time: ?*const fn () void = null,
    get_gpu_time_ns: ?*const fn () u64 = null,
    reset_coreml_time: ?*const fn () void = null,
    get_coreml_time_ns: ?*const fn () u64 = null,
};

const base_ks = [_]Kernel{
    .{ .name = "ijk", .run = &kernels.ijk },
    .{ .name = "ikj", .run = &kernels.ikj },
    .{ .name = "accelerate", .run = &kernels.accelerate_f32 },
};

const mps_ks = if (@import("builtin").os.tag == .macos)
    [_]Kernel{.{
        .name = "mps",
        .run = &kernels.mps_f32,
        .reset_gpu_time = &kernels.mps_reset_gpu_time,
        .get_gpu_time_ns = &kernels.mps_get_gpu_time_ns,
    }}
else
    [_]Kernel{};

const coreml_ks = if (@import("builtin").os.tag == .macos and @import("builtin").cpu.arch == .aarch64)
    [_]Kernel{.{
        .name = "coreml",
        .run = &kernels.coreml_ane_f32,
        .reset_coreml_time = &kernels.coreml_reset_time,
        .get_coreml_time_ns = &kernels.coreml_get_time_ns,
    }}
else
    [_]Kernel{};

pub const ks = base_ks ++ mps_ks ++ coreml_ks;
