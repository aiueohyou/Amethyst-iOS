// Multi-server registry for the standalone Minecraft (Paper) server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerManager.h"
#include <stdlib.h>

NSNotificationName const MCActiveServerChangedNotification =
    @"MCActiveServerChangedNotification";
NSString *const MCServerKeyId = @"id";
NSString *const MCServerKeyName = @"name";
NSString *const MCServerKeyVersion = @"version";
NSString *const MCServerKeyPlayit = @"playit";
NSString *const MCServerKeyCreated = @"created";

static NSString *const kDefaultVersion = @"1.21.11";
static NSString *const kDefaultName = @"マイサーバー";

@interface ServerManager ()
@property(nonatomic) NSMutableArray<NSMutableDictionary *> *entries;
@property(nonatomic, copy) NSString *activeId;
@property(nonatomic) BOOL loaded;
// Set when migrating the legacy $AME_HOME/server failed completely:
// that server keeps using the legacy directory for this session and no
// registry is written, so the next launch retries the migration
// instead of orphaning the existing world.
@property(nonatomic, copy) NSString *legacyFallbackServerId;
// Same idea for legacy backups that could not be moved/copied.
@property(nonatomic, copy) NSString *legacyBackupsFallbackServerId;
@end

@implementation ServerManager

+ (instancetype)shared {
    static ServerManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ServerManager alloc] init];
    });
    return instance;
}

#pragma mark - Paths

- (NSString *)ameHome {
    const char *home = getenv("AME_HOME");
    return home ? @(home) : NSHomeDirectory();
}

- (NSString *)registryPath {
    return [[self ameHome] stringByAppendingPathComponent:@"servers.json"];
}

- (NSString *)serversRoot {
    return [[self ameHome] stringByAppendingPathComponent:@"servers"];
}

- (NSString *)backupsRoot {
    return [[self ameHome] stringByAppendingPathComponent:@"backups"];
}

- (NSString *)legacyServerDir {
    return [[self ameHome] stringByAppendingPathComponent:@"server"];
}

- (BOOL)isValidServerId:(NSString *)serverId {
    // Ids become path components (and delete targets), so only accept
    // UUID-shaped strings even from a hand-edited registry.
    if (![serverId isKindOfClass:NSString.class] || !serverId.length) return NO;
    NSCharacterSet *allowed = [NSCharacterSet
        characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"];
    return [serverId rangeOfCharacterFromSet:allowed.invertedSet].location
        == NSNotFound;
}

- (NSString *)serverDirForId:(NSString *)serverId {
    if (![self isValidServerId:serverId]) return nil;
    if ([serverId isEqualToString:self.legacyFallbackServerId]) {
        return [self legacyServerDir];
    }
    return [[self serversRoot] stringByAppendingPathComponent:serverId];
}

- (NSString *)backupsDirForId:(NSString *)serverId {
    if (![self isValidServerId:serverId]) return nil;
    if ([serverId isEqualToString:self.legacyBackupsFallbackServerId]) {
        return [self backupsRoot];
    }
    return [[self backupsRoot] stringByAppendingPathComponent:serverId];
}

- (void)ensureDirectory:(NSString *)path {
    if (!path.length) return;
    [NSFileManager.defaultManager createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:nil];
}

#pragma mark - Entry helpers (call with @synchronized(self) held)

- (NSMutableDictionary *)entryForIdLocked:(NSString *)serverId {
    for (NSMutableDictionary *entry in self.entries) {
        if ([entry[MCServerKeyId] isEqualToString:serverId]) return entry;
    }
    return nil;
}

- (NSArray<NSString *> *)knownVersions {
    return @[@"1.21.11", @"1.21.4", @"26.2"];
}

- (NSString *)sanitizedVersion:(NSString *)version {
    return [[self knownVersions] containsObject:version]
        ? version : kDefaultVersion;
}

- (NSMutableDictionary *)newEntryWithId:(NSString *)serverId
                                   name:(NSString *)name
                                version:(NSString *)version
                                 playit:(BOOL)playit
                                created:(NSTimeInterval)created {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [@{
        MCServerKeyId: serverId,
        MCServerKeyName: trimmed.length ? trimmed : kDefaultName,
        MCServerKeyVersion: [self sanitizedVersion:version],
        MCServerKeyPlayit: @(playit),
        MCServerKeyCreated: @(created)
    } mutableCopy];
}

// Seed values for the migrated / first server from the legacy defaults.
- (NSString *)seededVersion {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *version = [defaults stringForKey:@"mcserver.version"]
        ?: kDefaultVersion;
    // 26.2 hangs on the bundled JRE; migrate the stored selection to
    // 1.21.11 once (same behaviour ServerViewController had).
    if (![defaults boolForKey:@"mcserver.migrated12111"]) {
        [defaults setBool:YES forKey:@"mcserver.migrated12111"];
        if ([version isEqualToString:@"26.2"]) version = kDefaultVersion;
    }
    return [self sanitizedVersion:version];
}

- (BOOL)seededPlayit {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:@"mcserver.playit"]) return YES;
    return [defaults boolForKey:@"mcserver.playit"];
}

- (NSString *)seededName {
    NSString *name = [NSUserDefaults.standardUserDefaults
        stringForKey:@"mcserver.name"];
    NSString *trimmed = [name stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : kDefaultName;
}

- (void)mirrorDefaultsLocked {
    NSMutableDictionary *active = [self entryForIdLocked:self.activeId];
    if (!active) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:active[MCServerKeyVersion] forKey:@"mcserver.version"];
    [defaults setBool:[active[MCServerKeyPlayit] boolValue]
               forKey:@"mcserver.playit"];
    [defaults setObject:active[MCServerKeyName] forKey:@"mcserver.name"];
}

- (BOOL)persistLocked {
    if (self.legacyFallbackServerId) {
        // Migration failed; writing a registry now would make the
        // legacy directory invisible on the next launch.
        return NO;
    }
    NSDictionary *registry = @{
        @"activeId": self.activeId ?: @"",
        @"servers": self.entries ?: @[]
    };
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:registry
        options:NSJSONWritingPrettyPrinted error:&error];
    if (!data || ![data writeToFile:[self registryPath]
                            options:NSDataWritingAtomic error:&error]) {
        NSLog(@"[MinecraftServer] servers.json write failed: %@", error);
        return NO;
    }
    return YES;
}

- (void)postChanged {
    void (^post)(void) = ^{
        [NSNotificationCenter.defaultCenter
            postNotificationName:MCActiveServerChangedNotification
                          object:self];
    };
    if (NSThread.isMainThread) {
        post();
    } else {
        dispatch_async(dispatch_get_main_queue(), post);
    }
}

#pragma mark - Copy helper

// Recursively copies the contents of src into dst (created as needed).
// Used for migration fallback (copy everything) and duplication
// (skip session.lock files and the top-level logs/ folder).
- (BOOL)copyContentsOfDirectory:(NSString *)src
                    toDirectory:(NSString *)dst
            excludeSessionLock:(BOOL)excludeSessionLock
            excludeTopLevelLogs:(BOOL)excludeTopLevelLogs
                          error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:dst withIntermediateDirectories:YES
                        attributes:nil error:error]) {
        return NO;
    }
    NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:src error:error];
    if (!names) return NO;
    for (NSString *name in names) {
        if (excludeSessionLock && [name isEqualToString:@"session.lock"]) {
            continue;
        }
        if (excludeTopLevelLogs && [name isEqualToString:@"logs"]) {
            continue;
        }
        NSString *srcPath = [src stringByAppendingPathComponent:name];
        NSString *dstPath = [dst stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:srcPath error:nil];
        NSString *type = attrs[NSFileType];
        BOOL ok = NO;
        if ([type isEqualToString:NSFileTypeDirectory]) {
            ok = [self copyContentsOfDirectory:srcPath
                                   toDirectory:dstPath
                           excludeSessionLock:excludeSessionLock
                           excludeTopLevelLogs:NO
                                         error:error];
        } else if ([type isEqualToString:NSFileTypeSymbolicLink]) {
            NSString *target = [fm destinationOfSymbolicLinkAtPath:srcPath
                                                              error:error];
            ok = target && [fm createSymbolicLinkAtPath:dstPath
                                    withDestinationPath:target error:error];
        } else {
            ok = [fm copyItemAtPath:srcPath toPath:dstPath error:error];
        }
        if (!ok) return NO;
    }
    return YES;
}

#pragma mark - Legacy migration / recovery (lock held)

- (void)migrateLegacyBackupsForIdLocked:(NSString *)serverId {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *legacyRoot = [self backupsRoot];
    NSArray<NSString *> *names =
        [fm contentsOfDirectoryAtPath:legacyRoot error:nil];
    if (!names.count) return;
    NSString *destDir = [legacyRoot stringByAppendingPathComponent:serverId];
    [self ensureDirectory:destDir];
    for (NSString *name in names) {
        NSString *src = [legacyRoot stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:src isDirectory:&isDir] || isDir) {
            continue; // per-server backup folders stay where they are
        }
        NSString *dest = [destDir stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:dest]) {
            NSString *base = name.stringByDeletingPathExtension;
            NSString *ext = name.pathExtension;
            NSInteger suffix = 1;
            do {
                NSString *candidate = ext.length
                    ? [NSString stringWithFormat:@"%@-%ld.%@",
                       base, (long)suffix, ext]
                    : [NSString stringWithFormat:@"%@-%ld",
                       base, (long)suffix];
                dest = [destDir stringByAppendingPathComponent:candidate];
                suffix++;
            } while ([fm fileExistsAtPath:dest]);
        }
        NSError *error = nil;
        if ([fm moveItemAtPath:src toPath:dest error:&error]) continue;
        // Move failed: copy, and keep the legacy file as a fallback.
        error = nil;
        if ([fm copyItemAtPath:src toPath:dest error:&error]) continue;
        NSLog(@"[MinecraftServer] legacy backup migration failed for %@: %@",
              name, error);
        self.legacyBackupsFallbackServerId = serverId;
    }
}

- (void)buildRegistryFromDiskLocked {
    NSFileManager *fm = NSFileManager.defaultManager;
    self.entries = [NSMutableArray array];
    self.activeId = nil;

    // Server directories already on disk (registry lost/corrupt, or a
    // previous migration that could not write the registry).
    NSMutableArray<NSString *> *existingIds = [NSMutableArray array];
    for (NSString *name in
         [fm contentsOfDirectoryAtPath:[self serversRoot] error:nil]) {
        if (![self isValidServerId:name]) continue;
        BOOL isDir = NO;
        NSString *path = [[self serversRoot]
            stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:path isDirectory:&isDir] && isDir) {
            [existingIds addObject:name];
        }
    }
    [existingIds sortUsingComparator:
        ^NSComparisonResult(NSString *a, NSString *b) {
            NSDate *da = [fm attributesOfItemAtPath:
                [[self serversRoot] stringByAppendingPathComponent:a]
                error:nil][NSFileCreationDate];
            NSDate *db = [fm attributesOfItemAtPath:
                [[self serversRoot] stringByAppendingPathComponent:b]
                error:nil][NSFileCreationDate];
            NSComparisonResult result = [da compare:db ?: NSDate.distantPast];
            return result != NSOrderedSame ? result : [a compare:b];
        }];

    // Legacy single-server directory.
    NSString *legacyDir = [self legacyServerDir];
    BOOL legacyIsDir = NO;
    BOOL legacyExists = [fm fileExistsAtPath:legacyDir isDirectory:&legacyIsDir];
    BOOL legacyHasContents = legacyExists && legacyIsDir &&
        [fm contentsOfDirectoryAtPath:legacyDir error:nil].count > 0;

    if (legacyExists && legacyIsDir &&
        (legacyHasContents || existingIds.count == 0)) {
        NSString *serverId = NSUUID.UUID.UUIDString.lowercaseString;
        NSString *destDir = [[self serversRoot]
            stringByAppendingPathComponent:serverId];
        [self ensureDirectory:[self serversRoot]];
        NSError *error = nil;
        if (![fm moveItemAtPath:legacyDir toPath:destDir error:&error]) {
            NSLog(@"[MinecraftServer] legacy server move failed (%@); "
                  @"falling back to copy, legacy dir is kept", error);
            error = nil;
            BOOL copied = [self copyContentsOfDirectory:legacyDir
                                            toDirectory:destDir
                                    excludeSessionLock:NO
                                    excludeTopLevelLogs:NO
                                                  error:&error];
            if (!copied) {
                NSLog(@"[MinecraftServer] legacy server copy failed (%@); "
                      @"using legacy dir for this session", error);
                [fm removeItemAtPath:destDir error:nil];
                self.legacyFallbackServerId = serverId;
            }
        }
        [self.entries addObject:[self newEntryWithId:serverId
                                                 name:[self seededName]
                                              version:[self seededVersion]
                                               playit:[self seededPlayit]
                                              created:NSDate.date.timeIntervalSince1970]];
        self.activeId = serverId;
        [self migrateLegacyBackupsForIdLocked:serverId];
    }

    for (NSString *serverId in existingIds) {
        if ([self entryForIdLocked:serverId]) continue;
        NSString *path = [[self serversRoot]
            stringByAppendingPathComponent:serverId];
        NSDate *created = [fm attributesOfItemAtPath:path
                                               error:nil][NSFileCreationDate];
        [self.entries addObject:[self newEntryWithId:serverId
                                                 name:kDefaultName
                                              version:kDefaultVersion
                                               playit:YES
                                              created:created
                                                  ? created.timeIntervalSince1970
                                                  : NSDate.date.timeIntervalSince1970]];
        if (!self.activeId) self.activeId = serverId;
    }

    if (self.entries.count == 0) {
        // Fresh install.
        NSString *serverId = NSUUID.UUID.UUIDString.lowercaseString;
        [self ensureDirectory:[[self serversRoot]
            stringByAppendingPathComponent:serverId]];
        [self.entries addObject:[self newEntryWithId:serverId
                                                 name:[self seededName]
                                              version:[self seededVersion]
                                               playit:[self seededPlayit]
                                              created:NSDate.date.timeIntervalSince1970]];
        self.activeId = serverId;
        [self migrateLegacyBackupsForIdLocked:serverId];
    }
}

- (void)ensureLoadedLocked {
    if (self.loaded) return;
    self.loaded = YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *path = [self registryPath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data
                                                     options:0
                                                       error:nil] : nil;
    if ([json isKindOfClass:NSDictionary.class] &&
        [json[@"servers"] isKindOfClass:NSArray.class]) {
        NSMutableArray<NSMutableDictionary *> *entries =
            [NSMutableArray array];
        for (id raw in json[@"servers"]) {
            if (![raw isKindOfClass:NSDictionary.class]) continue;
            NSString *serverId = raw[MCServerKeyId];
            if (![self isValidServerId:serverId]) continue;
            BOOL duplicate = NO;
            for (NSMutableDictionary *entry in entries) {
                if ([entry[MCServerKeyId] isEqualToString:serverId]) {
                    duplicate = YES;
                    break;
                }
            }
            if (duplicate) continue;
            NSNumber *playit = raw[MCServerKeyPlayit];
            NSNumber *created = raw[MCServerKeyCreated];
            [entries addObject:[self newEntryWithId:serverId
                name:[raw[MCServerKeyName] isKindOfClass:NSString.class]
                    ? raw[MCServerKeyName] : kDefaultName
                version:[raw[MCServerKeyVersion] isKindOfClass:NSString.class]
                    ? raw[MCServerKeyVersion] : kDefaultVersion
                playit:[playit isKindOfClass:NSNumber.class]
                    ? playit.boolValue : YES
                created:[created isKindOfClass:NSNumber.class]
                    ? created.doubleValue
                    : NSDate.date.timeIntervalSince1970]];
        }
        if (entries.count) {
            self.entries = entries;
            NSString *activeId = json[@"activeId"];
            self.activeId = [self entryForIdLocked:activeId]
                ? activeId : entries.firstObject[MCServerKeyId];
            [self mirrorDefaultsLocked];
            return;
        }
    }
    if (data) {
        // Registry exists but is unusable: keep it aside, then recover
        // from the directories on disk instead of starting empty.
        NSString *broken = [NSString stringWithFormat:@"%@.broken-%lld",
            path, (long long)NSDate.date.timeIntervalSince1970];
        [fm moveItemAtPath:path toPath:broken error:nil];
        NSLog(@"[MinecraftServer] servers.json was unusable; kept as %@",
              broken.lastPathComponent);
    }
    [self buildRegistryFromDiskLocked];
    [self persistLocked];
    [self mirrorDefaultsLocked];
}

#pragma mark - Public API

- (NSArray<NSDictionary *> *)servers {
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSMutableArray<NSDictionary *> *result = [NSMutableArray array];
        for (NSMutableDictionary *entry in self.entries) {
            [result addObject:[entry copy]];
        }
        [result sortUsingComparator:
            ^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                NSComparisonResult byCreated =
                    [a[MCServerKeyCreated] compare:b[MCServerKeyCreated]];
                if (byCreated != NSOrderedSame) return byCreated;
                return [a[MCServerKeyName]
                    localizedStandardCompare:b[MCServerKeyName]];
            }];
        return [result copy];
    }
}

- (NSDictionary *)activeServer {
    @synchronized (self) {
        [self ensureLoadedLocked];
        return [[self entryForIdLocked:self.activeId] copy];
    }
}

- (NSString *)activeServerId {
    @synchronized (self) {
        [self ensureLoadedLocked];
        return [self.activeId copy];
    }
}

- (NSString *)activeServerDir {
    NSString *serverId = [self activeServerId];
    NSString *dir = [self serverDirForId:serverId];
    [self ensureDirectory:dir];
    return dir;
}

- (NSString *)activeBackupsDir {
    NSString *serverId = [self activeServerId];
    NSString *dir = [self backupsDirForId:serverId];
    [self ensureDirectory:dir];
    return dir;
}

- (NSString *)activeVersion {
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSString *version =
            [self entryForIdLocked:self.activeId][MCServerKeyVersion];
        return version.length ? version : kDefaultVersion;
    }
}

- (void)setActiveVersion:(NSString *)version {
    BOOL changed = NO;
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSMutableDictionary *active = [self entryForIdLocked:self.activeId];
        NSString *sanitized = [self sanitizedVersion:version];
        if (active &&
            ![active[MCServerKeyVersion] isEqualToString:sanitized]) {
            active[MCServerKeyVersion] = sanitized;
            [self persistLocked];
            changed = YES;
        }
        [self mirrorDefaultsLocked];
    }
    if (changed) [self postChanged];
}

- (BOOL)activePlayitEnabled {
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSNumber *playit =
            [self entryForIdLocked:self.activeId][MCServerKeyPlayit];
        return playit ? playit.boolValue : YES;
    }
}

- (void)setActivePlayitEnabled:(BOOL)enabled {
    BOOL changed = NO;
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSMutableDictionary *active = [self entryForIdLocked:self.activeId];
        if (active &&
            [active[MCServerKeyPlayit] boolValue] != enabled) {
            active[MCServerKeyPlayit] = @(enabled);
            [self persistLocked];
            changed = YES;
        }
        [self mirrorDefaultsLocked];
    }
    if (changed) [self postChanged];
}

- (NSDictionary *)createServerWithName:(NSString *)name
                               version:(NSString *)version {
    NSDictionary *createdEntry = nil;
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSString *serverId = NSUUID.UUID.UUIDString.lowercaseString;
        NSMutableDictionary *entry = [self newEntryWithId:serverId
            name:name.length ? name : @"新しいサーバー"
            version:version
            playit:[self activePlayitEnabled]
            created:NSDate.date.timeIntervalSince1970];
        [self.entries addObject:entry];
        [self ensureDirectory:[self serverDirForId:serverId]];
        [self ensureDirectory:[self backupsDirForId:serverId]];
        [self persistLocked];
        createdEntry = [entry copy];
    }
    [self postChanged];
    return createdEntry;
}

- (void)duplicateServerWithId:(NSString *)serverId
                         name:(NSString *)name
                   completion:(void (^)(BOOL ok, NSString *message))completion {
    NSDictionary *source = nil;
    NSString *sourceDir = nil;
    @synchronized (self) {
        [self ensureLoadedLocked];
        source = [[self entryForIdLocked:serverId] copy];
        sourceDir = [self serverDirForId:serverId];
    }
    if (!source || !sourceDir) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, @"複製元のサーバーが見つかりませんでした");
            });
        }
        return;
    }
    NSString *newId = NSUUID.UUID.UUIDString.lowercaseString;
    NSString *destDir = [[self serversRoot]
        stringByAppendingPathComponent:newId];
    NSString *newName = name.length ? name
        : [NSString stringWithFormat:@"%@ のコピー", source[MCServerKeyName]];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL ok = [self copyContentsOfDirectory:sourceDir
                                    toDirectory:destDir
                            excludeSessionLock:YES
                            excludeTopLevelLogs:YES
                                          error:&error];
        if (!ok) {
            [NSFileManager.defaultManager removeItemAtPath:destDir error:nil];
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(NO, [NSString stringWithFormat:
                        @"複製に失敗しました: %@",
                        error.localizedDescription ?: @"不明なエラー"]);
                });
            }
            return;
        }
        @synchronized (self) {
            NSMutableDictionary *entry = [self newEntryWithId:newId
                name:newName
                version:source[MCServerKeyVersion]
                playit:[source[MCServerKeyPlayit] boolValue]
                created:NSDate.date.timeIntervalSince1970];
            [self.entries addObject:entry];
            [self ensureDirectory:[self backupsDirForId:newId]];
            [self persistLocked];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self postChanged];
            if (completion) {
                completion(YES, [NSString stringWithFormat:
                    @"「%@」を作成しました", newName]);
            }
        });
    });
}

- (BOOL)renameServerWithId:(NSString *)serverId name:(NSString *)name {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return NO;
    BOOL ok = NO;
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSMutableDictionary *entry = [self entryForIdLocked:serverId];
        if (entry) {
            entry[MCServerKeyName] = trimmed;
            [self persistLocked];
            [self mirrorDefaultsLocked];
            ok = YES;
        }
    }
    if (ok) [self postChanged];
    return ok;
}

- (BOOL)deleteServerWithId:(NSString *)serverId {
    NSString *dirToRemove = nil;
    NSString *backupsToRemove = nil;
    BOOL removeLegacyLooseBackups = NO;
    @synchronized (self) {
        [self ensureLoadedLocked];
        NSMutableDictionary *entry = [self entryForIdLocked:serverId];
        if (!entry || self.entries.count <= 1) return NO;
        dirToRemove = [self serverDirForId:serverId];
        backupsToRemove = [[self backupsRoot]
            stringByAppendingPathComponent:serverId];
        removeLegacyLooseBackups =
            [serverId isEqualToString:self.legacyBackupsFallbackServerId];
        [self.entries removeObject:entry];
        if ([self.activeId isEqualToString:serverId]) {
            self.activeId = self.entries.firstObject[MCServerKeyId];
        }
        if ([serverId isEqualToString:self.legacyFallbackServerId]) {
            self.legacyFallbackServerId = nil;
        }
        if (removeLegacyLooseBackups) {
            self.legacyBackupsFallbackServerId = nil;
        }
        [self persistLocked];
        [self mirrorDefaultsLocked];
    }
    [self postChanged];
    // Removing a world can take a while; the registry no longer
    // references it, so clean up off the main thread.
    NSString *backupsRoot = [self backupsRoot];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        if (dirToRemove) [fm removeItemAtPath:dirToRemove error:nil];
        if (backupsToRemove) {
            [fm removeItemAtPath:backupsToRemove error:nil];
        }
        if (removeLegacyLooseBackups) {
            for (NSString *name in
                 [fm contentsOfDirectoryAtPath:backupsRoot error:nil]) {
                NSString *path = [backupsRoot
                    stringByAppendingPathComponent:name];
                BOOL isDir = NO;
                if ([fm fileExistsAtPath:path isDirectory:&isDir] && !isDir) {
                    [fm removeItemAtPath:path error:nil];
                }
            }
        }
    });
    return YES;
}

- (BOOL)switchToServerWithId:(NSString *)serverId {
    BOOL changed = NO;
    @synchronized (self) {
        [self ensureLoadedLocked];
        if (![self entryForIdLocked:serverId]) return NO;
        if (![self.activeId isEqualToString:serverId]) {
            self.activeId = serverId;
            [self persistLocked];
            changed = YES;
        }
        [self mirrorDefaultsLocked];
    }
    [self ensureDirectory:[self serverDirForId:serverId]];
    if (changed) [self postChanged];
    return YES;
}

@end
