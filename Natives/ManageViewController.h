#import <UIKit/UIKit.h>
// Management tab: card list to plugin/mod/world/player/backup/network/settings.
// GPL-3.0; see LICENSE in the repository root.
@interface ManageViewController : UIViewController
// section: plugins, mods, worlds, players, backups, network, properties
- (void)openSection:(NSString *)section;
@end
