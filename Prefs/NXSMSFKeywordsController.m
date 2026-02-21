#import "NXSMSFKeywordsController.h"
#import "NXSMSFPrefsUI.h"
#import "../Common/NXSMSFConfig.h"

typedef NS_ENUM(NSInteger, NXKeywordsSection) {
    NXKeywordsSectionInput = 0,
    NXKeywordsSectionList  = 1,
    NXKeywordsSectionClear = 2,
};

#pragma mark - Chip View

static CGFloat const kTagPaddingX    = 12.0;
static CGFloat const kTagPaddingY    = 12.0;
static CGFloat const kTagSpacingX    = 8.0;
static CGFloat const kTagSpacingY    = 8.0;
static CGFloat const kChipHeight     = 32.0;
static CGFloat const kChipLeftPad    = 11.0;
static CGFloat const kChipRightPad   = 6.0;
static CGFloat const kDeleteBtnWidth = 22.0;

@interface NXSMSFChipView : UIView
@property (nonatomic, readonly) UIButton *textButton;
@property (nonatomic, readonly) UIButton *deleteButton;
- (instancetype)initWithTitle:(NSString *)title
                        index:(NSUInteger)index
                         font:(UIFont *)font
                  deleteImage:(UIImage *)deleteImage
                       target:(id)target
                   editAction:(SEL)editAction
                 deleteAction:(SEL)deleteAction;
@end

@implementation NXSMSFChipView

- (instancetype)initWithTitle:(NSString *)title
                        index:(NSUInteger)index
                         font:(UIFont *)font
                  deleteImage:(UIImage *)deleteImage
                       target:(id)target
                   editAction:(SEL)editAction
                 deleteAction:(SEL)deleteAction {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.12];
        self.layer.cornerRadius = kChipHeight / 2.0;
        self.layer.masksToBounds = YES;

        _textButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _textButton.tag = (NSInteger)index;
        [_textButton setTitle:title forState:UIControlStateNormal];
        [_textButton setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
        _textButton.titleLabel.font = font;
        _textButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _textButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [_textButton addTarget:target action:editAction forControlEvents:UIControlEventTouchUpInside];

        _deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _deleteButton.tag = (NSInteger)index;
        [_deleteButton setImage:deleteImage forState:UIControlStateNormal];
        _deleteButton.tintColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.55];
        [_deleteButton addTarget:target action:deleteAction forControlEvents:UIControlEventTouchUpInside];

        [self addSubview:_textButton];
        [self addSubview:_deleteButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat delX  = width - kChipRightPad - kDeleteBtnWidth;
    _textButton.frame   = CGRectMake(kChipLeftPad, 0, MAX(delX - kChipLeftPad - 2.0, 10.0), kChipHeight);
    _deleteButton.frame = CGRectMake(delX, 0, kDeleteBtnWidth, kChipHeight);
}

@end

#pragma mark - Tag Cloud View

@interface NXSMSFTagCloudView : UIView
@property (nonatomic, copy) NSArray<NSString *> *keywords;
@property (nonatomic, copy, nullable) void (^onEditKeyword)(NSUInteger index);
@property (nonatomic, copy, nullable) void (^onDeleteKeyword)(NSUInteger index);
+ (CGFloat)heightForKeywords:(NSArray<NSString *> *)keywords width:(CGFloat)width;
@end

@implementation NXSMSFTagCloudView {
    NSMutableArray<NXSMSFChipView *> *_chipViews;
}

+ (UIFont *)chipFont {
    return [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
}

+ (CGFloat)widthForKeyword:(NSString *)keyword maxWidth:(CGFloat)maxWidth {
    CGFloat textW = ceil([keyword sizeWithAttributes:@{ NSFontAttributeName: [self chipFont] }].width);
    CGFloat total = kChipLeftPad + textW + 4.0 + kDeleteBtnWidth + kChipRightPad;
    return MIN(total, maxWidth);
}

+ (CGFloat)layoutKeywords:(NSArray<NSString *> *)keywords
                    width:(CGFloat)width
                  visitor:(void (^ _Nullable)(NSUInteger index, CGRect frame))visitor {
    if (keywords.count == 0) return 52.0;

    CGFloat usableW = MAX(width - kTagPaddingX * 2.0, 100.0);
    CGFloat x = kTagPaddingX;
    CGFloat y = kTagPaddingY;

    for (NSUInteger i = 0; i < keywords.count; i++) {
        CGFloat chipW = [self widthForKeyword:keywords[i] maxWidth:usableW];
        if (x > kTagPaddingX && (x - kTagPaddingX) + chipW > usableW) {
            x = kTagPaddingX;
            y += kChipHeight + kTagSpacingY;
        }
        if (visitor) {
            visitor(i, CGRectMake(x, y, chipW, kChipHeight));
        }
        x += chipW + kTagSpacingX;
    }
    return y + kChipHeight + kTagPaddingY;
}

+ (CGFloat)heightForKeywords:(NSArray<NSString *> *)keywords width:(CGFloat)width {
    return [self layoutKeywords:keywords width:width visitor:nil];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _chipViews = [NSMutableArray array];
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

- (void)setKeywords:(NSArray<NSString *> *)keywords {
    _keywords = [keywords copy] ?: @[];
    [self rebuildChips];
}

- (void)rebuildChips {
    for (UIView *chip in _chipViews) {
        [chip removeFromSuperview];
    }
    [_chipViews removeAllObjects];

    UIFont *font = [NXSMSFTagCloudView chipFont];
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:12
                                                                                         weight:UIImageSymbolWeightSemibold];
    UIImage *xmarkImg = [UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:symCfg];

    for (NSUInteger i = 0; i < _keywords.count; i++) {
        NXSMSFChipView *chip = [[NXSMSFChipView alloc] initWithTitle:_keywords[i]
                                                               index:i
                                                                font:font
                                                         deleteImage:xmarkImg
                                                              target:self
                                                          editAction:@selector(handleEditTap:)
                                                        deleteAction:@selector(handleDeleteTap:)];
        [self addSubview:chip];
        [_chipViews addObject:chip];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [NXSMSFTagCloudView layoutKeywords:_keywords
                                 width:self.bounds.size.width
                               visitor:^(NSUInteger index, CGRect frame) {
        if (index < self->_chipViews.count) {
            self->_chipViews[index].frame = frame;
        }
    }];
}

- (void)handleEditTap:(UIButton *)sender {
    if (self.onEditKeyword) self.onEditKeyword((NSUInteger)sender.tag);
}

- (void)handleDeleteTap:(UIButton *)sender {
    if (self.onDeleteKeyword) self.onDeleteKeyword((NSUInteger)sender.tag);
}

@end

#pragma mark - Keywords Controller

@implementation NXSMSFKeywordsController {
    UITableView *_tableView;
    UITextField *_inputField;
    NSArray<NSString *> *_keywords;
}

- (void)loadView {
    UIView *root = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    root.backgroundColor = [UIColor systemGroupedBackgroundColor];

    _tableView = [[UITableView alloc] initWithFrame:root.bounds style:UITableViewStyleInsetGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [root addSubview:_tableView];

    self.view = root;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"关键词管理";
    [self reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadData];
}

- (void)reloadData {
    NXSMSFConfig *config = [NXSMSFConfig shared];
    [config reloadConfig];
    _keywords = config.keywords;
    [_tableView reloadData];
}

#pragma mark - Actions

- (void)handleAddButtonTap {
    NSString *text = _inputField.text;
    if (text.length == 0) return;

    BOOL added = [[NXSMSFConfig shared] addKeyword:text];
    _inputField.text = @"";
    [_inputField resignFirstResponder];
    [self reloadData];

    if (!added) {
        [self nxsmsf_showAlert:@"关键词已存在" message:@"请勿重复添加。"];
    }
}

- (void)presentBatchAddAlert {
    [self nxsmsf_promptText:@"批量添加"
                    message:@"用逗号或换行分隔，自动去重。"
                initialText:nil
                placeholder:@"退订, 促销, 1069"
                actionTitle:@"添加"
                    handler:^(NSString *text) {
        NSInteger added = [[NXSMSFConfig shared] addKeywordsFromText:text];
        [self reloadData];
        if (added > 0) {
            [self nxsmsf_showAlert:@"已添加"
                           message:[NSString stringWithFormat:@"已新增 %ld 个关键词。", (long)added]];
        }
    }];
}

- (void)presentEditAlertForIndex:(NSUInteger)index {
    if (index >= _keywords.count) return;
    [self nxsmsf_promptText:@"编辑关键词"
                    message:nil
                initialText:_keywords[index]
                placeholder:nil
                actionTitle:@"保存"
                    handler:^(NSString *updated) {
        [[NXSMSFConfig shared] replaceKeywordAtIndex:index withKeyword:updated];
        [self reloadData];
    }];
}

- (void)confirmClearAll {
    [self nxsmsf_confirmDestructive:@"清空全部关键词？"
                            message:@"清空后将停止拦截，无法撤销。"
                        actionTitle:@"清空"
                            handler:^{
        [[NXSMSFConfig shared] clearAllKeywords];
        [self reloadData];
    }];
}

#pragma mark - Cell Builders

- (UITableViewCell *)makeInputCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.placeholder = @"输入关键词";
    tf.returnKeyType = UIReturnKeyDone;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.delegate = self;
    _inputField = tf;

    UIButton *addBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    addBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [addBtn setTitle:@"添加" forState:UIControlStateNormal];
    addBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [addBtn addTarget:self action:@selector(handleAddButtonTap) forControlEvents:UIControlEventTouchUpInside];
    [addBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    [cell.contentView addSubview:tf];
    [cell.contentView addSubview:addBtn];

    [NSLayoutConstraint activateConstraints:@[
        [tf.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
        [tf.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:6],
        [tf.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-6],
        [tf.heightAnchor constraintGreaterThanOrEqualToConstant:34],

        [addBtn.leadingAnchor constraintEqualToAnchor:tf.trailingAnchor constant:8],
        [addBtn.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
        [addBtn.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
        [addBtn.widthAnchor constraintGreaterThanOrEqualToConstant:44],
    ]];
    return cell;
}

- (UITableViewCell *)makeTagCloudCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    NXSMSFTagCloudView *cloud = [[NXSMSFTagCloudView alloc] initWithFrame:cell.contentView.bounds];
    cloud.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cloud.keywords = _keywords;

    __weak typeof(self) weakSelf = self;
    cloud.onEditKeyword = ^(NSUInteger idx) {
        [weakSelf presentEditAlertForIndex:idx];
    };
    cloud.onDeleteKeyword = ^(NSUInteger idx) {
        [[NXSMSFConfig shared] removeKeywordAtIndex:idx];
        [weakSelf reloadData];
    };

    [cell.contentView addSubview:cloud];
    return cell;
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self handleAddButtonTap];
    return YES;
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return _keywords.count > 0 ? 3 : 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == NXKeywordsSectionInput ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case NXKeywordsSectionInput:
            return @"添加关键词";
        case NXKeywordsSectionList:
            return [NSString stringWithFormat:@"已配置关键词 (%lu)", (unsigned long)_keywords.count];
        default:
            return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == NXKeywordsSectionList) {
        return @"匹配发件人与正文（忽略大小写）；点击编辑，点 × 删除。";
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == NXKeywordsSectionList && _keywords.count > 0) {
        CGFloat insetW = tableView.bounds.size.width - tableView.layoutMargins.left - tableView.layoutMargins.right;
        if (insetW < 100.0) insetW = tableView.bounds.size.width - 32.0;
        return [NXSMSFTagCloudView heightForKeywords:_keywords width:insetW];
    }
    return UITableViewAutomaticDimension;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    switch (indexPath.section) {
        case NXKeywordsSectionInput: {
            if (indexPath.row == 0) return [self makeInputCell];
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ActionCell"]
                ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ActionCell"];
            cell.textLabel.text = @"批量添加";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            return cell;
        }
        case NXKeywordsSectionList:
            return _keywords.count > 0
                ? [self makeTagCloudCell]
                : [UITableViewCell nxsmsf_placeholderCellWithText:@"暂无关键词"];
        default:
            return [UITableViewCell nxsmsf_destructiveCellWithText:@"清空全部关键词"];
    }
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == NXKeywordsSectionInput && indexPath.row == 1) {
        [self presentBatchAddAlert];
    } else if (indexPath.section == NXKeywordsSectionClear) {
        [self confirmClearAll];
    }
}

@end
