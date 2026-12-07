// SPDX-License-Identifier: GPL-2.0-or-later

#ifndef FOX_RUNTIME_BRIDGE_H
#define FOX_RUNTIME_BRIDGE_H

#import <Foundation/Foundation.h>
#import <MetalKit/MetalKit.h>
#include <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^FoxConsoleOutputBlock)(NSData *data);
typedef void (^FoxRestartEventBlock)(uint32_t eventCode, uint32_t restartCount);
typedef void (^FoxRuntimeExitBlock)(int32_t exitCode);

@interface FoxRuntimeBootConfig : NSObject
@property (nonatomic) uint32_t width;
@property (nonatomic) uint32_t height;
@property (nonatomic) uint32_t dotsPerInch;
@property (nonatomic) uint32_t guestMemoryMiB;
@property (nonatomic) uint32_t guestProcessorCount;
@property (nonatomic) uint32_t androidDataGiB;
@property (nonatomic) uint32_t engineMode;
@property (nonatomic) BOOL disableAOT;
@property (nonatomic) uint32_t gpuBudgetApplicationMiB;
@property (nonatomic) uint32_t gpuBudgetEngineMiB;
@property (nonatomic) uint32_t gpuBudgetHeadroomMiB;
@property (nonatomic, copy) NSString *releaseDirectoryPath;
@property (nonatomic, copy) NSString *dataDiskPath;
@property (nonatomic, copy, nullable) NSString *sessionRecordPath;
@property (nonatomic, copy, nullable) NSString *timeZoneIdentifier;
@end

@interface FoxRuntimeStatisticsSnapshot : NSObject
@property (nonatomic) uint32_t processorCount;
@property (nonatomic) uint32_t bootIndex;
@property (nonatomic) int32_t displayActive;
@property (nonatomic) uint64_t timestampNs;
@property (nonatomic) uint64_t processorTimeNs;
@property (nonatomic) uint64_t presentedFrames;
@property (nonatomic) uint64_t offeredFrames;
@property (nonatomic) uint64_t memoryBytes;
@property (nonatomic) uint64_t memoryHeldBytes;
@property (nonatomic) uint64_t gpuMemoryBudgetBytes;
@property (nonatomic) uint64_t gpuMemoryUsedBytes;
@property (nonatomic) uint32_t displayRefreshHz;
@end

@interface FoxRuntimeBridge : NSObject

+ (BOOL)isNativeFrameworkBundled;
+ (nullable NSString *)bundledFrameworkName;
+ (BOOL)selectAndroidRuntimeWithError:(NSError * _Nullable * _Nullable)error;
+ (void)setConsoleOutputHandler:(nullable FoxConsoleOutputBlock)handler;
+ (void)setRestartHandler:(nullable FoxRestartEventBlock)handler;
+ (int32_t)runAndroidWithMetalView:(MTKView *)view config:(FoxRuntimeBootConfig *)config;
+ (void)startAndroidAsyncWithMetalView:(MTKView *)view
                                config:(FoxRuntimeBootConfig *)config
                            completion:(FoxRuntimeExitBlock)completion;
+ (void)requestStop;
+ (int32_t)syncGuest;
+ (int32_t)quiesceResident;
+ (void)resume;
+ (int32_t)setGPUHold:(int32_t)held;
+ (nullable FoxRuntimeStatisticsSnapshot *)readStatistics;

@end

NS_ASSUME_NONNULL_END

#endif
