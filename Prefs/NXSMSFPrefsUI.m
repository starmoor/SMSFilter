#import "NXSMSFPrefsUI.h"

@implementation UIViewController (NXSMSFAlert)

- (void)nxsmsf_showAlert:(NSString *)title message:(nullable NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)nxsmsf_confirmDestructive:(NSString *)title
                          message:(nullable NSString *)message
                      actionTitle:(NSString *)actionTitle
                          handler:(void (^)(void))handler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:actionTitle
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        if (handler) handler();
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)nxsmsf_promptText:(NSString *)title
                  message:(nullable NSString *)message
              initialText:(nullable NSString *)initialText
              placeholder:(nullable NSString *)placeholder
              actionTitle:(NSString *)actionTitle
                  handler:(void (^)(NSString *text))handler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = initialText;
        tf.placeholder = placeholder;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:actionTitle
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        if (handler) handler(alert.textFields.firstObject.text ?: @"");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation UITableViewCell (NXSMSFFactory)

+ (instancetype)nxsmsf_placeholderCellWithText:(NSString *)text {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = text;
    cell.textLabel.textColor = [UIColor secondaryLabelColor];
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

+ (instancetype)nxsmsf_destructiveCellWithText:(NSString *)text {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = text;
    cell.textLabel.textColor = [UIColor systemRedColor];
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    return cell;
}

@end

@implementation PSSpecifier (NXSMSFFactory)

+ (instancetype)nxsmsf_groupWithName:(nullable NSString *)name footer:(nullable NSString *)footer {
    PSSpecifier *group = name.length > 0
        ? [PSSpecifier groupSpecifierWithName:name]
        : [PSSpecifier emptyGroupSpecifier];
    if (footer.length > 0) {
        [group setProperty:footer forKey:@"footerText"];
    }
    return group;
}

+ (instancetype)nxsmsf_switchWithName:(NSString *)name
                           identifier:(NSString *)identifier
                               target:(id)target
                                  get:(SEL)getter
                                  set:(SEL)setter {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:name
                                                       target:target
                                                          set:setter
                                                          get:getter
                                                       detail:Nil
                                                         cell:PSSwitchCell
                                                         edit:Nil];
    spec.identifier = identifier;
    return spec;
}

+ (instancetype)nxsmsf_linkWithName:(NSString *)name
                         identifier:(NSString *)identifier
                             target:(id)target
                                get:(SEL)getter
                             detail:(Class)detailClass {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:name
                                                       target:target
                                                          set:NULL
                                                          get:getter
                                                       detail:detailClass
                                                         cell:PSLinkCell
                                                         edit:Nil];
    spec.identifier = identifier;
    return spec;
}

+ (instancetype)nxsmsf_buttonWithName:(NSString *)name
                           identifier:(NSString *)identifier
                               target:(id)target
                               action:(SEL)action {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:name
                                                       target:target
                                                          set:NULL
                                                          get:NULL
                                                       detail:Nil
                                                         cell:PSButtonCell
                                                         edit:Nil];
    spec.identifier = identifier;
    spec.buttonAction = action;
    return spec;
}

@end
