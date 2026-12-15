#pragma mark - lifecycle

static void checkLicense(BOOL silent);
static BOOL gSceneObserverAdded = NO;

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
    [UIView animateWithDuration:0.20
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

    if (!gSceneObserverAdded) {
        gSceneObserverAdded = YES;
    }
}