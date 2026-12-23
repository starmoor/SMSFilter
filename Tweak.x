#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <os/log.h>
#import <unistd.h>
#import "Common/STOConfig.h"
#import "Common/STOClass0Filter.h"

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

@interface SBSRemoteAlertDefinition : NSObject
- (instancetype)initWithServiceName:(NSString *)serviceName viewControllerClassName:(NSString *)vcClassName;
@property (nonatomic, readonly, copy) NSString *serviceName;
@property (nonatomic, readonly, copy) NSString *viewControllerClassName;
@end

@interface SBSRemoteAlertConfigurationContext : NSObject
@property (nonatomic, copy) NSSet *actions;
@property (nonatomic, copy) NSDictionary *userInfo;
@end

@interface SBRemoteTransientOverlaySession : NSObject
@property (nonatomic, readonly, copy) SBSRemoteAlertDefinition *definition;
@property (nonatomic, readonly, copy) NSString *sessionID;
- (void)activateWithContext:(id)context;
- (void)invalidate;
@end

@interface SBRemoteAlertHandleServer : NSObject
- (id)initWithSessionManager:(id)sessionManager;
- (id)createRemoteAlertHandleContextWithDefinition:(SBSRemoteAlertDefinition *)definition
                              configurationContext:(SBSRemoteAlertConfigurationContext *)configurationContext;
- (id)remoteAlertHandleContextsForDefinition:(SBSRemoteAlertDefinition *)definition
                         allowsCreationValue:(NSNumber *)allowsCreationValue
                        configurationContext:(SBSRemoteAlertConfigurationContext *)configurationContext;
@end

static NSString *const kMobileSMSSectionID = @"com.apple.MobileSMS";
// BBServer destination mask for the self-test bulletin; 14 works on iOS 17 (individual bit meanings unverified).
static unsigned long long const kSelfTestDestinations = 14;
static __weak BBServer *gBBServer = nil;
static __weak SBRemoteAlertHandleServer *gRemoteAlertServer = nil;
static os_log_t gLog = nil;

// Runtime diagnostic counters (SpringBoard process lifetime)
static os_unfair_lock gStatsLock = OS_UNFAIR_LOCK_INIT;
static NSTimeInterval gStartedAt = 0;
static NSUInteger gBlockedCount = 0;
static NSUInteger gClass0BlockedCount = 0;
static NSUInteger gAllowedCount = 0;
static NSUInteger gUnmatchedCount = 0;
static NSUInteger gDisabledCount = 0;
static NSDictionary<NSString *, id> *gLastDecision = nil;

static inline NSString *STOFirstNonEmpty(NSString *a, NSString *b, NSString *fallback) {
    if (a.length > 0) return a;
    if (b.length > 0) return b;
    return fallback;
}

static void STORecordDecision(STOMatchResult *result, BOOL isClass0) {
    NSString *actionName = [STOMatchResult nameForAction:result.action];
    NSMutableDictionary<NSString *, id> *decision = [NSMutableDictionary dictionaryWithCapacity:3];
    decision[@"timestamp"] = @([[NSDate date] timeIntervalSince1970]);
    decision[@"action"]    = actionName;
    if (result.matchedRule.length > 0) {
        decision[@"matchedRule"] = result.matchedRule;
    }

    os_unfair_lock_lock(&gStatsLock);
    switch (result.action) {
        case STOMatchActionBlocked:
            gBlockedCount++;
            if (isClass0) gClass0BlockedCount++;
            break;
        case STOMatchActionAllowed:   gAllowedCount++;   break;
        case STOMatchActionDisabled:  gDisabledCount++;  break;
        case STOMatchActionNoRules:
        case STOMatchActionUnmatched: gUnmatchedCount++; break;
    }
    gLastDecision = [decision copy];
    os_unfair_lock_unlock(&gStatsLock);
}

static void STODumpRuntimeState(void) {
    STOConfig *config = [STOConfig shared];
    BOOL bbCaptured = (gBBServer != nil);
    BOOL remoteAlertCaptured = (gRemoteAlertServer != nil);

    os_unfair_lock_lock(&gStatsLock);
    NSTimeInterval startedAt      = gStartedAt;
    NSUInteger blockedCount       = gBlockedCount;
    NSUInteger class0BlockedCount = gClass0BlockedCount;
    NSUInteger allowedCount       = gAllowedCount;
    NSUInteger unmatchedCount     = gUnmatchedCount;
    NSUInteger disabledCount      = gDisabledCount;
    NSDictionary *lastDecision    = gLastDecision;
    os_unfair_lock_unlock(&gStatsLock);

    NSString *class0ModeName = [STOClass0Filter nameForMode:config.class0Mode];
    NSMutableDictionary<NSString *, id> *snapshot = [NSMutableDictionary dictionaryWithCapacity:15];
    snapshot[@"pid"]                         = @(getpid());
    snapshot[@"startedAt"]                   = @(startedAt);
    snapshot[@"dumpedAt"]                    = @([[NSDate date] timeIntervalSince1970]);
    snapshot[@"bbServerCaptured"]            = @(bbCaptured);
    snapshot[@"remoteAlertServerCaptured"]   = @(remoteAlertCaptured);
    snapshot[@"enabled"]                     = @(config.isEnabled);
    snapshot[@"class0Mode"]                  = class0ModeName;
    snapshot[@"keywordCount"]                = @(config.keywords.count);
    snapshot[@"senderRuleCount"]             = @(config.senderRules.count);
    snapshot[@"allowRuleCount"]              = @(config.allowKeywords.count);
    snapshot[@"blockedCount"]                = @(blockedCount);
    snapshot[@"class0BlockedCount"]          = @(class0BlockedCount);
    snapshot[@"allowedCount"]                = @(allowedCount);
    snapshot[@"unmatchedCount"]              = @(unmatchedCount);
    snapshot[@"disabledCount"]               = @(disabledCount);
    if (lastDecision) {
        snapshot[@"lastDecision"] = lastDecision;
    }

    [STOConfig writeDiagnosticSnapshot:[snapshot copy]];

    if (gLog) {
        os_log_info(gLog, "[SMSFilter] State snapshot pid=%d bbServer=%d remoteAlertServer=%d enabled=%d class0Mode=%{public}@ rules=%lu/%lu/%lu blocked=%lu class0Blocked=%lu allowed=%lu unmatched=%lu",
                    getpid(),
                    bbCaptured,
                    remoteAlertCaptured,
                    config.isEnabled,
                    class0ModeName,
                    (unsigned long)config.keywords.count,
                    (unsigned long)config.senderRules.count,
                    (unsigned long)config.allowKeywords.count,
                    (unsigned long)blockedCount,
                    (unsigned long)class0BlockedCount,
                    (unsigned long)allowedCount,
                    (unsigned long)unmatchedCount);
    }
}

static void STOResetRuntimeStats(void) {
    os_unfair_lock_lock(&gStatsLock);
    gBlockedCount = 0;
    gClass0BlockedCount = 0;
    gAllowedCount = 0;
    gUnmatchedCount = 0;
    gDisabledCount = 0;
    gLastDecision = nil;
    os_unfair_lock_unlock(&gStatsLock);

    STODumpRuntimeState();
    if (gLog) {
        os_log_info(gLog, "[SMSFilter] Runtime stats reset");
    }
}

static BOOL STOShouldBlockClass0SMS(SBSRemoteAlertDefinition *definition,
                                    SBSRemoteAlertConfigurationContext *configContext,
                                    NSString *dedupID,
                                    BOOL requireBlockAll) {
    if (![STOClass0Filter isClass0Definition:definition]) {
        return NO;
    }

    STOConfig *config = [STOConfig shared];
    if (requireBlockAll && config.class0Mode != STOClass0FilterModeBlockAll) {
        return NO;
    }

    NSString *rawSender = nil;
    NSString *rawBody = nil;
    [STOClass0Filter extractSender:&rawSender body:&rawBody fromConfigurationContext:configContext];

    STOMatchResult *result = [config evaluateClass0WithSender:rawSender body:rawBody];
    STORecordDecision(result, YES);

    if (!result.isBlocked) {
        if (gLog) {
            os_log_info(gLog, "[SMSFilter] Passed Class 0 SMS: enabled=%d mode=%{public}@ action=%{public}@",
                        config.isEnabled,
                        [STOClass0Filter nameForMode:config.class0Mode],
                        [STOMatchResult nameForAction:result.action]);
        }
        return NO;
    }

    NSString *sender  = STOFirstNonEmpty(rawSender, nil, kSTOClass0FallbackSender);
    NSString *body    = STOFirstNonEmpty(rawBody, nil, kSTOClass0FallbackBody);
    NSString *matched = STOFirstNonEmpty(result.matchedRule, nil, kSTOClass0MatchedRule);

    // Give each Class 0 event a distinct ID unless tied to a specific overlay session,
    // so back-to-back Class 0 messages with fallback text aren't dropped by 5s content dedup.
    NSString *logBulletinID = dedupID.length > 0
        ? dedupID
        : [NSString stringWithFormat:@"class0-%@", [[NSUUID UUID] UUIDString]];

    [config appendLogWithSender:sender
                           body:body
                 matchedKeyword:matched
                       threadID:nil
                     bulletinID:logBulletinID];

    if (gLog) {
        os_log_info(gLog, "[SMSFilter] Blocked Class 0 SMS matched=%{public}@ sender=%{private}@", matched, sender);
    }
    return YES;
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
    STOMatchResult *result = [config evaluateSender:title
                                           subtitle:subtitle
                                            message:message
                                           threadID:bulletin.threadID];
    STORecordDecision(result, NO);

    if (!result.isBlocked) {
        if (gLog) {
            if (result.action == STOMatchActionAllowed) {
                os_log_info(gLog, "[SMSFilter] Allowed SMS by allowlist=%{public}@", result.matchedRule ?: @"");
            } else if (result.action == STOMatchActionDisabled) {
                os_log_info(gLog, "[SMSFilter] Skipped SMS: filter disabled");
            } else {
                os_log_debug(gLog, "[SMSFilter] Passed SMS: action=%{public}@", [STOMatchResult nameForAction:result.action]);
            }
        }
        return NO;
    }

    NSString *matched = result.matchedRule ?: @"";
    NSString *sender = STOFirstNonEmpty(title, subtitle, kSTOUnknownSender);
    NSString *body   = STOFirstNonEmpty(message, subtitle, @"");
    NSString *bid    = STOFirstNonEmpty(bulletin.publisherBulletinID, bulletin.bulletinID, nil);

    [config appendLogWithSender:sender
                           body:body
                 matchedKeyword:matched
                       threadID:bulletin.threadID
                     bulletinID:bid];

    if (gLog) {
        os_log_info(gLog, "[SMSFilter] Suppressed SMS matched=%{public}@ sender=%{private}@", matched, sender);
    }
    return YES;
}

static void STORunSelfTest(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    BBServer *server = gBBServer;
    if (!server) {
        if (gLog) os_log_error(gLog, "[SMSFilter] Self-test skipped: BBServer not captured");
        return;
    }

    NSString *plainKeyword = [STOMatchEngine firstPlainRuleInRules:config.keywords];
    NSString *plainSender  = plainKeyword ? nil : [STOMatchEngine firstPlainRuleInRules:config.senderRules];
    if (!plainKeyword && !plainSender) {
        if (gLog) os_log_info(gLog, "[SMSFilter] Self-test skipped: no plain block rule");
        return;
    }

    Class reqClass = objc_getClass("BBBulletinRequest");
    if (!reqClass) return;

    BBBulletinRequest *req = [[reqClass alloc] init];
    req.sectionID = kMobileSMSSectionID;
    req.publisherBulletinID = [NSString stringWithFormat:@"smsfilter-test-%@", [[NSUUID UUID] UUIDString]];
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

static void STORunClass0SelfTest(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    // Debug isolation: never invoke the real SBRemoteAlertHandleServer path when the test payload
    // would not be intercepted, otherwise the simulated definition would fall through to %orig.
    if (!config.isEnabled || config.class0Mode == STOClass0FilterModeOff) {
        if (gLog) {
            os_log_info(gLog, "[SMSFilter] Class 0 self-test skipped: enabled=%d class0Mode=%{public}@",
                        config.isEnabled, [STOClass0Filter nameForMode:config.class0Mode]);
        }
        return;
    }

    NSString *testSender = @"Class 0 闪信（模拟测试）";
    NSString *testBody = @"【模拟测试】Class 0 闪信屏蔽自测。";
    if (config.class0Mode == STOClass0FilterModeMatchRules) {
        NSString *plainKeyword = [STOMatchEngine firstPlainRuleInRules:config.keywords];
        NSString *plainSender  = plainKeyword ? nil : [STOMatchEngine firstPlainRuleInRules:config.senderRules];
        if (!plainKeyword && !plainSender) {
            if (gLog) os_log_info(gLog, "[SMSFilter] Class 0 self-test skipped: no plain rule for rules mode");
            return;
        }
        if (plainKeyword) {
            testBody = [NSString stringWithFormat:@"【模拟测试】命中「%@」的 Class 0 闪信。", plainKeyword];
        } else {
            testSender = [NSString stringWithFormat:@"%@0000", plainSender];
            testBody = @"【模拟测试】命中发件人规则的 Class 0 闪信。";
        }
    }

    SBRemoteAlertHandleServer *server = gRemoteAlertServer;
    if (!server) {
        if (gLog) os_log_error(gLog, "[SMSFilter] Class 0 self-test skipped: SBRemoteAlertHandleServer not captured");
        return;
    }

    Class defClass = objc_getClass("SBSRemoteAlertDefinition");
    Class ctxClass = objc_getClass("SBSRemoteAlertConfigurationContext");
    if (!defClass || !ctxClass) {
        if (gLog) os_log_error(gLog, "[SMSFilter] Class 0 self-test skipped: SBSRemoteAlert classes unavailable");
        return;
    }

    SBSRemoteAlertDefinition *def = [[defClass alloc] initWithServiceName:kSTOCTNotifyUIServiceName
                                                  viewControllerClassName:kSTOSTKClass0SMSVCClassName];
    SBSRemoteAlertConfigurationContext *ctx = [[ctxClass alloc] init];
    ctx.userInfo = @{
        @"Class0SMSAddress": testSender,
        @"Class0SMSBody":    testBody,
    };

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [server createRemoteAlertHandleContextWithDefinition:def configurationContext:ctx];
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
            os_log_info(gLog, "[SMSFilter] Reloaded config: enabled=%d class0Mode=%{public}@ keywords=%lu senders=%lu allow=%lu",
                        config.isEnabled,
                        [STOClass0Filter nameForMode:config.class0Mode],
                        (unsigned long)config.keywords.count,
                        (unsigned long)config.senderRules.count,
                        (unsigned long)config.allowKeywords.count);
        }
    } else if ([notifName isEqualToString:kSTOSelfTestNotification]) {
        STORunSelfTest();
    } else if ([notifName isEqualToString:kSTOClass0SelfTestNotification]) {
        STORunClass0SelfTest();
    } else if ([notifName isEqualToString:kSTODumpStateNotification]) {
        STODumpRuntimeState();
    } else if ([notifName isEqualToString:kSTOResetStatsNotification]) {
        STOResetRuntimeStats();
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

%hook SBRemoteAlertHandleServer

- (id)initWithSessionManager:(id)sessionManager {
    id obj = %orig;
    if (obj) gRemoteAlertServer = obj;
    return obj;
}

- (id)createRemoteAlertHandleContextWithDefinition:(SBSRemoteAlertDefinition *)definition
                              configurationContext:(SBSRemoteAlertConfigurationContext *)configurationContext {
    if (!gRemoteAlertServer) gRemoteAlertServer = self;
    if (STOShouldBlockClass0SMS(definition, configurationContext, nil, NO)) {
        return nil;
    }
    return %orig;
}

- (id)remoteAlertHandleContextsForDefinition:(SBSRemoteAlertDefinition *)definition
                         allowsCreationValue:(NSNumber *)allowsCreationValue
                        configurationContext:(SBSRemoteAlertConfigurationContext *)configurationContext {
    if (!gRemoteAlertServer) gRemoteAlertServer = self;
    // Only intercept creation requests; read-only lookups (allowsCreation == NO) pass through untouched.
    if ([allowsCreationValue respondsToSelector:@selector(boolValue)] &&
        [allowsCreationValue boolValue] &&
        STOShouldBlockClass0SMS(definition, configurationContext, nil, NO)) {
        return @[];
    }
    return %orig;
}

%end

%hook SBRemoteTransientOverlaySession

- (void)activateWithContext:(id)context {
    if ([self respondsToSelector:@selector(definition)]) {
        NSString *sid = [self respondsToSelector:@selector(sessionID)] ? self.sessionID : nil;
        NSString *dedupID = sid.length > 0 ? [NSString stringWithFormat:@"class0-session-%@", sid] : nil;
        // Session activation has no BSAction payload; only act as a BlockAll fallback so rules mode fails open.
        if (STOShouldBlockClass0SMS(self.definition, nil, dedupID, YES)) {
            if ([self respondsToSelector:@selector(invalidate)]) {
                [self invalidate];
            }
            return;
        }
    }
    %orig;
}

%end

%ctor {
    gLog = os_log_create("com.starmoor.smsfilter", "SpringBoard");
    gStartedAt = [[NSDate date] timeIntervalSince1970];
    STOConfig *config = [STOConfig shared];

    NSArray<NSString *> *notifications = @[
        kSTOPrefsChangedNotification,
        kSTOSelfTestNotification,
        kSTOClass0SelfTestNotification,
        kSTODumpStateNotification,
        kSTOResetStatsNotification,
    ];
    for (NSString *name in notifications) {
        [STOConfig addDarwinObserver:NULL name:name callback:STODarwinCallback coalesce:NO];
    }

    STODumpRuntimeState();

    os_log_info(gLog, "[SMSFilter] Initialized (pid=%d, enabled=%d, class0Mode=%{public}@, keywords=%lu, senders=%lu, allow=%lu)",
                getpid(),
                config.isEnabled,
                [STOClass0Filter nameForMode:config.class0Mode],
                (unsigned long)config.keywords.count,
                (unsigned long)config.senderRules.count,
                (unsigned long)config.allowKeywords.count);
}
