#import "LibraryViewController.h"

@interface LibraryViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>

@property (nonatomic, copy) EQLibraryPickHandler pickHandler;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<MPMediaItem *> *allItems;
@property (nonatomic, strong) NSArray<MPMediaItem *> *shownItems;
@property (nonatomic, copy) NSString *keyword;

@end

@implementation LibraryViewController

- (instancetype)initWithHandler:(EQLibraryPickHandler)handler {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _pickHandler = [handler copy];
        _keyword = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"系统音乐库";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                              style:UIBarButtonItemStylePlain
                                                             target:self
                                                             action:@selector(onClose)];
    self.navigationItem.leftBarButtonItem = cancel;

    self.searchBar = [[UISearchBar alloc] init];
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchBar.placeholder = @"搜歌名或歌手";
    self.searchBar.delegate = self;
    [self.view addSubview:self.searchBar];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = 56;
    [self.view addSubview:self.table];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:14];
    self.emptyLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.searchBar.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [self.table.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24]
    ]];

    [self loadLibrary];
}

- (void)onClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)loadLibrary {
    MPMediaQuery *query = [MPMediaQuery songsQuery];
    NSArray<MPMediaItem *> *items = query.items;
    NSArray<MPMediaItem *> *sorted =
        [items sortedArrayUsingComparator:^NSComparisonResult(MPMediaItem *a, MPMediaItem *b) {
            NSString *ta = [a valueForProperty:MPMediaItemPropertyTitle] ?: @"";
            NSString *tb = [b valueForProperty:MPMediaItemPropertyTitle] ?: @"";
            return [ta localizedStandardCompare:tb];
        }];
    self.allItems = sorted;
    [self applyFilter];
}

- (void)applyFilter {
    if (self.keyword.length == 0) {
        self.shownItems = self.allItems;
    } else {
        NSMutableArray *hits = [NSMutableArray array];
        for (MPMediaItem *item in self.allItems) {
            NSString *title = [item valueForProperty:MPMediaItemPropertyTitle] ?: @"";
            NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist] ?: @"";
            NSString *album = [item valueForProperty:MPMediaItemPropertyAlbumTitle] ?: @"";
            if ([title rangeOfString:self.keyword options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [artist rangeOfString:self.keyword options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [album rangeOfString:self.keyword options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [hits addObject:item];
            }
        }
        self.shownItems = hits;
    }
    [self.table reloadData];

    BOOL empty = self.shownItems.count == 0;
    self.emptyLabel.hidden = !empty;
    if (empty) {
        self.emptyLabel.text = self.allItems.count == 0
            ? @"音乐库里没有歌。\n\n想听自己的文件，回上一页用「导入音频」，或者在「文件」App 里长按音频 → 共享 → 音效播放器。"
            : @"没搜到，换个关键词试试。";
    }
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.keyword = searchText ?: @"";
    [self applyFilter];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.shownItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"song";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.textLabel.font = [UIFont systemFontOfSize:16];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }
    MPMediaItem *item = self.shownItems[indexPath.row];
    NSString *title = [item valueForProperty:MPMediaItemPropertyTitle] ?: @"(无标题)";
    NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist] ?: @"未知歌手";
    NSString *album = [item valueForProperty:MPMediaItemPropertyAlbumTitle] ?: @"";
    cell.textLabel.text = title;
    cell.detailTextLabel.text = album.length ? [NSString stringWithFormat:@"%@ · %@", artist, album] : artist;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.shownItems.count) { return; }
    MPMediaItem *item = self.shownItems[indexPath.row];
    EQLibraryPickHandler handler = self.pickHandler;
    [self dismissViewControllerAnimated:YES completion:^{
        if (handler) { handler(item); }
    }];
}

@end
