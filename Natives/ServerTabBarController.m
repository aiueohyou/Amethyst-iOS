// Root tab bar (icon only): ホーム / コンソール / 管理 / ファイル / 設定.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerTabBarController.h"
#import "ConsoleViewController.h"
#import "FileBrowserViewController.h"
#import "ManageViewController.h"
#import "ServerTheme.h"
#import "ServerViewController.h"
#import "SettingsViewController.h"

@interface ServerTabBarController ()
@property(nonatomic, strong, readwrite) ConsoleViewController *consoleVC;
@property(nonatomic, strong, readwrite) ManageViewController *manageVC;
@end

@implementation ServerTabBarController

- (UINavigationController *)wrap:(UIViewController *)vc
                           title:(NSString *)title
                          symbol:(NSString *)symbol {
    vc.title = title;
    UINavigationController *nav =
        [[UINavigationController alloc] initWithRootViewController:vc];
    MCApplyNavigationStyle(nav);
    // Icon only (no text label); selection shows via tint colour.
    nav.tabBarItem = [[UITabBarItem alloc]
        initWithTitle:nil
                image:[UIImage systemImageNamed:symbol]
        selectedImage:[UIImage systemImageNamed:symbol]];
    nav.tabBarItem.accessibilityLabel = title;
    nav.tabBarItem.imageInsets = UIEdgeInsetsMake(6, 0, -6, 0);
    return nav;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (@available(iOS 13.0, *)) {
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    self.view.backgroundColor = MCBackgroundColor();

    ServerViewController *home = [[ServerViewController alloc] init];
    self.consoleVC = [[ConsoleViewController alloc] init];
    self.manageVC = [[ManageViewController alloc] init];
    FileBrowserViewController *files =
        [[FileBrowserViewController alloc] initWithPath:MCServerDir()
                                                  title:@"ファイル"];
    files.isServerRoot = YES; // root follows the active server
    SettingsViewController *settings = [[SettingsViewController alloc] init];

    self.viewControllers = @[
        [self wrap:home title:@"ホーム" symbol:@"house.fill"],
        [self wrap:self.consoleVC title:@"コンソール" symbol:@"terminal.fill"],
        [self wrap:self.manageVC title:@"管理"
            symbol:@"wrench.and.screwdriver.fill"],
        [self wrap:files title:@"ファイル" symbol:@"folder.fill"],
        [self wrap:settings title:@"設定" symbol:@"gearshape.fill"],
    ];
    MCApplyTabBarStyle(self.tabBar);
    self.selectedIndex = 0;
}

- (void)showConsole {
    self.selectedIndex = 1;
}

- (void)openManageSection:(NSString *)section {
    self.selectedIndex = 2;
    [self.manageVC openSection:section];
}

@end
