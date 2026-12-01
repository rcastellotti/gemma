#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

#include <stdint.h>
#include <string.h>

static id<MTLDevice> device;
static id<MTLCommandQueue> command_queue;
static id<MTLBuffer> buffer_a;
static id<MTLBuffer> buffer_b;
static id<MTLBuffer> buffer_c;
static MPSMatrix *matrix_a;
static MPSMatrix *matrix_b;
static MPSMatrix *matrix_c;
static MPSMatrixMultiplication *gemm;
static const float *cached_a_ptr;
static const float *cached_b_ptr;
static size_t cached_m;
static size_t cached_n;
static size_t cached_k;
static uint64_t accumulated_gpu_time_ns;

static int prepare_gemm(
    size_t m,
    size_t n,
    size_t k,
    const float *a,
    const float *b) {
    if (device == nil) {
        device = MTLCreateSystemDefaultDevice();
        if (device == nil) return -1;
        command_queue = [device newCommandQueue];
        if (command_queue == nil) return -2;
    }

    if (matrix_a != nil && cached_a_ptr == a && cached_b_ptr == b &&
        cached_m == m && cached_n == n && cached_k == k) {
        return 0;
    }

    const size_t bytes_a = m * k * sizeof(float);
    const size_t bytes_b = k * n * sizeof(float);
    const size_t bytes_c = m * n * sizeof(float);
    buffer_a = [device newBufferWithBytes:a length:bytes_a options:MTLResourceStorageModeShared];
    buffer_b = [device newBufferWithBytes:b length:bytes_b options:MTLResourceStorageModeShared];
    buffer_c = [device newBufferWithLength:bytes_c options:MTLResourceStorageModeShared];
    if (buffer_a == nil || buffer_b == nil || buffer_c == nil) return -3;

    MPSMatrixDescriptor *desc_a = [MPSMatrixDescriptor
        matrixDescriptorWithRows:m columns:k rowBytes:k * sizeof(float) dataType:MPSDataTypeFloat32];
    MPSMatrixDescriptor *desc_b = [MPSMatrixDescriptor
        matrixDescriptorWithRows:k columns:n rowBytes:n * sizeof(float) dataType:MPSDataTypeFloat32];
    MPSMatrixDescriptor *desc_c = [MPSMatrixDescriptor
        matrixDescriptorWithRows:m columns:n rowBytes:n * sizeof(float) dataType:MPSDataTypeFloat32];
    matrix_a = [[MPSMatrix alloc] initWithBuffer:buffer_a descriptor:desc_a];
    matrix_b = [[MPSMatrix alloc] initWithBuffer:buffer_b descriptor:desc_b];
    matrix_c = [[MPSMatrix alloc] initWithBuffer:buffer_c descriptor:desc_c];
    gemm = [[MPSMatrixMultiplication alloc]
        initWithDevice:device
        transposeLeft:NO
        transposeRight:NO
        resultRows:m
        resultColumns:n
        interiorColumns:k
        alpha:1.0
        beta:0.0];
    if (matrix_a == nil || matrix_b == nil || matrix_c == nil || gemm == nil) return -4;

    cached_a_ptr = a;
    cached_b_ptr = b;
    cached_m = m;
    cached_n = n;
    cached_k = k;
    return 0;
}

int mps_gemm_f32(
    size_t m,
    size_t n,
    size_t k,
    const float *a,
    const float *b,
    float *c) {
    @autoreleasepool {
        int status = prepare_gemm(m, n, k, a, b);
        if (status != 0) return status;

        id<MTLCommandBuffer> command_buffer = [command_queue commandBuffer];
        if (command_buffer == nil) return -5;
        [gemm encodeToCommandBuffer:command_buffer
                        leftMatrix:matrix_a
                       rightMatrix:matrix_b
                      resultMatrix:matrix_c];
        [command_buffer commit];
        [command_buffer waitUntilCompleted];
        if (command_buffer.status != MTLCommandBufferStatusCompleted) return -6;

        const double gpu_seconds = command_buffer.GPUEndTime - command_buffer.GPUStartTime;
        if (gpu_seconds > 0) accumulated_gpu_time_ns += (uint64_t)(gpu_seconds * 1.0e9);
        memcpy(c, buffer_c.contents, m * n * sizeof(float));
        return 0;
    }
}

void mps_gemm_reset_gpu_time(void) {
    accumulated_gpu_time_ns = 0;
}

uint64_t mps_gemm_get_gpu_time_ns(void) {
    return accumulated_gpu_time_ns;
}
