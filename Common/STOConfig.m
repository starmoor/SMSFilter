#import "STOConfig.h"
#import <os/lock.h>

NSString *const kSTOPrefsDomain   = @"com.starmoor.smsfilter";
NSString *const kSTOLogsDomain    = @"com.starmoor.smsfilter.logs";
NSString *const kSTOUnknownSender = @"未知发件人";

NSString *const kSTOPrefsChangedNotification = @"com.starmoor.smsfilter/prefsChanged";
NSString *const kSTOLogsChangedNotification  = @"com.starmoor.smsfilter/logsChanged";
NSString *const kSTOSelfTestNotification     = @"com.starmoor.smsfilter/runSelfTest";

NSUInteger const kSTOMaxLogCount = 200;

static NSUInteger const kPersistentDedupWindow  = 30;
static NSTimeInterval const kMemoryDedupSeconds = 5.0;
static NSTimeInterval const kMemoryDedupTTL     = 30.0;

// Pre-rename storage domains; migrated once, then removed.
static NSString *const kLegacyPrefsDomain = @"com.nx.smsfilter";
static NSString *const kLegacyLogsDomain  = @"com.nx.smsfilter.logs";

#pragma mark - Compiled Rule

@interface STOCompiledRule : NSObject
@property (nonatomic, copy) NSString *raw;
@property (nonatomic, copy) NSString *normalized;
@property (nonatomic, strong, nullable) NSRegularExpression *regex;
@end

@implementation STOCompiledRule
@end

#pragma mark - Helpers

@interface STOConfig ()
+ (NSArray<NSString *> *)splitRulesFromText:(NSString *)text;
+ (NSArray<NSString *> *)sanitizedRules:(NSArray *)rawList;
@end

static inline NSString *STOSafeString(id value, NSString *fallback) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : fallback;
}

static inline id STOPrefsCopyValue(NSString *domain, CFStringRef key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)domain));
}

static inline void STOPrefsSetValue(NSString *domain, CFStringRef key, id value) {
    CFPreferencesSetAppValue(key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)domain);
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

static NSString *STONormalizeSenderString(NSString *raw) {
    if (raw.length == 0) return @"";
    static NSCharacterSet *stripSet;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableCharacterSet *set = [[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy];
        [set addCharactersInString:@"-()\u00A0\u200E\u200F\u202A\u202B\u202C\u202D\u202E\u2066\u2067\u2068\u2069"];
        stripSet = [set copy];
    });
    NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:stripSet];
    return [parts componentsJoinedByString:@""];
}

static NSArray<NSString *> *STOSenderCandidates(NSString *sender, NSString *subtitle, NSString *threadID) {
    NSMutableArray<NSString *> *rawInputs = [NSMutableArray arrayWithCapacity:3];
    if (threadID.length > 0) {
        NSRange sep = [threadID rangeOfString:@";" options:NSBackwardsSearch];
        NSString *handle = (sep.location != NSNotFound) ? [threadID substringFromIndex:sep.location + 1] : threadID;
        if (handle.length > 0) [rawInputs addObject:handle];
    }
    if (sender.length > 0)   [rawInputs addObject:sender];
    if (subtitle.length > 0) [rawInputs addObject:subtitle];

    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:rawInputs.count * 2];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:rawInputs.count * 2];

    void (^addCandidate)(NSString *) = ^(NSString *s) {
        if (s.length == 0 || [seen containsObject:s]) return;
        [seen addObject:s];
        [result addObject:s];
    };

    for (NSString *raw in rawInputs) {
        addCandidate(raw);
        NSString *compact = STONormalizeSenderString(raw);
        addCandidate(compact);
        if ([compact hasPrefix:@"+86"] && compact.length > 3) {
            addCandidate([compact substringFromIndex:3]);
        }
    }
    return result;
}

static BOOL STORegexMatchesString(NSRegularExpression *regex, NSString *text) {
    if (!regex || text.length == 0) return NO;
    return [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
}

// Copies data from the pre-rename domains (including the legacy capitalized keys)
// into the current ones, unless the current domain already has data, then drops the old domain.
static void STOMigrateLegacyDomains(void) {
    STOPrefsSync(kLegacyPrefsDomain);
    id enabled  = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("enabled"))
               ?: STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("Enabled"));
    id keywords = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("keywords"));
    if (![keywords isKindOfClass:[NSArray class]]) {
        id legacy = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("Keywords"));
        keywords = [legacy isKindOfClass:[NSString class]] ? [STOConfig splitRulesFromText:legacy] : nil;
    }
    if (enabled || keywords) {
        STOPrefsSync(kSTOPrefsDomain);
        if (!STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("keywords"))) {
            if ([enabled respondsToSelector:@selector(boolValue)]) {
                STOPrefsSetValue(kSTOPrefsDomain, CFSTR("enabled"), @([enabled boolValue]));
            }
            STOPrefsSetValue(kSTOPrefsDomain, CFSTR("keywords"), [STOConfig sanitizedRules:keywords ?: @[]]);
            STOPrefsSync(kSTOPrefsDomain);
        }
        STOPrefsRemoveDomain(kLegacyPrefsDomain);
    }

    STOPrefsSync(kLegacyLogsDomain);
    id entries = STOPrefsCopyValue(kLegacyLogsDomain, CFSTR("entries"));
    if (entries) {
        STOPrefsSync(kSTOLogsDomain);
        if ([entries isKindOfClass:[NSArray class]] && !STOPrefsCopyValue(kSTOLogsDomain, CFSTR("entries"))) {
            STOPrefsSetValue(kSTOLogsDomain, CFSTR("entries"), entries);
            STOPrefsSync(kSTOLogsDomain);
        }
        STOPrefsRemoveDomain(kLegacyLogsDomain);
    }
}

#pragma mark - STOLogEntry

@implementation STOLogEntry

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionaryWithCapacity:7];
    dict[@"id"] = self.entryID;
    dict[@"timestamp"] = @(self.timestamp);
    dict[@"sender"] = self.sender;
    dict[@"body"] = self.body;
    dict[@"matchedKeyword"] = self.matchedKeyword;
    if (self.bulletinID.length > 0) dict[@"bulletinID"] = self.bulletinID;
    if (self.threadID.length > 0)   dict[@"threadID"] = self.threadID;
    return [dict copy];
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;

    NSString *sender = STOSafeString(dict[@"sender"], nil);
    STOLogEntry *entry = [[STOLogEntry alloc] init];
    entry.entryID        = STOSafeString(dict[@"id"], [[NSUUID UUID] UUIDString]);
    entry.bulletinID     = STOSafeString(dict[@"bulletinID"], nil);
    entry.timestamp      = [dict[@"timestamp"] respondsToSelector:@selector(doubleValue)] ? [dict[@"timestamp"] doubleValue] : 0;
    entry.sender         = sender.length > 0 ? sender : kSTOUnknownSender;
    entry.body           = STOSafeString(dict[@"body"], @"");
    entry.matchedKeyword = STOSafeString(dict[@"matchedKeyword"], @"");
    entry.threadID       = STOSafeString(dict[@"threadID"], nil);
    return entry;
}

@end

#pragma mark - STOConfig

@implementation STOConfig {
    os_unfair_lock _lock;
    BOOL _enabled;
    NSArray<NSString *> *_keywords;
    NSArray<NSString *> *_senderRules;
    NSArray<NSString *> *_allowKeywords;
    NSArray<STOCompiledRule *> *_compiledKeywords;
    NSArray<STOCompiledRule *> *_compiledSenderRules;
    NSArray<STOCompiledRule *> *_compiledAllowRules;
    dispatch_queue_t _logQueue;
    NSMutableDictionary<NSString *, NSNumber *> *_recentDedup;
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
        _lock = OS_UNFAIR_LOCK_INIT;
        _enabled = YES;
        _keywords = @[];
        _senderRules = @[];
        _allowKeywords = @[];
        _compiledKeywords = @[];
        _compiledSenderRules = @[];
        _compiledAllowRules = @[];
        _logQueue = dispatch_queue_create("com.starmoor.smsfilter.logQueue", DISPATCH_QUEUE_SERIAL);
        _recentDedup = [NSMutableDictionary dictionary];
        STOMigrateLegacyDomains();
        [self reloadConfig];
    }
    return self;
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

#pragma mark - Rule Normalization & Compilation

+ (NSString *)trimmedRule:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]]) return @"";
    return [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (BOOL)isRegexRule:(NSString *)rule {
    NSString *trimmed = [self trimmedRule:rule];
    return trimmed.length >= 3 && [trimmed hasPrefix:@"/"] && [trimmed hasSuffix:@"/"];
}

+ (nullable NSError *)validateRule:(NSString *)rule {
    NSString *trimmed = [self trimmedRule:rule];
    if (![self isRegexRule:trimmed]) return nil;
    NSString *pattern = [trimmed substringWithRange:NSMakeRange(1, trimmed.length - 2)];
    NSError *error = nil;
    [NSRegularExpression regularExpressionWithPattern:pattern
                                              options:NSRegularExpressionCaseInsensitive
                                                error:&error];
    return error;
}

// Splits on newlines always, and on commas only outside /regex/ tokens (so /\d{4,6}/ stays intact).
+ (NSArray<NSString *> *)splitRulesFromText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return @[];

    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    NSMutableString *current = [NSMutableString string];
    BOOL inRegex = NO;
    BOOL escaped = NO;

    NSUInteger len = text.length;
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = [text characterAtIndex:i];
        if (ch == '\n' || ch == '\r') {
            if (current.length > 0) {
                [tokens addObject:[current copy]];
                [current setString:@""];
            }
            inRegex = NO;
            escaped = NO;
            continue;
        }
        if (!inRegex && (ch == ',' || ch == 0xFF0C)) {
            if (current.length > 0) {
                [tokens addObject:[current copy]];
                [current setString:@""];
            }
            continue;
        }
        if (inRegex) {
            if (escaped) {
                escaped = NO;
            } else if (ch == '\\') {
                escaped = YES;
            } else if (ch == '/') {
                inRegex = NO;
            }
        } else if (ch == '/') {
            NSString *prefix = [current stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (prefix.length == 0) {
                inRegex = YES;
            }
        }
        [current appendFormat:@"%C", ch];
    }
    if (current.length > 0) {
        [tokens addObject:[current copy]];
    }
    return tokens;
}

+ (NSArray<NSString *> *)sanitizedRules:(NSArray *)rawList {
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:rawList.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:rawList.count];
    for (id item in rawList) {
        NSString *rule = [self trimmedRule:item];
        if (rule.length == 0) continue;
        NSString *lower = [rule lowercaseString];
        if ([seen containsObject:lower]) continue;
        [seen addObject:lower];
        [result addObject:rule];
    }
    return [result copy];
}

+ (NSArray<STOCompiledRule *> *)compileRules:(NSArray<NSString *> *)rules {
    NSMutableArray<STOCompiledRule *> *compiled = [NSMutableArray arrayWithCapacity:rules.count];
    for (NSString *raw in rules) {
        if (raw.length == 0) continue;
        STOCompiledRule *item = [[STOCompiledRule alloc] init];
        item.raw = raw;
        if ([self isRegexRule:raw]) {
            NSString *pattern = [raw substringWithRange:NSMakeRange(1, raw.length - 2)];
            NSError *err = nil;
            NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                                   options:NSRegularExpressionCaseInsensitive
                                                                                     error:&err];
            if (!regex || err) continue; // Skip invalid regex rather than crashing SpringBoard
            item.regex = regex;
            item.normalized = @"";
        } else {
            NSString *norm = STONormalizeSenderString(raw);
            item.normalized = norm.length > 0 ? norm : raw;
        }
        [compiled addObject:item];
    }
    return [compiled copy];
}

#pragma mark - Config Persistence

- (void)reloadConfig {
    STOPrefsSync(kSTOPrefsDomain);

    id enVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("enabled"));
    BOOL enabled = [enVal respondsToSelector:@selector(boolValue)] ? [enVal boolValue] : YES;

    id kwVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("keywords"));
    NSArray<NSString *> *keywords = [kwVal isKindOfClass:[NSArray class]] ? [STOConfig sanitizedRules:kwVal] : @[];

    id srVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("senderRules"));
    NSArray<NSString *> *senderRules = [srVal isKindOfClass:[NSArray class]] ? [STOConfig sanitizedRules:srVal] : @[];

    id alVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("allowKeywords"));
    NSArray<NSString *> *allowKeywords = [alVal isKindOfClass:[NSArray class]] ? [STOConfig sanitizedRules:alVal] : @[];

    NSArray<STOCompiledRule *> *compiledKW = [STOConfig compileRules:keywords];
    NSArray<STOCompiledRule *> *compiledSR = [STOConfig compileRules:senderRules];
    NSArray<STOCompiledRule *> *compiledAL = [STOConfig compileRules:allowKeywords];

    os_unfair_lock_lock(&_lock);
    _enabled = enabled;
    _keywords = keywords;
    _senderRules = senderRules;
    _allowKeywords = allowKeywords;
    _compiledKeywords = compiledKW;
    _compiledSenderRules = compiledSR;
    _compiledAllowRules = compiledAL;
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
    NSArray<STOCompiledRule *> *compiled = [STOConfig compileRules:rules];
    switch (listType) {
        case STORuleListTypeKeywords:
            _keywords = rules;
            _compiledKeywords = compiled;
            break;
        case STORuleListTypeSenders:
            _senderRules = rules;
            _compiledSenderRules = compiled;
            break;
        case STORuleListTypeAllow:
            _allowKeywords = rules;
            _compiledAllowRules = compiled;
            break;
    }
}

- (void)mutateConfig:(BOOL (^)(void))mutation {
    os_unfair_lock_lock(&_lock);
    BOOL changed = mutation();
    BOOL enabled = _enabled;
    NSArray<NSString *> *keywords = _keywords;
    NSArray<NSString *> *senderRules = _senderRules;
    NSArray<NSString *> *allowKeywords = _allowKeywords;
    os_unfair_lock_unlock(&_lock);

    if (!changed) return;

    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("enabled"), @(enabled));
    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("keywords"), keywords ?: @[]);
    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("senderRules"), senderRules ?: @[]);
    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("allowKeywords"), allowKeywords ?: @[]);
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

- (BOOL)addRule:(NSString *)rule toList:(STORuleListType)listType error:(NSError * _Nullable * _Nullable)error {
    NSString *trimmed = [STOConfig trimmedRule:rule];
    if (trimmed.length == 0) return NO;

    NSError *regexErr = [STOConfig validateRule:trimmed];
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
    NSArray<NSString *> *parts = [STOConfig splitRulesFromText:multilineText];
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
            NSString *rule = [STOConfig trimmedRule:part];
            if (rule.length == 0) continue;
            if ([STOConfig validateRule:rule] != nil) {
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
    NSString *trimmed = [STOConfig trimmedRule:rule];
    if (trimmed.length == 0) return NO;

    NSError *regexErr = [STOConfig validateRule:trimmed];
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
        [self unlockedSetRules:[STOConfig sanitizedRules:updated] forList:listType];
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

#pragma mark - Matching

- (nullable NSString *)matchedRuleForSender:(nullable NSString *)sender
                                   subtitle:(nullable NSString *)subtitle
                                    message:(nullable NSString *)message
                                   threadID:(nullable NSString *)threadID {
    os_unfair_lock_lock(&_lock);
    BOOL enabled = _enabled;
    NSArray<STOCompiledRule *> *allowRules  = _compiledAllowRules;
    NSArray<STOCompiledRule *> *senderRules = _compiledSenderRules;
    NSArray<STOCompiledRule *> *keywordRules = _compiledKeywords;
    os_unfair_lock_unlock(&_lock);

    if (!enabled || (senderRules.count == 0 && keywordRules.count == 0)) return nil;

    NSString *safeMessage  = STOSafeString(message, @"");
    NSString *safeSender   = STOSafeString(sender, @"");
    NSString *safeSubtitle = STOSafeString(subtitle, @"");
    NSString *safeThreadID = STOSafeString(threadID, @"");

    NSArray<NSString *> *textFields = @[safeMessage, safeSender, safeSubtitle];
    NSArray<NSString *> *senderCandidates = STOSenderCandidates(safeSender, safeSubtitle, safeThreadID);

    // 1. Allowlist takes precedence over all block rules.
    for (STOCompiledRule *rule in allowRules) {
        for (NSString *field in textFields) {
            if (field.length == 0) continue;
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, field)) return nil;
            } else if ([field rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return nil;
            }
        }
        for (NSString *cand in senderCandidates) {
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, cand)) return nil;
            } else if ([cand rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return nil;
            }
        }
    }

    // 2. Sender / number prefix rules.
    for (STOCompiledRule *rule in senderRules) {
        for (NSString *cand in senderCandidates) {
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, cand)) {
                    return [NSString stringWithFormat:@"发件人 %@", rule.raw];
                }
            } else if (rule.normalized.length > 0 &&
                       [cand rangeOfString:rule.normalized
                                   options:(NSCaseInsensitiveSearch | NSAnchoredSearch)].location != NSNotFound) {
                return [NSString stringWithFormat:@"发件人 %@", rule.raw];
            }
        }
    }

    // 3. Content & sender keyword rules.
    for (STOCompiledRule *rule in keywordRules) {
        for (NSString *field in textFields) {
            if (field.length == 0) continue;
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, field)) return rule.raw;
            } else if ([field rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return rule.raw;
            }
        }
    }

    return nil;
}

#pragma mark - Logs (via cfprefsd XPC)

- (NSMutableArray<NSDictionary *> *)readRawLogsArray {
    STOPrefsSync(kSTOLogsDomain);
    id obj = STOPrefsCopyValue(kSTOLogsDomain, CFSTR("entries"));
    return [obj isKindOfClass:[NSArray class]] ? [obj mutableCopy] : [NSMutableArray array];
}

- (void)writeRawLogsArray:(NSArray<NSDictionary *> *)array {
    STOPrefsSetValue(kSTOLogsDomain, CFSTR("entries"), array ?: @[]);
    STOPrefsSync(kSTOLogsDomain);
}

- (BOOL)isRecentlySeenKey:(NSString *)dedupKey atTime:(NSTimeInterval)now {
    NSMutableArray<NSString *> *expired = [NSMutableArray array];
    for (NSString *key in _recentDedup) {
        if (now - _recentDedup[key].doubleValue > kMemoryDedupTTL) {
            [expired addObject:key];
        }
    }
    [_recentDedup removeObjectsForKeys:expired];

    NSNumber *lastSeen = _recentDedup[dedupKey];
    if (lastSeen && (now - lastSeen.doubleValue) < kMemoryDedupSeconds) {
        return YES;
    }
    _recentDedup[dedupKey] = @(now);
    return NO;
}

- (BOOL)containsBulletinID:(NSString *)bulletinID inRawLogs:(NSArray<NSDictionary *> *)rawLogs {
    if (bulletinID.length == 0) return NO;
    NSUInteger limit = MIN(rawLogs.count, kPersistentDedupWindow);
    for (NSUInteger i = 0; i < limit; i++) {
        NSDictionary *item = rawLogs[i];
        if ([item isKindOfClass:[NSDictionary class]] &&
            [STOSafeString(item[@"bulletinID"], nil) isEqualToString:bulletinID]) {
            return YES;
        }
    }
    return NO;
}

- (NSUInteger)logCount {
    __block NSUInteger count = 0;
    dispatch_sync(_logQueue, ^{
        count = [self readRawLogsArray].count;
    });
    return count;
}

- (NSArray<STOLogEntry *> *)loadLogs {
    __block NSArray<STOLogEntry *> *result = @[];
    dispatch_sync(_logQueue, ^{
        NSArray<NSDictionary *> *raw = [self readRawLogsArray];
        NSMutableArray<STOLogEntry *> *entries = [NSMutableArray arrayWithCapacity:raw.count];
        for (id item in raw) {
            STOLogEntry *entry = [STOLogEntry fromDictionary:item];
            if (entry) [entries addObject:entry];
        }
        result = [entries copy];
    });
    return result;
}

- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID {
    NSString *safeSender     = sender.length > 0 ? [sender copy] : kSTOUnknownSender;
    NSString *safeBody       = body.length > 0 ? [body copy] : @"";
    NSString *safeKeyword    = keyword.length > 0 ? [keyword copy] : @"";
    NSString *safeThread     = [threadID copy];
    NSString *safeBulletinID = [bulletinID copy];
    NSString *dedupKey = safeBulletinID.length > 0
        ? [NSString stringWithFormat:@"id:%@", safeBulletinID]
        : [NSString stringWithFormat:@"msg:%@|%@", safeSender, safeBody];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    dispatch_async(_logQueue, ^{
        if ([self isRecentlySeenKey:dedupKey atTime:now]) return;

        NSMutableArray<NSDictionary *> *raw = [self readRawLogsArray];
        if ([self containsBulletinID:safeBulletinID inRawLogs:raw]) return;

        STOLogEntry *entry = [[STOLogEntry alloc] init];
        entry.entryID        = [[NSUUID UUID] UUIDString];
        entry.bulletinID     = safeBulletinID;
        entry.timestamp      = now;
        entry.sender         = safeSender;
        entry.body           = safeBody;
        entry.matchedKeyword = safeKeyword;
        entry.threadID       = safeThread;

        [raw insertObject:[entry toDictionary] atIndex:0];
        if (raw.count > kSTOMaxLogCount) {
            [raw removeObjectsInRange:NSMakeRange(kSTOMaxLogCount, raw.count - kSTOMaxLogCount)];
        }
        [self writeRawLogsArray:raw];
        [STOConfig postDarwinNotification:kSTOLogsChangedNotification];
    });
}

// Deletes by ID rather than row index: SpringBoard may prepend new entries
// between the UI's last load and the user's swipe.
- (void)deleteLogWithID:(NSString *)entryID {
    if (entryID.length == 0) return;
    __block BOOL changed = NO;
    dispatch_sync(_logQueue, ^{
        NSMutableArray<NSDictionary *> *raw = [self readRawLogsArray];
        NSIndexSet *hits = [raw indexesOfObjectsPassingTest:^BOOL(NSDictionary *item, NSUInteger idx, BOOL *stop) {
            return [item isKindOfClass:[NSDictionary class]] && [STOSafeString(item[@"id"], nil) isEqualToString:entryID];
        }];
        if (hits.count > 0) {
            [raw removeObjectsAtIndexes:hits];
            [self writeRawLogsArray:raw];
            changed = YES;
        }
    });
    if (changed) {
        [STOConfig postDarwinNotification:kSTOLogsChangedNotification];
    }
}

- (void)clearLogs {
    dispatch_sync(_logQueue, ^{
        [self writeRawLogsArray:@[]];
        [self->_recentDedup removeAllObjects];
    });
    [STOConfig postDarwinNotification:kSTOLogsChangedNotification];
}

@end
