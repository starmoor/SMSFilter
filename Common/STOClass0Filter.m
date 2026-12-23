#import "STOClass0Filter.h"
#if __has_include(<xpc/xpc.h>)
#import <xpc/xpc.h>
#else
// iOS public SDK omits <xpc/xpc.h>, while libSystem exports these libxpc symbols at link/runtime.
typedef id xpc_object_t;
typedef const struct _xpc_type_s *xpc_type_t;
extern const struct _xpc_type_s _xpc_type_dictionary;
#define XPC_TYPE_DICTIONARY (&_xpc_type_dictionary)
extern xpc_type_t xpc_get_type(xpc_object_t object);
extern const char * _Nullable xpc_dictionary_get_string(xpc_object_t xdict, const char *key);
#endif

NSString *const kSTOCTNotifyUIServiceName   = @"com.apple.CTNotifyUIService";
NSString *const kSTOSTKClass0SMSVCClassName = @"STKClass0SMSViewController";
NSString *const kSTOClass0MatchedRule       = @"[Class 0]";
NSString *const kSTOClass0FallbackSender    = @"Class 0 闪信";
NSString *const kSTOClass0FallbackBody      = @"已屏蔽 Class 0 闪信弹窗";

// SIMToolkitUI STKSessionAction stores the BSXPCCoding dictionary of STKClass0SMSSessionData
// in its BSAction.info (BSSettings) at setting index 3, with XPC keys "_body" and "_address".
static NSUInteger const kSTKSessionDataSettingKey = 3;

@interface STOClass0DefinitionProxy : NSObject
- (NSString *)serviceName;
- (NSString *)viewControllerClassName;
@end

@interface STOClass0ConfigContextProxy : NSObject
- (id)actions;
- (id)userInfo;
@end

@interface STOClass0SettingsProxy : NSObject
- (id)objectForSetting:(NSUInteger)setting;
@end

@interface STOClass0ActionProxy : NSObject
- (id)info;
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

static inline NSString *STOXPCString(xpc_object_t dict, const char *key) {
    if (!dict || !key) return nil;
    const char *cstr = xpc_dictionary_get_string(dict, key);
    if (!cstr || cstr[0] == '\0') return nil;
    return [NSString stringWithUTF8String:cstr];
}

@implementation STOClass0Filter

+ (STOClass0FilterMode)normalizedMode:(NSInteger)rawMode {
    switch (rawMode) {
        case STOClass0FilterModeOff:        return STOClass0FilterModeOff;
        case STOClass0FilterModeMatchRules: return STOClass0FilterModeMatchRules;
        case STOClass0FilterModeBlockAll:   return STOClass0FilterModeBlockAll;
        default:                            return STOClass0FilterModeMatchRules;
    }
}

+ (NSString *)nameForMode:(STOClass0FilterMode)mode {
    switch (mode) {
        case STOClass0FilterModeOff:        return @"off";
        case STOClass0FilterModeMatchRules: return @"rules";
        case STOClass0FilterModeBlockAll:   return @"all";
    }
}

+ (BOOL)parseModeName:(NSString *)name outMode:(STOClass0FilterMode * _Nullable)outMode {
    if (![name isKindOfClass:[NSString class]]) return NO;
    NSString *lower = [name lowercaseString];
    if ([lower isEqualToString:@"off"] || [lower isEqualToString:@"0"] || [lower isEqualToString:@"false"]) {
        if (outMode) *outMode = STOClass0FilterModeOff;
        return YES;
    }
    if ([lower isEqualToString:@"rules"] || [lower isEqualToString:@"rule"] || [lower isEqualToString:@"keywords"] || [lower isEqualToString:@"1"]) {
        if (outMode) *outMode = STOClass0FilterModeMatchRules;
        return YES;
    }
    if ([lower isEqualToString:@"all"] || [lower isEqualToString:@"blockall"] || [lower isEqualToString:@"2"]) {
        if (outMode) *outMode = STOClass0FilterModeBlockAll;
        return YES;
    }
    return NO;
}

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

+ (BOOL)extractSender:(NSString * _Nullable * _Nullable)outSender
                 body:(NSString * _Nullable * _Nullable)outBody
fromConfigurationContext:(nullable id)configContext {
    NSString *sender = nil;
    NSString *body = nil;

    if (configContext) {
        if ([configContext respondsToSelector:@selector(actions)]) {
            id actions = [(STOClass0ConfigContextProxy *)configContext actions];
            if ([actions isKindOfClass:[NSSet class]] || [actions isKindOfClass:[NSArray class]]) {
                for (id action in actions) {
                    // 1. Primary wire path in SpringBoard: BSAction.info (BSSettings) setting 3 -> XPC dictionary
                    if ((!sender || !body) && [action respondsToSelector:@selector(info)]) {
                        id info = [(STOClass0ActionProxy *)action info];
                        if (info && [info respondsToSelector:@selector(objectForSetting:)]) {
                            id rawObj = [(STOClass0SettingsProxy *)info objectForSetting:kSTKSessionDataSettingKey];
                            if (rawObj && xpc_get_type((xpc_object_t)rawObj) == XPC_TYPE_DICTIONARY) {
                                xpc_object_t xpcDict = (xpc_object_t)rawObj;
                                if (!sender) sender = STOXPCString(xpcDict, "_address");
                                if (!body)   body   = STOXPCString(xpcDict, "_body");
                            }
                        }
                    }

                    // 2. Direct STKClass0SMSSessionAction.sessionData path (when SIMToolkitUI is loaded or in tests)
                    if ((!sender || !body) && [action respondsToSelector:@selector(sessionData)]) {
                        id data = [(STOClass0ActionProxy *)action sessionData];
                        if (data) {
                            if (!sender && [data respondsToSelector:@selector(address)]) {
                                sender = STONonEmptyString([(STOClass0ActionProxy *)data address]);
                            }
                            if (!body && [data respondsToSelector:@selector(body)]) {
                                body = STONonEmptyString([(STOClass0ActionProxy *)data body]);
                            }
                        }
                    }

                    if (sender && body) break;
                }
            }
        }

        // 3. userInfo fallback (used by self-test and legacy dictionaries)
        if ((!sender || !body) && [configContext respondsToSelector:@selector(userInfo)]) {
            id rawInfo = [(STOClass0ConfigContextProxy *)configContext userInfo];
            if ([rawInfo isKindOfClass:[NSDictionary class]]) {
                NSDictionary *info = (NSDictionary *)rawInfo;
                if (!sender) sender = STONonEmptyString(info[@"Class0SMSAddress"]);
                if (!body)   body   = STONonEmptyString(info[@"Class0SMSBody"]);
            }
        }
    }

    BOOL extracted = (sender.length > 0 || body.length > 0);
    if (outSender) *outSender = sender;
    if (outBody)   *outBody   = body;
    return extracted;
}

+ (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                             class0Mode:(STOClass0FilterMode)mode
                                 sender:(nullable NSString *)sender
                                   body:(nullable NSString *)body
                            matchEngine:(nullable STOMatchEngine *)engine {
    if (!enabled) {
        return [STOMatchResult resultWithAction:STOMatchActionDisabled matchedRule:nil];
    }

    switch (mode) {
        case STOClass0FilterModeOff:
            return [STOMatchResult resultWithAction:STOMatchActionUnmatched matchedRule:nil];

        case STOClass0FilterModeBlockAll:
            return [STOMatchResult resultWithAction:STOMatchActionBlocked matchedRule:kSTOClass0MatchedRule];

        case STOClass0FilterModeMatchRules: {
            if (!engine) {
                return [STOMatchResult resultWithAction:STOMatchActionNoRules matchedRule:nil];
            }
            // Fail-open if neither sender nor body could be extracted, so emergency alerts are never silently dropped.
            if (sender.length == 0 && body.length == 0) {
                return [STOMatchResult resultWithAction:STOMatchActionUnmatched matchedRule:nil];
            }
            STOMatchResult *res = [engine evaluateWithEnabled:YES
                                                       sender:sender
                                                     subtitle:nil
                                                      message:body
                                                     threadID:nil];
            if (res.isBlocked) {
                NSString *tag = res.matchedRule.length > 0
                    ? [NSString stringWithFormat:@"%@ %@", kSTOClass0MatchedRule, res.matchedRule]
                    : kSTOClass0MatchedRule;
                return [STOMatchResult resultWithAction:STOMatchActionBlocked matchedRule:tag];
            }
            return res;
        }
    }
}

@end
