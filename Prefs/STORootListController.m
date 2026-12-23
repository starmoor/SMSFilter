#import "STORootListController.h"
#import "STORulesController.h"
#import "STOLogsController.h"
#import "STOPrefsUI.h"
#import "../Common/STOConfig.h"

static NSTimeInterval const kSelfTestTimeout = 3.0;
static NSString *const kSMSFilterName    = @"SMSFilter";
static NSString *const kSMSFilterVersion = @"1.1.0";
static NSString *const kSMSFilterAuthor  = @"starmoor";
static NSString *const kSMSFilterLicense = @"MIT";
static NSString *const kSMSFilterGitHub  = @"https://github.com/starmoor/SMSFilter";

static NSString *STOLocalizedString(NSString *key) {
    NSBundle *bundle = [NSBundle bundleForClass:[STORootListController class]];
    return NSLocalizedStringFromTableInBundle(key, @"Localizable", bundle, nil);
}

@interface STORootListController ()
- (void)handleLogsChanged;
@end

static void STORootLogsChangedCB(CFNotificationCenterRef center,
                                 void *observer,
                                 CFStringRef name,
                                 const void *object,
                                 CFDictionaryRef userInfo) {
    STORootListController *ctrl = (__bridge STORootListController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        [ctrl handleLogsChanged];
    });
}

@implementation STORootListController {
    NSString *_pendingTestRule;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [STOConfig addDarwinObserver:(__bridge const void *)self
                                name:kSTOLogsChangedNotification
                            callback:STORootLogsChangedCB
                            coalesce:YES];
    }
    return self;
}

- (void)dealloc {
    [STOConfig removeDarwinObserver:(__bridge const void *)self
                               name:kSTOLogsChangedNotification];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"短信拦截";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[STOConfig shared] reloadConfig];
    [self reloadSpecifiers];
}

- (PSSpecifier *)ruleLinkWithName:(NSString *)name
                       identifier:(NSString *)identifier
                           getter:(SEL)getter
                         listType:(STORuleListType)listType {
    PSSpecifier *spec = [PSSpecifier sto_linkWithName:name
                                           identifier:identifier
                                               target:self
                                                  get:getter
                                               detail:[STORulesController class]];
    [spec setProperty:@(listType) forKey:kSTOSpecifierKeyListType];
    return spec;
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = @[
            [PSSpecifier sto_groupWithName:nil footer:STOLocalizedString(@"MASTER_FOOTER")],
            [PSSpecifier sto_switchWithName:@"启用短信拦截"
                                 identifier:@"enabled"
                                     target:self
                                        get:@selector(readEnabledValue:)
                                        set:@selector(setEnabledValue:specifier:)],

            [PSSpecifier sto_groupWithName:@"规则" footer:STOLocalizedString(@"RULES_FOOTER")],
            [self ruleLinkWithName:@"拦截关键词"
                        identifier:@"keywords"
                            getter:@selector(readKeywordsSummary:)
                          listType:STORuleListTypeKeywords],
            [self ruleLinkWithName:@"发件人 / 号段"
                        identifier:@"senderRules"
                            getter:@selector(readSendersSummary:)
                          listType:STORuleListTypeSenders],
            [self ruleLinkWithName:@"放行白名单"
                        identifier:@"allowKeywords"
                            getter:@selector(readAllowSummary:)
                          listType:STORuleListTypeAllow],
            ({
                PSSpecifier *class0Spec = [PSSpecifier preferenceSpecifierNamed:STOLocalizedString(@"CLASS0_TITLE")
                                                                         target:self
                                                                            set:@selector(setClass0ModeValue:specifier:)
                                                                            get:@selector(readClass0ModeValue:)
                                                                         detail:NSClassFromString(@"PSListItemsController")
                                                                           cell:PSLinkListCell
                                                                           edit:Nil];
                class0Spec.identifier = @"class0Mode";
                [class0Spec setValues:@[@(STOClass0FilterModeOff), @(STOClass0FilterModeMatchRules), @(STOClass0FilterModeBlockAll)]
                               titles:@[
                                   STOLocalizedString(@"CLASS0_MODE_OFF"),
                                   STOLocalizedString(@"CLASS0_MODE_RULES"),
                                   STOLocalizedString(@"CLASS0_MODE_ALL"),
                               ]];
                class0Spec;
            }),

            [PSSpecifier sto_groupWithName:@"记录与诊断" footer:@"发送模拟短信以验证拦截与记录。"],
            [PSSpecifier sto_linkWithName:@"拦截记录"
                               identifier:@"logs"
                                   target:self
                                      get:@selector(readLogsSummary:)
                                   detail:[STOLogsController class]],
            [PSSpecifier sto_buttonWithName:@"模拟拦截测试"
                                 identifier:@"selfTest"
                                     target:self
                                     action:@selector(runSelfTest:)],

            [PSSpecifier sto_groupWithName:nil footer:nil],
            ({
                PSSpecifier *aboutSpec = [PSSpecifier preferenceSpecifierNamed:STOLocalizedString(@"ABOUT_TITLE")
                                                                        target:self
                                                                           set:NULL
                                                                           get:@selector(readAboutVersion:)
                                                                        detail:Nil
                                                                          cell:PSLinkCell
                                                                          edit:Nil];
                aboutSpec.identifier = @"about";
                aboutSpec.buttonAction = @selector(showAbout:);
                aboutSpec;
            }),
        ];
    }
    return _specifiers;
}

#pragma mark - Specifier Accessors

- (id)readEnabledValue:(PSSpecifier *)specifier {
    return @([STOConfig shared].isEnabled);
}

- (void)setEnabledValue:(id)value specifier:(PSSpecifier *)specifier {
    [[STOConfig shared] setEnabled:[value boolValue]];
}

- (id)readClass0ModeValue:(PSSpecifier *)specifier {
    return @([STOConfig shared].class0Mode);
}

- (void)setClass0ModeValue:(id)value specifier:(PSSpecifier *)specifier {
    [[STOConfig shared] setClass0Mode:[value integerValue]];
}

- (id)readKeywordsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 个", (unsigned long)[STOConfig shared].keywords.count];
}

- (id)readSendersSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 个", (unsigned long)[STOConfig shared].senderRules.count];
}

- (id)readAllowSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 个", (unsigned long)[STOConfig shared].allowKeywords.count];
}

- (id)readLogsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 条", (unsigned long)[[STOConfig shared] logCount]];
}

- (NSString *)currentVersion {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    return bundle.infoDictionary[@"CFBundleShortVersionString"] ?: kSMSFilterVersion;
}

- (id)readAboutVersion:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"v%@", [self currentVersion]];
}

#pragma mark - Actions

- (void)runSelfTest:(PSSpecifier *)specifier {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if (!config.isEnabled) {
        [self sto_showAlert:@"未启用拦截" message:@"请先开启拦截开关。"];
        return;
    }
    if (config.keywords.count == 0 && config.senderRules.count == 0) {
        [self sto_showAlert:@"暂无拦截规则" message:@"请先添加拦截关键词或发件人规则。"];
        return;
    }

    NSString *targetRule = [STOMatchEngine firstPlainRuleInRules:config.keywords]
                        ?: [STOMatchEngine firstPlainRuleInRules:config.senderRules];
    if (targetRule.length == 0) {
        [self sto_showAlert:@"无法自动模拟" message:@"当前仅配置了正则规则，请用实际短信验证。"];
        return;
    }
    if (_pendingTestRule) return;

    // Success is signalled by SpringBoard's logsChanged broadcast; silence means the hook didn't fire.
    _pendingTestRule = targetRule;
    [STOConfig postDarwinNotification:kSTOSelfTestNotification];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSelfTestTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_pendingTestRule) return;
        strongSelf->_pendingTestRule = nil;
        [strongSelf sto_showAlert:@"测试未命中" message:@"未新增记录，请检查白名单或注销后重试。"];
    });
}

- (void)handleLogsChanged {
    [self reloadSpecifiers];
    NSString *rule = _pendingTestRule;
    if (!rule) return;
    _pendingTestRule = nil;
    [self sto_showAlert:@"测试通过" message:[NSString stringWithFormat:@"已拦截「%@」并记录。", rule]];
}

- (void)showAbout:(PSSpecifier *)specifier {
    NSString *message = [NSString stringWithFormat:STOLocalizedString(@"ABOUT_MESSAGE_FORMAT"),
                         [self currentVersion],
                         kSMSFilterAuthor,
                         kSMSFilterLicense,
                         kSMSFilterGitHub];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:kSMSFilterName
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:STOLocalizedString(@"ABOUT_OPEN_GITHUB")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSURL *url = [NSURL URLWithString:kSMSFilterGitHub];
        if (url) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:STOLocalizedString(@"ABOUT_OK")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
