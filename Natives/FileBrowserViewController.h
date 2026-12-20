#import <UIKit/UIKit.h>
// File browser for the server directory: view/edit text, share, delete.
// GPL-3.0; see LICENSE in the repository root.
@interface FileBrowserViewController : UITableViewController
- (instancetype)initWithPath:(NSString *)path title:(NSString *)title;
@end
