#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kSTOPrefsDomain;
extern NSString *const kSTOLogsDomain;
extern NSString *const kSTOUnknownSender;

extern NSString *const kSTOPrefsChangedNotification;
extern NSString *const kSTOLogsChangedNotification;
extern NSString *const kSTOSelfTestNotification;

extern NSUInteger const kSTOMaxLogCount;

typedef NS_ENUM(NSInteger, STORuleListType) {
    STORuleListTypeKeywords = 0, // Block by content/sender substring or /regex/
    STORuleListTypeSenders  = 1, // Block by sender/number prefix or /regex/
    STORuleListTypeAllow    = 2, // Force-allow (whitelist) substring or /regex/
};

@interface STOLogEntry : NSObject
@property (nonatomic, copy) NSString *entryID;
@property (nonatomic, copy, nullable) NSString *bulletinID;
@property (nonatomic, assign) NSTimeInterval timestamp;
@property (nonatomic, copy) NSString *sender;
@property (nonatomic, copy) NSString *body;
@property (nonatomic, copy) NSString *matchedKeyword;
@property (nonatomic, copy, nullable) NSString *threadID;

- (NSDictionary<NSString *, id> *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface STOConfig : NSObject

+ (instancetype)shared;

// Thread-safe config snapshot accessors
@property (nonatomic, readonly, getter=isEnabled) BOOL enabled;
@property (nonatomic, readonly) NSArray<NSString *> *keywords;
@property (nonatomic, readonly) NSArray<NSString *> *senderRules;
@property (nonatomic, readonly) NSArray<NSString *> *allowKeywords;

// Rule helpers
+ (BOOL)isRegexRule:(NSString *)rule;
+ (nullable NSError *)validateRule:(NSString *)rule;

// Config mutations (persisted via cfprefsd XPC + Darwin broadcast)
- (void)setEnabled:(BOOL)enabled;
- (NSArray<NSString *> *)rulesForList:(STORuleListType)listType;
- (BOOL)addRule:(NSString *)rule toList:(STORuleListType)listType error:(NSError * _Nullable * _Nullable)error;
- (NSInteger)addRulesFromText:(NSString *)multilineText
                       toList:(STORuleListType)listType
                 invalidCount:(NSInteger * _Nullable)invalidCount;
- (void)removeRuleAtIndex:(NSUInteger)index fromList:(STORuleListType)listType;
- (BOOL)replaceRuleAtIndex:(NSUInteger)index
                  withRule:(NSString *)rule
                    inList:(STORuleListType)listType
                     error:(NSError * _Nullable * _Nullable)error;
- (void)clearRulesForList:(STORuleListType)listType;
- (void)reloadConfig;

// Rule evaluation: allowlist -> sender/prefix rules -> keyword rules.
// Returns display label of matched block rule, or nil if allowed / unmatched.
- (nullable NSString *)matchedRuleForSender:(nullable NSString *)sender
                                   subtitle:(nullable NSString *)subtitle
                                    message:(nullable NSString *)message
                                   threadID:(nullable NSString *)threadID;

// Intercept log storage
- (NSUInteger)logCount;
- (NSArray<STOLogEntry *> *)loadLogs;
- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID;
- (void)deleteLogWithID:(NSString *)entryID;
- (void)clearLogs;

// Darwin notification helpers
+ (void)postDarwinNotification:(NSString *)name;
+ (void)addDarwinObserver:(nullable const void *)observer
                     name:(NSString *)name
                 callback:(CFNotificationCallback)callback
                 coalesce:(BOOL)coalesce;
+ (void)removeDarwinObserver:(nullable const void *)observer name:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
