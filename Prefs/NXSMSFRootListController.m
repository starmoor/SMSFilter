#import "NXSMSFRootListController.h"
#import "NXSMSFKeywordsController.h"
#import "NXSMSFLogsController.h"
#import "NXSMSFPrefsUI.h"
#import "../Common/NXSMSFConfig.h"

static void NXSMSFRootLogsChangedCB(CFNotificationCenterRef center,
                                    void *observer,
                                    CFStringRef name,
                                    const void *object,
                                    CFDictionaryRef userInfo) {
    NXSMSFRootListController *ctrl = (__bridge NXSMSFRootListController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        [ctrl reloadSpecifiers];
    });
}

@implementation NXSMSFRootListController

- (instancetype)init {
    self = [super init];
    if (self) {
        [NXSMSFConfig addDarwinObserver:(__bridge const void *)self
                                   name:kNXSMSFLogsChangedNotification
                               callback:NXSMSFRootLogsChangedCB
                               coalesce:YES];
    }
    return self;
}

- (void)dealloc {
    [NXSMSFConfig removeDarwinObserver:(__bridge const void *)self
                                  name:kNXSMSFLogsChangedNotification];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"短信拦截";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[NXSMSFConfig shared] reloadConfig];
    [self reloadSpecifiers];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = @[
            [PSSpecifier nxsmsf_groupWithName:nil footer:@"静默拦截命中通知，保留未读。"],
            [PSSpecifier nxsmsf_switchWithName:@"启用短信拦截"
                                    identifier:@"enabled"
                                        target:self
                                           get:@selector(readEnabledValue:)
                                           set:@selector(setEnabledValue:specifier:)],

            [PSSpecifier nxsmsf_groupWithName:@"规则与记录" footer:nil],
            [PSSpecifier nxsmsf_linkWithName:@"关键词管理"
                                  identifier:@"keywords"
                                      target:self
                                         get:@selector(readKeywordsSummary:)
                                      detail:[NXSMSFKeywordsController class]],
            [PSSpecifier nxsmsf_linkWithName:@"拦截记录"
                                  identifier:@"logs"
                                      target:self
                                         get:@selector(readLogsSummary:)
                                      detail:[NXSMSFLogsController class]],

            [PSSpecifier nxsmsf_groupWithName:@"诊断" footer:@"发送模拟短信以验证拦截与记录。"],
            [PSSpecifier nxsmsf_buttonWithName:@"模拟拦截测试"
                                    identifier:@"selfTest"
                                        target:self
                                        action:@selector(runSelfTest:)],
        ];
    }
    return _specifiers;
}

#pragma mark - Specifier Accessors

- (id)readEnabledValue:(PSSpecifier *)specifier {
    return @([NXSMSFConfig shared].isEnabled);
}

- (void)setEnabledValue:(id)value specifier:(PSSpecifier *)specifier {
    [[NXSMSFConfig shared] setEnabled:[value boolValue]];
}

- (id)readKeywordsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 个", (unsigned long)[NXSMSFConfig shared].keywords.count];
}

- (id)readLogsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 条", (unsigned long)[[NXSMSFConfig shared] logCount]];
}

#pragma mark - Actions

- (void)runSelfTest:(PSSpecifier *)specifier {
    NXSMSFConfig *config = [NXSMSFConfig shared];
    [config reloadConfig];

    if (!config.isEnabled) {
        [self nxsmsf_showAlert:@"未启用拦截" message:@"请先开启拦截开关。"];
        return;
    }
    NSString *firstKeyword = config.keywords.firstObject;
    if (firstKeyword.length == 0) {
        [self nxsmsf_showAlert:@"暂无关键词" message:@"请先添加关键词。"];
        return;
    }

    NSUInteger beforeCount = [config logCount];
    [NXSMSFConfig postDarwinNotification:kNXSMSFSelfTestNotification];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;

        [strongSelf reloadSpecifiers];
        if ([[NXSMSFConfig shared] logCount] > beforeCount) {
            [strongSelf nxsmsf_showAlert:@"测试通过"
                                 message:[NSString stringWithFormat:@"已拦截「%@」并记录。", firstKeyword]];
        } else {
            [strongSelf nxsmsf_showAlert:@"测试未命中"
                                 message:@"未新增记录，请注销后重试。"];
        }
    });
}

@end
