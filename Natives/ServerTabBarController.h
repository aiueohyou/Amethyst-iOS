#import <UIKit/UIKit.h>
@class ConsoleViewController;
@class ManageViewController;
// Root tab bar: ホーム / コンソール / 管理 / ファイル / 設定.
// GPL-3.0; see LICENSE in the repository root.
@interface ServerTabBarController : UITabBarController
@property(nonatomic, readonly) ConsoleViewController *consoleVC;
@property(nonatomic, readonly) ManageViewController *manageVC;
- (void)showConsole;
- (void)openManageSection:(NSString *)section;
@end
