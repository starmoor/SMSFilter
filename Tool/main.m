#import <Foundation/Foundation.h>
#import "../Common/STOConfig.h"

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

static int CmdStatus(NSInteger limit) {
    [STOConfig postDarwinNotification:kSTODumpStateNotification];
    usleep(350000); // 350ms for SpringBoard to flush snapshot via cfprefsd

    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    NSDictionary *snapshot = [STOConfig readDiagnosticSnapshot] ?: @{};
    NSArray<STOLogEntry *> *logs = [config loadLogs];

    NSMutableArray<NSDictionary *> *recentLogs = [NSMutableArray array];
    NSUInteger count = MIN((NSUInteger)MAX(limit, 0), logs.count);
    for (NSUInteger i = 0; i < count; i++) {
        [recentLogs addObject:[logs[i] toDictionary]];
    }

    NSDictionary *output = @{
        @"runtimeSnapshot": snapshot,
        @"config": @{
            @"enabled":        @(config.isEnabled),
            @"blockClass0SMS": @(config.blockClass0SMS),
            @"keywords":       config.keywords,
            @"senderRules":    config.senderRules,
            @"allowKeywords":  config.allowKeywords,
        },
        @"logsTotal":  @(logs.count),
        @"recentLogs": recentLogs,
    };
    PrintJSON(output);
    return 0;
}

static int CmdSelfTest(void) {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    NSArray<STOLogEntry *> *before = [config loadLogs];
    NSString *beforeID = before.firstObject.entryID ?: @"";

    [STOConfig postDarwinNotification:kSTOSelfTestNotification];

    // Poll up to 2.5s (10 * 250ms) for SpringBoard to record the intercepted self-test
    STOLogEntry *matched = nil;
    for (int i = 0; i < 10; i++) {
        usleep(250000);
        NSArray<STOLogEntry *> *after = [config loadLogs];
        if (after.count > 0 && ![after.firstObject.entryID isEqualToString:beforeID]) {
            matched = after.firstObject;
            break;
        }
    }

    [STOConfig postDarwinNotification:kSTODumpStateNotification];
    usleep(200000);
    NSDictionary *snapshot = [STOConfig readDiagnosticSnapshot] ?: @{};

    if (matched) {
        PrintJSON(@{
            @"status":          @"PASS",
            @"entry":           [matched toDictionary],
            @"runtimeSnapshot": snapshot,
        });
        return 0;
    }

    PrintJSON(@{
        @"status":          @"FAIL",
        @"reason":          @"no new intercept log recorded within 2.5s",
        @"runtimeSnapshot": snapshot,
    });
    return 1;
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
            "  status [limit]          Dump SpringBoard runtime snapshot, config, and recent logs (default 5)\n"
            "  selftest                Trigger SpringBoard self-test and verify intercept log\n"
            "  dryrun <sender> <body>  Evaluate a simulated SMS against current live rules\n"
            "  about, --version, -v    Show version and project information\n");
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
