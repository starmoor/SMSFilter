#import "STORulesController.h"
#import "STOPrefsUI.h"
#import "../Common/STOConfig.h"

typedef NS_ENUM(NSInteger, STORulesSection) {
    STORulesSectionInput = 0,
    STORulesSectionList  = 1,
    STORulesSectionClear = 2,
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

@interface STOChipView : UIView
@property (nonatomic, readonly) UIButton *textButton;
@property (nonatomic, readonly) UIButton *deleteButton;
- (instancetype)initWithTitle:(NSString *)title
                        index:(NSUInteger)index
                         font:(UIFont *)font
                    tintColor:(UIColor *)tintColor
                  deleteImage:(UIImage *)deleteImage
                       target:(id)target
                   editAction:(SEL)editAction
                 deleteAction:(SEL)deleteAction;
@end

@implementation STOChipView

- (instancetype)initWithTitle:(NSString *)title
                        index:(NSUInteger)index
                         font:(UIFont *)font
                    tintColor:(UIColor *)tintColor
                  deleteImage:(UIImage *)deleteImage
                       target:(id)target
                   editAction:(SEL)editAction
                 deleteAction:(SEL)deleteAction {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.backgroundColor = [tintColor colorWithAlphaComponent:0.12];
        self.layer.cornerRadius = kChipHeight / 2.0;
        self.layer.masksToBounds = YES;

        _textButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _textButton.tag = (NSInteger)index;
        [_textButton setTitle:title forState:UIControlStateNormal];
        [_textButton setTitleColor:tintColor forState:UIControlStateNormal];
        _textButton.titleLabel.font = font;
        _textButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _textButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [_textButton addTarget:target action:editAction forControlEvents:UIControlEventTouchUpInside];

        _deleteButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _deleteButton.tag = (NSInteger)index;
        [_deleteButton setImage:deleteImage forState:UIControlStateNormal];
        _deleteButton.tintColor = [tintColor colorWithAlphaComponent:0.55];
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

@interface STOTagCloudView : UIView
@property (nonatomic, copy) NSArray<NSString *> *rules;
@property (nonatomic, strong) UIColor *plainTintColor;
@property (nonatomic, copy, nullable) void (^onEditRule)(NSUInteger index);
@property (nonatomic, copy, nullable) void (^onDeleteRule)(NSUInteger index);
+ (CGFloat)heightForRules:(NSArray<NSString *> *)rules width:(CGFloat)width;
@end

@implementation STOTagCloudView {
    NSMutableArray<STOChipView *> *_chipViews;
}

+ (UIFont *)chipFont {
    return [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
}

+ (CGFloat)widthForRule:(NSString *)rule maxWidth:(CGFloat)maxWidth {
    CGFloat textW = ceil([rule sizeWithAttributes:@{ NSFontAttributeName: [self chipFont] }].width);
    CGFloat total = kChipLeftPad + textW + 4.0 + kDeleteBtnWidth + kChipRightPad;
    return MIN(total, maxWidth);
}

+ (CGFloat)layoutRules:(NSArray<NSString *> *)rules
                 width:(CGFloat)width
               visitor:(void (^ _Nullable)(NSUInteger index, CGRect frame))visitor {
    if (rules.count == 0) return 52.0;

    CGFloat usableW = MAX(width - kTagPaddingX * 2.0, 100.0);
    CGFloat x = kTagPaddingX;
    CGFloat y = kTagPaddingY;

    for (NSUInteger i = 0; i < rules.count; i++) {
        CGFloat chipW = [self widthForRule:rules[i] maxWidth:usableW];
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

+ (CGFloat)heightForRules:(NSArray<NSString *> *)rules width:(CGFloat)width {
    return [self layoutRules:rules width:width visitor:nil];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _chipViews = [NSMutableArray array];
        _plainTintColor = [UIColor systemBlueColor];
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

- (void)setRules:(NSArray<NSString *> *)rules {
    _rules = [rules copy] ?: @[];
    [self rebuildChips];
}

- (void)rebuildChips {
    for (UIView *chip in _chipViews) {
        [chip removeFromSuperview];
    }
    [_chipViews removeAllObjects];

    UIFont *font = [STOTagCloudView chipFont];
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:12
                                                                                         weight:UIImageSymbolWeightSemibold];
    UIImage *xmarkImg = [UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:symCfg];
    UIColor *plainTint = _plainTintColor ?: [UIColor systemBlueColor];
    UIColor *regexTint = [UIColor systemPurpleColor];

    for (NSUInteger i = 0; i < _rules.count; i++) {
        NSString *rule = _rules[i];
        UIColor *tint = [STOConfig isRegexRule:rule] ? regexTint : plainTint;
        STOChipView *chip = [[STOChipView alloc] initWithTitle:rule
                                                         index:i
                                                          font:font
                                                     tintColor:tint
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
    [STOTagCloudView layoutRules:_rules
                           width:self.bounds.size.width
                         visitor:^(NSUInteger index, CGRect frame) {
        if (index < self->_chipViews.count) {
            self->_chipViews[index].frame = frame;
        }
    }];
}

- (void)handleEditTap:(UIButton *)sender {
    if (self.onEditRule) self.onEditRule((NSUInteger)sender.tag);
}

- (void)handleDeleteTap:(UIButton *)sender {
    if (self.onDeleteRule) self.onDeleteRule((NSUInteger)sender.tag);
}

@end

#pragma mark - Rules Controller

@implementation STORulesController {
    UITableView *_tableView;
    UITextField *_inputField;
    NSArray<NSString *> *_rules;
    STORuleListType _listType;
}

- (void)syncListTypeFromSpecifier {
    id val = [self.specifier propertyForKey:kSTOSpecifierKeyListType];
    if ([val respondsToSelector:@selector(integerValue)]) {
        _listType = (STORuleListType)[val integerValue];
    }
}

- (NSString *)pageTitle {
    switch (_listType) {
        case STORuleListTypeKeywords: return @"拦截关键词";
        case STORuleListTypeSenders:  return @"发件人 / 号段";
        case STORuleListTypeAllow:    return @"放行白名单";
    }
}

- (NSString *)inputPlaceholder {
    switch (_listType) {
        case STORuleListTypeKeywords: return @"关键词或 /正则/";
        case STORuleListTypeSenders:  return @"号段前缀或 /正则/，如 1069";
        case STORuleListTypeAllow:    return @"放行词或 /正则/，如 验证码";
    }
}

- (NSString *)batchPlaceholder {
    switch (_listType) {
        case STORuleListTypeKeywords: return @"退订, /回[TN]|拒收/, 促销";
        case STORuleListTypeSenders:  return @"1069, 1068, /^955\\d+/";
        case STORuleListTypeAllow:    return @"验证码, 取件码, 动态码";
    }
}

- (NSString *)listHeaderTitle {
    NSString *prefix = (_listType == STORuleListTypeAllow) ? @"已配置白名单" : @"已配置规则";
    return [NSString stringWithFormat:@"%@ (%lu)", prefix, (unsigned long)_rules.count];
}

- (NSString *)listFooterText {
    switch (_listType) {
        case STORuleListTypeKeywords: return @"匹配发件人与正文（忽略大小写）；/正则/ 启用正则。";
        case STORuleListTypeSenders:  return @"按前缀匹配发件人与号码；/正则/ 启用正则。";
        case STORuleListTypeAllow:    return @"命中后强制放行，优先于所有拦截规则。";
    }
}

- (NSString *)emptyPlaceholderText {
    switch (_listType) {
        case STORuleListTypeKeywords: return @"暂无拦截关键词";
        case STORuleListTypeSenders:  return @"暂无发件人规则";
        case STORuleListTypeAllow:    return @"暂无白名单";
    }
}

- (UIColor *)plainChipTintColor {
    return (_listType == STORuleListTypeAllow) ? [UIColor systemGreenColor] : [UIColor systemBlueColor];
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
    [self syncListTypeFromSpecifier];
    self.title = [self pageTitle];
    [self reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncListTypeFromSpecifier];
    self.title = [self pageTitle];
    [self reloadData];
}

- (void)reloadData {
    STOConfig *config = [STOConfig shared];
    [config reloadConfig];
    _rules = [config rulesForList:_listType];
    [_tableView reloadData];
}

#pragma mark - Actions

- (void)handleAddButtonTap {
    NSString *text = _inputField.text;
    if (text.length == 0) return;

    NSError *err = nil;
    BOOL added = [[STOConfig shared] addRule:text toList:_listType error:&err];
    if (err) {
        [self sto_showAlert:@"正则语法错误" message:err.localizedDescription];
        return;
    }

    _inputField.text = @"";
    [_inputField resignFirstResponder];
    [self reloadData];

    if (!added) {
        [self sto_showAlert:@"规则已存在" message:@"请勿重复添加。"];
    }
}

- (void)presentBatchAddAlert {
    [self sto_promptText:@"批量添加"
                 message:@"用逗号或换行分隔，自动去重。"
             initialText:nil
             placeholder:[self batchPlaceholder]
             actionTitle:@"添加"
                 handler:^(NSString *text) {
        NSInteger invalid = 0;
        NSInteger added = [[STOConfig shared] addRulesFromText:text toList:self->_listType invalidCount:&invalid];
        [self reloadData];
        if (added > 0 && invalid > 0) {
            [self sto_showAlert:@"已添加"
                        message:[NSString stringWithFormat:@"已新增 %ld 条，跳过 %ld 条无效正则。", (long)added, (long)invalid]];
        } else if (added > 0) {
            [self sto_showAlert:@"已添加"
                        message:[NSString stringWithFormat:@"已新增 %ld 条规则。", (long)added]];
        } else if (invalid > 0) {
            [self sto_showAlert:@"未添加"
                        message:[NSString stringWithFormat:@"%ld 条正则语法无效。", (long)invalid]];
        }
    }];
}

- (void)presentEditAlertForIndex:(NSUInteger)index {
    if (index >= _rules.count) return;
    [self sto_promptText:@"编辑规则"
                 message:nil
             initialText:_rules[index]
             placeholder:[self inputPlaceholder]
             actionTitle:@"保存"
                 handler:^(NSString *updated) {
        NSError *err = nil;
        [[STOConfig shared] replaceRuleAtIndex:index withRule:updated inList:self->_listType error:&err];
        if (err) {
            [self sto_showAlert:@"正则语法错误" message:err.localizedDescription];
            return;
        }
        [self reloadData];
    }];
}

- (void)confirmClearAll {
    NSString *title = [NSString stringWithFormat:@"清空全部%@？", [self pageTitle]];
    [self sto_confirmDestructive:title
                         message:@"清空后无法撤销。"
                     actionTitle:@"清空"
                         handler:^{
        [[STOConfig shared] clearRulesForList:self->_listType];
        [self reloadData];
    }];
}

#pragma mark - Cell Builders

- (UITableViewCell *)makeInputCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    UITextField *tf = [[UITextField alloc] init];
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    tf.placeholder = [self inputPlaceholder];
    tf.returnKeyType = UIReturnKeyDone;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.smartQuotesType = UITextSmartQuotesTypeNo;
    tf.smartDashesType = UITextSmartDashesTypeNo;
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

    STOTagCloudView *cloud = [[STOTagCloudView alloc] initWithFrame:cell.contentView.bounds];
    cloud.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cloud.plainTintColor = [self plainChipTintColor];
    cloud.rules = _rules;

    __weak typeof(self) weakSelf = self;
    cloud.onEditRule = ^(NSUInteger idx) {
        [weakSelf presentEditAlertForIndex:idx];
    };
    cloud.onDeleteRule = ^(NSUInteger idx) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [[STOConfig shared] removeRuleAtIndex:idx fromList:strongSelf->_listType];
        [strongSelf reloadData];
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
    return _rules.count > 0 ? 3 : 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == STORulesSectionInput ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case STORulesSectionInput:
            return @"添加规则";
        case STORulesSectionList:
            return [self listHeaderTitle];
        default:
            return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == STORulesSectionList) {
        return [self listFooterText];
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == STORulesSectionList && _rules.count > 0) {
        CGFloat insetW = tableView.bounds.size.width - tableView.layoutMargins.left - tableView.layoutMargins.right;
        if (insetW < 100.0) insetW = tableView.bounds.size.width - 32.0;
        return [STOTagCloudView heightForRules:_rules width:insetW];
    }
    return UITableViewAutomaticDimension;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    switch (indexPath.section) {
        case STORulesSectionInput: {
            if (indexPath.row == 0) return [self makeInputCell];
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ActionCell"]
                ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ActionCell"];
            cell.textLabel.text = @"批量添加";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            return cell;
        }
        case STORulesSectionList:
            return _rules.count > 0
                ? [self makeTagCloudCell]
                : [UITableViewCell sto_placeholderCellWithText:[self emptyPlaceholderText]];
        default:
            return [UITableViewCell sto_destructiveCellWithText:@"清空全部"];
    }
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == STORulesSectionInput && indexPath.row == 1) {
        [self presentBatchAddAlert];
    } else if (indexPath.section == STORulesSectionClear) {
        [self confirmClearAll];
    }
}

@end
