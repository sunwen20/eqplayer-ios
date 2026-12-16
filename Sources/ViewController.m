#import "ViewController.h"
#import "LibraryViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const double kFreqs[10] = {62.0, 115.0, 250.0, 450.0, 630.0, 1250.0, 2700.0, 5300.0, 7500.0, 13000.0};
static NSString *const kFreqNames[10] = {@"62", @"115", @"250", @"450", @"630", @"1.2k", @"2.7k", @"5.3k", @"7.5k", @"13k"};

static NSString *const kPresetNames[5] = {@"平直", @"人声", @"低音", @"摇滚", @"流行"};
static const double kPresetGains[5][10] = {
    {0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
    {-3, -2, -1, 1, 2, 3, 3, 1, 0, -1},
    {6, 5, 3, 1, 0, -1, -1, 0, 0, 0},
    {4, 3, 1, -1, -1, 0, 2, 3, 3, 2},
    {2, 1, 0, 1, 2, 2, 1, 1, 2, 1}
};

@interface ViewController () <UIDocumentPickerDelegate>

@property (nonatomic, strong) AVAudioEngine *engine;
@property (nonatomic, strong) AVAudioPlayerNode *player;
@property (nonatomic, strong) AVAudioUnitEQ *eq;
@property (nonatomic, strong) AVAudioFile *audioFile;

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *fileLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIButton *importButton;
@property (nonatomic, strong) UIButton *libraryButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *resetButton;
@property (nonatomic, strong) UISlider *gainSlider;
@property (nonatomic, strong) UILabel *gainValueLabel;
@property (nonatomic, strong) NSMutableArray<UISlider *> *bandSliders;
@property (nonatomic, strong) NSMutableArray<UILabel *> *bandValueLabels;
@property (nonatomic, strong) NSMutableArray<UIButton *> *presetButtons;

@property (nonatomic, copy) NSString *pendingTitle;
@property (nonatomic, copy) NSString *currentTitle;
@property (nonatomic, copy) NSString *currentArtist;
@property (nonatomic, assign) NSTimeInterval currentDuration;
@property (nonatomic, assign) NSTimeInterval elapsedBeforeResume;
@property (nonatomic, strong) NSDate *playStartedAt;
@property (nonatomic, strong) NSTimer *progressTimer;

@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL loopPlayback;

@end

@implementation ViewController

#pragma mark - 生命周期

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.bandSliders = [NSMutableArray array];
    self.bandValueLabels = [NSMutableArray array];
    self.presetButtons = [NSMutableArray array];
    self.loopPlayback = YES;
    self.currentTitle = @"音效播放器";
    self.currentDuration = 0;
    [self setupAudioSession];
    [self setupEngine];
    [self buildUI];
    [self setupRemoteCommands];
    [self updateNowPlayingInfo];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onOpenFileNotification:)
                                                 name:@"EQOpenFile"
                                               object:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
    [self becomeFirstResponder];
}

- (void)dealloc {
    [self stopProgressTimer];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 音频

- (void)setupAudioSession {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *err = nil;
    [session setCategory:AVAudioSessionCategoryPlayback error:&err];
    if (err) { NSLog(@"[EqPlayer] setCategory: %@", err); }
    [session setActive:YES error:&err];
    if (err) { NSLog(@"[EqPlayer] setActive: %@", err); }
}

- (void)setupEngine {
    self.engine = [[AVAudioEngine alloc] init];
    self.player = [[AVAudioPlayerNode alloc] init];
    self.eq = [[AVAudioUnitEQ alloc] initWithNumberOfBands:10];

    for (NSUInteger i = 0; i < self.eq.bands.count; i++) {
        AVAudioUnitEQFilterParameters *p = self.eq.bands[i];
        p.filterType = AVAudioUnitEQFilterTypeParametric;
        p.frequency = (float)kFreqs[i];
        p.bandwidth = 1.0f;
        p.gain = 0.0f;
        p.bypass = NO;
    }
    self.eq.globalGain = 0.0f;

    [self.engine attachNode:self.player];
    [self.engine attachNode:self.eq];
}

- (void)loadFileAtURL:(NSURL *)url {
    [self loadFileAtURL:url displayName:nil artist:nil];
}

- (void)loadFileAtURL:(NSURL *)url displayName:(NSString *)name {
    [self loadFileAtURL:url displayName:name artist:nil];
}

- (void)loadFileAtURL:(NSURL *)url displayName:(NSString *)name artist:(NSString *)artist {
    NSError *err = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:&err];
    if (!file) {
        [self showMessage:@"这个文件读不了，换一个 wav / mp3 / m4a 试试"];
        NSLog(@"[EqPlayer] open file: %@", err);
        return;
    }

    BOOL wasPlaying = self.isPlaying;
    [self.player stop];
    self.isPlaying = NO;
    [self stopProgressTimer];
    self.elapsedBeforeResume = 0;
    self.playStartedAt = nil;
    [self updatePlayButton];

    if (self.engine.isRunning) { [self.engine stop]; }
    [self.engine disconnectNodeOutput:self.player];
    [self.engine disconnectNodeOutput:self.eq];

    self.audioFile = file;
    AVAudioFormat *format = file.processingFormat;
    [self.engine connect:self.player to:self.eq format:format];
    [self.engine connect:self.eq to:self.engine.mainMixerNode format:format];

    double rate = format.sampleRate > 0 ? format.sampleRate : 44100.0;
    self.currentDuration = (NSTimeInterval)file.length / rate;
    NSString *shown = (name.length > 0) ? name : url.lastPathComponent;
    self.currentTitle = (name.length > 0) ? name : url.lastPathComponent.stringByDeletingPathExtension;
    self.currentArtist = artist;

    [self scheduleCurrentFile];

    NSError *startErr = nil;
    if (![self.engine startAndReturnError:&startErr]) {
        [self showMessage:[NSString stringWithFormat:@"启动引擎失败：%@", startErr.localizedDescription]];
        return;
    }

    self.fileLabel.text = shown;
    self.playButton.enabled = YES;
    [self updateNowPlayingInfo];

    if (wasPlaying) { [self startPlayback]; }
}

- (void)scheduleCurrentFile {
    if (!self.audioFile) { return; }
    __weak typeof(self) weakSelf = self;
    [self.player scheduleFile:self.audioFile
                       atTime:nil
            completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            strongSelf.isPlaying = NO;
            strongSelf.elapsedBeforeResume = 0;
            strongSelf.playStartedAt = nil;
            [strongSelf updatePlayButton];
            if (strongSelf.loopPlayback && strongSelf.audioFile) {
                [strongSelf scheduleCurrentFile];
                [strongSelf startPlayback];
            } else {
                [strongSelf stopProgressTimer];
                [strongSelf updateNowPlayingInfo];
            }
        });
    }];
}

- (void)startPlayback {
    if (!self.audioFile || self.isPlaying) { return; }
    if (!self.engine.isRunning) {
        NSError *err = nil;
        if (![self.engine startAndReturnError:&err]) {
            [self showMessage:[NSString stringWithFormat:@"启动引擎失败：%@", err.localizedDescription]];
            return;
        }
    }
    [self.player play];
    self.isPlaying = YES;
    if (!self.playStartedAt) { self.playStartedAt = [NSDate date]; }
    [self updatePlayButton];
    [self startProgressTimer];
    [self updateNowPlayingInfo];
}

- (void)pausePlayback {
    if (!self.isPlaying) { return; }
    self.elapsedBeforeResume = [self currentElapsed];
    self.playStartedAt = nil;
    [self.player pause];
    self.isPlaying = NO;
    [self updatePlayButton];
    [self stopProgressTimer];
    [self updateNowPlayingInfo];
}

- (void)updatePlayButton {
    NSString *title = self.isPlaying ? @"暂停" : @"播放";
    [self.playButton setTitle:title forState:UIControlStateNormal];
}

#pragma mark - 进度与锁屏信息

- (NSTimeInterval)currentElapsed {
    NSTimeInterval elapsed = self.elapsedBeforeResume;
    if (self.isPlaying && self.playStartedAt) {
        elapsed += [[NSDate date] timeIntervalSinceDate:self.playStartedAt];
    }
    if (self.currentDuration > 0 && elapsed > self.currentDuration) {
        elapsed = self.currentDuration;
    }
    if (elapsed < 0) { elapsed = 0; }
    return elapsed;
}

- (void)startProgressTimer {
    [self.progressTimer invalidate];
    self.progressTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                         target:self
                                                       selector:@selector(onProgressTick)
                                                       userInfo:nil
                                                        repeats:YES];
}

- (void)stopProgressTimer {
    [self.progressTimer invalidate];
    self.progressTimer = nil;
}

- (void)onProgressTick {
    [self updateNowPlayingInfo];
}

- (void)updateNowPlayingInfo {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = self.currentTitle.length ? self.currentTitle : @"音效播放器";
    info[MPMediaItemPropertyArtist] = self.currentArtist.length ? self.currentArtist : @"本地文件";
    info[MPMediaItemPropertyAlbumTitle] = @"10 段 EQ 播放器";
    info[MPMediaItemPropertyPlaybackDuration] = @(self.currentDuration);
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @([self currentElapsed]);
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(self.isPlaying ? 1.0 : 0.0);
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
}

- (void)setupRemoteCommands {
    MPRemoteCommandCenter *cc = [MPRemoteCommandCenter sharedCommandCenter];
    __weak typeof(self) weakSelf = self;

    [cc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (strongSelf) { [strongSelf startPlayback]; }
        });
        return MPRemoteCommandHandlerStatusSuccess;
    }];

    [cc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (strongSelf) { [strongSelf pausePlayback]; }
        });
        return MPRemoteCommandHandlerStatusSuccess;
    }];

    [cc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            if (strongSelf.isPlaying) { [strongSelf pausePlayback]; } else { [strongSelf startPlayback]; }
        });
        return MPRemoteCommandHandlerStatusSuccess;
    }];

    cc.nextTrackCommand.enabled = NO;
    cc.previousTrackCommand.enabled = NO;
    cc.skipForwardCommand.enabled = NO;
    cc.skipBackwardCommand.enabled = NO;
    cc.changePlaybackPositionCommand.enabled = NO;
}

#pragma mark - 预设曲线

- (void)applyPreset:(NSInteger)index {
    if (index < 0 || index >= 5) { return; }
    for (int i = 0; i < 10; i++) {
        double gain = kPresetGains[index][i];
        if (i < (int)self.bandSliders.count) {
            self.bandSliders[i].value = (float)gain;
            self.bandValueLabels[i].text = [NSString stringWithFormat:@"%+.1f", gain];
        }
        if (i < (int)self.eq.bands.count) {
            ((AVAudioUnitEQFilterParameters *)self.eq.bands[i]).gain = (float)gain;
        }
    }
    for (UIButton *b in self.presetButtons) {
        BOOL selected = (b.tag == index);
        b.backgroundColor = selected ? [UIColor systemBlueColor] : [UIColor secondarySystemGroupedBackgroundColor];
        [b setTitleColor:(selected ? [UIColor whiteColor] : [UIColor systemBlueColor])
                forState:UIControlStateNormal];
    }
}

#pragma mark - 系统音乐库

- (void)onLibraryTapped {
    MPMediaLibraryAuthorizationStatus status = [MPMediaLibrary authorizationStatus];
    if (status == MPMediaLibraryAuthorizationStatusAuthorized) {
        [self showLibrary];
        return;
    }
    if (status == MPMediaLibraryAuthorizationStatusNotDetermined) {
        __weak typeof(self) weakSelf = self;
        [MPMediaLibrary requestAuthorization:^(MPMediaLibraryAuthorizationStatus newStatus) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ViewController *strongSelf = weakSelf;
                if (!strongSelf) { return; }
                if (newStatus == MPMediaLibraryAuthorizationStatusAuthorized) {
                    [strongSelf showLibrary];
                } else {
                    [strongSelf showMessage:@"没拿到音乐库权限。去 设置 → 音效播放器 → 媒体与 Apple Music 打开，再回来试。"];
                }
            });
        }];
        return;
    }
    [self showMessage:@"音乐库权限被关掉了。去 设置 → 音效播放器 → 媒体与 Apple Music 打开。"];
}

- (void)showLibrary {
    __weak typeof(self) weakSelf = self;
    LibraryViewController *vc = [[LibraryViewController alloc] initWithHandler:^(MPMediaItem *item) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (strongSelf) { [strongSelf playLibraryItem:item]; }
        });
    }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)playLibraryItem:(MPMediaItem *)item {
    NSString *title = [item valueForProperty:MPMediaItemPropertyTitle] ?: @"未命名";
    NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist] ?: @"";
    NSURL *assetURL = [item valueForProperty:MPMediaItemPropertyAssetURL];

    if (!assetURL) {
        [self showMessage:@"这首拿不到原始音频（在云端 / 受保护）。iOS 不给第三方解码，先在「音乐」里点下载到本机，或者用「导入音频」。"];
        return;
    }

    self.pendingTitle = title;
    self.currentArtist = artist;

    NSError *err = nil;
    AVAudioFile *direct = [[AVAudioFile alloc] initForReading:assetURL error:&err];
    if (direct) {
        [self loadFileAtURL:assetURL displayName:title artist:artist];
        [self startPlayback];
        return;
    }
    [self exportAndPlayAsset:assetURL title:title artist:artist];
}

- (void)exportAndPlayAsset:(NSURL *)assetURL title:(NSString *)title artist:(NSString *)artist {
    self.hintLabel.text = @"正在准备这首歌（约 2~5 秒）…";

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:assetURL options:nil];
    AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:asset
                                                                   presetName:AVAssetExportPresetAppleM4A];
    if (!session) {
        self.hintLabel.text = @"FxSound 那套频点的本地版 · 只处理本 App 播放的音频";
        [self showMessage:@"这首是受保护的音频（FairPlay），导出不了原始数据，EQ 套不上。"];
        return;
    }

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"lib_%u.m4a", arc4random()]];
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    session.outputURL = [NSURL fileURLWithPath:path];
    session.outputFileType = AVFileTypeAppleM4A;

    __weak typeof(self) weakSelf = self;
    [session exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            ViewController *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            strongSelf.hintLabel.text = @"FxSound 那套频点的本地版 · 只处理本 App 播放的音频";
            if (session.status == AVAssetExportSessionStatusCompleted) {
                [strongSelf loadFileAtURL:[NSURL fileURLWithPath:path] displayName:title artist:artist];
                [strongSelf startPlayback];
            } else {
                NSLog(@"[EqPlayer] export failed: %@ status=%ld", session.error, (long)session.status);
                [strongSelf showMessage:@"这首解不出来（多半是受保护的曲目）。换本机已下载的歌，或者用「导入音频」。"];
            }
        });
    }];
}

#pragma mark - 从其它 App 打开文件

- (void)onOpenFileNotification:(NSNotification *)note {
    id obj = note.object;
    if (![obj isKindOfClass:[NSURL class]]) { return; }
    [self importExternalURL:(NSURL *)obj];
}

- (void)importExternalURL:(NSURL *)url {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSString *docDir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSURL *target = url;

    if (![url.path hasPrefix:docDir]) {
        NSString *dst = [docDir stringByAppendingPathComponent:url.lastPathComponent];
        [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
        NSError *copyErr = nil;
        [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:dst error:&copyErr];
        if (copyErr) {
            if (scoped) { [url stopAccessingSecurityScopedResource]; }
            [self showMessage:@"拷贝文件失败"];
            return;
        }
        target = [NSURL fileURLWithPath:dst];
    }
    if (scoped) { [url stopAccessingSecurityScopedResource]; }

    [self loadFileAtURL:target];
    [self startPlayback];
}

#pragma mark - 界面

- (void)buildUI {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.alignment = UIStackViewAlignmentFill;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32]
    ]];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = @"10 段 EQ 播放器";
    self.titleLabel.font = [UIFont boldSystemFontOfSize:26];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:self.titleLabel];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.text = @"FxSound 那套频点的本地版 · 只处理本 App 播放的音频";
    self.hintLabel.font = [UIFont systemFontOfSize:12];
    self.hintLabel.textColor = [UIColor secondaryLabelColor];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.numberOfLines = 0;
    [stack addArrangedSubview:self.hintLabel];

    self.fileLabel = [[UILabel alloc] init];
    self.fileLabel.text = @"还没有选文件";
    self.fileLabel.font = [UIFont systemFontOfSize:14];
    self.fileLabel.textColor = [UIColor secondaryLabelColor];
    self.fileLabel.textAlignment = NSTextAlignmentCenter;
    self.fileLabel.numberOfLines = 2;
    [stack addArrangedSubview:self.fileLabel];

    self.importButton = [self makeButton:@"导入音频" action:@selector(onImportTapped)];
    self.libraryButton = [self makeButton:@"系统音乐库" action:@selector(onLibraryTapped)];
    self.playButton = [self makeButton:@"播放" action:@selector(onPlayTapped)];
    self.playButton.enabled = NO;
    self.resetButton = [self makeButton:@"重置 EQ" action:@selector(onResetTapped)];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[self.importButton, self.libraryButton]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 12;
    row1.distribution = UIStackViewDistributionFillEqually;
    [row1.heightAnchor constraintEqualToConstant:46].active = YES;
    [stack addArrangedSubview:row1];

    UIStackView *row2 = [[UIStackView alloc] initWithArrangedSubviews:@[self.playButton, self.resetButton]];
    row2.axis = UILayoutConstraintAxisHorizontal;
    row2.spacing = 12;
    row2.distribution = UIStackViewDistributionFillEqually;
    [row2.heightAnchor constraintEqualToConstant:46].active = YES;
    [stack addArrangedSubview:row2];

    [stack addArrangedSubview:[self separator]];

    UILabel *presetTitle = [[UILabel alloc] init];
    presetTitle.text = @"一键预设";
    presetTitle.font = [UIFont boldSystemFontOfSize:15];
    [stack addArrangedSubview:presetTitle];

    NSMutableArray *presetViews = [NSMutableArray array];
    for (int i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:kPresetNames[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        b.tag = i;
        b.layer.cornerRadius = 9;
        b.layer.cornerCurve = kCACornerCurveContinuous;
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        [b addTarget:self action:@selector(onPresetTapped:) forControlEvents:UIControlEventTouchUpInside];
        [b.heightAnchor constraintEqualToConstant:36].active = YES;
        [self.presetButtons addObject:b];
        [presetViews addObject:b];
    }
    UIStackView *presetRow = [[UIStackView alloc] initWithArrangedSubviews:presetViews];
    presetRow.axis = UILayoutConstraintAxisHorizontal;
    presetRow.spacing = 8;
    presetRow.distribution = UIStackViewDistributionFillEqually;
    [stack addArrangedSubview:presetRow];

    [stack addArrangedSubview:[self separator]];

    UILabel *gainTitle = [[UILabel alloc] init];
    gainTitle.text = @"主增益";
    gainTitle.font = [UIFont boldSystemFontOfSize:15];
    [stack addArrangedSubview:gainTitle];

    self.gainValueLabel = [[UILabel alloc] init];
    self.gainValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.gainValueLabel.textColor = [UIColor secondaryLabelColor];
    self.gainValueLabel.text = @"0.0 dB";

    self.gainSlider = [[UISlider alloc] init];
    self.gainSlider.minimumValue = -12.0f;
    self.gainSlider.maximumValue = 12.0f;
    self.gainSlider.value = 0.0f;
    [self.gainSlider addTarget:self action:@selector(onGainChanged:) forControlEvents:UIControlEventValueChanged];
    [self.gainSlider addTarget:self action:@selector(onSliderTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    UIStackView *gainRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.gainSlider, self.gainValueLabel]];
    gainRow.axis = UILayoutConstraintAxisHorizontal;
    gainRow.spacing = 8;
    [self.gainValueLabel.widthAnchor constraintEqualToConstant:70].active = YES;
    [stack addArrangedSubview:gainRow];

    [stack addArrangedSubview:[self separator]];

    UILabel *bandTitle = [[UILabel alloc] init];
    bandTitle.text = @"均衡器";
    bandTitle.font = [UIFont boldSystemFontOfSize:15];
    [stack addArrangedSubview:bandTitle];

    for (int i = 0; i < 10; i++) {
        [stack addArrangedSubview:[self makeBandRow:i]];
    }

    UILabel *footer = [[UILabel alloc] init];
    footer.text = @"说明：锁屏和下拉控制中心可以暂停/继续；「系统音乐库」只列本机已有的歌，云端和受保护的拿不到原始数据。小喇叭别把 62Hz / 115Hz 往上推，推了也没声。";
    footer.font = [UIFont systemFontOfSize:12];
    footer.textColor = [UIColor tertiaryLabelColor];
    footer.numberOfLines = 0;
    [stack addArrangedSubview:footer];
}

- (UIView *)separator {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor separatorColor];
    [v.heightAnchor constraintEqualToConstant:1.0 / [UIScreen mainScreen].scale].active = YES;
    return v;
}

- (UIButton *)makeButton:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    b.layer.cornerRadius = 10;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    return b;
}

- (UIView *)makeBandRow:(int)index {
    UILabel *name = [[UILabel alloc] init];
    name.text = [NSString stringWithFormat:@"%@Hz", kFreqNames[index]];
    name.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    name.textColor = [UIColor secondaryLabelColor];
    [name.widthAnchor constraintEqualToConstant:50].active = YES;

    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = -12.0f;
    slider.maximumValue = 12.0f;
    slider.value = 0.0f;
    slider.tag = index;
    [slider addTarget:self action:@selector(onBandChanged:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(onSliderTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [self.bandSliders addObject:slider];

    UILabel *value = [[UILabel alloc] init];
    value.text = @"0.0";
    value.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    value.textColor = [UIColor secondaryLabelColor];
    value.textAlignment = NSTextAlignmentRight;
    [value.widthAnchor constraintEqualToConstant:40].active = YES;
    [self.bandValueLabels addObject:value];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[name, slider, value]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

#pragma mark - 交互

- (void)onPresetTapped:(UIButton *)sender {
    [self applyPreset:sender.tag];
}

- (void)onImportTapped {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) { return; }

    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSURL *target = url;
    NSString *docDir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (![url.path hasPrefix:docDir]) {
        NSString *dst = [docDir stringByAppendingPathComponent:url.lastPathComponent];
        [[NSFileManager defaultManager] removeItemAtPath:dst error:nil];
        NSError *copyErr = nil;
        [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:dst error:&copyErr];
        if (copyErr) {
            [self showMessage:@"拷贝文件失败"];
            NSLog(@"[EqPlayer] copy: %@", copyErr);
            if (scoped) { [url stopAccessingSecurityScopedResource]; }
            return;
        }
        target = [NSURL fileURLWithPath:dst];
    }
    if (scoped) { [url stopAccessingSecurityScopedResource]; }

    [self loadFileAtURL:target];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    NSLog(@"[EqPlayer] picker cancelled");
}

- (void)onPlayTapped {
    if (!self.audioFile) { return; }
    if (self.isPlaying) {
        [self pausePlayback];
    } else {
        [self startPlayback];
    }
}

- (void)onResetTapped {
    [self applyPreset:0];
    self.gainSlider.value = 0.0f;
    self.gainValueLabel.text = @"0.0 dB";
    self.eq.globalGain = 0.0f;
}

- (void)onGainChanged:(UISlider *)sender {
    self.eq.globalGain = sender.value;
    self.gainValueLabel.text = [NSString stringWithFormat:@"%+.1f dB", sender.value];
}

- (void)onBandChanged:(UISlider *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)self.eq.bands.count) { return; }
    AVAudioUnitEQFilterParameters *p = self.eq.bands[index];
    p.gain = sender.value;
    self.bandValueLabels[index].text = [NSString stringWithFormat:@"%+.1f", sender.value];
    for (UIButton *b in self.presetButtons) {
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        [b setTitleColor:[UIColor systemBlueColor] forState:UIControlStateNormal];
    }
}

- (void)onSliderTouchUp:(UISlider *)sender {
    if (sender == self.gainSlider) {
        self.eq.globalGain = sender.value;
    } else {
        NSInteger index = sender.tag;
        if (index >= 0 && index < (NSInteger)self.eq.bands.count) {
            ((AVAudioUnitEQFilterParameters *)self.eq.bands[index]).gain = sender.value;
        }
    }
}

#pragma mark - 工具

- (void)showMessage:(NSString *)text {
    NSLog(@"[EqPlayer] %@", text);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"提示"
                                                                  message:text
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    if (self.presentedViewController) {
        [self.presentedViewController dismissViewControllerAnimated:NO completion:^{
            [self presentViewController:alert animated:YES completion:nil];
        }];
    } else {
        [self presentViewController:alert animated:YES completion:nil];
    }
    self.fileLabel.text = text;
}

@end
