// Server list: switch / create / duplicate / rename / delete servers.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerListViewController.h"
#import "ServerManager.h"
#import "ServerState.h"
#import "ServerTheme.h"

#pragma mark - Cell

@interface MCServerListCell : UITableViewCell
@property(nonatomic) UIView *iconBox;
@property(nonatomic) UIImageView *iconView;
@property(nonatomic) UILabel *nameLabel;
@property(nonatomic) UILabel *detailLabel;
@property(nonatomic) UILabel *activeBadge;
@property(nonatomic) UIButton *menuButton;
@property(nonatomic, copy) NSString *serverId;
@end

@implementation MCServerListCell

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

    self.nameLabel = MCMakeLabel(@"", 16, UIFontWeightSemibold,
                                 MCTextPrimaryColor());
    self.nameLabel.numberOfLines = 1;
    [self.contentView addSubview:self.nameLabel];

    self.detailLabel = MCMakeLabel(@"", 13, UIFontWeightRegular,
                                   MCTextSecondaryColor());
    self.detailLabel.numberOfLines = 1;
    [self.contentView addSubview:self.detailLabel];

    self.activeBadge = MCMakeLabel(@"使用中", 11, UIFontWeightBold,
                                   UIColor.blackColor);
    self.activeBadge.backgroundColor = MCAccentColor();
    self.activeBadge.layer.cornerRadius = 9;
    self.activeBadge.layer.masksToBounds = YES;
    self.activeBadge.textAlignment = NSTextAlignmentCenter;
    self.activeBadge.numberOfLines = 1;
    [self.contentView addSubview:self.activeBadge];

    self.menuButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.menuButton setImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                     forState:UIControlStateNormal];
    self.menuButton.tintColor = MCTextSecondaryColor();
    self.menuButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.menuButton.accessibilityLabel = @"サーバーの操作メニュー";
    [self.contentView addSubview:self.menuButton];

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
        [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.iconBox.trailingAnchor
                                                       constant:14],
        [self.nameLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor
                                                   constant:14],
        [self.nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.activeBadge.leadingAnchor
                                                                   constant:-8],
        [self.detailLabel.leadingAnchor constraintEqualToAnchor:self.nameLabel.leadingAnchor],
        [self.detailLabel.topAnchor constraintEqualToAnchor:self.nameLabel.bottomAnchor
                                                      constant:3],
        [self.detailLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor
                                                         constant:-14],
        [self.detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.menuButton.leadingAnchor
                                                                      constant:-8],
        [self.activeBadge.trailingAnchor constraintEqualToAnchor:self.menuButton.leadingAnchor
                                                           constant:-8],
        [self.activeBadge.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.activeBadge.widthAnchor constraintGreaterThanOrEqualToConstant:48],
        [self.activeBadge.heightAnchor constraintEqualToConstant:20],
        [self.menuButton.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [self.menuButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.menuButton.widthAnchor constraintEqualToConstant:36],
        [self.menuButton.heightAnchor constraintEqualToConstant:44]
    ]];
    return self;
}

@end

#pragma mark - ServerListViewController

@interface ServerListViewController ()
@property(nonatomic) NSArray<NSDictionary *> *servers;
@property(nonatomic) NSMutableDictionary<NSString *, NSNumber *> *sizeCache;
@property(nonatomic) NSMutableSet<NSString *> *sizePending;
@property(nonatomic) BOOL busy;
@end

@implementation ServerListViewController

- (instancetype)init {
    UITableViewStyle style = UITableViewStyleGrouped;
    if (@available(iOS 13.0, *)) style = UITableViewStyleInsetGrouped;
    if ((self = [super initWithStyle:style])) {
        self.title = @"サーバー一覧";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MCBackgroundColor();
    self.tableView.backgroundColor = MCBackgroundColor();
    self.tableView.separatorColor = MCCardBorderColor();
    self.tableView.tintColor = MCAccentColor();
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    [self.tableView registerClass:MCServerListCell.class
           forCellReuseIdentifier:@"MCServerListCell"];
    self.sizeCache = [NSMutableDictionary dictionary];
    self.sizePending = [NSMutableSet set];

    UIButton *createButton = MCMakeCompactButton(@"新規作成", @"plus",
        MCAccentColor(), UIColor.blackColor, self, @selector(createTapped));
    createButton.accessibilityLabel = @"サーバーを新規作成";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithCustomView:createButton];

    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(serversChanged)
            name:MCActiveServerChangedNotification object:nil];
    [self reloadServers];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // The home tab hides the navigation bar; this screen needs it.
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self.sizeCache removeAllObjects];
    [self reloadServers];
}

- (void)serversChanged {
    [self reloadServers];
}

- (void)reloadServers {
    self.servers = [ServerManager.shared servers];
    if (self.isViewLoaded) [self.tableView reloadData];
}

#pragma mark Helpers

- (BOOL)isActive:(NSDictionary *)server {
    return [server[MCServerKeyId]
        isEqualToString:ServerManager.shared.activeServerId];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showJVMRunningAlert {
    [self showAlertWithTitle:@"サーバー稼働中です"
        message:@"JVM稼働中は使用中サーバーの切り替え・削除・複製はできません。"
                 "アプリを終了してから操作してください。"];
}

- (NSString *)sizeTextForServer:(NSDictionary *)server {
    NSString *serverId = server[MCServerKeyId];
    NSNumber *cached = self.sizeCache[serverId];
    if (cached) return MCFormatBytes(cached.longLongValue);
    if (![self.sizePending containsObject:serverId]) {
        [self.sizePending addObject:serverId];
        NSString *dir = [ServerManager.shared serverDirForId:serverId];
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            long long size = MCDirectorySize(dir);
            dispatch_async(dispatch_get_main_queue(), ^{
                ServerListViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.sizeCache[serverId] = @(size);
                [strongSelf.sizePending removeObject:serverId];
                [strongSelf.tableView reloadData];
            });
        });
    }
    return @"計算中…";
}

#pragma mark Table

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.servers.count;
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section {
    return @"サーバー";
}

- (NSString *)tableView:(UITableView *)tableView
titleForFooterInSection:(NSInteger)section {
    return @"タップで使用中サーバーを切り替えます。ワールド・プラグイン・"
            "Paperバージョン・playit設定・バックアップはサーバーごとに"
            "分かれています。";
}

- (void)tableView:(UITableView *)tableView
    willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        ((UITableViewHeaderFooterView *)view).textLabel.textColor =
            MCTextSecondaryColor();
    }
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        ((UITableViewHeaderFooterView *)view).textLabel.textColor =
            MCTextSecondaryColor();
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    MCServerListCell *cell = [tableView
        dequeueReusableCellWithIdentifier:@"MCServerListCell"
                             forIndexPath:indexPath];
    NSDictionary *server = self.servers[(NSUInteger)indexPath.row];
    BOOL active = [self isActive:server];
    cell.serverId = server[MCServerKeyId];
    UIImage *image = [UIImage systemImageNamed:@"server.rack"];
    if (!image) image = [UIImage systemImageNamed:@"cpu"];
    cell.iconView.image = image;
    cell.iconBox.backgroundColor = active ? MCAccentColor()
        : [MCTextSecondaryColor() colorWithAlphaComponent:0.35];
    cell.nameLabel.text = server[MCServerKeyName];
    cell.detailLabel.text = [NSString stringWithFormat:@"Paper %@ ・ %@",
        server[MCServerKeyVersion], [self sizeTextForServer:server]];
    cell.activeBadge.hidden = !active;
    [cell.menuButton removeTarget:nil action:NULL
                 forControlEvents:UIControlEventTouchUpInside];
    [cell.menuButton addTarget:self action:@selector(menuTapped:)
              forControlEvents:UIControlEventTouchUpInside];
    cell.selectionStyle = active ? UITableViewCellSelectionStyleNone
                                 : UITableViewCellSelectionStyleDefault;
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@、%@%@",
        server[MCServerKeyName], cell.detailLabel.text,
        active ? @"、使用中" : @""];
    return cell;
}

- (void)tableView:(UITableView *)tableView
    didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busy) return;
    NSDictionary *server = self.servers[(NSUInteger)indexPath.row];
    if ([self isActive:server]) return;
    if (ServerState.shared.jvmStarted) {
        [self showJVMRunningAlert];
        return;
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"サーバーを切り替えますか？"
        message:[NSString stringWithFormat:
            @"「%@」（Paper %@）を使用中サーバーにします。",
            server[MCServerKeyName], server[MCServerKeyVersion]]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"切り替える"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [ServerManager.shared switchToServerWithId:server[MCServerKeyId]];
            [weakSelf reloadServers];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Create

- (void)createTapped {
    if (self.busy) return;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"サーバーを新規作成"
        message:@"名前を入力してください（空欄なら自動で命名します）"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"例: サバイバル";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"次へ"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *name = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!name.length) {
                name = [NSString stringWithFormat:@"サーバー %lu",
                    (unsigned long)(weakSelf.servers.count + 1)];
            }
            [weakSelf chooseVersionForNewServerNamed:name];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chooseVersionForNewServerNamed:(NSString *)name {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:@"Paperバージョン"
        message:@"26.2は同梱Javaの版数チェックで起動できない場合があります"
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSString *version in @[@"1.21.11", @"1.21.4", @"26.2"]) {
        [sheet addAction:[UIAlertAction actionWithTitle:version
            style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                ServerListViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                NSDictionary *created = [ServerManager.shared
                    createServerWithName:name version:version];
                [strongSelf reloadServers];
                if (created) {
                    [strongSelf offerSwitchToServer:created
                        message:[NSString stringWithFormat:
                            @"「%@」（Paper %@）を作成しました。"
                             "Paperのダウンロードはホーム／設定から行ってください。",
                            name, version]];
                } else {
                    [strongSelf showAlertWithTitle:@"作成に失敗しました"
                                           message:@"もう一度お試しください。"];
                }
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds),
                   CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)offerSwitchToServer:(NSDictionary *)server
                    message:(NSString *)message {
    if (ServerState.shared.jvmStarted) {
        [self showAlertWithTitle:@"完了" message:[message
            stringByAppendingString:
                @"\nサーバー稼働中のため、切り替えはアプリ再起動後に"
                 "行ってください。"]];
        return;
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"完了"
        message:[message stringByAppendingString:
            @"\n今すぐこのサーバーに切り替えますか？"]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"あとで"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"切り替える"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [ServerManager.shared switchToServerWithId:server[MCServerKeyId]];
            [weakSelf reloadServers];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Per-server menu

- (void)menuTapped:(UIButton *)sender {
    if (self.busy) return;
    CGPoint point = [sender convertPoint:CGPointZero toView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath) return;
    NSDictionary *server = self.servers[(NSUInteger)indexPath.row];
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:server[MCServerKeyName]
        message:[NSString stringWithFormat:@"Paper %@ ・ %@",
            server[MCServerKeyVersion], [self sizeTextForServer:server]]
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"名前変更"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf renameServer:server];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"複製"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf duplicateServer:server];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"削除"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [weakSelf confirmDeleteServer:server];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)renameServer:(NSDictionary *)server {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"名前変更" message:nil
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = server[MCServerKeyName];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"変更"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *name = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!name.length) {
                [weakSelf showAlertWithTitle:@"名前が空です"
                                     message:@"サーバー名を入力してください。"];
                return;
            }
            [ServerManager.shared renameServerWithId:server[MCServerKeyId]
                                                name:name];
            [weakSelf reloadServers];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)duplicateServer:(NSDictionary *)server {
    if ([self isActive:server] && ServerState.shared.jvmStarted) {
        [self showJVMRunningAlert];
        return;
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"サーバーを複製"
        message:@"ワールド・プラグイン・設定・Paper jarをすべてコピーします"
                 "（session.lockとlogsは除く）。playitプラグインの連携情報も"
                 "コピーされる場合があるため、複製先でclaimし直す必要が"
                 "あるかもしれません。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [NSString stringWithFormat:@"%@ のコピー",
            server[MCServerKeyName]];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"複製"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            ServerListViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *name = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!name.length) {
                name = [NSString stringWithFormat:@"%@ のコピー",
                    server[MCServerKeyName]];
            }
            [strongSelf startDuplicateOfServer:server name:name];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)startDuplicateOfServer:(NSDictionary *)server name:(NSString *)name {
    self.busy = YES;
    UIAlertController *progress = [UIAlertController
        alertControllerWithTitle:@"複製中…"
        message:@"\n\n"
        preferredStyle:UIAlertControllerStyleAlert];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.color = MCAccentColor();
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [progress.view addSubview:spinner];
    [NSLayoutConstraint activateConstraints:@[
        [spinner.centerXAnchor constraintEqualToAnchor:progress.view.centerXAnchor],
        [spinner.bottomAnchor constraintEqualToAnchor:progress.view.bottomAnchor
                                              constant:-24]
    ]];
    [spinner startAnimating];
    [self presentViewController:progress animated:YES completion:nil];

    __weak typeof(self) weakSelf = self;
    [ServerManager.shared duplicateServerWithId:server[MCServerKeyId]
        name:name
        completion:^(BOOL ok, NSString *message) {
            ServerListViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.busy = NO;
            [strongSelf.sizeCache removeAllObjects];
            [strongSelf reloadServers];
            [progress dismissViewControllerAnimated:YES completion:^{
                if (!ok) {
                    [strongSelf showAlertWithTitle:@"複製に失敗しました"
                                           message:message];
                    return;
                }
                NSDictionary *created = nil;
                for (NSDictionary *candidate in strongSelf.servers) {
                    if ([candidate[MCServerKeyName] isEqualToString:name] &&
                        ![candidate[MCServerKeyId]
                            isEqualToString:server[MCServerKeyId]]) {
                        created = candidate;
                    }
                }
                if (created) {
                    [strongSelf offerSwitchToServer:created message:message];
                } else {
                    [strongSelf showAlertWithTitle:@"完了" message:message];
                }
            }];
        }];
}

- (void)confirmDeleteServer:(NSDictionary *)server {
    if (self.servers.count <= 1) {
        [self showAlertWithTitle:@"削除できません"
            message:@"最後のサーバーは削除できません。"
                     "先に別のサーバーを作成してください。"];
        return;
    }
    BOOL active = [self isActive:server];
    if (active && ServerState.shared.jvmStarted) {
        [self showJVMRunningAlert];
        return;
    }
    NSMutableString *message = [NSMutableString stringWithFormat:
        @"サーバー「%@」のワールド・プラグイン・設定・バックアップを"
         "すべて削除します。元に戻せません。",
        server[MCServerKeyName]];
    if (active) {
        [message appendString:
            @"\n使用中のサーバーのため、削除後は別のサーバーに切り替わります。"];
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"サーバーを削除しますか？"
        message:message
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"削除"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            ServerListViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if ([ServerManager.shared
                    deleteServerWithId:server[MCServerKeyId]]) {
                [strongSelf.sizeCache removeAllObjects];
                [strongSelf reloadServers];
            } else {
                [strongSelf showAlertWithTitle:@"削除できませんでした"
                    message:@"最後のサーバーは削除できません。"];
            }
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
