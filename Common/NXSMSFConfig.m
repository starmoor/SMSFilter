#import "NXSMSFConfig.h"
#import <os/lock.h>

NSString *const kNXSMSFPrefsDomain   = @"com.nx.smsfilter";
NSString *const kNXSMSFLogsDomain    = @"com.nx.smsfilter.logs";
NSString *const kNXSMSFUnknownSender = @"未知发件人";

NSString *const kNXSMSFPrefsChangedNotification = @"com.nx.smsfilter/prefsChanged";
NSString *const kNXSMSFLogsChangedNotification  = @"com.nx.smsfilter/logsChanged";
NSString *const kNXSMSFSelfTestNotification     = @"com.nx.smsfilter/runSelfTest";

static NSInteger const kDefaultMaxLogCount      = 200;
static NSInteger const kMinMaxLogCount          = 20;
static NSInteger const kMaxMaxLogCount          = 1000;
static NSUInteger const kPersistentDedupWindow  = 30;
static NSTimeInterval const kMemoryDedupSeconds = 5.0;
static NSTimeInterval const kMemoryDedupTTL     = 30.0;

#pragma mark - Helpers

static inline NSString *NXSafeString(id value, NSString *fallback) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : fallback;
}

static inline id NXPrefsCopyValue(NSString *domain, CFStringRef key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue(key, (__bridge CFStringRef)domain));
}

static inline void NXPrefsSetValue(NSString *domain, CFStringRef key, id value) {
    CFPreferencesSetAppValue(key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)domain);
}

static inline void NXPrefsSync(NSString *domain) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
}

#pragma mark - NXSMSFLogEntry

@implementation NXSMSFLogEntry

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionaryWithCapacity:7];
    dict[@"id"] = self.entryID ?: [[NSUUID UUID] UUIDString];
    dict[@"timestamp"] = @(self.timestamp);
    dict[@"sender"] = self.sender.length > 0 ? self.sender : kNXSMSFUnknownSender;
    dict[@"body"] = self.body ?: @"";
    dict[@"matchedKeyword"] = self.matchedKeyword ?: @"";
    if (self.bulletinID.length > 0) dict[@"bulletinID"] = self.bulletinID;
    if (self.threadID.length > 0)   dict[@"threadID"] = self.threadID;
    return [dict copy];
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;

    NXSMSFLogEntry *entry = [[NXSMSFLogEntry alloc] init];
    entry.entryID        = NXSafeString(dict[@"id"], [[NSUUID UUID] UUIDString]);
    entry.bulletinID     = NXSafeString(dict[@"bulletinID"], nil);
    entry.timestamp      = [dict[@"timestamp"] respondsToSelector:@selector(doubleValue)] ? [dict[@"timestamp"] doubleValue] : 0;
    entry.sender         = NXSafeString(dict[@"sender"], kNXSMSFUnknownSender);
    entry.body           = NXSafeString(dict[@"body"], @"");
    entry.matchedKeyword = NXSafeString(dict[@"matchedKeyword"], @"");
    entry.threadID       = NXSafeString(dict[@"threadID"], nil);
    return entry;
}

@end

#pragma mark - NXSMSFConfig

@implementation NXSMSFConfig {
    os_unfair_lock _lock;
    BOOL _enabled;
    NSArray<NSString *> *_keywords;
    NSInteger _maxLogCount;
    dispatch_queue_t _logQueue;
    NSMutableDictionary<NSString *, NSNumber *> *_recentDedup;
}

+ (instancetype)shared {
    static NXSMSFConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[NXSMSFConfig alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = OS_UNFAIR_LOCK_INIT;
        _enabled = YES;
        _keywords = @[];
        _maxLogCount = kDefaultMaxLogCount;
        _logQueue = dispatch_queue_create("com.nx.smsfilter.logQueue", DISPATCH_QUEUE_SERIAL);
        _recentDedup = [NSMutableDictionary dictionary];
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
    NXPrefsSync(kNXSMSFPrefsDomain);

    BOOL enabled = YES;
    id enVal = NXPrefsCopyValue(kNXSMSFPrefsDomain, CFSTR("enabled"))
            ?: NXPrefsCopyValue(kNXSMSFPrefsDomain, CFSTR("Enabled"));
    if ([enVal respondsToSelector:@selector(boolValue)]) {
        enabled = [enVal boolValue];
    }

    NSArray<NSString *> *keywords = @[];
    id kwVal = NXPrefsCopyValue(kNXSMSFPrefsDomain, CFSTR("keywords"));
    if ([kwVal isKindOfClass:[NSArray class]]) {
        keywords = [NXSMSFConfig sanitizedKeywords:kwVal];
    } else {
        id legacy = NXPrefsCopyValue(kNXSMSFPrefsDomain, CFSTR("Keywords"));
        if ([legacy isKindOfClass:[NSString class]]) {
            keywords = [NXSMSFConfig sanitizedKeywords:[NXSMSFConfig splitKeywordsFromText:legacy]];
        }
    }

    NSInteger maxLogCount = kDefaultMaxLogCount;
    id maxVal = NXPrefsCopyValue(kNXSMSFPrefsDomain, CFSTR("maxLogCount"));
    if ([maxVal respondsToSelector:@selector(integerValue)]) {
        NSInteger parsed = [maxVal integerValue];
        if (parsed >= kMinMaxLogCount && parsed <= kMaxMaxLogCount) {
            maxLogCount = parsed;
        }
    }

    os_unfair_lock_lock(&_lock);
    _enabled = enabled;
    _keywords = keywords;
    _maxLogCount = maxLogCount;
    os_unfair_lock_unlock(&_lock);
}

- (void)mutateConfig:(BOOL (^)(void))mutation {
    os_unfair_lock_lock(&_lock);
    BOOL changed = mutation();
    BOOL enabled = _enabled;
    NSArray<NSString *> *keywords = _keywords;
    NSInteger maxLogCount = _maxLogCount;
    os_unfair_lock_unlock(&_lock);

    if (!changed) return;

    NXPrefsSetValue(kNXSMSFPrefsDomain, CFSTR("enabled"), @(enabled));
    NXPrefsSetValue(kNXSMSFPrefsDomain, CFSTR("keywords"), keywords ?: @[]);
    NXPrefsSetValue(kNXSMSFPrefsDomain, CFSTR("maxLogCount"), @(maxLogCount));
    NXPrefsSync(kNXSMSFPrefsDomain);
    [NXSMSFConfig postDarwinNotification:kNXSMSFPrefsChangedNotification];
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

- (NSInteger)maxLogCount {
    os_unfair_lock_lock(&_lock);
    NSInteger val = _maxLogCount;
    os_unfair_lock_unlock(&_lock);
    return val;
}

- (void)setEnabled:(BOOL)enabled {
    [self mutateConfig:^BOOL {
        self->_enabled = enabled;
        return YES;
    }];
}

- (void)setKeywords:(NSArray<NSString *> *)keywords {
    NSArray<NSString *> *clean = [NXSMSFConfig sanitizedKeywords:keywords ?: @[]];
    [self mutateConfig:^BOOL {
        self->_keywords = clean;
        return YES;
    }];
}

- (BOOL)addKeyword:(NSString *)keyword {
    NSString *trimmed = [NXSMSFConfig trimmedKeyword:keyword];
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
    NSArray<NSString *> *parts = [NXSMSFConfig splitKeywordsFromText:multilineText];
    if (parts.count == 0) return 0;

    __block NSInteger added = 0;
    [self mutateConfig:^BOOL {
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:updated.count];
        for (NSString *existing in updated) {
            [seen addObject:[existing lowercaseString]];
        }
        for (NSString *part in parts) {
            NSString *kw = [NXSMSFConfig trimmedKeyword:part];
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
    NSString *trimmed = [NXSMSFConfig trimmedKeyword:keyword];
    if (trimmed.length == 0) return;

    [self mutateConfig:^BOOL {
        if (index >= self->_keywords.count) return NO;
        NSMutableArray<NSString *> *updated = [self->_keywords mutableCopy];
        updated[index] = trimmed;
        self->_keywords = [NXSMSFConfig sanitizedKeywords:updated];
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
        NXSafeString(message, @""),
        NXSafeString(sender, @""),
        NXSafeString(subtitle, @""),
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
    NXPrefsSync(kNXSMSFLogsDomain);
    id obj = NXPrefsCopyValue(kNXSMSFLogsDomain, CFSTR("entries"));
    return [obj isKindOfClass:[NSArray class]] ? [obj mutableCopy] : [NSMutableArray array];
}

- (void)writeRawLogsArray:(NSArray<NSDictionary *> *)array {
    NXPrefsSetValue(kNXSMSFLogsDomain, CFSTR("entries"), array ?: @[]);
    NXPrefsSync(kNXSMSFLogsDomain);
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
            [NXSafeString(item[@"bulletinID"], nil) isEqualToString:bulletinID]) {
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

- (NSArray<NXSMSFLogEntry *> *)loadLogs {
    __block NSArray<NXSMSFLogEntry *> *result = @[];
    dispatch_sync(_logQueue, ^{
        NSArray<NSDictionary *> *raw = [self readRawLogsArray];
        NSMutableArray<NXSMSFLogEntry *> *entries = [NSMutableArray arrayWithCapacity:raw.count];
        for (id item in raw) {
            NXSMSFLogEntry *entry = [NXSMSFLogEntry fromDictionary:item];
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
    NSString *safeSender     = sender.length > 0 ? [sender copy] : kNXSMSFUnknownSender;
    NSString *safeBody       = body.length > 0 ? [body copy] : @"";
    NSString *safeKeyword    = keyword.length > 0 ? [keyword copy] : @"";
    NSString *safeThread     = [threadID copy];
    NSString *safeBulletinID = [bulletinID copy];
    NSString *dedupKey = safeBulletinID.length > 0
        ? [NSString stringWithFormat:@"id:%@", safeBulletinID]
        : [NSString stringWithFormat:@"msg:%@|%@", safeSender, safeBody];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSInteger limit = self.maxLogCount;

    dispatch_async(_logQueue, ^{
        if ([self isRecentlySeenKey:dedupKey atTime:now]) return;

        NSMutableArray<NSDictionary *> *raw = [self readRawLogsArray];
        if ([self containsBulletinID:safeBulletinID inRawLogs:raw]) return;

        NXSMSFLogEntry *entry = [[NXSMSFLogEntry alloc] init];
        entry.entryID        = [[NSUUID UUID] UUIDString];
        entry.bulletinID     = safeBulletinID;
        entry.timestamp      = now;
        entry.sender         = safeSender;
        entry.body           = safeBody;
        entry.matchedKeyword = safeKeyword;
        entry.threadID       = safeThread;

        [raw insertObject:[entry toDictionary] atIndex:0];
        if ((NSInteger)raw.count > limit) {
            [raw removeObjectsInRange:NSMakeRange((NSUInteger)limit, raw.count - (NSUInteger)limit)];
        }
        [self writeRawLogsArray:raw];
        [NXSMSFConfig postDarwinNotification:kNXSMSFLogsChangedNotification];
    });
}

- (void)deleteLogAtIndex:(NSUInteger)index {
    __block BOOL changed = NO;
    dispatch_sync(_logQueue, ^{
        NSMutableArray<NSDictionary *> *raw = [self readRawLogsArray];
        if (index < raw.count) {
            [raw removeObjectAtIndex:index];
            [self writeRawLogsArray:raw];
            changed = YES;
        }
    });
    if (changed) {
        [NXSMSFConfig postDarwinNotification:kNXSMSFLogsChangedNotification];
    }
}

- (void)clearLogs {
    dispatch_sync(_logQueue, ^{
        [self writeRawLogsArray:@[]];
        [self->_recentDedup removeAllObjects];
    });
    [NXSMSFConfig postDarwinNotification:kNXSMSFLogsChangedNotification];
}

@end
