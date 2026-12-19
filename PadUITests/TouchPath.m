#import "TouchPath.h"
#import <UIKit/UIKit.h>

@interface NSObject (ArqEvents)
- (id)initForTouchAtPoint:(CGPoint)point offset:(NSTimeInterval)offset;
- (void)moveToPoint:(CGPoint)point atOffset:(NSTimeInterval)offset;
- (void)liftUpAtOffset:(NSTimeInterval)offset;
- (id)initWithName:(NSString *)name interfaceOrientation:(NSInteger)orientation;
- (void)addPointerEventPath:(id)path;
- (BOOL)synthesizeWithError:(NSError **)error;
@end

NSString *ArqTouchPath(NSArray<NSValue *> *points, NSTimeInterval step, NSTimeInterval hold) {
    Class pathClass = NSClassFromString(@"XCPointerEventPath"), recordClass = NSClassFromString(@"XCSynthesizedEventRecord");
    if (!pathClass || !recordClass) return @"classi assenti";
    NSTimeInterval t = 0;
    id path = [[pathClass alloc] initForTouchAtPoint:points.firstObject.CGPointValue offset:0];
    for (NSUInteger i = 1; i < points.count; i++) { t += step; [path moveToPoint:points[i].CGPointValue atOffset:t]; }
    [path liftUpAtOffset:t + hold];
    id record = [[recordClass alloc] initWithName:@"arqpad" interfaceOrientation:UIInterfaceOrientationPortrait];
    [record addPointerEventPath:path];
    NSError *error = nil;
    return [record synthesizeWithError:&error] ? nil : (error.localizedDescription ?: @"errore");
}
