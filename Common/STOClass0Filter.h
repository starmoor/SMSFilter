#import <Foundation/Foundation.h>
#import "STOMatchEngine.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, STOClass0FilterMode) {
    STOClass0FilterModeOff        = 0, // Do not intercept Class 0 SMS
    STOClass0FilterModeMatchRules = 1, // Intercept only when matching allowlist/sender/keyword rules
    STOClass0FilterModeBlockAll   = 2, // Intercept all Class 0 SMS unconditionally
};

extern NSString *const kSTOCTNotifyUIServiceName;
extern NSString *const kSTOSTKClass0SMSVCClassName;
extern NSString *const kSTOClass0MatchedRule;
extern NSString *const kSTOClass0FallbackSender;
extern NSString *const kSTOClass0FallbackBody;

// Pure, SpringBoard-independent decision and payload extraction logic for Class 0 (Flash) SMS.
@interface STOClass0Filter : NSObject

+ (STOClass0FilterMode)normalizedMode:(NSInteger)rawMode;
+ (NSString *)nameForMode:(STOClass0FilterMode)mode;
+ (BOOL)parseModeName:(NSString *)name outMode:(STOClass0FilterMode * _Nullable)outMode;

+ (BOOL)isClass0ServiceName:(nullable NSString *)serviceName
    viewControllerClassName:(nullable NSString *)vcClassName;

+ (BOOL)isClass0Definition:(nullable id)definition;

// Extracts sender (_address) and body (_body) from BSAction XPC settings, sessionData, or userInfo.
// Returns YES if at least one of sender/body was extracted from the payload.
+ (BOOL)extractSender:(NSString * _Nullable * _Nullable)outSender
                 body:(NSString * _Nullable * _Nullable)outBody
fromConfigurationContext:(nullable id)configContext;

// Evaluates whether a Class 0 SMS should be suppressed under the current mode and rules.
+ (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                             class0Mode:(STOClass0FilterMode)mode
                                 sender:(nullable NSString *)sender
                                   body:(nullable NSString *)body
                            matchEngine:(nullable STOMatchEngine *)engine;

@end

NS_ASSUME_NONNULL_END
