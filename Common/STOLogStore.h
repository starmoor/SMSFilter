#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kSTOLogsDomain;
extern NSString *const kSTOLogsKeyEntries;
extern NSString *const kSTOLogsChangedNotification;
extern NSString *const kSTOUnknownSender;
extern NSUInteger const kSTOMaxLogCount;

// Explicit dictionary schema keys for STOLogEntry serialization
extern NSString *const kSTOLogFieldID;
extern NSString *const kSTOLogFieldBulletinID;
extern NSString *const kSTOLogFieldTimestamp;
extern NSString *const kSTOLogFieldSender;
extern NSString *const kSTOLogFieldBody;
extern NSString *const kSTOLogFieldMatchedKeyword;
extern NSString *const kSTOLogFieldThreadID;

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

@interface STOLogStore : NSObject

- (instancetype)initWithDomain:(NSString *)domain NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (NSUInteger)logCount;
- (NSArray<STOLogEntry *> *)loadLogs;
- (void)appendLogWithSender:(nullable NSString *)sender
                       body:(nullable NSString *)body
             matchedKeyword:(NSString *)keyword
                   threadID:(nullable NSString *)threadID
                 bulletinID:(nullable NSString *)bulletinID;
- (void)deleteLogWithID:(NSString *)entryID;
- (void)clearLogs;

@end

NS_ASSUME_NONNULL_END
