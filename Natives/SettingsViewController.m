// Settings tab: Paper version/download, playit, memory, about.
// GPL-3.0; see LICENSE in the repository root.
#import "SettingsViewController.h"
#import "ServerTheme.h"
#import "ServerAdminViewControllers.h"
#import "ServerManager.h"
// Pref accessors (getPrefBool/getPrefInt/setPrefBool/setPrefInt) are
// declared here, not in utils.h; keys match JavaLauncher.m.
#import "LauncherPreferences.h"
#import <CommonCrypto/CommonDigest.h>
#include <stdlib.h>

static NSString *const kCellID = @"MCSettingsCell";
static NSString *const kKeepAwakeKey = @"mcserver.keepAwake";

typedef NS_ENUM(NSInteger, MCSettingsSection) {
    MCSettingsSectionPaper = 0,
    MCSettingsSectionServer,
    MCSettingsSectionPerformance,
    MCSettingsSectionApp,
    MCSettingsSectionCount,
};

typedef NS_ENUM(NSInteger, MCSettingsSwitchTag) {
    MCSettingsSwitchPlayit = 1,
    MCSettingsSwitchKeepAwake = 2,
};

#pragma mark - License text

@interface MCLicenseViewController : UIViewController
@end

@implementation MCLicenseViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ライセンス";
    self.view.backgroundColor = MCBackgroundColor();
    UITextView *textView = [[UITextView alloc] init];
    textView.translatesAutoresizingMaskIntoConstraints = NO;
    textView.backgroundColor = MCBackgroundColor();
    textView.textColor = MCTextPrimaryColor();
    textView.font = [UIFont systemFontOfSize:14];
    textView.editable = NO;
    textView.textContainerInset = UIEdgeInsetsMake(16, 16, 16, 16);
    textView.text =
        @"マイクラサーバー\n\n"
         "Based on Amethyst-iOS (github.com/aiueohyou/Amethyst-iOS),\n"
         "which is based on PojavLauncher / Amethyst.\n\n"
         "本アプリは GNU General Public License v3.0 (GPL-3.0) のもとで"
         "配布されます。ライセンス全文はリポジトリの LICENSE ファイルを"
         "参照してください。\n\n"
         "Paper サーバー本体は PaperMC (papermc.io) が配布するものを、"
         "アプリ内からダウンロードして使用します。Paper および Minecraft "
         "は Mojang / Microsoft の商標であり、本アプリは公式製品では"
         "ありません。\n\n"
         "playit.gg 公開には公式 playit-minecraft-plugin (v0.2.0) を"
         "起動時にダウンロードして Paper のプラグインとして実行します。"
         "playit の利用には playit.gg のアカウント連携（claim）が必要です。";
    [self.view addSubview:textView];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [textView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [textView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [textView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [textView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];
}

@end

#pragma mark - Settings

@interface SettingsViewController () <NSURLSessionDownloadDelegate>
@property(nonatomic, copy) NSArray<NSString *> *versions;
@property(nonatomic, copy) NSString *selectedVersion;
@property(nonatomic) BOOL downloading;
@property(nonatomic, copy) NSString *downloadStatus;
@property(nonatomic) NSInteger downloadPercent;
@property(nonatomic, copy) NSString *expectedSHA256;
@property(nonatomic, copy) NSString *pendingJarName;
@property(nonatomic, copy) NSString *pendingVersion;
@end

@implementation SettingsViewController

- (instancetype)init {
    UITableViewStyle style = UITableViewStyleGrouped;
    if (@available(iOS 13.0, *)) style = UITableViewStyleInsetGrouped;
    if ((self = [super initWithStyle:style])) {
        self.title = @"設定";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"設定"
            image:[UIImage systemImageNamed:@"gearshape"] tag:0];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (!self.title.length) self.title = @"設定";
    self.view.backgroundColor = MCBackgroundColor();
    self.tableView.backgroundColor = MCBackgroundColor();
    self.tableView.separatorColor = MCCardBorderColor();

    self.versions = @[@"1.21.11", @"1.21.4", @"26.2"];
    self.selectedVersion = ServerManager.shared.activeVersion;
    if (![self.versions containsObject:self.selectedVersion]) {
        self.selectedVersion = @"1.21.11";
    }
    self.downloadPercent = -1;
    [self applyKeepAwake];
    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(activeServerChanged)
            name:MCActiveServerChangedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Version/playit may have changed on the home tab, or the active
    // server itself may have been switched.
    NSString *stored = ServerManager.shared.activeVersion;
    if ([self.versions containsObject:stored]) self.selectedVersion = stored;
    [self.tableView reloadData];
}

- (void)activeServerChanged {
    NSString *stored = ServerManager.shared.activeVersion;
    if ([self.versions containsObject:stored]) self.selectedVersion = stored;
    self.downloadStatus = nil;
    if (self.isViewLoaded) [self.tableView reloadData];
}

#pragma mark Preferences

- (BOOL)boolDefault:(NSString *)key defaultValue:(BOOL)defaultValue {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:key]) return defaultValue;
    return [defaults boolForKey:key];
}

- (BOOL)playitEnabled {
    return ServerManager.shared.activePlayitEnabled;
}

- (BOOL)keepAwakeEnabled {
    return [self boolDefault:kKeepAwakeKey defaultValue:YES];
}

- (void)applyKeepAwake {
    UIApplication.sharedApplication.idleTimerDisabled = [self keepAwakeEnabled];
}

- (NSString *)jarPathForVersion:(NSString *)version {
    // Keep the "-26." marker so JavaLauncher enforces Java 25 for Paper 26.x.
    return [MCServerDir() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"paper-%@.jar", version]];
}

- (BOOL)jarExistsForSelectedVersion {
    return [NSFileManager.defaultManager
        fileExistsAtPath:[self jarPathForVersion:self.selectedVersion]];
}

#pragma mark Table structure

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return MCSettingsSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ((MCSettingsSection)section) {
        case MCSettingsSectionPaper: return 2;
        case MCSettingsSectionServer: return 4;
        case MCSettingsSectionPerformance: return 2;
        case MCSettingsSectionApp: return 3;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ((MCSettingsSection)section) {
        case MCSettingsSectionPaper: return @"Paper";
        case MCSettingsSectionServer: return @"サーバー";
        case MCSettingsSectionPerformance: return @"パフォーマンス";
        case MCSettingsSectionApp: return @"アプリ";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch ((MCSettingsSection)section) {
        case MCSettingsSectionPaper:
            return @"Paperバージョンはサーバーごとに保存されます。26.2は同梱Javaで起動不可の可能性があります。起動しない場合は1.21.11を使ってください。";
        case MCSettingsSectionServer:
            return @"playitのON/OFFと最大人数はサーバーごとに保存され、次回起動時に反映されます。";
        case MCSettingsSectionPerformance:
            return @"割当メモリは次回起動時に反映されます。大きくしすぎるとiOSに強制終了される場合があります。";
        default:
            return nil;
    }
}

- (void)tableView:(UITableView *)tableView
    willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        ((UITableViewHeaderFooterView *)view).textLabel.textColor = MCTextSecondaryColor();
    }
}

- (void)tableView:(UITableView *)tableView
    willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        ((UITableViewHeaderFooterView *)view).textLabel.textColor = MCTextSecondaryColor();
    }
}

#pragma mark Cells

- (UITableViewCell *)tableView:(UITableView *)tableView
    cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
            reuseIdentifier:kCellID];
    }
    cell.backgroundColor = MCCardColor();
    cell.textLabel.textColor = MCTextPrimaryColor();
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.detailTextLabel.textColor = MCTextSecondaryColor();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.alpha = 1.0;

    NSString *title = nil, *subtitle = nil, *symbol = nil;
    switch ((MCSettingsSection)indexPath.section) {
        case MCSettingsSectionPaper:
            if (indexPath.row == 0) {
                title = @"バージョン";
                subtitle = self.selectedVersion;
                symbol = @"shippingbox";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                if (self.downloading) {
                    cell.selectionStyle = UITableViewCellSelectionStyleNone;
                    cell.alpha = 0.5;
                }
            } else {
                title = @"ダウンロード / 更新";
                symbol = @"arrow.down.circle";
                if (self.downloading) {
                    subtitle = self.downloadStatus ?: @"ダウンロード中…";
                    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
                        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                    spinner.color = MCAccentColor();
                    [spinner startAnimating];
                    cell.accessoryView = spinner;
                    cell.selectionStyle = UITableViewCellSelectionStyleNone;
                } else if (self.downloadStatus.length) {
                    subtitle = self.downloadStatus;
                } else {
                    subtitle = [self jarExistsForSelectedVersion]
                        ? [NSString stringWithFormat:@"Paper %@ ダウンロード済み", self.selectedVersion]
                        : [NSString stringWithFormat:@"Paper %@ は未ダウンロードです", self.selectedVersion];
                }
            }
            break;
        case MCSettingsSectionServer:
            if (indexPath.row == 0) {
                title = @"サーバー名 / MOTD";
                subtitle = @"server.propertiesを編集";
                symbol = @"textformat";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else if (indexPath.row == 1) {
                title = @"ネットワーク";
                subtitle = @"LANアドレス / ポート / playit公開アドレス";
                symbol = @"network";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else if (indexPath.row == 2) {
                title = @"最大人数";
                subtitle = [NSString stringWithFormat:@"%ld人 • 次回起動時に反映",
                    (long)[self currentMaxPlayers]];
                symbol = @"person.2";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else {
                title = @"playit.ggで公開";
                subtitle = @"公式プラグインをJVM内で実行（次回起動時に反映）";
                symbol = @"antenna.radiowaves.left.and.right";
                cell.accessoryView = [self switchWithTag:MCSettingsSwitchPlayit
                    on:[self playitEnabled]];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            }
            break;
        case MCSettingsSectionPerformance:
            if (indexPath.row == 0) {
                title = @"割当メモリ";
                subtitle = getPrefBool(@"java.auto_ram")
                    ? @"自動（推奨）• 次回起動時に反映"
                    : [NSString stringWithFormat:@"%ld MB • 次回起動時に反映",
                        (long)getPrefInt(@"java.allocated_memory")];
                symbol = @"memorychip";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else {
                title = @"画面を消灯させない";
                subtitle = @"サーバー稼働中の画面消灯を防ぐ";
                symbol = @"sun.max";
                cell.accessoryView = [self switchWithTag:MCSettingsSwitchKeepAwake
                    on:[self keepAwakeEnabled]];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            }
            break;
        case MCSettingsSectionApp:
            if (indexPath.row == 0) {
                title = @"バージョン";
                NSString *shortVersion = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"-";
                NSString *build = NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"] ?: @"-";
                subtitle = [NSString stringWithFormat:@"%@ (%@)", shortVersion, build];
                symbol = @"info.circle";
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else if (indexPath.row == 1) {
                title = @"ライセンス";
                subtitle = @"GPL-3.0 / Based on Amethyst-iOS";
                symbol = @"doc.text";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else {
                title = @"アプリを終了";
                subtitle = @"JVMは同一プロセスで再起動できません";
                symbol = @"power";
                cell.textLabel.textColor = MCDangerColor();
            }
            break;
        default:
            break;
    }
    cell.textLabel.text = title;
    cell.detailTextLabel.text = subtitle;
    cell.imageView.image = symbol ? [UIImage systemImageNamed:symbol] : nil;
    cell.imageView.tintColor =
        (indexPath.section == MCSettingsSectionApp && indexPath.row == 2)
            ? MCDangerColor() : MCAccentColor();
    return cell;
}

- (UISwitch *)switchWithTag:(MCSettingsSwitchTag)tag on:(BOOL)on {
    UISwitch *sw = [[UISwitch alloc] init];
    sw.tag = tag;
    sw.on = on;
    sw.onTintColor = MCAccentColor();
    [sw addTarget:self action:@selector(switchChanged:)
        forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (void)switchChanged:(UISwitch *)sender {
    if (sender.tag == MCSettingsSwitchPlayit) {
        [ServerManager.shared setActivePlayitEnabled:sender.on];
    } else if (sender.tag == MCSettingsSwitchKeepAwake) {
        [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:kKeepAwakeKey];
        [self applyKeepAwake];
    }
}

#pragma mark Selection

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    switch ((MCSettingsSection)indexPath.section) {
        case MCSettingsSectionPaper:
            if (self.downloading) return;
            if (indexPath.row == 0) [self selectVersionFromSourceView:cell];
            else [self downloadPaper];
            break;
        case MCSettingsSectionServer:
            if (indexPath.row == 0) {
                [self.navigationController pushViewController:
                    [[PropertiesViewController alloc] init] animated:YES];
            } else if (indexPath.row == 1) {
                [self.navigationController pushViewController:
                    [[NetworkViewController alloc] init] animated:YES];
            } else if (indexPath.row == 2) {
                [self editMaxPlayers];
            }
            break;
        case MCSettingsSectionPerformance:
            if (indexPath.row == 0) [self selectMemoryFromSourceView:cell];
            break;
        case MCSettingsSectionApp:
            if (indexPath.row == 1) {
                [self.navigationController pushViewController:
                    [[MCLicenseViewController alloc] init] animated:YES];
            } else if (indexPath.row == 2) {
                [self confirmExit];
            }
            break;
        default:
            break;
    }
}


#pragma mark Max players

- (NSString *)serverPropertiesPath {
    return [MCServerDir() stringByAppendingPathComponent:@"server.properties"];
}

- (NSInteger)currentMaxPlayers {
    NSString *content = [NSString stringWithContentsOfFile:
        [self serverPropertiesPath] encoding:NSUTF8StringEncoding error:nil];
    for (NSString *line in [content componentsSeparatedByCharactersInSet:
            NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"max-players="]) {
            NSInteger value = [[trimmed substringFromIndex:12] integerValue];
            if (value >= 1 && value <= 100) return value;
        }
    }
    return 20;
}

- (BOOL)writeMaxPlayers:(NSInteger)value {
    NSString *path = [self serverPropertiesPath];
    NSString *content = [NSString stringWithContentsOfFile:path
        encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    BOOL replaced = NO;
    for (NSString *line in [content componentsSeparatedByCharactersInSet:
            NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"max-players="]) {
            if (!replaced) {
                [lines addObject:[NSString stringWithFormat:
                    @"max-players=%ld", (long)value]];
                replaced = YES;
            }
        } else {
            [lines addObject:line];
        }
    }
    while (lines.count && ![lines.lastObject length]) [lines removeLastObject];
    if (!replaced) {
        [lines addObject:[NSString stringWithFormat:
            @"max-players=%ld", (long)value]];
    }
    NSString *out = [[lines componentsJoinedByString:@"\n"]
        stringByAppendingString:@"\n"];
    return [out writeToFile:path atomically:YES
        encoding:NSUTF8StringEncoding error:nil];
}

- (void)editMaxPlayers {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"最大人数"
        message:@"入れる人数の上限（1〜100人）。次回サーバー起動時に反映されます。"
        preferredStyle:UIAlertControllerStyleAlert];
    NSInteger current = [self currentMaxPlayers];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.text = [NSString stringWithFormat:@"%ld", (long)current];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SettingsViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSInteger value = alert.textFields.firstObject.text.integerValue;
            if (value < 1) value = 1;
            if (value > 100) value = 100;
            [strongSelf writeMaxPlayers:value];
            [strongSelf.tableView reloadData];
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)selectVersionFromSourceView:(UIView *)sourceView {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:@"Paperバージョン"
        message:@"26.2は同梱Javaで起動不可の可能性があります"
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSString *version in self.versions) {
        NSString *title = [version isEqualToString:self.selectedVersion]
            ? [NSString stringWithFormat:@"%@ ✓", version] : version;
        [sheet addAction:[UIAlertAction actionWithTitle:title
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                SettingsViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.selectedVersion = version;
                [ServerManager.shared setActiveVersion:version];
                strongSelf.downloadStatus = nil;
                [strongSelf.tableView reloadData];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sourceView;
    sheet.popoverPresentationController.sourceRect = sourceView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)selectMemoryFromSourceView:(UIView *)sourceView {
    BOOL autoRam = getPrefBool(@"java.auto_ram");
    NSInteger current = getPrefInt(@"java.allocated_memory");
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:@"割当メモリ"
        message:@"次回起動時に反映されます。大きくしすぎるとiOSに強制終了される場合があります。"
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    NSString *autoTitle = autoRam ? @"自動（推奨） ✓" : @"自動（推奨）";
    [sheet addAction:[UIAlertAction actionWithTitle:autoTitle
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            setPrefBool(@"java.auto_ram", YES);
            [weakSelf.tableView reloadData];
        }]];
    for (NSNumber *mb in @[@1024, @1536, @2048, @2560, @3072]) {
        NSString *title = (!autoRam && current == mb.integerValue)
            ? [NSString stringWithFormat:@"%@ MB ✓", mb]
            : [NSString stringWithFormat:@"%@ MB", mb];
        [sheet addAction:[UIAlertAction actionWithTitle:title
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                setPrefBool(@"java.auto_ram", NO);
                setPrefInt(@"java.allocated_memory", mb.integerValue);
                [weakSelf.tableView reloadData];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sourceView;
    sheet.popoverPresentationController.sourceRect = sourceView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)confirmExit {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"アプリを終了しますか？"
        message:@"JVMは同一プロセスで再起動できないため、サーバーを止めるには"
                 "アプリを終了します。ワールドは保存されます。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"終了"
        style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { exit(0); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Paper download (Fill API, same flow as ServerViewController)

- (void)reloadPaperSection {
    [self.tableView reloadSections:
        [NSIndexSet indexSetWithIndex:MCSettingsSectionPaper]
        withRowAnimation:UITableViewRowAnimationNone];
}

- (void)downloadPaper {
    if (self.downloading) return;
    self.downloading = YES;
    self.downloadPercent = -1;
    self.pendingVersion = self.selectedVersion;
    self.downloadStatus = @"最新ビルドを確認中…";
    [self reloadPaperSection];

    NSString *urlString = [NSString stringWithFormat:
        @"https://fill.papermc.io/v3/projects/paper/versions/%@/builds",
        self.pendingVersion];
    NSMutableURLRequest *req = [NSMutableURLRequest
        requestWithURL:[NSURL URLWithString:urlString]];
    [req setValue:@"MinecraftServer-iOS (github.com/aiueohyou/Amethyst-iOS)"
        forHTTPHeaderField:@"User-Agent"];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SettingsViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            id json = data ? [NSJSONSerialization JSONObjectWithData:data
                options:0 error:nil] : nil;
            NSDictionary *best = nil;
            if ([json isKindOfClass:NSArray.class]) {
                for (NSDictionary *build in json) {
                    if (![build isKindOfClass:NSDictionary.class]) continue;
                    if ([build[@"channel"] isEqualToString:@"STABLE"] &&
                        (!best || [build[@"id"] intValue] > [best[@"id"] intValue])) {
                        best = build;
                    }
                }
                if (!best && [(NSArray *)json count]) {
                    best = [(NSArray *)json firstObject];
                }
            }
            NSDictionary *dl = best[@"downloads"][@"server:default"];
            NSString *url = dl[@"url"];
            if (error || !url) {
                strongSelf.downloading = NO;
                strongSelf.downloadStatus = [NSString stringWithFormat:@"取得失敗: %@",
                    error.localizedDescription ?: @"ビルド情報が読めませんでした"];
                [strongSelf reloadPaperSection];
                return;
            }
            strongSelf.expectedSHA256 = dl[@"checksums"][@"sha256"];
            strongSelf.pendingJarName = dl[@"name"];
            strongSelf.downloadStatus = [NSString stringWithFormat:
                @"%@ をダウンロード中…", dl[@"name"]];
            [strongSelf reloadPaperSection];
            NSURLSession *session = [NSURLSession sessionWithConfiguration:
                NSURLSessionConfiguration.defaultSessionConfiguration
                delegate:strongSelf delegateQueue:nil];
            [[session downloadTaskWithURL:[NSURL URLWithString:url]] resume];
        });
    }] resume];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)total
    totalBytesExpectedToWrite:(int64_t)expected {
    if (expected <= 0) return;
    NSInteger percent = (NSInteger)((total * 100) / expected);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (percent == self.downloadPercent) return;
        self.downloadPercent = percent;
        self.downloadStatus = [NSString stringWithFormat:
            @"%@ をダウンロード中… %ld%%",
            self.pendingJarName ?: @"Paper", (long)percent];
        [self reloadPaperSection];
    });
}

- (NSString *)sha256OfFile:(NSString *)path {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return nil;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    while (YES) {
        NSData *chunk = [fh readDataOfLength:1 << 20];
        if (!chunk.length) break;
        CC_SHA256_Update(&ctx, chunk.bytes, (CC_LONG)chunk.length);
    }
    [fh closeFile];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didFinishDownloadingToURL:(NSURL *)location {
    // The temp file is deleted when this method returns; move it first.
    NSString *tmp = [location.path stringByAppendingString:@".jar"];
    [NSFileManager.defaultManager moveItemAtPath:location.path toPath:tmp error:nil];
    NSString *dest = [self jarPathForVersion:self.pendingVersion];
    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloading = NO;
        if (self.expectedSHA256.length &&
            ![[self sha256OfFile:tmp]
                isEqualToString:self.expectedSHA256.lowercaseString]) {
            [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
            self.downloadStatus = @"SHA-256が一致しません。もう一度ダウンロードしてください";
            [self reloadPaperSection];
            return;
        }
        [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
        NSError *error = nil;
        [NSFileManager.defaultManager moveItemAtPath:tmp toPath:dest error:&error];
        self.downloadStatus = error
            ? [NSString stringWithFormat:@"保存失敗: %@", error.localizedDescription]
            : [NSString stringWithFormat:@"%@ のダウンロード完了", self.pendingJarName];
        [self reloadPaperSection];
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    didCompleteWithError:(NSError *)error {
    [session finishTasksAndInvalidate];
    if (!error) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        // didFinishDownloadingToURL already reported success/failure.
        if (!self.downloading) return;
        self.downloading = NO;
        self.downloadStatus = [NSString stringWithFormat:@"ダウンロード失敗: %@",
            error.localizedDescription];
        [self reloadPaperSection];
    });
}

@end
