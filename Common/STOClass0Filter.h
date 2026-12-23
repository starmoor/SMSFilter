#import <Foundation/Foundation.h>
#import "STOMatchEngine.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kSTOCTNotifyUIServiceName;
extern NSString *const kSTOSTKClass0SMSVCClassName;
extern NSString *const kSTOClass0MatchedRule;
extern NSString *const kSTOClass0FallbackSender;
extern NSString *const kSTOClass0FallbackBody;

// Pure, SpringBoard-independent decision and payload extraction logic for Class 0 (Flash) SMS.
@interface STOClass0Filter : NSObject

+ (BOOL)isClass0ServiceName:(nullable NSString *)serviceName
    viewControllerClassName:(nullable NSString *)vcClassName;

+ (BOOL)isClass0Definition:(nullable id)definition;

+ (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                         blockClass0SMS:(BOOL)blockClass0SMS;

+ (void)extractSender:(NSString * _Nullable * _Nullable)outSender
                 body:(NSString * _Nullable * _Nullable)outBody
fromConfigurationContext:(nullable id)configContext;

@end

NS_ASSUME_NONNULL_END
