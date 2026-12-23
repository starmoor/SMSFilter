#import "STOClass0Filter.h"

NSString *const kSTOCTNotifyUIServiceName   = @"com.apple.CTNotifyUIService";
NSString *const kSTOSTKClass0SMSVCClassName = @"STKClass0SMSViewController";
NSString *const kSTOClass0MatchedRule       = @"[Class 0]";
NSString *const kSTOClass0FallbackSender    = @"Class 0 闪信";
NSString *const kSTOClass0FallbackBody      = @"已屏蔽 Class 0 闪信弹窗";

@interface STOClass0DefinitionProxy : NSObject
- (NSString *)serviceName;
- (NSString *)viewControllerClassName;
@end

@interface STOClass0ConfigContextProxy : NSObject
- (id)actions;
- (id)userInfo;
@end

@interface STOClass0ActionProxy : NSObject
- (id)sessionData;
- (id)address;
- (id)body;
@end

static inline NSString *STONonEmptyString(id value) {
    if ([value isKindOfClass:[NSString class]] && ((NSString *)value).length > 0) {
        return (NSString *)value;
    }
    return nil;
}

@implementation STOClass0Filter

+ (BOOL)isClass0ServiceName:(nullable NSString *)serviceName
    viewControllerClassName:(nullable NSString *)vcClassName {
    if (![serviceName isKindOfClass:[NSString class]] ||
        ![vcClassName isKindOfClass:[NSString class]]) {
        return NO;
    }
    return [serviceName isEqualToString:kSTOCTNotifyUIServiceName] &&
           [vcClassName isEqualToString:kSTOSTKClass0SMSVCClassName];
}

+ (BOOL)isClass0Definition:(nullable id)definition {
    if (!definition) return NO;
    if (![definition respondsToSelector:@selector(serviceName)] ||
        ![definition respondsToSelector:@selector(viewControllerClassName)]) {
        return NO;
    }
    NSString *serviceName = [(STOClass0DefinitionProxy *)definition serviceName];
    NSString *vcClassName = [(STOClass0DefinitionProxy *)definition viewControllerClassName];
    return [self isClass0ServiceName:serviceName viewControllerClassName:vcClassName];
}

+ (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                         blockClass0SMS:(BOOL)blockClass0SMS {
    if (!enabled) {
        return [STOMatchResult resultWithAction:STOMatchActionDisabled matchedRule:nil];
    }
    if (!blockClass0SMS) {
        return [STOMatchResult resultWithAction:STOMatchActionUnmatched matchedRule:nil];
    }
    return [STOMatchResult resultWithAction:STOMatchActionBlocked matchedRule:kSTOClass0MatchedRule];
}

+ (void)extractSender:(NSString * _Nullable * _Nullable)outSender
                 body:(NSString * _Nullable * _Nullable)outBody
fromConfigurationContext:(nullable id)configContext {
    NSString *sender = nil;
    NSString *body = nil;

    if (configContext) {
        if ([configContext respondsToSelector:@selector(actions)]) {
            id actions = [(STOClass0ConfigContextProxy *)configContext actions];
            if ([actions isKindOfClass:[NSSet class]] || [actions isKindOfClass:[NSArray class]]) {
                for (id action in actions) {
                    if (![action respondsToSelector:@selector(sessionData)]) continue;
                    id data = [(STOClass0ActionProxy *)action sessionData];
                    if (!data) continue;
                    if (!sender && [data respondsToSelector:@selector(address)]) {
                        sender = STONonEmptyString([(STOClass0ActionProxy *)data address]);
                    }
                    if (!body && [data respondsToSelector:@selector(body)]) {
                        body = STONonEmptyString([(STOClass0ActionProxy *)data body]);
                    }
                    if (sender && body) break;
                }
            }
        }
        if ((!sender || !body) && [configContext respondsToSelector:@selector(userInfo)]) {
            id rawInfo = [(STOClass0ConfigContextProxy *)configContext userInfo];
            if ([rawInfo isKindOfClass:[NSDictionary class]]) {
                NSDictionary *info = (NSDictionary *)rawInfo;
                if (!sender) sender = STONonEmptyString(info[@"Class0SMSAddress"]);
                if (!body)   body   = STONonEmptyString(info[@"Class0SMSBody"]);
            }
        }
    }

    if (outSender) *outSender = sender ?: kSTOClass0FallbackSender;
    if (outBody)   *outBody   = body ?: kSTOClass0FallbackBody;
}

@end
