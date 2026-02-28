#import "STOLogStore.h"

NSString *const kSTOLogsDomain              = @"com.starmoor.smsfilter.logs";
NSString *const kSTOLogsKeyEntries          = @"entries";
NSString *const kSTOLogsChangedNotification = @"com.starmoor.smsfilter/logsChanged";
NSString *const kSTOUnknownSender           = @"未知发件人";
NSUInteger const kSTOMaxLogCount            = 200;

NSString *const kSTOLogFieldID              = @"id";
NSString *const kSTOLogFieldBulletinID      = @"bulletinID";
NSString *const kSTOLogFieldTimestamp       = @"timestamp";
NSString *const kSTOLogFieldSender          = @"sender";
NSString *const kSTOLogFieldBody            = @"body";
NSString *const kSTOLogFieldMatchedKeyword  = @"matchedKeyword";
NSString *const kSTOLogFieldThreadID        = @"threadID";

static NSUInteger const kPersistentDedupWindow  = 30;
static NSTimeInterval const kMemoryDedupSeconds = 5.0;
static NSTimeInterval const kMemoryDedupTTL     = 30.0;

static inline NSString *STOLogSafeString(id value, NSString *fallback) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : fallback;
}

static void STOLogPostChangedNotification(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kSTOLogsChangedNotification,
                                         NULL,
                                         NULL,
                                         true);
}

#pragma mark - STOLogEntry

@implementation STOLogEntry

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionaryWithCapacity:7];
    dict[kSTOLogFieldID]             = self.entryID;
    dict[kSTOLogFieldTimestamp]      = @(self.timestamp);
    dict[kSTOLogFieldSender]         = self.sender;
    dict[kSTOLogFieldBody]           = self.body;
    dict[kSTOLogFieldMatchedKeyword] = self.matchedKeyword;
    if (self.bulletinID.length > 0) dict[kSTOLogFieldBulletinID] = self.bulletinID;
    if (self.threadID.length > 0)   dict[kSTOLogFieldThreadID]   = self.threadID;
    return [dict copy];
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;

    NSString *sender = STOLogSafeString(dict[kSTOLogFieldSender], nil);
    STOLogEntry *entry = [[STOLogEntry alloc] init];
    entry.entryID        = STOLogSafeString(dict[kSTOLogFieldID], [[NSUUID UUID] UUIDString]);
    entry.bulletinID     = STOLogSafeString(dict[kSTOLogFieldBulletinID], nil);
    entry.timestamp      = [dict[kSTOLogFieldTimestamp] respondsToSelector:@selector(doubleValue)]
                         ? [dict[kSTOLogFieldTimestamp] doubleValue]
                         : 0;
    entry.sender         = sender.length > 0 ? sender : kSTOUnknownSender;
    entry.body           = STOLogSafeString(dict[kSTOLogFieldBody], @"");
    entry.matchedKeyword = STOLogSafeString(dict[kSTOLogFieldMatchedKeyword], @"");
    entry.threadID       = STOLogSafeString(dict[kSTOLogFieldThreadID], nil);
    return entry;
}

@end

#pragma mark - STOLogStore

@implementation STOLogStore {
    NSString *_domain;
    dispatch_queue_t _logQueue;
    NSMutableDictionary<NSString *, NSNumber *> *_recentDedup;
}

- (instancetype)initWithDomain:(NSString *)domain {
    self = [super init];
    if (self) {
        _domain      = [domain copy];
        _logQueue    = dispatch_queue_create("com.starmoor.smsfilter.logQueue", DISPATCH_QUEUE_SERIAL);
        _recentDedup = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSMutableArray<NSDictionary *> *)readRawLogsArray {
    CFStringRef cfDomain = (__bridge CFStringRef)_domain;
    CFPreferencesAppSynchronize(cfDomain);
    id obj = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)kSTOLogsKeyEntries, cfDomain));
    return [obj isKindOfClass:[NSArray class]] ? [obj mutableCopy] : [NSMutableArray array];
}

- (void)writeRawLogsArray:(NSArray<NSDictionary *> *)array {
    CFStringRef cfDomain = (__bridge CFStringRef)_domain;
    CFPreferencesSetAppValue((__bridge CFStringRef)kSTOLogsKeyEntries,
                             (__bridge CFPropertyListRef)(array ?: @[]),
                             cfDomain);
    CFPreferencesAppSynchronize(cfDomain);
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
            [STOLogSafeString(item[kSTOLogFieldBulletinID], nil) isEqualToString:bulletinID]) {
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
        STOLogPostChangedNotification();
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
            return [item isKindOfClass:[NSDictionary class]] &&
                   [STOLogSafeString(item[kSTOLogFieldID], nil) isEqualToString:entryID];
        }];
        if (hits.count > 0) {
            [raw removeObjectsAtIndexes:hits];
            [self writeRawLogsArray:raw];
            changed = YES;
        }
    });
    if (changed) {
        STOLogPostChangedNotification();
    }
}

- (void)clearLogs {
    dispatch_sync(_logQueue, ^{
        [self writeRawLogsArray:@[]];
        [self->_recentDedup removeAllObjects];
    });
    STOLogPostChangedNotification();
}

@end
