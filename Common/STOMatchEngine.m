#import "STOMatchEngine.h"

#pragma mark - Compiled Rule

@interface STOCompiledRule : NSObject
@property (nonatomic, copy) NSString *raw;
@property (nonatomic, copy) NSString *normalized;
@property (nonatomic, strong, nullable) NSRegularExpression *regex;
@end

@implementation STOCompiledRule
@end

#pragma mark - Helpers

static inline NSString *STOMatchSafeString(id value, NSString *fallback) {
    return [value isKindOfClass:[NSString class]] ? (NSString *)value : fallback;
}

static NSString *STONormalizeSenderString(NSString *raw) {
    if (raw.length == 0) return @"";
    static NSCharacterSet *stripSet;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableCharacterSet *set = [[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy];
        [set addCharactersInString:@"-()\u00A0\u200E\u200F\u202A\u202B\u202C\u202D\u202E\u2066\u2067\u2068\u2069"];
        stripSet = [set copy];
    });
    NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:stripSet];
    return [parts componentsJoinedByString:@""];
}

static NSArray<NSString *> *STOSenderCandidates(NSString *sender, NSString *subtitle, NSString *threadID) {
    NSMutableArray<NSString *> *rawInputs = [NSMutableArray arrayWithCapacity:3];
    if (threadID.length > 0) {
        NSRange sep = [threadID rangeOfString:@";" options:NSBackwardsSearch];
        NSString *handle = (sep.location != NSNotFound) ? [threadID substringFromIndex:sep.location + 1] : threadID;
        if (handle.length > 0) [rawInputs addObject:handle];
    }
    if (sender.length > 0)   [rawInputs addObject:sender];
    if (subtitle.length > 0) [rawInputs addObject:subtitle];

    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:rawInputs.count * 2];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:rawInputs.count * 2];

    void (^addCandidate)(NSString *) = ^(NSString *s) {
        if (s.length == 0 || [seen containsObject:s]) return;
        [seen addObject:s];
        [result addObject:s];
    };

    for (NSString *raw in rawInputs) {
        addCandidate(raw);
        NSString *compact = STONormalizeSenderString(raw);
        addCandidate(compact);
        if ([compact hasPrefix:@"+86"] && compact.length > 3) {
            addCandidate([compact substringFromIndex:3]);
        }
    }
    return result;
}

static BOOL STORegexMatchesString(NSRegularExpression *regex, NSString *text) {
    if (!regex || text.length == 0) return NO;
    return [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
}

#pragma mark - STOMatchResult

@implementation STOMatchResult

+ (instancetype)resultWithAction:(STOMatchAction)action matchedRule:(nullable NSString *)matchedRule {
    return [[self alloc] initWithAction:action matchedRule:matchedRule];
}

- (instancetype)initWithAction:(STOMatchAction)action matchedRule:(nullable NSString *)matchedRule {
    self = [super init];
    if (self) {
        _action = action;
        _matchedRule = [matchedRule copy];
    }
    return self;
}

- (BOOL)isBlocked {
    return _action == STOMatchActionBlocked;
}

+ (NSString *)nameForAction:(STOMatchAction)action {
    switch (action) {
        case STOMatchActionDisabled:  return @"disabled";
        case STOMatchActionNoRules:   return @"no_rules";
        case STOMatchActionAllowed:   return @"allowed";
        case STOMatchActionBlocked:   return @"blocked";
        case STOMatchActionUnmatched: return @"unmatched";
    }
}

@end

#pragma mark - STOMatchEngine

@implementation STOMatchEngine {
    NSArray<STOCompiledRule *> *_compiledKeywords;
    NSArray<STOCompiledRule *> *_compiledSenderRules;
    NSArray<STOCompiledRule *> *_compiledAllowRules;
}

- (instancetype)initWithKeywords:(NSArray<NSString *> *)keywords
                     senderRules:(NSArray<NSString *> *)senderRules
                   allowKeywords:(NSArray<NSString *> *)allowKeywords {
    self = [super init];
    if (self) {
        _compiledKeywords    = [STOMatchEngine compileRules:keywords ?: @[]];
        _compiledSenderRules = [STOMatchEngine compileRules:senderRules ?: @[]];
        _compiledAllowRules  = [STOMatchEngine compileRules:allowKeywords ?: @[]];
    }
    return self;
}

#pragma mark - Rule Normalization & Compilation

+ (NSString *)trimmedRule:(id)raw {
    if (![raw isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (BOOL)isRegexRule:(NSString *)rule {
    NSString *trimmed = [self trimmedRule:rule];
    return trimmed.length >= 3 && [trimmed hasPrefix:@"/"] && [trimmed hasSuffix:@"/"];
}

+ (nullable NSError *)validateRule:(NSString *)rule {
    NSString *trimmed = [self trimmedRule:rule];
    if (![self isRegexRule:trimmed]) return nil;
    NSString *pattern = [trimmed substringWithRange:NSMakeRange(1, trimmed.length - 2)];
    NSError *error = nil;
    [NSRegularExpression regularExpressionWithPattern:pattern
                                              options:NSRegularExpressionCaseInsensitive
                                                error:&error];
    return error;
}

// Splits on newlines always, and on commas only outside /regex/ tokens (so /\d{4,6}/ stays intact).
+ (NSArray<NSString *> *)splitRulesFromText:(NSString *)text {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return @[];

    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    NSMutableString *current = [NSMutableString string];
    BOOL inRegex = NO;
    BOOL escaped = NO;

    NSUInteger len = text.length;
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = [text characterAtIndex:i];
        if (ch == '\n' || ch == '\r') {
            if (current.length > 0) {
                [tokens addObject:[current copy]];
                [current setString:@""];
            }
            inRegex = NO;
            escaped = NO;
            continue;
        }
        if (!inRegex && (ch == ',' || ch == 0xFF0C)) {
            if (current.length > 0) {
                [tokens addObject:[current copy]];
                [current setString:@""];
            }
            continue;
        }
        if (inRegex) {
            if (escaped) {
                escaped = NO;
            } else if (ch == '\\') {
                escaped = YES;
            } else if (ch == '/') {
                inRegex = NO;
            }
        } else if (ch == '/') {
            NSString *prefix = [current stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (prefix.length == 0) {
                inRegex = YES;
            }
        }
        [current appendFormat:@"%C", ch];
    }
    if (current.length > 0) {
        [tokens addObject:[current copy]];
    }
    return tokens;
}

+ (NSArray<NSString *> *)sanitizedRules:(NSArray *)rawList {
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:rawList.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:rawList.count];
    for (id item in rawList) {
        NSString *rule = [self trimmedRule:item];
        if (rule.length == 0) continue;
        NSString *lower = [rule lowercaseString];
        if ([seen containsObject:lower]) continue;
        [seen addObject:lower];
        [result addObject:rule];
    }
    return [result copy];
}

+ (nullable NSString *)firstPlainRuleInRules:(NSArray<NSString *> *)rules {
    for (NSString *rule in rules) {
        if (rule.length > 0 && ![self isRegexRule:rule]) {
            return rule;
        }
    }
    return nil;
}

+ (NSArray<STOCompiledRule *> *)compileRules:(NSArray<NSString *> *)rules {
    NSMutableArray<STOCompiledRule *> *compiled = [NSMutableArray arrayWithCapacity:rules.count];
    for (NSString *raw in rules) {
        if (raw.length == 0) continue;
        STOCompiledRule *item = [[STOCompiledRule alloc] init];
        item.raw = raw;
        if ([self isRegexRule:raw]) {
            NSString *pattern = [raw substringWithRange:NSMakeRange(1, raw.length - 2)];
            NSError *err = nil;
            NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                                   options:NSRegularExpressionCaseInsensitive
                                                                                     error:&err];
            if (!regex || err) continue; // Skip invalid regex rather than crashing SpringBoard
            item.regex = regex;
            item.normalized = @"";
        } else {
            NSString *norm = STONormalizeSenderString(raw);
            item.normalized = norm.length > 0 ? norm : raw;
        }
        [compiled addObject:item];
    }
    return [compiled copy];
}

#pragma mark - Evaluation

- (STOMatchResult *)evaluateWithEnabled:(BOOL)enabled
                                 sender:(nullable NSString *)sender
                               subtitle:(nullable NSString *)subtitle
                                message:(nullable NSString *)message
                               threadID:(nullable NSString *)threadID {
    if (!enabled) {
        return [STOMatchResult resultWithAction:STOMatchActionDisabled matchedRule:nil];
    }
    if (_compiledSenderRules.count == 0 && _compiledKeywords.count == 0) {
        return [STOMatchResult resultWithAction:STOMatchActionNoRules matchedRule:nil];
    }

    NSString *safeMessage  = STOMatchSafeString(message, @"");
    NSString *safeSender   = STOMatchSafeString(sender, @"");
    NSString *safeSubtitle = STOMatchSafeString(subtitle, @"");
    NSString *safeThreadID = STOMatchSafeString(threadID, @"");

    NSArray<NSString *> *textFields = @[safeMessage, safeSender, safeSubtitle];
    NSArray<NSString *> *senderCandidates = STOSenderCandidates(safeSender, safeSubtitle, safeThreadID);

    // 1. Allowlist takes precedence over all block rules.
    for (STOCompiledRule *rule in _compiledAllowRules) {
        for (NSString *field in textFields) {
            if (field.length == 0) continue;
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, field)) {
                    return [STOMatchResult resultWithAction:STOMatchActionAllowed matchedRule:rule.raw];
                }
            } else if ([field rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return [STOMatchResult resultWithAction:STOMatchActionAllowed matchedRule:rule.raw];
            }
        }
        for (NSString *cand in senderCandidates) {
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, cand)) {
                    return [STOMatchResult resultWithAction:STOMatchActionAllowed matchedRule:rule.raw];
                }
            } else if ([cand rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return [STOMatchResult resultWithAction:STOMatchActionAllowed matchedRule:rule.raw];
            }
        }
    }

    // 2. Sender / number prefix rules.
    for (STOCompiledRule *rule in _compiledSenderRules) {
        for (NSString *cand in senderCandidates) {
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, cand)) {
                    return [STOMatchResult resultWithAction:STOMatchActionBlocked
                                                matchedRule:[NSString stringWithFormat:@"发件人 %@", rule.raw]];
                }
            } else if (rule.normalized.length > 0 &&
                       [cand rangeOfString:rule.normalized
                                   options:(NSCaseInsensitiveSearch | NSAnchoredSearch)].location != NSNotFound) {
                return [STOMatchResult resultWithAction:STOMatchActionBlocked
                                            matchedRule:[NSString stringWithFormat:@"发件人 %@", rule.raw]];
            }
        }
    }

    // 3. Content & sender keyword rules.
    for (STOCompiledRule *rule in _compiledKeywords) {
        for (NSString *field in textFields) {
            if (field.length == 0) continue;
            if (rule.regex) {
                if (STORegexMatchesString(rule.regex, field)) {
                    return [STOMatchResult resultWithAction:STOMatchActionBlocked matchedRule:rule.raw];
                }
            } else if ([field rangeOfString:rule.raw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return [STOMatchResult resultWithAction:STOMatchActionBlocked matchedRule:rule.raw];
            }
        }
    }

    return [STOMatchResult resultWithAction:STOMatchActionUnmatched matchedRule:nil];
}

@end
