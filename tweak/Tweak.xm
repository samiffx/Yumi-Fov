#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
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

#pragma mark - soft orb helper

static UIImage *softOrbImage(CGFloat diameter, UIColor *color) {
    CGFloat scale = UIScreen.mainScreen.scale;
    if (scale < 1.0) scale = 2.0;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = scale;
    fmt.opaque = NO;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(diameter, diameter)
                                                                             format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        CGContextRef cg = ctx.CGContext;
        CGFloat r = 0, g = 0, b = 0, a = 1;
        [color getRed:&r green:&g blue:&b alpha:&a];

        CGFloat locations[3] = { 0.0, 0.45, 1.0 };
        CGColorRef c0 = [UIColor colorWithRed:r green:g blue:b alpha:a].CGColor;
        CGColorRef c1 = [UIColor colorWithRed:r green:g blue:b alpha:a * 0.42].CGColor;
        CGColorRef c2 = [UIColor colorWithRed:r green:g blue:b alpha:0.0].CGColor;
        CFArrayRef colors = CFArrayCreate(NULL, (const void *[]){ c0, c1, c2 }, 3, &kCFTypeArrayCallBacks);

        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef grad = CGGradientCreateWithColors(space, colors, locations);
        CGPoint center = CGPointMake(diameter * 0.5, diameter * 0.5);
        CGContextDrawRadialGradient(cg, grad, center, 0, center, diameter * 0.5, kCGGradientDrawsAfterEndLocation);

        CGGradientRelease(grad);
        CGColorSpaceRelease(space);
        CFRelease(colors);
    }];
}

#pragma mark - gate

static void hideGate(void);

@interface YumiGate : UIViewController <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, copy) NSString *prefill;
@property (nonatomic, copy) NSString *message;
@end

@implementation YumiGate {
    UIView *_logoCard; UIImageView *_logo; UILabel *_title, *_sub, *_byline, *_keyLabel, *_err;
    UIView *_fieldBox; UITextField *_field; UIButton *_paste, *_auth; UIView *_card;
    CAGradientLayer *_grad;
    UIView *_orbHost;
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
    _kbDuration = 0.28;
    _kbCurve = UIViewAnimationCurveEaseInOut;

    _grad = [CAGradientLayer layer];
    _grad.colors = @[(id)[UIColor colorWithRed:.968 green:.948 blue:1.0 alpha:1.0].CGColor,
                     (id)[UIColor colorWithRed:.925 green:.888 blue:.985 alpha:1.0].CGColor,
                     (id)[UIColor colorWithRed:.885 green:.830 blue:.968 alpha:1.0].CGColor];
    _grad.locations = @[@0.0, @0.55, @1.0];
    _grad.startPoint = CGPointMake(0.1, 0.0);
    _grad.endPoint = CGPointMake(0.9, 1.0);
    [self.view.layer addSublayer:_grad];

    _orbHost = [UIView new];
    _orbHost.userInteractionEnabled = NO;
    _orbHost.backgroundColor = UIColor.clearColor;
    [self.view addSubview:_orbHost];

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
    _card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.96];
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

    // 1. Soft glowing bokeh orbs drifting smoothly across the background
    for (int i = 0; i < 11; i++) {
        CGFloat diam = 42.0 + (CGFloat)arc4random_uniform(46);
        UIColor *orbCol = (i % 2 == 0)
            ? [UIColor colorWithRed:0.64 green:0.46 blue:0.93 alpha:0.24]
            : [UIColor colorWithRed:0.54 green:0.32 blue:0.86 alpha:0.18];

        CALayer *orb = [CALayer layer];
        orb.bounds = CGRectMake(0, 0, diam, diam);
        orb.contents = (__bridge id)softOrbImage(diam, orbCol).CGImage;

        CGFloat x = (CGFloat)arc4random_uniform((uint32_t)MAX(1, W));
        CGFloat y = (CGFloat)arc4random_uniform((uint32_t)MAX(1, H));
        orb.position = CGPointMake(x, y);
        [_orbHost.layer addSublayer:orb];

        CFTimeInterval dur = 6.5 + (arc4random_uniform(450) / 100.0);
        CFTimeInterval offset = -(arc4random_uniform(700) / 100.0);
        CGFloat dx = ((CGFloat)arc4random_uniform(44) - 22.0);
        CGFloat dy = ((CGFloat)arc4random_uniform(44) - 22.0);

        CAKeyframeAnimation *move = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        move.values = @[
            [NSValue valueWithCGPoint:CGPointMake(x, y)],
            [NSValue valueWithCGPoint:CGPointMake(x + dx, y + dy * 0.6)],
            [NSValue valueWithCGPoint:CGPointMake(x - dx * 0.7, y - dy * 0.8)],
            [NSValue valueWithCGPoint:CGPointMake(x, y)]
        ];
        move.keyTimes = @[@0.0, @0.35, @0.72, @1.0];
        move.duration = dur;
        move.repeatCount = HUGE_VALF;
        move.timeOffset = offset;
        move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        move.removedOnCompletion = NO;
        [orb addAnimation:move forKey:@"orbMove"];

        CABasicAnimation *scaleAnim = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scaleAnim.fromValue = @(0.88);
        scaleAnim.toValue = @(1.15);
        scaleAnim.duration = dur * 0.9;
        scaleAnim.autoreverses = YES;
        scaleAnim.repeatCount = HUGE_VALF;
        scaleAnim.timeOffset = offset;
        scaleAnim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        scaleAnim.removedOnCompletion = NO;
        [orb addAnimation:scaleAnim forKey:@"orbScale"];
    }

    // 2. Crisp tilted square/diamond particles drifting & rotating smoothly
    for (int i = 0; i < 24; i++) {
        CGFloat sz = 7.0 + (CGFloat)arc4random_uniform(9);
        CGFloat x = 12.0 + (CGFloat)arc4random_uniform((uint32_t)MAX(1, W - 24));
        CGFloat y = 20.0 + (CGFloat)arc4random_uniform((uint32_t)MAX(1, H - 40));

        CALayer *sq = [CALayer layer];
        sq.bounds = CGRectMake(0, 0, sz, sz);
        sq.position = CGPointMake(x, y);
        sq.cornerRadius = MAX(2.0, sz * 0.25);

        CGFloat r = 0.57 + (arc4random_uniform(15) / 100.0);
        CGFloat g = 0.36 + (arc4random_uniform(17) / 100.0);
        CGFloat b = 0.89 + (arc4random_uniform(11) / 100.0);
        CGFloat a = 0.22 + (arc4random_uniform(24) / 100.0);
        sq.backgroundColor = [UIColor colorWithRed:r green:g blue:b alpha:a].CGColor;

        CGFloat initAngle = (((CGFloat)arc4random_uniform(90)) - 45.0) * M_PI / 180.0;
        sq.transform = CATransform3DMakeRotation(initAngle, 0, 0, 1);
        [_particleHost.layer addSublayer:sq];

        CFTimeInterval dur = 4.2 + (arc4random_uniform(320) / 100.0);
        CFTimeInterval offset = -(arc4random_uniform(600) / 100.0);
        CGFloat dirX = (i % 2 == 0 ? 1.0 : -1.0) * (10.0 + arc4random_uniform(18));
        CGFloat dirY = -14.0 - (CGFloat)arc4random_uniform(22);

        CAKeyframeAnimation *drift = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        drift.values = @[
            [NSValue valueWithCGPoint:CGPointMake(x, y)],
            [NSValue valueWithCGPoint:CGPointMake(x + dirX * 0.65, y + dirY * 0.5)],
            [NSValue valueWithCGPoint:CGPointMake(x - dirX * 0.35, y + dirY)],
            [NSValue valueWithCGPoint:CGPointMake(x, y)]
        ];
        drift.keyTimes = @[@0.0, @0.38, @0.75, @1.0];
        drift.duration = dur;
        drift.repeatCount = HUGE_VALF;
        drift.timeOffset = offset;
        drift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        drift.removedOnCompletion = NO;
        [sq addAnimation:drift forKey:@"sqDrift"];

        CGFloat rotSpan = ((i % 3 == 0 ? -1.0 : 1.0) * (0.35 + (arc4random_uniform(40) / 100.0)));
        CABasicAnimation *rot = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        rot.fromValue = @(initAngle - rotSpan * 0.5);
        rot.toValue = @(initAngle + rotSpan * 0.5);
        rot.duration = dur * 1.1;
        rot.autoreverses = YES;
        rot.repeatCount = HUGE_VALF;
        rot.timeOffset = offset;
        rot.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        rot.removedOnCompletion = NO;
        [sq addAnimation:rot forKey:@"sqRot"];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_hasAppeared) return;
    _hasAppeared = YES;

    _card.alpha = 0;
    _card.transform = CGAffineTransformMakeTranslation(0, 18);
    _logoCard.alpha = 0;
    _logoCard.transform = CGAffineTransformMakeScale(0.92, 0.92);

    [UIView animateWithDuration:0.50
                          delay:0.02
         usingSpringWithDamping:0.86
          initialSpringVelocity:0.4
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_logoCard.alpha = 1;
        self->_logoCard.transform = CGAffineTransformIdentity;
        self->_card.alpha = 1;
        self->_card.transform = CGAffineTransformIdentity;
    } completion:nil];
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
    _kbDuration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue] ?: 0.28;
    _kbCurve = (UIViewAnimationCurve)[info[UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView animateWithDuration:_kbDuration
                          delay:0
         usingSpringWithDamping:0.9
          initialSpringVelocity:0.3
                        options:(UIViewAnimationOptions)(_kbCurve << 16) | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self layoutGateSubviews];
    } completion:nil];
}

- (void)keyboardWillHide:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    _kbHeight = 0;
    _kbDuration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue] ?: 0.28;
    _kbCurve = (UIViewAnimationCurve)[info[UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView animateWithDuration:_kbDuration
                          delay:0
         usingSpringWithDamping:0.9
          initialSpringVelocity:0.3
                        options:(UIViewAnimationOptions)(_kbCurve << 16) | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [self layoutGateSubviews];
    } completion:nil];
}

- (void)layoutGateSubviews {
    _grad.frame = self.view.bounds;
    _orbHost.frame = self.view.bounds;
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
        [UIView animateWithDuration:0.2 animations:^{
            self->_err.alpha = 0;
        }];
    }
    UIColor *activeBorder = tf.text.length > 0
        ? [UIColor colorWithRed:.48 green:.25 blue:.75 alpha:.75]
        : [UIColor colorWithRed:.89 green:.86 blue:.94 alpha:1.0];

    [UIView animateWithDuration:0.22
                          delay:0
         usingSpringWithDamping:0.82
          initialSpringVelocity:0.3
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_fieldBox.layer.borderColor = activeBorder.CGColor;
        self->_fieldBox.transform = CGAffineTransformMakeScale(1.008, 1.008);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.18 animations:^{
            self->_fieldBox.transform = CGAffineTransformIdentity;
        }];
    }];
}

- (void)paste {
    UIImpactFeedbackGenerator *imp = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [imp prepare];
    [imp impactOccurred];

    [UIView animateWithDuration:0.12 animations:^{
        self->_paste.transform = CGAffineTransformMakeScale(0.92, 0.92);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.18
                              delay:0
             usingSpringWithDamping:0.75
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_paste.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];

    NSString *s = UIPasteboard.generalPasteboard.string;
    if (s.length) {
        [UIView transitionWithView:self->_field
                          duration:0.22
                           options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                        animations:^{
            self->_field.text = s;
        } completion:nil];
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
    _err.transform = CGAffineTransformMakeTranslation(0, 6);

    [UIView animateWithDuration:0.28
                          delay:0
         usingSpringWithDamping:0.8
          initialSpringVelocity:0.4
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_err.alpha = 1;
        self->_err.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)go {
    if (gBusy) return;

    UIImpactFeedbackGenerator *imp = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [imp prepare];
    [imp impactOccurred];

    [UIView animateWithDuration:0.12 animations:^{
        self->_auth.transform = CGAffineTransformMakeScale(0.96, 0.96);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.2
                              delay:0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_auth.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];

    NSString *raw = _field.text ?: @"";
    NSString *key = [[raw uppercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
    if (key.length < 10) { [self fail:@"Enter a valid key."]; return; }

    gBusy = YES;
    _auth.enabled = NO;
    [_auth setTitle:@"Authenticating…" forState:UIControlStateNormal];
    [UIView animateWithDuration:0.18 animations:^{
        self->_err.alpha = 0;
    }];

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
    [UIView animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        closingWin.alpha = 0;
        closingWin.transform = CGAffineTransformMakeScale(0.97, 0.97);
    } completion:^(BOOL finished) {
        closingWin.hidden = YES;
        closingWin.rootViewController = nil;
        if (restoreWin) {
            [restoreWin makeKeyWindow];
        }
    }];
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

%ctor {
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

    [nc addObserverForName:UIApplicationDidBecomeActiveNotification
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