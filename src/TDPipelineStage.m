//
//  TDPipelineStage.m
//  TDThreadUtils
//
//  Created by Todd Ditchendorf on 4/14/25.
//  Copyright © 2025 Todd Ditchendorf. All rights reserved.
//

#import <TDThreadUtils/TDPipelineStage.h>
#import <TDThreadUtils/TDWorker.h>
#import <TDThreadUtils/TDChannel.h>
#import <TDThreadUtils/TDCounter.h>
#import <TDThreadUtils/TDRunner.h>
#import "TDBottleneckStage.h"
#import "TDJunctionStage.h"

@interface TDPipelineStage ()
@property (nonatomic, retain, readwrite) Class workerClass;
@property (nonatomic, assign, readwrite) NSUInteger workerCount;
@property (copy, readwrite) NSArray<TDRunner *> *runners;

@property (retain, readwrite) id <TDChannel>inputChannel;
@property (retain, readwrite) id <TDChannel>outputChannel;
@property (retain) TDCounter *exitCounter;
@end

@implementation TDPipelineStage

+ (TDPipelineStage *)bottleneckStage {
    return [[[TDBottleneckStage alloc] init] autorelease];
}


+ (TDPipelineStage *)junctionStageWithWorkerClass:(Class)cls {
    return [[[TDJunctionStage alloc] initWithWorkerClass:cls workerCount:1] autorelease];
}


+ (TDPipelineStage *)pipelineStageWithWorkerClass:(Class)cls workerCount:(NSUInteger)c {
    return [[[self alloc] initWithWorkerClass:cls workerCount:c] autorelease];
}


+ (Class)runnerClass {
    return [TDRunner class];
}


- (instancetype)initWithWorkerClass:(Class)cls workerCount:(NSUInteger)c {
    self = [super init];
    if (self) {
        self.workerClass = cls;
        self.workerCount = c;
    }
    return self;
}


- (void)dealloc {
    for (TDRunner *runner in self.runners) {
        [runner removeObserver:self forKeyPath:@"progress"];
    }
    self.delegate = nil;
    self.workerClass = nil;
    self.runners = nil;

    self.inputChannel = nil;
    self.outputChannel = nil;
    self.startCounter = nil;
    self.finishCounter = nil;
    self.exitCounter = nil;
    [super dealloc];
}


- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %p %@ (%lu) B?:%d>", [self class], self, self.workerClass, self.workerCount, self.isBottleneck];
}


- (BOOL)isBottleneck {
    return NO;
}


- (BOOL)isJunction {
    return NO;
}


- (NSString *)title {
    return [(id)_workerClass name];
}


#pragma mark -
#pragma mark Private

- (void)setUpWithInputChannel:(id <TDChannel>)ic outputChannel:(id <TDChannel>)oc startCounter:(TDCounter *)startCounter finishCounter:(TDCounter *)finishCounter {
    NSAssert(ic, @"");
    NSAssert(oc, @"");

    if (self.runners.count) {
        [self tearDown];
    }

    self.inputChannel = ic;
    self.outputChannel = oc;
    
    self.startCounter = startCounter;
    self.finishCounter = finishCounter;
    
    NSMutableArray *runners = [NSMutableArray arrayWithCapacity:self.workerCount];
    
    Class runnerClass = [[self class] runnerClass];
    
    for (NSUInteger i = 0; i < self.workerCount; ++i) {
        TDRunner *runner = [runnerClass runnerWithInputChannel:ic outputChannel:oc number:i+1];
        TDWorker *worker = [[[self.workerClass alloc] initWithDelegate:runner] autorelease];
        runner.worker = worker;
        
        [runner addObserver:self forKeyPath:@"progress" options:0 context:NULL];
        [runners addObject:runner];
    }
    
    TDCounter *exitCounter = [TDCounter counterWithValue:runners.count];
    self.exitCounter = exitCounter;
    self.runners = runners;

    for (TDRunner *runner in runners) {
        [NSThread detachNewThreadWithBlock:^{
            @autoreleasepool {
                @try {
                    [runner runWithStartCounter:startCounter finishCounter:finishCounter];
                } @finally {
                    [exitCounter increment];
                }
            }
        }];
    }
}


- (void)tearDown {
    NSArray<TDRunner *> *runners = [[self.runners retain] autorelease];
    if (!runners.count) {
        self.inputChannel = nil;
        self.outputChannel = nil;
        self.startCounter = nil;
        self.finishCounter = nil;
        self.exitCounter = nil;
        return;
    }

    if (!self.isJunction && self.inputChannel) {
        id sentinel = [TDRunner stopSentinel];
        for (NSUInteger i = 0; i < runners.count; ++i) {
            [self.inputChannel put:sentinel];
        }
    }

    [self.exitCounter await];

    for (TDRunner *runner in runners) {
        [runner removeObserver:self forKeyPath:@"progress"];
    }

    self.runners = nil;
    self.inputChannel = nil;
    self.outputChannel = nil;
    self.startCounter = nil;
    self.finishCounter = nil;
    self.exitCounter = nil;
}


#pragma mark -
#pragma mark KVO

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)obj change:(NSDictionary<NSKeyValueChangeKey,id> *)change context:(void *)ctx {
    NSAssert([self.runners containsObject:obj], @"");
    [_delegate pipelineStageProgressDidUpdate:self];
}

@end
