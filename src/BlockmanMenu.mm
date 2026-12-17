#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "BKOverlay.h"
#import "BKState.h"

__attribute__((constructor)) static void BKMenuEntry(void) {
  @autoreleasepool {
    // Hook early: the framework is already mapped because the app links it.
    BKClientInstall();

    // Do not touch UI from the dyld constructor. The block runs once the main
    // run loop exists; BKOverlayManager also waits for an active window scene.
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
        [BKOverlayManager install];
      }
    });
  }
}
