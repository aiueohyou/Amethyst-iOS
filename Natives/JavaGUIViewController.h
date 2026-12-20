#import <UIKit/UIKit.h>

@interface SurfaceView : UIView
- (void)displayLayer;
@end

@interface JavaGUIViewController : UIViewController
@property(nonatomic) NSString* filepath;
@property(nonatomic, readonly) int requiredJavaVersion;
// Embedded in the console tab: hide game controls/surface, log goes to file tail.
@property(nonatomic) BOOL embeddedConsoleMode;

- (void)setHitEnterAfterWindowShown:(BOOL)hitEnter;
- (void)showLogOutput;
@end
