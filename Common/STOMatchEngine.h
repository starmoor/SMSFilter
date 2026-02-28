#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, STOMatchAction) {
    STOMatchActionDisabled  = 0,
    STOMatchActionNoRules   = 1,
    STOMatchActionAllowed   = 2,
    STOMatchActionBlocked   = 3,
    STOMatchActionUnmatched = 4,
};

@interface STOMatchResult : NSObject
@property (nonatomic, readonly) STOMatchAction action;
@property (nonatomic, readonly, copy, nullable) NSString *matchedRule;
@property (nonatomic, readonly, getter=isBlocked) BOOL blocked;

+ (instancetype)resultWithAction:(STOMatchAction)action matchedRule:(nullable NSString *)matchedRule;
+ (NSString *)nameForAction:(STOMatchAction)action;
@end

@interface STOMatchEngine : NSObject

- (instancetype)initWithKeywords:(NSArray<NSString *> *)keywords
                     senderRules:(NSArray<NSString *> *)senderRules
                   allowKeywords:(NSArray<NSString *> *)allowKeywords NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

// Rule helpers
+ (NSString *)trimmedRule:(id)raw;
+ (BOOL)isRegexRule:(NSString *)rule;
+ (nullable NSError *)validateRule:(NSString *)rule;
+ (NSArray<NSString *> *)splitRulesFromText:(NSString *)text;
+ (NSArray<NSString *> *)sanitizedRules:(NSArray *)rawList;
+ (nullable NSString *)firstPlainRuleInRules:(NSArray<NSString *> *)rules;

// Evaluation order: enabled check -> allowlist -> sender/prefix rules -> keyword rules.
- (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                                 sender:(nullable NSString *)sender
                               subtitle:(nullable NSString *)subtitle
                                message:(nullable NSString *)message
                               threadID:(nullable NSString *)threadID;

@end

NS_ASSUME_NONNULL_END
