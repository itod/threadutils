//
//  TDJunctionRunner.m
//  TDThreadUtils
//
//  Created by Todd Ditchendorf on 8/17/26.
//  Copyright © 2026 Todd Ditchendorf. All rights reserved.
//

#import "TDJunctionRunner.h"
#import <TDThreadUtils/TDWorker.h>
#import <TDThreadUtils/TDChannel.h>
#import <TDThreadUtils/TDCounter.h>

@interface TDRunner ()
@property (nonatomic, retain) id <TDChannel>inputChannel;
@property (nonatomic, retain) id <TDChannel>outputChannel;
@end

@implementation TDJunctionRunner

- (void)runWithStartCounter:(TDCounter *)startCounter finishCounter:(TDCounter *)finishCounter {
    NSAssert(self.inputChannel, @"");
    NSAssert(finishCounter, @"");

    self.progress = 0.0;
    
    [startCounter await];
    
    NSMutableArray *buffer = [NSMutableArray array];
    
    for (;;) {
        id input = [[[self.inputChannel take] retain] autorelease];
        if (input == [TDRunner stopSentinel]) {
            return;
        }
        
        NSAssert(self.worker, @"");
        
        NSError *err = nil;
        id output = nil;
        
        @autoreleasepool {
            output = [[self.worker runWithInput:input error:&err] retain]; // +1
        }
        
        [output autorelease]; // -1
        
        if (err) {
            NSLog(@"%@", err);
            NSAssert(0, @"");
            return;
        }
        
        [buffer addObject:output];
        
        [finishCounter increment];
        
        if ([finishCounter attempt]) {
            break; // junciton bottleneck complete. now perform the juction transformation below…
        }
    }
    
    NSError *err = nil;
    NSArray *items = [self.worker handleJunctionWithItems:buffer error:&err];

    if (err) {
        NSLog(@"%@", err);
        NSAssert(0, @"");
        return;
    }

    // …and carry on with the new shape of the pipeline
    
    NSAssert(self.outputChannel, @"");
    for (id item in items) {
        [self.outputChannel put:item];
    }
}

@end
