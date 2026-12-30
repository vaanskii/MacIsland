// Now-playing helper. macOS only answers MediaRemote reads from Apple-signed
// processes, so MacIsland loads this library inside /usr/bin/perl.
//   stdout: one JSON object per line, whenever something changes
//   stdin:  "cmd <n>" or "seek <seconds>"; end of input quits the helper
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*ClientBundleFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendFn)(int, id);
typedef void (*SeekFn)(double);

static GetInfoFn getInfo;
static GetClientFn getClient;
static ClientBundleFn clientBundle;
static NSDictionary *lastSent;
static NSData *lastArt;

static void emit(NSDictionary *info, NSString *bundle) {
    NSString *(^key)(NSString *) = ^(NSString *k) {
        return [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k];
    };
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSString *title = info[key(@"Title")];
    if (title.length) {
        NSDate *stamp = info[key(@"Timestamp")];
        out[@"title"] = title;
        out[@"artist"] = info[key(@"Artist")] ?: @"";
        out[@"album"] = info[key(@"Album")] ?: @"";
        out[@"duration"] = info[key(@"Duration")] ?: @0;
        out[@"elapsed"] = info[key(@"ElapsedTime")] ?: @0;
        out[@"rate"] = info[key(@"PlaybackRate")] ?: @0;
        out[@"stamp"] = @(stamp ? stamp.timeIntervalSince1970 : 0);
        out[@"bundle"] = bundle ?: @"";
    }
    NSData *art = title.length ? info[key(@"ArtworkData")] : nil;
    BOOL artChanged = !(art == lastArt || [art isEqualToData:lastArt]);
    if (!artChanged && [out isEqualToDictionary:lastSent]) return;
    lastSent = [out copy];
    if (artChanged) {
        lastArt = [art copy];
        out[@"art"] = art ? [art base64EncodedStringWithOptions:0] : @"";
    }
    for (NSString *k in @[@"duration", @"elapsed", @"rate"]) {
        if (out[k] && !isfinite([out[k] doubleValue])) out[k] = @0;
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void refresh(void) {
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        if (!getClient || !clientBundle) { emit(info, nil); return; }
        getClient(dispatch_get_main_queue(), ^(id client) {
            emit(info, client ? (__bridge NSString *)clientBundle(client) : nil);
        });
    });
}

__attribute__((visibility("default"))) void bridge_main(void *a, void *b) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) exit(2);
    getInfo = (GetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    getClient = (GetClientFn)dlsym(h, "MRMediaRemoteGetNowPlayingClient");
    clientBundle = (ClientBundleFn)dlsym(h, "MRNowPlayingClientGetBundleIdentifier");
    RegisterFn reg = (RegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    SendFn sendCommand = (SendFn)dlsym(h, "MRMediaRemoteSendCommand");
    SeekFn seek = (SeekFn)dlsym(h, "MRMediaRemoteSetElapsedTime");
    if (!getInfo) exit(3);

    if (reg) reg(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { refresh(); }];
    }
    // Safety net in case a player changes without a notification.
    [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t) { refresh(); }];

    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        char line[128];
        while (fgets(line, sizeof line, stdin)) {
            int cmd; double pos;
            if (sscanf(line, "cmd %d", &cmd) == 1 && sendCommand) sendCommand(cmd, nil);
            else if (sscanf(line, "seek %lf", &pos) == 1 && seek) seek(pos);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC),
                           dispatch_get_main_queue(), ^{ refresh(); });
        }
        exit(0);
    });
    refresh();
    CFRunLoopRun();
}
