// Standalone Minecraft (Paper) server UI for this fork of Amethyst-iOS.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerViewController.h"
#import "PluginManagerViewController.h"
#import "JavaGUIViewController.h"
#import "utils.h"
#import <CommonCrypto/CommonDigest.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#include <stdlib.h>
#include <unistd.h>

@interface ServerViewController () <NSURLSessionDownloadDelegate>
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) UILabel *lanLabel;
@property(nonatomic) UIButton *versionButton;
@property(nonatomic) UIButton *downloadButton;
@property(nonatomic) UIButton *startButton;
@property(nonatomic) UIButton *playitButton;
@property(nonatomic) UILabel *playitLabel;
@property(nonatomic) UIProgressView *progressView;
@property(nonatomic) NSArray<NSString *> *versions;
@property(nonatomic) NSString *selectedVersion;
@property(nonatomic) NSURLSessionDownloadTask *downloadTask;
@property(nonatomic) NSString *expectedSHA256;
@property(nonatomic) NSString *pendingJarName;
@end

@implementation ServerViewController

- (NSString *)serverDir {
    NSString *dir = [NSString stringWithFormat:@"%s/server", getenv("AME_HOME")];
    [NSFileManager.defaultManager createDirectoryAtPath:dir
        withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

- (NSString *)jarPathForVersion:(NSString *)version {
    // Keep the "-26." marker so JavaLauncher enforces Java 25 for Paper 26.x.
    return [[self serverDir] stringByAppendingPathComponent:
        [NSString stringWithFormat:@"paper-%@.jar", version]];
}

- (NSString *)lanAddress {
    struct ifaddrs *interfaces = NULL;
    NSString *address = nil;
    if (getifaddrs(&interfaces) == 0) {
        for (struct ifaddrs *ptr = interfaces; ptr; ptr = ptr->ifa_next) {
            if (ptr->ifa_addr && ptr->ifa_addr->sa_family == AF_INET &&
                (ptr->ifa_flags & IFF_UP) && !(ptr->ifa_flags & IFF_LOOPBACK)) {
                char buf[INET_ADDRSTRLEN];
                struct sockaddr_in *sin = (struct sockaddr_in *)ptr->ifa_addr;
                if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) {
                    address = @(buf);
                    if ([@(ptr->ifa_name) isEqualToString:@"en0"]) break;
                }
            }
        }
        freeifaddrs(interfaces);
    }
    return address;
}

- (UIButton *)makeButton:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    b.backgroundColor = color;
    b.layer.cornerRadius = 14;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintEqualToConstant:56].active = YES;
    return b;
}

- (UILabel *)makeLabel:(NSString *)text size:(CGFloat)size bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.textColor = UIColor.whiteColor;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.numberOfLines = 0;
    l.textAlignment = NSTextAlignmentCenter;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.05 green:0.09 blue:0.07 alpha:1];
    UIApplication.sharedApplication.idleTimerDisabled = YES;

    self.versions = @[@"1.21.11", @"1.21.4", @"26.2"];
    self.selectedVersion = [[NSUserDefaults standardUserDefaults] stringForKey:@"mcserver.version"] ?: @"1.21.11";
    // 26.2 hangs on the bundled 25.0.4-internal JRE (Paper pre-release
    // check); migrate stored selection to 1.21.11 once.
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"mcserver.migrated12111"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"mcserver.migrated12111"];
        if ([self.selectedVersion isEqualToString:@"26.2"]) self.selectedVersion = @"1.21.11";
    }
    if (![self.versions containsObject:self.selectedVersion]) self.selectedVersion = @"1.21.11";

    UILabel *title = [self makeLabel:@"マイクラサーバー" size:34 bold:YES];
    UILabel *subtitle = [self makeLabel:@"PaperサーバーをこのiPhoneで起動（前面表示中のみ稼働）" size:14 bold:NO];
    subtitle.textColor = [UIColor colorWithWhite:0.75 alpha:1];

    self.versionButton = [self makeButton:@"" color:[UIColor colorWithWhite:0.18 alpha:1]
        action:@selector(selectVersion)];
    self.downloadButton = [self makeButton:@"Paperをダウンロード / 更新"
        color:[UIColor colorWithRed:0.15 green:0.45 blue:0.25 alpha:1]
        action:@selector(downloadPaper)];
    self.startButton = [self makeButton:@"サーバー起動"
        color:[UIColor colorWithRed:0.20 green:0.65 blue:0.30 alpha:1]
        action:@selector(startServer)];
    self.playitButton = [self makeButton:@""
        color:[UIColor colorWithRed:0.35 green:0.25 blue:0.55 alpha:1]
        action:@selector(togglePlayit)];
    UIButton *pluginsButton = [self makeButton:@"プラグイン管理"
        color:[UIColor colorWithRed:0.15 green:0.35 blue:0.50 alpha:1]
        action:@selector(openPlugins)];
    UIButton *stopButton = [self makeButton:@"停止（アプリを終了）"
        color:[UIColor colorWithRed:0.55 green:0.20 blue:0.20 alpha:1]
        action:@selector(stopServer)];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.hidden = YES;

    self.statusLabel = [self makeLabel:@"" size:15 bold:NO];
    self.lanLabel = [self makeLabel:@"" size:17 bold:YES];
    self.lanLabel.userInteractionEnabled = YES;
    [self.lanLabel addGestureRecognizer:[[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(copyLANAddress)]];

    self.playitLabel = [self makeLabel:@"" size:13 bold:NO];
    self.playitLabel.textColor = [UIColor colorWithRed:0.75 green:0.85 blue:1 alpha:1];

    UILabel *note = [self makeLabel:
        @"参加方法: 同じWi-FiのJava版から上のアドレスで接続\n"
         "playit有効時は公式プラグインがJVM内で動き、公開アドレスがコンソールに出ます\n"
         "初回はコンソールのclaimリンクを開いてplayit.ggアカウントと連携してください\n"
         "JIT有効化（StikDebug）＋開発証明書系の署名が必要です\n"
         "Based on Amethyst-iOS (GPL-3.0)" size:12 bold:NO];
    note.textColor = [UIColor colorWithWhite:0.6 alpha:1];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        title, subtitle, self.versionButton, self.downloadButton,
        self.progressView, self.playitButton, pluginsButton, self.startButton, stopButton,
        self.statusLabel, self.lanLabel, self.playitLabel, note]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-48],
    ]];
    [self refreshStatus];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshStatus];
}

- (void)refreshStatus {
    [self.versionButton setTitle:[NSString stringWithFormat:@"Paper %@（タップで変更）", self.selectedVersion]
        forState:UIControlStateNormal];
    NSString *jar = [self jarPathForVersion:self.selectedVersion];
    BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:jar];
    self.statusLabel.text = exists
        ? [NSString stringWithFormat:@"Paper %@ ダウンロード済み。起動できます", self.selectedVersion]
        : [NSString stringWithFormat:@"Paper %@ は未ダウンロードです", self.selectedVersion];
    NSString *ip = [self lanAddress];
    self.lanLabel.text = ip
        ? [NSString stringWithFormat:@"LANアドレス: %@:25565（タップでコピー）", ip]
        : @"LANアドレス: Wi-Fi未接続";
    BOOL playit = [self playitEnabled];
    [self.playitButton setTitle:playit
        ? @"playit.gg公開: ON（タップでOFF）"
        : @"playit.gg公開: OFF（タップでON）"
        forState:UIControlStateNormal];
    BOOL pluginExists = [NSFileManager.defaultManager fileExistsAtPath:[self playitPluginPath]];
    self.playitLabel.text = !playit
        ? @"playit: 無効（LAN内のみ）"
        : pluginExists
            ? @"playit: 公式プラグイン導入済み。起動後コンソールに公開アドレス／claimリンクが出ます"
            : @"playit: 起動時に公式プラグイン（v0.2.0）を自動ダウンロードします";
}

- (BOOL)playitEnabled {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![defaults objectForKey:@"mcserver.playit"]) return YES;
    return [defaults boolForKey:@"mcserver.playit"];
}

- (void)togglePlayit {
    [[NSUserDefaults standardUserDefaults] setBool:![self playitEnabled]
        forKey:@"mcserver.playit"];
    [self refreshStatus];
}

- (NSString *)playitPluginPath {
    NSString *pluginsDir = [[self serverDir] stringByAppendingPathComponent:@"plugins"];
    [NSFileManager.defaultManager createDirectoryAtPath:pluginsDir
        withIntermediateDirectories:YES attributes:nil error:nil];
    return [pluginsDir stringByAppendingPathComponent:@"playit-minecraft-plugin.jar"];
}

// The playit agent binary cannot exec on iOS, so use the official
// playit-minecraft-plugin (pure Java, runs inside the Paper JVM).
// Pinned release + SHA-256 verified before install.
- (void)ensurePlayitPlugin:(void (^)(BOOL ok))completion {
    static NSString *const kURL =
        @"https://github.com/playit-cloud/playit-minecraft-plugin/releases/download/v0.2.0/playit-minecraft-plugin.jar";
    static NSString *const kSHA256 =
        @"317b0311f8e9e9de25fd883ced8ff7c06845bbba56ca96b0ad0141358ae5fe88";
    NSString *dest = [self playitPluginPath];
    if ([NSFileManager.defaultManager fileExistsAtPath:dest] &&
        [[self sha256OfFile:dest] isEqualToString:kSHA256]) {
        completion(YES);
        return;
    }
    self.statusLabel.text = @"playit公式プラグインをダウンロード中…";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kURL]];
    [req setValue:@"MinecraftServer-iOS (github.com/aiueohyou/Amethyst-iOS)"
        forHTTPHeaderField:@"User-Agent"];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ServerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            NSString *tmp = [dest stringByAppendingString:@".tmp"];
            BOOL ok = NO;
            if (!error && data.length && [data writeToFile:tmp atomically:YES] &&
                [[strongSelf sha256OfFile:tmp] isEqualToString:kSHA256]) {
                [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
                ok = [NSFileManager.defaultManager moveItemAtPath:tmp toPath:dest error:nil];
            }
            if (!ok) [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
            NSLog(@"[MinecraftServer] playit plugin install: %@", ok ? @"OK" : @"FAILED");
            completion(ok);
        });
    }] resume];
}

- (void)openPlugins {
    PluginManagerViewController *vc = [[PluginManagerViewController alloc]
        initWithStyle:UITableViewStyleGrouped];
    vc.pluginsDir = [[self serverDir] stringByAppendingPathComponent:@"plugins"];
    vc.paperVersion = self.selectedVersion;
    UINavigationController *nav = [[UINavigationController alloc]
        initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)copyLANAddress {
    NSString *ip = [self lanAddress];
    if (ip) {
        UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"%@:25565", ip];
        self.statusLabel.text = @"アドレスをコピーしました";
    }
}

- (void)selectVersion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Paperバージョン"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *v in self.versions) {
        [alert addAction:[UIAlertAction actionWithTitle:v style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                self.selectedVersion = v;
                [[NSUserDefaults standardUserDefaults] setObject:v forKey:@"mcserver.version"];
                [self refreshStatus];
            }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel
        handler:^(UIAlertAction *action) {
            self.statusLabel.text = @"起動をキャンセルしました（JIT未有効化）";
        }]];
    alert.popoverPresentationController.sourceView = self.versionButton;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setBusy:(BOOL)busy {
    self.downloadButton.enabled = !busy;
    self.startButton.enabled = !busy;
    self.versionButton.enabled = !busy;
    self.playitButton.enabled = !busy;
    self.progressView.hidden = !busy;
    if (!busy) self.progressView.progress = 0;
}

- (void)downloadPaper {
    [self setBusy:YES];
    self.statusLabel.text = @"最新ビルドを確認中…";
    NSString *urlString = [NSString stringWithFormat:
        @"https://fill.papermc.io/v3/projects/paper/versions/%@/builds", self.selectedVersion];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    [req setValue:@"MinecraftServer-iOS (github.com/aiueohyou/Amethyst-iOS)" forHTTPHeaderField:@"User-Agent"];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ServerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSDictionary *best = nil;
            if ([json isKindOfClass:NSArray.class]) {
                for (NSDictionary *build in json) {
                    if (![build isKindOfClass:NSDictionary.class]) continue;
                    if ([build[@"channel"] isEqualToString:@"STABLE"] &&
                        (!best || [build[@"id"] intValue] > [best[@"id"] intValue])) {
                        best = build;
                    }
                }
                if (!best && [json count]) best = [(NSArray *)json firstObject];
            }
            NSDictionary *dl = best[@"downloads"][@"server:default"];
            NSString *url = dl[@"url"];
            if (error || !url) {
                [self setBusy:NO];
                strongSelf.statusLabel.text = [NSString stringWithFormat:@"取得失敗: %@",
                    error.localizedDescription ?: @"ビルド情報が読めませんでした"];
                return;
            }
            strongSelf.expectedSHA256 = dl[@"checksums"][@"sha256"];
            strongSelf.pendingJarName = dl[@"name"];
            strongSelf.statusLabel.text = [NSString stringWithFormat:@"%@ をダウンロード中…", dl[@"name"]];
            NSURLSession *session = [NSURLSession sessionWithConfiguration:
                NSURLSessionConfiguration.defaultSessionConfiguration delegate:strongSelf delegateQueue:nil];
            strongSelf.downloadTask = [session downloadTaskWithURL:[NSURL URLWithString:url]];
            [strongSelf.downloadTask resume];
        });
    }] resume];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)total
    totalBytesExpectedToWrite:(int64_t)expected {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (expected > 0) self.progressView.progress = (float)total / (float)expected;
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
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didFinishDownloadingToURL:(NSURL *)location {
    NSString *tmp = [location.path stringByAppendingString:@".jar"];
    [NSFileManager.defaultManager moveItemAtPath:location.path toPath:tmp error:nil];
    NSString *dest = [self jarPathForVersion:self.selectedVersion];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self setBusy:NO];
        if (self.expectedSHA256.length &&
            ![[self sha256OfFile:tmp] isEqualToString:self.expectedSHA256.lowercaseString]) {
            [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
            self.statusLabel.text = @"SHA-256が一致しません。もう一度ダウンロードしてください";
            return;
        }
        [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
        NSError *error = nil;
        [NSFileManager.defaultManager moveItemAtPath:tmp toPath:dest error:&error];
        self.statusLabel.text = error
            ? [NSString stringWithFormat:@"保存失敗: %@", error.localizedDescription]
            : [NSString stringWithFormat:@"%@ のダウンロード完了", self.pendingJarName];
        [self refreshStatus];
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    didCompleteWithError:(NSError *)error {
    if (error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setBusy:NO];
            self.statusLabel.text = [NSString stringWithFormat:@"ダウンロード失敗: %@",
                error.localizedDescription];
        });
    }
}

- (void)invokeAfterJITEnabled:(void (^)(void))handler {
    if (isJITEnabled(false)) {
        self.statusLabel.text = @"JIT有効。JVMを起動中…";
        handler();
        return;
    }
    self.statusLabel.text = @"JIT有効化待ち… StikDebugで有効化してください";
    if (@available(iOS 17.4, *)) {
        NSString *scriptDataString = @"";
        NSData *scriptData = [NSData dataWithContentsOfFile:
            [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"UniversalJIT26.js"]];
        if (scriptData) {
            scriptDataString = [@"&script-data=" stringByAppendingString:
                [scriptData base64EncodedStringWithOptions:0]];
        }
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:
            @"stikjit://enable-jit?bundle-id=%@&pid=%d%@",
            NSBundle.mainBundle.bundleIdentifier, getpid(), scriptDataString]];
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"JIT有効化待ち"
        message:@"StikDebugでJITを有効化してください。\n有効化できたら自動で起動します。\n"
                 "（ESignの企業証明書ではJITが効かない場合があります。"
                 "SideStore/AltStore等の開発証明書系で署名してください）"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (int i = 0; i < 600 && !isJITEnabled(false); i++) usleep(200 * 1000);
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL enabled = isJITEnabled(false);
            [alert dismissViewControllerAnimated:YES completion:^{
                if (enabled) {
                    self.statusLabel.text = @"JIT有効。JVMを起動中…";
                    handler();
                } else if (![self.statusLabel.text containsString:@"キャンセル"]) {
                    self.statusLabel.text =
                        @"エラー: JITを有効化できませんでした。署名（AltStore等の開発証明書系）と"
                         "StikDebugのスクリプト割り当て（universal.js）を確認してください";
                }
            }];
        });
    });
}

- (void)startServer {
    NSString *jar = [self jarPathForVersion:self.selectedVersion];
    if (![NSFileManager.defaultManager fileExistsAtPath:jar]) {
        self.statusLabel.text = @"先にPaperをダウンロードしてください";
        return;
    }
    if ([self playitEnabled]) {
        __weak typeof(self) weakSelf = self;
        [self ensurePlayitPlugin:^(BOOL ok) {
            ServerViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!ok) {
                strongSelf.statusLabel.text =
                    @"playitプラグイン取得失敗。LANのみで起動します";
            }
            [strongSelf launchJVMWithJar:jar];
        }];
        return;
    }
    [self launchJVMWithJar:jar];
}

- (void)launchJVMWithJar:(NSString *)jar {
    [self invokeAfterJITEnabled:^{
        JavaGUIViewController *vc = [[JavaGUIViewController alloc] init];
        vc.filepath = jar;
        if (!vc.requiredJavaVersion) {
            self.statusLabel.text = @"jarが読めませんでした。再ダウンロードしてください";
            return;
        }
        vc.modalPresentationStyle = UIModalPresentationFullScreen;
        self.statusLabel.text = @"JVM起動中… コンソールにログが流れます";
        NSLog(@"[MinecraftServer] JVM起動中: %@ (LAN: %@)", jar, [self lanAddress]);
        [self presentViewController:vc animated:YES completion:^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC),
                dispatch_get_main_queue(), ^{
                if ([vc respondsToSelector:@selector(showLogOutput)]) {
                    [vc performSelector:@selector(showLogOutput)];
                }
            });
        }];
    }];
}

- (void)stopServer {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"停止しますか？"
        message:@"JVMは同一プロセスで再起動できないため、アプリを終了します。ワールドは保存されます。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"終了" style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { exit(0); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
