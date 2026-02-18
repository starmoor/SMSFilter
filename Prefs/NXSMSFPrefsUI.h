#import "NXSMSFPrefsPrivate.h"

NS_ASSUME_NONNULL_BEGIN

@interface UIViewController (NXSMSFAlert)
- (void)nxsmsf_showAlert:(NSString *)title message:(nullable NSString *)message;
- (void)nxsmsf_confirmDestructive:(NSString *)title
                          message:(nullable NSString *)message
                      actionTitle:(NSString *)actionTitle
                          handler:(void (^)(void))handler;
- (void)nxsmsf_promptText:(NSString *)title
                  message:(nullable NSString *)message
              initialText:(nullable NSString *)initialText
              placeholder:(nullable NSString *)placeholder
              actionTitle:(NSString *)actionTitle
                  handler:(void (^)(NSString *text))handler;
@end

@interface UITableViewCell (NXSMSFFactory)
+ (instancetype)nxsmsf_placeholderCellWithText:(NSString *)text;
+ (instancetype)nxsmsf_destructiveCellWithText:(NSString *)text;
@end

@interface PSSpecifier (NXSMSFFactory)
+ (instancetype)nxsmsf_groupWithName:(nullable NSString *)name footer:(nullable NSString *)footer;
+ (instancetype)nxsmsf_switchWithName:(NSString *)name
                           identifier:(NSString *)identifier
                               target:(id)target
                                  get:(SEL)getter
                                  set:(SEL)setter;
+ (instancetype)nxsmsf_linkWithName:(NSString *)name
                         identifier:(NSString *)identifier
                             target:(id)target
                                get:(SEL)getter
                             detail:(Class)detailClass;
+ (instancetype)nxsmsf_buttonWithName:(NSString *)name
                           identifier:(NSString *)identifier
                               target:(id)target
                               action:(SEL)action;
@end

NS_ASSUME_NONNULL_END
