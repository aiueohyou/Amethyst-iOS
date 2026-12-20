// Shared runtime state for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerState.h"
#include <signal.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>

NSNotificationName const MCServerStateChangedNotification =
    @"MCServerStateChangedNotification";

@interface ServerState ()
@property(nonatomic, strong) NSMutableSet<NSString *> *mutableOnlinePlayers;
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

- (void)ingestLogLine:(NSString *)line {
    if (!line.length) return;
    BOOL changed = NO;
    @synchronized (self) {
        if (!_serverReady && [line containsString:@"Done ("]) {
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
    if (changed) [self postChanged];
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
