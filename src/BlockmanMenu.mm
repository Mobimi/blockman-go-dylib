#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "BKOverlay.h"
#import "BKState.h"

__attribute__((constructor)) static void BKMenuEntry(void) {
  @autoreleasepool {
    // Hook early, matching the timing that already loaded cleanly in the
    // original build; Dobby's static initializers are simple zero-fills.
    BKClientInstall();

    // Do not touch UI from the dyld constructor.
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
        [BKOverlayManager install];
      }
    });
  }
}
