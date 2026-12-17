#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "BKOverlay.h"
#import "BKState.h"

__attribute__((constructor)) static void BKMenuEntry(void) {
  @autoreleasepool {
    // Do not touch UI or hook from the dyld constructor: wait for the main run
    // loop so every static initializer (including Dobby's) has completed.
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
        BKClientInstall();
        [BKOverlayManager install];
      }
    });
  }
}
