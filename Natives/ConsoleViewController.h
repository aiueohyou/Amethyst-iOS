#import <UIKit/UIKit.h>
@class JavaGUIViewController;
// Terminal-style console tab: live log tail, search, command input.
// GPL-3.0; see LICENSE in the repository root.
@interface ConsoleViewController : UIViewController
// Embed the JVM host view controller (starts the JVM via its viewDidLoad).
- (void)embedJavaGUI:(JavaGUIViewController *)vc;
@end
