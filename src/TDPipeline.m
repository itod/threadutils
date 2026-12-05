//
//  TDPipeline.m
//  TDThreadUtils
//
//  Created by Todd Ditchendorf on 4/14/25.
//  Copyright © 2025 Todd Ditchendorf. All rights reserved.
//

#import <TDThreadUtils/TDPipeline.h>
#import <TDThreadUtils/TDBoundedBuffer.h>
#import <TDThreadUtils/TDLinkedQueue.h>
#import <TDThreadUtils/TDTrigger.h>
#import <TDThreadUtils/TDCounter.h>
#import <TDThreadUtils/TDWorker.h>

@interface TDPipelineStage ()
- (void)setUpWithInputChannel:(id <TDChannel>)ic outputChannel:(id <TDChannel>)oc startCounter:(TDCounter *)startCounter finishCounter:(TDCounter *)finishCounter;
- (void)tearDown;
@end

@interface TDPipeline ()
@property (nonatomic, retain, readwrite) id <TDLauncher>launcher;
@property (nonatomic, retain, readwrite) id <TDReceiver>receiver;
@property (nonatomic, copy, readwrite) NSArray <TDPipelineStage *>*stages;
@end

@implementation TDPipeline

+ (TDPipeline *)pipleineWithLauncher:(id <TDLauncher>)l receiver:(id <TDReceiver>)r stages:(NSArray *)stages {
    return [[[self alloc] initWithLauncher:l receiver:r stages:stages] autorelease];
}


- (instancetype)initWithLauncher:(id <TDLauncher>)l receiver:(id <TDReceiver>)r stages:(NSArray *)stages {
    self = [super init];
    if (self) {
        self.launcher = l;
        self.receiver = r;
        self.stages = stages;
    }
    return self;
}


- (void)dealloc {
    self.launcher = nil;
    self.receiver = nil;
    self.stages = nil;
    
    self.delegate = nil;
    [super dealloc];
}


#pragma mark -
#pragma mark Public

- (BOOL)runWithError:(NSError **)outErr {
    BOOL success = YES;
    
    self.launcherProgress = 0.0;
    self.receiverProgress = 0.0;
    [self sendProgressDidUpdate];

    id <TDChannel>ic = [[self newBoundedBuffer] autorelease];
    id <TDChannel>oc = nil;
    
    id <TDChannel>countChannel = [TDBoundedBuffer boundedBufferWithSize:1];
    TDTrigger *launcherDoneTrigger = [TDTrigger trigger];
    
    [NSThread detachNewThreadWithBlock:^{
        @autoreleasepool {
            @try {
                NSAssert(_launcher, @"");
                
                NSArray *items = [_launcher launchWithPipeline:self];
                NSUInteger count = items.count;
                [countChannel put:@(count)];
                
                NSUInteger i = 0;
                for (id item in items) {
                    [ic put:item]; // yes ic of first stage is the oc for launcher.
                    self.launcherProgress = (++i / (double)count);
                    [self sendProgressDidUpdate];
                }
                //NSLog(@"LAUNCHER DONE!!!");
            } @finally {
                [launcherDoneTrigger fire];
            }
        }
    }];
    
    NSUInteger count = [[countChannel take] unsignedIntegerValue];
    if (0 == count) {
        [launcherDoneTrigger await];
        [NSThread detachNewThreadWithBlock:^{
            @autoreleasepool {
                [_receiver doneWithPipeline:self];
                [self sendProgressDidUpdate];
            }
        }];
        return success;
    }
    [countChannel put:@(count)];

    NSAssert(_stages, @"");
    NSEnumerator *en = [_stages objectEnumerator];
    TDPipelineStage *currStage = [en nextObject];
    TDPipelineStage *nextStage = nil;
    
    TDCounter *startCounter = nil;
    TDCounter *finishCounter = nil;
    
    while (currStage) {
        nextStage = [en nextObject];
        
        currStage.delegate = self;
        
        if (nextStage.isBottleneck)  {
            oc = [[self newLinkedQueue] autorelease];
            finishCounter = [TDCounter counterWithValue:count];
        } else if (nextStage.isJunction)  {
            oc = [[self newLinkedQueue] autorelease];
            finishCounter = [TDCounter counterWithValue:count];
            // TODO any bottlenecks after this junction are now broken, bc we still have the old `count` and won't have the new one unt after the junction is handled at runtime
        } else {
            oc = [[self newBoundedBuffer] autorelease];
            finishCounter = nil;
        }
        
        if (currStage.isJunction) {
            finishCounter = [TDCounter counterWithValue:count];
        }
        
        [currStage setUpWithInputChannel:ic outputChannel:oc startCounter:startCounter finishCounter:finishCounter];
        
        ic = oc;

        if (currStage.isJunction) {
            finishCounter = nil; // junction listens to its own finish counter and does not expose that to the next stage
        }

        startCounter = finishCounter;
        currStage = nextStage;
    }
    
//    for (TDPipelineStage *stage in _stages) {
//        stage.delegate = self;
//        
//        oc = [[self newBoundedBuffer] autorelease];
//
//        [stage setUpWithInputChannel:ic outputChannel:oc];
//        
//        ic = oc;
//    }
    
    TDTrigger *receiverDoneTrigger = [TDTrigger trigger];

    [NSThread detachNewThreadWithBlock:^{
        @autoreleasepool {
            @try {
                NSAssert(_receiver, @"");
                
                NSUInteger count = [[countChannel take] unsignedIntegerValue];
                
                NSUInteger i = 0;
                while (i < count) {
                    id item = [oc take]; // yes oc of last stage is the ic for receiver.
                    [_receiver receiveItem:item withPipeline:self];
                    self.receiverProgress = (++i / (double)count);
                    [self sendProgressDidUpdate];
                }
                
                [_receiver doneWithPipeline:self];
                //NSLog(@"RECEIVER DONE!!!");
            } @finally {
                [receiverDoneTrigger fire];
            }
        }
    }];
    
    // wait until receiver and launcher are done, then cleanly shut down all stage worker threads
    [receiverDoneTrigger await];
    [launcherDoneTrigger await];
    
    for (TDPipelineStage *stage in _stages) {
        [stage tearDown];
    }
    [self sendProgressDidUpdate];
    
    return success;
}


#pragma mark -
#pragma mark Private

- (id <TDChannel>)newBoundedBuffer {
    return [[TDBoundedBuffer alloc] initWithSize:10]; // TODO how to configure this?
}


- (id <TDChannel>)newLinkedQueue {
    return [[TDLinkedQueue alloc] init];
}


#pragma mark -
#pragma mark TDPipelineStageDelegate

- (void)pipelineStageProgressDidUpdate:(TDPipelineStage *)ps {
    NSAssert([_stages containsObject:ps], @"");
    [self sendProgressDidUpdate];
}


- (void)sendProgressDidUpdate {
    if (_delegate) {
        [(id)_delegate performSelectorOnMainThread:@selector(pipelineProgressDidUpdate:) withObject:self waitUntilDone:NO];
    }
}

@end
