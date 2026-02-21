#import "NXSMSFLogsController.h"
#import "NXSMSFPrefsUI.h"
#import "../Common/NXSMSFConfig.h"

typedef NS_ENUM(NSInteger, NXLogsSection) {
    NXLogsSectionEntries = 0,
    NXLogsSectionClear   = 1,
};

static NSString *const kLogCellID = @"NXSMSFLogCell";

#pragma mark - Log Cell

static UILabel *NXMakeLabel(CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    return label;
}

@interface NXSMSFLogCell : UITableViewCell
- (void)configureWithEntry:(NXSMSFLogEntry *)entry timeString:(NSString *)timeString;
@end

@implementation NXSMSFLogCell {
    UILabel *_senderLabel;
    UILabel *_timeLabel;
    UILabel *_bodyLabel;
    UILabel *_badgeLabel;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        _senderLabel = NXMakeLabel(15, UIFontWeightSemibold, [UIColor labelColor]);
        _senderLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _timeLabel = NXMakeLabel(12, UIFontWeightRegular, [UIColor secondaryLabelColor]);
        [_timeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_timeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        _bodyLabel = NXMakeLabel(14, UIFontWeightRegular, [UIColor secondaryLabelColor]);
        _bodyLabel.numberOfLines = 3;

        UIView *badge = [[UIView alloc] init];
        badge.translatesAutoresizingMaskIntoConstraints = NO;
        badge.backgroundColor = [[UIColor systemOrangeColor] colorWithAlphaComponent:0.15];
        badge.layer.cornerRadius = 6;
        badge.layer.masksToBounds = YES;

        _badgeLabel = NXMakeLabel(12, UIFontWeightMedium, [UIColor systemOrangeColor]);
        [badge addSubview:_badgeLabel];

        [self.contentView addSubview:_senderLabel];
        [self.contentView addSubview:_timeLabel];
        [self.contentView addSubview:_bodyLabel];
        [self.contentView addSubview:badge];

        static CGFloat const kPadH = 16.0;
        static CGFloat const kPadV = 10.0;

        [NSLayoutConstraint activateConstraints:@[
            [_senderLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:kPadV],
            [_senderLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:kPadH],
            [_senderLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_timeLabel.leadingAnchor constant:-8],

            [_timeLabel.centerYAnchor constraintEqualToAnchor:_senderLabel.centerYAnchor],
            [_timeLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-kPadH],

            [_bodyLabel.topAnchor constraintEqualToAnchor:_senderLabel.bottomAnchor constant:5],
            [_bodyLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:kPadH],
            [_bodyLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-kPadH],

            [badge.topAnchor constraintEqualToAnchor:_bodyLabel.bottomAnchor constant:8],
            [badge.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:kPadH],
            [badge.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-kPadH],
            [badge.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-kPadV],

            [_badgeLabel.topAnchor constraintEqualToAnchor:badge.topAnchor constant:3],
            [_badgeLabel.bottomAnchor constraintEqualToAnchor:badge.bottomAnchor constant:-3],
            [_badgeLabel.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor constant:8],
            [_badgeLabel.trailingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:-8],
        ]];
    }
    return self;
}

- (void)configureWithEntry:(NXSMSFLogEntry *)entry timeString:(NSString *)timeString {
    _senderLabel.text = entry.sender.length > 0 ? entry.sender : kNXSMSFUnknownSender;
    _timeLabel.text   = timeString;
    _bodyLabel.text   = entry.body.length > 0 ? entry.body : @"(无正文内容)";
    _badgeLabel.text  = [NSString stringWithFormat:@"命中：%@", entry.matchedKeyword ?: @""];
}

@end

#pragma mark - Logs Controller

@interface NXSMSFLogsController ()
- (void)reloadData;
@end

static void NXSMSFLogsPageChangedCB(CFNotificationCenterRef center,
                                    void *observer,
                                    CFStringRef name,
                                    const void *object,
                                    CFDictionaryRef userInfo) {
    NXSMSFLogsController *ctrl = (__bridge NXSMSFLogsController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        [ctrl reloadData];
    });
}

@implementation NXSMSFLogsController {
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    NSArray<NXSMSFLogEntry *> *_logs;
}

+ (NSString *)formattedTime:(NSTimeInterval)ts full:(BOOL)full {
    if (ts <= 0) return @"";

    static NSDateFormatter *todayFmt, *shortFmt, *fullFmt;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        todayFmt = [[NSDateFormatter alloc] init];
        todayFmt.dateFormat = @"'今天' HH:mm";
        shortFmt = [[NSDateFormatter alloc] init];
        shortFmt.dateFormat = @"MM-dd HH:mm";
        fullFmt  = [[NSDateFormatter alloc] init];
        fullFmt.dateFormat  = @"yyyy-MM-dd HH:mm:ss";
    });

    NSDate *date = [NSDate dateWithTimeIntervalSince1970:ts];
    if (full) return [fullFmt stringFromDate:date];
    NSDateFormatter *fmt = [[NSCalendar currentCalendar] isDateInToday:date] ? todayFmt : shortFmt;
    return [fmt stringFromDate:date];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [NXSMSFConfig addDarwinObserver:(__bridge const void *)self
                                   name:kNXSMSFLogsChangedNotification
                               callback:NXSMSFLogsPageChangedCB
                               coalesce:YES];
    }
    return self;
}

- (void)dealloc {
    [NXSMSFConfig removeDarwinObserver:(__bridge const void *)self
                                  name:kNXSMSFLogsChangedNotification];
}

- (void)loadView {
    UIView *root = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    root.backgroundColor = [UIColor systemGroupedBackgroundColor];

    _tableView = [[UITableView alloc] initWithFrame:root.bounds style:UITableViewStyleInsetGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = UITableViewAutomaticDimension;
    _tableView.estimatedRowHeight = 96;
    [_tableView registerClass:[NXSMSFLogCell class] forCellReuseIdentifier:kLogCellID];

    _refreshControl = [[UIRefreshControl alloc] init];
    [_refreshControl addTarget:self action:@selector(handlePullRefresh) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = _refreshControl;

    [root addSubview:_tableView];
    self.view = root;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"拦截记录";
    [self reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadData];
}

- (void)handlePullRefresh {
    [self reloadData];
    [_refreshControl endRefreshing];
}

- (void)reloadData {
    _logs = [[NXSMSFConfig shared] loadLogs];
    [_tableView reloadData];
}

#pragma mark - Actions

- (void)showDetailForEntry:(NXSMSFLogEntry *)entry {
    NSString *fullTime = [NXSMSFLogsController formattedTime:entry.timestamp full:YES];
    NSString *body = entry.body.length > 0 ? entry.body : @"(无正文内容)";
    NSString *msg = [NSString stringWithFormat:@"时间：%@\n命中关键词：%@\n\n%@",
                     fullTime, entry.matchedKeyword ?: @"", body];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:entry.sender ?: kNXSMSFUnknownSender
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"复制正文" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [UIPasteboard generalPasteboard].string = entry.body ?: @"";
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmClearLogs {
    [self nxsmsf_confirmDestructive:@"清空全部记录？"
                            message:@"仅清除记录，不影响原短信。"
                        actionTitle:@"清空"
                            handler:^{
        [[NXSMSFConfig shared] clearLogs];
        [self reloadData];
    }];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return _logs.count > 0 ? 2 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == NXLogsSectionEntries ? MAX((NSInteger)_logs.count, 1) : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == NXLogsSectionEntries) {
        return [NSString stringWithFormat:@"已拦截通知 (%lu)", (unsigned long)_logs.count];
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == NXLogsSectionEntries && _logs.count > 0) {
        return @"点击查看全文，左滑删除，最多保留 200 条。";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == NXLogsSectionClear) {
        return [UITableViewCell nxsmsf_destructiveCellWithText:@"清空全部记录"];
    }
    if (_logs.count == 0) {
        return [UITableViewCell nxsmsf_placeholderCellWithText:@"暂无拦截记录"];
    }

    NXSMSFLogCell *cell = [tableView dequeueReusableCellWithIdentifier:kLogCellID forIndexPath:indexPath];
    NXSMSFLogEntry *entry = _logs[indexPath.row];
    [cell configureWithEntry:entry timeString:[NXSMSFLogsController formattedTime:entry.timestamp full:NO]];
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == NXLogsSectionEntries && _logs.count > 0) {
        [self showDetailForEntry:_logs[indexPath.row]];
    } else if (indexPath.section == NXLogsSectionClear) {
        [self confirmClearLogs];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == NXLogsSectionEntries && _logs.count > 0;
}

- (void)tableView:(UITableView *)tableView
commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete && indexPath.section == NXLogsSectionEntries) {
        [[NXSMSFConfig shared] deleteLogAtIndex:(NSUInteger)indexPath.row];
        [self reloadData];
    }
}

@end
