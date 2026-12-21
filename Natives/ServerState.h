// Shared runtime state for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.
#import <Foundation/Foundation.h>

extern NSNotificationName const MCServerStateChangedNotification;

@interface ServerState : NSObject
+ (instancetype)shared;
@property(nonatomic) BOOL jvmStarted;
@property(nonatomic) BOOL serverReady;
@property(nonatomic) NSDate *startDate;
@property(nonatomic, copy) NSString *playitAddress;
@property(nonatomic, copy) NSString *claimURL;
@property(nonatomic, readonly) NSSet<NSString *> *onlinePlayers;
// Latest measured metrics (nil / -1 until first real sample).
@property(nonatomic, readonly) NSNumber *latestTPS;      // 1m TPS
@property(nonatomic, readonly) NSInteger latestPlayerCount; // -1 unknown
@property(nonatomic, readonly) NSInteger maxPlayers;        // -1 unknown
@property(nonatomic, readonly) double latestCPUPercent;     // 100 = 1 core
@property(nonatomic, readonly) long long latestMemoryBytes;
// History samples (oldest first, capped): dictionaries with keys
// t (NSDate), cpu (%), mem (bytes), tps (-1 unknown), players (-1 unknown).
@property(nonatomic, readonly) NSArray<NSDictionary *> *metricsHistory;
// Parse a console log line (Done, playit address/claim, join/leave,
// TPS/list replies). Returns YES when the line is the reply to an
// automatic metrics command and should be hidden from the console.
- (BOOL)ingestLogLine:(NSString *)line;
// Create a pipe and dup2 it onto fd 0 so console commands reach the JVM.
// Call once, before launching the JVM. Returns YES when ready.
- (BOOL)prepareStdinPipe;
// Write "command\n" to the JVM stdin pipe. NO when not started.
- (BOOL)sendCommand:(NSString *)command;
@end
