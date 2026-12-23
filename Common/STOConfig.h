#import <Foundation/Foundation.h>
#import "STOMatchEngine.h"
#import "STOLogStore.h"
#import "STOClass0Filter.h"

NS_ASSUME_NONNULL_BEGIN

// Storage domains & keys
extern NSString *const kSTOPrefsDomain;
extern NSString *const kSTOPrefsKeyEnabled;
extern NSString *const kSTOPrefsKeyClass0Mode;
extern NSString *const kSTOPrefsKeyKeywords;
extern NSString *const kSTOPrefsKeySenderRules;
extern NSString *const kSTOPrefsKeyAllowKeywords;

// UI specifier contract
extern NSString *const kSTOSpecifierKeyListType;

// Diagnostic state domain & key
extern NSString *const kSTODiagStateDomain;
extern NSString *const kSTODiagKeySnapshot;

// Darwin notifications
extern NSString *const kSTOPrefsChangedNotification;
extern NSString *const kSTOSelfTestNotification;
extern NSString *const kSTOClass0SelfTestNotification;
extern NSString *const kSTODumpStateNotification;
extern NSString *const kSTOResetStatsNotification;

typedef NS_ENUM(NSInteger, STORuleListType) {
    STORuleListTypeKeywords = 0, // Block by content/sender substring or /regex/
    STORuleListTypeSenders  = 1, // Block by sender/number prefix or /regex/
    STORuleListTypeAllow    = 2, // Force-allow (whitelist) substring or /regex/
};

@interface STOConfig : NSObject

+ (instancetype)shared;

// Thread-safe config snapshot accessors
@property (nonatomic, readonly, getter=isEnabled) BOOL enabled;
@property (nonatomic, readonly) STOClass0FilterMode class0Mode;
@property (nonatomic, readonly) NSArray<NSString *> *keywords;
@property (nonatomic, readonly) NSArray<NSString *> *senderRules;
@property (nonatomic, readonly) NSArray<NSString *> *allowKeywords;

// Rule helper proxies
+ (BOOL)isRegexRule:(NSString *)rule;
+ (nullable NSError *)validateRule:(NSString *)rule;

// Config mutations (persisted via cfprefsd XPC + Darwin broadcast)
- (void)setEnabled:(BOOL)enabled;
- (void)setClass0Mode:(STOClass0FilterMode)class0Mode;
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
- (STOMatchResult *)evaluateSender:(nullable NSString *)sender
                          subtitle:(nullable NSString *)subtitle
                           message:(nullable NSString *)message
                          threadID:(nullable NSString *)threadID;
- (STOMatchResult *)evaluateClass0WithSender:(nullable NSString *)sender
                                        body:(nullable NSString *)body;
- (nullable NSString *)matchedRuleForSender:(nullable NSString *)sender
                                   subtitle:(nullable NSString *)subtitle
                                    message:(nullable NSString *)message
                                   threadID:(nullable NSString *)threadID;

// Intercept log storage (delegated to STOLogStore)
- (NSUInteger)logCount;
- (NSArray<STOLogEntry *> *)loadLogs;
- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID;
- (void)deleteLogWithID:(NSString *)entryID;
- (void)clearLogs;

// Diagnostic snapshot persistence (via cfprefsd XPC)
+ (void)writeDiagnosticSnapshot:(NSDictionary<NSString *, id> *)snapshot;
+ (nullable NSDictionary<NSString *, id> *)readDiagnosticSnapshot;

// Darwin notification helpers
+ (void)postDarwinNotification:(NSString *)name;
+ (void)addDarwinObserver:(nullable const void *)observer
                     name:(NSString *)name
                 callback:(CFNotificationCallback)callback
                 coalesce:(BOOL)coalesce;
+ (void)removeDarwinObserver:(nullable const void *)observer name:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
