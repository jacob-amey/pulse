#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <sqlite3.h>
#include <stdint.h>
void *PulseSMCOpen(void);
void PulseSMCClose(void *handle);
CFArrayRef PulseSMCDiscover(void *handle) CF_RETURNS_RETAINED;
uint32_t PulseSMCConfigure(void *handle, CFDictionaryRef keys);
CFArrayRef PulseSMCRead(void *handle) CF_RETURNS_RETAINED;
void *PulseReportOpen(void);
void PulseReportClose(void *handle);
CFArrayRef PulseReportRead(void *handle) CF_RETURNS_RETAINED;
CFArrayRef PulseHIDRead(void) CF_RETURNS_RETAINED;
CFArrayRef PulseProcesses(void) CF_RETURNS_RETAINED;
CFArrayRef PulseNetwork(void) CF_RETURNS_RETAINED;
CFArrayRef PulseNVMeRead(void) CF_RETURNS_RETAINED;
CFArrayRef PulseMounts(void) CF_RETURNS_RETAINED;
double PulseSMCDecode(const char *type, const uint8_t *bytes, uint32_t count);
double PulseUInt128Decode(const uint8_t *bytes);
