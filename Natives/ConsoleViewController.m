// Terminal-style console tab: live log tail, search, command input.
// GPL-3.0; see LICENSE in the repository root.
#import "ConsoleViewController.h"
#import "JavaGUIViewController.h"
#import "ServerState.h"
#import "ServerTheme.h"
#import <CoreImage/CoreImage.h>
#include <stdlib.h>

static const NSUInteger kMaxLogLines = 3000;
static const unsigned long long kInitialTailBytes = 128 * 1024;

@interface ConsoleViewController () <UITableViewDataSource, UITableViewDelegate,
                                     UISearchBarDelegate, UITextFieldDelegate>
@property(nonatomic, strong) JavaGUIViewController *javaGUI;
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, strong) UISearchBar *searchBar;
@property(nonatomic, strong) UIView *bannerView;
@property(nonatomic, strong) UILabel *bannerLabel;
@property(nonatomic, strong) UIButton *bannerButton;
@property(nonatomic, strong) UIButton *bannerCopyButton;
@property(nonatomic, strong) UIButton *bannerEyeButton;
@property(nonatomic) BOOL bannerAddressVisible;
@property(nonatomic, strong) UIImageView *bannerQRView;
@property(nonatomic, strong) UIView *commandBar;
@property(nonatomic, strong) UITextField *commandField;
@property(nonatomic, strong) UILabel *toastLabel;
@property(nonatomic, strong) NSMutableArray<NSString *> *lines;
@property(nonatomic, copy) NSString *searchText;
@property(nonatomic, strong) NSTimer *pollTimer;
@property(nonatomic) unsigned long long fileOffset;
@property(nonatomic) BOOL initialLoadDone;
@property(nonatomic) BOOL autoscrollEnabled;
@property(nonatomic, strong) NSLayoutConstraint *commandBarBottom;
@property(nonatomic, strong) NSLayoutConstraint *bannerHeight;
@property(nonatomic, strong) NSLayoutConstraint *bannerLabelLeadingNoQR;
@property(nonatomic, strong) NSLayoutConstraint *bannerLabelLeadingWithQR;
@property(nonatomic, strong) UIBarButtonItem *autoscrollItem;
@end

@implementation ConsoleViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"コンソール";
    self.view.backgroundColor =
        [UIColor colorWithRed:0x05 / 255.0 green:0x08 / 255.0
                         blue:0x07 / 255.0 alpha:1.0];
    self.lines = [NSMutableArray array];
    self.autoscrollEnabled = YES;
    self.fileOffset = 0;
    self.initialLoadDone = NO;

    [self setupSearchBar];
    [self setupTableView];
    [self setupBanner];
    [self setupCommandBar];
    [self setupToast];
    [self setupNavigationItems];

    [NSNotificationCenter.defaultCenter
        addObserver:self selector:@selector(stateChanged:)
               name:MCServerStateChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter
        addObserver:self selector:@selector(keyboardWillChange:)
               name:UIKeyboardWillChangeFrameNotification object:nil];
    [self updateBanner];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_pollTimer invalidate];
}

- (BOOL)prefersStatusBarHidden { return NO; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self pollLogFile];
    if (!self.pollTimer) {
        self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                          target:self
                                                        selector:@selector(pollLogFile)
                                                        userInfo:nil
                                                         repeats:YES];
    }
    [self updateBanner];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    [self.view endEditing:YES];
}

#pragma mark - Setup

- (void)setupSearchBar {
    self.searchBar = [[UISearchBar alloc] init];
    self.searchBar.placeholder = @"ログを検索";
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.barTintColor = MCBackgroundColor();
    self.searchBar.tintColor = MCAccentDimColor();
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    if (@available(iOS 13.0, *)) {
        self.searchBar.searchTextField.textColor = MCTextPrimaryColor();
        self.searchBar.searchTextField.backgroundColor = MCCardColor();
    }
    if (@available(iOS 13.0, *)) {
        self.searchBar.searchTextField.inputAccessoryView =
            [self keyboardDismissAccessory];
    }
    [self.view addSubview:self.searchBar];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.searchBar.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
}

- (void)setupTableView {
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero
                                                  style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.estimatedRowHeight = 16;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.tableView registerClass:UITableViewCell.class
           forCellReuseIdentifier:@"log"];
    [self.view addSubview:self.tableView];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
}

- (void)setupBanner {
    self.bannerView = MCMakeCard();
    self.bannerView.hidden = YES;
    self.bannerHeight =
        [self.bannerView.heightAnchor constraintEqualToConstant:0];
    self.bannerHeight.active = YES;
    self.bannerLabel = MCMakeLabel(@"", 13, UIFontWeightMedium,
                                   MCTextPrimaryColor());
    self.bannerLabel.numberOfLines = 2;
    self.bannerLabel.textAlignment = NSTextAlignmentLeft;
    self.bannerLabel.adjustsFontSizeToFitWidth = YES;
    self.bannerLabel.minimumScaleFactor = 0.7;
    self.bannerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.bannerButton = MCMakeCompactButton(@"開く", @"link",
        MCAccentColor(), UIColor.whiteColor, self, @selector(bannerTapped));
    self.bannerCopyButton = MCMakeCompactButton(@"コピー", @"doc.on.doc",
        MCCardBorderColor(), MCTextPrimaryColor(), self, @selector(bannerCopyTapped));
    // Claim QR so the link can be opened on another device without
    // leaving the app (leaving suspends the server). Runtime only;
    // the claim code is never stored by the app.
    self.bannerAddressVisible = NO;
    self.bannerEyeButton = MCMakeCompactButton(@"", @"eye.slash",
        MCCardBorderColor(), MCTextPrimaryColor(), self,
        @selector(toggleBannerAddress));
    self.bannerEyeButton.accessibilityLabel = @"公開アドレスの表示切替";
    self.bannerEyeButton.hidden = YES;
    [self.bannerEyeButton.widthAnchor constraintEqualToConstant:52].active = YES;
    self.bannerQRView = [[UIImageView alloc] init];
    self.bannerQRView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bannerQRView.backgroundColor = UIColor.whiteColor;
    self.bannerQRView.layer.cornerRadius = 8;
    self.bannerQRView.layer.masksToBounds = YES;
    self.bannerQRView.hidden = YES;
    [self.bannerView addSubview:self.bannerQRView];
    [self.bannerView addSubview:self.bannerLabel];
    [self.bannerView addSubview:self.bannerButton];
    [self.bannerView addSubview:self.bannerCopyButton];
    [self.bannerView addSubview:self.bannerEyeButton];
    [self.view addSubview:self.bannerView];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.bannerView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [self.bannerView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [self.bannerQRView.leadingAnchor constraintEqualToAnchor:self.bannerView.leadingAnchor constant:12],
        [self.bannerQRView.centerYAnchor constraintEqualToAnchor:self.bannerView.centerYAnchor],
        [self.bannerQRView.widthAnchor constraintEqualToConstant:84],
        [self.bannerQRView.heightAnchor constraintEqualToConstant:84],
        [self.bannerLabel.trailingAnchor constraintEqualToAnchor:self.bannerEyeButton.leadingAnchor constant:-8],
        [self.bannerEyeButton.trailingAnchor constraintEqualToAnchor:self.bannerButton.leadingAnchor constant:-8],
        [self.bannerEyeButton.centerYAnchor constraintEqualToAnchor:self.bannerView.centerYAnchor],
        [self.bannerButton.trailingAnchor constraintEqualToAnchor:self.bannerView.trailingAnchor constant:-8],
        [self.bannerCopyButton.trailingAnchor constraintEqualToAnchor:self.bannerView.trailingAnchor constant:-8],
        [self.bannerButton.topAnchor constraintEqualToAnchor:self.bannerView.topAnchor constant:8],
        [self.bannerCopyButton.topAnchor constraintEqualToAnchor:self.bannerButton.bottomAnchor constant:8],
        [self.bannerCopyButton.bottomAnchor constraintEqualToAnchor:self.bannerView.bottomAnchor constant:-8],
        [self.bannerButton.widthAnchor constraintEqualToConstant:120],
        [self.bannerCopyButton.widthAnchor constraintEqualToConstant:120]
    ]];
    self.bannerLabelLeadingNoQR =
        [self.bannerLabel.leadingAnchor constraintEqualToAnchor:self.bannerView.leadingAnchor constant:12];
    self.bannerLabelLeadingWithQR =
        [self.bannerLabel.leadingAnchor constraintEqualToAnchor:self.bannerQRView.trailingAnchor constant:12];
    self.bannerLabelLeadingNoQR.active = YES;
    // Lower priority so the height-0 (hidden) state can collapse the banner.
    NSLayoutConstraint *labelTop =
        [self.bannerLabel.topAnchor constraintEqualToAnchor:self.bannerView.topAnchor constant:8];
    NSLayoutConstraint *labelBottom =
        [self.bannerLabel.bottomAnchor constraintEqualToAnchor:self.bannerView.bottomAnchor constant:-8];
    labelTop.priority = UILayoutPriorityDefaultHigh;
    labelBottom.priority = UILayoutPriorityDefaultHigh;
    labelTop.active = YES;
    labelBottom.active = YES;
}

- (void)setupCommandBar {
    self.commandBar = [[UIView alloc] init];
    self.commandBar.backgroundColor = MCBackgroundColor();
    self.commandBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.commandBar];

    // Quick command chips.
    UIScrollView *chipsScroll = [[UIScrollView alloc] init];
    chipsScroll.showsHorizontalScrollIndicator = NO;
    chipsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.commandBar addSubview:chipsScroll];
    UIStackView *chips = [[UIStackView alloc] init];
    chips.axis = UILayoutConstraintAxisHorizontal;
    chips.spacing = 8;
    chips.translatesAutoresizingMaskIntoConstraints = NO;
    [chipsScroll addSubview:chips];
    for (NSString *cmd in @[@"tps", @"mspt", @"list", @"save-all",
                            @"time set day", @"weather clear"]) {
        UIButton *chip = MCMakeCompactButton(cmd, nil, MCCardColor(),
            MCAccentDimColor(), self, @selector(chipTapped:));
        chip.accessibilityIdentifier = cmd;
        [chips addArrangedSubview:chip];
    }

    self.commandField = [[UITextField alloc] init];
    self.commandField.placeholder = @"コマンドを入力（例: tps）";
    self.commandField.font = [UIFont fontWithName:@"Menlo" size:14]
        ?: [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.commandField.textColor = MCTextPrimaryColor();
    self.commandField.backgroundColor = MCCardColor();
    self.commandField.layer.cornerRadius = 12;
    self.commandField.layer.borderWidth = 1;
    self.commandField.layer.borderColor = MCCardBorderColor().CGColor;
    self.commandField.returnKeyType = UIReturnKeySend;
    self.commandField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.commandField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.commandField.delegate = self;
    self.commandField.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    self.commandField.leftView = pad;
    self.commandField.leftViewMode = UITextFieldViewModeAlways;
    [self.commandBar addSubview:self.commandField];

    UIButton *send = MCMakeCompactButton(@"送信", @"paperplane.fill",
        MCAccentColor(), UIColor.whiteColor, self, @selector(sendTapped));
    [self.commandBar addSubview:send];

    UIButton *dismissKeyboard = MCMakeCompactButton(@"",
        @"keyboard.chevron.compact.down", MCCardColor(),
        MCTextPrimaryColor(), self, @selector(dismissKeyboard));
    dismissKeyboard.accessibilityLabel = @"キーボードを下げる";
    [dismissKeyboard.widthAnchor constraintEqualToConstant:52].active = YES;
    [self.commandBar addSubview:dismissKeyboard];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    self.commandBarBottom =
        [self.commandBar.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.commandBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.commandBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        self.commandBarBottom,
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.bannerView.topAnchor constant:-8],
        [self.bannerView.bottomAnchor constraintEqualToAnchor:self.commandBar.topAnchor constant:-8],

        [chipsScroll.topAnchor constraintEqualToAnchor:self.commandBar.topAnchor constant:8],
        [chipsScroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [chipsScroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [chipsScroll.heightAnchor constraintEqualToConstant:44],
        [chips.topAnchor constraintEqualToAnchor:chipsScroll.topAnchor],
        [chips.bottomAnchor constraintEqualToAnchor:chipsScroll.bottomAnchor],
        [chips.leadingAnchor constraintEqualToAnchor:chipsScroll.leadingAnchor],
        [chips.trailingAnchor constraintEqualToAnchor:chipsScroll.trailingAnchor],
        [chips.heightAnchor constraintEqualToAnchor:chipsScroll.heightAnchor],

        [self.commandField.topAnchor constraintEqualToAnchor:chipsScroll.bottomAnchor constant:8],
        [self.commandField.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [self.commandField.heightAnchor constraintEqualToConstant:44],
        [self.commandField.bottomAnchor constraintEqualToAnchor:self.commandBar.bottomAnchor constant:-8],
        [dismissKeyboard.leadingAnchor constraintEqualToAnchor:self.commandField.trailingAnchor constant:8],
        [dismissKeyboard.centerYAnchor constraintEqualToAnchor:self.commandField.centerYAnchor],
        [send.leadingAnchor constraintEqualToAnchor:dismissKeyboard.trailingAnchor constant:8],
        [send.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [send.centerYAnchor constraintEqualToAnchor:self.commandField.centerYAnchor]
    ]];
}

- (void)setupToast {
    self.toastLabel = MCMakeLabel(@"", 13, UIFontWeightSemibold,
                                  MCTextPrimaryColor());
    self.toastLabel.backgroundColor =
        [MCCardColor() colorWithAlphaComponent:0.95];
    self.toastLabel.layer.cornerRadius = 10;
    self.toastLabel.clipsToBounds = YES;
    self.toastLabel.textAlignment = NSTextAlignmentCenter;
    self.toastLabel.alpha = 0;
    [self.view addSubview:self.toastLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.toastLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.toastLabel.bottomAnchor constraintEqualToAnchor:self.commandBar.topAnchor constant:-16],
        [self.toastLabel.widthAnchor constraintGreaterThanOrEqualToConstant:180],
        [self.toastLabel.heightAnchor constraintEqualToConstant:36]
    ]];
}

- (void)setupNavigationItems {
    self.autoscrollItem = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"arrow.down.to.line"]
                style:UIBarButtonItemStylePlain
               target:self action:@selector(toggleAutoscroll)];
    UIBarButtonItem *clear = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"trash"]
                style:UIBarButtonItemStylePlain
               target:self action:@selector(clearView)];
    UIBarButtonItem *share = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                style:UIBarButtonItemStylePlain
               target:self action:@selector(shareLog:)];
    self.navigationItem.rightBarButtonItems = @[share, clear, self.autoscrollItem];
}

#pragma mark - Java GUI embedding

- (void)embedJavaGUI:(JavaGUIViewController *)vc {
    if (!vc || self.javaGUI) return;
    self.javaGUI = vc;
    [self addChildViewController:vc];
    vc.view.frame = self.view.bounds;
    vc.view.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view insertSubview:vc.view atIndex:0];
    [vc didMoveToParentViewController:self];
}

#pragma mark - Log tailing

- (NSString *)logPath {
    const char *home = getenv("AME_HOME");
    NSString *base = home ? @(home) : NSHomeDirectory();
    return [base stringByAppendingPathComponent:@"latestlog.txt"];
}

- (void)pollLogFile {
    NSString *path = [self logPath];
    NSDictionary *attrs =
        [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (!attrs) return;
    unsigned long long size =
        [attrs[NSFileSize] unsignedLongLongValue];

    if (!self.initialLoadDone) {
        self.initialLoadDone = YES;
        self.fileOffset = size > kInitialTailBytes
            ? size - kInitialTailBytes : 0;
    }
    if (size < self.fileOffset) {  // truncated / rotated
        self.fileOffset = 0;
        [self.lines removeAllObjects];
        [self.tableView reloadData];
    }
    if (size == self.fileOffset) return;

    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) return;
    @try {
        [handle seekToFileOffset:self.fileOffset];
        NSData *data = [handle readDataToEndOfFile];
        self.fileOffset = size;
        if (!data.length) return;
        NSString *text = [[NSString alloc] initWithData:data
                                               encoding:NSUTF8StringEncoding];
        if (!text) {  // split multi-byte char at tail boundary; lossy fallback
            text = [[NSString alloc] initWithData:data
                                         encoding:NSISOLatin1StringEncoding];
        }
        if (!text.length) return;
        NSArray<NSString *> *newLines =
            [text componentsSeparatedByCharactersInSet:
                NSCharacterSet.newlineCharacterSet];
        NSMutableArray<NSString *> *added = [NSMutableArray array];
        for (NSString *line in newLines) {
            if (!line.length) continue;
            // Automatic TPS/list replies feed the graphs only.
            if ([[ServerState shared] ingestLogLine:line]) continue;
            [added addObject:line];
        }
        if (!added.count) return;
        [self appendLines:added];
    } @catch (NSException *e) {
        // File rotated mid-read; next poll recovers.
    } @finally {
        [handle closeFile];
    }
}

- (void)appendLines:(NSArray<NSString *> *)added {
    [self.lines addObjectsFromArray:added];
    BOOL trimmed = NO;
    if (self.lines.count > kMaxLogLines) {
        [self.lines removeObjectsInRange:
            NSMakeRange(0, self.lines.count - kMaxLogLines)];
        trimmed = YES;
    }
    if (trimmed || self.searchText.length) {
        [self.tableView reloadData];
    } else {
        NSInteger start = (NSInteger)self.lines.count - (NSInteger)added.count;
        NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
        for (NSInteger i = start; i < (NSInteger)self.lines.count; i++) {
            [paths addObject:[NSIndexPath indexPathForRow:i inSection:0]];
        }
        [self.tableView insertRowsAtIndexPaths:paths
                              withRowAnimation:UITableViewRowAnimationNone];
    }
    [self scrollToBottomIfNeeded];
}

- (void)scrollToBottomIfNeeded {
    if (!self.autoscrollEnabled || self.searchText.length) return;
    NSInteger count = [self visibleLines].count;
    if (count == 0) return;
    [self.tableView scrollToRowAtIndexPath:
        [NSIndexPath indexPathForRow:count - 1 inSection:0]
                          atScrollPosition:UITableViewScrollPositionBottom
                                  animated:NO];
}

- (NSArray<NSString *> *)visibleLines {
    if (!self.searchText.length) return self.lines;
    NSString *needle = self.searchText;
    NSPredicate *pred = [NSPredicate predicateWithBlock:
        ^BOOL(id evaluatedObject, NSDictionary *bindings) {
            return [(NSString *)evaluatedObject rangeOfString:needle
                                options:NSCaseInsensitiveSearch].location != NSNotFound;
        }];
    return [self.lines filteredArrayUsingPredicate:pred];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self visibleLines].count;
}

- (UIColor *)colorForLine:(NSString *)line {
    if ([line containsString:@"ERROR"] || [line containsString:@"SEVERE"]) {
        return MCDangerColor();
    }
    if ([line containsString:@"WARN"]) return MCWarningColor();
    if ([line containsString:@"playit.gg/claim/"]) {
        return [UIColor colorWithRed:0x7D / 255.0 green:0xD3 / 255.0
                                blue:0xFC / 255.0 alpha:1.0];
    }
    if ([line containsString:@"Done ("] ||
        [line containsString:@".tun.ply.gg"]) {
        return MCAccentDimColor();
    }
    if ([line hasPrefix:@"> "]) return MCAccentDimColor();
    if ([line containsString:@"[MinecraftServer]"] ||
        [line containsString:@"[PaperServer]"]) {
        return [MCAccentDimColor() colorWithAlphaComponent:0.75];
    }
    return [UIColor colorWithRed:0xD1 / 255.0 green:0xD5 / 255.0
                            blue:0xDB / 255.0 alpha:1.0];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell =
        [tableView dequeueReusableCellWithIdentifier:@"log"
                                        forIndexPath:indexPath];
    NSString *line = [self visibleLines][(NSUInteger)indexPath.row];
    cell.backgroundColor = UIColor.clearColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [UIFont fontWithName:@"Menlo" size:12]
        ?: [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.text = line;
    cell.textLabel.textColor = [self colorForLine:line];
    return cell;
}

- (void)tableView:(UITableView *)tableView
    didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *line = [self visibleLines][(NSUInteger)indexPath.row];
    UIPasteboard.generalPasteboard.string = line;
    [self showToast:@"コピーしました"];
}

#pragma mark - Search

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.searchText = searchText;
    [self.tableView reloadData];
    [self scrollToBottomIfNeeded];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Commands

- (void)sendCommand:(NSString *)command {
    NSString *cmd = [command stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!cmd.length) return;
    if ([[ServerState shared] sendCommand:cmd]) {
        [self appendLines:@[[NSString stringWithFormat:@"> %@", cmd]]];
    } else {
        [self showToast:@"サーバー未起動のため送信できません"];
    }
}

- (void)sendTapped {
    [self sendCommand:self.commandField.text];
    self.commandField.text = @"";
}

- (void)chipTapped:(UIButton *)sender {
    [self sendCommand:sender.accessibilityIdentifier];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self sendTapped];
    return YES;
}

#pragma mark - Toolbar actions

- (void)toggleAutoscroll {
    self.autoscrollEnabled = !self.autoscrollEnabled;
    self.autoscrollItem.image = [UIImage systemImageNamed:
        self.autoscrollEnabled ? @"arrow.down.to.line" : @"pause.fill"];
    [self showToast:self.autoscrollEnabled
        ? @"自動スクロール ON" : @"自動スクロール OFF"];
    [self scrollToBottomIfNeeded];
}

- (void)clearView {
    [self.lines removeAllObjects];
    [self.tableView reloadData];
    [self showToast:@"表示をクリアしました"];
}

- (void)shareLog:(UIBarButtonItem *)sender {
    NSString *path = [self logPath];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        [self showToast:@"ログファイルがありません"];
        return;
    }
    UIActivityViewController *activity = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:path]]
        applicationActivities:nil];
    activity.popoverPresentationController.barButtonItem = sender;
    [self presentViewController:activity animated:YES completion:nil];
}

#pragma mark - Banner / state

- (void)stateChanged:(NSNotification *)note {
    [self updateBanner];
}

- (void)updateBanner {
    ServerState *state = [ServerState shared];
    BOOL show = NO;
    if (state.playitAddress.length) {
        self.bannerLabel.text = [NSString stringWithFormat:
            @"公開アドレス:\n%@",
            self.bannerAddressVisible ? state.playitAddress
                                      : @"••••••••••••"];
        [self setBannerButtonTitle:@"コピー" symbol:@"doc.on.doc"];
        self.bannerQRView.hidden = YES;
        self.bannerLabelLeadingWithQR.active = NO;
        self.bannerLabelLeadingNoQR.active = YES;
        self.bannerCopyButton.hidden = YES;
        self.bannerEyeButton.hidden = NO;
        [self updateBannerEyeIcon];
        show = YES;
    } else if (state.claimURL.length) {
        self.bannerEyeButton.hidden = YES;
        self.bannerLabel.text = @"playit連携が未完了です\nQRを別端末で読み取ってください（アプリを離れるとサーバーが止まります）";
        [self setBannerButtonTitle:@"リンクを開く" symbol:@"link"];
        self.bannerQRView.image = [self qrImageForString:state.claimURL];
        self.bannerQRView.hidden = self.bannerQRView.image == nil;
        self.bannerLabelLeadingNoQR.active = self.bannerQRView.hidden;
        self.bannerLabelLeadingWithQR.active = !self.bannerQRView.hidden;
        self.bannerCopyButton.hidden = NO;
        show = YES;
    }
    self.bannerHeight.active = !show;
    if (self.bannerView.hidden == !show) return;
    self.bannerView.hidden = !show;
    [UIView animateWithDuration:0.25 animations:^{
        [self.view layoutIfNeeded];
    }];
}

- (void)setBannerButtonTitle:(NSString *)title symbol:(NSString *)symbol {
    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config = self.bannerButton.configuration;
        config.title = title;
        config.image = [UIImage systemImageNamed:symbol];
        self.bannerButton.configuration = config;
    } else {
        [self.bannerButton setTitle:title forState:UIControlStateNormal];
        [self.bannerButton setImage:[UIImage systemImageNamed:symbol]
                           forState:UIControlStateNormal];
    }
}

- (UIImage *)qrImageForString:(NSString *)string {
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:[string dataUsingEncoding:NSUTF8StringEncoding] forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *image = filter.outputImage;
    if (!image) return nil;
    CIImage *scaled = [image imageByApplyingTransform:CGAffineTransformMakeScale(8, 8)];
    return [UIImage imageWithCIImage:scaled];
}

- (void)bannerCopyTapped {
    ServerState *state = [ServerState shared];
    NSString *value = state.playitAddress.length ? state.playitAddress : state.claimURL;
    if (value.length) {
        UIPasteboard.generalPasteboard.string = value;
        [self showToast:@"コピーしました"];
    }
}

- (void)bannerTapped {
    ServerState *state = [ServerState shared];
    if (state.playitAddress.length) {
        UIPasteboard.generalPasteboard.string = state.playitAddress;
        [self showToast:@"アドレスをコピーしました"];
    } else if (state.claimURL.length) {
        NSURL *url = [NSURL URLWithString:state.claimURL];
        if (url) {
            [UIApplication.sharedApplication openURL:url options:@{}
                                   completionHandler:nil];
        }
    }
}

- (void)toggleBannerAddress {
    self.bannerAddressVisible = !self.bannerAddressVisible;
    [self updateBanner];
}

- (void)updateBannerEyeIcon {
    NSString *symbol = self.bannerAddressVisible ? @"eye" : @"eye.slash";
    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config = self.bannerEyeButton.configuration;
        config.image = [UIImage systemImageNamed:symbol];
        self.bannerEyeButton.configuration = config;
    } else {
        [self.bannerEyeButton setImage:[UIImage systemImageNamed:symbol]
                              forState:UIControlStateNormal];
    }
}

#pragma mark - Keyboard / toast

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (UIView *)keyboardDismissAccessory {
    UIToolbar *toolbar = [[UIToolbar alloc]
        initWithFrame:CGRectMake(0, 0, 0, 44)];
    toolbar.barStyle = UIBarStyleBlack;
    toolbar.translucent = YES;
    UIBarButtonItem *flex = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                             target:nil action:nil];
    UIBarButtonItem *dismiss = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"keyboard.chevron.compact.down"]
                style:UIBarButtonItemStylePlain
               target:self action:@selector(dismissKeyboard)];
    dismiss.accessibilityLabel = @"キーボードを下げる";
    toolbar.items = @[flex, dismiss];
    return toolbar;
}

- (void)keyboardWillChange:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    CGRect endFrame =
        [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval duration =
        [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGRect frameInView = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) -
                             CGRectGetMinY(frameInView));
    CGFloat safeBottom = self.view.safeAreaInsets.bottom;
    self.commandBarBottom.constant = -(MAX(0, overlap - safeBottom));
    [UIView animateWithDuration:duration animations:^{
        [self.view layoutIfNeeded];
    }];
    [self scrollToBottomIfNeeded];
}

- (void)showToast:(NSString *)message {
    self.toastLabel.text = message;
    [UIView animateWithDuration:0.2 animations:^{
        self.toastLabel.alpha = 1;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.3 delay:1.2
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{ self.toastLabel.alpha = 0; }
                         completion:nil];
    }];
}

@end
