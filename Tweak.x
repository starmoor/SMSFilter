#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <os/log.h>
#import "Common/STOConfig.h"

@interface BBContent : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *message;
@end

@interface BBBulletin : NSObject
@property (nonatomic, copy) NSString *sectionID;
@property (nonatomic, copy) NSString *bulletinID;
@property (nonatomic, copy) NSString *publisherBulletinID;
@property (nonatomic, copy) NSString *threadID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong) BBContent *content;
@property (nonatomic, strong) NSDate *date;
@end

@interface BBBulletinRequest : BBBulletin
@end

@interface BBServer : NSObject
- (void)publishBulletin:(BBBulletin *)bulletin destinations:(unsigned long long)destinations;
- (void)publishBulletinRequest:(BBBulletinRequest *)request destinations:(unsigned long long)destinations;
- (void)_publishBulletinRequest:(BBBulletinRequest *)request
                   forSectionID:(NSString *)sectionID
                forDestinations:(unsigned long long)destinations;
@end

static NSString *const kMobileSMSSectionID = @"com.apple.MobileSMS";
// BBServer destination mask for the self-test bulletin; 14 works on iOS 17 (individual bit meanings unverified).
static unsigned long long const kSelfTestDestinations = 14;
static __weak BBServer *gBBServer = nil;
static os_log_t gLog = nil;

static inline NSString *STOFirstNonEmpty(NSString *a, NSString *b, NSString *fallback) {
    if (a.length > 0) return a;
    if (b.length > 0) return b;
    return fallback;
}

static BOOL STOShouldSuppressBulletin(BBBulletin *bulletin, NSString *sectionIDOverride) {
    if (!bulletin) return NO;

    NSString *sectionID = STOFirstNonEmpty(sectionIDOverride, bulletin.sectionID, nil);
    if (![sectionID isEqualToString:kMobileSMSSectionID]) {
        return NO;
    }

    NSString *title    = bulletin.title;
    NSString *subtitle = bulletin.subtitle;
    NSString *message  = bulletin.message;

    if ((title.length == 0 || message.length == 0) && [bulletin respondsToSelector:@selector(content)]) {
        BBContent *content = bulletin.content;
        title    = STOFirstNonEmpty(title, content.title, nil);
        subtitle = STOFirstNonEmpty(subtitle, content.subtitle, nil);
        message  = STOFirstNonEmpty(message, content.message, nil);
    }

    STOConfig *config = [STOConfig shared];
    NSString *matched = [config matchedRuleForSender:title
                                            subtitle:subtitle
                                             message:message
                                            threadID:bulletin.threadID];
    if (matched.length == 0) {
        return NO;
    }

    NSString *sender = STOFirstNonEmpty(title, subtitle, kSTOUnknownSender);
    NSString *body   = STOFirstNonEmpty(message, subtitle, @"");
    NSString *bid    = STOFirstNonEmpty(bulletin.publisherBulletinID, bulletin.bulletinID, nil);

    [config appendLogWithSender:sender
                           body:body
                 matchedKeyword:matched
                       threadID:bulletin.threadID
                     bulletinID:bid];

    if (gLog) {
        os_log_info(gLog, "Suppressed SMS matched=%{public}@ sender=%{private}@", matched, sender);
    }
    return YES;
}

static NSString *STOFirstPlainRule(NSArray<NSString *> *rules) {
    for (NSString *rule in rules) {
        if (rule.length > 0 && ![STOConfig isRegexRule:rule]) {
            return rule;
        }
    }
    return nil;
}

static void STORunSelfTest(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    BBServer *server = gBBServer;
    if (!server) {
        if (gLog) os_log_error(gLog, "Self-test skipped: BBServer not captured");
        return;
    }

    NSString *plainKeyword = STOFirstPlainRule(config.keywords);
    NSString *plainSender  = plainKeyword ? nil : STOFirstPlainRule(config.senderRules);
    if (!plainKeyword && !plainSender) {
        if (gLog) os_log_info(gLog, "Self-test skipped: no plain block rule");
        return;
    }

    Class reqClass = objc_getClass("BBBulletinRequest");
    if (!reqClass) return;

    BBBulletinRequest *req = [[reqClass alloc] init];
    req.sectionID = kMobileSMSSectionID;
    req.publisherBulletinID = [NSString stringWithFormat:@"sotto-test-%@", [[NSUUID UUID] UUIDString]];
    req.date = [NSDate date];

    if (plainKeyword) {
        req.threadID = @"SMS;-;106900000000";
        req.title = @"106900000000（模拟测试）";
        req.message = [NSString stringWithFormat:@"【模拟测试】命中「%@」的测试短信。", plainKeyword];
    } else {
        NSString *testSender = [NSString stringWithFormat:@"%@0000", plainSender];
        req.threadID = [NSString stringWithFormat:@"SMS;-;%@", testSender];
        req.title = testSender;
        req.message = @"【模拟测试】发件人号段拦截测试短信。";
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [server publishBulletinRequest:req destinations:kSelfTestDestinations];
    });
}

static void STODarwinCallback(CFNotificationCenterRef center,
                              void *observer,
                              CFStringRef name,
                              const void *object,
                              CFDictionaryRef userInfo) {
    NSString *notifName = (__bridge NSString *)name;
    if ([notifName isEqualToString:kSTOPrefsChangedNotification]) {
        STOConfig *config = [STOConfig shared];
        [config reloadConfig];
        if (gLog) {
            os_log_info(gLog, "Reloaded config: enabled=%d keywords=%lu senders=%lu allow=%lu",
                        config.isEnabled,
                        (unsigned long)config.keywords.count,
                        (unsigned long)config.senderRules.count,
                        (unsigned long)config.allowKeywords.count);
        }
    } else if ([notifName isEqualToString:kSTOSelfTestNotification]) {
        STORunSelfTest();
    }
}

%hook BBServer

- (id)initWithQueue:(id)queue {
    id obj = %orig;
    if (obj) gBBServer = obj;
    return obj;
}

- (id)initWithQueue:(id)queue
dataProviderManager:(id)dpm
        syncService:(id)sync
 dismissalSyncCache:(id)cache
   observerListener:(id)obs
    conduitListener:(id)conduit
   settingsListener:(id)settings {
    id obj = %orig;
    if (obj) gBBServer = obj;
    return obj;
}

- (void)publishBulletinRequest:(BBBulletinRequest *)request destinations:(unsigned long long)destinations {
    if (!gBBServer) gBBServer = self;
    if (STOShouldSuppressBulletin(request, nil)) return;
    %orig;
}

- (void)_publishBulletinRequest:(BBBulletinRequest *)request
                   forSectionID:(NSString *)sectionID
                forDestinations:(unsigned long long)destinations {
    if (!gBBServer) gBBServer = self;
    if (STOShouldSuppressBulletin(request, sectionID)) return;
    %orig;
}

- (void)publishBulletin:(BBBulletin *)bulletin destinations:(unsigned long long)destinations {
    if (!gBBServer) gBBServer = self;
    if (STOShouldSuppressBulletin(bulletin, nil)) return;
    %orig;
}

%end

%ctor {
    gLog = os_log_create("com.starmoor.smsfilter", "SpringBoard");
    STOConfig *config = [STOConfig shared];

    [STOConfig addDarwinObserver:NULL
                            name:kSTOPrefsChangedNotification
                        callback:STODarwinCallback
                        coalesce:NO];
    [STOConfig addDarwinObserver:NULL
                            name:kSTOSelfTestNotification
                        callback:STODarwinCallback
                        coalesce:NO];

    os_log_info(gLog, "Sotto initialized (enabled=%d, keywords=%lu, senders=%lu, allow=%lu)",
                config.isEnabled,
                (unsigned long)config.keywords.count,
                (unsigned long)config.senderRules.count,
                (unsigned long)config.allowKeywords.count);
}
