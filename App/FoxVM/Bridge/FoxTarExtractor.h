// SPDX-License-Identifier: GPL-2.0-or-later

#ifndef FOX_TAR_EXTRACTOR_H
#define FOX_TAR_EXTRACTOR_H

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^FoxTarProgressBlock)(uint64_t bytesProcessed);

@interface FoxTarExtractor : NSObject

+ (BOOL)extractTarGzAtPath:(NSString *)archivePath
               toDirectory:(NSString *)destinationDirectory
                  progress:(nullable FoxTarProgressBlock)progress
                     error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END

#endif
