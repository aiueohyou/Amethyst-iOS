// Shared runtime state for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerState.h"
#include <signal.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#import <mach/mach.h>

NSNotificationName const MCServerStateChangedNotification =
    @"MCServerStateChangedNotification";

@interface ServerState ()
@property(nonatomic, strong) NSMutableSet<NSString *> *mutableOnlinePlayers;
@property(nonatomic, strong, readwrite) NSNumber *latestTPS;
@property(nonatomic, readwrite) NSInteger latestPlayerCount;
@property(nonatomic, readwrite) NSInteger maxPlayers;
@property(nonatomic, readwrite) double latestCPUPercent;
@property(nonatomic, readwrite) long long latestMemoryBytes;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *mutableHistory;
@property(nonatomic, strong) NSTimer *metricsTimer;
@property(nonatomic) NSDate *lastAutoQuery;
@property(nonatomic) NSDate *expectTPSUntil;
@property(nonatomic) NSDate *expectListUntil;
@end

@implementation ServerState {
    int _stdinWriteEnd;
    BOOL _stdinPrepared;
}

+ (instancetype)shared {
    static ServerState *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[ServerState alloc] init]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _stdinWriteEnd = -1;
        _stdinPrepared = NO;
        _mutableOnlinePlayers = [NSMutableSet set];
        _latestPlayerCount = -1;
        _maxPlayers = -1;
        _mutableHistory = [NSMutableArray array];
        // Sample metrics every 2s for the home graphs. The timer is
        // added on the main run loop; sampling is cheap (mach calls).
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.metricsTimer = [NSTimer
                scheduledTimerWithTimeInterval:2.0 repeats:YES
                block:^(NSTimer *timer) { [weakSelf sampleMetrics]; }];
        });
    }
    return self;
}

- (NSSet<NSString *> *)onlinePlayers {
    @synchronized (self) {
        return [_mutableOnlinePlayers copy];
    }
}

- (void)postChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter
            postNotificationName:MCServerStateChangedNotification object:self];
    });
}

- (BOOL)ingestLogLine:(NSString *)line {
    if (!line.length) return NO;
    BOOL changed = NO;
    BOOL hide = NO;
    @synchronized (self) {
        // Paper prints 'Done (10.844s)! For help, type "help"'.
        // TPS/list replies and joins can only happen after startup,
        // so they also prove readiness if the Done line was missed.
        if (!_serverReady &&
            ([line containsString:@"Done ("] ||
             [line containsString:@"TPS from last"] ||
             [line containsString:@"players online"] ||
             [line containsString:@" joined the game"])) {
            _serverReady = YES;
            changed = YES;
        }

        static NSRegularExpression *playitRegex;
        static NSRegularExpression *claimRegex;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            playitRegex = [NSRegularExpression
                regularExpressionWithPattern:@"([A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*\\.(?:tun\\.ply\\.gg|joinmc\\.link|ply\\.gg)(?::[0-9]+)?)"
                                     options:0 error:nil];
            claimRegex = [NSRegularExpression
                regularExpressionWithPattern:@"https://playit\\.gg/claim/[A-Za-z0-9]+"
                                     options:0 error:nil];
        });

        NSTextCheckingResult *m =
            [playitRegex firstMatchInString:line options:0
                                      range:NSMakeRange(0, line.length)];
        if (m) {
            NSString *addr = [line substringWithRange:[m rangeAtIndex:1]];
            if (![_playitAddress isEqualToString:addr]) {
                _playitAddress = [addr copy];
                changed = YES;
            }
        }
        m = [claimRegex firstMatchInString:line options:0
                                     range:NSMakeRange(0, line.length)];
        if (m) {
            NSString *url = [line substringWithRange:m.range];
            if (![_claimURL isEqualToString:url]) {
                _claimURL = [url copy];
                changed = YES;
            }
        }

        // Join / leave: "...]: <name> joined the game" / "left the game"
        BOOL isJoin = [line containsString:@" joined the game"];
        BOOL isLeave = !isJoin && [line containsString:@" left the game"];
        if (isJoin || isLeave) {
            NSString *marker = isJoin ? @" joined the game" : @" left the game";
            NSRange markerRange = [line rangeOfString:marker];
            NSString *before = [line substringToIndex:markerRange.location];
            // Name is the last token before the marker, after "]: " if present.
            NSRange sep = [before rangeOfString:@"]: "
                                        options:NSBackwardsSearch];
            NSString *namePart = (sep.location != NSNotFound)
                ? [before substringFromIndex:sep.location + sep.length]
                : before;
            NSString *name = [[namePart componentsSeparatedByString:@" "]
                lastObject];
            if (name.length) {
                if (isJoin && ![_mutableOnlinePlayers containsObject:name]) {
                    [_mutableOnlinePlayers addObject:name];
                    changed = YES;
                } else if (isLeave &&
                           [_mutableOnlinePlayers containsObject:name]) {
                    [_mutableOnlinePlayers removeObject:name];
                    changed = YES;
                }
            }
        }
    }
        // TPS reply (Paper): "TPS from last 1m, 5m, 15m: 20.0, ..."
        // Colour codes (§x) may be embedded; strip them for parsing.
        if ([line containsString:@"TPS from last"]) {
            NSString *clean = [line
                stringByReplacingOccurrencesOfString:@"§[0-9a-fk-or]"
                withString:@"" options:NSRegularExpressionSearch
                range:NSMakeRange(0, line.length)];
            static NSRegularExpression *tpsRegex;
            static dispatch_once_t tpsOnce;
            dispatch_once(&tpsOnce, ^{
                tpsRegex = [NSRegularExpression
                    regularExpressionWithPattern:
                        @"TPS from last[^:]*:\\s*\\*?([0-9]+(?:\\.[0-9]+)?)"
                    options:0 error:nil];
            });
            NSTextCheckingResult *tm = [tpsRegex
                firstMatchInString:clean options:0
                range:NSMakeRange(0, clean.length)];
            if (tm) {
                double tps = [[clean substringWithRange:
                    [tm rangeAtIndex:1]] doubleValue];
                if (tps > 20.0) tps = 20.0;
                _latestTPS = @(tps);
                changed = YES;
            }
            if (_expectTPSUntil &&
                _expectTPSUntil.timeIntervalSinceNow > 0) {
                hide = YES;
                _expectTPSUntil = nil;
            }
        }
        // Player list reply: "There are 2 of a max of 20 players online"
        if ([line containsString:@"players online"]) {
            static NSRegularExpression *listRegex;
            static dispatch_once_t listOnce;
            dispatch_once(&listOnce, ^{
                listRegex = [NSRegularExpression
                    regularExpressionWithPattern:
                        @"There are ([0-9]+) of a max of ([0-9]+) players online"
                    options:0 error:nil];
            });
            NSTextCheckingResult *lm = [listRegex
                firstMatchInString:line options:0
                range:NSMakeRange(0, line.length)];
            if (lm) {
                _latestPlayerCount = [[line substringWithRange:
                    [lm rangeAtIndex:1]] integerValue];
                _maxPlayers = [[line substringWithRange:
                    [lm rangeAtIndex:2]] integerValue];
                changed = YES;
            }
            if (_expectListUntil &&
                _expectListUntil.timeIntervalSinceNow > 0) {
                hide = YES;
                _expectListUntil = nil;
            }
        }
    if (changed) [self postChanged];
    return hide;
}

- (NSArray<NSDictionary *> *)metricsHistory {
    @synchronized (self) { return [_mutableHistory copy]; }
}

// The console tab only ingests log lines while it is visible, so a
// server that finishes starting while the user is on another tab
// never flipped serverReady and the UI stayed on 起動中. Scan the
// log tail here (metrics timer, every 2s) regardless of the tab.
- (void)scanLogForReady {
    if (!_jvmStarted || (_serverReady && _playitAddress)) return;
    const char *home = getenv("AME_HOME");
    NSString *base = home ? @(home) : NSHomeDirectory();
    NSString *path = [base stringByAppendingPathComponent:@"latestlog.txt"];
    NSDictionary *attrs =
        [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (!attrs) return;
    unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
    unsigned long long tail = 512 * 1024;
    unsigned long long offset = size > tail ? size - tail : 0;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) return;
    @try {
        [handle seekToFileOffset:offset];
        NSData *data = [handle readDataToEndOfFile];
        NSString *text = [[NSString alloc] initWithData:data
                                               encoding:NSUTF8StringEncoding]
            ?: [[NSString alloc] initWithData:data
                                     encoding:NSISOLatin1StringEncoding];
        for (NSString *line in [text componentsSeparatedByCharactersInSet:
                 NSCharacterSet.newlineCharacterSet]) {
            if ([line containsString:@"Done ("] ||
                [line containsString:@"ply.gg"] ||
                [line containsString:@"playit.gg/claim/"] ||
                [line containsString:@" joined the game"]) {
                [self ingestLogLine:line];
            }
        }
    } @catch (NSException *e) {
        // Log rotated mid-read; next scan recovers.
    } @finally {
        [handle closeFile];
    }
}

- (void)sampleMetrics {
    if (!_jvmStarted) return;
    [self scanLogForReady];
    // CPU: sum of thread cpu_usage (100% = 1 core), memory: resident.
    double cpu = 0;
    thread_act_array_t threads;
    mach_msg_type_number_t threadCount = 0;
    if (task_threads(mach_task_self(), &threads, &threadCount) == KERN_SUCCESS) {
        for (mach_msg_type_number_t i = 0; i < threadCount; i++) {
            thread_basic_info_data_t tinfo;
            mach_msg_type_number_t tcount = THREAD_BASIC_INFO_COUNT;
            if (thread_info(threads[i], THREAD_BASIC_INFO,
                    (thread_info_t)&tinfo, &tcount) == KERN_SUCCESS &&
                !(tinfo.flags & TH_FLAGS_IDLE)) {
                cpu += (double)tinfo.cpu_usage / TH_USAGE_SCALE;
            }
            mach_port_deallocate(mach_task_self(), threads[i]);
        }
        vm_deallocate(mach_task_self(), (vm_address_t)threads,
                      threadCount * sizeof(thread_t));
    }
    long long mem = 0;
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
            (task_info_t)&info, &count) == KERN_SUCCESS) {
        mem = (long long)info.resident_size;
    }
    @synchronized (self) {
        _latestCPUPercent = cpu * 100.0;
        _latestMemoryBytes = mem;
        NSInteger players = _latestPlayerCount;
        if (players < 0 && _serverReady) {
            players = (NSInteger)_mutableOnlinePlayers.count;
        }
        [_mutableHistory addObject:@{
            @"t": [NSDate date],
            @"cpu": @(cpu * 100.0),
            @"mem": @(mem),
            @"tps": _latestTPS ?: @(-1),
            @"players": @(players),
        }];
        while (_mutableHistory.count > 180) {  // 2s x 180 = 6 minutes
            [_mutableHistory removeObjectAtIndex:0];
        }
    }
    // Ask Paper for TPS / player count every ~15s once ready.
    // Replies are parsed in ingestLogLine and hidden from the console.
    if (_serverReady &&
        (!_lastAutoQuery || _lastAutoQuery.timeIntervalSinceNow < -15)) {
        _lastAutoQuery = [NSDate date];
        _expectTPSUntil = [NSDate dateWithTimeIntervalSinceNow:6];
        _expectListUntil = [NSDate dateWithTimeIntervalSinceNow:6];
        [self sendCommand:@"tps"];
        [self sendCommand:@"list"];
    }
}

- (BOOL)prepareStdinPipe {
    @synchronized (self) {
        if (_stdinPrepared) return _stdinWriteEnd >= 0;
        _stdinPrepared = YES;
        int fds[2];
        if (pipe(fds) != 0) {
            _stdinWriteEnd = -1;
            return NO;
        }
        if (dup2(fds[0], STDIN_FILENO) < 0) {
            close(fds[0]);
            close(fds[1]);
            _stdinWriteEnd = -1;
            return NO;
        }
        close(fds[0]);
        _stdinWriteEnd = fds[1];
        return YES;
    }
}

- (BOOL)sendCommand:(NSString *)command {
    if (!command.length) return NO;
    @synchronized (self) {
        if (_stdinWriteEnd < 0 || !_jvmStarted) return NO;
        signal(SIGPIPE, SIG_IGN);
        NSString *payload = [command hasSuffix:@"\n"]
            ? command : [command stringByAppendingString:@"\n"];
        const char *bytes = payload.UTF8String;
        size_t remaining = strlen(bytes);
        while (remaining > 0) {
            ssize_t written = write(_stdinWriteEnd, bytes, remaining);
            if (written < 0) {
                if (errno == EINTR) continue;
                return NO;
            }
            bytes += written;
            remaining -= (size_t)written;
        }
        return YES;
    }
}

@end
