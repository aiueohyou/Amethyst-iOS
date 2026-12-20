#import <UIKit/UIKit.h>

// Plugin manager for the standalone Minecraft (Paper) server UI.
// Lists server/plugins jars, enable/disable/delete, jar import, and
// Modrinth search/install with SHA-512 verification.
// Based on Amethyst-iOS (GPL-3.0); see LICENSE.
@interface PluginManagerViewController : UITableViewController
@property(nonatomic, copy) NSString *pluginsDir;
@property(nonatomic, copy) NSString *paperVersion;
@end
