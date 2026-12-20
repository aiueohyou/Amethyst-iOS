// Admin screens for the standalone Minecraft (Paper) server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerAdminViewControllers.h"
#import "ServerTheme.h"
#import "ServerState.h"
#import "UnzipKit.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Shared helpers

static void MCAdminEnsureDir(NSString *dir) {
    [NSFileManager.defaultManager createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil error:nil];
}

static long long MCAdminFileSize(NSString *path) {
    NSDictionary *attrs =
        [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    return (long long)[attrs[NSFileSize] unsignedLongLongValue];
}

static UIImage *MCAdminSymbol(NSString *name, NSString *fallback) {
    UIImage *image = [UIImage systemImageNamed:name];
    if (!image && fallback.length) image = [UIImage systemImageNamed:fallback];
    return image;
}

@interface UITableViewController (MCAdminStyle)
- (void)mcAdmin_styleTable;
- (void)mcAdmin_styleCell:(UITableViewCell *)cell;
- (void)mcAdmin_showAlertWithTitle:(NSString *)title message:(NSString *)message;
- (void)mcAdmin_confirmWithTitle:(NSString *)title message:(NSString *)message
                     actionTitle:(NSString *)actionTitle destructive:(BOOL)destructive
                         handler:(void (^)(void))handler;
- (void)mcAdmin_presentActionSheet:(UIAlertController *)sheet sourceView:(UIView *)sourceView;
- (void)mcAdmin_shareItems:(NSArray *)items sourceView:(UIView *)sourceView;
- (UIAlertController *)mcAdmin_showProgressWithTitle:(NSString *)title;
- (void)mcAdmin_dismissProgress:(UIAlertController *)progress
                     completion:(void (^)(void))completion;
@end

@implementation UITableViewController (MCAdminStyle)

- (void)mcAdmin_styleTable {
    self.view.backgroundColor = MCBackgroundColor();
    self.view.tintColor = MCAccentColor();
    self.tableView.backgroundColor = MCBackgroundColor();
    self.tableView.separatorColor = MCCardBorderColor();
    self.tableView.tintColor = MCAccentColor();
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
}

- (void)mcAdmin_styleCell:(UITableViewCell *)cell {
    cell.backgroundColor = MCCardColor();
    cell.contentView.backgroundColor = MCCardColor();
    cell.textLabel.textColor = MCTextPrimaryColor();
    cell.detailTextLabel.textColor = MCTextSecondaryColor();
    cell.tintColor = MCAccentColor();
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [MCAccentColor() colorWithAlphaComponent:0.18];
    cell.selectedBackgroundView = selected;
}

- (void)mcAdmin_showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)mcAdmin_confirmWithTitle:(NSString *)title message:(NSString *)message
                     actionTitle:(NSString *)actionTitle destructive:(BOOL)destructive
                         handler:(void (^)(void))handler {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction
        actionWithTitle:actionTitle
                  style:destructive ? UIAlertActionStyleDestructive
                                    : UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) { if (handler) handler(); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)mcAdmin_presentActionSheet:(UIAlertController *)sheet sourceView:(UIView *)sourceView {
    // Action sheets need a popover anchor on iPad.
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover) {
        popover.sourceView = sourceView ?: self.view;
        popover.sourceRect = (sourceView ?: self.view).bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)mcAdmin_shareItems:(NSArray *)items sourceView:(UIView *)sourceView {
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:items
                                          applicationActivities:nil];
    UIPopoverPresentationController *popover = share.popoverPresentationController;
    if (popover) {
        popover.sourceView = sourceView ?: self.view;
        popover.sourceRect = (sourceView ?: self.view).bounds;
    }
    [self presentViewController:share animated:YES completion:nil];
}

- (UIAlertController *)mcAdmin_showProgressWithTitle:(NSString *)title {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title message:@"\n\n"
                  preferredStyle:UIAlertControllerStyleAlert];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.color = MCAccentColor();
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [alert.view addSubview:spinner];
    [NSLayoutConstraint activateConstraints:@[
        [spinner.centerXAnchor constraintEqualToAnchor:alert.view.centerXAnchor],
        [spinner.bottomAnchor constraintEqualToAnchor:alert.view.bottomAnchor constant:-24],
    ]];
    [spinner startAnimating];
    [self presentViewController:alert animated:YES completion:nil];
    return alert;
}

- (void)mcAdmin_dismissProgress:(UIAlertController *)progress
                     completion:(void (^)(void))completion {
    if (!progress) {
        if (completion) completion();
        return;
    }
    [progress dismissViewControllerAnimated:YES completion:completion];
}

@end

// Shared section header/footer styling; call from willDisplayHeader/Footer.
static void MCAdminStyleHeaderFooter(UIView *view) {
    if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
    UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
    header.textLabel.textColor = MCTextSecondaryColor();
    header.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
}

#pragma mark - MCBackupHelper

@implementation MCBackupHelper

+ (NSString *)backupsDir {
    // MCServerDir() is $AME_HOME/server, so backups live in $AME_HOME/backups.
    NSString *dir = [[MCServerDir() stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"backups"];
    MCAdminEnsureDir(dir);
    return dir;
}

+ (NSArray<NSString *> *)worldDirs {
    NSString *serverDir = MCServerDir();
    NSArray<NSString *> *names =
        [NSFileManager.defaultManager contentsOfDirectoryAtPath:serverDir error:nil];
    NSMutableArray<NSString *> *worlds = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *path = [serverDir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isDir] || !isDir)
            continue;
        NSString *levelDat = [path stringByAppendingPathComponent:@"level.dat"];
        if ([NSFileManager.defaultManager fileExistsAtPath:levelDat])
            [worlds addObject:path];
    }
    [worlds sortUsingSelector:@selector(localizedStandardCompare:)];
    return [worlds copy];
}

+ (void)createBackupWithCompletion:(void (^)(BOOL ok, NSString *message))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        void (^finish)(BOOL, NSString *) = ^(BOOL ok, NSString *message) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(ok, message);
            });
        };

        NSArray<NSString *> *worlds = [self worldDirs];
        if (!worlds.count) {
            finish(NO, @"ワールドが見つかりません。サーバーを一度起動して"
                        "ワールドを作成してください。");
            return;
        }

        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyyMMdd-HHmmss";
        NSString *fileName = [NSString stringWithFormat:@"backup-%@.zip",
                              [formatter stringFromDate:NSDate.date]];
        NSString *zipPath = [[self backupsDir] stringByAppendingPathComponent:fileName];
        // UZKArchive creates a fresh archive when the file does not exist.
        [NSFileManager.defaultManager removeItemAtPath:zipPath error:nil];

        NSError *error = nil;
        UZKArchive *archive = [[UZKArchive alloc] initWithPath:zipPath error:&error];
        if (!archive) {
            finish(NO, [NSString stringWithFormat:@"バックアップを作成できませんでした: %@",
                        error.localizedDescription ?: @"不明なエラー"]);
            return;
        }

        NSFileManager *fm = NSFileManager.defaultManager;
        NSUInteger written = 0;
        for (NSString *world in worlds) {
            NSString *worldName = world.lastPathComponent;
            NSDirectoryEnumerator<NSString *> *enumerator =
                [fm enumeratorAtPath:world];
            for (NSString *relative in enumerator) {
                if ([relative.lastPathComponent isEqualToString:@"session.lock"])
                    continue;
                NSString *fullPath = [world stringByAppendingPathComponent:relative];
                BOOL isDir = NO;
                if (![fm fileExistsAtPath:fullPath isDirectory:&isDir] || isDir)
                    continue;
                @autoreleasepool {
                    NSData *data = [NSData dataWithContentsOfFile:fullPath];
                    if (!data) continue;
                    NSString *entry = [worldName stringByAppendingPathComponent:relative];
                    error = nil;
                    if (![archive writeData:data filePath:entry error:&error]) {
                        [fm removeItemAtPath:zipPath error:nil];
                        finish(NO, [NSString stringWithFormat:
                            @"バックアップに失敗しました（%@）: %@", entry,
                            error.localizedDescription ?: @"不明なエラー"]);
                        return;
                    }
                    written++;
                }
            }
        }

        NSString *properties =
            [MCServerDir() stringByAppendingPathComponent:@"server.properties"];
        NSData *propertiesData = [NSData dataWithContentsOfFile:properties];
        if (propertiesData) {
            error = nil;
            if ([archive writeData:propertiesData
                          filePath:@"server.properties" error:&error]) {
                written++;
            }
        }

        if (!written) {
            [fm removeItemAtPath:zipPath error:nil];
            finish(NO, @"バックアップできるファイルがありませんでした。");
            return;
        }
        finish(YES, [NSString stringWithFormat:@"%@ を作成しました（%luファイル・%@）",
                     fileName, (unsigned long)written,
                     MCFormatBytes(MCAdminFileSize(zipPath))]);
    });
}

@end

#pragma mark - JarFolderViewController

@interface JarFolderViewController () <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSString *folderTitle;
@property(nonatomic, copy) NSString *dir;
@property(nonatomic, copy) NSString *note;
@property(nonatomic) NSArray<NSString *> *files;
@end

@implementation JarFolderViewController

- (instancetype)initWithTitle:(NSString *)title dir:(NSString *)dir note:(NSString *)note {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _folderTitle = [title copy];
        _dir = [dir copy];
        _note = [note copy];
        _files = @[];
    }
    return self;
}

- (instancetype)initWithStyle:(UITableViewStyle)style {
    return [self initWithTitle:@"jar管理"
                           dir:[MCServerDir() stringByAppendingPathComponent:@"mods"]
                          note:@""];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.folderTitle;
    [self mcAdmin_styleTable];
    MCAdminEnsureDir(self.dir);

    UIBarButtonItem *importButton = [[UIBarButtonItem alloc]
        initWithImage:MCAdminSymbol(@"plus", nil) style:UIBarButtonItemStylePlain
               target:self action:@selector(importJar)];
    importButton.accessibilityLabel = @"jarを取り込む";
    self.navigationItem.rightBarButtonItem = importButton;

    if (self.note.length) {
        CGFloat width = MAX(self.view.bounds.size.width, 320);
        CGRect textRect = [self.note boundingRectWithSize:CGSizeMake(width - 40, CGFLOAT_MAX)
                                                  options:NSStringDrawingUsesLineFragmentOrigin
                                               attributes:@{NSFontAttributeName:
                                                                [UIFont systemFontOfSize:13]}
                                                  context:nil];
        CGFloat height = ceil(textRect.size.height) + 24;
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
        UILabel *label = MCMakeLabel(self.note, 13, UIFontWeightRegular,
                                     MCTextSecondaryColor());
        label.numberOfLines = 0;
        label.frame = CGRectMake(20, 12, width - 40, height - 24);
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [header addSubview:label];
        self.tableView.tableHeaderView = header;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadFiles];
}

- (void)reloadFiles {
    MCAdminEnsureDir(self.dir);
    NSArray<NSString *> *names =
        [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.dir error:nil];
    NSMutableArray<NSString *> *jars = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *lower = name.lowercaseString;
        if ([lower hasSuffix:@".jar"] || [lower hasSuffix:@".jar.disabled"])
            [jars addObject:name];
    }
    [jars sortUsingSelector:@selector(localizedStandardCompare:)];
    self.files = [jars copy];
    [self.tableView reloadData];
}

- (BOOL)isDisabled:(NSString *)name {
    return [name.lowercaseString hasSuffix:@".disabled"];
}

#pragma mark UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.files.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"JarCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:@"JarCell"];
    }
    [self mcAdmin_styleCell:cell];
    if (!self.files.count) {
        cell.textLabel.text = @"jarがありません";
        cell.textLabel.textColor = MCTextSecondaryColor();
        cell.detailTextLabel.text = @"右上の＋からjarを取り込めます";
        cell.imageView.image = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSString *name = self.files[(NSUInteger)indexPath.row];
    BOOL disabled = [self isDisabled:name];
    NSString *path = [self.dir stringByAppendingPathComponent:name];
    cell.textLabel.text = name;
    cell.textLabel.textColor = disabled ? MCTextSecondaryColor() : MCTextPrimaryColor();
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@",
        MCFormatBytes(MCAdminFileSize(path)), disabled ? @" ・ 無効" : @""];
    cell.imageView.image = MCAdminSymbol(@"shippingbox.fill", @"archivebox.fill");
    cell.imageView.tintColor = disabled ? MCTextSecondaryColor() : MCAccentColor();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (NSString *)tableView:(UITableView *)tableView
    titleForFooterInSection:(NSInteger)section {
    return @"有効/無効・削除・追加は次回サーバー起動時に反映されます。";
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)toggleFile:(NSString *)name {
    BOOL disabled = [self isDisabled:name];
    NSString *newName = disabled
        ? [name substringToIndex:name.length - @".disabled".length]
        : [name stringByAppendingString:@".disabled"];
    NSString *src = [self.dir stringByAppendingPathComponent:name];
    NSString *dst = [self.dir stringByAppendingPathComponent:newName];
    if ([NSFileManager.defaultManager fileExistsAtPath:dst]) {
        [self mcAdmin_showAlertWithTitle:@"変更できません"
                                 message:[NSString stringWithFormat:
                                     @"%@ が既に存在します。", newName]];
        return;
    }
    NSError *error = nil;
    if (![NSFileManager.defaultManager moveItemAtPath:src toPath:dst error:&error]) {
        [self mcAdmin_showAlertWithTitle:@"変更に失敗しました"
                                 message:error.localizedDescription];
    }
    [self reloadFiles];
}

- (void)deleteFile:(NSString *)name {
    __weak typeof(self) weakSelf = self;
    [self mcAdmin_confirmWithTitle:@"jarを削除"
                           message:[NSString stringWithFormat:
                               @"%@ を削除しますか？この操作は取り消せません。", name]
                       actionTitle:@"削除" destructive:YES handler:^{
        JarFolderViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSError *error = nil;
        NSString *path = [strongSelf.dir stringByAppendingPathComponent:name];
        if (![NSFileManager.defaultManager removeItemAtPath:path error:&error]) {
            [strongSelf mcAdmin_showAlertWithTitle:@"削除に失敗しました"
                                           message:error.localizedDescription];
        }
        [strongSelf reloadFiles];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.files.count) return;
    NSString *name = self.files[(NSUInteger)indexPath.row];
    BOOL disabled = [self isDisabled:name];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    __weak typeof(self) weakSelf = self;

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:name message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction
        actionWithTitle:disabled ? @"有効化" : @"無効化"
                  style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) { [weakSelf toggleFile:name]; }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"共有" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
            JarFolderViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *path = [strongSelf.dir stringByAppendingPathComponent:name];
            [strongSelf mcAdmin_shareItems:@[[NSURL fileURLWithPath:path]]
                                sourceView:cell];
        }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"削除" style:UIAlertActionStyleDestructive
                handler:^(UIAlertAction *action) { [weakSelf deleteFile:name]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self mcAdmin_presentActionSheet:sheet sourceView:cell];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.files.count) return nil;
    NSString *name = self.files[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleDestructive
                            title:@"削除"
                          handler:^(UIContextualAction *action, UIView *sourceView,
                                    void (^completionHandler)(BOOL)) {
            completionHandler(NO); // keep the row until the confirm alert decides
            [weakSelf deleteFile:name];
        }];
    delete.backgroundColor = MCDangerColor();
    return [UISwipeActionsConfiguration configurationWithActions:@[delete]];
}

#pragma mark Import

- (void)importJar {
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    UTType *jarType = [UTType typeWithFilenameExtension:@"jar"];
    UTType *zipType = [UTType typeWithFilenameExtension:@"zip"];
    if (jarType) [types addObject:jarType];
    if (zipType) [types addObject:zipType];
    [types addObject:UTTypeData];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:types asCopy:NO];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    MCAdminEnsureDir(self.dir);
    NSUInteger ok = 0, ng = 0;
    for (NSURL *url in urls) {
        NSString *name = url.lastPathComponent;
        if (![name.lowercaseString hasSuffix:@".jar"]) { ng++; continue; }
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSString *dest = [self.dir stringByAppendingPathComponent:name];
        [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
        NSError *error = nil;
        if ([NSFileManager.defaultManager copyItemAtPath:url.path toPath:dest error:&error])
            ok++;
        else
            ng++;
        if (scoped) [url stopAccessingSecurityScopedResource];
    }
    [self reloadFiles];
    NSString *message = ng
        ? [NSString stringWithFormat:@"%lu件取り込みました（%lu件失敗：.jar以外など）。"
              "次回サーバー起動時に反映されます。",
           (unsigned long)ok, (unsigned long)ng]
        : [NSString stringWithFormat:@"%lu件取り込みました。"
              "次回サーバー起動時に反映されます。", (unsigned long)ok];
    [self mcAdmin_showAlertWithTitle:@"取り込み完了" message:message];
}

@end

#pragma mark - WorldViewController

@interface WorldViewController ()
@property(nonatomic) NSArray<NSString *> *worlds;
@property(nonatomic) NSDictionary<NSString *, NSNumber *> *sizes;
@property(nonatomic) BOOL busy;
@end

@implementation WorldViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ワールド管理";
    [self mcAdmin_styleTable];
    self.worlds = @[];
    self.sizes = @{};
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"全ワールドをバックアップ" style:UIBarButtonItemStylePlain
               target:self action:@selector(backupAllWorlds)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadWorlds];
}

- (void)reloadWorlds {
    self.worlds = [MCBackupHelper worldDirs];
    [self.tableView reloadData];
    NSArray<NSString *> *worlds = self.worlds;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableDictionary<NSString *, NSNumber *> *sizes = [NSMutableDictionary dictionary];
        for (NSString *world in worlds) sizes[world] = @(MCDirectorySize(world));
        dispatch_async(dispatch_get_main_queue(), ^{
            WorldViewController *strongSelf = weakSelf;
            if (!strongSelf || ![strongSelf.worlds isEqualToArray:worlds]) return;
            strongSelf.sizes = [sizes copy];
            [strongSelf.tableView reloadData];
        });
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.worlds.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"WorldCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:@"WorldCell"];
    }
    [self mcAdmin_styleCell:cell];
    if (!self.worlds.count) {
        cell.textLabel.text = @"ワールドがありません";
        cell.textLabel.textColor = MCTextSecondaryColor();
        cell.detailTextLabel.text = @"サーバーを一度起動するとワールドが作成されます";
        cell.imageView.image = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSString *world = self.worlds[(NSUInteger)indexPath.row];
    NSNumber *size = self.sizes[world];
    cell.textLabel.text = world.lastPathComponent;
    cell.detailTextLabel.text = size ? MCFormatBytes(size.longLongValue) : @"サイズ計算中…";
    cell.imageView.image = MCAdminSymbol(@"globe.asia.australia.fill", @"globe");
    cell.imageView.tintColor = MCAccentColor();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (NSString *)tableView:(UITableView *)tableView
    titleForFooterInSection:(NSInteger)section {
    return @"level.dat を含むフォルダをワールドとして表示しています。";
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)backupAllWorlds {
    if (self.busy) return;
    self.busy = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    UIAlertController *progress = [self mcAdmin_showProgressWithTitle:@"バックアップ作成中…"];
    __weak typeof(self) weakSelf = self;
    [MCBackupHelper createBackupWithCompletion:^(BOOL ok, NSString *message) {
        WorldViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        strongSelf.navigationItem.rightBarButtonItem.enabled = YES;
        [strongSelf mcAdmin_dismissProgress:progress completion:^{
            [strongSelf mcAdmin_showAlertWithTitle:ok ? @"バックアップ完了"
                                                      : @"バックアップ失敗"
                                           message:message];
        }];
    }];
}

- (void)deleteWorld:(NSString *)world {
    BOOL running = ServerState.shared.jvmStarted;
    NSString *message = running
        ? [NSString stringWithFormat:
            @"サーバー稼働中です。%@ を削除するとワールドが破損する恐れがあります。"
             "先にサーバーを停止してください。それでも削除しますか？\n"
             "この操作は取り消せません。", world.lastPathComponent]
        : [NSString stringWithFormat:
            @"%@ を削除しますか？この操作は取り消せません。"
             "削除前にバックアップを作成することをおすすめします。",
            world.lastPathComponent];
    __weak typeof(self) weakSelf = self;
    [self mcAdmin_confirmWithTitle:@"ワールドを削除" message:message
                       actionTitle:@"削除" destructive:YES handler:^{
        WorldViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSError *error = nil;
        if (![NSFileManager.defaultManager removeItemAtPath:world error:&error]) {
            [strongSelf mcAdmin_showAlertWithTitle:@"削除に失敗しました"
                                           message:error.localizedDescription];
        }
        [strongSelf reloadWorlds];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.worlds.count) return;
    NSString *world = self.worlds[(NSUInteger)indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    __weak typeof(self) weakSelf = self;

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:world.lastPathComponent message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"バックアップ作成（全ワールド）"
                  style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) { [weakSelf backupAllWorlds]; }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"共有" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
            [weakSelf mcAdmin_shareItems:
                @[[NSURL fileURLWithPath:world isDirectory:YES]] sourceView:cell];
        }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"削除" style:UIAlertActionStyleDestructive
                handler:^(UIAlertAction *action) { [weakSelf deleteWorld:world]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self mcAdmin_presentActionSheet:sheet sourceView:cell];
}

@end

#pragma mark - PlayerViewController

typedef NS_ENUM(NSInteger, MCPlayerSection) {
    MCPlayerSectionOnline = 0,
    MCPlayerSectionOP,
    MCPlayerSectionWhitelist,
    MCPlayerSectionBanned,
    MCPlayerSectionCount,
};

@interface PlayerViewController ()
@property(nonatomic) NSArray<NSString *> *online;
@property(nonatomic) NSArray<NSString *> *ops;
@property(nonatomic) NSArray<NSString *> *whitelist;
@property(nonatomic) NSArray<NSString *> *banned;
@end

@implementation PlayerViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"プレイヤー管理";
    [self mcAdmin_styleTable];
    self.online = @[]; self.ops = @[]; self.whitelist = @[]; self.banned = @[];
    UIBarButtonItem *addButton = [[UIBarButtonItem alloc]
        initWithImage:MCAdminSymbol(@"person.crop.circle.badge.plus", @"plus")
                style:UIBarButtonItemStylePlain
               target:self action:@selector(addToWhitelist)];
    addButton.accessibilityLabel = @"ホワイトリストに追加";
    self.navigationItem.rightBarButtonItem = addButton;
    [NSNotificationCenter.defaultCenter
        addObserver:self selector:@selector(reloadPlayers)
               name:MCServerStateChangedNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadPlayers];
}

// ops.json / whitelist.json / banned-players.json are arrays of {name, ...}.
- (NSArray<NSString *> *)namesFromJSONFile:(NSString *)fileName {
    NSString *path = [MCServerDir() stringByAppendingPathComponent:fileName];
    NSData *data = [NSData dataWithContentsOfFile:path];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (id entry in (NSArray *)json) {
        if ([entry isKindOfClass:NSDictionary.class] &&
            [entry[@"name"] isKindOfClass:NSString.class] &&
            [entry[@"name"] length]) {
            [names addObject:entry[@"name"]];
        }
    }
    [names sortUsingSelector:@selector(localizedStandardCompare:)];
    return [names copy];
}

- (void)reloadPlayers {
    NSMutableArray<NSString *> *online =
        [ServerState.shared.onlinePlayers.allObjects mutableCopy];
    [online sortUsingSelector:@selector(localizedStandardCompare:)];
    self.online = [online copy];
    self.ops = [self namesFromJSONFile:@"ops.json"];
    self.whitelist = [self namesFromJSONFile:@"whitelist.json"];
    self.banned = [self namesFromJSONFile:@"banned-players.json"];
    [self.tableView reloadData];
}

- (NSArray<NSString *> *)namesForSection:(NSInteger)section {
    switch (section) {
        case MCPlayerSectionOnline:    return self.online;
        case MCPlayerSectionOP:        return self.ops;
        case MCPlayerSectionWhitelist: return self.whitelist;
        default:                       return self.banned;
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return MCPlayerSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)[self namesForSection:section].count, 1);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSArray<NSString *> *titles = @[@"オンライン", @"OP", @"ホワイトリスト", @"BAN"];
    return [NSString stringWithFormat:@"%@ (%lu)", titles[(NSUInteger)section],
            (unsigned long)[self namesForSection:section].count];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == MCPlayerSectionBanned)
        return @"コマンドはコンソール経由で送信されます。"
                "サーバー停止中は送信できません。";
    return nil;
}

- (void)tableView:(UITableView *)tableView
    willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PlayerCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:@"PlayerCell"];
    }
    [self mcAdmin_styleCell:cell];
    NSArray<NSString *> *names = [self namesForSection:indexPath.section];
    if (!names.count) {
        cell.textLabel.text = @"なし";
        cell.textLabel.textColor = MCTextSecondaryColor();
        cell.imageView.image = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    cell.textLabel.text = names[(NSUInteger)indexPath.row];
    cell.textLabel.textColor = MCTextPrimaryColor();
    NSArray<NSString *> *symbols = @[@"person.fill", @"star.fill",
                                     @"checkmark.shield.fill", @"hand.raised.fill"];
    cell.imageView.image = MCAdminSymbol(symbols[(NSUInteger)indexPath.section],
                                         @"person.fill");
    cell.imageView.tintColor = indexPath.section == MCPlayerSectionBanned
        ? MCDangerColor() : MCAccentColor();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

#pragma mark Commands

- (BOOL)isCommandSafeName:(NSString *)name {
    if (!name.length) return NO;
    NSCharacterSet *bad = [NSCharacterSet
        characterSetWithCharactersInString:@" \t\n\r;/\\"];
    return [name rangeOfCharacterFromSet:bad].location == NSNotFound;
}

- (void)sendCommand:(NSString *)command {
    if (![ServerState.shared sendCommand:command]) {
        [self mcAdmin_showAlertWithTitle:@"サーバー未起動"
                                 message:@"コマンドを送信できませんでした。"
                                          "サーバーを起動してから実行してください。"];
        return;
    }
    // Give the server a moment to rewrite ops.json etc., then refresh.
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [weakSelf reloadPlayers];
    });
}

- (void)confirmCommand:(NSString *)command title:(NSString *)title
               message:(NSString *)message destructive:(BOOL)destructive {
    __weak typeof(self) weakSelf = self;
    [self mcAdmin_confirmWithTitle:title message:message
                       actionTitle:@"実行" destructive:destructive handler:^{
        [weakSelf sendCommand:command];
    }];
}

- (void)addToWhitelist {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"ホワイトリストに追加"
                         message:@"追加するプレイヤー名を入力してください。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"プレイヤー名";
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.returnKeyType = UIReturnKeyDone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction
        actionWithTitle:@"追加" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
            PlayerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *name = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (![strongSelf isCommandSafeName:name]) {
                [strongSelf mcAdmin_showAlertWithTitle:@"入力エラー"
                                               message:@"プレイヤー名を入力してください"
                                                        "（空白は使えません）。"];
                return;
            }
            [strongSelf sendCommand:
                [NSString stringWithFormat:@"whitelist add %@", name]];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray<NSString *> *names = [self namesForSection:indexPath.section];
    if (!names.count) return;
    NSString *name = names[(NSUInteger)indexPath.row];
    if (![self isCommandSafeName:name]) {
        [self mcAdmin_showAlertWithTitle:@"操作できません"
                                 message:@"このプレイヤー名はコマンドで指定できません。"];
        return;
    }
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    __weak typeof(self) weakSelf = self;
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:name message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];

    void (^addCommand)(NSString *, NSString *, NSString *, BOOL) =
        ^(NSString *actionTitle, NSString *command, NSString *message, BOOL destructive) {
            [sheet addAction:[UIAlertAction
                actionWithTitle:actionTitle
                          style:destructive ? UIAlertActionStyleDestructive
                                            : UIAlertActionStyleDefault
                        handler:^(UIAlertAction *action) {
                    [weakSelf confirmCommand:command title:actionTitle
                                     message:message destructive:destructive];
                }]];
        };

    switch (indexPath.section) {
        case MCPlayerSectionOnline:
            addCommand(@"OPにする",
                       [NSString stringWithFormat:@"op %@", name],
                       [NSString stringWithFormat:@"%@ にOP権限を与えますか？", name], NO);
            addCommand(@"OPを外す",
                       [NSString stringWithFormat:@"deop %@", name],
                       [NSString stringWithFormat:@"%@ のOP権限を外しますか？", name], NO);
            addCommand(@"キック",
                       [NSString stringWithFormat:@"kick %@", name],
                       [NSString stringWithFormat:@"%@ をキックしますか？", name], YES);
            addCommand(@"BANする",
                       [NSString stringWithFormat:@"ban %@", name],
                       [NSString stringWithFormat:@"%@ をBANしますか？", name], YES);
            break;
        case MCPlayerSectionOP:
            addCommand(@"OPを外す",
                       [NSString stringWithFormat:@"deop %@", name],
                       [NSString stringWithFormat:@"%@ のOP権限を外しますか？", name], YES);
            break;
        case MCPlayerSectionWhitelist:
            addCommand(@"ホワイトリストから削除",
                       [NSString stringWithFormat:@"whitelist remove %@", name],
                       [NSString stringWithFormat:
                           @"%@ をホワイトリストから削除しますか？", name], YES);
            break;
        default: // banned
            addCommand(@"BAN解除",
                       [NSString stringWithFormat:@"pardon %@", name],
                       [NSString stringWithFormat:@"%@ のBANを解除しますか？", name], NO);
            break;
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self mcAdmin_presentActionSheet:sheet sourceView:cell];
}

@end

#pragma mark - BackupViewController

@interface BackupViewController ()
@property(nonatomic) NSArray<NSString *> *backups; // file names, newest first
@property(nonatomic) BOOL busy;
@end

@implementation BackupViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"バックアップ";
    [self mcAdmin_styleTable];
    self.backups = @[];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"新規バックアップ" style:UIBarButtonItemStylePlain
               target:self action:@selector(createBackup)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadBackups];
}

- (void)reloadBackups {
    NSString *dir = [MCBackupHelper backupsDir];
    NSArray<NSString *> *names =
        [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray<NSString *> *zips = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name.lowercaseString hasSuffix:@".zip"]) [zips addObject:name];
    }
    [zips sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSDate *dateA = [NSFileManager.defaultManager
            attributesOfItemAtPath:[dir stringByAppendingPathComponent:a]
                             error:nil][NSFileModificationDate];
        NSDate *dateB = [NSFileManager.defaultManager
            attributesOfItemAtPath:[dir stringByAppendingPathComponent:b]
                             error:nil][NSFileModificationDate];
        return [dateB compare:dateA ?: NSDate.distantPast];
    }];
    self.backups = [zips copy];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.backups.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"BackupCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:@"BackupCell"];
    }
    [self mcAdmin_styleCell:cell];
    if (!self.backups.count) {
        cell.textLabel.text = @"バックアップがありません";
        cell.textLabel.textColor = MCTextSecondaryColor();
        cell.detailTextLabel.text = @"「新規バックアップ」から作成できます";
        cell.imageView.image = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSString *name = self.backups[(NSUInteger)indexPath.row];
    NSString *path = [[MCBackupHelper backupsDir] stringByAppendingPathComponent:name];
    NSDictionary *attrs =
        [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"ja_JP"];
    formatter.dateFormat = @"yyyy/MM/dd HH:mm";
    NSDate *date = attrs[NSFileModificationDate];
    cell.textLabel.text = name;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ ・ %@",
        MCFormatBytes(MCAdminFileSize(path)),
        date ? [formatter stringFromDate:date] : @"日時不明"];
    cell.imageView.image = MCAdminSymbol(@"archivebox.fill", @"externaldrive.fill");
    cell.imageView.tintColor = MCAccentColor();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (NSString *)tableView:(UITableView *)tableView
    titleForFooterInSection:(NSInteger)section {
    return @"全ワールドと server.properties をzipに保存します。";
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)setBusy:(BOOL)busy {
    _busy = busy;
    self.navigationItem.rightBarButtonItem.enabled = !busy;
}

- (void)createBackup {
    if (self.busy) return;
    self.busy = YES;
    UIAlertController *progress = [self mcAdmin_showProgressWithTitle:@"バックアップ作成中…"];
    __weak typeof(self) weakSelf = self;
    [MCBackupHelper createBackupWithCompletion:^(BOOL ok, NSString *message) {
        BackupViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        [strongSelf reloadBackups];
        [strongSelf mcAdmin_dismissProgress:progress completion:^{
            [strongSelf mcAdmin_showAlertWithTitle:ok ? @"バックアップ完了"
                                                      : @"バックアップ失敗"
                                           message:message];
        }];
    }];
}

- (void)restoreBackup:(NSString *)name {
    BOOL running = ServerState.shared.jvmStarted;
    NSString *message = running
        ? [NSString stringWithFormat:
            @"サーバー稼働中です。%@ でワールドと server.properties を上書きすると"
             "破損する恐れがあります。先にサーバーを停止してください。"
             "それでも復元しますか？", name]
        : [NSString stringWithFormat:
            @"%@ でワールドと server.properties を上書き復元しますか？\n"
             "現在のワールドは上書きされます。サーバー停止中の実行をおすすめします。",
            name];
    __weak typeof(self) weakSelf = self;
    [self mcAdmin_confirmWithTitle:@"バックアップを復元" message:message
                       actionTitle:@"復元" destructive:YES handler:^{
        BackupViewController *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.busy) return;
        strongSelf.busy = YES;
        UIAlertController *progress =
            [strongSelf mcAdmin_showProgressWithTitle:@"復元中…"];
        NSString *zipPath =
            [[MCBackupHelper backupsDir] stringByAppendingPathComponent:name];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *error = nil;
            UZKArchive *archive = [[UZKArchive alloc] initWithPath:zipPath error:&error];
            BOOL ok = archive &&
                [archive extractFilesTo:MCServerDir() overwrite:YES error:&error];
            NSString *result = ok
                ? [NSString stringWithFormat:@"%@ を復元しました。"
                      "次回サーバー起動時に反映されます。", name]
                : [NSString stringWithFormat:@"復元に失敗しました: %@",
                   error.localizedDescription ?: @"不明なエラー"];
            dispatch_async(dispatch_get_main_queue(), ^{
                BackupViewController *innerSelf = weakSelf;
                if (!innerSelf) return;
                innerSelf.busy = NO;
                [innerSelf mcAdmin_dismissProgress:progress completion:^{
                    [innerSelf mcAdmin_showAlertWithTitle:ok ? @"復元完了" : @"復元失敗"
                                                  message:result];
                }];
            });
        });
    }];
}

- (void)deleteBackup:(NSString *)name {
    __weak typeof(self) weakSelf = self;
    [self mcAdmin_confirmWithTitle:@"バックアップを削除"
                           message:[NSString stringWithFormat:
                               @"%@ を削除しますか？この操作は取り消せません。", name]
                       actionTitle:@"削除" destructive:YES handler:^{
        BackupViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *path =
            [[MCBackupHelper backupsDir] stringByAppendingPathComponent:name];
        NSError *error = nil;
        if (![NSFileManager.defaultManager removeItemAtPath:path error:&error]) {
            [strongSelf mcAdmin_showAlertWithTitle:@"削除に失敗しました"
                                           message:error.localizedDescription];
        }
        [strongSelf reloadBackups];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.backups.count || self.busy) return;
    NSString *name = self.backups[(NSUInteger)indexPath.row];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    __weak typeof(self) weakSelf = self;

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:name message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"復元" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) { [weakSelf restoreBackup:name]; }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"共有" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
            BackupViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *path =
                [[MCBackupHelper backupsDir] stringByAppendingPathComponent:name];
            [strongSelf mcAdmin_shareItems:@[[NSURL fileURLWithPath:path]]
                                sourceView:cell];
        }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:@"削除" style:UIAlertActionStyleDestructive
                handler:^(UIAlertAction *action) { [weakSelf deleteBackup:name]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self mcAdmin_presentActionSheet:sheet sourceView:cell];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.backups.count) return nil;
    NSString *name = self.backups[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleDestructive
                            title:@"削除"
                          handler:^(UIContextualAction *action, UIView *sourceView,
                                    void (^completionHandler)(BOOL)) {
            completionHandler(NO); // keep the row until the confirm alert decides
            [weakSelf deleteBackup:name];
        }];
    delete.backgroundColor = MCDangerColor();
    return [UISwipeActionsConfiguration configurationWithActions:@[delete]];
}

@end

#pragma mark - NetworkViewController

typedef NS_ENUM(NSInteger, MCNetworkSection) {
    MCNetworkSectionAddress = 0,
    MCNetworkSectionPlayit,
    MCNetworkSectionStatus,
    MCNetworkSectionCount,
};

@interface NetworkViewController ()
@property(nonatomic) NSString *copiedValue; // briefly shown as コピーしました
@end

@implementation NetworkViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ネットワーク";
    [self mcAdmin_styleTable];
    [NSNotificationCenter.defaultCenter
        addObserver:self selector:@selector(stateChanged)
               name:MCServerStateChangedNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)stateChanged {
    [self.tableView reloadData];
}

- (BOOL)playitEnabled {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:@"mcserver.playit"]) return YES;
    return [defaults boolForKey:@"mcserver.playit"];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return MCNetworkSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case MCNetworkSectionAddress: return 3; // LAN / playit / claim
        case MCNetworkSectionPlayit:  return 1; // enable switch
        default:                      return 1; // status
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSArray<NSString *> *titles = @[@"アドレス", @"playit.gg", @"接続状態"];
    return titles[(NSUInteger)section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case MCNetworkSectionAddress:
            return @"アドレスをタップするとコピーできます。";
        case MCNetworkSectionPlayit:
            return @"変更は次回サーバー起動時に反映されます。";
        default:
            return nil;
    }
}

- (void)tableView:(UITableView *)tableView
    willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (NSString *)detailForValue:(NSString *)value fallback:(NSString *)fallback {
    if (!value.length) return fallback;
    return [value isEqualToString:self.copiedValue] ? @"コピーしました" : value;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"NetworkCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                      reuseIdentifier:@"NetworkCell"];
    }
    [self mcAdmin_styleCell:cell];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    ServerState *state = ServerState.shared;

    if (indexPath.section == MCNetworkSectionAddress) {
        UIImageView *copyIcon = [[UIImageView alloc]
            initWithImage:MCAdminSymbol(@"doc.on.doc", @"square.and.arrow.up")];
        copyIcon.tintColor = MCTextSecondaryColor();
        if (indexPath.row == 0) {
            NSString *lan = MCLANAddress();
            NSString *value = lan.length
                ? [NSString stringWithFormat:@"%@:25565", lan] : nil;
            cell.textLabel.text = @"LANアドレス";
            cell.detailTextLabel.text =
                [self detailForValue:value fallback:@"Wi-Fi未接続"];
            cell.imageView.image = MCAdminSymbol(@"wifi", @"network");
            cell.accessoryView = value.length ? copyIcon : nil;
            cell.selectionStyle = value.length
                ? UITableViewCellSelectionStyleDefault
                : UITableViewCellSelectionStyleNone;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"playit公開アドレス";
            cell.detailTextLabel.text =
                [self detailForValue:state.playitAddress fallback:@"未取得"];
            cell.imageView.image = MCAdminSymbol(@"globe", @"network");
            cell.accessoryView = state.playitAddress.length ? copyIcon : nil;
            cell.selectionStyle = state.playitAddress.length
                ? UITableViewCellSelectionStyleDefault
                : UITableViewCellSelectionStyleNone;
        } else {
            cell.textLabel.text = @"claimリンク";
            cell.detailTextLabel.text = state.claimURL.length
                ? state.claimURL : @"未取得";
            cell.imageView.image = MCAdminSymbol(@"link", @"safari");
            cell.accessoryType = state.claimURL.length
                ? UITableViewCellAccessoryDisclosureIndicator
                : UITableViewCellAccessoryNone;
            cell.selectionStyle = state.claimURL.length
                ? UITableViewCellSelectionStyleDefault
                : UITableViewCellSelectionStyleNone;
        }
        cell.imageView.tintColor = MCAccentColor();
    } else if (indexPath.section == MCNetworkSectionPlayit) {
        cell.textLabel.text = @"playit.gg公開";
        cell.detailTextLabel.text = [self playitEnabled] ? @"有効" : @"無効";
        cell.imageView.image = MCAdminSymbol(@"antenna.radiowaves.left.and.right",
                                             @"network");
        cell.imageView.tintColor = MCAccentColor();
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = [self playitEnabled];
        toggle.onTintColor = MCAccentColor();
        [toggle addTarget:self action:@selector(playitSwitchChanged:)
         forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"サーバー";
        if (state.serverReady) {
            cell.detailTextLabel.text = @"稼働中";
            cell.detailTextLabel.textColor = MCAccentColor();
        } else if (state.jvmStarted) {
            cell.detailTextLabel.text = @"起動中…";
            cell.detailTextLabel.textColor = MCWarningColor();
        } else {
            cell.detailTextLabel.text = @"停止中";
            cell.detailTextLabel.textColor = MCTextSecondaryColor();
        }
        cell.imageView.image = MCAdminSymbol(@"server.rack", @"cpu");
        cell.imageView.tintColor = state.serverReady ? MCAccentColor()
                                                     : MCTextSecondaryColor();
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)playitSwitchChanged:(UISwitch *)toggle {
    [NSUserDefaults.standardUserDefaults setBool:toggle.on forKey:@"mcserver.playit"];
    [self.tableView reloadData];
}

- (void)copyValue:(NSString *)value {
    if (!value.length) return;
    UIPasteboard.generalPasteboard.string = value;
    self.copiedValue = value;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NetworkViewController *strongSelf = weakSelf;
        if (!strongSelf || ![strongSelf.copiedValue isEqualToString:value]) return;
        strongSelf.copiedValue = nil;
        [strongSelf.tableView reloadData];
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != MCNetworkSectionAddress) return;
    ServerState *state = ServerState.shared;
    if (indexPath.row == 0) {
        NSString *lan = MCLANAddress();
        if (lan.length)
            [self copyValue:[NSString stringWithFormat:@"%@:25565", lan]];
    } else if (indexPath.row == 1) {
        [self copyValue:state.playitAddress];
    } else if (state.claimURL.length) {
        NSURL *url = [NSURL URLWithString:state.claimURL];
        if (url) {
            [UIApplication.sharedApplication openURL:url options:@{}
                                   completionHandler:nil];
        }
    }
}

@end

#pragma mark - PropertiesViewController

@interface PropertiesViewController ()
@property(nonatomic) NSMutableArray<NSString *> *lines;   // raw file lines
@property(nonatomic) NSArray<NSDictionary *> *entries;    // key/value/lineIndex
@end

@implementation PropertiesViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"サーバー設定";
    [self mcAdmin_styleTable];
    self.lines = [NSMutableArray array];
    self.entries = @[];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadProperties];
}

- (NSString *)propertiesPath {
    return [MCServerDir() stringByAppendingPathComponent:@"server.properties"];
}

- (NSArray<NSString *> *)defaultLines {
    return @[
        @"#Minecraft server properties",
        @"server-port=25565",
        @"max-players=20",
        @"motd=A Minecraft Server",
        @"online-mode=true",
        @"pvp=true",
        @"white-list=false",
        @"allow-flight=false",
        @"spawn-monsters=true",
        @"enable-command-block=false",
        @"hardcore=false",
        @"force-gamemode=false",
        @"gamemode=survival",
        @"difficulty=normal",
        @"view-distance=10",
        @"simulation-distance=10",
        @"spawn-protection=16",
        @"level-name=world",
    ];
}

- (void)loadProperties {
    NSString *path = [self propertiesPath];
    NSString *contents = [NSString stringWithContentsOfFile:path
                                                   encoding:NSUTF8StringEncoding
                                                      error:nil];
    if (!contents) {
        contents = [NSString stringWithContentsOfFile:path
                                             encoding:NSISOLatin1StringEncoding
                                                error:nil];
    }
    if (!contents) {
        // No file yet: create one with sensible defaults.
        self.lines = [[self defaultLines] mutableCopy];
        [self saveProperties];
    } else {
        NSArray<NSString *> *raw = [contents componentsSeparatedByString:@"\n"];
        self.lines = [NSMutableArray arrayWithCapacity:raw.count];
        for (NSString *line in raw) {
            [self.lines addObject:[line hasSuffix:@"\r"]
                ? [line substringToIndex:line.length - 1] : line];
        }
        // Drop the empty tail produced by a trailing newline.
        while (self.lines.count && !self.lines.lastObject.length)
            [self.lines removeLastObject];
    }
    [self rebuildEntries];
    [self.tableView reloadData];
}

- (void)rebuildEntries {
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.lines.count; i++) {
        NSString *trimmed = [self.lines[i] stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet];
        if (!trimmed.length || [trimmed hasPrefix:@"#"] || [trimmed hasPrefix:@"!"])
            continue;
        NSRange equals = [trimmed rangeOfString:@"="];
        if (equals.location == NSNotFound) continue;
        NSString *key = [[trimmed substringToIndex:equals.location]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *value = [[trimmed substringFromIndex:equals.location + 1]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!key.length) continue;
        [entries addObject:@{@"key": key, @"value": value, @"lineIndex": @(i)}];
    }
    self.entries = [entries copy];
}

- (BOOL)saveProperties {
    NSString *contents = [[self.lines componentsJoinedByString:@"\n"]
        stringByAppendingString:@"\n"];
    NSError *error = nil;
    BOOL ok = [contents writeToFile:[self propertiesPath] atomically:YES
                           encoding:NSUTF8StringEncoding error:&error];
    if (!ok) {
        [self mcAdmin_showAlertWithTitle:@"保存に失敗しました"
                                 message:error.localizedDescription];
    }
    return ok;
}

// Set key=value, preserving comments/order; appends when the key is new.
- (void)setValue:(NSString *)value forKey:(NSString *)key {
    for (NSDictionary *entry in self.entries) {
        if ([entry[@"key"] isEqualToString:key]) {
            NSUInteger index = [entry[@"lineIndex"] unsignedIntegerValue];
            self.lines[index] = [NSString stringWithFormat:@"%@=%@", key, value];
            [self rebuildEntries];
            if ([self saveProperties]) [self.tableView reloadData];
            else [self loadProperties];
            return;
        }
    }
    [self.lines addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    [self rebuildEntries];
    if ([self saveProperties]) [self.tableView reloadData];
    else [self loadProperties];
}

- (NSSet<NSString *> *)booleanKeys {
    return [NSSet setWithArray:@[@"online-mode", @"pvp", @"white-list",
                                 @"allow-flight", @"spawn-monsters",
                                 @"enable-command-block", @"hardcore",
                                 @"force-gamemode"]];
}

- (NSSet<NSString *> *)numericKeys {
    return [NSSet setWithArray:@[@"server-port", @"max-players", @"view-distance",
                                 @"simulation-distance", @"spawn-protection"]];
}

- (NSDictionary<NSString *, NSArray<NSString *> *> *)choiceKeys {
    return @{@"difficulty": @[@"peaceful", @"easy", @"normal", @"hard"],
             @"gamemode": @[@"survival", @"creative", @"adventure", @"spectator"]};
}

#pragma mark UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.entries.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PropertyCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                      reuseIdentifier:@"PropertyCell"];
    }
    [self mcAdmin_styleCell:cell];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    if (!self.entries.count) {
        cell.textLabel.text = @"設定項目がありません";
        cell.textLabel.textColor = MCTextSecondaryColor();
        cell.detailTextLabel.text = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    NSString *key = entry[@"key"];
    NSString *value = entry[@"value"];
    cell.textLabel.text = key;
    cell.textLabel.font = [UIFont monospacedSystemFontOfSize:14
                                                      weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = MCTextSecondaryColor();
    if ([[self booleanKeys] containsObject:key]) {
        cell.detailTextLabel.text = nil;
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = [value.lowercaseString isEqualToString:@"true"];
        toggle.onTintColor = MCAccentColor();
        toggle.tag = indexPath.row;
        [toggle addTarget:self action:@selector(booleanSwitchChanged:)
         forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.detailTextLabel.text = value.length ? value : @"（空）";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

- (NSString *)tableView:(UITableView *)tableView
    titleForFooterInSection:(NSInteger)section {
    return @"server.properties を編集しています。変更は次回サーバー起動時に反映されます。";
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    MCAdminStyleHeaderFooter(view);
}

- (void)booleanSwitchChanged:(UISwitch *)toggle {
    if (toggle.tag < 0 || (NSUInteger)toggle.tag >= self.entries.count) return;
    NSString *key = self.entries[(NSUInteger)toggle.tag][@"key"];
    [self setValue:toggle.on ? @"true" : @"false" forKey:key];
}

- (BOOL)isValidValue:(NSString *)value forKey:(NSString *)key {
    if (![[self numericKeys] containsObject:key]) return YES;
    if (!value.length) return NO;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    NSInteger number = 0;
    if (![scanner scanInteger:&number] || !scanner.isAtEnd) return NO;
    if ([key isEqualToString:@"server-port"]) return number >= 1 && number <= 65535;
    return number >= 0;
}

- (void)editEntry:(NSDictionary *)entry {
    NSString *key = entry[@"key"];
    NSString *value = entry[@"value"];
    BOOL numeric = [[self numericKeys] containsObject:key];
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:key
                         message:numeric ? @"数値を入力してください。" : nil
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = value;
        textField.placeholder = key;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        if (numeric) textField.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction
        actionWithTitle:@"保存" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *action) {
            PropertiesViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *newValue = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
            if (![strongSelf isValidValue:newValue forKey:key]) {
                [strongSelf mcAdmin_showAlertWithTitle:@"入力エラー"
                    message:[key isEqualToString:@"server-port"]
                        ? @"ポート番号は1〜65535の数値で入力してください。"
                        : @"0以上の数値で入力してください。"];
                return;
            }
            [strongSelf setValue:newValue forKey:key];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chooseValueForEntry:(NSDictionary *)entry
                    choices:(NSArray<NSString *> *)choices
                 sourceView:(UIView *)sourceView {
    NSString *key = entry[@"key"];
    NSString *current = entry[@"value"];
    __weak typeof(self) weakSelf = self;
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:key message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *choice in choices) {
        NSString *title = [choice isEqualToString:current]
            ? [NSString stringWithFormat:@"%@ ✓", choice] : choice;
        [sheet addAction:[UIAlertAction
            actionWithTitle:title style:UIAlertActionStyleDefault
                    handler:^(UIAlertAction *action) {
                [weakSelf setValue:choice forKey:key];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self mcAdmin_presentActionSheet:sheet sourceView:sourceView];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.entries.count) return;
    NSDictionary *entry = self.entries[(NSUInteger)indexPath.row];
    if ([[self booleanKeys] containsObject:entry[@"key"]]) return; // switch handles it
    NSArray<NSString *> *choices = [self choiceKeys][entry[@"key"]];
    if (choices) {
        [self chooseValueForEntry:entry choices:choices
                       sourceView:[tableView cellForRowAtIndexPath:indexPath]];
    } else {
        [self editEntry:entry];
    }
}

@end
