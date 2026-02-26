#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kSTOPrefsDomain;
extern NSString *const kSTOLogsDomain;
extern NSString *const kSTOUnknownSender;

extern NSString *const kSTOPrefsChangedNotification;
extern NSString *const kSTOLogsChangedNotification;
extern NSString *const kSTOSelfTestNotification;

extern NSUInteger const kSTOMaxLogCount;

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

// Config mutations (persisted via cfprefsd XPC + Darwin broadcast)
- (void)setEnabled:(BOOL)enabled;
- (BOOL)addKeyword:(NSString *)keyword;
- (NSInteger)addKeywordsFromText:(NSString *)multilineText;
- (void)removeKeywordAtIndex:(NSUInteger)index;
- (void)replaceKeywordAtIndex:(NSUInteger)index withKeyword:(NSString *)keyword;
- (void)clearAllKeywords;
- (void)reloadConfig;

// Case-insensitive keyword matching against sender, subtitle, and message body
- (nullable NSString *)matchedKeywordForSender:(nullable NSString *)sender
                                      subtitle:(nullable NSString *)subtitle
                                       message:(nullable NSString *)message;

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
