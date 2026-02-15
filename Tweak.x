#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <os/log.h>
#import "Common/NXSMSFConfig.h"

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
static __weak BBServer *gBBServer = nil;
static os_log_t gLog = nil;

static inline NSString *NXFirstNonEmpty(NSString *a, NSString *b, NSString *fallback) {
    if (a.length > 0) return a;
    if (b.length > 0) return b;
    return fallback;
}

static BOOL NXSMSFShouldSuppressBulletin(BBBulletin *bulletin, NSString *sectionIDOverride) {
    if (!bulletin) return NO;

    NSString *sectionID = NXFirstNonEmpty(sectionIDOverride, bulletin.sectionID, nil);
    if (![sectionID isEqualToString:kMobileSMSSectionID]) {
        return NO;
    }

    NSString *title    = bulletin.title;
    NSString *subtitle = bulletin.subtitle;
    NSString *message  = bulletin.message;

    if ((title.length == 0 || message.length == 0) && [bulletin respondsToSelector:@selector(content)]) {
        BBContent *content = bulletin.content;
        title    = NXFirstNonEmpty(title, content.title, nil);
        subtitle = NXFirstNonEmpty(subtitle, content.subtitle, nil);
        message  = NXFirstNonEmpty(message, content.message, nil);
    }

    NXSMSFConfig *config = [NXSMSFConfig shared];
    NSString *matched = [config matchedKeywordForSender:title subtitle:subtitle message:message];
    if (matched.length == 0) {
        return NO;
    }

    NSString *sender = NXFirstNonEmpty(title, subtitle, kNXSMSFUnknownSender);
    NSString *body   = NXFirstNonEmpty(message, subtitle, @"");
    NSString *bid    = NXFirstNonEmpty(bulletin.publisherBulletinID, bulletin.bulletinID, nil);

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

static void NXSMSFRunSelfTest(void) {
    NXSMSFConfig *config = [NXSMSFConfig shared];
    [config reloadConfig];

    BBServer *server = gBBServer;
    if (!server) {
        if (gLog) os_log_error(gLog, "Self-test skipped: BBServer not captured");
        return;
    }

    NSString *keyword = config.keywords.firstObject;
    if (keyword.length == 0) {
        if (gLog) os_log_info(gLog, "Self-test skipped: no keywords");
        return;
    }

    Class reqClass = objc_getClass("BBBulletinRequest");
    if (!reqClass) return;

    BBBulletinRequest *req = [[reqClass alloc] init];
    req.sectionID = kMobileSMSSectionID;
    req.publisherBulletinID = [NSString stringWithFormat:@"nxsmsf-test-%@", [[NSUUID UUID] UUIDString]];
    req.threadID = @"SMS;-;106900000000";
    req.title = @"106900000000（模拟测试）";
    req.message = [NSString stringWithFormat:@"【模拟测试】命中关键词「%@」的测试短信。", keyword];
    req.date = [NSDate date];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [server publishBulletinRequest:req destinations:14];
    });
}

static void NXSMSFDarwinCallback(CFNotificationCenterRef center,
                                 void *observer,
                                 CFStringRef name,
                                 const void *object,
                                 CFDictionaryRef userInfo) {
    NSString *notifName = (__bridge NSString *)name;
    if ([notifName isEqualToString:kNXSMSFPrefsChangedNotification]) {
        NXSMSFConfig *config = [NXSMSFConfig shared];
        [config reloadConfig];
        if (gLog) {
            os_log_info(gLog, "Reloaded config: enabled=%d keywords=%lu",
                        config.isEnabled, (unsigned long)config.keywords.count);
        }
    } else if ([notifName isEqualToString:kNXSMSFSelfTestNotification]) {
        NXSMSFRunSelfTest();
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
    if (NXSMSFShouldSuppressBulletin(request, nil)) return;
    %orig;
}

- (void)_publishBulletinRequest:(BBBulletinRequest *)request
                   forSectionID:(NSString *)sectionID
                forDestinations:(unsigned long long)destinations {
    if (!gBBServer) gBBServer = self;
    if (NXSMSFShouldSuppressBulletin(request, sectionID)) return;
    %orig;
}

- (void)publishBulletin:(BBBulletin *)bulletin destinations:(unsigned long long)destinations {
    if (!gBBServer) gBBServer = self;
    if (NXSMSFShouldSuppressBulletin(bulletin, nil)) return;
    %orig;
}

%end

%ctor {
    gLog = os_log_create("com.nx.smsfilter", "SpringBoard");
    NXSMSFConfig *config = [NXSMSFConfig shared];

    [NXSMSFConfig addDarwinObserver:NULL
                               name:kNXSMSFPrefsChangedNotification
                           callback:NXSMSFDarwinCallback
                           coalesce:NO];
    [NXSMSFConfig addDarwinObserver:NULL
                               name:kNXSMSFSelfTestNotification
                           callback:NXSMSFDarwinCallback
                           coalesce:NO];

    os_log_info(gLog, "nxsmsfilter initialized (enabled=%d, keywords=%lu)",
                config.isEnabled, (unsigned long)config.keywords.count);
}
