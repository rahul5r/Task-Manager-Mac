#ifndef IOREPORT_BRIDGE_H
#define IOREPORT_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct TMIOReportMonitor TMIOReportMonitor;

typedef struct {
    double cpuWatts;
    double gpuWatts;
    double aneWatts;
    double dramWatts;
    double packageWatts;
    double gpuFreqMHz;
    double cpuPerfFreqMHz;
    double cpuEffFreqMHz;
    double gpuBusyRatio;   // 0.0 ... 1.0 if state channel available, else -1.0
    double aneBusyRatio;   // 0.0 ... 1.0 if state channel available, else -1.0
    bool valid;
} TMIOReportReading;

/// Create a subscription handle covering Energy Model, CPU Stats, GPU Stats, and ANE channels.
/// Returns NULL if IOReport is unavailable in the current environment.
TMIOReportMonitor *tm_ioreport_create(void);

/// Sample energy/frequency/residency deltas since the last call (or baseline on first call).
/// Returns true when `outReading` contains a valid delta sample.
bool tm_ioreport_sample(TMIOReportMonitor *monitor, TMIOReportReading *outReading);

/// Release all CoreFoundation/IOReport resources held by the monitor.
void tm_ioreport_destroy(TMIOReportMonitor *monitor);

/// Optional diagnostic callback returning discovered group, subgroup, channel, unit, and value.
typedef void (*TMIOReportDebugCallback)(
    const char *group,
    const char *subgroup,
    const char *channel,
    const char *unit,
    int64_t value,
    void *context
);

void tm_ioreport_dump_channels(
    TMIOReportMonitor *monitor,
    TMIOReportDebugCallback callback,
    void *context
);

#ifdef __cplusplus
}
#endif

#endif

