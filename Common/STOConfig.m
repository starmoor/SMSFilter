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

#pragma mark - Helpers

@interface STOConfig ()
+ (NSArray<NSString *> *)splitKeywordsFromText:(NSString *)text;
+ (NSArray<NSString *> *)sanitizedKeywords:(NSArray *)rawList;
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

// Copies data from the pre-rename domains (including the legacy capitalized keys)
// into the current ones, unless the current domain already has data, then drops the old domain.
static void STOMigrateLegacyDomains(void) {
    STOPrefsSync(kLegacyPrefsDomain);
    id enabled  = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("enabled"))
               ?: STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("Enabled"));
    id keywords = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("keywords"));
    if (![keywords isKindOfClass:[NSArray class]]) {
        id legacy = STOPrefsCopyValue(kLegacyPrefsDomain, CFSTR("Keywords"));
        keywords = [legacy isKindOfClass:[NSString class]] ? [STOConfig splitKeywordsFromText:legacy] : nil;
    }
    if (enabled || keywords) {
        STOPrefsSync(kSTOPrefsDomain);
        if (!STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("keywords"))) {
            if ([enabled respondsToSelector:@selector(boolValue)]) {
                STOPrefsSetValue(kSTOPrefsDomain, CFSTR("enabled"), @([enabled boolValue]));
            }
            STOPrefsSetValue(kSTOPrefsDomain, CFSTR("keywords"), [STOConfig sanitizedKeywords:keywords ?: @[]]);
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

#pragma mark - Keyword Normalization

+ (NSString *)trimmedKeyword:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]]) return @"";
    return [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (NSArray<NSString *> *)splitKeywordsFromText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return @[];
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"\n,，"];
    return [text componentsSeparatedByCharactersInSet:separators];
}

+ (NSArray<NSString *> *)sanitizedKeywords:(NSArray *)rawList {
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:rawList.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:rawList.count];
    for (id item in rawList) {
        NSString *kw = [self trimmedKeyword:item];
        if (kw.length == 0) continue;
        NSString *lower = [kw lowercaseString];
        if ([seen containsObject:lower]) continue;
        [seen addObject:lower];
        [result addObject:kw];
    }
    return [result copy];
}

#pragma mark - Config Persistence

- (void)reloadConfig {
    STOPrefsSync(kSTOPrefsDomain);

    id enVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("enabled"));
    BOOL enabled = [enVal respondsToSelector:@selector(boolValue)] ? [enVal boolValue] : YES;

    id kwVal = STOPrefsCopyValue(kSTOPrefsDomain, CFSTR("keywords"));
    NSArray<NSString *> *keywords = [kwVal isKindOfClass:[NSArray class]] ? [STOConfig sanitizedKeywords:kwVal] : @[];

    os_unfair_lock_lock(&_lock);
    _enabled = enabled;
    _keywords = keywords;
    os_unfair_lock_unlock(&_lock);
}

- (void)mutateConfig:(BOOL (^)(void))mutation {
    os_unfair_lock_lock(&_lock);
    BOOL changed = mutation();
    BOOL enabled = _enabled;
    NSArray<NSString *> *keywords = _keywords;
    os_unfair_lock_unlock(&_lock);

    if (!changed) return;

    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("enabled"), @(enabled));
    STOPrefsSetValue(kSTOPrefsDomain, CFSTR("keywords"), keywords ?: @[]);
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

- (NSArray<NSString *> *)keywords {
    os_unfair_lock_lock(&_lock);
    NSArray<NSString *> *val = _keywords;
    os_unfair_lock_unlock(&_lock);
    return val;
}

- (void)setEnabled:(BOOL)enabled {
    [self mutateConfig:^BOOL {
        self->_enabled = enabled;
        return YES;
    }];
}

- (BOOL)addKeyword:(NSString *)keyword {
    NSString *trimmed = [STOConfig trimmedKeyword:keyword];
    if (trimmed.length == 0) return NO;

    __block BOOL added = NO;
    [self mutateConfig:^BOOL {
        for (NSString *existing in self->_keywords) {
            if ([existing caseInsensitiveCompare:trimmed] == NSOrderedSame) {
                return NO;
            }
        }
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        [updated insertObject:trimmed atIndex:0];
        self->_keywords = [updated copy];
        added = YES;
        return YES;
    }];
    return added;
}

- (NSInteger)addKeywordsFromText:(NSString *)multilineText {
    NSArray<NSString *> *parts = [STOConfig splitKeywordsFromText:multilineText];
    if (parts.count == 0) return 0;

    __block NSInteger added = 0;
    [self mutateConfig:^BOOL {
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:updated.count];
        for (NSString *existing in updated) {
            [seen addObject:[existing lowercaseString]];
        }
        for (NSString *part in parts) {
            NSString *kw = [STOConfig trimmedKeyword:part];
            if (kw.length == 0) continue;
            NSString *lower = [kw lowercaseString];
            if ([seen containsObject:lower]) continue;
            [seen addObject:lower];
            [updated addObject:kw];
            added++;
        }
        if (added > 0) {
            self->_keywords = [updated copy];
        }
        return added > 0;
    }];
    return added;
}

- (void)removeKeywordAtIndex:(NSUInteger)index {
    [self mutateConfig:^BOOL {
        if (index >= self->_keywords.count) return NO;
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        [updated removeObjectAtIndex:index];
        self->_keywords = [updated copy];
        return YES;
    }];
}

- (void)replaceKeywordAtIndex:(NSUInteger)index withKeyword:(NSString *)keyword {
    NSString *trimmed = [STOConfig trimmedKeyword:keyword];
    if (trimmed.length == 0) return;

    [self mutateConfig:^BOOL {
        if (index >= self->_keywords.count) return NO;
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        updated[index] = trimmed;
        self->_keywords = [STOConfig sanitizedKeywords:updated];
        return YES;
    }];
}

- (void)clearAllKeywords {
    [self mutateConfig:^BOOL {
        if (self->_keywords.count == 0) return NO;
        self->_keywords = @[];
        return YES;
    }];
}

#pragma mark - Matching

- (nullable NSString *)matchedKeywordForSender:(nullable NSString *)sender
                                      subtitle:(nullable NSString *)subtitle
                                       message:(nullable NSString *)message {
    os_unfair_lock_lock(&_lock);
    BOOL enabled = _enabled;
    NSArray<NSString *> *kws = _keywords;
    os_unfair_lock_unlock(&_lock);

    if (!enabled || kws.count == 0) return nil;

    NSArray<NSString *> *fields = @[
        STOSafeString(message, @""),
        STOSafeString(sender, @""),
        STOSafeString(subtitle, @""),
    ];

    for (NSString *kw in kws) {
        if (kw.length == 0) continue;
        for (NSString *field in fields) {
            if (field.length > 0 && [field rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return kw;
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
