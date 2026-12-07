// SPDX-License-Identifier: GPL-2.0-or-later

#import "FoxTarExtractor.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <zlib.h>

namespace {

NSError *makeTarError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"com.lightfoxinteractive.FoxVM.TarExtractor"
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

bool readExact(gzFile gz, uint8_t *buffer, size_t count) {
    size_t total = 0;
    while (total < count) {
        int chunk = gzread(gz, buffer + total, static_cast<unsigned int>(count - total));
        if (chunk <= 0) {
            return false;
        }
        total += static_cast<size_t>(chunk);
    }
    return true;
}

bool skipExact(gzFile gz, uint64_t count) {
    uint8_t scratch[8192];
    uint64_t remaining = count;
    while (remaining > 0) {
        size_t want = remaining > sizeof(scratch) ? sizeof(scratch) : static_cast<size_t>(remaining);
        if (!readExact(gz, scratch, want)) {
            return false;
        }
        remaining -= want;
    }
    return true;
}

bool isAllZeroBlock(const uint8_t *block) {
    for (size_t i = 0; i < 512; ++i) {
        if (block[i] != 0) {
            return false;
        }
    }
    return true;
}

uint64_t parseOctal(const uint8_t *field, size_t length) {
    if (length > 0 && (field[0] & 0x80) != 0) {
        // Base-256 big-endian tar integer.
        uint64_t value = static_cast<uint64_t>(field[0] & 0x7f);
        for (size_t i = 1; i < length; ++i) {
            value = (value << 8) | field[i];
        }
        return value;
    }
    uint64_t value = 0;
    for (size_t i = 0; i < length; ++i) {
        uint8_t ch = field[i];
        if (ch == 0 || ch == ' ') {
            if (value != 0) break;
            continue;
        }
        if (ch < '0' || ch > '7') {
            break;
        }
        value = (value << 3) | static_cast<uint64_t>(ch - '0');
    }
    return value;
}

NSString *extractHeaderString(const uint8_t *field, size_t length) {
    size_t len = 0;
    while (len < length && field[len] != 0) {
        ++len;
    }
    return [[NSString alloc] initWithBytes:field length:len encoding:NSUTF8StringEncoding] ?: @"";
}

void parsePAXAttributes(const uint8_t *data, size_t length, NSString * _Nullable __strong *pathOut, int64_t *sizeOut) {
    size_t offset = 0;
    while (offset < length) {
        size_t lineStart = offset;
        while (offset < length && data[offset] != '\n') {
            ++offset;
        }
        if (offset >= length) {
            break;
        }
        size_t lineLen = offset - lineStart;
        ++offset;

        const uint8_t *line = data + lineStart;
        size_t spaceIdx = 0;
        while (spaceIdx < lineLen && line[spaceIdx] != ' ') {
            ++spaceIdx;
        }
        if (spaceIdx >= lineLen) {
            continue;
        }
        NSString *kv = [[NSString alloc] initWithBytes:line + spaceIdx + 1
                                                length:lineLen - spaceIdx - 1
                                              encoding:NSUTF8StringEncoding];
        if (kv == nil) {
            continue;
        }
        if ([kv hasPrefix:@"path="] && pathOut != nullptr) {
            *pathOut = [kv substringFromIndex:5];
        } else if ([kv hasPrefix:@"size="] && sizeOut != nullptr) {
            *sizeOut = [[kv substringFromIndex:5] longLongValue];
        }
    }
}

BOOL sanitizeRelativePath(NSString *rawPath, NSString * _Nullable __strong *cleanOut) {
    NSString *trimmed = rawPath;
    while ([trimmed hasPrefix:@"./"]) {
        trimmed = [trimmed substringFromIndex:2];
    }
    while ([trimmed hasPrefix:@"/"]) {
        trimmed = [trimmed substringFromIndex:1];
    }
    if (trimmed.length == 0 || [trimmed isEqualToString:@"."]) {
        *cleanOut = @"";
        return YES;
    }
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    for (NSString *part in parts) {
        if ([part isEqualToString:@".."]) {
            return NO;
        }
    }
    *cleanOut = trimmed;
    return YES;
}

} // namespace

@implementation FoxTarExtractor

+ (BOOL)extractTarGzAtPath:(NSString *)archivePath
               toDirectory:(NSString *)destinationDirectory
                  progress:(nullable FoxTarProgressBlock)progress
                     error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:destinationDirectory
       withIntermediateDirectories:YES
                        attributes:nil
                             error:error]) {
        return NO;
    }

    gzFile gz = gzopen(archivePath.fileSystemRepresentation, "rb");
    if (gz == nullptr) {
        if (error != nullptr) {
            *error = makeTarError(errno, [NSString stringWithFormat:@"Failed to open archive: %s", strerror(errno)]);
        }
        return NO;
    }
    gzbuffer(gz, 65536);

    uint8_t header[512];
    NSString *nextLongName = nil;
    NSString *nextPAXPath = nil;
    int64_t nextPAXSize = -1;
    uint64_t extractedBytes = 0;
    BOOL success = YES;

    while (true) {
        int bytesRead = gzread(gz, header, 512);
        if (bytesRead == 0) {
            break;
        }
        if (bytesRead != 512) {
            success = NO;
            if (error != nullptr) {
                *error = makeTarError(2, @"Unexpected EOF inside tar header.");
            }
            break;
        }
        if (isAllZeroBlock(header)) {
            break;
        }

        uint8_t typeFlag = header[156];
        uint64_t entrySize = nextPAXSize >= 0 ? static_cast<uint64_t>(nextPAXSize)
                                              : parseOctal(header + 124, 12);

        NSString *entryName = nextPAXPath ?: nextLongName;
        if (entryName == nil) {
            NSString *namePart = extractHeaderString(header, 100);
            NSString *prefixPart = extractHeaderString(header + 345, 155);
            entryName = prefixPart.length > 0
                ? [NSString stringWithFormat:@"%@/%@", prefixPart, namePart]
                : namePart;
        }

        nextLongName = nil;
        nextPAXPath = nil;
        nextPAXSize = -1;

        uint64_t paddedRemainder = (512 - (entrySize % 512)) % 512;

        if (typeFlag == 'L' || typeFlag == 'x') {
            if (entrySize > 1024 * 1024) {
                success = NO;
                if (error != nullptr) {
                    *error = makeTarError(3, @"Metadata tar entry exceeds 1 MiB limit.");
                }
                break;
            }
            uint8_t *meta = static_cast<uint8_t *>(malloc(static_cast<size_t>(entrySize + 1)));
            if (meta == nullptr || !readExact(gz, meta, static_cast<size_t>(entrySize))) {
                free(meta);
                success = NO;
                if (error != nullptr) {
                    *error = makeTarError(4, @"Failed reading extended tar metadata.");
                }
                break;
            }
            meta[entrySize] = 0;
            if (typeFlag == 'L') {
                nextLongName = [[NSString alloc] initWithBytes:meta
                                                        length:static_cast<NSUInteger>(entrySize)
                                                      encoding:NSUTF8StringEncoding];
                nextLongName = [nextLongName stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\0"]];
            } else {
                parsePAXAttributes(meta, static_cast<size_t>(entrySize), &nextPAXPath, &nextPAXSize);
            }
            free(meta);
            if (!skipExact(gz, paddedRemainder)) {
                success = NO;
                break;
            }
            continue;
        }

        NSString *cleanRelative = nil;
        if (!sanitizeRelativePath(entryName, &cleanRelative)) {
            success = NO;
            if (error != nullptr) {
                *error = makeTarError(5, [NSString stringWithFormat:@"Unsafe path in tar archive: %@", entryName]);
            }
            break;
        }

        if (cleanRelative.length == 0 || typeFlag == '5') {
            if (cleanRelative.length > 0) {
                NSString *dirPath = [destinationDirectory stringByAppendingPathComponent:cleanRelative];
                if (![fm createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:error]) {
                    success = NO;
                    break;
                }
            }
            if (!skipExact(gz, entrySize + paddedRemainder)) {
                success = NO;
                break;
            }
            continue;
        }

        if (typeFlag == '0' || typeFlag == 0) {
            NSString *destPath = [destinationDirectory stringByAppendingPathComponent:cleanRelative];
            NSString *parentDir = [destPath stringByDeletingLastPathComponent];
            if (![fm createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:error]) {
                success = NO;
                break;
            }

            FILE *outFile = fopen(destPath.fileSystemRepresentation, "wb");
            if (outFile == nullptr) {
                success = NO;
                if (error != nullptr) {
                    *error = makeTarError(errno, [NSString stringWithFormat:@"Cannot create %@: %s", destPath, strerror(errno)]);
                }
                break;
            }

            uint8_t copyBuf[65536];
            uint64_t remaining = entrySize;
            while (remaining > 0) {
                size_t want = remaining > sizeof(copyBuf) ? sizeof(copyBuf) : static_cast<size_t>(remaining);
                if (!readExact(gz, copyBuf, want)) {
                    success = NO;
                    if (error != nullptr) {
                        *error = makeTarError(6, @"Truncated file payload inside tar archive.");
                    }
                    break;
                }
                if (fwrite(copyBuf, 1, want, outFile) != want) {
                    success = NO;
                    if (error != nullptr) {
                        *error = makeTarError(errno, [NSString stringWithFormat:@"Write error: %s", strerror(errno)]);
                    }
                    break;
                }
                remaining -= want;
                extractedBytes += want;
                if (progress != nil && (extractedBytes % (4 * 1024 * 1024) < want || remaining == 0)) {
                    progress(extractedBytes);
                }
            }
            fclose(outFile);
            if (!success) {
                break;
            }
            if (!skipExact(gz, paddedRemainder)) {
                success = NO;
                if (error != nullptr) {
                    *error = makeTarError(7, @"Failed skipping tar block padding.");
                }
                break;
            }
        } else {
            // Skip non-regular metadata/link entries safely.
            if (!skipExact(gz, entrySize + paddedRemainder)) {
                success = NO;
                break;
            }
        }
    }

    gzclose(gz);
    return success;
}

@end
