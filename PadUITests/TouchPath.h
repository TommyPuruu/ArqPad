#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
/// Disegna con un dito solo lungo i punti dati (XCUITest da solo fa soltanto linee dritte) e alla fine resta fermo.
/// hold: secondi da fermo prima di alzare. Solo per le prove.
NSString * _Nullable ArqTouchPath(NSArray<NSValue *> * _Nonnull points, NSTimeInterval step, NSTimeInterval hold);
