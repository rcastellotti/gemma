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
