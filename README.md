# GEMM{Android, AMD, Apple Silicon}

pardon my french across the entire report, i'd rather have you think i am a skid than have you try to eyeball whether
this was gippity generated.

## benchmarking methodology

how do we benchmark some function? is this a good way?

```c
start = clock();
gemm_kernel(...);
end = clock();
time = end - start;
```

well, no, as it turns out it's a very bad idea, and for several different reasons:

1. `clock()` from `time.h` measures CPU time, not actual elapsed time (wall clock)
2. multithreading breaks the interpretation
3. granularity might introduce significant errors for the fastest kernels
4. it does not measure GPU/DSP time

let's cover every case before discussing what to use instead:

### CPU time vs wall clock

CPU time is a measure of how much time the CPU spends executing a process, so, if the OS scheduler decides to pull a
prank on us and deschedule a process for, let's say 2ms, something that ran in 10 ms can be reported as having run for
8ms, that's bad.

### multithreading breaks the interpretation

let's say we break up some operation in mutliple threads and it runs for 10ms per core across 4 cores. on POSIX systems
`clock()` accumulates time across different threads, so an operation that took 10ms in total would be reported as having
run for 40ms. if we were to use that time as a measurement of GFLOPs with the following formula:

$$ \text{GFLOP/s}=\frac{2MNK}{t\cdot10^9} $$

we would be off of a factor of 4, that too is bad.

## granularity might introduce significant errors for the fastest kernels

`clock()` returns a value of type `clock_t`, which can be converted to seconds using `CLOCKS_PER_SEC` (typically defined
at `1_000_000`, one microsecond). for small and very fast GEMM kernels executing in hundreds of microseconds this
introduces significant errors, additionally `CLOCKS_PER_SEC` deos not represent CPU frequency nor actual timer
resolution, you guessed it, that too is bad.

## it does not measure GPU/DSP time

the moment we offload computation to a GPU or DSP we are totally lost, the accelerators might be computing bilions of
floating point operations while the CPU is simply waiting for them, bad bad!!!

## la cura (battiato)

adopting a monotonic (strictly non-decrasing) wall-clock fixes every problem above:

```c
#include <stdint.h>
#include <time.h>

static inline uint64_t now_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}
```

then:

```c
uint64_t start = now_ns();
gemm(...);
uint64_t elapsed = now_ns() - start;
```

and one more: `gettimeofday` can jump if NTP adjusts the clock.

every problem? okay, got me, i lied, of course this is not measuring performance for accelerators
that's something for later, spoiler: we will use accelerator specific timers.

ok, so... good to go? not quite. the `16×16×16` case takes about 1.4 microseconds, so even a few tens of nanoseconds
spent reading the clock can show up in the measurement. a first improvement is to time a batch of calls and divide the
elapsed time by the number of calls:

```c
#define ITERATIONS 10000

start = now_ns();
for (i = 0; i < ITERATIONS; i++) {
  gemm_kernel(...);
}
end = now_ns();
time_per_call = (double)(end - start) / ITERATIONS;
```

that gives us a batch of roughly 14 ms for the tiny case, with just two clock reads. but 10,000 iterations get expensive
as the matrices grow, so we use a *calibration* loop to pick an iteration count for each case. we start with one
iteration and double the count until the batch reaches 50 ms or we hit the iteration cap:

```c
#define TARGET_TIME 0.05
#define MAX_ITERS ((size_t)1 << 20)

size_t iterations = 1;

while (1) {
  double elapsed = run_batch(fn, M, N, K, A, B, C, iterations);
  if (elapsed >= TARGET_TIME || iterations >= MAX_ITERS) {
    break;
  }
  iterations *= 2;
}
```

why 50 ms? to get a sense of the timing cost, we ran `scripts/clock.zig` to time an empty region one million times on
our linux machine:

```text
Nominal resolution: 1 ns
Minimum nonzero:    10 ns
Median overhead:    20 ns
P99 overhead:       40 ns
Maximum overhead:   70051 ns
Identical readings: 0
```

the median empty-region measurement was 20 ns, and the 99th percentile was 40 ns. if we want a timing cost of 40 ns to
account for at most 0.1% of a measurement, the batch needs to last at least 40 µs. at our 50 ms target, those same 40 ns
account for just 0.00008% of the measured time.

ok, we are done, or are we?

many other phenomena could influence our measurements, such as:

- CPU frequency wobble
- OS scheduling
- Cache state
- Background processes

we can mitigate those by simply running a benchmark, for example, 9 times and computing the median execution time, and i
actually mean the median, not the average, to make our measurements more resistant to unfortunate sheduling events and
other outliers, sort and pick the median, that's it.

```python
# perdoname por mi python loquito
times = [10.2, 10.1, 10.3, 48.7, 10.0, 10.2, 10.1, 25.4, 10.3]
times.sort() # [10.0, 10.1, 10.1, 10.2, 10.2, 10.3, 10.3, 25.4, 48.7]
median = times[len(times) // 2] # 10.20ms
mean = sum(times) / len(times) # 16.14ms
```

once we put everything together, the final benchmarking methodology looks something like this:

```c
#define TARGET_TIME 0.05
#define MAX_ITERS ((size_t)1 << 20)
#define SAMPLES 9

static double benchmark(gemm_fn fn,
                        size_t M, size_t N, size_t K,
                        const float *A, const float *B, float *C ) {
  size_t iterations = 1;
  double samples[SAMPLES];

  // 1. calibrate
  while (1) {
    double elapsed = run_batch( fn, M, N, K, A, B, C, iterations );
    if (elapsed >= TARGET_TIME || iterations >= MAX_ITERS) break;
    iterations *= 2;
  }

  // 2. collect samples (seconds per call)
  for (size_t i = 0; i < SAMPLES; i++) {
    samples[i] = run_batch( fn, M, N, K, A, B, C, iterations ) / iterations;
  }

  // 3. sort and return the median
  qsort(samples, SAMPLES, sizeof(double), compare_double);
  return samples[SAMPLES / 2];
}
```

finally, we can compute the execution time in milliseconds and the throughput in GFLOP/s:

```c
double seconds = benchmark(fn, M, N, K, A, B, C);
double ms = seconds * 1e3;
double gflops = (2.0 * M * N * K) / (seconds * 1e9);
```

a few other things to keep in mind:

+ GFLOPs are a much better measurement than timing, as it allows comparing across different sizes and agains hardware's
theoretical peak.
+ timing cannot meaningfully guide us in implementation, we will use
  [`perf`](https://man7.org/linux/man-pages/man1/perf.1.html) and [other](https://www.amd.com/en/developer/uprof.html)
  [tools](https://developer.apple.com/tutorials/instruments) to measure what the current local minima is and to go past
  it 
+ we need to add some correctness check, as fast and wrong is just wrong, sorry, i don't make the rules


## `CPU/ijk`

the problem with this kernel is that with row-major matrices `A[i,k]` is
accessed contiguosly, while `B [k,j]` jumps an entire row on every inner-loop
iteration. this access pattern has clearly poor locality, thus it causes a lot
of cache misses, plainly illustrated:

```

A = [ a00 a01 ]     B = [ b00 b01 ]
    [ a10 a11 ]         [ b10 b11 ]
```
to compute the first output row, this kernel visits B by columns: 

```
C[0,0]: b00 → b10
C[0,1]: b01 → b11
```

but, in memory B is stored in row-major order:

```
b00 b01 | b10 b11
```

thus each inner loop jumps over b01 to reach the next value.

Inspecting the trace saved in `traces/ijk-xl.trace` (`./zig-out/bin/bench run --kernel CPU/ijk --case xl --once`) we can
see:

```sh
* All *
├─ Cycles                  769.228.188
├─ L1D Cache Load Misses   189.019.072
├─ L1D Cache Store Misses   11.099.477
└─ L1D TLB Misses               85.461

```

This means every 4.1 cycles on average we miss cache and have to fetch data in slower memory, this seems to be the major
bottleneck for this kernel, let's move on to `ikj`.

## `CPU/ikj`

the ikj swaps the order of operations, in the example above, to compute the first row it visits visits B by rows:
```
b00 → b01
b10 → b11
```
thus elements are likely to already be in caches, we can measure the effect of this simple reordering:

Inspecting the trace saved in `traces/ikj-xl.trace` (`./zig-out/bin/bench run --kernel CPU/ikj --case xl --once`) we can
see:

```sh
* All *
├─ Cycles                  696.906.560
├─ L1D Cache Load Misses     3.050.011
├─ L1D Cache Store Misses      309.168
└─ L1D TLB Misses               12.927
```

furthermore, the compiler is now able to do unrolling with a factor of 6:

```sh
zig build-exe src/main.zig  -O ReleaseFast -mcpu=native -femit-asm=/tmp/bench.s
```

```asm
LBB241_17:
    add     x13, x28, x11
    add     x14, x10, x11

    ldr     s1, [x14]           // j + 0
    fmul    s1, s0, s1
    ldp     s2, s3, [x13]
    fadd    s1, s2, s1
    str     s1, [x13]

    ldr     s1, [x14, #4]       // j + 1
    fmul    s1, s0, s1
    fadd    s1, s3, s1
    str     s1, [x13, #4]

    ldr     s1, [x14, #8]       // j + 2
    fmul    s1, s0, s1
    ldp     s2, s3, [x13, #8]
    fadd    s1, s2, s1
    str     s1, [x13, #8]

    ldr     s1, [x14, #12]      // j + 3
    fmul    s1, s0, s1
    fadd    s1, s3, s1
    str     s1, [x13, #12]

    ldr     s1, [x14, #16]      // j + 4
    fmul    s1, s0, s1
    ldp     s2, s3, [x13, #16]
    fadd    s1, s2, s1
    str     s1, [x13, #16]

    ldr     s1, [x14, #20]      // j + 5
    fmul    s1, s0, s1
    fadd    s1, s3, s1
    str     s1, [x13, #20]

    add     x11, x11, #24       // advance six f32 values
    adds    x12, x12, #6
    b.ne    LBB241_17           
  ```

With this kernel in the `xl` test case we advance through `B` in 4 byte steps (compared to the previous 512*4=2048 steps)
this massively reduces the `L1D Cache Load misses`, but this approach can be further refined, with the following kernel


## `CPU/ikj_hoist`

A quick improvement we can immediately do is storing `a_value` once per k and use it for the next 512 updates.

In this case, the recorded cycle count drops by around 27.52%, from 696,906,560 to 505,108,854.
L1D cache load misses also decrease from 3,050,011 to 2,625,510, and store misses decrease from 309,168 to 198,193.

```sh
* All *
├─ Cycles                  505.108.854      n/a
├─ L1D Cache Load Misses     2.625.510      n/a
├─ L1D Cache Store Misses      198.193      n/a
└─ L1D TLB Misses               13.159      n/a
```

let' s quickly recap the numbers before moving to a slightly more advanced optimitazion technique:


```sh
rc@bearbook ~/g/gemma (main)> ./zig-out/bin/bench run --case xl  --once 2>/dev/null

case             kernel              M      N      K    time (ms)     GFLOP/s
xl               CPU/ijk           512    512    512     108.8659       2.466
xl               CPU/ikj           512    512    512      40.3218       6.657
xl               CPU/ikj_hoist     512    512    512      29.1832       9.198
```

todo: move this in the bechmarking section under the roofline model subsection with some explanation


## Measuring serial memory bandwidth

The development shell also provides the upstream STREAM Triad benchmark, fetched and hash-pinned by Nix. Run it with:

```sh
nix develop
stream
```

The package uses 32 million double-precision elements per array (about 768 MiB total across three arrays) and 20 iterations, so the data set is larger than cache. Use the `Triad` best rate in `MB/s`; divide by 1000 to convert it to decimal `GB/s`. Repeat runs while the machine is idle and use a representative median.

On macOS, the STREAM wrapper requests `QOS_CLASS_USER_INITIATED`, which biases scheduling toward performance cores. macOS does not provide a supported public API to pin a thread to a specific core, so this is a scheduling preference rather than a guarantee. The M2's published 100 GB/s is whole-chip bandwidth and should not be used as the single-thread result.

```
rc@bearbook ~/g/gemma (feat/roofline-stream-analysis)> stream
-------------------------------------------------------------
STREAM version $Revision: 5.10 $
-------------------------------------------------------------
This system uses 8 bytes per array element.
-------------------------------------------------------------
Array size = 32000000 (elements), Offset = 0 (elements)
Memory per array = 244.1 MiB (= 0.2 GiB).
Total memory required = 732.4 MiB (= 0.7 GiB).
Each kernel will be executed 20 times.
 The *best* time for each kernel (excluding the first iteration)
 will be used to compute the reported bandwidth.
-------------------------------------------------------------
Your clock granularity/precision appears to be 1 microseconds.
Each test below will take on the order of 13988 microseconds.
   (= 13988 clock ticks)
Increase the size of the arrays if this shows that
you are not getting at least 20 clock ticks per test.
-------------------------------------------------------------
WARNING -- The above is only a rough guideline.
For best results, please be sure you know the
precision of your system timer.
-------------------------------------------------------------
Function    Best Rate MB/s  Avg time     Min time     Max time
Copy:           76888.1     0.006757     0.006659     0.006975
Scale:          57494.7     0.008955     0.008905     0.009075
Add:            57953.4     0.013318     0.013252     0.013444
Triad:          58019.2     0.013302     0.013237     0.013445
-------------------------------------------------------------
Solution Validates: avg error less than 1.000000e-13 on all three arrays
-------------------------------------------------------------
```
