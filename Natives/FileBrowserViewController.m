// File browser for the server directory: view/edit text, share, rename, delete.
// GPL-3.0; see LICENSE in the repository root.
#import "FileBrowserViewController.h"
#import "ServerTheme.h"
#import "ServerState.h"
#import "ServerManager.h"

static NSString *const kCellID = @"MCFileCell";
static const long long kMaxEditableBytes = 8LL * 1024 * 1024;

#pragma mark - Entry model

@interface MCFileEntry : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *path;
@property(nonatomic) BOOL isDirectory;
@property(nonatomic) long long size;
@property(nonatomic, copy) NSDate *modifiedDate;
@property(nonatomic) NSUInteger itemCount;
@end

@implementation MCFileEntry
@end

#pragma mark - Text editor

@interface MCTextEditorViewController : UIViewController <UITextViewDelegate>
- (instancetype)initWithPath:(NSString *)path;
@end

@interface MCTextEditorViewController ()
@property(nonatomic, copy) NSString *path;
@property(nonatomic) UITextView *textView;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic, copy) NSString *savedText;
@property(nonatomic) BOOL dirty;
@end

@implementation MCTextEditorViewController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _path = [path copy];
        self.title = path.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MCBackgroundColor();

    self.textView = [[UITextView alloc] init];
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    self.textView.backgroundColor = MCBackgroundColor();
    self.textView.textColor = MCTextPrimaryColor();
    self.textView.tintColor = MCAccentColor();
    self.textView.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.textView.keyboardAppearance = UIKeyboardAppearanceDark;
    self.textView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.textView.smartQuotesType = UITextSmartQuotesTypeNo;
    self.textView.smartDashesType = UITextSmartDashesTypeNo;
    self.textView.delegate = self;
    self.textView.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    [self.view addSubview:self.textView];

    self.statusLabel = MCMakeLabel(@"変更は自動保存されます", 12, UIFontWeightRegular,
        MCTextSecondaryColor());
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.statusLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.statusLabel.topAnchor constant:-4],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [self.statusLabel.heightAnchor constraintEqualToConstant:20]
    ]];

    UIBarButtonItem *save = [[UIBarButtonItem alloc] initWithTitle:@"保存"
        style:UIBarButtonItemStyleDone target:self action:@selector(saveTapped)];
    save.tintColor = MCAccentColor();
    save.enabled = NO;
    self.navigationItem.rightBarButtonItem = save;

    NSError *error = nil;
    NSString *text = [NSString stringWithContentsOfFile:self.path
        encoding:NSUTF8StringEncoding error:&error];
    if (!text) {
        // Fall back so legacy-encoded configs are still viewable; saving
        // writes UTF-8, which Paper/Java config parsers accept.
        text = [NSString stringWithContentsOfFile:self.path
            encoding:NSISOLatin1StringEncoding error:&error];
    }
    if (!text) {
        self.textView.text = @"";
        self.textView.editable = NO;
        self.statusLabel.text = [NSString stringWithFormat:@"読み込めませんでした: %@",
            error.localizedDescription ?: @"不明なエラー"];
        self.statusLabel.textColor = MCDangerColor();
    } else {
        self.textView.text = text;
    }
    self.savedText = self.textView.text ?: @"";
    self.dirty = NO;

    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(saveIfDirty)
        name:UIApplicationWillResignActiveNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setDirty:(BOOL)dirty {
    _dirty = dirty;
    self.navigationItem.rightBarButtonItem.enabled = dirty;
    self.title = dirty
        ? [NSString stringWithFormat:@"%@ •", self.path.lastPathComponent]
        : self.path.lastPathComponent;
}

- (void)textViewDidChange:(UITextView *)textView {
    self.dirty = ![textView.text isEqualToString:self.savedText];
    if (self.dirty) self.statusLabel.text = @"未保存の変更があります（戻ると自動保存）";
}

- (void)saveTapped {
    if ([self saveIfDirty]) {
        self.statusLabel.text = @"保存しました";
        self.statusLabel.textColor = MCAccentColor();
    }
}

// Returns YES when there is nothing unsaved left.
- (BOOL)saveIfDirty {
    if (!self.dirty) return YES;
    NSError *error = nil;
    NSString *text = self.textView.text ?: @"";
    if (![text writeToFile:self.path atomically:YES
            encoding:NSUTF8StringEncoding error:&error]) {
        self.statusLabel.text = [NSString stringWithFormat:@"保存失敗: %@",
            error.localizedDescription ?: @"不明なエラー"];
        self.statusLabel.textColor = MCDangerColor();
        return NO;
    }
    self.savedText = text;
    self.dirty = NO;
    return YES;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // Auto-save on the way out so a config edit is never lost by tapping
    // Back; the explicit 保存 button covers saving without leaving.
    if (self.isMovingFromParentViewController || self.isBeingDismissed) {
        [self saveIfDirty];
    }
}

@end

#pragma mark - File browser

@interface FileBrowserViewController ()
@property(nonatomic, copy) NSString *path;
@property(nonatomic, copy) NSArray<MCFileEntry *> *entries;
@property(nonatomic) NSDateFormatter *dateFormatter;
@end

@implementation FileBrowserViewController

- (instancetype)initWithPath:(NSString *)path title:(NSString *)title {
    UITableViewStyle style = UITableViewStyleGrouped;
    if (@available(iOS 13.0, *)) style = UITableViewStyleInsetGrouped;
    if ((self = [super initWithStyle:style])) {
        _path = [path copy];
        self.title = title.length ? title : path.lastPathComponent;
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"ファイル"
            image:[UIImage systemImageNamed:@"folder"] tag:0];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MCBackgroundColor();
    self.tableView.backgroundColor = MCBackgroundColor();
    self.tableView.separatorColor = MCCardBorderColor();

    self.dateFormatter = [[NSDateFormatter alloc] init];
    self.dateFormatter.locale = NSLocale.currentLocale;
    self.dateFormatter.dateStyle = NSDateFormatterMediumStyle;
    self.dateFormatter.timeStyle = NSDateFormatterShortStyle;

    UIBarButtonItem *add = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
        target:self action:@selector(addTapped:)];
    add.tintColor = MCAccentColor();
    self.navigationItem.rightBarButtonItem = add;

    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = MCAccentColor();
    [refresh addTarget:self action:@selector(refreshPulled)
        forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(longPressed:)];
    longPress.minimumPressDuration = 0.5;
    [self.tableView addGestureRecognizer:longPress];

    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(activeServerChanged)
            name:MCActiveServerChangedNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// YES when path is the active server directory or inside it.
- (BOOL)pathIsInActiveServerDir:(NSString *)path {
    NSString *dir = MCServerDir().stringByStandardizingPath;
    NSString *standardized = path.stringByStandardizingPath;
    return [standardized isEqualToString:dir] ||
        [standardized hasPrefix:[dir stringByAppendingString:@"/"]];
}

// After a server switch, never keep browsing the previous server:
// the root resets to the new active directory (popping any pushed
// subfolder browsers), a subfolder browser pops back to the root.
- (void)resetToActiveServerDirIfNeeded {
    if ([self pathIsInActiveServerDir:self.path]) return;
    if (self.isServerRoot) {
        self.path = MCServerDir();
        self.title = @"ファイル";
        [self.navigationController popToRootViewControllerAnimated:NO];
        if (self.isViewLoaded) [self reload];
    } else if (self.navigationController.viewControllers.firstObject != self) {
        [self.navigationController popToRootViewControllerAnimated:NO];
    }
}

- (void)activeServerChanged {
    [self resetToActiveServerDirIfNeeded];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self resetToActiveServerDirIfNeeded];
    [self reload];
}

#pragma mark Loading

- (void)refreshPulled {
    [self reload];
    [self.refreshControl endRefreshing];
}

- (void)reload {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:self.path error:&error];
    NSMutableArray<MCFileEntry *> *entries = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *full = [self.path stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:full error:nil];
        MCFileEntry *entry = [[MCFileEntry alloc] init];
        entry.name = name;
        entry.path = full;
        entry.isDirectory = [attrs[NSFileType] isEqualToString:NSFileTypeDirectory];
        entry.size = [attrs[NSFileSize] longLongValue];
        entry.modifiedDate = attrs[NSFileModificationDate];
        if (entry.isDirectory) {
            entry.itemCount = [fm contentsOfDirectoryAtPath:full error:nil].count;
        }
        [entries addObject:entry];
    }
    [entries sortUsingComparator:^NSComparisonResult(MCFileEntry *a, MCFileEntry *b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
    self.entries = entries;

    if (entries.count == 0) {
        UILabel *empty = MCMakeLabel(
            error ? @"フォルダを開けませんでした" : @"ファイルがありません",
            15, UIFontWeightRegular, MCTextSecondaryColor());
        empty.textAlignment = NSTextAlignmentCenter;
        empty.numberOfLines = 0;
        self.tableView.backgroundView = empty;
    } else {
        self.tableView.backgroundView = nil;
    }
    [self.tableView reloadData];
}

#pragma mark Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.entries.count;
}

- (NSString *)symbolNameForEntry:(MCFileEntry *)entry {
    if (entry.isDirectory) return @"folder.fill";
    NSString *ext = entry.name.pathExtension.lowercaseString;
    if ([@[@"jar", @"zip", @"gz", @"tar", @"7z", @"rar"] containsObject:ext]) return @"archivebox";
    if ([@[@"png", @"jpg", @"jpeg", @"gif", @"webp", @"bmp", @"heic"] containsObject:ext]) return @"photo";
    if ([self isTextLikeName:entry.name]) return @"doc.text";
    return @"doc";
}

- (NSString *)subtitleForEntry:(MCFileEntry *)entry {
    if (entry.isDirectory) {
        return [NSString stringWithFormat:@"フォルダ • %lu項目",
            (unsigned long)entry.itemCount];
    }
    NSString *date = entry.modifiedDate
        ? [self.dateFormatter stringFromDate:entry.modifiedDate] : @"";
    return [NSString stringWithFormat:@"%@ • %@", MCFormatBytes(entry.size), date];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
    cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
            reuseIdentifier:kCellID];
    }
    MCFileEntry *entry = self.entries[(NSUInteger)indexPath.row];
    cell.backgroundColor = MCCardColor();
    cell.textLabel.text = entry.name;
    cell.textLabel.textColor = MCTextPrimaryColor();
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.detailTextLabel.text = [self subtitleForEntry:entry];
    cell.detailTextLabel.textColor = MCTextSecondaryColor();
    cell.imageView.image = [UIImage systemImageNamed:[self symbolNameForEntry:entry]];
    cell.imageView.tintColor = entry.isDirectory ? MCAccentColor() : MCTextSecondaryColor();

    UIButton *ellipsis = [UIButton buttonWithType:UIButtonTypeSystem];
    [ellipsis setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
    ellipsis.tintColor = MCTextSecondaryColor();
    ellipsis.frame = CGRectMake(0, 0, 36, 36);
    [ellipsis addTarget:self action:@selector(accessoryTapped:)
        forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = ellipsis;
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

- (BOOL)isTextLikeName:(NSString *)name {
    NSString *ext = name.pathExtension.lowercaseString;
    if (ext.length == 0) return YES;
    return [@[@"txt", @"properties", @"json", @"yml", @"yaml", @"log", @"md",
              @"cfg", @"toml", @"ini", @"conf", @"xml", @"sh"] containsObject:ext];
}

- (BOOL)entryIsEditableText:(MCFileEntry *)entry {
    if (entry.isDirectory || ![self isTextLikeName:entry.name]) return NO;
    if (entry.name.pathExtension.length == 0 && entry.size >= 1024 * 1024) return NO;
    if (entry.size > kMaxEditableBytes) return NO;
    // Sniff for NUL bytes so a binary file with a text-ish name (or no
    // extension) is shared/deleted instead of mangled in the editor.
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:entry.path];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:8192];
    [fh closeFile];
    const unsigned char *bytes = head.bytes;
    for (NSUInteger i = 0; i < head.length; i++) {
        if (bytes[i] == 0) return NO;
    }
    return YES;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    MCFileEntry *entry = self.entries[(NSUInteger)indexPath.row];
    if (entry.isDirectory) {
        FileBrowserViewController *vc = [[FileBrowserViewController alloc]
            initWithPath:entry.path title:entry.name];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([self entryIsEditableText:entry]) {
        MCTextEditorViewController *vc = [[MCTextEditorViewController alloc]
            initWithPath:entry.path];
        [self.navigationController pushViewController:vc animated:YES];
    } else {
        UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
        [self showActionsForEntry:entry sourceView:cell ?: tableView
            includeRename:YES];
    }
}

#pragma mark Actions

- (void)accessoryTapped:(UIButton *)sender {
    CGPoint point = [sender convertPoint:CGPointZero toView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath) return;
    [self showActionsForEntry:self.entries[(NSUInteger)indexPath.row]
        sourceView:sender includeRename:YES];
}

- (void)longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:
        [gesture locationInView:self.tableView]];
    if (!indexPath) return;
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
    [self showActionsForEntry:self.entries[(NSUInteger)indexPath.row]
        sourceView:cell ?: self.tableView includeRename:YES];
}

- (void)showActionsForEntry:(MCFileEntry *)entry sourceView:(UIView *)sourceView
    includeRename:(BOOL)includeRename {
    NSString *message = [self subtitleForEntry:entry];
    if (!entry.isDirectory && [self isTextLikeName:entry.name] &&
        entry.size > kMaxEditableBytes) {
        message = [message stringByAppendingString:
            @"\n大きすぎるためアプリ内では編集できません"];
    }
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:entry.name message:message
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"共有"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf shareEntry:entry sourceView:sourceView];
        }]];
    if (includeRename) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"名前変更"
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [weakSelf renameEntry:entry];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"削除"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [weakSelf confirmDeleteEntry:entry];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sourceView;
    sheet.popoverPresentationController.sourceRect = sourceView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)shareEntry:(MCFileEntry *)entry sourceView:(UIView *)sourceView {
    NSURL *url = [NSURL fileURLWithPath:entry.path];
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView = sourceView;
    share.popoverPresentationController.sourceRect = sourceView.bounds;
    [self presentViewController:share animated:YES completion:nil];
}

- (BOOL)isProtectedPath:(NSString *)path {
    // Never delete/rename the server root itself; only its contents are
    // listed, so this is a belt-and-braces guard.
    return [path.stringByStandardizingPath
        isEqualToString:MCServerDir().stringByStandardizingPath];
}

- (void)renameEntry:(MCFileEntry *)entry {
    if ([self isProtectedPath:entry.path]) return;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"名前変更" message:entry.name
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = entry.name;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"変更"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *newName = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            [weakSelf performRenameEntry:entry toName:newName];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performRenameEntry:(MCFileEntry *)entry toName:(NSString *)newName {
    if (!newName.length || [newName isEqualToString:entry.name]) return;
    if ([newName containsString:@"/"] || [newName isEqualToString:@"."] ||
        [newName isEqualToString:@".."]) {
        [self showError:@"その名前は使えません"];
        return;
    }
    NSString *dest = [self.path stringByAppendingPathComponent:newName];
    if ([NSFileManager.defaultManager fileExistsAtPath:dest]) {
        [self showError:@"同名のファイル／フォルダが既にあります"];
        return;
    }
    NSError *error = nil;
    if (![NSFileManager.defaultManager moveItemAtPath:entry.path
            toPath:dest error:&error]) {
        [self showError:[NSString stringWithFormat:@"名前変更に失敗しました: %@",
            error.localizedDescription ?: @"不明なエラー"]];
        return;
    }
    [self reload];
}

- (void)confirmDeleteEntry:(MCFileEntry *)entry {
    if ([self isProtectedPath:entry.path]) {
        [self showError:@"サーバーフォルダ自体は削除できません"];
        return;
    }
    NSMutableString *message = [NSMutableString string];
    if (entry.isDirectory) {
        [message appendFormat:@"フォルダ「%@」と中身（%lu項目）すべてを削除します。"
            "元に戻せません。", entry.name, (unsigned long)entry.itemCount];
    } else {
        [message appendFormat:@"「%@」（%@）を削除します。元に戻せません。",
            entry.name, MCFormatBytes(entry.size)];
    }
    if (ServerState.shared.jvmStarted) {
        [message appendString:@"\nサーバー稼働中です。削除すると動作に影響する場合があります。"];
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"削除しますか？" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"削除"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [weakSelf performDeleteEntry:entry];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performDeleteEntry:(MCFileEntry *)entry {
    NSError *error = nil;
    if (![NSFileManager.defaultManager removeItemAtPath:entry.path error:&error]) {
        [self showError:[NSString stringWithFormat:@"削除に失敗しました: %@",
            error.localizedDescription ?: @"不明なエラー"]];
    }
    [self reload];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    MCFileEntry *entry = self.entries[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleDestructive title:@"削除"
        handler:^(UIContextualAction *action, UIView *sourceView,
                  void (^completion)(BOOL)) {
            completion(NO); // keep the row until the confirm alert decides
            [weakSelf confirmDeleteEntry:entry];
        }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    delete.backgroundColor = MCDangerColor();
    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration
        configurationWithActions:@[delete]];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

#pragma mark Create

- (void)addTapped:(UIBarButtonItem *)sender {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:@"新規作成" message:nil
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"新規フォルダ"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf promptCreateIsDirectory:YES];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"新規ファイル"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf promptCreateIsDirectory:NO];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)promptCreateIsDirectory:(BOOL)isDirectory {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:isDirectory ? @"新規フォルダ" : @"新規ファイル"
        message:isDirectory ? nil : @"例: memo.txt（作成後すぐ編集できます）"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = isDirectory ? @"フォルダ名" : @"ファイル名";
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"作成"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *name = [alert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            [weakSelf performCreateName:name isDirectory:isDirectory];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performCreateName:(NSString *)name isDirectory:(BOOL)isDirectory {
    if (!name.length) return;
    if ([name containsString:@"/"] || [name isEqualToString:@"."] ||
        [name isEqualToString:@".."]) {
        [self showError:@"その名前は使えません"];
        return;
    }
    NSString *dest = [self.path stringByAppendingPathComponent:name];
    if ([NSFileManager.defaultManager fileExistsAtPath:dest]) {
        [self showError:@"同名のファイル／フォルダが既にあります"];
        return;
    }
    NSError *error = nil;
    BOOL ok = isDirectory
        ? [NSFileManager.defaultManager createDirectoryAtPath:dest
              withIntermediateDirectories:NO attributes:nil error:&error]
        : [NSFileManager.defaultManager createFileAtPath:dest contents:nil attributes:nil];
    if (!ok) {
        [self showError:[NSString stringWithFormat:@"作成に失敗しました: %@",
            error.localizedDescription ?: @"不明なエラー"]];
        return;
    }
    [self reload];
    if (!isDirectory && [self isTextLikeName:name]) {
        MCTextEditorViewController *vc = [[MCTextEditorViewController alloc]
            initWithPath:dest];
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (void)showError:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"エラー" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
