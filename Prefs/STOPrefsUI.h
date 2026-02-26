#import "STOPrefsPrivate.h"

NS_ASSUME_NONNULL_BEGIN

@interface UIViewController (STOAlert)
- (void)sto_showAlert:(NSString *)title message:(nullable NSString *)message;
- (void)sto_confirmDestructive:(NSString *)title
                       message:(nullable NSString *)message
                   actionTitle:(NSString *)actionTitle
                       handler:(void (^)(void))handler;
- (void)sto_promptText:(NSString *)title
               message:(nullable NSString *)message
           initialText:(nullable NSString *)initialText
           placeholder:(nullable NSString *)placeholder
           actionTitle:(NSString *)actionTitle
               handler:(void (^)(NSString *text))handler;
@end

@interface UITableViewCell (STOFactory)
+ (instancetype)sto_placeholderCellWithText:(NSString *)text;
+ (instancetype)sto_destructiveCellWithText:(NSString *)text;
@end

@interface PSSpecifier (STOFactory)
+ (instancetype)sto_groupWithName:(nullable NSString *)name footer:(nullable NSString *)footer;
+ (instancetype)sto_switchWithName:(NSString *)name
                        identifier:(NSString *)identifier
                            target:(id)target
                               get:(SEL)getter
                               set:(SEL)setter;
+ (instancetype)sto_linkWithName:(NSString *)name
                      identifier:(NSString *)identifier
                          target:(id)target
                             get:(SEL)getter
                          detail:(Class)detailClass;
+ (instancetype)sto_buttonWithName:(NSString *)name
                        identifier:(NSString *)identifier
                            target:(id)target
                            action:(SEL)action;
@end

NS_ASSUME_NONNULL_END
