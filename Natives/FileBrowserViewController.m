// File browser for the server directory: navigate (incl. plugins/), edit
// text configs, create/rename/duplicate/delete, import/export/share.
// Critical files are protected while the server runs. (v1.7, build retry 8, 2026-12-24)
// GPL-3.0; see LICENSE in the repository root.
#import "FileBrowserViewController.h"
#import "ServerTheme.h"
#import "ServerState.h"
#import "ServerManager.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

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


#pragma mark - true/false toggle list

@interface MCBoolToggleViewController : UITableViewController
@property(nonatomic, copy) NSArray<NSDictionary *> *entries; // key/value/line
@property(nonatomic, copy) void (^onToggle)(NSUInteger line, BOOL value);
@end

@implementation MCBoolToggleViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"true / false";
    self.view.backgroundColor = MCBackgroundColor();
    self.tableView.backgroundColor = MCBackgroundColor();
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"閉じる" style:UIBarButtonItemStyleDone
        target:self action:@selector(close)];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.entries.count, 1);
}
- (UITableViewCell *)tableView:(UITableView *)tableView
    cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"bool"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
            reuseIdentifier:@"bool"];
        cell.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        cell.textLabel.textColor = UIColor.whiteColor;
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (!self.entries.count) {
        cell.textLabel.text = @"true/false の設定がありません";
        cell.detailTextLabel.text = @"key: true のような行が対象です";
        cell.accessoryView = nil;
        return cell;
    }
    NSDictionary *e = self.entries[indexPath.row];
    cell.textLabel.text = e[@"key"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu行目",
        (unsigned long)[e[@"line"] unsignedIntegerValue] + 1];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = [e[@"value"] boolValue];
    sw.onTintColor = MCAccentColor();
    sw.tag = indexPath.row;
    [sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}
- (void)switched:(UISwitch *)sw {
    NSDictionary *e = self.entries[sw.tag];
    if (self.onToggle) self.onToggle([e[@"line"] unsignedIntegerValue], sw.on);
}
@end

#pragma mark - Text editor

@interface MCTextEditorViewController : UIViewController <UITextViewDelegate>
- (instancetype)initWithPath:(NSString *)path;
@end

@interface MCTextEditorViewController ()
@property(nonatomic, copy) NSString *path;
@property(nonatomic) BOOL saveConfirmed;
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
    UIBarButtonItem *share = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAction
        target:self action:@selector(shareTapped:)];
    share.tintColor = MCAccentColor();
    UIBarButtonItem *find = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]
        style:UIBarButtonItemStylePlain target:self action:@selector(findTapped)];
    find.tintColor = MCAccentColor();
    UIBarButtonItem *boolToggle = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"switch.2"]
        style:UIBarButtonItemStylePlain target:self action:@selector(boolToggleTapped)];
    boolToggle.tintColor = MCAccentColor();
    boolToggle.accessibilityLabel = @"true/false切り替え";
    self.navigationItem.rightBarButtonItems = @[save, boolToggle, share, find];

    UIToolbar *kbBar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 0, 44)];
    kbBar.barStyle = UIBarStyleBlack;
    kbBar.tintColor = MCAccentColor();
    kbBar.items = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
            target:nil action:nil],
        [[UIBarButtonItem alloc] initWithImage:
            [UIImage systemImageNamed:@"keyboard.chevron.compact.down"]
            style:UIBarButtonItemStylePlain target:self.textView
            action:@selector(resignFirstResponder)]];
    [kbBar sizeToFit];
    self.textView.inputAccessoryView = kbBar;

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
    if (ServerState.shared.jvmStarted) {
        self.statusLabel.text = @"サーバー稼働中：保存しても反映は再起動後／上書きされる場合があります";
        self.statusLabel.textColor = [UIColor systemOrangeColor];
    }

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

- (void)shareTapped:(UIBarButtonItem *)sender {
    if (self.dirty && ![self saveIfDirty]) return;
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:self.path]]
        applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:share animated:YES completion:nil];
}

- (void)findTapped {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"検索" message:nil
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"検索する文字列";
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"検索"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf findNext:alert.textFields.firstObject.text];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)findNext:(NSString *)query {
    if (!query.length) return;
    NSString *text = self.textView.text ?: @"";
    NSUInteger start = NSMaxRange(self.textView.selectedRange);
    if (start > text.length) start = 0;
    NSRange found = [text rangeOfString:query options:NSCaseInsensitiveSearch
        range:NSMakeRange(start, text.length - start)];
    if (found.location == NSNotFound && start > 0) {
        found = [text rangeOfString:query options:NSCaseInsensitiveSearch
            range:NSMakeRange(0, start)];
    }
    if (found.location == NSNotFound) {
        self.statusLabel.text = [NSString stringWithFormat:@"「%@」は見つかりませんでした", query];
        self.statusLabel.textColor = MCDangerColor();
        return;
    }
    self.textView.selectedRange = found;
    [self.textView scrollRangeToVisible:found];
    [self.textView becomeFirstResponder];
    self.statusLabel.text = [NSString stringWithFormat:@"「%@」が見つかりました（もう一度検索で次へ）", query];
    self.statusLabel.textColor = MCAccentColor();
}

- (void)saveTapped {
    if (ServerState.shared.jvmStarted && !self.saveConfirmed) {
        UIAlertController *alert = [UIAlertController
            alertControllerWithTitle:@"サーバー稼働中です"
            message:@"この設定は再起動後に反映されます。サーバーが上書きする場合もあります。保存しますか？"
            preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
            style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"保存"
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                weakSelf.saveConfirmed = YES;
                [weakSelf saveTapped];
            }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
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


- (void)boolToggleTapped {
    NSArray<NSString *> *lines = [self.textView.text componentsSeparatedByString:@"\n"];
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"^\\s*-?\\s*([^#:=\\s][^#:=]*?)\\s*[:=]\\s*(true|false)\\s*(#.*)?$"
        options:NSRegularExpressionCaseInsensitive error:nil];
    [lines enumerateObjectsUsingBlock:^(NSString *line, NSUInteger idx, BOOL *stop) {
        NSTextCheckingResult *m = [re firstMatchInString:line options:0
            range:NSMakeRange(0, line.length)];
        if (!m) return;
        NSString *key = [[line substringWithRange:[m rangeAtIndex:1]]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        BOOL value = [[line substringWithRange:[m rangeAtIndex:2]]
            caseInsensitiveCompare:@"true"] == NSOrderedSame;
        [entries addObject:@{@"key": key, @"value": @(value), @"line": @(idx)}];
    }];
    MCBoolToggleViewController *vc = [[MCBoolToggleViewController alloc]
        initWithStyle:UITableViewStylePlain];
    vc.entries = entries;
    __weak typeof(self) weakSelf = self;
    vc.onToggle = ^(NSUInteger lineIdx, BOOL value) {
        [weakSelf setBoolValue:value atLine:lineIdx];
    };
    UINavigationController *nav = [[UINavigationController alloc]
        initWithRootViewController:vc];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)setBoolValue:(BOOL)value atLine:(NSUInteger)lineIdx {
    NSMutableArray<NSString *> *lines =
        [[self.textView.text componentsSeparatedByString:@"\n"] mutableCopy];
    if (lineIdx >= lines.count) return;
    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"(true|false)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    NSString *line = lines[lineIdx];
    NSTextCheckingResult *m = [re firstMatchInString:line options:0
        range:NSMakeRange(0, line.length)];
    if (!m) return;
    NSString *old = [line substringWithRange:m.range];
    NSString *replacement = value ? @"true" : @"false";
    if ([old isEqualToString:old.uppercaseString]) replacement = replacement.uppercaseString;
    else if ([old isEqualToString:old.capitalizedString])
        replacement = replacement.capitalizedString;
    lines[lineIdx] = [line stringByReplacingCharactersInRange:m.range
        withString:replacement];
    NSRange selected = self.textView.selectedRange;
    self.textView.text = [lines componentsJoinedByString:@"\n"];
    if (NSMaxRange(selected) <= self.textView.text.length)
        self.textView.selectedRange = selected;
    [self textViewDidChange:self.textView];
    self.statusLabel.text = [NSString stringWithFormat:@"%lu行目を %@ にしました（自動保存対象）",
        (unsigned long)lineIdx + 1, replacement];
    self.statusLabel.textColor = MCAccentColor();
}

@end

#pragma mark - File browser

@interface FileBrowserViewController () <UIDocumentPickerDelegate, UISearchResultsUpdating>
@property(nonatomic, copy) NSString *path;
@property(nonatomic, copy) NSArray<MCFileEntry *> *entries;
@property(nonatomic, copy) NSString *searchQuery;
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

    UISearchController *search = [[UISearchController alloc]
        initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"このフォルダ内を検索";
    search.searchBar.keyboardAppearance = UIKeyboardAppearanceDark;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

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

- (NSArray<MCFileEntry *> *)displayedEntries {
    if (!self.searchQuery.length) return self.entries ?: @[];
    NSMutableArray<MCFileEntry *> *out = [NSMutableArray array];
    for (MCFileEntry *entry in self.entries) {
        if ([entry.name rangeOfString:self.searchQuery
                options:NSCaseInsensitiveSearch].location != NSNotFound) {
            [out addObject:entry];
        }
    }
    return out;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchQuery = searchController.searchBar.text;
    [self.tableView reloadData];
}

- (NSString *)relativePath {
    NSString *dir = MCServerDir().stringByStandardizingPath;
    NSString *path = self.path.stringByStandardizingPath;
    if ([path isEqualToString:dir]) return @"サーバールート";
    if ([path hasPrefix:[dir stringByAppendingString:@"/"]]) {
        return [path substringFromIndex:dir.length + 1];
    }
    return self.path.lastPathComponent;
}

// Files whose loss/corruption breaks the server or world. While the
// JVM runs they cannot be renamed/deleted from here at all; when
// stopped, deletion still carries an extra warning.
- (BOOL)isCriticalEntry:(MCFileEntry *)entry {
    NSString *rel = [self relativePath];
    BOOL atRoot = [rel isEqualToString:@"サーバールート"];
    NSString *name = entry.name;
    NSString *lower = name.lowercaseString;
    if (atRoot) {
        static NSSet *critical = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            critical = [NSSet setWithArray:@[
                @"server.properties", @"eula.txt", @"bukkit.yml", @"spigot.yml",
                @"paper.yml", @"ops.json", @"whitelist.json",
                @"banned-players.json", @"banned-ips.json", @"usercache.json",
                @"plugins", @"config", @"world", @"world_nether",
                @"world_the_end", @"logs"]];
        });
        if ([critical containsObject:lower]) return YES;
        if ([lower hasPrefix:@"world"] && entry.isDirectory) return YES;
        if ([lower hasSuffix:@".jar"]) return YES; // Paper jar etc.
    }
    if ([rel isEqualToString:@"plugins"] && [lower hasSuffix:@".jar"]) return YES;
    if ([lower isEqualToString:@"session.lock"] ||
        [lower isEqualToString:@"level.dat"] ||
        [lower isEqualToString:@"level.dat_old"]) return YES;
    return NO;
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

    UILabel *header = MCMakeLabel(
        ServerState.shared.jvmStarted
            ? [NSString stringWithFormat:@"%@　•　サーバー稼働中（重要ファイルは削除・名前変更不可）",
                  [self relativePath]]
            : [self relativePath],
        12, UIFontWeightRegular,
        ServerState.shared.jvmStarted ? [UIColor systemOrangeColor]
                                      : MCTextSecondaryColor());
    header.numberOfLines = 0;
    CGFloat width = self.tableView.bounds.size.width;
    if (width < 100) width = UIScreen.mainScreen.bounds.size.width;
    CGSize fit = [header sizeThatFits:CGSizeMake(width - 32, CGFLOAT_MAX)];
    header.frame = CGRectMake(16, 6, width - 32, fit.height + 12);
    UIView *headerWrap = [[UIView alloc] initWithFrame:
        CGRectMake(0, 0, width, fit.height + 18)];
    [headerWrap addSubview:header];
    self.tableView.tableHeaderView = headerWrap;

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
    return (NSInteger)self.displayedEntries.count;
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
    MCFileEntry *entry = self.displayedEntries[(NSUInteger)indexPath.row];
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
    if (entry.isDirectory) return NO;
    // Any small non-binary file is editable (plugin configs use varied
    // extensions); the NUL sniff below rejects real binaries.
    if (![self isTextLikeName:entry.name] && entry.size >= 1024 * 1024) return NO;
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
    MCFileEntry *entry = self.displayedEntries[(NSUInteger)indexPath.row];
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
    [self showActionsForEntry:self.displayedEntries[(NSUInteger)indexPath.row]
        sourceView:sender includeRename:YES];
}

- (void)longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:
        [gesture locationInView:self.tableView]];
    if (!indexPath) return;
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
    [self showActionsForEntry:self.displayedEntries[(NSUInteger)indexPath.row]
        sourceView:cell ?: self.tableView includeRename:YES];
}

- (void)showActionsForEntry:(MCFileEntry *)entry sourceView:(UIView *)sourceView
    includeRename:(BOOL)includeRename {
    NSString *message = [self subtitleForEntry:entry];
    if ([self isCriticalEntry:entry]) {
        message = [message stringByAppendingString:
            @"\n⚠ サーバーの重要ファイルです"];
    }
    if (!entry.isDirectory && [self isTextLikeName:entry.name] &&
        entry.size > kMaxEditableBytes) {
        message = [message stringByAppendingString:
            @"\n大きすぎるためアプリ内では編集できません"];
    }
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:entry.name message:message
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    if ([self entryIsEditableText:entry]) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"編集"
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                MCTextEditorViewController *vc = [[MCTextEditorViewController alloc]
                    initWithPath:entry.path];
                [weakSelf.navigationController pushViewController:vc animated:YES];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"共有"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf shareEntry:entry sourceView:sourceView];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"複製"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf duplicateEntry:entry];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"パスをコピー"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            UIPasteboard.generalPasteboard.string = entry.path;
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

- (void)duplicateEntry:(MCFileEntry *)entry {
    NSString *ext = entry.name.pathExtension;
    NSString *base = ext.length
        ? [entry.name stringByDeletingPathExtension] : entry.name;
    NSString *dest = nil;
    for (NSInteger i = 1; i < 100; i++) {
        NSString *candidate = ext.length
            ? [NSString stringWithFormat:@"%@ のコピー%@.%@", base,
                  i > 1 ? [NSString stringWithFormat:@" %ld", (long)i] : @"", ext]
            : [NSString stringWithFormat:@"%@ のコピー%@", base,
                  i > 1 ? [NSString stringWithFormat:@" %ld", (long)i] : @""];
        dest = [self.path stringByAppendingPathComponent:candidate];
        if (![NSFileManager.defaultManager fileExistsAtPath:dest]) break;
        dest = nil;
    }
    if (!dest) { [self showError:@"複製先の名前が決められませんでした"]; return; }
    NSError *error = nil;
    if (![NSFileManager.defaultManager copyItemAtPath:entry.path
            toPath:dest error:&error]) {
        [self showError:[NSString stringWithFormat:@"複製に失敗しました: %@",
            error.localizedDescription ?: @"不明なエラー"]];
        return;
    }
    [self reload];
}

- (BOOL)blockedWhileRunning:(MCFileEntry *)entry action:(NSString *)action {
    if (!ServerState.shared.jvmStarted || ![self isCriticalEntry:entry]) return NO;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"サーバー稼働中です"
        message:[NSString stringWithFormat:
            @"「%@」は重要ファイルのため、稼働中は%@できません。サーバーを止めてから行ってください。",
            entry.name, action]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    return YES;
}

- (void)renameEntry:(MCFileEntry *)entry {
    if ([self isProtectedPath:entry.path]) return;
    if ([self blockedWhileRunning:entry action:@"名前変更"]) return;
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
    if ([self blockedWhileRunning:entry action:@"削除"]) return;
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
    if ([self isCriticalEntry:entry]) {
        [message appendString:@"\n⚠ これはサーバーの重要ファイルです。消すと起動できなくなったり、ワールド／設定が失われたりします。"];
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
    MCFileEntry *entry = self.displayedEntries[(NSUInteger)indexPath.row];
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
    [sheet addAction:[UIAlertAction actionWithTitle:@"ファイルを取り込む（ここへ）"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf importFiles];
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

#pragma mark Import

- (void)importFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSMutableArray<NSURL *> *conflicts = [NSMutableArray array];
    for (NSURL *url in urls) {
        NSString *dest = [self.path stringByAppendingPathComponent:url.lastPathComponent];
        if ([NSFileManager.defaultManager fileExistsAtPath:dest]) {
            [conflicts addObject:url];
        }
    }
    if (!conflicts.count) {
        [self performImportURLs:urls overwrite:NO];
        return;
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"同名ファイルがあります"
        message:[NSString stringWithFormat:@"%lu件が既にあります。どうしますか？",
            (unsigned long)conflicts.count]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"別名で保存"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf performImportURLs:urls overwrite:NO];
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"上書き"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (ServerState.shared.jvmStarted) {
                [weakSelf showError:@"サーバー稼働中は上書きできません。別名で保存するか、サーバーを止めてください。"];
                return;
            }
            [weakSelf performImportURLs:urls overwrite:YES];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)performImportURLs:(NSArray<NSURL *> *)urls overwrite:(BOOL)overwrite {
    NSInteger ok = 0, ng = 0;
    for (NSURL *url in urls) {
        NSString *name = url.lastPathComponent;
        NSString *dest = [self.path stringByAppendingPathComponent:name];
        if ([NSFileManager.defaultManager fileExistsAtPath:dest]) {
            if (overwrite) {
                [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
            } else {
                NSString *ext = name.pathExtension;
                NSString *base = ext.length
                    ? [name stringByDeletingPathExtension] : name;
                dest = nil;
                for (NSInteger i = 1; i < 100; i++) {
                    NSString *candidate = ext.length
                        ? [NSString stringWithFormat:@"%@ (%ld).%@", base, (long)i, ext]
                        : [NSString stringWithFormat:@"%@ (%ld)", base, (long)i];
                    NSString *path = [self.path stringByAppendingPathComponent:candidate];
                    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
                        dest = path;
                        break;
                    }
                }
                if (!dest) { ng++; continue; }
            }
        }
        NSError *error = nil;
        if ([NSFileManager.defaultManager copyItemAtPath:url.path
                toPath:dest error:&error]) ok++;
        else ng++;
    }
    [self reload];
    NSString *note = ServerState.shared.jvmStarted
        ? @"（反映はサーバー再起動後）" : @"";
    [self showInfo:[NSString stringWithFormat:@"取り込み完了: %ld件成功%@%@",
        (long)ok,
        ng ? [NSString stringWithFormat:@" / %ld件失敗", (long)ng] : @"",
        note]];
}

- (void)showInfo:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"お知らせ" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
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
