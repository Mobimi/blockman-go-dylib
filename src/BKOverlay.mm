#import "BKOverlay.h"

#import "BKGeometry.h"
#import "BKState.h"

#import <QuartzCore/QuartzCore.h>

#include <cmath>
#include <cstdint>

static const NSInteger kBKFeatureTagBase = 1000;
static const NSInteger kBKValueTagBase = 2000;

static UIColor *BKHex(uint32_t rgb, CGFloat alpha) {
  return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                         green:((rgb >> 8) & 0xFF) / 255.0
                          blue:(rgb & 0xFF) / 255.0
                         alpha:alpha];
}

static UIColor *BKAccent(void) { return BKHex(0x78F5B5, 1.0); }
static UIColor *BKInk(void) { return BKHex(0x07130D, 1.0); }
static UIColor *BKTextPrimary(void) { return BKHex(0xF2F6FA, 1.0); }
static UIColor *BKTextSecondary(void) { return BKHex(0xAAB7C2, 1.0); }
static UIColor *BKTextMuted(void) { return BKHex(0x74828F, 1.0); }
static UIColor *BKWarning(void) { return BKHex(0xFFB86A, 1.0); }
static UIColor *BKCardColor(void) { return BKHex(0xFFFFFF, 0.055); }
static UIColor *BKBorderColor(void) { return BKHex(0xFFFFFF, 0.075); }

static UIFont *BKRoundedFont(CGFloat size, UIFontWeight weight) {
  UIFont *font = [UIFont systemFontOfSize:size weight:weight];
  UIFontDescriptor *descriptor =
      [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
  return descriptor ? [UIFont fontWithDescriptor:descriptor size:size] : font;
}

static UIImage *BKSymbol(NSString *name, CGFloat pointSize,
                         UIImageSymbolWeight weight) {
  UIImage *image = [UIImage systemImageNamed:name];
  if (!image) image = [UIImage systemImageNamed:@"square.grid.2x2.fill"];
  UIImageSymbolConfiguration *configuration =
      [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
  return [image imageWithConfiguration:configuration];
}

static UIStackView *BKNewStack(UILayoutConstraintAxis axis, CGFloat spacing,
                               UIStackViewAlignment alignment) {
  UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectZero];
  stack.axis = axis;
  stack.spacing = spacing;
  stack.alignment = alignment;
  stack.distribution = UIStackViewDistributionFill;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  return stack;
}

static UILabel *BKNewLabel(NSString *text, UIFont *font, UIColor *color,
                           NSInteger lines) {
  UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
  label.translatesAutoresizingMaskIntoConstraints = NO;
  label.text = text;
  label.font = font;
  label.textColor = color;
  label.numberOfLines = lines;
  label.lineBreakMode =
      lines == 1 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
  return label;
}

static void BKPinEdges(UIView *view, UIView *container, UIEdgeInsets insets) {
  view.translatesAutoresizingMaskIntoConstraints = NO;
  [NSLayoutConstraint activateConstraints:@[
    [view.topAnchor constraintEqualToAnchor:container.topAnchor
                                    constant:insets.top],
    [view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor
                                       constant:insets.left],
    [container.trailingAnchor constraintEqualToAnchor:view.trailingAnchor
                                               constant:insets.right],
    [container.bottomAnchor constraintEqualToAnchor:view.bottomAnchor
                                             constant:insets.bottom],
  ]];
}

static bk::Rect BKGeometryRect(CGRect rect) {
  return bk::Rect{rect.origin.x, rect.origin.y, rect.size.width,
                  rect.size.height};
}

static bk::Feature BKFeatureForValue(bk::Value value) {
  switch (value) {
    case bk::Value::Speed:
      return bk::Feature::Speed;
    case bk::Value::HighJump:
      return bk::Feature::HighJump;
    case bk::Value::Reach:
      return bk::Feature::Reach;
    case bk::Value::Fov:
      return bk::Feature::Fov;
    default:
      return bk::Feature::Speed;
  }
}

static void BKSliderRange(bk::Value value, float *minimum, float *maximum) {
  switch (value) {
    case bk::Value::Speed:
      *minimum = 1.0f;
      *maximum = 3.0f;
      break;
    case bk::Value::HighJump:
      *minimum = 1.0f;
      *maximum = 2.5f;
      break;
    case bk::Value::Reach:
      *minimum = 3.0f;
      *maximum = 12.0f;
      break;
    case bk::Value::Fov:
      *minimum = 70.0f;
      *maximum = 110.0f;
      break;
    default:
      *minimum = 0.0f;
      *maximum = 1.0f;
      break;
  }
}

@class BKMenuController;

@protocol BKDisplayLinkReceiver <NSObject>
- (void)bk_displayLinkFired:(CADisplayLink *)link;
@end

@interface BKDisplayLinkProxy : NSObject
@property(nonatomic, weak) id<BKDisplayLinkReceiver> target;
- (void)bk_tick:(CADisplayLink *)link;
@end

@implementation BKDisplayLinkProxy
- (void)bk_tick:(CADisplayLink *)link {
  [self.target bk_displayLinkFired:link];
}
@end

// Level +500 keeps the overlay above the game window, under status bar and
// alert windows. It never becomes key, so keyboard and alerts stay with game.
@interface BKPassThroughWindow : UIWindow
@end

@implementation BKPassThroughWindow
- (BOOL)canBecomeKeyWindow {
  return NO;
}

- (BOOL)canBecomeFocused {
  return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
  UIView *hit = [super hitTest:point withEvent:event];
  UIView *root = self.rootViewController.view;
  if (!hit || hit == self || hit == root) return nil;
  return [hit isDescendantOfView:root] ? hit : nil;
}
@end

// Small visual hit target with a larger invisible touch target (>=44 pt).
@interface BKHitButton : UIButton
@end

@implementation BKHitButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
  return [super pointInside:point withEvent:event] ||
         CGRectContainsPoint(CGRectInset(self.bounds, -8.0, -8.0), point);
}
@end

@interface BKPassThroughView : UIView
@property(nonatomic, weak) UIView *interactiveMenu;
@property(nonatomic, weak) UIView *interactiveButton;
@end

@implementation BKPassThroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
  UIView *hit = [super hitTest:point withEvent:event];
  if (!hit || hit == self) return nil;

  UIView *menu = self.interactiveMenu;
  if (menu && (hit == menu || [hit isDescendantOfView:menu])) return hit;

  UIView *button = self.interactiveButton;
  if (button && (hit == button || [hit isDescendantOfView:button])) return hit;

  // Everything else in this window is transparent to touches. UIKit then
  // continues hit-testing the application's underlying game window.
  return nil;
}
@end

@interface BKMenuController : UIViewController <BKDisplayLinkReceiver>

@property(nonatomic, strong) UIButton *toggleButton;
@property(nonatomic, strong) UIView *menu;
@property(nonatomic, strong) UIView *menuCard;
@property(nonatomic, strong) UIView *header;
@property(nonatomic, strong) UIScrollView *scrollView;
@property(nonatomic, strong) UIStackView *pagesStack;
@property(nonatomic, copy) NSArray<UIView *> *pages;
@property(nonatomic, copy) NSArray<UIButton *> *tabButtons;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, UISwitch *> *switchesByFeature;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, UISlider *> *slidersByValue;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, UILabel *> *valueLabelsByValue;
@property(nonatomic, strong) UILabel *headerStatusLabel;
@property(nonatomic, strong) UIView *headerStatusDot;
@property(nonatomic, strong) UILabel *footerLabel;
@property(nonatomic, strong) CADisplayLink *displayLink;
@property(nonatomic, strong) BKDisplayLinkProxy *displayLinkProxy;

@property(nonatomic, assign) NSInteger selectedTab;
@property(nonatomic, assign) BOOL menuVisible;
@property(nonatomic, assign) BOOL buttonWasDragged;
@property(nonatomic, assign) CGSize menuSize;
@property(nonatomic, assign) CGRect lastSafeRect;
@property(nonatomic, assign) BOOL didLayoutOnce;
@property(nonatomic, assign) CGPoint buttonDragStartCenter;
@property(nonatomic, assign) CGPoint menuDragStartCenter;
@property(nonatomic, assign) NSTimeInterval fpsWindowStart;
@property(nonatomic, assign) NSUInteger fpsFrameCount;
@property(nonatomic, assign) double currentFps;

- (void)bk_buildMenu;
- (UIView *)bk_separator;
- (UIView *)bk_buildHeader;
- (UIView *)bk_buildTabs;
- (UIScrollView *)bk_buildScroll;
- (UILabel *)bk_sectionLabel:(NSString *)text;
- (UIStackView *)bk_movementPage;
- (UIStackView *)bk_assistPage;
- (UIStackView *)bk_otherPage;
- (UIView *)bk_featureRowFor:(NSInteger)featureRaw
                       title:(NSString *)title
                    subtitle:(NSString *)subtitle
                      symbol:(NSString *)symbol
                   hasSlider:(BOOL)hasSlider
                    valueRaw:(NSInteger)valueRaw;
- (UIView *)bk_infoCardWithTitle:(NSString *)title text:(NSString *)text;
- (UIView *)bk_buildFooter;
- (void)bk_buildToggleButton;
- (void)bk_updateTabSelection;
- (void)bk_updateValueLabelForValue:(bk::Value)value;
- (void)bk_syncControlsFromState;
- (void)bk_updateHeaderStatus;
- (void)bk_updateFooter;
- (void)bk_updateFpsLink;
- (CGPoint)bk_centeredMenuCenter;
- (void)bk_recenterMenu;
- (void)bk_placeButtonDefault;
- (void)bk_clampButtonCenter;
- (void)bk_hapticLight;
- (void)bk_hapticSelect;
- (void)bk_setButtonOpen:(BOOL)open;
- (void)bk_showMenuAnimated;
- (void)bk_hideMenuAnimated;
- (void)bk_switchChanged:(UISwitch *)sender;
- (void)bk_sliderChanged:(UISlider *)sender;
- (void)bk_tabTapped:(UIButton *)sender;
- (void)bk_toggleTapped;
- (void)bk_closeTapped;
- (void)bk_resetTapped;
- (void)bk_headerPanned:(UIPanGestureRecognizer *)gesture;
- (void)bk_buttonPanned:(UIPanGestureRecognizer *)gesture;

@end

@implementation BKMenuController

- (instancetype)initWithNibName:(NSString *)name bundle:(NSBundle *)bundle {
  self = [super initWithNibName:name bundle:bundle];
  if (self) {
    _switchesByFeature = [NSMutableDictionary dictionary];
    _slidersByValue = [NSMutableDictionary dictionary];
    _valueLabelsByValue = [NSMutableDictionary dictionary];
    _selectedTab = 0;
    _menuVisible = NO;
  }
  return self;
}

- (void)dealloc {
  [_displayLink invalidate];
}

- (void)loadView {
  BKPassThroughView *root =
      [[BKPassThroughView alloc] initWithFrame:UIScreen.mainScreen.bounds];
  root.backgroundColor = UIColor.clearColor;
  self.view = root;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  [self bk_buildMenu];
  [self bk_buildToggleButton];

  BKPassThroughView *root = (BKPassThroughView *)self.view;
  root.interactiveMenu = self.menu;
  root.interactiveButton = self.toggleButton;
  [root addSubview:self.menu];
  [root addSubview:self.toggleButton];
  [root bringSubviewToFront:self.toggleButton];

  self.menu.hidden = YES;
  self.menu.alpha = 0.0;
  [self bk_updateTabSelection];
  [self bk_updateFpsLink];
  [self bk_syncControlsFromState];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  if (!self.menu || !self.toggleButton) return;

  CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
  if (safe.size.width <= 1.0 || safe.size.height <= 1.0) return;

  const BOOL changed =
      !self.didLayoutOnce || !CGRectEqualToRect(safe, self.lastSafeRect);
  self.lastSafeRect = safe;

  CGFloat width = std::fmin(440.0, safe.size.width - 24.0);
  if (width < 260.0) width = std::fmax(200.0, safe.size.width - 4.0);
  CGFloat height = std::fmin(590.0, safe.size.height - 16.0);
  if (height < 260.0) height = std::fmax(220.0, safe.size.height - 4.0);
  const CGSize newSize = CGSizeMake(width, height);

  if (!CGSizeEqualToSize(self.menuSize, newSize)) {
    self.menuSize = newSize;
    self.menu.bounds = CGRectMake(0.0, 0.0, width, height);
    self.menuCard.frame = self.menu.bounds;
    self.menu.layer.shadowPath =
        [UIBezierPath bezierPathWithRoundedRect:self.menu.bounds
                                      cornerRadius:24.0]
            .CGPath;
  }

  if (changed) {
    if (self.menuVisible) {
      [self bk_recenterMenu];
    } else {
      self.menu.center = [self bk_centeredMenuCenter];
    }
    if (!self.buttonWasDragged || !self.didLayoutOnce) {
      [self bk_placeButtonDefault];
    } else {
      [self bk_clampButtonCenter];
    }
  }
  self.didLayoutOnce = YES;
}

- (void)viewWillTransitionToSize:(CGSize)size
      withTransitionCoordinator:
          (id<UIViewControllerTransitionCoordinator>)coordinator {
  [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
  __weak BKMenuController *weakSelf = self;
  [coordinator
      animateAlongsideTransition:nil
                       completion:^(id<UIViewControllerTransitionCoordinatorContext>
                                        context) {
                         (void)context;
                         BKMenuController *strongSelf = weakSelf;
                         if (!strongSelf) return;
                         UIWindow *window = strongSelf.view.window;
                         if (window.windowScene) {
                           window.frame = window.windowScene.coordinateSpace.bounds;
                         }
                         [strongSelf.view setNeedsLayout];
                         [strongSelf.view layoutIfNeeded];
                         if (strongSelf.menuVisible) [strongSelf bk_recenterMenu];
                       }];
}

- (void)bk_buildMenu {
  UIView *menu = [[UIView alloc] initWithFrame:CGRectZero];
  menu.backgroundColor = UIColor.clearColor;
  menu.layer.shadowColor = UIColor.blackColor.CGColor;
  menu.layer.shadowOpacity = 0.48f;
  menu.layer.shadowRadius = 28.0f;
  menu.layer.shadowOffset = CGSizeMake(0.0, 14.0);
  self.menu = menu;

  UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
  card.autoresizingMask =
      UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  card.clipsToBounds = YES;
  card.layer.cornerRadius = 24.0;
  card.layer.cornerCurve = kCACornerCurveContinuous;
  card.layer.borderWidth = 1.0;
  card.layer.borderColor = BKHex(0xFFFFFF, 0.12).CGColor;
  [menu addSubview:card];
  self.menuCard = card;

  UIVisualEffectView *blur = [[UIVisualEffectView alloc]
      initWithEffect:[UIBlurEffect
                       effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
  blur.userInteractionEnabled = NO;
  [card addSubview:blur];
  BKPinEdges(blur, card, UIEdgeInsetsZero);

  UIView *tint = [[UIView alloc] initWithFrame:CGRectZero];
  tint.userInteractionEnabled = NO;
  tint.backgroundColor = BKHex(0x070B10, 0.72);
  [card addSubview:tint];
  BKPinEdges(tint, card, UIEdgeInsetsZero);

  UIStackView *root = BKNewStack(UILayoutConstraintAxisVertical, 0.0,
                                 UIStackViewAlignmentFill);
  [card addSubview:root];
  BKPinEdges(root, card, UIEdgeInsetsZero);

  self.header = [self bk_buildHeader];
  [root addArrangedSubview:self.header];
  [root addArrangedSubview:[self bk_separator]];
  [root addArrangedSubview:[self bk_buildTabs]];
  self.scrollView = [self bk_buildScroll];
  [root addArrangedSubview:self.scrollView];
  [root addArrangedSubview:[self bk_separator]];
  [root addArrangedSubview:[self bk_buildFooter]];
}

- (UIView *)bk_separator {
  UIView *line = [[UIView alloc] initWithFrame:CGRectZero];
  line.translatesAutoresizingMaskIntoConstraints = NO;
  line.backgroundColor = BKHex(0xFFFFFF, 0.07);
  [line.heightAnchor constraintEqualToConstant:1.0].active = YES;
  return line;
}

- (UIView *)bk_buildHeader {
  UIView *header = [[UIView alloc] initWithFrame:CGRectZero];
  header.translatesAutoresizingMaskIntoConstraints = NO;
  [header.heightAnchor constraintEqualToConstant:78.0].active = YES;

  UIView *handle = [[UIView alloc] initWithFrame:CGRectZero];
  handle.translatesAutoresizingMaskIntoConstraints = NO;
  handle.backgroundColor = BKHex(0xFFFFFF, 0.18);
  handle.layer.cornerRadius = 2.0;
  [header addSubview:handle];

  UILabel *kicker = BKNewLabel(@"BLOCKMAN // CLIENT",
                                [UIFont monospacedSystemFontOfSize:10.0
                                                           weight:UIFontWeightSemibold],
                                BKAccent(), 1);
  kicker.attributedText = [[NSAttributedString alloc]
      initWithString:@"BLOCKMAN // CLIENT"
          attributes:@{
            NSFontAttributeName : [UIFont monospacedSystemFontOfSize:10.0
                                                                 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName : BKAccent(),
            NSKernAttributeName : @1.35,
          }];
  [header addSubview:kicker];

  UILabel *title = BKNewLabel(@"Mod Menu", BKRoundedFont(24.5, UIFontWeightHeavy),
                              BKTextPrimary(), 1);
  [header addSubview:title];

  UIButton *close = [BKHitButton buttonWithType:UIButtonTypeCustom];
  close.translatesAutoresizingMaskIntoConstraints = NO;
  close.backgroundColor = BKHex(0xFFFFFF, 0.06);
  close.layer.cornerRadius = 15.0;
  close.tintColor = BKTextSecondary();
  [close setImage:BKSymbol(@"xmark", 12.0, UIImageSymbolWeightBold)
         forState:UIControlStateNormal];
  close.accessibilityLabel = @"Đóng menu";
  [close addTarget:self
                action:@selector(bk_closeTapped)
      forControlEvents:UIControlEventTouchUpInside];
  [header addSubview:close];

  self.headerStatusDot = [[UIView alloc] initWithFrame:CGRectZero];
  self.headerStatusDot.translatesAutoresizingMaskIntoConstraints = NO;
  self.headerStatusDot.layer.cornerRadius = 3.0;
  [self.headerStatusDot.widthAnchor constraintEqualToConstant:6.0].active = YES;
  [self.headerStatusDot.heightAnchor constraintEqualToConstant:6.0].active = YES;
  self.headerStatusLabel =
      BKNewLabel(@"Sẵn sàng", [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium],
                 BKTextSecondary(), 1);
  [self.headerStatusLabel
      setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh
                                      forAxis:UILayoutConstraintAxisHorizontal];

  UIStackView *statusPill = BKNewStack(UILayoutConstraintAxisHorizontal, 6.0,
                                       UIStackViewAlignmentCenter);
  [statusPill addArrangedSubview:self.headerStatusDot];
  [statusPill addArrangedSubview:self.headerStatusLabel];
  [header addSubview:statusPill];

  [NSLayoutConstraint activateConstraints:@[
    [handle.topAnchor constraintEqualToAnchor:header.topAnchor constant:8.0],
    [handle.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
    [handle.widthAnchor constraintEqualToConstant:36.0],
    [handle.heightAnchor constraintEqualToConstant:4.0],

    [close.topAnchor constraintEqualToAnchor:header.topAnchor constant:10.0],
    [close.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-12.0],
    [close.widthAnchor constraintEqualToConstant:30.0],
    [close.heightAnchor constraintEqualToConstant:30.0],

    [kicker.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:18.0],
    [kicker.topAnchor constraintEqualToAnchor:header.topAnchor constant:21.0],
    [kicker.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor
                                                      constant:-8.0],
    [title.leadingAnchor constraintEqualToAnchor:kicker.leadingAnchor],
    [title.topAnchor constraintEqualToAnchor:kicker.bottomAnchor constant:0.0],
    [title.trailingAnchor constraintLessThanOrEqualToAnchor:statusPill.leadingAnchor
                                                     constant:-8.0],

    [statusPill.trailingAnchor constraintEqualToAnchor:header.trailingAnchor
                                               constant:-16.0],
    [statusPill.topAnchor constraintEqualToAnchor:close.bottomAnchor constant:2.0],
  ]];

  UIPanGestureRecognizer *pan =
      [[UIPanGestureRecognizer alloc] initWithTarget:self
                                               action:@selector(bk_headerPanned:)];
  pan.maximumNumberOfTouches = 1;
  [header addGestureRecognizer:pan];
  return header;
}

- (UIView *)bk_buildTabs {
  UIView *container = [[UIView alloc] initWithFrame:CGRectZero];
  container.translatesAutoresizingMaskIntoConstraints = NO;
  [container.heightAnchor constraintEqualToConstant:46.0].active = YES;

  UIStackView *row = BKNewStack(UILayoutConstraintAxisHorizontal, 6.0,
                                UIStackViewAlignmentFill);
  row.distribution = UIStackViewDistributionFillEqually;
  [container addSubview:row];
  BKPinEdges(row, container,
             UIEdgeInsetsMake(4.0, 14.0, 6.0, 14.0));

  NSArray<NSString *> *titles = @[ @"Di chuyển", @"Hỗ trợ", @"Khác" ];
  NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
  for (NSInteger index = 0; index < (NSInteger)titles.count; ++index) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.tag = index;
    button.layer.cornerRadius = 11.0;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.titleLabel.font =
        [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    [button setTitle:titles[index] forState:UIControlStateNormal];
    [button addTarget:self
                  action:@selector(bk_tabTapped:)
        forControlEvents:UIControlEventTouchUpInside];
    [row addArrangedSubview:button];
    [buttons addObject:button];
  }
  self.tabButtons = buttons;
  return container;
}

- (UIScrollView *)bk_buildScroll {
  UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
  scroll.translatesAutoresizingMaskIntoConstraints = NO;
  scroll.showsVerticalScrollIndicator = YES;
  scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
  scroll.alwaysBounceVertical = YES;
  scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  [scroll setContentHuggingPriority:UILayoutPriorityDefaultLow
                            forAxis:UILayoutConstraintAxisVertical];
  [scroll setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                         forAxis:UILayoutConstraintAxisVertical];

  UIStackView *pages = BKNewStack(UILayoutConstraintAxisVertical, 8.0,
                                  UIStackViewAlignmentFill);
  [scroll addSubview:pages];
  self.pagesStack = pages;
  [NSLayoutConstraint activateConstraints:@[
    [pages.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor
                                        constant:14.0],
    [pages.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor
                                         constant:-14.0],
    [pages.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor
                                    constant:8.0],
    [pages.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor
                                       constant:-12.0],
    [pages.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor
                                       constant:-28.0],
  ]];

  [pages addArrangedSubview:[self bk_movementPage]];
  [pages addArrangedSubview:[self bk_assistPage]];
  [pages addArrangedSubview:[self bk_otherPage]];
  self.pages = @[ pages.arrangedSubviews[0], pages.arrangedSubviews[1],
                  pages.arrangedSubviews[2] ];
  return scroll;
}

- (UILabel *)bk_sectionLabel:(NSString *)text {
  UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
  label.translatesAutoresizingMaskIntoConstraints = NO;
  label.attributedText = [[NSAttributedString alloc]
      initWithString:text
          attributes:@{
            NSFontAttributeName : [UIFont monospacedSystemFontOfSize:10.0
                                                               weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName : BKTextMuted(),
            NSKernAttributeName : @1.3,
          }];
  label.numberOfLines = 1;
  return label;
}

- (UIStackView *)bk_movementPage {
  UIStackView *page = BKNewStack(UILayoutConstraintAxisVertical, 8.0,
                                 UIStackViewAlignmentFill);
  [page addArrangedSubview:[self bk_sectionLabel:@"DI CHUYỂN"]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::InfiniteJump
                                          title:@"Infinite Jump"
                                       subtitle:@"Tự spam nhảy để bay lên liên tục"
                                         symbol:@"arrow.up.circle.fill"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::Speed
                                          title:@"Tốc độ"
                                       subtitle:@"Nhân tốc độ di chuyển phía client"
                                         symbol:@"bolt.fill"
                                      hasSlider:YES
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::HighJump
                                          title:@"Siêu nhảy"
                                       subtitle:@"Nhân lực bật nhảy, kết hợp Infinite Jump để bay cao"
                                         symbol:@"arrow.up.right.circle.fill"
                                      hasSlider:YES
                                       valueRaw:(NSInteger)bk::Value::HighJump]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::AutoSprint
                                          title:@"Tự chạy nước rút"
                                       subtitle:@"Ép trạng thái sprint khi di chuyển"
                                         symbol:@"figure.walk"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  return page;
}

- (UIStackView *)bk_assistPage {
  UIStackView *page = BKNewStack(UILayoutConstraintAxisVertical, 8.0,
                                 UIStackViewAlignmentFill);
  [page addArrangedSubview:[self bk_sectionLabel:@"HỖ TRỢ"]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::Reach
                                          title:@"Tầm với"
                                       subtitle:@"Kéo dài tầm tương tác khối (client)"
                                         symbol:@"scope"
                                      hasSlider:YES
                                       valueRaw:(NSInteger)bk::Value::Reach]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::Fov
                                          title:@"Góc nhìn (FOV)"
                                       subtitle:@"Đặt góc nhìn trực tiếp, mặc định 90°"
                                         symbol:@"eye.fill"
                                      hasSlider:YES
                                       valueRaw:(NSInteger)bk::Value::Fov]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::AntiKnockback
                                          title:@"Chống đẩy lùi"
                                       subtitle:@"Bỏ hiệu ứng và lực đẩy khi trúng đòn"
                                         symbol:@"shield.fill"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::NoHurtCamera
                                          title:@"Tắt rung camera"
                                       subtitle:@"Không giật camera khi nhân vật bị thương"
                                         symbol:@"camera.fill"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  return page;
}

- (UIStackView *)bk_otherPage {
  UIStackView *page = BKNewStack(UILayoutConstraintAxisVertical, 8.0,
                                 UIStackViewAlignmentFill);
  [page addArrangedSubview:[self bk_sectionLabel:@"GIAO DIỆN"]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::ShowFps
                                          title:@"Hiện FPS"
                                       subtitle:@"Hiện FPS ở chân menu khi đang mở"
                                         symbol:@"speedometer"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  [page addArrangedSubview:[self
                               bk_featureRowFor:(NSInteger)bk::Feature::Haptics
                                          title:@"Phản hồi rung"
                                       subtitle:@"Rung nhẹ khi bấm nút và đổi tab"
                                         symbol:@"iphone"
                                      hasSlider:NO
                                       valueRaw:(NSInteger)bk::Value::Speed]];
  [page addArrangedSubview:[self bk_sectionLabel:@"HƯỚNG DẪN"]];
  [page addArrangedSubview:
            [self bk_infoCardWithTitle:@"Vị trí menu"
                                  text:@"Mỗi lần mở, menu luôn về giữa vùng an toàn. Kéo phần tiêu đề để dời menu; lần mở kế tiếp lại về giữa."]];
  [page addArrangedSubview:
            [self bk_infoCardWithTitle:@"Tương thích"
                                  text:@"Blockman GO 3.34.1 (2612.11.1)\nBlockModsGameNewKit · arm64"]];
  [page addArrangedSubview:
            [self bk_infoCardWithTitle:@"Chẩn đoán hook"
                                  text:[NSString stringWithUTF8String:bk::Diagnostics()]]];
  return page;
}

- (UIView *)bk_featureRowFor:(NSInteger)featureRaw
                       title:(NSString *)title
                    subtitle:(NSString *)subtitle
                      symbol:(NSString *)symbol
                   hasSlider:(BOOL)hasSlider
                    valueRaw:(NSInteger)valueRaw {
  const bk::Feature feature = static_cast<bk::Feature>(featureRaw);
  UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
  card.translatesAutoresizingMaskIntoConstraints = NO;
  card.backgroundColor = BKCardColor();
  card.layer.cornerRadius = 14.0;
  card.layer.cornerCurve = kCACornerCurveContinuous;
  card.layer.borderWidth = 1.0;
  card.layer.borderColor = BKBorderColor().CGColor;

  UIStackView *outer = BKNewStack(UILayoutConstraintAxisVertical,
                                  hasSlider ? 8.0 : 0.0,
                                  UIStackViewAlignmentFill);
  [card addSubview:outer];
  BKPinEdges(outer, card, UIEdgeInsetsMake(10.0, 12.0, 10.0, 12.0));

  UIStackView *top = BKNewStack(UILayoutConstraintAxisHorizontal, 10.0,
                                UIStackViewAlignmentCenter);
  UIImageView *icon = [[UIImageView alloc]
      initWithImage:BKSymbol(symbol, 14.0, UIImageSymbolWeightSemibold)];
  icon.translatesAutoresizingMaskIntoConstraints = NO;
  icon.contentMode = UIViewContentModeCenter;
  icon.tintColor = BKAccent();
  icon.backgroundColor = [BKAccent() colorWithAlphaComponent:0.11];
  icon.layer.cornerRadius = 9.0;
  icon.layer.cornerCurve = kCACornerCurveContinuous;
  [icon.widthAnchor constraintEqualToConstant:30.0].active = YES;
  [icon.heightAnchor constraintEqualToConstant:30.0].active = YES;
  [top addArrangedSubview:icon];

  UIStackView *labels = BKNewStack(UILayoutConstraintAxisVertical, 2.0,
                                   UIStackViewAlignmentFill);
  UILabel *titleLabel =
      BKNewLabel(title, [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold],
                 BKTextPrimary(), 1);
  UILabel *subtitleLabel =
      BKNewLabel(subtitle, [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular],
                 BKTextSecondary(), 2);
  [subtitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                forAxis:UILayoutConstraintAxisHorizontal];
  [labels addArrangedSubview:titleLabel];
  [labels addArrangedSubview:subtitleLabel];
  [top addArrangedSubview:labels];

  UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
  toggle.onTintColor = BKAccent();
  toggle.tag = kBKFeatureTagBase + featureRaw;
  toggle.on = bk::Flag(feature);
  toggle.accessibilityLabel = title;
  toggle.accessibilityHint = subtitle;
  [toggle setContentHuggingPriority:UILayoutPriorityRequired
                            forAxis:UILayoutConstraintAxisHorizontal];
  [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired
                                          forAxis:UILayoutConstraintAxisHorizontal];
  [toggle addTarget:self
                  action:@selector(bk_switchChanged:)
        forControlEvents:UIControlEventValueChanged];
  [top addArrangedSubview:toggle];
  self.switchesByFeature[@(featureRaw)] = toggle;
  [outer addArrangedSubview:top];

  if (hasSlider) {
    const bk::Value value = static_cast<bk::Value>(valueRaw);
    UIStackView *sliderRow = BKNewStack(UILayoutConstraintAxisHorizontal, 8.0,
                                        UIStackViewAlignmentCenter);
    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectZero];
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    float minimum = 0.0f;
    float maximum = 1.0f;
    BKSliderRange(value, &minimum, &maximum);
    slider.minimumValue = minimum;
    slider.maximumValue = maximum;
    slider.value = bk::Number(value);
    slider.continuous = YES;
    slider.minimumTrackTintColor = BKAccent();
    slider.maximumTrackTintColor = BKHex(0xFFFFFF, 0.15);
    slider.thumbTintColor = BKHex(0xF5FBF8, 1.0);
    slider.tag = kBKValueTagBase + valueRaw;
    slider.accessibilityLabel =
        [NSString stringWithFormat:@"Giá trị %@", title];
    [slider addTarget:self
                  action:@selector(bk_sliderChanged:)
        forControlEvents:UIControlEventValueChanged];
    UILabel *valueLabel =
        BKNewLabel(@"", [UIFont monospacedSystemFontOfSize:11.5
                                                    weight:UIFontWeightSemibold],
                   BKAccent(), 1);
    valueLabel.textAlignment = NSTextAlignmentRight;
    [valueLabel.widthAnchor constraintEqualToConstant:54.0].active = YES;
    [sliderRow addArrangedSubview:slider];
    [sliderRow addArrangedSubview:valueLabel];
    [outer addArrangedSubview:sliderRow];
    self.slidersByValue[@(valueRaw)] = slider;
    self.valueLabelsByValue[@(valueRaw)] = valueLabel;
    [self bk_updateValueLabelForValue:value];
  }
  return card;
}

- (UIView *)bk_infoCardWithTitle:(NSString *)title text:(NSString *)text {
  UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
  card.translatesAutoresizingMaskIntoConstraints = NO;
  card.backgroundColor = BKCardColor();
  card.layer.cornerRadius = 14.0;
  card.layer.cornerCurve = kCACornerCurveContinuous;
  card.layer.borderWidth = 1.0;
  card.layer.borderColor = BKBorderColor().CGColor;

  UIStackView *outer = BKNewStack(UILayoutConstraintAxisVertical, 5.0,
                                  UIStackViewAlignmentFill);
  [card addSubview:outer];
  BKPinEdges(outer, card, UIEdgeInsetsMake(11.0, 12.0, 11.0, 12.0));

  UIStackView *head = BKNewStack(UILayoutConstraintAxisHorizontal, 10.0,
                                 UIStackViewAlignmentCenter);
  UIImageView *icon = [[UIImageView alloc]
      initWithImage:BKSymbol(@"info.circle.fill", 13.0,
                             UIImageSymbolWeightSemibold)];
  icon.translatesAutoresizingMaskIntoConstraints = NO;
  icon.contentMode = UIViewContentModeCenter;
  icon.tintColor = BKAccent();
  [icon.widthAnchor constraintEqualToConstant:22.0].active = YES;
  [icon.heightAnchor constraintEqualToConstant:22.0].active = YES;
  [head addArrangedSubview:icon];
  [head addArrangedSubview:
            BKNewLabel(title, [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold],
                       BKTextPrimary(), 1)];
  [outer addArrangedSubview:head];
  [outer addArrangedSubview:
            BKNewLabel(text, [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular],
                       BKTextSecondary(), 0)];
  return card;
}

- (UIView *)bk_buildFooter {
  UIView *footer = [[UIView alloc] initWithFrame:CGRectZero];
  footer.translatesAutoresizingMaskIntoConstraints = NO;
  [footer.heightAnchor constraintEqualToConstant:52.0].active = YES;

  self.footerLabel =
      BKNewLabel(@"0/6 hook", [UIFont monospacedSystemFontOfSize:10.0
                                                             weight:UIFontWeightMedium],
                 BKTextSecondary(), 2);
  self.footerLabel.lineBreakMode = NSLineBreakByWordWrapping;
  [footer addSubview:self.footerLabel];

  UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
  reset.translatesAutoresizingMaskIntoConstraints = NO;
  reset.titleLabel.font =
      [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
  [reset setTitle:@"Tắt tất cả" forState:UIControlStateNormal];
  [reset setTitleColor:BKAccent() forState:UIControlStateNormal];
  reset.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
  reset.accessibilityLabel = @"Tắt tất cả chức năng game";
  [reset addTarget:self
                action:@selector(bk_resetTapped)
      forControlEvents:UIControlEventTouchUpInside];
  [footer addSubview:reset];

  [NSLayoutConstraint activateConstraints:@[
    [self.footerLabel.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor
                                                    constant:16.0],
    [self.footerLabel.centerYAnchor constraintEqualToAnchor:footer.centerYAnchor],
    [self.footerLabel.trailingAnchor constraintLessThanOrEqualToAnchor:reset.leadingAnchor
                                                               constant:-8.0],
    [reset.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor constant:-14.0],
    [reset.centerYAnchor constraintEqualToAnchor:footer.centerYAnchor],
    [reset.heightAnchor constraintEqualToConstant:40.0],
    [reset.widthAnchor constraintGreaterThanOrEqualToConstant:84.0],
  ]];
  return footer;
}

- (void)bk_buildToggleButton {
  UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
  button.translatesAutoresizingMaskIntoConstraints = YES;
  button.bounds = CGRectMake(0.0, 0.0, 56.0, 56.0);
  button.backgroundColor = BKHex(0x0D141A, 0.94);
  button.tintColor = BKAccent();
  button.layer.cornerRadius = 28.0;
  button.layer.cornerCurve = kCACornerCurveContinuous;
  button.layer.borderWidth = 1.0;
  button.layer.borderColor = [BKAccent() colorWithAlphaComponent:0.55].CGColor;
  button.layer.shadowColor = BKAccent().CGColor;
  button.layer.shadowOpacity = 0.28f;
  button.layer.shadowRadius = 12.0f;
  button.layer.shadowOffset = CGSizeMake(0.0, 4.0);
  [button setImage:BKSymbol(@"slider.horizontal.3", 20.0,
                            UIImageSymbolWeightSemibold)
           forState:UIControlStateNormal];
  button.accessibilityLabel = @"Mở menu Blockman";
  button.accessibilityHint = @"Nhấn để mở hoặc đóng menu. Kéo để di chuyển nút.";
  [button addTarget:self
                  action:@selector(bk_toggleTapped)
        forControlEvents:UIControlEventTouchUpInside];

  UIPanGestureRecognizer *pan =
      [[UIPanGestureRecognizer alloc] initWithTarget:self
                                               action:@selector(bk_buttonPanned:)];
  pan.maximumNumberOfTouches = 1;
  [button addGestureRecognizer:pan];
  self.toggleButton = button;
  self.buttonDragStartCenter = CGPointZero;
}

- (void)bk_updateTabSelection {
  for (NSUInteger index = 0; index < self.tabButtons.count; ++index) {
    UIButton *button = self.tabButtons[index];
    const BOOL selected = (NSInteger)index == self.selectedTab;
    button.backgroundColor = selected ? BKAccent() : BKHex(0xFFFFFF, 0.055);
    [button setTitleColor:selected ? BKInk() : BKTextSecondary()
                 forState:UIControlStateNormal];
    button.accessibilityTraits =
        UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
  }
  for (NSUInteger index = 0; index < self.pages.count; ++index) {
    self.pages[index].hidden = (NSInteger)index != self.selectedTab;
  }
}

- (NSString *)bk_formatValue:(bk::Value)value number:(float)number {
  switch (value) {
    case bk::Value::Speed:
    case bk::Value::HighJump:
      return [NSString stringWithFormat:@"%.2f×", number];
    case bk::Value::Reach:
      return [NSString stringWithFormat:@"%.1f m", number];
    case bk::Value::Fov:
      return [NSString stringWithFormat:@"%.0f°", number];
    default:
      return @"";
  }
}

- (void)bk_updateValueLabelForValue:(bk::Value)value {
  NSNumber *key = @((NSInteger)value);
  UISlider *slider = self.slidersByValue[key];
  UILabel *label = self.valueLabelsByValue[key];
  if (!slider || !label) return;
  const float number = slider.value;
  label.text = [self bk_formatValue:value number:number];
  slider.accessibilityValue = label.text;
}

- (void)bk_syncControlsFromState {
  for (NSNumber *key in self.switchesByFeature) {
    UISwitch *toggle = self.switchesByFeature[key];
    const bk::Feature feature = static_cast<bk::Feature>(key.integerValue);
    toggle.on = bk::Flag(feature);
    toggle.enabled = bk::FeatureAvailable(feature);
    toggle.alpha = toggle.enabled ? 1.0 : 0.45;
  }

  for (NSNumber *key in self.slidersByValue) {
    UISlider *slider = self.slidersByValue[key];
    const bk::Value value = static_cast<bk::Value>(key.integerValue);
    const bk::Feature feature = BKFeatureForValue(value);
    slider.value = bk::Number(value);
    slider.enabled = bk::FeatureAvailable(feature) && bk::Flag(feature);
    slider.alpha = slider.enabled ? 1.0 : 0.42;
    [self bk_updateValueLabelForValue:value];
  }

  [self bk_updateHeaderStatus];
  [self bk_updateFooter];
}

- (void)bk_updateHeaderStatus {
  const BOOL nativeReady =
      bk::gStatus.coreReady.load(std::memory_order_relaxed);
  const BOOL ready = bk::Ready();
  int activeCount = 0;
  for (int index = 0; index <= (int)bk::Feature::ShowFps; ++index) {
    if (bk::Flag(static_cast<bk::Feature>(index))) ++activeCount;
  }

  if (!ready) {
    self.headerStatusLabel.text = @"Chưa kết nối";
    self.headerStatusLabel.textColor = BKWarning();
    self.headerStatusDot.backgroundColor = BKWarning();
    return;
  }

  if (activeCount > 0) {
    self.headerStatusLabel.text = nativeReady
                                      ? [NSString stringWithFormat:@"Đang bật · %d", activeCount]
                                      : [NSString stringWithFormat:@"Dự phòng · %d bật", activeCount];
    self.headerStatusLabel.textColor = nativeReady ? BKAccent() : BKWarning();
    self.headerStatusDot.backgroundColor = nativeReady ? BKAccent() : BKWarning();
  } else if (!nativeReady) {
    self.headerStatusLabel.text = @"Chế độ dự phòng";
    self.headerStatusLabel.textColor = BKWarning();
    self.headerStatusDot.backgroundColor = BKWarning();
  } else {
    self.headerStatusLabel.text = @"Sẵn sàng";
    self.headerStatusLabel.textColor = BKTextSecondary();
    self.headerStatusDot.backgroundColor = BKHex(0xFFFFFF, 0.3);
  }
}

- (void)bk_updateFooter {
  const BOOL nativeReady =
      bk::gStatus.coreReady.load(std::memory_order_relaxed);
  const BOOL fallback =
      bk::gStatus.fallbackMode.load(std::memory_order_relaxed);
  if (!nativeReady && !fallback) {
    self.footerLabel.text = [NSString stringWithUTF8String:bk::StatusMessage()];
    self.footerLabel.textColor = BKWarning();
    return;
  }

  const int hooks = bk::gStatus.hookCount.load(std::memory_order_relaxed);
  const int total = bk::gStatus.hookTotal.load(std::memory_order_relaxed);
  NSString *status =
      nativeReady
          ? [NSString stringWithFormat:@"%d/%d hook  ·  v3.34.1", hooks, total]
          : [NSString stringWithFormat:@"Dự phòng  ·  %d/%d hook", hooks, total];
  if (bk::Flag(bk::Feature::ShowFps)) {
    self.footerLabel.text =
        [NSString stringWithFormat:@"%d FPS  ·  %@",
                                   (int)std::lround(self.currentFps), status];
  } else {
    self.footerLabel.text = status;
  }
  self.footerLabel.textColor = nativeReady ? BKTextSecondary() : BKWarning();
}

- (void)bk_updateFpsLink {
  const BOOL shouldRun = self.menuVisible && bk::Flag(bk::Feature::ShowFps);
  if (shouldRun) {
    if (!self.displayLink) {
      self.displayLinkProxy = [[BKDisplayLinkProxy alloc] init];
      self.displayLinkProxy.target = self;
      self.displayLink =
          [CADisplayLink displayLinkWithTarget:self.displayLinkProxy
                                      selector:@selector(bk_tick:)];
      [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop
                             forMode:NSRunLoopCommonModes];
      self.fpsWindowStart = 0.0;
      self.fpsFrameCount = 0;
      self.currentFps = 0.0;
    }
  } else if (self.displayLink) {
    [self.displayLink invalidate];
    self.displayLink = nil;
    self.displayLinkProxy = nil;
    self.fpsWindowStart = 0.0;
    self.fpsFrameCount = 0;
    self.currentFps = 0.0;
  }
  [self bk_updateFooter];
}

- (void)bk_displayLinkFired:(CADisplayLink *)link {
  const double now = CACurrentMediaTime();
  ++self.fpsFrameCount;
  if (self.fpsWindowStart == 0.0) {
    self.fpsWindowStart = now;
    return;
  }
  const double elapsed = now - self.fpsWindowStart;
  if (elapsed < 0.5) return;

  self.currentFps = (double)self.fpsFrameCount / elapsed;
  self.fpsFrameCount = 0;
  self.fpsWindowStart = now;
  [self bk_updateFooter];
}

- (CGPoint)bk_centeredMenuCenter {
  const bk::Rect safe = BKGeometryRect(self.lastSafeRect);
  const bk::Size size{self.menuSize.width, self.menuSize.height};
  const bk::Point center = bk::CenterOf(bk::CenteredRect(safe, size));
  return CGPointMake(center.x, center.y);
}

- (void)bk_recenterMenu {
  self.menu.center = [self bk_centeredMenuCenter];
}

- (void)bk_placeButtonDefault {
  const CGRect safe = self.lastSafeRect;
  const CGFloat radius = 28.0;
  self.toggleButton.center =
      CGPointMake(CGRectGetMaxX(safe) - 12.0 - radius,
                  CGRectGetMaxY(safe) - 12.0 - radius);
  [self bk_clampButtonCenter];
}

- (void)bk_clampButtonCenter {
  const bk::Rect safe = BKGeometryRect(self.lastSafeRect);
  const bk::Size size{56.0, 56.0};
  bk::Point center{self.toggleButton.center.x, self.toggleButton.center.y};
  if (center.x < safe.x + 28.0) center.x = safe.x + 28.0;
  if (center.x > safe.x + safe.width - 28.0)
    center.x = safe.x + safe.width - 28.0;
  if (center.y < safe.y + 28.0) center.y = safe.y + 28.0;
  if (center.y > safe.y + safe.height - 28.0)
    center.y = safe.y + safe.height - 28.0;
  const bk::Rect item = bk::ClampRect(bk::RectCenteredAt(center, size), safe);
  const bk::Point clamped = bk::CenterOf(item);
  self.toggleButton.center = CGPointMake(clamped.x, clamped.y);
}

- (void)bk_hapticLight {
  if (!bk::Flag(bk::Feature::Haptics)) return;
  UIImpactFeedbackGenerator *generator =
      [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];
  [generator impactOccurred];
}

- (void)bk_hapticSelect {
  if (!bk::Flag(bk::Feature::Haptics)) return;
  UISelectionFeedbackGenerator *generator =
      [[UISelectionFeedbackGenerator alloc] init];
  [generator selectionChanged];
}

- (void)bk_setButtonOpen:(BOOL)open {
  self.toggleButton.backgroundColor = open ? BKAccent() : BKHex(0x0D141A, 0.94);
  self.toggleButton.tintColor = open ? BKInk() : BKAccent();
  self.toggleButton.layer.borderColor =
      open ? BKHex(0xFFFFFF, 0.34).CGColor
           : [BKAccent() colorWithAlphaComponent:0.55].CGColor;
  self.toggleButton.accessibilityLabel =
      open ? @"Đóng menu Blockman" : @"Mở menu Blockman";
}

- (void)bk_showMenuAnimated {
  [self.view setNeedsLayout];
  [self.view layoutIfNeeded];
  [self bk_recenterMenu];

  self.menu.hidden = NO;
  self.menu.alpha = 0.0;
  self.menu.transform = CGAffineTransformMakeScale(0.94, 0.94);
  self.menuVisible = YES;
  [self bk_setButtonOpen:YES];
  [self bk_updateFpsLink];
  [self bk_updateHeaderStatus];
  [self bk_updateFooter];

  __weak BKMenuController *weakSelf = self;
  [UIView animateWithDuration:0.30
                        delay:0.0
       usingSpringWithDamping:0.86
        initialSpringVelocity:0.45
                      options:(UIViewAnimationOptionAllowUserInteraction |
                               UIViewAnimationOptionBeginFromCurrentState)
                   animations:^{
                     BKMenuController *strongSelf = weakSelf;
                     if (!strongSelf) return;
                     strongSelf.menu.alpha = 1.0;
                     strongSelf.menu.transform = CGAffineTransformIdentity;
                   }
                   completion:nil];
  UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,
                                  self.header);
}

- (void)bk_hideMenuAnimated {
  self.menuVisible = NO;
  [self bk_updateFpsLink];
  [self bk_setButtonOpen:NO];

  __weak BKMenuController *weakSelf = self;
  [UIView animateWithDuration:0.18
                        delay:0.0
                      options:(UIViewAnimationOptionAllowUserInteraction |
                               UIViewAnimationOptionBeginFromCurrentState |
                               UIViewAnimationOptionCurveEaseIn)
                   animations:^{
                     BKMenuController *strongSelf = weakSelf;
                     if (!strongSelf) return;
                     strongSelf.menu.alpha = 0.0;
                     strongSelf.menu.transform =
                         CGAffineTransformMakeScale(0.96, 0.96);
                   }
                   completion:^(BOOL finished) {
                     BKMenuController *strongSelf = weakSelf;
                     if (strongSelf && !strongSelf.menuVisible) {
                       strongSelf.menu.hidden = YES;
                     }
                   }];
}

- (void)bk_toggleTapped {
  [self bk_hapticLight];
  if (self.menuVisible) {
    [self bk_hideMenuAnimated];
  } else {
    [self bk_showMenuAnimated];
  }
}

- (void)bk_closeTapped {
  [self bk_hapticLight];
  if (self.menuVisible) [self bk_hideMenuAnimated];
}

- (void)bk_tabTapped:(UIButton *)sender {
  if (sender.tag < 0 || sender.tag >= (NSInteger)self.pages.count ||
      sender.tag == self.selectedTab) {
    return;
  }
  self.selectedTab = sender.tag;
  [self bk_updateTabSelection];
  [self bk_hapticSelect];
  [self.scrollView setContentOffset:CGPointZero animated:NO];
  __weak BKMenuController *weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    BKMenuController *strongSelf = weakSelf;
    if (strongSelf) [strongSelf.scrollView setContentOffset:CGPointZero animated:NO];
  });
}

- (void)bk_switchChanged:(UISwitch *)sender {
  const bk::Feature feature =
      static_cast<bk::Feature>(sender.tag - kBKFeatureTagBase);
  if (!bk::FeatureAvailable(feature)) {
    sender.on = NO;
    return;
  }
  bk::SetFlag(feature, sender.on);
  if (sender.on && !bk::gStatus.coreReady.load(std::memory_order_relaxed) &&
      (feature == bk::Feature::InfiniteJump || feature == bk::Feature::Speed ||
       feature == bk::Feature::HighJump ||
       feature == bk::Feature::AutoSprint || feature == bk::Feature::Reach)) {
    BKEnsureFallbackPolling();
  }
  [self bk_updateFpsLink];
  [self bk_syncControlsFromState];
  [self bk_hapticLight];
}

- (void)bk_sliderChanged:(UISlider *)sender {
  const bk::Value value = static_cast<bk::Value>(sender.tag - kBKValueTagBase);
  bk::SetNumber(value, sender.value);
  sender.value = bk::Number(value);
  [self bk_updateValueLabelForValue:value];
}

- (void)bk_resetTapped {
  bk::DisableGameplayFeatures();
  [self bk_updateFpsLink];
  [self bk_syncControlsFromState];
  [self bk_hapticLight];
}

- (void)bk_headerPanned:(UIPanGestureRecognizer *)gesture {
  if (gesture.state == UIGestureRecognizerStateBegan) {
    self.menuDragStartCenter = self.menu.center;
    return;
  }
  if (gesture.state == UIGestureRecognizerStateChanged ||
      gesture.state == UIGestureRecognizerStateEnded) {
    const CGPoint translation = [gesture translationInView:self.view];
    const bk::Point center{self.menuDragStartCenter.x + translation.x,
                           self.menuDragStartCenter.y + translation.y};
    const bk::Size size{self.menuSize.width, self.menuSize.height};
    const bk::Rect clamped = bk::ClampRect(
        bk::RectCenteredAt(center, size), BKGeometryRect(self.lastSafeRect));
    self.menu.center = CGPointMake(clamped.x + clamped.width / 2.0,
                                   clamped.y + clamped.height / 2.0);
  }
}

- (void)bk_buttonPanned:(UIPanGestureRecognizer *)gesture {
  if (gesture.state == UIGestureRecognizerStateBegan) {
    self.buttonDragStartCenter = self.toggleButton.center;
    return;
  }
  if (gesture.state == UIGestureRecognizerStateChanged) {
    const CGPoint translation = [gesture translationInView:self.view];
    self.buttonWasDragged = YES;
    self.toggleButton.center =
        CGPointMake(self.buttonDragStartCenter.x + translation.x,
                    self.buttonDragStartCenter.y + translation.y);
    [self bk_clampButtonCenter];
  } else if (gesture.state == UIGestureRecognizerStateEnded ||
             gesture.state == UIGestureRecognizerStateCancelled) {
    [self bk_clampButtonCenter];
  }
}

@end

@interface BKOverlayManager ()
@property(nonatomic, strong) BKPassThroughWindow *window;
@property(nonatomic, strong) BKMenuController *controller;
@property(nonatomic, assign) BOOL observing;
- (void)bk_beginObserving;
- (void)bk_attachToActiveScene;
- (void)bk_attachToScene:(UIWindowScene *)scene;
- (void)bk_teardownWindow;
- (void)bk_hideOverlay;
- (void)bk_appDidFinishLaunching:(NSNotification *)note;
- (void)bk_appDidBecomeActive:(NSNotification *)note;
- (void)bk_appWillResignActive:(NSNotification *)note;
- (void)bk_appWillTerminate:(NSNotification *)note;
- (void)bk_sceneDidActivate:(NSNotification *)note;
- (void)bk_sceneWillDeactivate:(NSNotification *)note;
- (void)bk_sceneDidDisconnect:(NSNotification *)note;
@end

@implementation BKOverlayManager

+ (instancetype)shared {
  static BKOverlayManager *manager = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    manager = [[BKOverlayManager alloc] init];
  });
  return manager;
}

+ (void)install {
  BKOverlayManager *manager = [self shared];
  [manager bk_beginObserving];
  if ([NSThread isMainThread]) {
    [manager bk_attachToActiveScene];
  } else {
    dispatch_async(dispatch_get_main_queue(), ^{
      [manager bk_attachToActiveScene];
    });
  }
}

- (void)bk_beginObserving {
  if (self.observing) return;
  self.observing = YES;
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(bk_appDidFinishLaunching:)
                 name:UIApplicationDidFinishLaunchingNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_appDidBecomeActive:)
                 name:UIApplicationDidBecomeActiveNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_appWillResignActive:)
                 name:UIApplicationWillResignActiveNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_appWillTerminate:)
                 name:UIApplicationWillTerminateNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_sceneDidActivate:)
                 name:UISceneDidActivateNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_sceneWillDeactivate:)
                 name:UISceneWillDeactivateNotification
               object:nil];
  [center addObserver:self
             selector:@selector(bk_sceneDidDisconnect:)
                 name:UISceneDidDisconnectNotification
               object:nil];
}

- (UIWindowScene *)bk_activeWindowScene {
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if ([scene isKindOfClass:UIWindowScene.class] &&
        scene.activationState == UISceneActivationStateForegroundActive) {
      return (UIWindowScene *)scene;
    }
  }
  return nil;
}

- (void)bk_attachToActiveScene {
  if (![NSThread isMainThread]) {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self bk_attachToActiveScene];
    });
    return;
  }
  UIWindowScene *scene = [self bk_activeWindowScene];
  if (!scene) return;
  [self bk_attachToScene:scene];
}

- (void)bk_attachToScene:(UIWindowScene *)scene {
  if (self.window && self.window.windowScene == scene) {
    self.window.hidden = NO;
    return;
  }
  [self bk_teardownWindow];

  BKPassThroughWindow *window =
      [[BKPassThroughWindow alloc] initWithWindowScene:scene];
  window.frame = scene.coordinateSpace.bounds;
  window.windowLevel = UIWindowLevelNormal + 500.0;
  window.backgroundColor = UIColor.clearColor;
  window.opaque = NO;
  window.hidden = YES;

  BKMenuController *controller =
      [[BKMenuController alloc] initWithNibName:nil bundle:nil];
  window.rootViewController = controller;
  self.window = window;
  self.controller = controller;
  window.hidden = NO;
}

- (void)bk_teardownWindow {
  if (!self.window) return;
  self.window.hidden = YES;
  self.window.rootViewController = nil;
  self.window = nil;
  self.controller = nil;
}

- (void)bk_hideOverlay {
  if (self.window) self.window.hidden = YES;
}

- (void)bk_appDidFinishLaunching:(NSNotification *)note {
  (void)note;
  [self bk_attachToActiveScene];
}

- (void)bk_appDidBecomeActive:(NSNotification *)note {
  (void)note;
  [self bk_attachToActiveScene];
}

- (void)bk_appWillResignActive:(NSNotification *)note {
  (void)note;
  [self bk_hideOverlay];
}

- (void)bk_appWillTerminate:(NSNotification *)note {
  (void)note;
  [self bk_hideOverlay];
}

- (void)bk_sceneDidActivate:(NSNotification *)note {
  if (![NSThread isMainThread]) {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self bk_sceneDidActivate:note];
    });
    return;
  }
  UIScene *scene = note.object;
  if (![scene isKindOfClass:UIWindowScene.class]) return;
  if (scene.activationState == UISceneActivationStateForegroundActive) {
    [self bk_attachToScene:(UIWindowScene *)scene];
  } else {
    [self bk_attachToActiveScene];
  }
}

- (void)bk_sceneWillDeactivate:(NSNotification *)note {
  if (self.window && note.object == self.window.windowScene) {
    self.window.hidden = YES;
  }
}

- (void)bk_sceneDidDisconnect:(NSNotification *)note {
  if (self.window && note.object == self.window.windowScene) {
    [self bk_teardownWindow];
  }
}

@end
