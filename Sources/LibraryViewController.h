#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>

typedef void (^EQLibraryPickHandler)(MPMediaItem *item);

@interface LibraryViewController : UIViewController
- (instancetype)initWithHandler:(EQLibraryPickHandler)handler;
@end
