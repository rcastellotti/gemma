// Row-major FP32: A[m, p] × B[p, n] = C[m, n].
pub fn ijk(
    m: usize,
    n: usize,
    p: usize,
    a: [*]const f32,
    b: [*]const f32,
    c: [*]f32,
) void {
    for (0..m) |i| {
        for (0..n) |j| {
            const index = i * n + j;
            c[index] = 0.0;
            for (0..p) |k| {
                c[index] += a[i * p + k] * b[k * n + j];
            }
        }
    }
}

// Row-major FP32: A[m, p] × B[p, n] = C[m, n], with the j loop
// innermost so both B and C are traversed contiguously.
pub fn ikj(
    m: usize,
    n: usize,
    p: usize,
    a: [*]const f32,
    b: [*]const f32,
    c: [*]f32,
) void {
    for (0..m) |i| {
        const c_row = c + i * n;
        for (0..n) |j| {
            c_row[j] = 0.0;
        }

        for (0..p) |k| {
            const a_value = a[i * p + k];
            const b_row = b + k * n;
            for (0..n) |j| {
                c_row[j] += a_value * b_row[j];
            }
        }
    }
}
const builtin = @import("builtin");
const build_options = @import("build_options");
const std = @import("std");

// Accelerate's CBLAS entry point. Matrices use row-major storage, matching
// the rest of this benchmark. CBLAS_TRANS/CBLAS_ORDER values are from cblas.h.
const CBLAS_ROW_MAJOR: c_int = 101;
const CBLAS_NO_TRANS: c_int = 111;

extern "c" fn cblas_sgemm(
    order: c_int,
    trans_a: c_int,
    trans_b: c_int,
    m: c_int,
    n: c_int,
    k: c_int,
    alpha: f32,
    a: [*]const f32,
    lda: c_int,
    b: [*]const f32,
    ldb: c_int,
    beta: f32,
    c: [*]f32,
    ldc: c_int,
) void;

// Apple Accelerate's optimized single-precision GEMM. On non-macOS targets,
// selecting this kernel fails explicitly instead of creating an unresolved
// Accelerate dependency.
pub fn accelerate_f32(
    m: usize,
    n: usize,
    p: usize,
    a: [*]const f32,
    b: [*]const f32,
    c: [*]f32,
) void {
    if (comptime builtin.os.tag == .macos) {
        cblas_sgemm(
            CBLAS_ROW_MAJOR,
            CBLAS_NO_TRANS,
            CBLAS_NO_TRANS,
            @intCast(m),
            @intCast(n),
            @intCast(p),
            1.0,
            a,
            @intCast(p),
            b,
            @intCast(n),
            0.0,
            c,
            @intCast(n),
        );
    } else {
        @panic("Accelerate is available only on macOS");
    }
}

extern "c" fn mps_gemm_f32(m: usize, n: usize, k: usize, a: [*]const f32, b: [*]const f32, c: [*]f32) c_int;
extern "c" fn mps_gemm_reset_gpu_time() void;
extern "c" fn mps_gemm_get_gpu_time_ns() u64;

pub fn mps_f32(m: usize, n: usize, k: usize, a: [*]const f32, b: [*]const f32, c: [*]f32) void {
    if (comptime builtin.os.tag != .macos) @panic("MPS is available only on macOS");
    if (comptime !build_options.mps_enabled) @panic("MPS was not enabled at build time");
    const status = mps_gemm_f32(m, n, k, a, b, c);
    if (status != 0) std.debug.panic("MPS GEMM failed (bridge status {d})", .{status});
}

pub fn mps_reset_gpu_time() void {
    if (comptime builtin.os.tag == .macos) mps_gemm_reset_gpu_time();
}

pub fn mps_get_gpu_time_ns() u64 {
    if (comptime builtin.os.tag == .macos) return mps_gemm_get_gpu_time_ns();
    return 0;
}

extern "c" fn coreml_gemm_f32(m: usize, n: usize, k: usize, a: [*]const f32, b: [*]const f32, c: [*]f32) c_int;
extern "c" fn coreml_reset_inference_time() void;
extern "c" fn coreml_get_inference_time_ns() u64;

pub fn coreml_ane_f32(m: usize, n: usize, k: usize, a: [*]const f32, b: [*]const f32, c: [*]f32) void {
    if (comptime builtin.os.tag != .macos or !build_options.ane_enabled) @panic("Core ML ANE backend is disabled");
    const status = coreml_gemm_f32(m, n, k, a, b, c);
    if (status != 0) std.debug.panic("Core ML GEMM failed (bridge status {d})", .{status});
}

pub fn coreml_reset_time() void {
    if (comptime builtin.os.tag == .macos and build_options.ane_enabled) coreml_reset_inference_time();
}

pub fn coreml_get_time_ns() u64 {
    if (comptime builtin.os.tag == .macos and build_options.ane_enabled) return coreml_get_inference_time_ns();
    return 0;
}

