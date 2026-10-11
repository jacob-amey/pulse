// Read-only protocol layouts informed by Stats and macmon. See bundled notices.
#import <Foundation/Foundation.h>
#include "HardwareBridge.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <sys/mount.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/route.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <math.h>
#include <sys/sysctl.h>
#include <time.h>

typedef struct { uint8_t major,minor,build,reserved; uint16_t release; } Version;
typedef struct { uint16_t version,length; uint32_t cpu,gpu,mem; } Limit;
typedef struct { uint32_t size,type; uint8_t attributes; } KeyInfo;
typedef struct { uint32_t key; Version version; Limit limit; KeyInfo info; uint8_t result,status,command; uint32_t index; uint8_t bytes[32]; } SMCData;
typedef struct { io_connect_t connection; NSMutableArray *keys; NSMutableDictionary *info; } SMCHandle;
static uint32_t fourcc(const char *s) { return ((uint32_t)s[0]<<24)|((uint32_t)s[1]<<16)|((uint32_t)s[2]<<8)|s[3]; }
static NSString *fourstr(uint32_t v) { char s[5]={(v>>24)&255,(v>>16)&255,(v>>8)&255,v&255,0}; return [NSString stringWithUTF8String:s] ?: @""; }
static int smcCall(SMCHandle *h, SMCData *in, SMCData *out) {
    size_t size=sizeof(*out); int r=IOConnectCallStructMethod(h->connection,2,in,sizeof(*in),out,&size);
    return r ? r : (out->result ? kIOReturnNotFound : 0);
}
static int smcRead(SMCHandle *h, NSString *key, SMCData *out) {
    SMCData in={0},meta={0}; in.key=fourcc(key.UTF8String);
    NSData *cached=h->info[key];
    if (cached) memcpy(&in.info,cached.bytes,sizeof(KeyInfo));
    else { in.command=9; int r=smcCall(h,&in,&meta); if(r)return r; in.info=meta.info; h->info[key]=[NSData dataWithBytes:&meta.info length:sizeof(KeyInfo)]; }
    if(in.info.size>32 || in.info.size==0)return kIOReturnBadArgument;
    in.command=5; int result=smcCall(h,&in,out); out->info=in.info; return result;
}
static NSNumber *smcValue(SMCData *v) {
    NSString *t=fourstr(v->info.type); uint32_t n=0; double d=NAN;
    if([t isEqual:@"flt "] && v->info.size==4) { float f; memcpy(&f,v->bytes,4); d=f; }
    else if(([t isEqual:@"ui8 "]&&v->info.size==1)||([t isEqual:@"ui16"]&&v->info.size==2)||([t isEqual:@"ui32"]&&v->info.size==4)){ for(int i=0;i<MIN(v->info.size,4);i++)n=(n<<8)|v->bytes[i]; d=n; }
    else if(([t hasPrefix:@"sp"] || [t hasPrefix:@"fp"]) && v->info.size==2) {
        char c=[t characterAtIndex:3]; int fraction=c>='a'?c-'a'+10:c-'0';
        if(fraction>=0 && fraction<=15){ uint16_t raw=(v->bytes[0]<<8)|v->bytes[1]; d=([t hasPrefix:@"sp"]?(int16_t)raw:raw)/pow(2,fraction); }
    }
    return isfinite(d)?@(d):nil;
}
double PulseSMCDecode(const char *type,const uint8_t *bytes,uint32_t count){if(!type||strlen(type)!=4||!bytes||count>32)return NAN;SMCData data={0};data.info.type=fourcc(type);data.info.size=count;memcpy(data.bytes,bytes,count);NSNumber *v=smcValue(&data);return v ? v.doubleValue:NAN;}
void *PulseSMCOpen(void) {
    io_service_t device=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC")); if(!device)return NULL;
    SMCHandle *h=calloc(1,sizeof(*h)); int r=IOServiceOpen(device,mach_task_self(),0,&h->connection); IOObjectRelease(device);
    if(r){free(h);return NULL;} h->keys=[NSMutableArray new]; h->info=[NSMutableDictionary new]; return h;
}
void PulseSMCClose(void *ptr){SMCHandle *h=ptr;if(!h)return;IOServiceClose(h->connection);h->keys=nil;h->info=nil;free(h);}
CFArrayRef PulseSMCDiscover(void *ptr) {
    @autoreleasepool { SMCHandle *h=ptr; NSMutableArray *rows=[NSMutableArray new]; if(!h)return CFBridgingRetain(rows);
    [h->keys removeAllObjects]; SMCData count={0}; if(smcRead(h,@"#KEY",&count))return CFBridgingRetain(rows);
    int total=MIN([smcValue(&count) intValue],20000);
    for(int i=0;i<total;i++){SMCData in={0},out={0};in.command=8;in.index=i;if(smcCall(h,&in,&out))continue;
        NSString *key=fourstr(out.key);
        BOOL knownPower=[@[@"PSTR",@"PDTR",@"VD0R",@"ID0R"] containsObject:key];
        if(![key hasPrefix:@"T"] && ![key hasPrefix:@"F"] && !knownPower)continue;
        SMCData value={0};if(smcRead(h,key,&value))continue;NSNumber *number=smcValue(&value); if(!number)continue;
        BOOL temperature=[key hasPrefix:@"T"] && ([fourstr(value.info.type) hasPrefix:@"sp"] || [fourstr(value.info.type) isEqual:@"flt "]);
        BOOL fan=[key hasPrefix:@"F"] && (key.length==4) && ([key hasSuffix:@"Ac"]||[key hasSuffix:@"Mn"]||[key hasSuffix:@"Mx"]||[key hasSuffix:@"md"]||[key hasSuffix:@"Md"]||[key isEqual:@"FNum"]);
        if(temperature || fan || knownPower){[h->keys addObject:key];[rows addObject:@{@"key":key,@"type":fourstr(value.info.type),@"value":number}];}
    }return CFBridgingRetain(rows); }
}
uint32_t PulseSMCConfigure(void *ptr, CFDictionaryRef cached) {
    SMCHandle *h=ptr; if(!h || !cached)return 0;
    [h->keys removeAllObjects]; NSDictionary *keys=(__bridge NSDictionary *)cached;
    for(NSString *key in keys) {
        if(![key isKindOfClass:NSString.class] || key.length!=4)continue;
        SMCData data={0};
        if(!smcRead(h,key,&data) && [fourstr(data.info.type) isEqual:keys[key]] && smcValue(&data)) [h->keys addObject:key];
    }
    return (uint32_t)h->keys.count;
}
CFArrayRef PulseSMCRead(void *ptr) {
    @autoreleasepool { SMCHandle *h=ptr;NSMutableArray *rows=[NSMutableArray new];if(!h)return CFBridgingRetain(rows);
    for(NSString *key in h->keys){SMCData out={0};int r=smcRead(h,key,&out);NSNumber *n=r?nil:smcValue(&out);NSMutableDictionary *row=[@{@"key":key,@"type":fourstr(out.info.type),@"status":@(r)} mutableCopy];if(n)row[@"value"]=n;[rows addObject:row];}return CFBridgingRetain(rows); }
}

// Private IOReport symbols are resolved at runtime; no hard dependency or write operation.
typedef CFDictionaryRef (*CopyAllFn)(uint64_t,uint64_t);
typedef CFTypeRef (*SubscribeFn)(void *,CFMutableDictionaryRef,CFMutableDictionaryRef *,uint64_t,CFTypeRef);
typedef CFDictionaryRef (*SampleFn)(CFTypeRef,CFMutableDictionaryRef,CFTypeRef);
typedef CFDictionaryRef (*DeltaFn)(CFDictionaryRef,CFDictionaryRef,CFTypeRef);
typedef CFStringRef (*StringFn)(CFDictionaryRef);
typedef int64_t (*IntegerFn)(CFDictionaryRef,int);
typedef int (*CountFn)(CFDictionaryRef);
typedef CFStringRef (*StateNameFn)(CFDictionaryRef,int);
typedef struct { void *lib;CFTypeRef sub;CFMutableDictionaryRef channels;CFDictionaryRef previous;double previousTime;SampleFn sample;DeltaFn delta;StringFn group,subgroup,name,unit;IntegerFn value,residency;CountFn count;StateNameFn stateName; } ReportHandle;
void *PulseReportOpen(void) {
    ReportHandle *h=calloc(1,sizeof(*h));h->lib=dlopen("/usr/lib/libIOReport.dylib",RTLD_LAZY|RTLD_LOCAL);if(!h->lib){free(h);return NULL;}
    CopyAllFn all=dlsym(h->lib,"IOReportCopyAllChannels");SubscribeFn subscribe=dlsym(h->lib,"IOReportCreateSubscription");
    h->sample=dlsym(h->lib,"IOReportCreateSamples");h->delta=dlsym(h->lib,"IOReportCreateSamplesDelta");
    h->group=dlsym(h->lib,"IOReportChannelGetGroup");h->subgroup=dlsym(h->lib,"IOReportChannelGetSubGroup");h->name=dlsym(h->lib,"IOReportChannelGetChannelName");h->unit=dlsym(h->lib,"IOReportChannelGetUnitLabel");h->value=dlsym(h->lib,"IOReportSimpleGetIntegerValue");h->count=dlsym(h->lib,"IOReportStateGetCount");h->stateName=dlsym(h->lib,"IOReportStateGetNameForIndex");h->residency=dlsym(h->lib,"IOReportStateGetResidency");
    if(!all||!subscribe||!h->sample||!h->delta||!h->group||!h->subgroup||!h->name||!h->unit||!h->value||!h->count||!h->stateName||!h->residency){PulseReportClose(h);return NULL;}
    CFDictionaryRef original=all(0,0);if(!original){PulseReportClose(h);return NULL;}
    CFMutableDictionaryRef selected=CFDictionaryCreateMutableCopy(NULL,0,original);CFMutableArrayRef items=CFArrayCreateMutable(NULL,0,&kCFTypeArrayCallBacks);
    CFArrayRef channels=CFDictionaryGetValue(original,CFSTR("IOReportChannels"));
    if(channels)for(CFIndex i=0;i<CFArrayGetCount(channels);i++){CFDictionaryRef item=CFArrayGetValueAtIndex(channels,i);NSString *g=(__bridge NSString *)h->group(item);NSString *sg=(__bridge NSString *)h->subgroup(item);
        NSString *n=(__bridge NSString *)h->name(item)?:@"";
        if(([g isEqual:@"Energy Model"]&&([n hasSuffix:@"CPU Energy"]||[n isEqual:@"GPU Energy"]||[n hasPrefix:@"ANE"]||[n hasPrefix:@"DRAM"]))||([g isEqual:@"CPU Stats"]&&[sg containsString:@"Performance States"])||([g isEqual:@"GPU Stats"]&&[sg isEqual:@"GPU Performance States"]))CFArrayAppendValue(items,item);
    }
    // Exact OS build and live driver gating: macmon's statically traced macOS 27.0.1 catalog.
    // No guessed channel IDs are sent to other firmware/driver combinations.
    char build[64]={0};size_t buildSize=sizeof(build);sysctlbyname("kern.osversion",build,&buildSize,NULL,0);
    if(strcmp(build,"26A434")==0){io_iterator_t it=0;if(IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("AppleCLPC"),&it)==0){io_object_t d;
        while((d=IOIteratorNext(it))){NSString *bundle=CFBridgingRelease(IORegistryEntryCreateCFProperty(d,CFSTR("CFBundleIdentifier"),NULL,0));
            if([bundle isEqual:@"com.apple.driver.AppleT6020CLPC"]){uint64_t driver=0;IORegistryEntryGetRegistryEntryID(d,&driver);
                uint64_t ids[]={0x00000010e301cd75ULL,0x000000198f34cc7aULL,0x000000187415fb0fULL};NSArray *names=@[@"CPU Energy",@"GPU Energy",@"ANE"];
                for(int i=0;i<3;i++){NSMutableDictionary *channel=[@{@"DriverID":@(driver),@"DriverName":@"AppleCLPC",@"IOReportGroupName":@"CLPC",@"IOReportSubGroupName":@"Energy Counters",@"IOReportChannelInfo":@{@"IOReportChannelUnit":@((3ULL<<56)|(118ULL<<32))},@"LegendChannel":@[@(ids[i]),@(1ULL|(2ULL<<16)|(1ULL<<32)),names[i]]} mutableCopy];CFArrayAppendValue(items,(__bridge CFTypeRef)channel);}
            }IOObjectRelease(d);
        }IOObjectRelease(it);}}
    CFDictionarySetValue(selected,CFSTR("IOReportChannels"),items);h->sub=subscribe(NULL,selected,&h->channels,0,NULL);CFRelease(items);CFRelease(selected);CFRelease(original);
    if(!h->sub||!h->channels){PulseReportClose(h);return NULL;}return h;
}
void PulseReportClose(void *ptr){ReportHandle *h=ptr;if(!h)return;if(h->previous)CFRelease(h->previous);if(h->channels)CFRelease(h->channels);if(h->sub)CFRelease(h->sub);if(h->lib)dlclose(h->lib);free(h);}
CFArrayRef PulseReportRead(void *ptr) {
    @autoreleasepool { ReportHandle *h=ptr;NSMutableArray *rows=[NSMutableArray new];if(!h)return CFBridgingRetain(rows);CFDictionaryRef current=h->sample(h->sub,h->channels,NULL);if(!current)return CFBridgingRetain(rows);
    struct timespec stamp;clock_gettime(CLOCK_MONOTONIC,&stamp);double time=stamp.tv_sec+stamp.tv_nsec/1e9;double seconds=time-h->previousTime;h->previousTime=time;
    CFDictionaryRef delta=h->previous?h->delta(h->previous,current,NULL):NULL;if(h->previous)CFRelease(h->previous);h->previous=current;if(!delta)return CFBridgingRetain(rows);
    CFArrayRef channels=CFDictionaryGetValue(delta,CFSTR("IOReportChannels"));
    if(channels)for(CFIndex i=0;i<CFArrayGetCount(channels);i++){CFDictionaryRef item=CFArrayGetValueAtIndex(channels,i);NSString *g=(__bridge NSString *)h->group(item)?:@"";NSString *sg=(__bridge NSString *)h->subgroup(item)?:@"";NSString *name=(__bridge NSString *)h->name(item)?:@"";NSString *unit=(__bridge NSString *)h->unit(item)?:@"";
        NSMutableDictionary *row=[@{@"group":g,@"subgroup":sg,@"name":name,@"unit":unit,@"seconds":@(seconds)} mutableCopy];
        if([g isEqual:@"Energy Model"]||[g isEqual:@"CLPC"])row[@"energy"]=@(h->value(item,0));
        else {NSMutableArray *states=[NSMutableArray new];int count=h->count(item);for(int j=0;j<MIN(count,128);j++){NSString *n=(__bridge NSString *)h->stateName(item,j)?:@"Unknown";[states addObject:@{@"name":n,@"residency":@(h->residency(item,j))}];}row[@"states"]=states;}
        [rows addObject:row];
    }CFRelease(delta);return CFBridgingRetain(rows); }
}
CFArrayRef PulseHIDRead(void) {
    @autoreleasepool {NSMutableArray *rows=[NSMutableArray new];void *lib=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY);
    CFTypeRef (*create)(CFAllocatorRef)=dlsym(lib,"IOHIDEventSystemClientCreate");void (*match)(CFTypeRef,CFDictionaryRef)=dlsym(lib,"IOHIDEventSystemClientSetMatching");CFArrayRef (*services)(CFTypeRef)=dlsym(lib,"IOHIDEventSystemClientCopyServices");CFTypeRef (*property)(CFTypeRef,CFStringRef)=dlsym(lib,"IOHIDServiceClientCopyProperty");CFTypeRef (*event)(CFTypeRef,int64_t,int32_t,int64_t)=dlsym(lib,"IOHIDServiceClientCopyEvent");double (*value)(CFTypeRef,int64_t)=dlsym(lib,"IOHIDEventGetFloatValue");CFTypeRef (*registry)(CFTypeRef)=dlsym(lib,"IOHIDServiceClientGetRegistryID");
    uint64_t (*timestamp)(CFTypeRef)=dlsym(lib,"IOHIDEventGetTimeStamp");
    if(create&&match&&services&&property&&event&&value){CFTypeRef client=create(NULL);if(client){NSDictionary *m=@{@"PrimaryUsagePage":@0xff00,@"PrimaryUsage":@5};match(client,(__bridge CFDictionaryRef)m);CFArrayRef list=services(client);
        if(list){for(CFIndex i=0;i<CFArrayGetCount(list);i++){CFTypeRef service=CFArrayGetValueAtIndex(list,i);NSString *name=CFBridgingRelease(property(service,CFSTR("Product")));CFTypeRef e=event(service,15,0,0);if(e){double v=value(e,15<<16);if(name&&isfinite(v)&&v>0&&v<150){NSMutableDictionary *row=[@{@"key":name,@"id":registry?(__bridge id)registry(service):@(i),@"value":@(v)} mutableCopy];if(timestamp){uint64_t stamp=timestamp(e),current=mach_absolute_time();mach_timebase_info_data_t timebase;mach_timebase_info(&timebase);if(stamp>0&&stamp<=current)row[@"ageSeconds"]=@((double)(current-stamp)*timebase.numer/timebase.denom/1e9);} [rows addObject:row];}CFRelease(e);}}CFRelease(list);}CFRelease(client);}}
    if(lib)dlclose(lib);return CFBridgingRetain(rows); }
}
CFArrayRef PulseProcesses(void) {
    @autoreleasepool {NSMutableArray *rows=[NSMutableArray new];int bytes=proc_listallpids(NULL,0);if(bytes<=0)return CFBridgingRetain(rows);int capacity=bytes+256;pid_t *pids=calloc(capacity,sizeof(pid_t));int count=proc_listallpids(pids,capacity*sizeof(pid_t));
    for(int i=0;i<MIN(count,capacity);i++){pid_t pid=pids[i];if(pid<=0)continue;struct proc_taskallinfo info={0};if(proc_pidinfo(pid,PROC_PIDTASKALLINFO,0,&info,sizeof(info))!=sizeof(info))continue;char name[256]={0};proc_name(pid,name,sizeof(name));if(!name[0])continue;struct rusage_info_v2 ru={0};BOOL footprint=proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t *)&ru)==0;
        [rows addObject:@{@"pid":@(pid),@"name":[NSString stringWithUTF8String:name]?:@"Process",@"cpuNS":@(info.ptinfo.pti_total_user+info.ptinfo.pti_total_system),@"memory":@(footprint?ru.ri_phys_footprint:info.ptinfo.pti_resident_size),@"footprint":@(footprint),@"start":@(info.pbsd.pbi_start_tvsec+info.pbsd.pbi_start_tvusec/1e6),@"threads":@(info.ptinfo.pti_threadnum)}];
    }free(pids);return CFBridgingRetain(rows); }
}
CFArrayRef PulseNetwork(void) {
    @autoreleasepool {NSMutableDictionary *interfaces=[NSMutableDictionary new];struct ifaddrs *list=NULL;if(getifaddrs(&list))return CFBridgingRetain(@[]);
    for(struct ifaddrs *p=list;p;p=p->ifa_next){if(!p->ifa_addr||!p->ifa_name)continue;NSString *name=[NSString stringWithUTF8String:p->ifa_name];NSMutableDictionary *row=interfaces[name];if(!row){row=[@{@"name":name,@"up":@((p->ifa_flags&IFF_UP)&&(p->ifa_flags&IFF_RUNNING)),@"loopback":@((p->ifa_flags&IFF_LOOPBACK)!=0),@"addresses":[NSMutableArray new]} mutableCopy];interfaces[name]=row;}
        int family=p->ifa_addr->sa_family;if(family==AF_LINK&&p->ifa_data){struct if_data *d=p->ifa_data;row[@"rx"]=@(d->ifi_ibytes);row[@"tx"]=@(d->ifi_obytes);row[@"index"]=@(((struct sockaddr_dl *)p->ifa_addr)->sdl_index);}
        if(family==AF_INET||family==AF_INET6){char address[INET6_ADDRSTRLEN];void *src=family==AF_INET?(void *)&((struct sockaddr_in *)p->ifa_addr)->sin_addr:(void *)&((struct sockaddr_in6 *)p->ifa_addr)->sin6_addr;if(inet_ntop(family,src,address,sizeof(address)))[row[@"addresses"] addObject:[NSString stringWithUTF8String:address]];}
    }freeifaddrs(list);
    // Prefer the kernel's 64-bit route interface counters over getifaddrs' legacy counter width.
    int mib[]={CTL_NET,PF_ROUTE,0,0,NET_RT_IFLIST2,0};size_t length=0;
    if(sysctl(mib,6,NULL,&length,NULL,0)==0&&length>0&&length<16*1024*1024){char *buffer=malloc(length);if(buffer&&sysctl(mib,6,buffer,&length,NULL,0)==0){char *cursor=buffer,*end=buffer+length;while(cursor+sizeof(struct if_msghdr)<=end){struct if_msghdr *header=(void *)cursor;if(header->ifm_msglen==0||cursor+header->ifm_msglen>end)break;if(header->ifm_type==RTM_IFINFO2&&header->ifm_msglen>=sizeof(struct if_msghdr2)){struct if_msghdr2 *message=(void *)cursor;char name[IF_NAMESIZE];if(if_indextoname(message->ifm_index,name)){NSMutableDictionary *row=interfaces[[NSString stringWithUTF8String:name]];if(row){row[@"rx"]=@(message->ifm_data.ifi_ibytes);row[@"tx"]=@(message->ifm_data.ifi_obytes);}}}cursor+=header->ifm_msglen;}}free(buffer);}
    return CFBridgingRetain(interfaces.allValues); }
}

// NVMe SMART log layout/UUIDs: Stats (MIT), only SMARTReadData is exposed.
typedef struct { uint8_t critical,temperature[2],spare,threshold,used,reserved[26],read[16],written[16],hostRead[16],hostWritten[16],busy[16],cycles[16],hours[16],unsafe[16],errors[16],logs[16],tail[320]; } NVMeLog;
typedef struct { IUNKNOWN_C_GUTS;uint16_t version,revision;IOReturn (*SMARTReadData)(void *,NVMeLog *); } NVMeInterface;
static double uint128(const uint8_t *bytes){double v=0;for(int i=15;i>=0;i--)v=v*256+bytes[i];return v;}
double PulseUInt128Decode(const uint8_t *bytes){return bytes?uint128(bytes):NAN;}
CFArrayRef PulseNVMeRead(void) {
    @autoreleasepool {NSMutableArray *rows=[NSMutableArray new];io_iterator_t it=0;if(IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOBlockStorageDevice"),&it))return CFBridgingRetain(rows);io_object_t d;
    while((d=IOIteratorNext(it))){CFTypeRef capable=IORegistryEntryCreateCFProperty(d,CFSTR("NVMe SMART Capable"),NULL,0);BOOL yes=capable&&CFGetTypeID(capable)==CFBooleanGetTypeID()&&CFBooleanGetValue(capable);if(capable)CFRelease(capable);if(!yes){IOObjectRelease(d);continue;}
        uint64_t registry=0;IORegistryEntryGetRegistryEntryID(d,&registry);NSMutableDictionary *row=[@{@"id":[NSString stringWithFormat:@"%llu",registry]} mutableCopy];IOCFPlugInInterface **plugin=NULL;NVMeInterface **smart=NULL;SInt32 score=0;
        CFUUIDRef user=CFUUIDCreateFromString(NULL,CFSTR("AA0FA6F9-C2D6-457F-B10B-59A13253292F"));CFUUIDRef interface=CFUUIDCreateFromString(NULL,CFSTR("CCD1DB19-FD9A-4DAF-BF95-12454B230AB6"));
        IOReturn result=IOCreatePlugInInterfaceForService(d,user,kIOCFPlugInInterfaceID,&plugin,&score);if(result==0&&plugin){result=(*plugin)->QueryInterface(plugin,CFUUIDGetUUIDBytes(interface),(LPVOID *)&smart);if(result==0&&smart){NVMeLog log={0};result=(*smart)->SMARTReadData(smart,&log);if(result==0){row[@"temperature"]=@(((log.temperature[1]<<8)|log.temperature[0])-273.15);row[@"critical"]=@(log.critical);row[@"spare"]=@(log.spare);row[@"wear"]=@(log.used);row[@"read"]=@(uint128(log.read)*512000);row[@"written"]=@(uint128(log.written)*512000);row[@"hours"]=@(uint128(log.hours));row[@"errors"]=@(uint128(log.errors));}(*smart)->Release(smart);}IODestroyPlugInInterface(plugin);}
        row[@"status"]=@(result);[rows addObject:row];CFRelease(user);CFRelease(interface);IOObjectRelease(d);
    }IOObjectRelease(it);return CFBridgingRetain(rows); }
}
CFArrayRef PulseMounts(void) {
    @autoreleasepool {struct statfs *mounts;int count=getmntinfo(&mounts,MNT_NOWAIT);NSMutableArray *rows=[NSMutableArray new];for(int i=0;i<count;i++){struct statfs *s=&mounts[i];if(strcmp(s->f_fstypename,"devfs")==0)continue;
        [rows addObject:@{@"path":[NSString stringWithUTF8String:s->f_mntonname]?:@"",@"device":[NSString stringWithUTF8String:s->f_mntfromname]?:@"",@"fs":[NSString stringWithUTF8String:s->f_fstypename]?:@"",@"total":@((double)s->f_blocks*s->f_bsize),@"free":@((double)s->f_bfree*s->f_bsize),@"available":@((double)s->f_bavail*s->f_bsize)}];}return CFBridgingRetain(rows); }
}
