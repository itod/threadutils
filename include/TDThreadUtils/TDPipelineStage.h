//
//  TDPipelineStage.h
//  TDThreadUtils
//
//  Created by Todd Ditchendorf on 4/14/25.
//  Copyright © 2025 Todd Ditchendorf. All rights reserved.
//

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, TDPipelineStageType) {
    TDPipelineStageTypeDeterminate = 0,
    TDPipelineStageTypeIndeterminate = 1,
};

@protocol TDChannel;
@class TDPipelineStage;
@class TDRunner;
@class TDCounter;

@protocol TDPipelineStageDelegate <NSObject>
- (void)pipelineStageProgressDidUpdate:(TDPipelineStage *)ps;
@end

@interface TDPipelineStage : NSObject

+ (TDPipelineStage *)bottleneckStage;
+ (TDPipelineStage *)junctionStageWithWorkerClass:(Class)cls; // a junciton stage can transform the shape of data processed by a pipeline
+ (TDPipelineStage *)pipelineStageWithWorkerClass:(Class)cls workerCount:(NSUInteger)c;
- (instancetype)initWithWorkerClass:(Class)cls workerCount:(NSUInteger)c;

@property (nonatomic, retain, readonly) Class workerClass;
@property (nonatomic, assign, readonly) NSUInteger workerCount;

@property (nonatomic, copy, readonly) NSArray<TDRunner *> *runners;

@property (nonatomic, retain, readonly) id <TDChannel>inputChannel;
@property (nonatomic, retain, readonly) id <TDChannel>outputChannel;

@property (nonatomic, assign) id <TDPipelineStageDelegate>delegate;

@property (nonatomic, assign, readonly) BOOL isBottleneck;
@property (nonatomic, assign, readonly) BOOL isJunction;
@property (nonatomic, retain) TDCounter *startCounter;
@property (nonatomic, retain) TDCounter *finishCounter;

@property (nonatomic, copy, readonly) NSString *title;
@end

