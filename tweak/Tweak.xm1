#import <UIKit/UIKit.h>

static BOOL gShown = NO;

static void showTestAlert(void) {
    if (gShown) return;
    gShown = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindowScene *scene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene *)s;
                break;
            }
        }
        if (!scene) {
            for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
                if ([s isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)s; break; }
            }
        }
        UIViewController *topVC = nil;
        for (UIWindow *w in scene.windows) {
            if (w.isKeyWindow && w.rootViewController) { topVC = w.rootViewController; break; }
        }
        if (!topVC) {
            for (UIWindow *w in scene.windows) {
                if (w.rootViewController) { topVC = w.rootViewController; break; }
            }
        }
        while (topVC.presentedViewController) {
            topVC = topVC.presentedViewController;
        }
        if (!topVC) return;

        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Yumi Test"
                                                                   message:@"Dylib loaded cleanly!"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [topVC presentViewController:ac animated:YES completion:nil];
    });
}

%ctor {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                  object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
        showTestAlert();
    }];
}
