#import <Foundation/Foundation.h>
#import "../Common/STOConfig.h"
#import "../Common/STOClass0Filter.h"

static NSString *const kSMSFilterName    = @"SMSFilter";
static NSString *const kSMSFilterVersion = @"1.1.0";
static NSString *const kSMSFilterAuthor  = @"starmoor";
static NSString *const kSMSFilterLicense = @"MIT";
static NSString *const kSMSFilterGitHub  = @"https://github.com/starmoor/SMSFilter";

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
        @"enabled":        @(config.isEnabled),
        @"blockClass0SMS": @(config.blockClass0SMS),
        @"keywords":       config.keywords,
        @"senderRules":    config.senderRules,
        @"allowKeywords":  config.allowKeywords,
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

    if (!config.isEnabled || !config.blockClass0SMS) {
        PrintJSON(@{
            @"status":          @"FAIL",
            @"reason":          !config.isEnabled
                                    ? @"master switch (enabled) is OFF"
                                    : @"blockClass0SMS switch is OFF",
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
            [after.firstObject.matchedKeyword isEqualToString:kSTOClass0MatchedRule]) {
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
    BOOL boolVal = NO;
    if (!ParseBoolArg(rawValue, &boolVal)) {
        PrintJSON(@{ @"status": @"ERROR", @"reason": @"invalid boolean value; use on/off, true/false, or 1/0" });
        return 2;
    }

    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if ([key isEqualToString:@"enabled"]) {
        [config setEnabled:boolVal];
    } else if ([key isEqualToString:@"blockClass0SMS"]) {
        [config setBlockClass0SMS:boolVal];
    } else {
        PrintJSON(@{ @"status": @"ERROR", @"reason": @"unknown key; supported keys: enabled, blockClass0SMS" });
        return 2;
    }

    usleep(200000);
    PrintJSON(@{
        @"status": @"OK",
        @"config": CurrentConfigDict(config),
    });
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
            "  status [limit]                    Dump SpringBoard runtime snapshot, config, and recent logs (default 5)\n"
            "  selftest                          Trigger SpringBoard SMS self-test and verify intercept log\n"
            "  selftest-class0                   Trigger SpringBoard Class 0 SMS self-test and verify intercept log\n"
            "  set <enabled|blockClass0SMS> <v>  Toggle a boolean setting (on/off, true/false, 1/0)\n"
            "  reset-stats                       Reset SpringBoard in-memory decision counters\n"
            "  dryrun <sender> <body>            Evaluate a simulated SMS against current live rules\n"
            "  about, --version, -v              Show version and project information\n");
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
        } else if ([cmd isEqualToString:@"set"]) {
            if (argc < 4) {
                PrintUsage();
                return 2;
            }
            return CmdSet([NSString stringWithUTF8String:argv[2]],
                          [NSString stringWithUTF8String:argv[3]]);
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
