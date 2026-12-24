#include "IOReportBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <mach/mach_time.h>

// Private libIOReport ABI declarations (exported by /usr/lib/libIOReport.tbd).
typedef struct __IOReportSubscriptionRef *IOReportSubscriptionRef;

extern CFDictionaryRef IOReportCopyChannelsInGroup(
    CFStringRef group,
    CFStringRef subgroup,
    uint64_t a,
    uint64_t b,
    uint64_t c
);
extern void IOReportMergeChannels(
    CFDictionaryRef a,
    CFDictionaryRef b,
    CFTypeRef unused
);
extern IOReportSubscriptionRef IOReportCreateSubscription(
    void *unused,
    CFMutableDictionaryRef desiredChannels,
    CFMutableDictionaryRef *subbedChannels,
    uint64_t channelID,
    CFTypeRef unused2
);
extern CFDictionaryRef IOReportCreateSamples(
    IOReportSubscriptionRef subscription,
    CFMutableDictionaryRef subbedChannels,
    CFTypeRef unused
);
extern CFDictionaryRef IOReportCreateSamplesDelta(
    CFDictionaryRef prevSamples,
    CFDictionaryRef curSamples,
    CFTypeRef unused
);
extern CFStringRef IOReportChannelGetGroup(CFDictionaryRef channel);
extern CFStringRef IOReportChannelGetSubGroup(CFDictionaryRef channel);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef channel);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef channel);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef channel, int32_t idx);
extern int32_t IOReportStateGetCount(CFDictionaryRef channel);
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef channel, int32_t idx);
extern int64_t IOReportStateGetResidency(CFDictionaryRef channel, int32_t idx);

#define MAX_DVFS_STATES 64

struct TMIOReportMonitor {
    IOReportSubscriptionRef subscription;
    CFMutableDictionaryRef subbedChannels;
    CFDictionaryRef prevSample;
    uint64_t prevTimeNs;
    mach_timebase_info_data_t timebase;

    double ecpuFreqsMHz[MAX_DVFS_STATES];
    int ecpuFreqCount;
    double pcpuFreqsMHz[MAX_DVFS_STATES];
    int pcpuFreqCount;
    double gpuFreqsMHz[MAX_DVFS_STATES];
    int gpuFreqCount;
};

static uint64_t tm_now_ns(const mach_timebase_info_data_t *tb) {
    uint64_t ticks = mach_absolute_time();
    return (ticks / tb->denom) * tb->numer + ((ticks % tb->denom) * tb->numer) / tb->denom;
}

static void tm_cfstring_to_c(CFStringRef str, char *buf, size_t bufSize) {
    if (!buf || bufSize == 0) {
        return;
    }
    buf[0] = '\0';
    if (!str) {
        return;
    }
    if (!CFStringGetCString(str, buf, (CFIndex)bufSize, kCFStringEncodingUTF8)) {
        buf[0] = '\0';
    }
}

static bool tm_str_contains_ci(const char *haystack, const char *needle) {
    if (!haystack || !needle || needle[0] == '\0') {
        return false;
    }
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p != '\0'; ++p) {
        size_t i = 0;
        while (i < nlen && p[i] != '\0' &&
               tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
            ++i;
        }
        if (i == nlen) {
            return true;
        }
    }
    return false;
}

static int tm_parse_dvfs_table(CFDataRef data, double *outMHz, int maxCount, double divisorToMHz) {
    if (!data || CFGetTypeID(data) != CFDataGetTypeID()) {
        return 0;
    }
    CFIndex len = CFDataGetLength(data);
    const uint8_t *bytes = CFDataGetBytePtr(data);
    if (!bytes || len < 8) {
        return 0;
    }
    int count = 0;
    // pmgr voltage-states entries are little-endian pairs of (uint32 frequency, uint32 voltage_mV).
    for (CFIndex offset = 0; offset + 8 <= len && count < maxCount; offset += 8) {
        uint32_t rawFreq = 0;
        memcpy(&rawFreq, bytes + offset, sizeof(uint32_t));
        if (rawFreq == 0) {
            continue;
        }
        double mhz = (double)rawFreq / divisorToMHz;
        if (mhz >= 50.0 && mhz <= 10000.0) {
            outMHz[count++] = mhz;
        }
    }
    return count;
}

static void tm_load_dvfs_tables(TMIOReportMonitor *monitor) {
    CFMutableDictionaryRef matching = IOServiceNameMatching("pmgr");
    if (!matching) return;
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) != KERN_SUCCESS) {
        return;
    }
    io_service_t svc = IOIteratorNext(iter);
    while (svc != 0) {
        CFTypeRef eRef = IORegistryEntryCreateCFProperty(svc, CFSTR("voltage-states1-sram"), kCFAllocatorDefault, 0);
        if (eRef) {
            if (monitor->ecpuFreqCount == 0) {
                monitor->ecpuFreqCount = tm_parse_dvfs_table((CFDataRef)eRef, monitor->ecpuFreqsMHz, MAX_DVFS_STATES, 1000.0);
            }
            CFRelease(eRef);
        }
        CFTypeRef pRef = IORegistryEntryCreateCFProperty(svc, CFSTR("voltage-states5-sram"), kCFAllocatorDefault, 0);
        if (pRef) {
            if (monitor->pcpuFreqCount == 0) {
                monitor->pcpuFreqCount = tm_parse_dvfs_table((CFDataRef)pRef, monitor->pcpuFreqsMHz, MAX_DVFS_STATES, 1000.0);
            }
            CFRelease(pRef);
        }
        CFTypeRef gRef = IORegistryEntryCreateCFProperty(svc, CFSTR("voltage-states9"), kCFAllocatorDefault, 0);
        if (gRef) {
            if (monitor->gpuFreqCount == 0) {
                // voltage-states9 stores frequencies in Hz (e.g., 338 MHz -> 338_000_000).
                monitor->gpuFreqCount = tm_parse_dvfs_table((CFDataRef)gRef, monitor->gpuFreqsMHz, MAX_DVFS_STATES, 1000000.0);
            }
            CFRelease(gRef);
        }
        IOObjectRelease(svc);
        svc = IOIteratorNext(iter);
    }
    IOObjectRelease(iter);
}

static double tm_energy_to_watts(int64_t rawValue, const char *unit, double dtSeconds) {
    if (rawValue <= 0 || dtSeconds <= 0.001 || !unit) {
        return 0.0;
    }
    double val = (double)rawValue;
    while (*unit == ' ' || *unit == '\t') {
        ++unit;
    }
    if (strcmp(unit, "nJ") == 0) {
        return (val / 1.0e9) / dtSeconds;
    } else if (strcmp(unit, "uJ") == 0) {
        return (val / 1.0e6) / dtSeconds;
    } else if (strcmp(unit, "mJ") == 0) {
        return (val / 1.0e3) / dtSeconds;
    } else if (strcmp(unit, "J") == 0) {
        return val / dtSeconds;
    } else if (strcmp(unit, "mW") == 0) {
        return val / 1.0e3;
    } else if (strcmp(unit, "W") == 0) {
        return val;
    }
    return 0.0;
}

static double tm_state_avg_freq_and_busy(
    CFDictionaryRef ch,
    const double *dvfsMHz,
    int dvfsCount,
    double *outBusyRatio
) {
    int32_t count = IOReportStateGetCount(ch);
    if (count <= 0) {
        if (outBusyRatio) *outBusyRatio = -1.0;
        return 0.0;
    }

    int64_t totalRes = 0;
    int64_t activeRes = 0;
    double weightedFreq = 0.0;
    int activeIdx = 0;
    bool sawIdleOrOff = false;

    char stateName[128];
    for (int32_t i = 0; i < count; ++i) {
        int64_t res = IOReportStateGetResidency(ch, i);
        if (res < 0) continue;
        totalRes += res;

        CFStringRef nameRef = IOReportStateGetNameForIndex(ch, i);
        tm_cfstring_to_c(nameRef, stateName, sizeof(stateName));

        if (strcasecmp(stateName, "IDLE") == 0 ||
            strcasecmp(stateName, "OFF") == 0 ||
            strcasecmp(stateName, "DOWN") == 0 ||
            tm_str_contains_ci(stateName, "IDLE") ||
            tm_str_contains_ci(stateName, "OFF")) {
            sawIdleOrOff = true;
            continue;
        }

        activeRes += res;
        if (dvfsMHz && dvfsCount > 0 && res > 0) {
            int mappedIdx = activeIdx < dvfsCount ? activeIdx : (dvfsCount - 1);
            weightedFreq += dvfsMHz[mappedIdx] * (double)res;
        }
        activeIdx++;
    }

    if (outBusyRatio) {
        if (sawIdleOrOff && totalRes > 0) {
            *outBusyRatio = (double)activeRes / (double)totalRes;
        } else {
            *outBusyRatio = -1.0;
        }
    }

    if (activeRes > 0 && dvfsMHz && dvfsCount > 0) {
        return weightedFreq / (double)activeRes;
    }
    return 0.0;
}

static bool tm_is_channel_array_valid(CFDictionaryRef dict, CFArrayRef *outArr) {
    if (!dict) return false;
    CFTypeRef val = CFDictionaryGetValue(dict, CFSTR("IOReportChannels"));
    if (!val || CFGetTypeID(val) != CFArrayGetTypeID()) return false;
    *outArr = (CFArrayRef)val;
    return true;
}

TMIOReportMonitor *tm_ioreport_create(void) {
    CFStringRef groups[] = {
        CFSTR("Energy Model"),
        CFSTR("CPU Stats"),
        CFSTR("GPU Stats"),
        CFSTR("ANE Stats")
    };
    const size_t groupCount = sizeof(groups) / sizeof(groups[0]);

    CFMutableDictionaryRef merged = NULL;
    for (size_t i = 0; i < groupCount; ++i) {
        CFDictionaryRef raw = IOReportCopyChannelsInGroup(groups[i], NULL, 0, 0, 0);
        if (!raw) continue;
        if (!merged) {
            merged = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, raw);
        } else {
            IOReportMergeChannels(merged, raw, NULL);
        }
        CFRelease(raw);
    }

    if (!merged) {
        return NULL;
    }

    CFMutableDictionaryRef subbed = NULL;
    IOReportSubscriptionRef sub = IOReportCreateSubscription(NULL, merged, &subbed, 0, NULL);
    CFRelease(merged);

    if (!sub || !subbed) {
        if (subbed) CFRelease(subbed);
        return NULL;
    }

    TMIOReportMonitor *monitor = (TMIOReportMonitor *)calloc(1, sizeof(TMIOReportMonitor));
    if (!monitor) {
        CFRelease(subbed);
        return NULL;
    }

    monitor->subscription = sub;
    monitor->subbedChannels = subbed;
    mach_timebase_info(&monitor->timebase);
    tm_load_dvfs_tables(monitor);
    monitor->prevSample = IOReportCreateSamples(monitor->subscription, monitor->subbedChannels, NULL);
    monitor->prevTimeNs = tm_now_ns(&monitor->timebase);
    return monitor;
}

bool tm_ioreport_sample(TMIOReportMonitor *monitor, TMIOReportReading *outReading) {
    if (!monitor || !outReading) return false;
    memset(outReading, 0, sizeof(*outReading));
    outReading->gpuBusyRatio = -1.0;
    outReading->aneBusyRatio = -1.0;

    CFDictionaryRef cur = IOReportCreateSamples(monitor->subscription, monitor->subbedChannels, NULL);
    uint64_t nowNs = tm_now_ns(&monitor->timebase);
    if (!cur) return false;

    if (!monitor->prevSample) {
        monitor->prevSample = cur;
        monitor->prevTimeNs = nowNs;
        return false;
    }

    double dtSeconds = (double)(nowNs - monitor->prevTimeNs) / 1.0e9;
    CFDictionaryRef delta = IOReportCreateSamplesDelta(monitor->prevSample, cur, NULL);

    CFRelease(monitor->prevSample);
    monitor->prevSample = cur;
    monitor->prevTimeNs = nowNs;

    if (!delta || dtSeconds < 0.05) {
        if (delta) CFRelease(delta);
        return false;
    }

    CFArrayRef channels = NULL;
    if (!tm_is_channel_array_valid(delta, &channels)) {
        CFRelease(delta);
        return false;
    }

    bool sawHighResGPU = false;
    double fallbackGPUWatts = 0.0;

    CFIndex count = CFArrayGetCount(channels);
    char group[128], subgroup[128], channel[128], unit[64];

    for (CFIndex i = 0; i < count; ++i) {
        CFTypeRef item = CFArrayGetValueAtIndex(channels, i);
        if (!item || CFGetTypeID(item) != CFDictionaryGetTypeID()) continue;
        CFDictionaryRef ch = (CFDictionaryRef)item;

        tm_cfstring_to_c(IOReportChannelGetGroup(ch), group, sizeof(group));
        tm_cfstring_to_c(IOReportChannelGetSubGroup(ch), subgroup, sizeof(subgroup));
        tm_cfstring_to_c(IOReportChannelGetChannelName(ch), channel, sizeof(channel));
        tm_cfstring_to_c(IOReportChannelGetUnitLabel(ch), unit, sizeof(unit));

        if (strcmp(group, "Energy Model") == 0) {
            int64_t raw = IOReportSimpleGetIntegerValue(ch, 0);
            double watts = tm_energy_to_watts(raw, unit, dtSeconds);
            if (watts <= 0.0 || !isfinite(watts)) continue;

            // Use exact top-level channel names discovered on Apple Silicon (avoid double counting).
            if (strcmp(channel, "CPU Energy") == 0) {
                outReading->cpuWatts = watts;
            } else if (strcmp(channel, "GPU Energy") == 0) {
                outReading->gpuWatts = watts;
                sawHighResGPU = true;
            } else if (strcmp(channel, "GPU") == 0) {
                fallbackGPUWatts = watts;
            } else if (strcmp(channel, "ANE") == 0 || strcmp(channel, "ANE Energy") == 0) {
                outReading->aneWatts = watts;
            } else if (strcmp(channel, "DRAM") == 0 || strcmp(channel, "DRAM Energy") == 0) {
                outReading->dramWatts = watts;
            }
        } else if (strcmp(group, "GPU Stats") == 0 &&
                   strcmp(subgroup, "GPU Performance States") == 0 &&
                   strcmp(channel, "GPUPH") == 0) {
            double busy = -1.0;
            double mhz = tm_state_avg_freq_and_busy(ch, monitor->gpuFreqsMHz, monitor->gpuFreqCount, &busy);
            if (mhz > 0.0) outReading->gpuFreqMHz = mhz;
            if (busy >= 0.0) outReading->gpuBusyRatio = busy;
        } else if (strcmp(group, "CPU Stats") == 0 &&
                   strcmp(subgroup, "CPU Complex Performance States") == 0) {
            if (strcmp(channel, "ECPU") == 0) {
                double mhz = tm_state_avg_freq_and_busy(ch, monitor->ecpuFreqsMHz, monitor->ecpuFreqCount, NULL);
                if (mhz > 0.0) outReading->cpuEffFreqMHz = mhz;
            } else if (strcmp(channel, "PCPU") == 0) {
                double mhz = tm_state_avg_freq_and_busy(ch, monitor->pcpuFreqsMHz, monitor->pcpuFreqCount, NULL);
                if (mhz > 0.0) outReading->cpuPerfFreqMHz = mhz;
            }
        } else if (strcmp(group, "ANE Stats") == 0) {
            double busy = -1.0;
            (void)tm_state_avg_freq_and_busy(ch, NULL, 0, &busy);
            if (busy >= 0.0 && busy > outReading->aneBusyRatio) {
                outReading->aneBusyRatio = busy;
            }
        }
    }

    if (!sawHighResGPU) {
        outReading->gpuWatts = fallbackGPUWatts;
    }
    outReading->packageWatts = outReading->cpuWatts + outReading->gpuWatts +
                               outReading->aneWatts + outReading->dramWatts;
    outReading->valid = true;

    CFRelease(delta);
    return true;
}

void tm_ioreport_destroy(TMIOReportMonitor *monitor) {
    if (!monitor) return;
    if (monitor->prevSample) CFRelease(monitor->prevSample);
    if (monitor->subbedChannels) CFRelease(monitor->subbedChannels);
    if (monitor->subscription) CFRelease((CFTypeRef)monitor->subscription);
    free(monitor);
}

void tm_ioreport_dump_channels(
    TMIOReportMonitor *monitor,
    TMIOReportDebugCallback callback,
    void *context
) {
    if (!monitor || !callback) return;
    CFDictionaryRef cur = IOReportCreateSamples(monitor->subscription, monitor->subbedChannels, NULL);
    if (!cur) return;
    CFArrayRef channels = NULL;
    if (tm_is_channel_array_valid(cur, &channels)) {
        CFIndex count = CFArrayGetCount(channels);
        char group[128], subgroup[128], channel[128], unit[64];
        for (CFIndex i = 0; i < count; ++i) {
            CFTypeRef item = CFArrayGetValueAtIndex(channels, i);
            if (!item || CFGetTypeID(item) != CFDictionaryGetTypeID()) continue;
            CFDictionaryRef ch = (CFDictionaryRef)item;
            tm_cfstring_to_c(IOReportChannelGetGroup(ch), group, sizeof(group));
            tm_cfstring_to_c(IOReportChannelGetSubGroup(ch), subgroup, sizeof(subgroup));
            tm_cfstring_to_c(IOReportChannelGetChannelName(ch), channel, sizeof(channel));
            tm_cfstring_to_c(IOReportChannelGetUnitLabel(ch), unit, sizeof(unit));
            int64_t val = IOReportSimpleGetIntegerValue(ch, 0);
            callback(group, subgroup, channel, unit, val, context);
        }
    }
    CFRelease(cur);
}
