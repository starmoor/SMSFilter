#import "STORootListController.h"
#import "STOKeywordsController.h"
#import "STOLogsController.h"
#import "STOPrefsUI.h"
#import "../Common/STOConfig.h"

static NSTimeInterval const kSelfTestTimeout = 3.0;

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
    NSString *_pendingTestKeyword;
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

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = @[
            [PSSpecifier sto_groupWithName:nil footer:@"静默拦截命中通知，保留未读。"],
            [PSSpecifier sto_switchWithName:@"启用短信拦截"
                                 identifier:@"enabled"
                                     target:self
                                        get:@selector(readEnabledValue:)
                                        set:@selector(setEnabledValue:specifier:)],

            [PSSpecifier sto_groupWithName:@"规则与记录" footer:nil],
            [PSSpecifier sto_linkWithName:@"关键词管理"
                               identifier:@"keywords"
                                   target:self
                                      get:@selector(readKeywordsSummary:)
                                   detail:[STOKeywordsController class]],
            [PSSpecifier sto_linkWithName:@"拦截记录"
                               identifier:@"logs"
                                   target:self
                                      get:@selector(readLogsSummary:)
                                   detail:[STOLogsController class]],

            [PSSpecifier sto_groupWithName:@"诊断" footer:@"发送模拟短信以验证拦截与记录。"],
            [PSSpecifier sto_buttonWithName:@"模拟拦截测试"
                                 identifier:@"selfTest"
                                     target:self
                                     action:@selector(runSelfTest:)],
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

- (id)readKeywordsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 个", (unsigned long)[STOConfig shared].keywords.count];
}

- (id)readLogsSummary:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%lu 条", (unsigned long)[[STOConfig shared] logCount]];
}

#pragma mark - Actions

- (void)runSelfTest:(PSSpecifier *)specifier {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];

    if (!config.isEnabled) {
        [self sto_showAlert:@"未启用拦截" message:@"请先开启拦截开关。"];
        return;
    }
    NSString *keyword = config.keywords.firstObject;
    if (keyword.length == 0) {
        [self sto_showAlert:@"暂无关键词" message:@"请先添加关键词。"];
        return;
    }
    if (_pendingTestKeyword) return;

    // Success is signalled by SpringBoard's logsChanged broadcast; silence means the hook didn't fire.
    _pendingTestKeyword = keyword;
    [STOConfig postDarwinNotification:kSTOSelfTestNotification];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSelfTestTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_pendingTestKeyword) return;
        strongSelf->_pendingTestKeyword = nil;
        [strongSelf sto_showAlert:@"测试未命中" message:@"未新增记录，请注销后重试。"];
    });
}

- (void)handleLogsChanged {
    [self reloadSpecifiers];
    NSString *keyword = _pendingTestKeyword;
    if (!keyword) return;
    _pendingTestKeyword = nil;
    [self sto_showAlert:@"测试通过" message:[NSString stringWithFormat:@"已拦截「%@」并记录。", keyword]];
}

@end
