// Plugin manager for the standalone Minecraft (Paper) server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "PluginManagerViewController.h"
#import "ServerTheme.h"
#import <CommonCrypto/CommonDigest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface PluginManagerViewController () <UISearchBarDelegate, UIDocumentPickerDelegate>
@property(nonatomic) NSArray<NSString *> *installed;      // file names in pluginsDir
@property(nonatomic) NSArray<NSDictionary *> *quick;      // slug/title/note
@property(nonatomic) NSArray<NSDictionary *> *searchHits; // Modrinth hits
@property(nonatomic) UISearchBar *searchBar;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) BOOL busy;
@end

@implementation PluginManagerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"プラグイン";
    self.view.backgroundColor = MCBackgroundColor();
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationController.navigationBar.tintColor = MCAccentColor();
    self.tableView.backgroundColor = self.view.backgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"jarを取り込む" style:UIBarButtonItemStylePlain
        target:self action:@selector(importJar)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"閉じる" style:UIBarButtonItemStylePlain
        target:self action:@selector(close)];

    self.quick = @[
        @{@"slug": @"geyser", @"geysermc": @"geyser", @"title": @"Geyser",
          @"note": @"統合版から参加できるようにする（Floodgate併用推奨）"},
        @{@"slug": @"floodgate", @"geysermc": @"floodgate", @"title": @"Floodgate",
          @"note": @"統合版プレイヤーの認証（Geyser用）"},
        @{@"slug": @"luckperms", @"title": @"LuckPerms",
          @"note": @"権限管理"},
        @{@"slug": @"essentialsx", @"title": @"EssentialsX",
          @"note": @"ホーム・テレポート等の基本コマンド"},
        @{@"slug": @"vaultunlocked", @"title": @"VaultUnlocked",
          @"note": @"経済・権限API（Vault後継）"},
        @{@"slug": @"viaversion", @"title": @"ViaVersion",
          @"note": @"新しいバージョンのクライアントから参加可能に"},
    ];
    self.searchHits = @[];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 118)];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 52)];
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"Modrinthでプラグインを検索";
    self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.searchBar.barStyle = UIBarStyleBlack;
    [header addSubview:self.searchBar];
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 54, 320, 60)];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1];
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.statusLabel];
    self.tableView.tableHeaderView = header;
    [self setStatus:[NSString stringWithFormat:
        @"Paper %@ 向けにModrinthから取得します（SHA-512検証付き）。\n"
         "有効/無効・削除・追加は次回サーバー起動時に反映されます。",
        self.paperVersion ?: @"1.21.11"]];
    [self reloadInstalled];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)setStatus:(NSString *)text {
    self.statusLabel.text = text;
}

- (NSString *)pluginsDirectory {
    [NSFileManager.defaultManager createDirectoryAtPath:self.pluginsDir
        withIntermediateDirectories:YES attributes:nil error:nil];
    return self.pluginsDir;
}

- (void)reloadInstalled {
    NSArray<NSString *> *files = [NSFileManager.defaultManager
        contentsOfDirectoryAtPath:[self pluginsDirectory] error:nil] ?: @[];
    NSMutableArray<NSString *> *jars = [NSMutableArray array];
    for (NSString *f in files) {
        NSString *lower = f.lowercaseString;
        if ([lower hasSuffix:@".jar"] || [lower hasSuffix:@".jar.disabled"]) {
            [jars addObject:f];
        }
    }
    [jars sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    self.installed = jars;
    [self.tableView reloadData];
}

- (BOOL)isDisabled:(NSString *)name {
    return [name.lowercaseString hasSuffix:@".disabled"];
}

- (NSString *)fileSizeText:(NSString *)path {
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    double mb = [attrs[NSFileSize] doubleValue] / 1048576.0;
    return [NSString stringWithFormat:@"%.1f MB", mb];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return [NSString stringWithFormat:@"インストール済み（%lu）",
                    (unsigned long)self.installed.count];
        case 1: return @"おすすめ（タップでインストール）";
        default: return self.searchHits.count ? @"Modrinth検索結果（タップでインストール）" : nil;
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return MAX((NSInteger)self.installed.count, 1);
        case 1: return self.quick.count;
        default: return self.searchHits.count;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
    cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
            reuseIdentifier:@"cell"];
        cell.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        cell.textLabel.textColor = UIColor.whiteColor;
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1];
        cell.detailTextLabel.numberOfLines = 0;
    }
    cell.accessoryType = UITableViewCellAccessoryNone;
    if (indexPath.section == 0) {
        if (!self.installed.count) {
            cell.textLabel.text = @"プラグインはまだありません";
            cell.detailTextLabel.text = @"おすすめ／検索／jar取り込みから追加できます";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        NSString *name = self.installed[indexPath.row];
        BOOL disabled = [self isDisabled:name];
        cell.textLabel.text = disabled
            ? [name substringToIndex:name.length - @".disabled".length] : name;
        NSString *path = [[self pluginsDirectory] stringByAppendingPathComponent:name];
        NSString *note = [name isEqualToString:@"playit-minecraft-plugin.jar"]
            ? @" / playit公式プラグイン（playit ON時は起動時に自動再導入）" : @"";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ / %@%@",
            disabled ? @"無効" : @"有効", [self fileSizeText:path], note];
        cell.textLabel.textColor = disabled
            ? [UIColor colorWithWhite:0.55 alpha:1] : UIColor.whiteColor;
    } else if (indexPath.section == 1) {
        NSDictionary *q = self.quick[indexPath.row];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = q[@"title"];
        cell.textLabel.textColor = UIColor.whiteColor;
        cell.detailTextLabel.text = q[@"note"];
    } else {
        NSDictionary *hit = self.searchHits[indexPath.row];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = hit[@"title"] ?: hit[@"slug"];
        cell.textLabel.textColor = UIColor.whiteColor;
        cell.detailTextLabel.text = hit[@"description"] ?: @"";
    }
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == 0 && self.installed.count > 0;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style == UITableViewCellEditingStyleDelete) {
        [self confirmDelete:self.installed[indexPath.row]];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busy) return;
    if (indexPath.section == 0) {
        if (!self.installed.count) return;
        NSString *name = self.installed[indexPath.row];
        BOOL disabled = [self isDisabled:name];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:name
            message:@"変更は次回サーバー起動時に反映されます"
            preferredStyle:UIAlertControllerStyleActionSheet];
        [alert addAction:[UIAlertAction
            actionWithTitle:disabled ? @"有効にする" : @"無効にする"
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self togglePlugin:name];
            }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"削除"
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                [self confirmDelete:name];
            }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
            style:UIAlertActionStyleCancel handler:nil]];
        alert.popoverPresentationController.sourceView =
            [tableView cellForRowAtIndexPath:indexPath];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (indexPath.section == 1) {
        NSDictionary *q = self.quick[indexPath.row];
        if (q[@"geysermc"]) [self installFromGeyserMC:q[@"geysermc"] title:q[@"title"]];
        else [self installFromModrinthSlug:q[@"slug"] title:q[@"title"]];
    } else {
        NSDictionary *hit = self.searchHits[indexPath.row];
        [self installFromModrinthSlug:hit[@"slug"] title:hit[@"title"] ?: hit[@"slug"]];
    }
}

- (void)togglePlugin:(NSString *)name {
    NSString *dir = [self pluginsDirectory];
    NSString *src = [dir stringByAppendingPathComponent:name];
    NSString *destName = [self isDisabled:name]
        ? [name substringToIndex:name.length - @".disabled".length]
        : [name stringByAppendingString:@".disabled"];
    NSString *dest = [dir stringByAppendingPathComponent:destName];
    NSError *error = nil;
    [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
    if ([NSFileManager.defaultManager moveItemAtPath:src toPath:dest error:&error]) {
        [self setStatus:[NSString stringWithFormat:@"%@ を%@にしました（次回起動時に反映）",
            destName, [self isDisabled:destName] ? @"無効" : @"有効"]];
    } else {
        [self setStatus:[NSString stringWithFormat:@"変更失敗: %@", error.localizedDescription]];
    }
    [self reloadInstalled];
}

- (void)confirmDelete:(NSString *)name {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"削除しますか？"
        message:name preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル"
        style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"削除"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            NSString *path = [[self pluginsDirectory] stringByAppendingPathComponent:name];
            NSError *error = nil;
            if ([NSFileManager.defaultManager removeItemAtPath:path error:&error]) {
                [self setStatus:[NSString stringWithFormat:@"%@ を削除しました", name]];
            } else {
                [self setStatus:[NSString stringWithFormat:@"削除失敗: %@",
                    error.localizedDescription]];
            }
            [self reloadInstalled];
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Import jar

- (void)importJar {
    if (self.busy) return;
    UTType *jarType = [UTType typeWithFilenameExtension:@"jar"];
    NSArray<UTType *> *types = jarType ? @[jarType, UTTypeData] : @[UTTypeData];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    int ok = 0, ng = 0;
    for (NSURL *url in urls) {
        NSString *name = url.lastPathComponent;
        if (![name.lowercaseString hasSuffix:@".jar"]) { ng++; continue; }
        NSString *dest = [[self pluginsDirectory] stringByAppendingPathComponent:name];
        [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
        NSError *error = nil;
        if ([NSFileManager.defaultManager copyItemAtPath:url.path toPath:dest error:&error]) ok++;
        else ng++;
    }
    [self setStatus:[NSString stringWithFormat:
        @"取り込み完了: %d件成功%@（次回起動時に反映）",
        ok, ng ? [NSString stringWithFormat:@" / %d件失敗（.jar以外など）", ng] : @""]];
    [self reloadInstalled];
}

#pragma mark - Modrinth

- (NSMutableURLRequest *)modrinthRequest:(NSString *)urlString {
    NSMutableURLRequest *req = [NSMutableURLRequest
        requestWithURL:[NSURL URLWithString:urlString]];
    [req setValue:@"MinecraftServer-iOS (github.com/aiueohyou/Amethyst-iOS)"
        forHTTPHeaderField:@"User-Agent"];
    return req;
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *query = [searchBar.text stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceCharacterSet];
    if (!query.length || self.busy) return;
    self.busy = YES;
    [self setStatus:[NSString stringWithFormat:@"「%@」をModrinthで検索中…", query]];
    NSString *facets = @"[[\"project_type:plugin\"]]";
    NSString *urlString = [NSString stringWithFormat:
        @"https://api.modrinth.com/v2/search?query=%@&limit=20&facets=%@",
        [query stringByAddingPercentEncodingWithAllowedCharacters:
            NSCharacterSet.URLQueryAllowedCharacterSet],
        [facets stringByAddingPercentEncodingWithAllowedCharacters:
            NSCharacterSet.URLQueryAllowedCharacterSet]];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:urlString]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.busy = NO;
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *hits = [json isKindOfClass:NSDictionary.class] ? json[@"hits"] : nil;
            if (error || ![hits isKindOfClass:NSArray.class]) {
                [strongSelf setStatus:[NSString stringWithFormat:@"検索失敗: %@",
                    error.localizedDescription ?: @"応答が読めませんでした"]];
                return;
            }
            strongSelf.searchHits = hits;
            [strongSelf setStatus:hits.count
                ? [NSString stringWithFormat:@"%lu件見つかりました。タップでPaper %@向けをインストール",
                    (unsigned long)hits.count, strongSelf.paperVersion ?: @"1.21.11"]
                : @"見つかりませんでした。別の名前で検索してください"];
            [strongSelf.tableView reloadData];
        });
    }] resume];
}

// Pick the newest release build for paper/spigot/bukkit + selected game
// version; if none, retry without the game-version filter and warn that
// compatibility is unconfirmed. Verify SHA-512 from the Modrinth API.
- (void)installFromModrinthSlug:(NSString *)slug title:(NSString *)title {
    if (!slug.length || self.busy) return;
    self.busy = YES;
    [self setStatus:[NSString stringWithFormat:@"%@ の対応バージョンを確認中…", title]];
    [self fetchVersionsForSlug:slug title:title filtered:YES];
}

- (void)fetchVersionsForSlug:(NSString *)slug title:(NSString *)title filtered:(BOOL)filtered {
    NSString *loaders = @"[\"paper\",\"spigot\",\"bukkit\"]";
    NSMutableString *urlString = [NSMutableString stringWithFormat:
        @"https://api.modrinth.com/v2/project/%@/version?loaders=%@",
        slug, [loaders stringByAddingPercentEncodingWithAllowedCharacters:
            NSCharacterSet.URLQueryAllowedCharacterSet]];
    if (filtered) {
        NSString *gv = [NSString stringWithFormat:@"[\"%@\"]", self.paperVersion ?: @"1.21.11"];
        [urlString appendFormat:@"&game_versions=%@",
            [gv stringByAddingPercentEncodingWithAllowedCharacters:
                NSCharacterSet.URLQueryAllowedCharacterSet]];
    }
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:urlString]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *versions = [json isKindOfClass:NSArray.class] ? json : nil;
            NSDictionary *file = nil;
            NSDictionary *version = nil;
            if (versions) {
                for (NSDictionary *v in versions) {
                    if (![v isKindOfClass:NSDictionary.class]) continue;
                    NSDictionary *candidate = nil;
                    for (NSDictionary *f in v[@"files"]) {
                        if (![f isKindOfClass:NSDictionary.class]) continue;
                        if (![f[@"filename"] hasSuffix:@".jar"]) continue;
                        if ([f[@"primary"] boolValue]) { candidate = f; break; }
                        if (!candidate) candidate = f;
                    }
                    if (!candidate) continue;
                    if (!version) { version = v; file = candidate; }
                    if ([v[@"version_type"] isEqualToString:@"release"]) {
                        version = v; file = candidate; break;
                    }
                }
            }
            if (!file) {
                if (filtered && !error) {
                    [strongSelf fetchVersionsForSlug:slug title:title filtered:NO];
                    return;
                }
                strongSelf.busy = NO;
                [strongSelf setStatus:[NSString stringWithFormat:
                    @"%@: Paper向けjarが見つかりませんでした%@",
                    title, error ? [NSString stringWithFormat:@"（%@）",
                        error.localizedDescription] : @""]];
                return;
            }
            [strongSelf downloadPluginFile:file title:title
                versionNumber:version[@"version_number"] ?: @""
                compatibilityConfirmed:filtered];
        });
    }] resume];
}

- (NSString *)sha512OfFile:(NSString *)path {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return nil;
    CC_SHA512_CTX ctx;
    CC_SHA512_Init(&ctx);
    while (YES) {
        NSData *chunk = [fh readDataOfLength:1 << 20];
        if (!chunk.length) break;
        CC_SHA512_Update(&ctx, chunk.bytes, (CC_LONG)chunk.length);
    }
    [fh closeFile];
    unsigned char digest[CC_SHA512_DIGEST_LENGTH];
    CC_SHA512_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA512_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

- (void)downloadPluginFile:(NSDictionary *)file title:(NSString *)title
    versionNumber:(NSString *)versionNumber compatibilityConfirmed:(BOOL)confirmed {
    NSString *filename = file[@"filename"];
    NSString *url = file[@"url"];
    NSString *expectedSHA512 = file[@"hashes"][@"sha512"];
    NSString *expectedSHA256 = file[@"hashes"][@"sha256"];
    if (!filename.length || !url.length) {
        self.busy = NO;
        [self setStatus:[NSString stringWithFormat:@"%@: ダウンロード情報が読めませんでした", title]];
        return;
    }
    [self setStatus:[NSString stringWithFormat:@"%@ %@ をダウンロード中…", title, versionNumber]];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:url]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.busy = NO;
            NSString *dest = [[strongSelf pluginsDirectory]
                stringByAppendingPathComponent:filename];
            NSString *tmp = [dest stringByAppendingString:@".tmp"];
            BOOL ok = NO;
            if (!error && data.length && [data writeToFile:tmp atomically:YES]) {
                BOOL hashOK = YES;
                if (expectedSHA512.length)
                    hashOK = [[strongSelf sha512OfFile:tmp]
                        isEqualToString:expectedSHA512.lowercaseString];
                else if (expectedSHA256.length)
                    hashOK = [[strongSelf sha256OfFile:tmp]
                        isEqualToString:expectedSHA256.lowercaseString];
                if (hashOK) {
                    [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
                    // Reinstalling also re-enables a disabled copy of the same jar.
                    [NSFileManager.defaultManager removeItemAtPath:
                        [dest stringByAppendingString:@".disabled"] error:nil];
                    ok = [NSFileManager.defaultManager moveItemAtPath:tmp toPath:dest error:nil];
                }
            }
            if (!ok) [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
            NSLog(@"[MinecraftServer] plugin install %@: %@", filename, ok ? @"OK" : @"FAILED");
            [strongSelf setStatus:ok
                ? [NSString stringWithFormat:
                    @"%@（%@）をインストールしました（ハッシュ検証済み）。%@次回起動時に反映されます",
                    filename, versionNumber,
                    confirmed ? @"" : @"注意: Paper対応バージョン未確認の最新版です。"]
                : [NSString stringWithFormat:@"%@ のインストール失敗%@",
                    title, error ? [NSString stringWithFormat:@"（%@）",
                        error.localizedDescription] : @"（検証エラー）"]];
            [strongSelf reloadInstalled];
        });
    }] resume];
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
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// Geyser/Floodgate spigot jars are not on Modrinth (Floodgate there is
// Fabric/NeoForge only), so fetch the official GeyserMC download API and
// verify the published SHA-256.
- (void)installFromGeyserMC:(NSString *)project title:(NSString *)title {
    if (self.busy) return;
    self.busy = YES;
    [self setStatus:[NSString stringWithFormat:@"%@ を公式GeyserMCから確認中…", title]];
    NSString *base = [NSString stringWithFormat:
        @"https://download.geysermc.org/v2/projects/%@", project];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:base]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *versions = [json isKindOfClass:NSDictionary.class] ? json[@"versions"] : nil;
        NSString *version = [versions isKindOfClass:NSArray.class] ? versions.lastObject : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!version.length) {
                strongSelf.busy = NO;
                [strongSelf setStatus:[NSString stringWithFormat:
                    @"%@: 公式APIからバージョンが取得できませんでした", title]];
                return;
            }
            [strongSelf fetchGeyserMCBuilds:base version:version title:title];
        });
    }] resume];
}

- (void)fetchGeyserMCBuilds:(NSString *)base version:(NSString *)version title:(NSString *)title {
    NSString *url = [NSString stringWithFormat:@"%@/versions/%@", base, version];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:url]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *builds = [json isKindOfClass:NSDictionary.class] ? json[@"builds"] : nil;
        NSNumber *build = [builds isKindOfClass:NSArray.class] ? builds.lastObject : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!build) {
                strongSelf.busy = NO;
                [strongSelf setStatus:[NSString stringWithFormat:
                    @"%@: 公式APIからビルドが取得できませんでした", title]];
                return;
            }
            [strongSelf fetchGeyserMCDownload:base version:version build:build title:title];
        });
    }] resume];
}

- (void)fetchGeyserMCDownload:(NSString *)base version:(NSString *)version
    build:(NSNumber *)build title:(NSString *)title {
    NSString *url = [NSString stringWithFormat:@"%@/versions/%@/builds/%@", base, version, build];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:[self modrinthRequest:url]
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *dl = [json isKindOfClass:NSDictionary.class]
            ? json[@"downloads"][@"spigot"] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PluginManagerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (![dl isKindOfClass:NSDictionary.class] || !dl[@"name"]) {
                strongSelf.busy = NO;
                [strongSelf setStatus:[NSString stringWithFormat:
                    @"%@: spigot版jarが公式APIにありませんでした", title]];
                return;
            }
            NSDictionary *file = @{
                @"filename": dl[@"name"],
                @"url": [NSString stringWithFormat:@"%@/downloads/spigot", url],
                @"hashes": @{@"sha256": dl[@"sha256"] ?: @""},
            };
            [strongSelf downloadPluginFile:file title:title
                versionNumber:[NSString stringWithFormat:@"%@ (build %@)", version, build]
                compatibilityConfirmed:YES];
        });
    }] resume];
}

@end
