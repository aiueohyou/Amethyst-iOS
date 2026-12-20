#import <UIKit/UIKit.h>
// File browser for the server directory: view/edit text, share, delete.
// GPL-3.0; see LICENSE in the repository root.
@interface FileBrowserViewController : UITableViewController
- (instancetype)initWithPath:(NSString *)path title:(NSString *)title;
// YES for the tab root: its path follows the active server directory
// when the server is switched. Subfolder browsers leave this NO and
// pop back to the root instead of showing the previous server.
@property(nonatomic) BOOL isServerRoot;
@end
