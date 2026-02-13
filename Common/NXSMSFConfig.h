#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kNXSMSFPrefsDomain;
extern NSString *const kNXSMSFLogsDomain;
extern NSString *const kNXSMSFUnknownSender;

extern NSString *const kNXSMSFPrefsChangedNotification;
extern NSString *const kNXSMSFLogsChangedNotification;
extern NSString *const kNXSMSFSelfTestNotification;

@interface NXSMSFLogEntry : NSObject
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

@interface NXSMSFConfig : NSObject

+ (instancetype)shared;

// Thread-safe config snapshot accessors
@property (nonatomic, readonly, getter=isEnabled) BOOL enabled;
@property (nonatomic, readonly) NSArray<NSString *> *keywords;
@property (nonatomic, readonly) NSInteger maxLogCount;

// Config mutations (persisted via cfprefsd XPC + Darwin broadcast)
- (void)setEnabled:(BOOL)enabled;
- (void)setKeywords:(NSArray<NSString *> *)keywords;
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
- (NSArray<NXSMSFLogEntry *> *)loadLogs;
- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID;
- (void)deleteLogAtIndex:(NSUInteger)index;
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
