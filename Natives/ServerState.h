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
// Parse a console log line (Done, playit address/claim, join/leave).
- (void)ingestLogLine:(NSString *)line;
// Create a pipe and dup2 it onto fd 0 so console commands reach the JVM.
// Call once, before launching the JVM. Returns YES when ready.
- (BOOL)prepareStdinPipe;
// Write "command\n" to the JVM stdin pipe. NO when not started.
- (BOOL)sendCommand:(NSString *)command;
@end
