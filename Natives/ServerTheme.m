// Shared dark/emerald theme for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.
#import "ServerTheme.h"
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdlib.h>

static UIColor *MCHexColor(unsigned int rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:alpha];
}

UIColor *MCBackgroundColor(void)     { return MCHexColor(0x0B0F0E, 1.0); }
UIColor *MCCardColor(void)           { return MCHexColor(0x161D1B, 1.0); }
UIColor *MCCardBorderColor(void)     { return [UIColor.whiteColor colorWithAlphaComponent:0.08]; }
UIColor *MCAccentColor(void)         { return MCHexColor(0x10B981, 1.0); }
UIColor *MCAccentDimColor(void)      { return MCHexColor(0x34D399, 1.0); }
UIColor *MCTextPrimaryColor(void)    { return UIColor.whiteColor; }
UIColor *MCTextSecondaryColor(void)  { return [UIColor.whiteColor colorWithAlphaComponent:0.60]; }
UIColor *MCDangerColor(void)         { return MCHexColor(0xF87171, 1.0); }
UIColor *MCWarningColor(void)        { return MCHexColor(0xFBBF24, 1.0); }

UIView *MCMakeCard(void) {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = MCCardColor();
    card.layer.cornerRadius = 16;
    card.layer.borderWidth = 1;
    card.layer.borderColor = MCCardBorderColor().CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    return card;
}

UILabel *MCMakeLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color ?: MCTextPrimaryColor();
    label.numberOfLines = 0;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    return label;
}

UILabel *MCMakeSectionLabel(NSString *text) {
    UILabel *label = MCMakeLabel(text, 13, UIFontWeightSemibold, MCTextSecondaryColor());
    label.numberOfLines = 1;
    return label;
}

UIButton *MCMakeCompactButton(NSString *title, NSString *symbolName,
    UIColor *background, UIColor *foreground, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.layer.cornerRadius = 12;
    button.clipsToBounds = YES;
    UIImage *image = symbolName.length
        ? [UIImage systemImageNamed:symbolName] : nil;
    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
        config.title = title;
        config.image = image;
        config.imagePadding = 6;
        config.cornerStyle = UIButtonConfigurationCornerStyleFixed;
        config.background.backgroundColor = background ?: MCCardColor();
        config.background.cornerRadius = 12;
        config.baseForegroundColor = foreground ?: MCTextPrimaryColor();
        config.titleTextAttributesTransformer =
            ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attrs) {
                NSMutableDictionary *m = [attrs mutableCopy];
                m[NSFontAttributeName] = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
                return m;
            };
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
        button.configuration = config;
    } else {
        button.backgroundColor = background ?: MCCardColor();
        [button setTitle:title forState:UIControlStateNormal];
        [button setTitleColor:foreground ?: MCTextPrimaryColor()
                     forState:UIControlStateNormal];
        [button setImage:image forState:UIControlStateNormal];
        button.tintColor = foreground ?: MCTextPrimaryColor();
        button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
        button.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
        button.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    }
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    if (target && action) {
        [button addTarget:target action:action
         forControlEvents:UIControlEventTouchUpInside];
    }
    return button;
}

void MCApplyNavigationStyle(UINavigationController *nav) {
    if (!nav) return;
    UINavigationBar *bar = nav.navigationBar;
    bar.tintColor = MCAccentDimColor();
    bar.barTintColor = MCBackgroundColor();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: MCTextPrimaryColor() };
    bar.largeTitleTextAttributes = @{ NSForegroundColorAttributeName: MCTextPrimaryColor() };
    bar.translucent = NO;
    nav.view.backgroundColor = MCBackgroundColor();
    if (@available(iOS 15.0, *)) {
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = MCBackgroundColor();
        appearance.shadowColor = MCCardBorderColor();
        appearance.titleTextAttributes =
            @{ NSForegroundColorAttributeName: MCTextPrimaryColor() };
        appearance.largeTitleTextAttributes =
            @{ NSForegroundColorAttributeName: MCTextPrimaryColor() };
        bar.standardAppearance = appearance;
        bar.scrollEdgeAppearance = appearance;
        bar.compactAppearance = appearance;
    }
}

void MCApplyTabBarStyle(UITabBar *tabBar) {
    if (!tabBar) return;
    tabBar.tintColor = MCAccentDimColor();
    tabBar.unselectedItemTintColor = [UIColor.whiteColor colorWithAlphaComponent:0.45];
    tabBar.barTintColor = MCBackgroundColor();
    tabBar.translucent = NO;
    if (@available(iOS 15.0, *)) {
        UITabBarAppearance *appearance = [[UITabBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = MCBackgroundColor();
        appearance.shadowColor = MCCardBorderColor();
        UITabBarItemAppearance *item = appearance.stackedLayoutAppearance;
        item.normal.iconColor = [UIColor.whiteColor colorWithAlphaComponent:0.45];
        item.normal.titleTextAttributes =
            @{ NSForegroundColorAttributeName:
               [UIColor.whiteColor colorWithAlphaComponent:0.45] };
        item.selected.iconColor = MCAccentDimColor();
        item.selected.titleTextAttributes =
            @{ NSForegroundColorAttributeName: MCAccentDimColor() };
        tabBar.standardAppearance = appearance;
        tabBar.scrollEdgeAppearance = appearance;
    }
}

NSString *MCFormatBytes(long long bytes) {
    if (bytes < 1024) return [NSString stringWithFormat:@"%lld B", bytes];
    double value = (double)bytes;
    NSArray<NSString *> *units = @[@"KB", @"MB", @"GB", @"TB"];
    NSUInteger i = 0;
    do {
        value /= 1024.0;
        if (value < 1024.0 || i == units.count - 1) break;
        i++;
    } while (YES);
    return [NSString stringWithFormat:@"%.1f %@", value, units[i]];
}

NSString *MCFormatUptime(NSTimeInterval seconds) {
    if (seconds < 0) seconds = 0;
    long long total = (long long)seconds;
    long long days = total / 86400;
    long long h = (total % 86400) / 3600;
    long long m = (total % 3600) / 60;
    long long s = total % 60;
    if (days > 0) {
        return [NSString stringWithFormat:@"%lld日 %lld:%02lld:%02lld", days, h, m, s];
    }
    return [NSString stringWithFormat:@"%lld:%02lld:%02lld", h, m, s];
}

NSString *MCServerDir(void) {
    const char *home = getenv("AME_HOME");
    NSString *base = home ? @(home) : NSHomeDirectory();
    NSString *dir = [base stringByAppendingPathComponent:@"server"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:nil];
    return dir;
}

NSString *MCLANAddress(void) {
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

long long MCDirectorySize(NSString *path) {
    if (!path.length) return 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (!attrs) return 0;
    if (![attrs[NSFileType] isEqualToString:NSFileTypeDirectory]) {
        return (long long)[attrs[NSFileSize] unsignedLongLongValue];
    }
    long long total = 0;
    NSDirectoryEnumerator<NSString *> *enumerator =
        [fm enumeratorAtPath:path];
    for (NSString *sub in enumerator) {
        NSString *full = [path stringByAppendingPathComponent:sub];
        NSDictionary *subAttrs = [fm attributesOfItemAtPath:full error:nil];
        if ([subAttrs[NSFileType] isEqualToString:NSFileTypeRegular]) {
            total += (long long)[subAttrs[NSFileSize] unsignedLongLongValue];
        }
    }
    return total;
}
