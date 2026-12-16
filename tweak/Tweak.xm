#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "LogoBase64.h"

#define API_BASE @"https://yumi-keys.sksami8080.workers.dev"
#define K_KEY    @"yumi_key"
#define K_EXP    @"yumi_exp"
#define K_HWID   @"yumi_hwid_v2"

static UIWindow *gGate = nil;
static UIWindow *gApp  = nil;
static NSTimer  *gTick = nil;
static BOOL gBusy = NO;
static BOOL gBootScheduled = NO;

#pragma mark - device id

static NSString *hwid(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *saved = [d stringForKey:K_HWID];
    if (saved.length > 0) return saved;

    NSString *vendor = UIDevice.currentDevice.identifierForVendor.UUIDString;
    NSString *generated = vendor.length > 0 ? vendor : NSUUID.UUID.UUIDString;
    [d setObject:generated forKey:K_HWID];
    [d synchronize];
    return generated;
}

#pragma mark - network

static void callAPI(NSString *path, NSDictionary *body, void (^done)(NSDictionary *j, NSString *netErr)) {
    NSString *fullURL = [API_BASE stringByAppendingString:path];
    NSURL *url = [NSURL URLWithString:fullURL];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, @"Invalid API URL."); });
        return;
    }

    NSError *jsonErr = nil;
    NSData *payload = [NSJSONSerialization dataWithJSONObject:body ?: @{} options:0 error:&jsonErr];
    if (jsonErr || !payload) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, @"Request error."); });
        return;
    }

    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    r.HTTPMethod = @"POST";
    r.timeoutInterval = 15;
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = payload;

    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *rp, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (e) { done(nil, @"Connection failed."); return; }
            if (!d || d.length == 0) { done(nil, @"Empty server response."); return; }
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
            if (![j isKindOfClass:NSDictionary.class]) { done(nil, @"Server error."); return; }
            done(j, nil);
        });
    }] resume];
}

#pragma mark - gate

static void hideGate(void);
static void stopTick(void);

@interface YumiGate : UIViewController <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, copy) NSString *prefill;
@property (nonatomic, copy) NSString *message;
@end

@implementation YumiGate {
    UIView *_logoCard; UIImageView *_logo; UILabel *_title, *_sub, *_byline, *_keyLabel, *_err;
    UIView *_fieldBox; UITextField *_field; UIButton *_paste, *_auth; UIView *_card;
    CAGradientLayer *_grad;
    UIView *_particleHost;
    BOOL _particlesBuilt;
    CGFloat _kbHeight;
    NSTimeInterval _kbDuration;
    UIViewAnimationCurve _kbCurve;
    BOOL _hasAppeared;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.whiteColor;
    _kbHeight = 0;
    _kbDuration = 0.25;
    _kbCurve = UIViewAnimationCurveEaseInOut;

    _grad = [CAGradientLayer layer];
    _grad.colors = @[(id)[UIColor colorWithRed:.968 green:.948 blue:1.0 alpha:1.0].CGColor,
                     (id)[UIColor colorWithRed:.895 green:.835 blue:.972 alpha:1.0].CGColor];
    _grad.startPoint = CGPointMake(0, 0);
    _grad.endPoint = CGPointMake(1, 1);
    [self.view.layer addSublayer:_grad];

    _particleHost = [UIView new];
    _particleHost.userInteractionEnabled = NO;
    _particleHost.backgroundColor = UIColor.clearColor;
    [self.view addSubview:_particleHost];

    _logoCard = [UIView new];
    _logoCard.backgroundColor = [UIColor colorWithRed:.04 green:.02 blue:.09 alpha:1];
    _logoCard.layer.cornerRadius = 22;
    _logoCard.layer.shadowColor = UIColor.blackColor.CGColor;
    _logoCard.layer.shadowOpacity = .18;
    _logoCard.layer.shadowRadius = 18;
    _logoCard.layer.shadowOffset = CGSizeMake(0, 8);
    _logoCard.clipsToBounds = NO;
    [self.view addSubview:_logoCard];

    _logo = [UIImageView new];
    _logo.contentMode = UIViewContentModeScaleAspectFit;
    _logo.layer.cornerRadius = 22;
    _logo.clipsToBounds = YES;
    if ([kLogoB64 isKindOfClass:NSString.class] && kLogoB64.length > 0) {
        NSData *d = [[NSData alloc] initWithBase64EncodedString:kLogoB64
                                                      options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (d.length > 0) {
            _logo.image = [UIImage imageWithData:d];
        }
    }
    [_logoCard addSubview:_logo];

    _title = [UILabel new];
    _title.text = @"Yumi Fov";
    _title.font = [UIFont systemFontOfSize:36 weight:UIFontWeightBold];
    _title.textColor = [UIColor colorWithRed:.11 green:.07 blue:.19 alpha:1];
    _title.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_title];

    _sub = [UILabel new];
    _sub.text = @"Enter your license key to activate this device.";
    _sub.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    _sub.textColor = [UIColor colorWithRed:.42 green:.37 blue:.50 alpha:1];
    _sub.textAlignment = NSTextAlignmentCenter;
    _sub.numberOfLines = 2;
    [self.view addSubview:_sub];

    _byline = [UILabel new];
    _byline.text = @"made by @samiffz";
    _byline.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _byline.textColor = [UIColor colorWithRed:.48 green:.25 blue:.75 alpha:1];
    _byline.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_byline];

    _card = [UIView new];
    _card.backgroundColor = UIColor.whiteColor;
    _card.layer.cornerRadius = 26;
    _card.layer.shadowColor = UIColor.blackColor.CGColor;
    _card.layer.shadowOpacity = .10;
    _card.layer.shadowRadius = 22;
    _card.layer.shadowOffset = CGSizeMake(0, 10);
    [self.view addSubview:_card];

    _keyLabel = [UILabel new];
    NSMutableAttributedString *at = [[NSMutableAttributedString alloc] initWithString:@"LICENSE KEY"];
    [at addAttribute:NSKernAttributeName value:@1.3 range:NSMakeRange(0, at.length)];
    _keyLabel.attributedText = at;
    _keyLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    _keyLabel.textColor = [UIColor colorWithRed:.54 green:.51 blue:.58 alpha:1];
    [_card addSubview:_keyLabel];

    _fieldBox = [UIView new];
    _fieldBox.layer.cornerRadius = 14;
    _fieldBox.layer.borderWidth = 1.2;
    _fieldBox.layer.borderColor = [UIColor colorWithRed:.89 green:.86 blue:.94 alpha:1].CGColor;
    [_card addSubview:_fieldBox];

    _field = [UITextField new];
    _field.placeholder = @"YUMI-XXXXXX-XXXXXX";
    _field.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular];
    _field.textColor = [UIColor colorWithRed:.16 green:.12 blue:.24 alpha:1];
    _field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    _field.autocorrectionType = UITextAutocorrectionTypeNo;
    _field.spellCheckingType = UITextSpellCheckingTypeNo;
    _field.returnKeyType = UIReturnKeyGo;
    _field.delegate = self;
    _field.text = _prefill;
    [_field addTarget:self action:@selector(textDidChange:) forControlEvents:UIControlEventEditingChanged];
    [_fieldBox addSubview:_field];

    _paste = [UIButton buttonWithType:UIButtonTypeSystem];
    [_paste setTitle:@"Paste" forState:UIControlStateNormal];
    _paste.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [_paste setTitleColor:[UIColor colorWithRed:.48 green:.25 blue:.75 alpha:1] forState:UIControlStateNormal];
    [_paste addTarget:self action:@selector(paste) forControlEvents:UIControlEventTouchUpInside];
    [_fieldBox addSubview:_paste];

    _err = [UILabel new];
    _err.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _err.textColor = [UIColor colorWithRed:.80 green:.18 blue:.24 alpha:1];
    _err.textAlignment = NSTextAlignmentCenter;
    _err.numberOfLines = 2;
    _err.text = _message;
    _err.alpha = _message.length ? 1 : 0;
    [_card addSubview:_err];

    _auth = [UIButton buttonWithType:UIButtonTypeSystem];
    [_auth setTitle:@"Authenticate" forState:UIControlStateNormal];
    _auth.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [_auth setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _auth.backgroundColor = [UIColor colorWithRed:.48 green:.25 blue:.75 alpha:1];
    _auth.layer.cornerRadius = 14;
    [_auth addTarget:self action:@selector(go) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:_auth];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.delegate = self;
    tap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tap];

    [NSNotificationCenter.defaultCenter addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
}

- (void)setupParticlesIfNeeded {
    if (_particlesBuilt) return;
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    if (W <= 0 || H <= 0) return;
    _particlesBuilt = YES;

    for (int i = 0; i < 14; i++) {
        CGFloat sz = 8.0 + (CGFloat)arc4random_uniform(9);
        CGFloat x = 18.0 + (CGFloat)arc4random_uniform((uint32_t)MAX(1, W - 36));
        CGFloat y = 28.0 + (CGFloat)arc4random_uniform((uint32_t)MAX(1, H - 56));

        CALayer *sq = [CALayer layer];
        sq.bounds = CGRectMake(0, 0, sz, sz);
        sq.position = CGPointMake(x, y);
        sq.cornerRadius = 3.0;
        sq.backgroundColor = [UIColor colorWithRed:0.60 green:0.40 blue:0.90 alpha:0.22 + (arc4random_uniform(20) / 100.0)].CGColor;

        CGFloat baseAngle = (((CGFloat)arc4random_uniform(90)) - 45.0) * M_PI / 180.0;
        sq.transform = CATransform3DMakeRotation(baseAngle, 0, 0, 1);
        [_particleHost.layer addSublayer:sq];

        CFTimeInterval dur = 4.5 + (arc4random_uniform(250) / 100.0);
        CFTimeInterval offset = -(arc4random_uniform(500) / 100.0);
        CGFloat dy = -12.0 - (CGFloat)arc4random_uniform(14);
        CGFloat dx = ((i % 2 == 0) ? 8.0 : -8.0);

        CAKeyframeAnimation *drift = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        drift.values = @[
            [NSValue valueWithCGPoint:CGPointMake(x, y)],
            [NSValue valueWithCGPoint:CGPointMake(x + dx, y + dy * 0.5)],
            [NSValue valueWithCGPoint:CGPointMake(x, y + dy)],
            [NSValue valueWithCGPoint:CGPointMake(x, y)]
        ];
        drift.duration = dur;
        drift.repeatCount = HUGE_VALF;
        drift.timeOffset = offset;
        drift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        drift.removedOnCompletion = NO;
        [sq addAnimation:drift forKey:@"sqDrift"];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_hasAppeared) return;
    _hasAppeared = YES;

    _card.alpha = 0;
    _card.transform = CGAffineTransformMakeTranslation(0, 14);
    [UIView animateWithDuration:0.42
                          delay:0.02
         usingSpringWithDamping:0.88
          initialSpringVelocity:0.35
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_card.alpha = 1;
        self->_card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    for (CALayer *sub in [_particleHost.layer.sublayers copy]) {
        [sub removeAllAnimations];
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if ([touch.view isDescendantOfView:_fieldBox] || [touch.view isDescendantOfView:_auth]) {
        return NO;
    }
    return YES;
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (void)keyboardWillShow:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    CGRect endFrame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect converted = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(converted);
    _kbHeight = MAX(0, overlap);
    _kbDuration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue] ?: 0.25;
    _kbCurve = (UIViewAnimationCurve)[info[UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView animateWithDuration:_kbDuration
                          delay:0
                        options:(UIViewAnimationOptions)(_kbCurve << 16) | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self layoutGateSubviews];
    } completion:nil];
}

- (void)keyboardWillHide:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    _kbHeight = 0;
    _kbDuration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue] ?: 0.25;
    _kbCurve = (UIViewAnimationCurve)[info[UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView animateWithDuration:_kbDuration
                          delay:0
                        options:(UIViewAnimationOptions)(_kbCurve << 16) | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self layoutGateSubviews];
    } completion:nil];
}

- (void)layoutGateSubviews {
    _grad.frame = self.view.bounds;
    _particleHost.frame = self.view.bounds;
    [self setupParticlesIfNeeded];

    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat cardH = 216;

    CGFloat top = (_kbHeight > 0) ? MAX(28, H * 0.05) : (H * 0.15);
    CGFloat headerScale = (_kbHeight > 0) ? 0.85 : 1.0;
    CGFloat logoSize = 96 * headerScale;
    CGFloat innerLogo = 76 * headerScale;

    _logoCard.frame = CGRectMake((W - logoSize) / 2, top, logoSize, logoSize);
    _logoCard.layer.cornerRadius = 22 * headerScale;
    _logo.frame = CGRectMake((logoSize - innerLogo) / 2, (logoSize - innerLogo) / 2, innerLogo, innerLogo);
    _logo.layer.cornerRadius = 22 * headerScale;

    _title.frame = CGRectMake(16, CGRectGetMaxY(_logoCard.frame) + (_kbHeight > 0 ? 12 : 24), W - 32, 44);
    _sub.frame = CGRectMake(32, CGRectGetMaxY(_title.frame) + 4, W - 64, 42);
    _byline.frame = CGRectMake(16, CGRectGetMaxY(_sub.frame) + (_kbHeight > 0 ? 6 : 12), W - 32, 18);

    CGFloat defaultCardY = CGRectGetMaxY(_byline.frame) + (_kbHeight > 0 ? 12 : 22);
    CGFloat cardY = defaultCardY;
    if (_kbHeight > 0) {
        CGFloat maxAllowedBottom = H - _kbHeight - 14;
        CGFloat shiftedY = maxAllowedBottom - cardH;
        CGFloat minHeaderGap = CGRectGetMaxY(_byline.frame) + 10;
        cardY = MAX(minHeaderGap, MIN(defaultCardY, shiftedY));
    }

    _card.frame = CGRectMake(22, cardY, W - 44, cardH);
    CGFloat cw = _card.bounds.size.width;
    _keyLabel.frame = CGRectMake(20, 22, cw - 40, 15);
    _fieldBox.frame = CGRectMake(16, 47, cw - 32, 52);
    _field.frame = CGRectMake(14, 0, cw - 32 - 68, 52);
    _paste.frame = CGRectMake(cw - 32 - 62, 0, 54, 52);
    _err.frame = CGRectMake(18, 104, cw - 36, 20);
    _auth.frame = CGRectMake(16, 132, cw - 32, 52);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutGateSubviews];
}

- (void)textDidChange:(UITextField *)tf {
    if (_err.alpha > 0 && tf.text.length > 0) {
        _err.alpha = 0;
    }
    _fieldBox.layer.borderColor = (tf.text.length > 0
        ? [UIColor colorWithRed:.48 green:.25 blue:.75 alpha:.75]
        : [UIColor colorWithRed:.89 green:.86 blue:.94 alpha:1.0]).CGColor;
}

- (void)paste {
    UIImpactFeedbackGenerator *imp = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [imp prepare];
    [imp impactOccurred];

    NSString *s = UIPasteboard.generalPasteboard.string;
    if (s.length) {
        _field.text = s;
        [self textDidChange:_field];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self go]; return YES; }

- (void)fail:(NSString *)m {
    UINotificationFeedbackGenerator *notif = [UINotificationFeedbackGenerator new];
    [notif prepare];
    [notif notificationOccurred:UINotificationFeedbackTypeError];

    gBusy = NO;
    _auth.enabled = YES;
    [_auth setTitle:@"Authenticate" forState:UIControlStateNormal];
    _err.text = m ?: @"Failed.";
    _err.alpha = 1;
}

- (void)go {
    if (gBusy) return;

    UIImpactFeedbackGenerator *imp = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [imp prepare];
    [imp impactOccurred];

    NSString *raw = _field.text ?: @"";
    NSString *key = [[raw uppercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
    if (key.length < 10) { [self fail:@"Enter a valid key."]; return; }

    gBusy = YES;
    _auth.enabled = NO;
    [_auth setTitle:@"Authenticating…" forState:UIControlStateNormal];
    _err.alpha = 0;

    callAPI(@"/api/activate", @{@"key": key, @"hwid": hwid()}, ^(NSDictionary *j, NSString *e) {
        if (e) { [self fail:@"Connection failed. Check internet."]; return; }
        if (![j[@"ok"] boolValue]) { [self fail:j[@"msg"] ?: @"Failed."]; return; }

        UINotificationFeedbackGenerator *notif = [UINotificationFeedbackGenerator new];
        [notif prepare];
        [notif notificationOccurred:UINotificationFeedbackTypeSuccess];

        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        [d setObject:key forKey:K_KEY];
        [d setDouble:[j[@"expires_at"] doubleValue] forKey:K_EXP];
        [d synchronize];
        gBusy = NO;
        hideGate();
    });
}
@end

#pragma mark - lifecycle

static void checkLicense(BOOL silent);

static void stopTick(void) {
    if (gTick) {
        [gTick invalidate];
        gTick = nil;
    }
}

static void startTick(void) {
    if (gTick) return;
    NSTimer *t = [NSTimer timerWithTimeInterval:60 repeats:YES block:^(NSTimer *timer) {
        checkLicense(YES);
    }];
    [NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes];
    gTick = t;
}

static UIWindowScene *activeScene(void) {
    UIWindowScene *fallback = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class]) {
            UIWindowScene *ws = (UIWindowScene *)s;
            if (!fallback) fallback = ws;
            if (ws.activationState == UISceneActivationStateForegroundActive ||
                ws.activationState == UISceneActivationStateForegroundInactive) {
                return ws;
            }
        }
    }
    return fallback;
}

static void showGate(NSString *prefill, NSString *msg) {
    if (gGate) return;
    UIWindowScene *scene = activeScene();
    if (!scene) return;

    for (UIWindow *w in scene.windows) {
        if (w != gGate && !w.isHidden) {
            gApp = w;
            break;
        }
    }

    YumiGate *vc = [YumiGate new];
    vc.prefill = prefill;
    vc.message = msg;

    UIWindow *win = [[UIWindow alloc] initWithWindowScene:scene];
    win.windowLevel = UIWindowLevelAlert + 1;
    win.rootViewController = vc;
    win.hidden = NO;
    [win makeKeyAndVisible];
    gGate = win;
}

static void hideGate(void) {
    if (!gGate) return;
    UIWindow *closingWin = gGate;
    UIWindow *restoreWin = gApp;
    gGate = nil;
    gApp = nil;

    [closingWin endEditing:YES];
    closingWin.hidden = YES;
    closingWin.rootViewController = nil;
    if (restoreWin) {
        [restoreWin makeKeyWindow];
    }
    startTick();
}

static void checkLicense(BOOL silent) {
    if (gGate) return;
    if (!activeScene()) return;

    NSString *key = [NSUserDefaults.standardUserDefaults stringForKey:K_KEY];
    if (!key.length) {
        if (!silent) showGate(nil, nil);
        return;
    }

    callAPI(@"/api/validate", @{@"key": key, @"hwid": hwid()}, ^(NSDictionary *j, NSString *e) {
        if (e) {
            double exp = [NSUserDefaults.standardUserDefaults doubleForKey:K_EXP];
            if (exp > 0 && exp > NSDate.date.timeIntervalSince1970 * 1000) {
                startTick();
                return;
            }
            if (!silent) showGate(key, @"Could not reach the server.");
            return;
        }
        if (![j[@"ok"] boolValue]) {
            if (!silent) showGate(key, j[@"msg"] ?: @"Key invalid.");
            return;
        }
        [NSUserDefaults.standardUserDefaults setDouble:[j[@"expires_at"] doubleValue] forKey:K_EXP];
        startTick();
    });
}

static void triggerFastGateCheck(BOOL silent) {
    dispatch_async(dispatch_get_main_queue(), ^{
        checkLicense(silent);
        if (!gGate && !silent) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                checkLicense(NO);
            });
        }
    });
}

static void (*orig_appDidBecomeActive)(id, SEL, id) = NULL;
static void hooked_appDidBecomeActive(id self, SEL _cmd, id app) {
    if (orig_appDidBecomeActive) orig_appDidBecomeActive(self, _cmd, app);
    if (!gBootScheduled) {
        gBootScheduled = YES;
        triggerFastGateCheck(NO);
    } else if (!gGate) {
        checkLicense(YES);
    }
}

static void (*orig_appDidEnterBackground)(id, SEL, id) = NULL;
static void hooked_appDidEnterBackground(id self, SEL _cmd, id app) {
    stopTick();
    if (orig_appDidEnterBackground) orig_appDidEnterBackground(self, _cmd, app);
}

static void installRuntimeHooks(void) {
    Class appCls = objc_getClass("UIApplication");
    if (!appCls) return;

    SEL activeSel = @selector(applicationDidBecomeActive:);
    Method activeMethod = class_getInstanceMethod(appCls, activeSel);
    if (activeMethod) {
        orig_appDidBecomeActive = (void (*)(id, SEL, id))method_getImplementation(activeMethod);
        method_setImplementation(activeMethod, (IMP)hooked_appDidBecomeActive);
    }

    SEL bgSel = @selector(applicationDidEnterBackground:);
    Method bgMethod = class_getInstanceMethod(appCls, bgSel);
    if (bgMethod) {
        orig_appDidEnterBackground = (void (*)(id, SEL, id))method_getImplementation(bgMethod);
        method_setImplementation(bgMethod, (IMP)hooked_appDidEnterBackground);
    }
}

__attribute__((constructor))
static void yumiFovInit(void) {
    installRuntimeHooks();
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UISceneDidActivateNotification
                    object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        if (!gBootScheduled) {
            gBootScheduled = YES;
            triggerFastGateCheck(NO);
        } else if (!gGate) {
            checkLicense(YES);
        }
    }];
}