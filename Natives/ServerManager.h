// Multi-server registry for the standalone Minecraft (Paper) server UI.
// GPL-3.0; see LICENSE in the repository root.
#import <Foundation/Foundation.h>

// Posted (on the main queue) after the active server changes, or after a
// server is created / duplicated / renamed / deleted, or the active
// server's Paper version / playit setting changes.
extern NSNotificationName const MCActiveServerChangedNotification;

// Keys of the dictionaries returned by -servers / -activeServer.
extern NSString *const MCServerKeyId;       // NSString, UUID
extern NSString *const MCServerKeyName;     // NSString
extern NSString *const MCServerKeyVersion;  // NSString, Paper version
extern NSString *const MCServerKeyPlayit;   // NSNumber (BOOL)
extern NSString *const MCServerKeyCreated;  // NSNumber, seconds since 1970

// Owns the server registry at $AME_HOME/servers.json:
//   { "activeId": <id>, "servers": [ {id,name,version,playit,created} ] }
// Server data lives in $AME_HOME/servers/<id>/ and backups in
// $AME_HOME/backups/<id>/. On first use the legacy single-server layout
// ($AME_HOME/server and $AME_HOME/backups/*.zip) is migrated into the
// first registered server without deleting anything on failure.
//
// This class does not know whether the JVM is running; callers must not
// switch to / delete / duplicate the active server while it is.
@interface ServerManager : NSObject

+ (instancetype)shared;

// Copies of all server entries, oldest first.
- (NSArray<NSDictionary *> *)servers;
// Copy of the active server entry (never nil after first use).
- (NSDictionary *)activeServer;
- (NSString *)activeServerId;

// Data / backup directories. The active variants create the directory.
- (NSString *)activeServerDir;
- (NSString *)activeBackupsDir;
- (NSString *)serverDirForId:(NSString *)serverId;
- (NSString *)backupsDirForId:(NSString *)serverId;

// Per-server Paper version / playit toggle of the active server.
// Writes are mirrored to the legacy NSUserDefaults keys
// (mcserver.version / mcserver.playit / mcserver.name) for compatibility.
- (NSString *)activeVersion;
- (void)setActiveVersion:(NSString *)version;
- (BOOL)activePlayitEnabled;
- (void)setActivePlayitEnabled:(BOOL)enabled;

// Creates a fresh (empty) server. Does not switch to it.
// Returns a copy of the new entry, or nil on failure.
- (NSDictionary *)createServerWithName:(NSString *)name
                               version:(NSString *)version;

// Copies the whole server directory (world, plugins, config, jars)
// except session.lock files and the top-level logs/ folder, on a
// background queue. The copy inherits version/playit from the source.
// Note: playit plugin data inside plugins/ is copied as-is, so the
// duplicate may share the source's playit claim until re-claimed.
// completion is called on the main queue.
- (void)duplicateServerWithId:(NSString *)serverId
                         name:(NSString *)name
                   completion:(void (^)(BOOL ok, NSString *message))completion;

- (BOOL)renameServerWithId:(NSString *)serverId name:(NSString *)name;
// Removes the entry, its data directory and its backups. If the active
// server is deleted, another server becomes active. Refuses (NO) when
// it is the only remaining server.
- (BOOL)deleteServerWithId:(NSString *)serverId;
- (BOOL)switchToServerWithId:(NSString *)serverId;

@end
