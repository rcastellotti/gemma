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
