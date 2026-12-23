#import "STOConfig.h"
#import <os/lock.h>

NSString *const kSTOPrefsDomain           = @"com.starmoor.smsfilter";
NSString *const kSTOPrefsKeyEnabled       = @"enabled";
NSString *const kSTOPrefsKeyClass0Mode    = @"class0Mode";
NSString *const kSTOPrefsKeyKeywords      = @"keywords";
NSString *const kSTOPrefsKeySenderRules   = @"senderRules";
NSString *const kSTOPrefsKeyAllowKeywords = @"allowKeywords";

NSString *const kSTOSpecifierKeyListType  = @"stoListType";

NSString *const kSTODiagStateDomain       = @"com.starmoor.smsfilter.state";
NSString *const kSTODiagKeySnapshot       = @"snapshot";

NSString *const kSTOPrefsChangedNotification   = @"com.starmoor.smsfilter/prefsChanged";
NSString *const kSTOSelfTestNotification       = @"com.starmoor.smsfilter/runSelfTest";
NSString *const kSTOClass0SelfTestNotification = @"com.starmoor.smsfilter/runClass0SelfTest";
NSString *const kSTODumpStateNotification      = @"com.starmoor.smsfilter/dumpState";
NSString *const kSTOResetStatsNotification     = @"com.starmoor.smsfilter/resetStats";

// Pre-rename storage domains; migrated once, then removed.
static NSString *const kLegacyPrefsDomain = @"com.nx.smsfilter";
static NSString *const kLegacyLogsDomain  = @"com.nx.smsfilter.logs";

#pragma mark - CFPreferences Helpers

static inline id STOPrefsCopyValue(NSString *domain, NSString *key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)domain));
}

static inline void STOPrefsSetValue(NSString *domain, NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)domain);
}

static inline void STOPrefsSync(NSString *domain) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
}

static void STOPrefsRemoveDomain(NSString *domain) {
    CFStringRef cfDomain = (__bridge CFStringRef)domain;
    CFArrayRef keys = CFPreferencesCopyKeyList(cfDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!keys) return;
    CFPreferencesSetMultiple(NULL, keys, cfDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(keys);
    CFPreferencesAppSynchronize(cfDomain);
}

// Copies data from the pre-rename domains (including the legacy capitalized keys)
// into the current ones, unless the current domain already has data, then drops the old domain.
static void STOMigrateLegacyDomains(void) {
    STOPrefsSync(kLegacyPrefsDomain);
    id enabled  = STOPrefsCopyValue(kLegacyPrefsDomain, kSTOPrefsKeyEnabled)
               ?: STOPrefsCopyValue(kLegacyPrefsDomain, @"Enabled");
    id keywords = STOPrefsCopyValue(kLegacyPrefsDomain, kSTOPrefsKeyKeywords);
    if (![keywords isKindOfClass:[NSArray class]]) {
        id legacy = STOPrefsCopyValue(kLegacyPrefsDomain, @"Keywords");
        keywords = [legacy isKindOfClass:[NSString class]] ? [STOMatchEngine splitRulesFromText:legacy] : nil;
    }
    if (enabled || keywords) {
        STOPrefsSync(kSTOPrefsDomain);
        if (!STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeyKeywords)) {
            if ([enabled respondsToSelector:@selector(boolValue)]) {
                STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyEnabled, @([enabled boolValue]));
            }
            STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyKeywords, [STOMatchEngine sanitizedRules:keywords ?: @[]]);
            STOPrefsSync(kSTOPrefsDomain);
        }
        STOPrefsRemoveDomain(kLegacyPrefsDomain);
    }

    STOPrefsSync(kLegacyLogsDomain);
    id entries = STOPrefsCopyValue(kLegacyLogsDomain, kSTOLogsKeyEntries);
    if (entries) {
        STOPrefsSync(kSTOLogsDomain);
        if ([entries isKindOfClass:[NSArray class]] && !STOPrefsCopyValue(kSTOLogsDomain, kSTOLogsKeyEntries)) {
            STOPrefsSetValue(kSTOLogsDomain, kSTOLogsKeyEntries, entries);
            STOPrefsSync(kSTOLogsDomain);
        }
        STOPrefsRemoveDomain(kLegacyLogsDomain);
    }
}

#pragma mark - STOConfig

@implementation STOConfig {
    os_unfair_lock _lock;
    BOOL _enabled;
    STOClass0FilterMode _class0Mode;
    NSArray<NSString *> *_keywords;
    NSArray<NSString *> *_senderRules;
    NSArray<NSString *> *_allowKeywords;
    STOMatchEngine *_engine;
    STOLogStore *_logStore;
}

+ (instancetype)shared {
    static STOConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[STOConfig alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock          = OS_UNFAIR_LOCK_INIT;
        _enabled       = YES;
        _class0Mode    = STOClass0FilterModeMatchRules;
        _keywords      = @[];
        _senderRules   = @[];
        _allowKeywords = @[];
        _engine        = [[STOMatchEngine alloc] initWithKeywords:@[] senderRules:@[] allowKeywords:@[]];
        _logStore      = [[STOLogStore alloc] initWithDomain:kSTOLogsDomain];
        STOMigrateLegacyDomains();
        [self reloadConfig];
    }
    return self;
}

#pragma mark - Diagnostic Snapshot

+ (void)writeDiagnosticSnapshot:(NSDictionary<NSString *, id> *)snapshot {
    if (![snapshot isKindOfClass:[NSDictionary class]]) return;
    STOPrefsSetValue(kSTODiagStateDomain, kSTODiagKeySnapshot, snapshot);
    STOPrefsSync(kSTODiagStateDomain);
}

+ (nullable NSDictionary<NSString *, id> *)readDiagnosticSnapshot {
    STOPrefsSync(kSTODiagStateDomain);
    id obj = STOPrefsCopyValue(kSTODiagStateDomain, kSTODiagKeySnapshot);
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary<NSString *, id> *)obj : nil;
}

#pragma mark - Darwin Notifications

+ (void)postDarwinNotification:(NSString *)name {
    if (name.length == 0) return;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name,
                                         NULL,
                                         NULL,
                                         true);
}

+ (void)addDarwinObserver:(nullable const void *)observer
                     name:(NSString *)name
                 callback:(CFNotificationCallback)callback
                 coalesce:(BOOL)coalesce {
    if (name.length == 0 || !callback) return;
    CFNotificationSuspensionBehavior behavior = coalesce
        ? CFNotificationSuspensionBehaviorCoalesce
        : CFNotificationSuspensionBehaviorDeliverImmediately;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    observer,
                                    callback,
                                    (__bridge CFStringRef)name,
                                    NULL,
                                    behavior);
}

+ (void)removeDarwinObserver:(nullable const void *)observer name:(NSString *)name {
    if (name.length == 0) return;
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                       observer,
                                       (__bridge CFStringRef)name,
                                       NULL);
}

#pragma mark - Rule Helper Proxies

+ (BOOL)isRegexRule:(NSString *)rule {
    return [STOMatchEngine isRegexRule:rule];
}

+ (nullable NSError *)validateRule:(NSString *)rule {
    return [STOMatchEngine validateRule:rule];
}

#pragma mark - Config Persistence

- (void)reloadConfig {
    STOPrefsSync(kSTOPrefsDomain);

    id enVal = STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeyEnabled);
    BOOL enabled = [enVal respondsToSelector:@selector(boolValue)] ? [enVal boolValue] : YES;

    STOClass0FilterMode class0Mode = STOClass0FilterModeMatchRules;
    id modeVal = STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeyClass0Mode);
    if ([modeVal respondsToSelector:@selector(integerValue)]) {
        class0Mode = [STOClass0Filter normalizedMode:[modeVal integerValue]];
    } else {
        id legacyBool = STOPrefsCopyValue(kSTOPrefsDomain, @"blockClass0SMS");
        if ([legacyBool respondsToSelector:@selector(boolValue)]) {
            class0Mode = [legacyBool boolValue] ? STOClass0FilterModeMatchRules : STOClass0FilterModeOff;
        }
    }

    id kwVal = STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeyKeywords);
    NSArray<NSString *> *keywords = [kwVal isKindOfClass:[NSArray class]]
        ? [STOMatchEngine sanitizedRules:kwVal]
        : @[];

    id srVal = STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeySenderRules);
    NSArray<NSString *> *senderRules = [srVal isKindOfClass:[NSArray class]]
        ? [STOMatchEngine sanitizedRules:srVal]
        : @[];

    id alVal = STOPrefsCopyValue(kSTOPrefsDomain, kSTOPrefsKeyAllowKeywords);
    NSArray<NSString *> *allowKeywords = [alVal isKindOfClass:[NSArray class]]
        ? [STOMatchEngine sanitizedRules:alVal]
        : @[];

    STOMatchEngine *engine = [[STOMatchEngine alloc] initWithKeywords:keywords
                                                          senderRules:senderRules
                                                        allowKeywords:allowKeywords];

    os_unfair_lock_lock(&_lock);
    _enabled       = enabled;
    _class0Mode    = class0Mode;
    _keywords      = keywords;
    _senderRules   = senderRules;
    _allowKeywords = allowKeywords;
    _engine        = engine;
    os_unfair_lock_unlock(&_lock);
}

- (NSArray<NSString *> *)unlockedRulesForList:(STORuleListType)listType {
    switch (listType) {
        case STORuleListTypeKeywords: return _keywords;
        case STORuleListTypeSenders:  return _senderRules;
        case STORuleListTypeAllow:    return _allowKeywords;
    }
}

- (void)unlockedSetRules:(NSArray<NSString *> *)rules forList:(STORuleListType)listType {
    switch (listType) {
        case STORuleListTypeKeywords: _keywords = rules;      break;
        case STORuleListTypeSenders:  _senderRules = rules;   break;
        case STORuleListTypeAllow:    _allowKeywords = rules; break;
    }
    _engine = [[STOMatchEngine alloc] initWithKeywords:_keywords
                                           senderRules:_senderRules
                                         allowKeywords:_allowKeywords];
}

- (void)mutateConfig:(BOOL (^)(void))mutation {
    os_unfair_lock_lock(&_lock);
    BOOL changed = mutation();
    BOOL enabled = _enabled;
    STOClass0FilterMode class0Mode = _class0Mode;
    NSArray<NSString *> *keywords      = _keywords;
    NSArray<NSString *> *senderRules   = _senderRules;
    NSArray<NSString *> *allowKeywords = _allowKeywords;
    os_unfair_lock_unlock(&_lock);

    if (!changed) return;

    STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyEnabled, @(enabled));
    STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyClass0Mode, @(class0Mode));
    STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyKeywords, keywords ?: @[]);
    STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeySenderRules, senderRules ?: @[]);
    STOPrefsSetValue(kSTOPrefsDomain, kSTOPrefsKeyAllowKeywords, allowKeywords ?: @[]);
    STOPrefsSync(kSTOPrefsDomain);
    [STOConfig postDarwinNotification:kSTOPrefsChangedNotification];
}

#pragma mark - Config Accessors & Mutations

- (BOOL)isEnabled {
    os_unfair_lock_lock(&_lock);
    BOOL val = _enabled;
    os_unfair_lock_unlock(&_lock);
    return val;
}

- (STOClass0FilterMode)class0Mode {
    os_unfair_lock_lock(&_lock);
    STOClass0FilterMode val = _class0Mode;
    os_unfair_lock_unlock(&_lock);
    return val;
}

- (NSArray<NSString *> *)rulesForList:(STORuleListType)listType {
    os_unfair_lock_lock(&_lock);
    NSArray<NSString *> *val = [self unlockedRulesForList:listType];
    os_unfair_lock_unlock(&_lock);
    return val;
}

- (NSArray<NSString *> *)keywords {
    return [self rulesForList:STORuleListTypeKeywords];
}

- (NSArray<NSString *> *)senderRules {
    return [self rulesForList:STORuleListTypeSenders];
}

- (NSArray<NSString *> *)allowKeywords {
    return [self rulesForList:STORuleListTypeAllow];
}

- (void)setEnabled:(BOOL)enabled {
    [self mutateConfig:^BOOL {
        self->_enabled = enabled;
        return YES;
    }];
}

- (void)setClass0Mode:(STOClass0FilterMode)class0Mode {
    STOClass0FilterMode normalized = [STOClass0Filter normalizedMode:class0Mode];
    [self mutateConfig:^BOOL {
        self->_class0Mode = normalized;
        return YES;
    }];
}

- (BOOL)addRule:(NSString *)rule toList:(STORuleListType)listType error:(NSError * _Nullable * _Nullable)error {
    NSString *trimmed = [STOMatchEngine trimmedRule:rule];
    if (trimmed.length == 0) return NO;

    NSError *regexErr = [STOMatchEngine validateRule:trimmed];
    if (regexErr) {
        if (error) *error = regexErr;
        return NO;
    }

    __block BOOL added = NO;
    [self mutateConfig:^BOOL {
        NSArray<NSString *> *current = [self unlockedRulesForList:listType];
        for (NSString *existing in current) {
            if ([existing caseInsensitiveCompare:trimmed] == NSOrderedSame) {
                return NO;
            }
        }
        NSMutableArray<NSString *> *updated = [current mutableCopy];
        [updated insertObject:trimmed atIndex:0];
        [self unlockedSetRules:[updated copy] forList:listType];
        added = YES;
        return YES;
    }];
    return added;
}

- (NSInteger)addRulesFromText:(NSString *)multilineText
                       toList:(STORuleListType)listType
                 invalidCount:(NSInteger * _Nullable)invalidCount {
    NSArray<NSString *> *parts = [STOMatchEngine splitRulesFromText:multilineText];
    if (parts.count == 0) {
        if (invalidCount) *invalidCount = 0;
        return 0;
    }

    __block NSInteger added = 0;
    __block NSInteger invalid = 0;
    [self mutateConfig:^BOOL {
        NSMutableArray<NSString *> *updated = [[self unlockedRulesForList:listType] mutableCopy];
        NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:updated.count];
        for (NSString *existing in updated) {
            [seen addObject:[existing lowercaseString]];
        }
        for (NSString *part in parts) {
            NSString *rule = [STOMatchEngine trimmedRule:part];
            if (rule.length == 0) continue;
            if ([STOMatchEngine validateRule:rule] != nil) {
                invalid++;
                continue;
            }
            NSString *lower = [rule lowercaseString];
            if ([seen containsObject:lower]) continue;
            [seen addObject:lower];
            [updated addObject:rule];
            added++;
        }
        if (added > 0) {
            [self unlockedSetRules:[updated copy] forList:listType];
        }
        return added > 0;
    }];

    if (invalidCount) *invalidCount = invalid;
    return added;
}

- (void)removeRuleAtIndex:(NSUInteger)index fromList:(STORuleListType)listType {
    [self mutateConfig:^BOOL {
        NSArray<NSString *> *current = [self unlockedRulesForList:listType];
        if (index >= current.count) return NO;
        NSMutableArray<NSString *> *updated = [current mutableCopy];
        [updated removeObjectAtIndex:index];
        [self unlockedSetRules:[updated copy] forList:listType];
        return YES;
    }];
}

- (BOOL)replaceRuleAtIndex:(NSUInteger)index
                  withRule:(NSString *)rule
                    inList:(STORuleListType)listType
                     error:(NSError * _Nullable * _Nullable)error {
    NSString *trimmed = [STOMatchEngine trimmedRule:rule];
    if (trimmed.length == 0) return NO;

    NSError *regexErr = [STOMatchEngine validateRule:trimmed];
    if (regexErr) {
        if (error) *error = regexErr;
        return NO;
    }

    __block BOOL updatedFlag = NO;
    [self mutateConfig:^BOOL {
        NSArray<NSString *> *current = [self unlockedRulesForList:listType];
        if (index >= current.count) return NO;
        NSMutableArray<NSString *> *updated = [current mutableCopy];
        updated[index] = trimmed;
        [self unlockedSetRules:[STOMatchEngine sanitizedRules:updated] forList:listType];
        updatedFlag = YES;
        return YES;
    }];
    return updatedFlag;
}

- (void)clearRulesForList:(STORuleListType)listType {
    [self mutateConfig:^BOOL {
        if ([self unlockedRulesForList:listType].count == 0) return NO;
        [self unlockedSetRules:@[] forList:listType];
        return YES;
    }];
}

#pragma mark - Evaluation

- (STOMatchResult *)evaluateSender:(nullable NSString *)sender
                          subtitle:(nullable NSString *)subtitle
                           message:(nullable NSString *)message
                          threadID:(nullable NSString *)threadID {
    os_unfair_lock_lock(&_lock);
    BOOL enabled = _enabled;
    STOMatchEngine *engine = _engine;
    os_unfair_lock_unlock(&_lock);

    return [engine evaluateWithEnabled:enabled
                                sender:sender
                              subtitle:subtitle
                               message:message
                              threadID:threadID];
}

- (STOMatchResult *)evaluateClass0WithSender:(nullable NSString *)sender
                                        body:(nullable NSString *)body {
    os_unfair_lock_lock(&_lock);
    BOOL enabled = _enabled;
    STOClass0FilterMode mode = _class0Mode;
    STOMatchEngine *engine = _engine;
    os_unfair_lock_unlock(&_lock);

    return [STOClass0Filter evaluateWithEnabled:enabled
                                     class0Mode:mode
                                         sender:sender
                                           body:body
                                    matchEngine:engine];
}

- (nullable NSString *)matchedRuleForSender:(nullable NSString *)sender
                                   subtitle:(nullable NSString *)subtitle
                                    message:(nullable NSString *)message
                                   threadID:(nullable NSString *)threadID {
    STOMatchResult *result = [self evaluateSender:sender subtitle:subtitle message:message threadID:threadID];
    return result.isBlocked ? result.matchedRule : nil;
}

#pragma mark - Logs (delegated to STOLogStore)

- (NSUInteger)logCount {
    return [_logStore logCount];
}

- (NSArray<STOLogEntry *> *)loadLogs {
    return [_logStore loadLogs];
}

- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID {
    [_logStore appendLogWithSender:sender
                              body:body
                    matchedKeyword:keyword
                          threadID:threadID
                        bulletinID:bulletinID];
}

- (void)deleteLogWithID:(NSString *)entryID {
    [_logStore deleteLogWithID:entryID];
}

- (void)clearLogs {
    [_logStore clearLogs];
}

@end
