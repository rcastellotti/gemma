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

// Row-major FP32: A[m, p] × B[p, n] = C[m, n].
// The innermost j loop traverses B and C contiguously.
pub fn ikj(
    m: usize,
    n: usize,
    p: usize,
    a: [*]const f32,
    b: [*]const f32,
    c: [*]f32,
) void {
    for (0..m) |i| {
        for (0..n) |j| {
            c[i * n + j] = 0.0;
        }
        for (0..p) |k| {
            for (0..n) |j| {
                const index = i * n + j;
                c[index] += a[i * p + k] * b[k * n + j];
            }
        }
    }
}

// Row-major FP32 GEMM with explicit hoisting out of the inner j loop.
pub fn ikj_hoist(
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

// Each SIMD lane updates one column of the same output row.
pub fn ikj_vectorized(
    m: usize,
    n: usize,
    p: usize,
    a: [*]const f32,
    b: [*]const f32,
    c: [*]f32,
) void {
    // this is the value returned by  std.simd.suggestVectorLength(f32)
    // 4 floats, 128 bits, maps to the hardware specification (NEON)
    const lanes = 4;
    const Vec = @Vector(lanes, f32);
    const vector_end = n - n % lanes;

    for (0..m) |i| {
        const c_row = c + i * n;
        @memset(c_row[0..n], 0.0);
        for (0..p) |k| {
            const a_value = a[i * p + k];
            const av: Vec = @splat(a_value);
            const b_row = b + k * n;
            var j: usize = 0;
            while (j < vector_end) : (j += lanes) {
                const bv: Vec = b_row[j..][0..lanes].*;
                const cv: Vec = c_row[j..][0..lanes].*;
                c_row[j..][0..lanes].* = cv + av * bv;
            }
            // handling the tail (remaining n%4 columns, if any)
            for (vector_end..n) |tail| {
                c_row[tail] += a_value * b_row[tail];
            }
        }
    }
}
