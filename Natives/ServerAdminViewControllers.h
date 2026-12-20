#import <UIKit/UIKit.h>
// Admin screens for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.

@interface MCBackupHelper : NSObject
+ (NSString *)backupsDir;
// World directories (containing level.dat) inside the server dir.
+ (NSArray<NSString *> *)worldDirs;
// Zip all worlds into backupsDir; completion on main queue.
+ (void)createBackupWithCompletion:(void (^)(BOOL ok, NSString *message))completion;
@end

// Generic jar folder manager (used for mods; plugins have their own screen).
@interface JarFolderViewController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title dir:(NSString *)dir note:(NSString *)note;
@end

@interface WorldViewController : UITableViewController
@end

@interface PlayerViewController : UITableViewController
@end

@interface BackupViewController : UITableViewController
@end

@interface NetworkViewController : UITableViewController
@end

// server.properties editor (key=value rows, saved in place).
@interface PropertiesViewController : UITableViewController
@end
