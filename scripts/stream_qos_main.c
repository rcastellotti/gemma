/*
 * Wrapper for the upstream STREAM benchmark. On macOS, request a
 * performance-oriented QoS for this single-threaded bandwidth run.
 * QoS biases scheduling toward performance cores; it does not pin a thread.
 */
#ifdef __APPLE__
#include <pthread.h>
#include <sys/qos.h>
#endif

#define main stream_main
#include "stream.c"
#undef main

int main(void) {
#ifdef __APPLE__
    (void)pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0);
#endif
    return stream_main();
}
