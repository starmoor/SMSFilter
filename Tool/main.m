#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../Common/STOConfig.h"
#import "../Common/STOClass0Filter.h"

static NSString *const kSMSFilterName    = @"SMSFilter";
static NSString *const kSMSFilterVersion = @"1.1.0";
static NSString *const kSMSFilterAuthor  = @"starmoor";
static NSString *const kSMSFilterLicense = @"MIT";
static NSString *const kSMSFilterGitHub  = @"https://github.com/starmoor/SMSFilter";

@interface STOSTKClass0SMSSessionData : NSObject
- (instancetype)initWithBody:(NSString *)body address:(NSString *)address showsFromAddress:(BOOL)showsFromAddress;
@end

@interface STOSTKClass0SMSSessionAction : NSObject
- (instancetype)initWithInputData:(id)data response:(void (^)(NSInteger response))response;
- (id)_BSAction;
- (void)invalidate;
@end

@interface STOSBSRemoteAlertDefinition : NSObject
- (instancetype)initWithServiceName:(NSString *)serviceName viewControllerClassName:(NSString *)vcClassName;
@end

@interface STOSBSRemoteAlertConfigurationContext : NSObject
@property (nonatomic, copy) NSSet *actions;
@end

@interface STOSBSRemoteAlertHandle : NSObject
+ (instancetype)newHandleWithDefinition:(id)definition configurationContext:(id)configurationContext;
- (void)activateWithContext:(id)context;
- (void)invalidate;
@end

static void PrintJSON(id obj) {
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj
                                                   options:(NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys)
                                                     error:&err];
    if (!data || err) {
        fprintf(stderr, "error: failed to serialize JSON: %s\n", err.localizedDescription.UTF8String);
        return;
    }
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
}

static NSDictionary *FetchSnapshot(void) {
    [STOConfig postDarwinNotification:kSTODumpStateNotification];
    usleep(300000);
    return [STOConfig readDiagnosticSnapshot] ?: @{};
}

static NSDictionary *CurrentConfigDict(STOConfig *config) {
    return @{
        @"enabled":       @(config.isEnabled),
        @"class0Mode":    [STOClass0Filter nameForMode:config.class0Mode],
        @"keywords":      config.keywords,
        @"senderRules":   config.senderRules,
        @"allowKeywords": config.allowKeywords,
    };
}

static int CmdStatus(NSInteger limit) {
    NSDictionary *snapshot = FetchSnapshot();
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    NSArray<STOLogEntry *> *logs = [config loadLogs];
    NSMutableArray<NSDictionary *> *recentLogs = [NSMutableArray array];
    NSUInteger count = MIN((NSUInteger)MAX(limit, 0), logs.count);
    for (NSUInteger i = 0; i < count; i++) {
        [recentLogs addObject:[logs[i] toDictionary]];
    }

    PrintJSON(@{
        @"runtimeSnapshot": snapshot,
        @"config":          CurrentConfigDict(config),
        @"logsTotal":       @(logs.count),
        @"recentLogs":      recentLogs,
    });
    return 0;
}

static int CmdSelfTest(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if (!config.isEnabled) {
        PrintJSON(@{
            @"status":          @"FAIL",
            @"reason":          @"master switch (enabled) is OFF",
            @"runtimeSnapshot": FetchSnapshot(),
        });
        return 1;
    }
    if (![STOMatchEngine firstPlainRuleInRules:config.keywords] &&
        ![STOMatchEngine firstPlainRuleInRules:config.senderRules]) {
        PrintJSON(@{
            @"status":          @"FAIL",
            @"reason":          @"no plain (non-regex) keyword or sender rule configured",
            @"runtimeSnapshot": FetchSnapshot(),
        });
        return 1;
    }

    NSArray<STOLogEntry *> *before = [config loadLogs];
    NSString *beforeID = before.firstObject.entryID ?: @"";

    [STOConfig postDarwinNotification:kSTOSelfTestNotification];

    STOLogEntry *matched = nil;
    for (int i = 0; i < 10; i++) {
        usleep(250000);
        NSArray<STOLogEntry *> *after = [config loadLogs];
        if (after.count > 0 && ![after.firstObject.entryID isEqualToString:beforeID]) {
            matched = after.firstObject;
            break;
        }
    }

    NSDictionary *snapshot = FetchSnapshot();
    if (matched) {
        PrintJSON(@{
            @"status":          @"PASS",
            @"entry":           [matched toDictionary],
            @"runtimeSnapshot": snapshot,
        });
        return 0;
    }

    NSString *reason = ![snapshot[@"bbServerCaptured"] boolValue]
        ? @"BBServer not captured in SpringBoard (respring required?)"
        : @"no new intercept log recorded within 2.5s (check allowlist or SpringBoard hook)";
    PrintJSON(@{
        @"status":          @"FAIL",
        @"reason":          reason,
        @"runtimeSnapshot": snapshot,
    });
    return 1;
}

static int CmdSelfTestClass0(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if (!config.isEnabled || config.class0Mode == STOClass0FilterModeOff) {
        PrintJSON(@{
            @"status":          @"FAIL",
            @"reason":          !config.isEnabled
                                    ? @"master switch (enabled) is OFF"
                                    : @"class0Mode is off",
            @"runtimeSnapshot": FetchSnapshot(),
        });
        return 1;
    }
    if (config.class0Mode == STOClass0FilterModeMatchRules &&
        ![STOMatchEngine firstPlainRuleInRules:config.keywords] &&
        ![STOMatchEngine firstPlainRuleInRules:config.senderRules]) {
        PrintJSON(@{
            @"status":          @"FAIL",
            @"reason":          @"class0Mode is rules but no plain (non-regex) keyword or sender rule is configured",
            @"runtimeSnapshot": FetchSnapshot(),
        });
        return 1;
    }

    NSArray<STOLogEntry *> *before = [config loadLogs];
    NSString *beforeID = before.firstObject.entryID ?: @"";

    [STOConfig postDarwinNotification:kSTOClass0SelfTestNotification];

    STOLogEntry *matched = nil;
    for (int i = 0; i < 10; i++) {
        usleep(250000);
        NSArray<STOLogEntry *> *after = [config loadLogs];
        if (after.count > 0 &&
            ![after.firstObject.entryID isEqualToString:beforeID] &&
            [after.firstObject.matchedKeyword hasPrefix:kSTOClass0MatchedRule]) {
            matched = after.firstObject;
            break;
        }
    }

    NSDictionary *snapshot = FetchSnapshot();
    if (matched) {
        PrintJSON(@{
            @"status":          @"PASS",
            @"entry":           [matched toDictionary],
            @"runtimeSnapshot": snapshot,
        });
        return 0;
    }

    NSString *reason = ![snapshot[@"remoteAlertServerCaptured"] boolValue]
        ? @"SBRemoteAlertHandleServer not captured in SpringBoard (respring required?)"
        : @"no Class 0 intercept log recorded within 2.5s";
    PrintJSON(@{
        @"status":          @"FAIL",
        @"reason":          reason,
        @"runtimeSnapshot": snapshot,
    });
    return 1;
}

static BOOL ParseBoolArg(NSString *raw, BOOL *outValue) {
    NSString *lower = [raw lowercaseString];
    if ([lower isEqualToString:@"1"] || [lower isEqualToString:@"true"] || [lower isEqualToString:@"on"] || [lower isEqualToString:@"yes"]) {
        if (outValue) *outValue = YES;
        return YES;
    }
    if ([lower isEqualToString:@"0"] || [lower isEqualToString:@"false"] || [lower isEqualToString:@"off"] || [lower isEqualToString:@"no"]) {
        if (outValue) *outValue = NO;
        return YES;
    }
    return NO;
}

static int CmdSet(NSString *key, NSString *rawValue) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if ([key isEqualToString:@"enabled"]) {
        BOOL boolVal = NO;
        if (!ParseBoolArg(rawValue, &boolVal)) {
            PrintJSON(@{ @"status": @"ERROR", @"reason": @"invalid boolean value; use on/off, true/false, or 1/0" });
            return 2;
        }
        [config setEnabled:boolVal];
    } else if ([key isEqualToString:@"class0Mode"]) {
        STOClass0FilterMode mode = STOClass0FilterModeMatchRules;
        if (![STOClass0Filter parseModeName:rawValue outMode:&mode]) {
            PrintJSON(@{ @"status": @"ERROR", @"reason": @"invalid class0Mode; use off, rules, or all" });
            return 2;
        }
        [config setClass0Mode:mode];
    } else {
        PrintJSON(@{ @"status": @"ERROR", @"reason": @"unknown key; supported keys: enabled, class0Mode" });
        return 2;
    }

    usleep(200000);
    PrintJSON(@{
        @"status": @"OK",
        @"config": CurrentConfigDict(config),
    });
    return 0;
}

static int CmdAddRule(NSString *listName, NSString *rule) {
    STORuleListType listType;
    NSString *lower = [listName lowercaseString];
    if ([lower isEqualToString:@"keywords"] || [lower isEqualToString:@"keyword"]) {
        listType = STORuleListTypeKeywords;
    } else if ([lower isEqualToString:@"senders"] || [lower isEqualToString:@"sender"]) {
        listType = STORuleListTypeSenders;
    } else if ([lower isEqualToString:@"allow"] || [lower isEqualToString:@"allowlist"]) {
        listType = STORuleListTypeAllow;
    } else {
        PrintJSON(@{ @"status": @"ERROR", @"reason": @"unknown list; use keywords, senders, or allow" });
        return 2;
    }

    STOConfig *config = [STOConfig shared];
    [config reloadConfig];
    NSError *err = nil;
    if (![config addRule:rule toList:listType error:&err]) {
        PrintJSON(@{
            @"status": @"ERROR",
            @"reason": err.localizedDescription ?: @"failed to add rule (duplicate or invalid)",
        });
        return 1;
    }

    usleep(200000);
    PrintJSON(@{
        @"status": @"OK",
        @"config": CurrentConfigDict(config),
    });
    return 0;
}

static int CmdSimulateClass0(NSString *sender, NSString *body) {
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/SIMToolkitUI.framework/SIMToolkitUI", RTLD_LAZY);

    Class dataClass   = objc_getClass("STKClass0SMSSessionData");
    Class actionClass = objc_getClass("STKClass0SMSSessionAction");
    Class defClass    = objc_getClass("SBSRemoteAlertDefinition");
    Class ctxClass    = objc_getClass("SBSRemoteAlertConfigurationContext");
    Class handleClass = objc_getClass("SBSRemoteAlertHandle");
    if (!dataClass || !actionClass || !defClass || !ctxClass || !handleClass) {
        PrintJSON(@{
            @"status": @"ERROR",
            @"reason": @"failed to load SpringBoardServices / SIMToolkitUI private classes",
        });
        return 1;
    }

    STOConfig *config = [STOConfig shared];
    [config reloadConfig];
    NSArray<STOLogEntry *> *before = [config loadLogs];
    NSString *beforeID = before.firstObject.entryID ?: @"";

    dispatch_semaphore_t dismissed = dispatch_semaphore_create(0);
    __block BOOL userDismissed = NO;

    id data = [[dataClass alloc] initWithBody:(body ?: @"")
                                      address:(sender ?: @"")
                             showsFromAddress:(sender.length > 0)];
    id action = [[actionClass alloc] initWithInputData:data
                                              response:^(NSInteger response) {
        userDismissed = YES;
        dispatch_semaphore_signal(dismissed);
    }];
    id bsAction = [action respondsToSelector:@selector(_BSAction)] ? [action _BSAction] : nil;

    id def = [[defClass alloc] initWithServiceName:kSTOCTNotifyUIServiceName
                           viewControllerClassName:kSTOSTKClass0SMSVCClassName];
    STOSBSRemoteAlertConfigurationContext *ctx = [[ctxClass alloc] init];
    if (bsAction) {
        ctx.actions = [NSSet setWithObject:bsAction];
    }

    id handle = [handleClass newHandleWithDefinition:def configurationContext:ctx];
    if (handle) {
        [handle activateWithContext:nil];
    }

    STOLogEntry *matched = nil;
    for (int i = 0; i < 6; i++) {
        usleep(200000);
        NSArray<STOLogEntry *> *after = [config loadLogs];
        if (after.count > 0 &&
            ![after.firstObject.entryID isEqualToString:beforeID] &&
            [after.firstObject.matchedKeyword hasPrefix:kSTOClass0MatchedRule]) {
            matched = after.firstObject;
            break;
        }
    }

    // If not intercepted and handle was created, keep the XPC connection alive briefly
    // so the user can view/dismiss the real Class 0 popup on screen.
    if (handle && !matched) {
        dispatch_semaphore_wait(dismissed, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)));
        [handle invalidate];
    }
    BOOL dismissedByUser = (handle != nil && !matched && userDismissed);
    if ([action respondsToSelector:@selector(invalidate)]) {
        [action invalidate];
    }

    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithDictionary:@{
        @"sender":          sender ?: @"",
        @"body":            body ?: @"",
        @"class0Mode":      [STOClass0Filter nameForMode:config.class0Mode],
        @"handleCreated":   @(handle != nil),
        @"intercepted":     @(matched != nil),
        @"userDismissed":   @(dismissedByUser),
        @"runtimeSnapshot": FetchSnapshot(),
    }];
    if (matched) {
        out[@"entry"] = [matched toDictionary];
    }
    PrintJSON(out);
    return 0;
}

static int CmdResetStats(void) {
    [STOConfig postDarwinNotification:kSTOResetStatsNotification];
    usleep(300000);
    PrintJSON(@{
        @"status":          @"OK",
        @"runtimeSnapshot": [STOConfig readDiagnosticSnapshot] ?: @{},
    });
    return 0;
}

static int CmdDryRun(NSString *sender, NSString *body) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    STOMatchResult *res = [config evaluateSender:sender subtitle:nil message:body threadID:nil];
    NSMutableDictionary *output = [NSMutableDictionary dictionaryWithDictionary:@{
        @"sender":  sender ?: @"",
        @"body":    body ?: @"",
        @"enabled": @(config.isEnabled),
        @"action":  [STOMatchResult nameForAction:res.action],
        @"blocked": @(res.isBlocked),
    }];
    if (res.matchedRule.length > 0) {
        output[@"matchedRule"] = res.matchedRule;
    }
    PrintJSON(output);
    return 0;
}

static int CmdAbout(void) {
    printf("%s %s\n"
           "Author: %s\n"
           "License: %s\n"
           "GitHub: %s\n",
           kSMSFilterName.UTF8String,
           kSMSFilterVersion.UTF8String,
           kSMSFilterAuthor.UTF8String,
           kSMSFilterLicense.UTF8String,
           kSMSFilterGitHub.UTF8String);
    return 0;
}

static void PrintUsage(void) {
    fprintf(stderr,
            "Usage: smsfilterctl <command> [args]\n"
            "  status [limit]                        Dump SpringBoard runtime snapshot, config, and recent logs (default 5)\n"
            "  selftest                              Trigger SpringBoard SMS self-test and verify intercept log\n"
            "  selftest-class0                       Trigger SpringBoard Class 0 SMS self-test and verify intercept log\n"
            "  simulate-class0 <sender> <body>       Send a real XPC Class 0 alert request via SBSRemoteAlertHandle\n"
            "  set <enabled|class0Mode> <value>      Update enabled (on/off) or class0Mode (off/rules/all)\n"
            "  add-rule <keywords|senders|allow> <r> Add a rule to the specified rule list\n"
            "  reset-stats                           Reset SpringBoard in-memory decision counters\n"
            "  dryrun <sender> <body>                Evaluate a simulated SMS against current live rules\n"
            "  about, --version, -v                  Show version and project information\n");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2) {
            PrintUsage();
            return 2;
        }
        NSString *cmd = [NSString stringWithUTF8String:argv[1]];
        if ([cmd isEqualToString:@"status"]) {
            NSInteger limit = (argc >= 3) ? atoi(argv[2]) : 5;
            return CmdStatus(limit);
        } else if ([cmd isEqualToString:@"selftest"]) {
            return CmdSelfTest();
        } else if ([cmd isEqualToString:@"selftest-class0"]) {
            return CmdSelfTestClass0();
        } else if ([cmd isEqualToString:@"simulate-class0"]) {
            if (argc < 4) {
                PrintUsage();
                return 2;
            }
            NSString *sender = [NSString stringWithUTF8String:argv[2]];
            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            for (int i = 3; i < argc; i++) {
                [parts addObject:[NSString stringWithUTF8String:argv[i]]];
            }
            return CmdSimulateClass0(sender, [parts componentsJoinedByString:@" "]);
        } else if ([cmd isEqualToString:@"set"]) {
            if (argc < 4) {
                PrintUsage();
                return 2;
            }
            return CmdSet([NSString stringWithUTF8String:argv[2]],
                          [NSString stringWithUTF8String:argv[3]]);
        } else if ([cmd isEqualToString:@"add-rule"]) {
            if (argc < 4) {
                PrintUsage();
                return 2;
            }
            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            for (int i = 3; i < argc; i++) {
                [parts addObject:[NSString stringWithUTF8String:argv[i]]];
            }
            return CmdAddRule([NSString stringWithUTF8String:argv[2]],
                              [parts componentsJoinedByString:@" "]);
        } else if ([cmd isEqualToString:@"reset-stats"]) {
            return CmdResetStats();
        } else if ([cmd isEqualToString:@"dryrun"]) {
            if (argc < 4) {
                PrintUsage();
                return 2;
            }
            NSString *sender = [NSString stringWithUTF8String:argv[2]];
            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            for (int i = 3; i < argc; i++) {
                [parts addObject:[NSString stringWithUTF8String:argv[i]]];
            }
            return CmdDryRun(sender, [parts componentsJoinedByString:@" "]);
        } else if ([cmd isEqualToString:@"about"] ||
                   [cmd isEqualToString:@"version"] ||
                   [cmd isEqualToString:@"--version"] ||
                   [cmd isEqualToString:@"-v"]) {
            return CmdAbout();
        }
        PrintUsage();
        return 2;
    }
}
