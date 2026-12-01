#import <CoreML/CoreML.h>
#import <Foundation/Foundation.h>

#include <mach/mach_time.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <dispatch/dispatch.h>

static MLModel *cached_model;
static size_t cached_m;
static size_t cached_n;
static size_t cached_k;
static uint64_t accumulated_inference_ns;
static mach_timebase_info_data_t timebase;

static uint64_t monotonic_ns(void) {
    if (timebase.denom == 0) mach_timebase_info(&timebase);
    const uint64_t ticks = mach_absolute_time();
    return ticks * timebase.numer / timebase.denom;
}

static NSURL *model_url(size_t m, size_t n, size_t k) {
    const char *override_dir = getenv("GEMMA_COREML_MODEL_DIR");
    NSString *directory = override_dir != NULL
        ? [NSString stringWithUTF8String:override_dir]
        : [[NSFileManager defaultManager].currentDirectoryPath
              stringByAppendingPathComponent:@".zig-cache/coreml-models"];
    NSString *name = [NSString stringWithFormat:@"gemma_gemm_%zu_%zu_%zu.mlmodel", m, n, k];
    return [NSURL fileURLWithPath:[directory stringByAppendingPathComponent:name]];
}

static int model_uses_neural_engine(NSURL *compiled_url, MLModelConfiguration *configuration) {
    if (@available(macOS 14.4, *)) {
        dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
        __block MLComputePlan *plan = nil;
        __block NSError *plan_error = nil;
        [MLComputePlan loadContentsOfURL:compiled_url
                           configuration:configuration
                       completionHandler:^(MLComputePlan *loaded_plan, NSError *error) {
            plan = loaded_plan;
            plan_error = error;
            dispatch_semaphore_signal(semaphore);
        }];
        dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
        if (plan == nil || plan_error != nil) return 0;
        MLModelStructureNeuralNetwork *network = plan.modelStructure.neuralNetwork;
        if (network == nil || network.layers.count == 0) return 0;
        for (MLModelStructureNeuralNetworkLayer *layer in network.layers) {
            MLComputePlanDeviceUsage *usage = [plan computeDeviceUsageForNeuralNetworkLayer:layer];
            if (usage == nil ||
                ![usage.preferredComputeDevice isKindOfClass:[MLNeuralEngineComputeDevice class]]) {
                return 0;
            }
        }
        return 1;
    }
    return 0;
}

static int load_model(size_t m, size_t n, size_t k) {
    NSError *error = nil;
    NSURL *source_url = model_url(m, n, k);
    if (![[NSFileManager defaultManager] fileExistsAtPath:source_url.path]) return -1;
    NSURL *compiled_url = [MLModel compileModelAtURL:source_url error:&error];
    if (compiled_url == nil || error != nil) {
        fprintf(stderr, "Core ML model compilation failed: %s\n", error.localizedDescription.UTF8String);
        return -2;
    }

    MLModelConfiguration *configuration = [[MLModelConfiguration alloc] init];
    configuration.computeUnits = MLComputeUnitsCPUAndNeuralEngine;
    if (!model_uses_neural_engine(compiled_url, configuration)) return -3;
    cached_model = [MLModel modelWithContentsOfURL:compiled_url
                                     configuration:configuration
                                              error:&error];
    if (cached_model == nil || error != nil) return -4;
    cached_m = m;
    cached_n = n;
    cached_k = k;
    return 0;
}

int coreml_gemm_f32(
    size_t m,
    size_t n,
    size_t k,
    const float *a,
    const float *b,
    float *c) {
    @autoreleasepool {
        if (cached_model == nil || cached_m != m || cached_n != n || cached_k != k) {
            int status = load_model(m, n, k);
            if (status != 0) return status;
        }

        NSError *error = nil;
        MLMultiArray *array_a = [[MLMultiArray alloc]
            initWithShape:@[@(m), @(k)]
                dataType:MLMultiArrayDataTypeFloat32
                   error:&error];
        if (array_a == nil || error != nil) return -5;
        MLMultiArray *array_b = [[MLMultiArray alloc]
            initWithShape:@[@(k), @(n)]
                dataType:MLMultiArrayDataTypeFloat32
                   error:&error];
        if (array_b == nil || error != nil) return -6;
        memcpy(array_a.dataPointer, a, m * k * sizeof(float));
        memcpy(array_b.dataPointer, b, k * n * sizeof(float));

        NSDictionary<NSString *, MLFeatureValue *> *features = @{
            @"A": [MLFeatureValue featureValueWithMultiArray:array_a],
            @"B": [MLFeatureValue featureValueWithMultiArray:array_b],
        };
        id<MLFeatureProvider> provider = [[MLDictionaryFeatureProvider alloc]
            initWithDictionary:features error:&error];
        if (provider == nil || error != nil) return -7;

        const uint64_t start = monotonic_ns();
        id<MLFeatureProvider> prediction = [cached_model predictionFromFeatures:provider error:&error];
        const uint64_t end = monotonic_ns();
        if (prediction == nil || error != nil) return -8;
        accumulated_inference_ns += end - start;

        MLFeatureValue *output_value = [prediction featureValueForName:@"C"];
        MLMultiArray *output = output_value.multiArrayValue;
        if (output == nil || output.count != m * n) return -9;
        memcpy(c, output.dataPointer, m * n * sizeof(float));
        return 0;
    }
}

void coreml_reset_inference_time(void) {
    accumulated_inference_ns = 0;
}

uint64_t coreml_get_inference_time_ns(void) {
    return accumulated_inference_ns;
}
