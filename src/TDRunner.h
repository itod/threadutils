//
//  TDRunner.h
//  TDThreadUtils
//
//  Created by Todd Ditchendorf on 4/14/25.
//  Copyright © 2025 Todd Ditchendorf. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <TDThreadUtils/TDWorker.h>

@protocol TDChannel;
@class TDCounter;

@interface TDRunner : NSObject <TDWorkerDelegate>

+ (id)stopSentinel;

+ (TDRunner *)runnerWithInputChannel:(id <TDChannel>)ic outputChannel:(id <TDChannel>)oc number:(NSUInteger)i;
- (instancetype)initWithInputChannel:(id <TDChannel>)ic outputChannel:(id <TDChannel>)oc number:(NSUInteger)i;

- (void)runWithStartCounter:(TDCounter *)startCounter finishCounter:(TDCounter *)finishCounter;

@property (nonatomic, retain) TDWorker *worker;

@property (assign) CGFloat progress;
@property (copy) NSString *titleText;
@property (copy) NSString *infoText;

@end
