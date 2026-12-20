// Shared dark/emerald theme for the standalone Minecraft server UI.
// GPL-3.0; see LICENSE in the repository root.
#import <UIKit/UIKit.h>

UIColor *MCBackgroundColor(void);   // near-black charcoal
UIColor *MCCardColor(void);
UIColor *MCCardBorderColor(void);
UIColor *MCAccentColor(void);       // emerald
UIColor *MCAccentDimColor(void);
UIColor *MCTextPrimaryColor(void);
UIColor *MCTextSecondaryColor(void);
UIColor *MCDangerColor(void);
UIColor *MCWarningColor(void);

UIView *MCMakeCard(void);
UILabel *MCMakeLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color);
UILabel *MCMakeSectionLabel(NSString *text);
// Compact icon button, unified height 44, corner radius 12.
UIButton *MCMakeCompactButton(NSString *title, NSString *symbolName,
    UIColor *background, UIColor *foreground, id target, SEL action);
void MCApplyNavigationStyle(UINavigationController *nav);
void MCApplyTabBarStyle(UITabBar *tabBar);
NSString *MCFormatBytes(long long bytes);
NSString *MCFormatUptime(NSTimeInterval seconds);
NSString *MCServerDir(void);        // active server dir (created); see ServerManager
NSString *MCLANAddress(void);       // nil when no Wi-Fi
long long MCDirectorySize(NSString *path);
