// Management tab for the standalone Minecraft (Paper) server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ManageViewController.h"
#import "ServerTheme.h"
#import "ServerState.h"
#import "ServerAdminViewControllers.h"
#import "PluginManagerViewController.h"
#import "ServerManager.h"
#import "ServerListViewController.h"

#pragma mark - Menu cell

@interface MCManageCell : UITableViewCell
@property(nonatomic) UIView *iconBox;
@property(nonatomic) UIImageView *iconView;
@property(nonatomic) UILabel *titleLabel;
@property(nonatomic) UILabel *subtitleLabel;
@property(nonatomic) UIImageView *chevronView;
- (void)configureWithSymbol:(NSString *)symbol fallback:(NSString *)fallback
                      title:(NSString *)title subtitle:(NSString *)subtitle;
@end

@implementation MCManageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = MCCardColor();
    self.contentView.backgroundColor = MCCardColor();
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [MCAccentColor() colorWithAlphaComponent:0.18];
    self.selectedBackgroundView = selected;

    self.iconBox = [[UIView alloc] init];
    self.iconBox.backgroundColor = MCAccentColor();
    self.iconBox.layer.cornerRadius = 10;
    self.iconBox.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.iconBox];

    self.iconView = [[UIImageView alloc] init];
    self.iconView.tintColor = UIColor.whiteColor;
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.iconBox addSubview:self.iconView];

    self.titleLabel = MCMakeLabel(@"", 16, UIFontWeightSemibold, MCTextPrimaryColor());
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.titleLabel];

    self.subtitleLabel = MCMakeLabel(@"", 13, UIFontWeightRegular, MCTextSecondaryColor());
    self.subtitleLabel.numberOfLines = 2;
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subtitleLabel];

    self.chevronView = [[UIImageView alloc]
        initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
    self.chevronView.tintColor = MCTextSecondaryColor();
    self.chevronView.contentMode = UIViewContentModeScaleAspectFit;
    self.chevronView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.chevronView];

    UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.iconBox.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [self.iconBox.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.iconBox.widthAnchor constraintEqualToConstant:40],
        [self.iconBox.heightAnchor constraintEqualToConstant:40],
        [self.iconView.centerXAnchor constraintEqualToAnchor:self.iconBox.centerXAnchor],
        [self.iconView.centerYAnchor constraintEqualToAnchor:self.iconBox.centerYAnchor],
        [self.iconView.widthAnchor constraintEqualToConstant:22],
        [self.iconView.heightAnchor constraintEqualToConstant:22],
        [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor
                                                       constant:14],
        [self.titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor
                                                   constant:14],
        [self.titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.chevronView.leadingAnchor
                                                                   constant:-8],
        [self.subtitleLabel.leadingAnchor constraintEqualToAnchor:self.titleLabel.leadingAnchor],
        [self.subtitleLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor
                                                      constant:3],
        [self.subtitleLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor
                                                         constant:-14],
        [self.subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.chevronView.leadingAnchor
                                                                      constant:-8],
        [self.chevronView.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [self.chevronView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.chevronView.widthAnchor constraintEqualToConstant:12],
        [self.chevronView.heightAnchor constraintEqualToConstant:18]
    ]];
    return self;
}

- (void)configureWithSymbol:(NSString *)symbol fallback:(NSString *)fallback
                      title:(NSString *)title subtitle:(NSString *)subtitle {
    UIImage *image = [UIImage systemImageNamed:symbol];
    if (!image && fallback.length) image = [UIImage systemImageNamed:fallback];
    self.iconView.image = image;
    self.titleLabel.text = title;
    self.subtitleLabel.text = subtitle;
    self.accessibilityLabel = subtitle.length
        ? [NSString stringWithFormat:@"%@、%@", title, subtitle] : title;
}

@end

#pragma mark - ManageViewController

@interface ManageViewController () <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic) UITableView *tableView;
@property(nonatomic) NSArray<NSDictionary *> *items;
@end

@implementation ManageViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"管理";
    self.view.backgroundColor = MCBackgroundColor();
    self.view.tintColor = MCAccentColor();

    self.items = @[
        @{@"section": @"servers",    @"title": @"サーバー一覧",
          @"symbol": @"server.rack", @"fallback": @"cpu"},
        @{@"section": @"plugins",    @"title": @"プラグイン管理",
          @"symbol": @"puzzlepiece.extension.fill", @"fallback": @"puzzlepiece.fill"},
        @{@"section": @"mods",       @"title": @"MOD管理",
          @"symbol": @"shippingbox.fill", @"fallback": @"archivebox.fill"},
        @{@"section": @"worlds",     @"title": @"ワールド管理",
          @"symbol": @"globe.asia.australia.fill", @"fallback": @"globe"},
        @{@"section": @"players",    @"title": @"プレイヤー管理",
          @"symbol": @"person.2.fill", @"fallback": @"person.fill"},
        @{@"section": @"backups",    @"title": @"バックアップ",
          @"symbol": @"externaldrive.fill", @"fallback": @"archivebox.fill"},
        @{@"section": @"network",    @"title": @"ネットワーク",
          @"symbol": @"network", @"fallback": @"wifi"},
        @{@"section": @"properties", @"title": @"サーバー設定",
          @"symbol": @"gearshape.2.fill", @"fallback": @"gearshape.fill"},
    ];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero
                                                  style:UITableViewStyleInsetGrouped];
    self.tableView.backgroundColor = MCBackgroundColor();
    self.tableView.separatorColor = MCCardBorderColor();
    self.tableView.tintColor = MCAccentColor();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    [self.tableView registerClass:MCManageCell.class
           forCellReuseIdentifier:@"MCManageCell"];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark Subtitles

- (NSUInteger)countFilesInDir:(NSString *)dir matchingSuffixes:(NSArray<NSString *> *)suffixes {
    NSArray<NSString *> *names =
        [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
    NSUInteger count = 0;
    for (NSString *name in names) {
        NSString *lower = name.lowercaseString;
        for (NSString *suffix in suffixes) {
            if ([lower hasSuffix:suffix]) { count++; break; }
        }
    }
    return count;
}

- (NSString *)subtitleForSection:(NSString *)section {
    if ([section isEqualToString:@"servers"]) {
        NSDictionary *active = ServerManager.shared.activeServer;
        return [NSString stringWithFormat:@"使用中: %@ ・ Paper %@ ・ 全%lu台",
            active[MCServerKeyName], active[MCServerKeyVersion],
            (unsigned long)ServerManager.shared.servers.count];
    }
    if ([section isEqualToString:@"plugins"]) {
        NSString *dir = [MCServerDir() stringByAppendingPathComponent:@"plugins"];
        NSUInteger count = [self countFilesInDir:dir
                              matchingSuffixes:@[@".jar", @".jar.disabled"]];
        return count ? [NSString stringWithFormat:@"%lu個のjar", (unsigned long)count]
                     : @"jarなし";
    }
    if ([section isEqualToString:@"mods"]) {
        return @"PaperはMOD非対応・フォルダ管理のみ";
    }
    if ([section isEqualToString:@"worlds"]) {
        NSArray<NSString *> *worlds = [MCBackupHelper worldDirs];
        if (!worlds.count) return @"ワールドなし";
        long long total = 0;
        for (NSString *world in worlds) total += MCDirectorySize(world);
        return [NSString stringWithFormat:@"%luワールド・%@",
                (unsigned long)worlds.count, MCFormatBytes(total)];
    }
    if ([section isEqualToString:@"players"]) {
        NSUInteger count = ServerState.shared.onlinePlayers.count;
        return [NSString stringWithFormat:@"オンライン %lu人", (unsigned long)count];
    }
    if ([section isEqualToString:@"backups"]) {
        NSUInteger count = [self countFilesInDir:[MCBackupHelper backupsDir]
                              matchingSuffixes:@[@".zip"]];
        return count ? [NSString stringWithFormat:@"%lu件", (unsigned long)count]
                     : @"バックアップなし";
    }
    if ([section isEqualToString:@"network"]) {
        NSString *playit = ServerState.shared.playitAddress;
        NSString *lan = MCLANAddress();
        if (playit.length && lan.length)
            return [NSString stringWithFormat:@"LAN %@ ・ playit公開中", lan];
        if (playit.length)
            return [NSString stringWithFormat:@"playit: %@", playit];
        if (lan.length)
            return [NSString stringWithFormat:@"LAN %@ ・ playit未取得", lan];
        return @"LAN未接続 ・ playit未取得";
    }
    if ([section isEqualToString:@"properties"]) {
        return @"server.properties";
    }
    return @"";
}

#pragma mark UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    MCManageCell *cell = [tableView dequeueReusableCellWithIdentifier:@"MCManageCell"
                                                         forIndexPath:indexPath];
    NSDictionary *item = self.items[(NSUInteger)indexPath.row];
    [cell configureWithSymbol:item[@"symbol"] fallback:item[@"fallback"]
                        title:item[@"title"]
                     subtitle:[self subtitleForSection:item[@"section"]]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self openSection:self.items[(NSUInteger)indexPath.row][@"section"]];
}

#pragma mark Navigation

- (void)pushViewController:(UIViewController *)vc {
    if (self.navigationController) {
        [self.navigationController pushViewController:vc animated:YES];
    } else {
        // No stack to push onto (e.g. embedded without a nav controller):
        // present modally so the screen is still reachable.
        UINavigationController *nav =
            [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        MCApplyNavigationStyle(nav);
        [self presentViewController:nav animated:YES completion:nil];
    }
}

- (void)openPlugins {
    // PluginManagerViewController has its own 閉じる button that dismisses,
    // so it must be presented modally in its own nav controller.
    PluginManagerViewController *vc = [[PluginManagerViewController alloc]
        initWithStyle:UITableViewStyleGrouped];
    vc.pluginsDir = [MCServerDir() stringByAppendingPathComponent:@"plugins"];
    vc.paperVersion = ServerManager.shared.activeVersion;
    UINavigationController *nav =
        [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    MCApplyNavigationStyle(nav);
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openSection:(NSString *)section {
    [self loadViewIfNeeded];
    if ([section isEqualToString:@"servers"]) {
        [self pushViewController:[[ServerListViewController alloc] init]];
    } else if ([section isEqualToString:@"plugins"]) {
        [self openPlugins];
    } else if ([section isEqualToString:@"mods"]) {
        NSString *dir = [MCServerDir() stringByAppendingPathComponent:@"mods"];
        JarFolderViewController *vc = [[JarFolderViewController alloc]
            initWithTitle:@"MOD管理" dir:dir
                     note:@"PaperはMOD非対応です。ここでは mods フォルダ内のjarを"
                           "管理するだけです（サーバーには読み込まれません）。"];
        [self pushViewController:vc];
    } else if ([section isEqualToString:@"worlds"]) {
        [self pushViewController:[[WorldViewController alloc]
            initWithStyle:UITableViewStyleInsetGrouped]];
    } else if ([section isEqualToString:@"players"]) {
        [self pushViewController:[[PlayerViewController alloc]
            initWithStyle:UITableViewStyleInsetGrouped]];
    } else if ([section isEqualToString:@"backups"]) {
        [self pushViewController:[[BackupViewController alloc]
            initWithStyle:UITableViewStyleInsetGrouped]];
    } else if ([section isEqualToString:@"network"]) {
        [self pushViewController:[[NetworkViewController alloc]
            initWithStyle:UITableViewStyleInsetGrouped]];
    } else if ([section isEqualToString:@"properties"]) {
        [self pushViewController:[[PropertiesViewController alloc]
            initWithStyle:UITableViewStyleInsetGrouped]];
    }
}

@end
