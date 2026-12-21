// Standalone Minecraft (Paper) server UI for this fork of Amethyst-iOS.
// Home tab: status card, connection card, quick actions.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerViewController.h"
#import "ServerTheme.h"
#import "ServerState.h"
#import "ServerTabBarController.h"
#import "ServerManager.h"
#import "ServerListViewController.h"
#import "ConsoleViewController.h"
#import "JavaGUIViewController.h"
#import "utils.h"
#import <CommonCrypto/CommonDigest.h>
#import <mach/mach.h>
#include <stdlib.h>
#include <unistd.h>


// Small line chart for measured metrics history (real samples only;
// -1 values are gaps). Draws nothing but a baseline when empty.
@interface MCChartView : UIView
@property(nonatomic, copy) NSArray<NSNumber *> *values;
@property(nonatomic) double maxValue;      // <=0 = auto (min 1)
@property(nonatomic, strong) UIColor *lineColor;
@end

@implementation MCChartView
- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = UIColor.clearColor;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self.heightAnchor constraintEqualToConstant:44].active = YES;
    }
    return self;
}
- (void)setValues:(NSArray<NSNumber *> *)values {
    _values = [values copy];
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat w = rect.size.width, h = rect.size.height;
    // Baseline + mid gridline.
    [MCCardBorderColor() setStroke];
    CGContextSetLineWidth(ctx, 1);
    CGContextMoveToPoint(ctx, 0, h - 1);
    CGContextAddLineToPoint(ctx, w, h - 1);
    CGContextMoveToPoint(ctx, 0, h / 2);
    CGContextAddLineToPoint(ctx, w, h / 2);
    CGContextStrokePath(ctx);
    if (self.values.count < 2) return;
    double maxV = self.maxValue;
    if (maxV <= 0) {
        maxV = 1;
        for (NSNumber *n in self.values) {
            if (n.doubleValue > maxV) maxV = n.doubleValue;
        }
        maxV *= 1.15;
    }
    UIColor *color = self.lineColor ?: MCAccentColor();
    // Filled area under the line.
    UIBezierPath *fill = [UIBezierPath bezierPath];
    UIBezierPath *line = [UIBezierPath bezierPath];
    BOOL started = NO;
    NSUInteger count = self.values.count;
    for (NSUInteger i = 0; i < count; i++) {
        double v = self.values[i].doubleValue;
        CGFloat x = w * (CGFloat)i / (CGFloat)(count - 1);
        if (v < 0) { started = NO; continue; }
        double ratio = v / maxV;
        if (ratio > 1) ratio = 1;
        CGFloat y = (h - 4) * (1 - (CGFloat)ratio) + 2;
        if (!started) {
            [line moveToPoint:CGPointMake(x, y)];
            [fill moveToPoint:CGPointMake(x, h - 1)];
            [fill addLineToPoint:CGPointMake(x, y)];
            started = YES;
        } else {
            [line addLineToPoint:CGPointMake(x, y)];
            [fill addLineToPoint:CGPointMake(x, y)];
        }
        if (i == count - 1 || self.values[i + 1].doubleValue < 0) {
            [fill addLineToPoint:CGPointMake(x, h - 1)];
            [fill closePath];
        }
    }
    [[color colorWithAlphaComponent:0.18] setFill];
    [fill fill];
    [color setStroke];
    line.lineWidth = 2;
    line.lineJoinStyle = kCGLineJoinRound;
    [line stroke];
}
@end

@interface ServerViewController () <NSURLSessionDownloadDelegate>
@property(nonatomic) UILabel *serverNameLabel;
@property(nonatomic) UILabel *badgeLabel;
@property(nonatomic) UIView *statusDot;
@property(nonatomic) UILabel *stateLabel;
@property(nonatomic) UILabel *versionLabel;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) UILabel *uptimeLabel;
@property(nonatomic) UILabel *cpuLabel;
@property(nonatomic) UILabel *memoryLabel;
@property(nonatomic) UILabel *lanValueLabel;
@property(nonatomic) UILabel *playitValueLabel;
@property(nonatomic) UILabel *playitLabel;
@property(nonatomic) UIButton *versionButton;
@property(nonatomic) UIButton *downloadButton;
@property(nonatomic) UIButton *startButton;
@property(nonatomic) UIButton *stopButton;
@property(nonatomic) UIButton *playitButton;
@property(nonatomic) UIProgressView *progressView;
@property(nonatomic) NSArray<NSString *> *versions;
@property(nonatomic) NSString *selectedVersion;
@property(nonatomic) NSURLSessionDownloadTask *downloadTask;
@property(nonatomic) NSString *expectedSHA256;
@property(nonatomic) NSString *pendingJarName;
@property(nonatomic) NSTimer *statsTimer;
@property(nonatomic) MCChartView *cpuChart;
@property(nonatomic) MCChartView *tpsChart;
@property(nonatomic) MCChartView *playersChart;
@property(nonatomic) MCChartView *memoryChart;
@property(nonatomic) UILabel *cpuChartValue;
@property(nonatomic) UILabel *tpsChartValue;
@property(nonatomic) UILabel *playersChartValue;
@property(nonatomic) UILabel *memoryChartValue;
@property(nonatomic) UILabel *chartsNote;
@property(nonatomic) UIButton *lanEyeButton;
@property(nonatomic) UIButton *playitEyeButton;
@property(nonatomic) BOOL lanAddressVisible;
@property(nonatomic) BOOL playitAddressVisible;
@end

@implementation ServerViewController

- (NSString *)serverDir { return MCServerDir(); }

- (NSString *)jarPathForVersion:(NSString *)version {
    // Keep the "-26." marker so JavaLauncher enforces Java 25 for Paper 26.x.
    return [[self serverDir] stringByAppendingPathComponent:
        [NSString stringWithFormat:@"paper-%@.jar", version]];
}

- (NSString *)lanAddress { return MCLANAddress(); }

#pragma mark - Layout helpers

- (UIStackView *)stack:(NSArray<UIView *> *)views spacing:(CGFloat)spacing {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = spacing;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    return s;
}

- (UIStackView *)row:(NSArray<UIView *> *)views spacing:(CGFloat)spacing {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = UILayoutConstraintAxisHorizontal;
    s.spacing = spacing;
    s.alignment = UIStackViewAlignmentCenter;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    return s;
}

- (UIView *)cardWithContent:(UIView *)content {
    UIView *card = MCMakeCard();
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16]
    ]];
    return card;
}

- (UIView *)statColumn:(NSString *)title value:(UILabel *)value {
    UILabel *t = MCMakeLabel(title, 11, UIFontWeightSemibold, MCTextSecondaryColor());
    t.textAlignment = NSTextAlignmentCenter;
    value.textAlignment = NSTextAlignmentCenter;
    return [self stack:@[t, value] spacing:2];
}

- (UIButton *)quickButton:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *b = MCMakeCompactButton(title, symbol, MCCardColor(), MCTextPrimaryColor(), self, action);
    b.layer.borderWidth = 1;
    b.layer.borderColor = MCCardBorderColor().CGColor;
    [b.heightAnchor constraintEqualToConstant:64].active = YES;
    return b;
}


- (UIView *)chartRow:(NSString *)title
               chart:(MCChartView *)chart
               value:(UILabel *)value {
    UILabel *t = MCMakeLabel(title, 12, UIFontWeightSemibold,
                             MCTextSecondaryColor());
    value.textAlignment = NSTextAlignmentRight;
    UIStackView *head = [self row:@[t, value] spacing:8];
    return [self stack:@[head, chart] spacing:2];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MCBackgroundColor();
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    BOOL keepAwake = [[NSUserDefaults standardUserDefaults] objectForKey:@"mcserver.keepAwake"]
        ? [[NSUserDefaults standardUserDefaults] boolForKey:@"mcserver.keepAwake"] : YES;
    UIApplication.sharedApplication.idleTimerDisabled = keepAwake;

    self.versions = @[@"1.21.11", @"1.21.4", @"26.2"];
    self.selectedVersion = ServerManager.shared.activeVersion;
    // 26.2 hangs on the bundled 25.0.4-internal JRE (Paper pre-release
    // check); migrate stored selection to 1.21.11 once.
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"mcserver.migrated12111"]) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"mcserver.migrated12111"];
        if ([self.selectedVersion isEqualToString:@"26.2"]) {
            self.selectedVersion = @"1.21.11";
            [ServerManager.shared setActiveVersion:self.selectedVersion];
        }
    }
    if (![self.versions containsObject:self.selectedVersion]) self.selectedVersion = @"1.21.11";

    // Header
    UILabel *builder = MCMakeLabel(@"Minecraft Server Builder", 13, UIFontWeightBold, MCAccentColor());
    self.serverNameLabel = MCMakeLabel(
        ServerManager.shared.activeServer[MCServerKeyName] ?: @"マイクラサーバー",
        26, UIFontWeightBold, MCTextPrimaryColor());
    self.serverNameLabel.numberOfLines = 1;
    self.serverNameLabel.adjustsFontSizeToFitWidth = YES;
    self.serverNameLabel.minimumScaleFactor = 0.7;
    self.badgeLabel = MCMakeLabel(@"停止中", 12, UIFontWeightBold, MCTextSecondaryColor());
    self.badgeLabel.backgroundColor = MCCardColor();
    self.badgeLabel.layer.cornerRadius = 10;
    self.badgeLabel.layer.masksToBounds = YES;
    self.badgeLabel.textAlignment = NSTextAlignmentCenter;
    [self.badgeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:64].active = YES;
    [self.badgeLabel.heightAnchor constraintEqualToConstant:24].active = YES;
    UIButton *settingsButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [settingsButton setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    settingsButton.tintColor = MCTextSecondaryColor();
    [settingsButton addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [settingsButton.widthAnchor constraintEqualToConstant:36].active = YES;
    [settingsButton.heightAnchor constraintEqualToConstant:36].active = YES;
    UIStackView *headerText = [self stack:@[builder, self.serverNameLabel] spacing:2];
    UIStackView *header = [self row:@[headerText, self.badgeLabel, settingsButton] spacing:10];
    header.alignment = UIStackViewAlignmentCenter;

    UIButton *serverListButton = MCMakeCompactButton(@"サーバー一覧",
        @"server.rack", MCCardColor(), MCTextPrimaryColor(), self,
        @selector(openServerList));
    serverListButton.layer.borderWidth = 1;
    serverListButton.layer.borderColor = MCCardBorderColor().CGColor;

    // Main card
    self.statusDot = [[UIView alloc] init];
    self.statusDot.backgroundColor = MCTextSecondaryColor();
    self.statusDot.layer.cornerRadius = 5;
    self.statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statusDot.widthAnchor constraintEqualToConstant:10].active = YES;
    [self.statusDot.heightAnchor constraintEqualToConstant:10].active = YES;
    self.stateLabel = MCMakeLabel(@"停止中", 17, UIFontWeightBold, MCTextPrimaryColor());
    UIStackView *stateRow = [self row:@[self.statusDot, self.stateLabel] spacing:8];

    self.versionLabel = MCMakeLabel(@"", 15, UIFontWeightSemibold, MCTextPrimaryColor());
    self.versionButton = MCMakeCompactButton(@"変更", @"arrow.left.arrow.right",
        MCCardBorderColor(), MCTextPrimaryColor(), self, @selector(selectVersion));
    [self.versionButton.widthAnchor constraintEqualToConstant:92].active = YES;
    UIStackView *versionRow = [self row:@[self.versionLabel, self.versionButton] spacing:10];

    self.downloadButton = MCMakeCompactButton(@"Paperをダウンロード / 更新", @"arrow.down.circle.fill",
        MCAccentDimColor(), MCAccentColor(), self, @selector(downloadPaper));
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.progressTintColor = MCAccentColor();
    self.progressView.hidden = YES;
    self.statusLabel = MCMakeLabel(@"", 13, UIFontWeightRegular, MCTextSecondaryColor());
    self.statusLabel.numberOfLines = 0;

    self.startButton = MCMakeCompactButton(@"起動", @"play.fill",
        MCAccentColor(), UIColor.blackColor, self, @selector(startServer));
    self.stopButton = MCMakeCompactButton(@"停止", @"stop.fill",
        [MCDangerColor() colorWithAlphaComponent:0.18], MCDangerColor(), self, @selector(stopServer));
    UIStackView *powerRow = [self row:@[self.startButton, self.stopButton] spacing:10];
    powerRow.distribution = UIStackViewDistributionFillEqually;

    self.uptimeLabel = MCMakeLabel(@"--:--:--", 16, UIFontWeightBold, MCTextPrimaryColor());
    self.cpuLabel = MCMakeLabel(@"--%", 16, UIFontWeightBold, MCTextPrimaryColor());
    self.memoryLabel = MCMakeLabel(@"-- MB", 16, UIFontWeightBold, MCTextPrimaryColor());
    UIStackView *statsRow = [self row:@[
        [self statColumn:@"稼働時間" value:self.uptimeLabel],
        [self statColumn:@"CPU使用率" value:self.cpuLabel],
        [self statColumn:@"メモリ" value:self.memoryLabel]] spacing:8];
    statsRow.distribution = UIStackViewDistributionFillEqually;

    UIView *mainCard = [self cardWithContent:[self stack:@[
        stateRow, versionRow, self.downloadButton, self.progressView,
        self.statusLabel, powerRow, statsRow] spacing:14]];

    // Metrics graphs card (CPU / TPS / players / memory, real samples)
    self.cpuChart = [[MCChartView alloc] init];
    self.cpuChart.lineColor = MCAccentColor();
    self.tpsChart = [[MCChartView alloc] init];
    self.tpsChart.lineColor = [UIColor colorWithRed:0.35 green:0.75 blue:1.0 alpha:1];
    self.tpsChart.maxValue = 20;
    self.playersChart = [[MCChartView alloc] init];
    self.playersChart.lineColor = MCWarningColor();
    self.memoryChart = [[MCChartView alloc] init];
    self.memoryChart.lineColor = [UIColor colorWithRed:0.75 green:0.55 blue:1.0 alpha:1];
    self.cpuChartValue = MCMakeLabel(@"--%", 13, UIFontWeightBold, MCTextPrimaryColor());
    self.tpsChartValue = MCMakeLabel(@"--", 13, UIFontWeightBold, MCTextPrimaryColor());
    self.playersChartValue = MCMakeLabel(@"--人", 13, UIFontWeightBold, MCTextPrimaryColor());
    self.memoryChartValue = MCMakeLabel(@"--", 13, UIFontWeightBold, MCTextPrimaryColor());
    self.chartsNote = MCMakeLabel(@"サーバー停止中（起動するとグラフが表示されます）",
        12, UIFontWeightRegular, MCTextSecondaryColor());
    UIView *chartsCard = [self cardWithContent:[self stack:@[
        MCMakeSectionLabel(@"グラフ（直近6分）"),
        [self chartRow:@"CPU使用率" chart:self.cpuChart value:self.cpuChartValue],
        [self chartRow:@"TPS" chart:self.tpsChart value:self.tpsChartValue],
        [self chartRow:@"プレイヤー人数" chart:self.playersChart value:self.playersChartValue],
        [self chartRow:@"メモリ" chart:self.memoryChart value:self.memoryChartValue],
        self.chartsNote] spacing:10]];

    // Connection card
    UILabel *connTitle = MCMakeSectionLabel(@"接続情報");
    // Addresses are masked by default (eye toggle to reveal), so the
    // home screen can be shown/recorded without leaking them.
    self.lanAddressVisible = NO;
    self.playitAddressVisible = NO;
    self.lanValueLabel = MCMakeLabel(@"", 15, UIFontWeightSemibold, MCTextPrimaryColor());
    UIButton *copyLAN = MCMakeCompactButton(@"コピー", @"doc.on.doc",
        MCCardBorderColor(), MCTextPrimaryColor(), self, @selector(copyLANAddress));
    [copyLAN.widthAnchor constraintEqualToConstant:96].active = YES;
    UILabel *lanTitle = MCMakeLabel(@"LAN", 12, UIFontWeightSemibold, MCTextSecondaryColor());
    self.lanEyeButton = MCMakeCompactButton(@"", @"eye.slash",
        MCCardBorderColor(), MCTextPrimaryColor(), self,
        @selector(toggleLANAddress));
    self.lanEyeButton.accessibilityLabel = @"LANアドレスの表示切替";
    [self.lanEyeButton.widthAnchor constraintEqualToConstant:52].active = YES;
    UIStackView *lanRow = [self row:@[[self stack:@[lanTitle, self.lanValueLabel] spacing:2], self.lanEyeButton, copyLAN] spacing:10];

    self.playitValueLabel = MCMakeLabel(@"", 15, UIFontWeightSemibold, MCTextPrimaryColor());
    self.playitValueLabel.numberOfLines = 0;
    UIButton *copyPlayit = MCMakeCompactButton(@"コピー", @"doc.on.doc",
        MCCardBorderColor(), MCTextPrimaryColor(), self, @selector(copyPlayitAddress));
    [copyPlayit.widthAnchor constraintEqualToConstant:96].active = YES;
    UILabel *playitTitle = MCMakeLabel(@"Playit.gg 公開アドレス", 12, UIFontWeightSemibold, MCTextSecondaryColor());
    self.playitEyeButton = MCMakeCompactButton(@"", @"eye.slash",
        MCCardBorderColor(), MCTextPrimaryColor(), self,
        @selector(togglePlayitAddress));
    self.playitEyeButton.accessibilityLabel = @"公開アドレスの表示切替";
    [self.playitEyeButton.widthAnchor constraintEqualToConstant:52].active = YES;
    UIStackView *playitRow = [self row:@[[self stack:@[playitTitle, self.playitValueLabel] spacing:2], self.playitEyeButton, copyPlayit] spacing:10];

    self.playitButton = MCMakeCompactButton(@"", @"globe",
        MCCardBorderColor(), MCTextPrimaryColor(), self, @selector(togglePlayit));
    self.playitLabel = MCMakeLabel(@"", 12, UIFontWeightRegular, MCTextSecondaryColor());
    self.playitLabel.numberOfLines = 0;
    UIView *connCard = [self cardWithContent:[self stack:@[
        connTitle, lanRow, playitRow, self.playitButton, self.playitLabel] spacing:12]];

    // Quick actions
    UILabel *quickTitle = MCMakeSectionLabel(@"クイック操作");
    UIStackView *quickRow1 = [self row:@[
        [self quickButton:@"コンソール" symbol:@"terminal.fill" action:@selector(openConsole)],
        [self quickButton:@"プラグイン" symbol:@"puzzlepiece.extension.fill" action:@selector(openPluginsQuick)],
        [self quickButton:@"ファイル" symbol:@"folder.fill" action:@selector(openFiles)]] spacing:10];
    quickRow1.distribution = UIStackViewDistributionFillEqually;
    UIStackView *quickRow2 = [self row:@[
        [self quickButton:@"ワールド" symbol:@"globe.asia.australia.fill" action:@selector(openWorlds)],
        [self quickButton:@"バックアップ" symbol:@"archivebox.fill" action:@selector(openBackups)],
        [self quickButton:@"プレイヤー" symbol:@"person.2.fill" action:@selector(openPlayers)]] spacing:10];
    quickRow2.distribution = UIStackViewDistributionFillEqually;

    UILabel *note = MCMakeLabel(
        @"前面表示中のみ稼働します。playit初回はコンソールのclaimリンクを"
         "PC等の別端末で開いて連携してください（アプリを離れるとサーバーが止まります）。\n"
         "JIT有効化（StikDebug）＋開発証明書系の署名が必要です。\n"
         "Based on Amethyst-iOS (GPL-3.0)", 12, UIFontWeightRegular, MCTextSecondaryColor());
    note.numberOfLines = 0;

    UIStackView *stack = [self stack:@[header, serverListButton, mainCard, chartsCard, connCard, quickTitle, quickRow1, quickRow2, note] spacing:16];
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshStatus)
        name:MCServerStateChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
        selector:@selector(activeServerChanged)
            name:MCActiveServerChangedNotification object:nil];
    [self refreshStatus];
    [self updateStats];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    NSString *stored = ServerManager.shared.activeVersion;
    if ([self.versions containsObject:stored]) self.selectedVersion = stored;
    [self refreshStatus];
    [self.statsTimer invalidate];
    self.statsTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
        selector:@selector(updateStats) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.statsTimer invalidate];
    self.statsTimer = nil;
}

#pragma mark - Status / stats

- (void)refreshStatus {
    ServerState *state = ServerState.shared;
    NSString *name = ServerManager.shared.activeServer[MCServerKeyName];
    self.serverNameLabel.text = name.length ? name : @"マイクラサーバー";
    self.versionLabel.text = [NSString stringWithFormat:@"Paper %@", self.selectedVersion];
    NSString *jar = [self jarPathForVersion:self.selectedVersion];
    BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:jar];
    if (!state.jvmStarted) {
        self.statusLabel.text = exists
            ? [NSString stringWithFormat:@"Paper %@ ダウンロード済み。起動できます", self.selectedVersion]
            : [NSString stringWithFormat:@"Paper %@ は未ダウンロードです", self.selectedVersion];
    }
    NSString *badge = state.serverReady ? @"稼働中" : (state.jvmStarted ? @"起動中" : @"停止中");
    self.badgeLabel.text = badge;
    self.stateLabel.text = state.serverReady ? @"サーバー稼働中"
        : (state.jvmStarted ? @"サーバー起動中…" : @"サーバー停止中");
    UIColor *dot = state.serverReady ? MCAccentColor()
        : (state.jvmStarted ? MCWarningColor() : MCTextSecondaryColor());
    [UIView animateWithDuration:0.25 animations:^{ self.statusDot.backgroundColor = dot; }];
    self.badgeLabel.textColor = state.serverReady ? MCAccentColor() : MCTextSecondaryColor();
    [self.startButton setTitle:state.jvmStarted ? @"コンソール" : @"起動" forState:UIControlStateNormal];

    NSString *ip = [self lanAddress];
    self.lanValueLabel.text = !ip ? @"Wi-Fi未接続"
        : self.lanAddressVisible
            ? [NSString stringWithFormat:@"%@:25565", ip]
            : @"••••••••••••";
    if (state.playitAddress.length) {
        self.playitValueLabel.text = self.playitAddressVisible
            ? state.playitAddress : @"••••••••••••";
    } else if (state.claimURL.length) {
        self.playitValueLabel.text = @"claim待ち（コンソールのリンクを開く）";
    } else {
        self.playitValueLabel.text = [self playitEnabled] ? @"未取得（起動後に表示）" : @"無効";
    }
    BOOL playit = [self playitEnabled];
    [self.playitButton setTitle:playit ? @"playit.gg公開: ON" : @"playit.gg公開: OFF"
        forState:UIControlStateNormal];
    BOOL pluginExists = [NSFileManager.defaultManager fileExistsAtPath:[self playitPluginPath]];
    self.playitLabel.text = !playit
        ? @"playit: 無効（LAN内のみ）"
        : pluginExists
            ? @"playit: 公式プラグイン導入済み。公開アドレス／claimリンクはコンソールに出ます"
            : @"playit: 起動時に公式プラグイン（v0.2.0）を自動ダウンロードします";
}

- (void)updateStats {
    ServerState *state = ServerState.shared;
    if (state.jvmStarted && state.startDate) {
        self.uptimeLabel.text = MCFormatUptime(-state.startDate.timeIntervalSinceNow);
    } else {
        self.uptimeLabel.text = @"--:--:--";
    }
    // Resident memory of this process (includes the JVM).
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
        self.memoryLabel.text = MCFormatBytes((long long)info.resident_size);
    }
    // CPU: sum of thread cpu_usage (100% = 1 core).
    thread_act_array_t threads;
    mach_msg_type_number_t threadCount = 0;
    if (task_threads(mach_task_self(), &threads, &threadCount) == KERN_SUCCESS) {
        double total = 0;
        for (mach_msg_type_number_t i = 0; i < threadCount; i++) {
            thread_basic_info_data_t tinfo;
            mach_msg_type_number_t tcount = THREAD_BASIC_INFO_COUNT;
            if (thread_info(threads[i], THREAD_BASIC_INFO, (thread_info_t)&tinfo, &tcount) == KERN_SUCCESS &&
                !(tinfo.flags & TH_FLAGS_IDLE)) {
                total += (double)tinfo.cpu_usage / TH_USAGE_SCALE;
            }
            mach_port_deallocate(mach_task_self(), threads[i]);
        }
        vm_deallocate(mach_task_self(), (vm_address_t)threads, threadCount * sizeof(thread_t));
        self.cpuLabel.text = [NSString stringWithFormat:@"%.0f%%", total * 100.0];
    }
    [self refreshCharts];
}

- (void)refreshCharts {
    ServerState *state = ServerState.shared;
    NSArray<NSDictionary *> *history = state.metricsHistory;
    if (!state.jvmStarted || !history.count) {
        self.cpuChart.values = @[];
        self.tpsChart.values = @[];
        self.playersChart.values = @[];
        self.memoryChart.values = @[];
        self.cpuChartValue.text = @"--%";
        self.tpsChartValue.text = @"--";
        self.playersChartValue.text = @"--人";
        self.memoryChartValue.text = @"--";
        self.chartsNote.text = state.jvmStarted
            ? @"計測中…"
            : @"サーバー停止中（起動するとグラフが表示されます）";
        return;
    }
    NSMutableArray *cpu = [NSMutableArray array];
    NSMutableArray *tps = [NSMutableArray array];
    NSMutableArray *players = [NSMutableArray array];
    NSMutableArray *mem = [NSMutableArray array];
    for (NSDictionary *sample in history) {
        [cpu addObject:sample[@"cpu"]];
        [tps addObject:sample[@"tps"]];
        [players addObject:sample[@"players"]];
        [mem addObject:@([sample[@"mem"] doubleValue] / 1073741824.0)];
    }
    self.cpuChart.values = cpu;
    self.tpsChart.values = tps;
    self.playersChart.values = players;
    self.memoryChart.values = mem;
    self.cpuChartValue.text =
        [NSString stringWithFormat:@"%.0f%%", state.latestCPUPercent];
    self.tpsChartValue.text = state.latestTPS
        ? [NSString stringWithFormat:@"%.1f / 20", state.latestTPS.doubleValue]
        : (state.serverReady ? @"取得中…" : @"起動中…");
    if (state.latestPlayerCount >= 0) {
        self.playersChartValue.text = state.maxPlayers > 0
            ? [NSString stringWithFormat:@"%ld / %ld人",
                (long)state.latestPlayerCount, (long)state.maxPlayers]
            : [NSString stringWithFormat:@"%ld人",
                (long)state.latestPlayerCount];
    } else {
        self.playersChartValue.text = state.serverReady ? @"取得中…" : @"--人";
    }
    self.memoryChartValue.text = MCFormatBytes(state.latestMemoryBytes);
    self.chartsNote.text = state.serverReady
        ? @"TPS・人数は15秒ごとに自動取得（コンソールには表示されません）"
        : @"起動中… TPS・人数は起動完了後に表示されます";
}

#pragma mark - Navigation

- (ServerTabBarController *)serverTabBar {
    UIViewController *vc = self.parentViewController;
    while (vc && ![vc isKindOfClass:ServerTabBarController.class]) vc = vc.parentViewController;
    return (ServerTabBarController *)vc;
}
- (void)openConsole { [self.serverTabBar showConsole]; }
- (void)openPluginsQuick { [self.serverTabBar openManageSection:@"plugins"]; }
- (void)openWorlds { [self.serverTabBar openManageSection:@"worlds"]; }
- (void)openBackups { [self.serverTabBar openManageSection:@"backups"]; }
- (void)openPlayers { [self.serverTabBar openManageSection:@"players"]; }
- (void)openFiles { self.tabBarController.selectedIndex = 3; }
- (void)openSettings { self.tabBarController.selectedIndex = 4; }
- (void)openServerList {
    ServerListViewController *vc = [[ServerListViewController alloc] init];
    [self.navigationController setNavigationBarHidden:NO animated:YES];
    [self.navigationController pushViewController:vc animated:YES];
}
- (void)activeServerChanged {
    NSString *version = ServerManager.shared.activeVersion;
    if ([self.versions containsObject:version]) {
        self.selectedVersion = version;
    }
    [self refreshStatus];
}

- (void)updateEyeIcon:(UIButton *)button visible:(BOOL)visible {
    NSString *symbol = visible ? @"eye" : @"eye.slash";
    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config = button.configuration;
        config.image = [UIImage systemImageNamed:symbol];
        button.configuration = config;
    } else {
        [button setImage:[UIImage systemImageNamed:symbol]
                forState:UIControlStateNormal];
    }
}

- (void)toggleLANAddress {
    self.lanAddressVisible = !self.lanAddressVisible;
    [self updateEyeIcon:self.lanEyeButton visible:self.lanAddressVisible];
    [self refreshStatus];
}

- (void)togglePlayitAddress {
    self.playitAddressVisible = !self.playitAddressVisible;
    [self updateEyeIcon:self.playitEyeButton
                visible:self.playitAddressVisible];
    [self refreshStatus];
}

- (void)copyLANAddress {
    NSString *ip = [self lanAddress];
    if (ip) {
        UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"%@:25565", ip];
        self.statusLabel.text = @"LANアドレスをコピーしました";
    }
}

- (void)copyPlayitAddress {
    NSString *addr = ServerState.shared.playitAddress;
    if (addr.length) {
        UIPasteboard.generalPasteboard.string = addr;
        self.statusLabel.text = @"playit公開アドレスをコピーしました";
    } else {
        self.statusLabel.text = @"playit公開アドレスはまだ取得できていません";
    }
}

- (void)selectVersion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Paperバージョン"
        message:@"26.2は同梱Javaの版数チェックで起動できない場合があります"
        preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *v in self.versions) {
        [alert addAction:[UIAlertAction actionWithTitle:v style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                self.selectedVersion = v;
                [ServerManager.shared setActiveVersion:v];
                [self refreshStatus];
            }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
    alert.popoverPresentationController.sourceView = self.versionButton;
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)playitEnabled {
    return ServerManager.shared.activePlayitEnabled;
}

- (void)togglePlayit {
    [ServerManager.shared setActivePlayitEnabled:![self playitEnabled]];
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
    if (ServerState.shared.jvmStarted) {
        [self openConsole];
        return;
    }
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
        vc.embeddedConsoleMode = YES;
        if (!vc.requiredJavaVersion) {
            self.statusLabel.text = @"jarが読めませんでした。再ダウンロードしてください";
            return;
        }
        // Console commands go through a stdin pipe into the JVM.
        [ServerState.shared prepareStdinPipe];
        ServerState.shared.jvmStarted = YES;
        ServerState.shared.startDate = [NSDate date];
        self.statusLabel.text = @"JVM起動中… コンソールにログが流れます";
        NSLog(@"[MinecraftServer] JVM起動中: %@ (LAN: %@)", jar, [self lanAddress]);
        ServerTabBarController *tabs = [self serverTabBar];
        [tabs.consoleVC embedJavaGUI:vc];
        [tabs showConsole];
        [self refreshStatus];
    }];
}

- (void)stopServer {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"サーバーを停止しますか？"
        message:@"JVMは同一プロセスで再起動できないため、アプリを終了します。ワールドは保存されます。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"停止して終了" style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) {
            // Ask Paper to save/stop cleanly first when possible.
            [ServerState.shared sendCommand:@"stop"];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC),
                dispatch_get_main_queue(), ^{ exit(0); });
        }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
