// SPDX-License-Identifier: GPL-2.0-or-later

#import "FoxRuntimeBridge.h"
#include "KernariumRuntime.h"

#include <atomic>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <mutex>
#include <unistd.h>

@implementation FoxRuntimeBootConfig
@end

@implementation FoxRuntimeStatisticsSnapshot
@end

namespace {

std::mutex gSelectionMutex;
std::atomic<const kernarium_runtime_api *> gSelectedAPI{nullptr};
bool gSelectionAttempted = false;
bool gStderrTeeInstalled = false;

struct ConsoleCallbackState final {
  std::mutex mutex;
  FoxConsoleOutputBlock handler{nil};
};
ConsoleCallbackState &gConsoleState = *new ConsoleCallbackState;

struct RestartCallbackState final {
  std::mutex mutex;
  FoxRestartEventBlock handler{nil};
};
RestartCallbackState &gRestartState = *new RestartCallbackState;

void forwardConsoleOutput(void *, const void *buffer, size_t length) {
  if (buffer == nullptr || length == 0U) {
    return;
  }
  NSData *data = [NSData dataWithBytes:buffer length:length];
  FoxConsoleOutputBlock handler = nil;
  {
    std::lock_guard<std::mutex> lock(gConsoleState.mutex);
    handler = gConsoleState.handler;
  }
  if (handler == nil) {
    return;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    handler(data);
  });
}

void installStderrTeeOnce() {
  if (gStderrTeeInstalled) {
    return;
  }
  int originalStderr = dup(STDERR_FILENO);
  int pipeFds[2] = {-1, -1};
  if (originalStderr < 0 || pipe(pipeFds) != 0) {
    if (originalStderr >= 0) {
      close(originalStderr);
    }
    return;
  }
  if (dup2(pipeFds[1], STDERR_FILENO) < 0) {
    close(pipeFds[0]);
    close(pipeFds[1]);
    close(originalStderr);
    return;
  }
  close(pipeFds[1]);
  setvbuf(stderr, nullptr, _IONBF, 0);
  gStderrTeeInstalled = true;

  int readFd = pipeFds[0];
  NSThread *reader = [[NSThread alloc] initWithBlock:^{
    char buf[2048];
    while (true) {
      ssize_t count = read(readFd, buf, sizeof(buf));
      if (count <= 0) {
        break;
      }
      (void)write(originalStderr, buf, static_cast<size_t>(count));
      forwardConsoleOutput(nullptr, buf, static_cast<size_t>(count));
    }
    close(readFd);
    close(originalStderr);
  }];
  reader.name = @"com.lightfoxinteractive.FoxVM.stderr";
  [reader start];
}

void forwardRestartEvent(void *, uint32_t eventCode, uint32_t restartCount) {
  FoxRestartEventBlock handler = nil;
  {
    std::lock_guard<std::mutex> lock(gRestartState.mutex);
    handler = gRestartState.handler;
  }
  if (handler == nil) {
    return;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    handler(eventCode, restartCount);
  });
}

NSURL *_Nullable findAndroidRuntimeFramework() {
  NSURL *frameworksURL = NSBundle.mainBundle.privateFrameworksURL;
  if (frameworksURL == nil) {
    return nil;
  }
  NSArray<NSURL *> *contents = [NSFileManager.defaultManager
        contentsOfDirectoryAtURL:frameworksURL
      includingPropertiesForKeys:nil
                         options:NSDirectoryEnumerationSkipsHiddenFiles
                           error:nil];
  if (contents == nil) {
    return nil;
  }
  NSMutableArray<NSURL *> *matches = [NSMutableArray array];
  for (NSURL *candidate in contents) {
    NSString *name = candidate.lastPathComponent;
    if ([name hasPrefix:@"KRuntime_Android_"] &&
        [name hasSuffix:@"_4K.framework"]) {
      [matches addObject:candidate];
    }
  }
  [matches sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
    return [a.lastPathComponent compare:b.lastPathComponent];
  }];
  return matches.count == 1U ? matches.firstObject : nil;
}

bool isValidAndroidAPI(const kernarium_runtime_api *api) {
  return api != nullptr && api->abi_version == KERNARIUM_RUNTIME_API_VERSION &&
         api->struct_size >= sizeof(kernarium_runtime_api) &&
         api->guest_page_size == 4096U &&
         api->guest_flavor == KERNARIUM_RUNTIME_GUEST_ANDROID &&
         api->run != nullptr && api->request_stop != nullptr &&
         api->sync != nullptr && api->quiesce != nullptr &&
         api->resume != nullptr &&
         api->set_console_output_callback != nullptr &&
         api->set_gpu_hold != nullptr && api->set_restart_callback != nullptr &&
         api->read_statistics != nullptr && api->quiesce_resident != nullptr &&
         api->send_touch != nullptr && api->cancel_touch != nullptr &&
         api->send_key != nullptr && api->hold_gpu_when_idle != nullptr &&
         api->set_background_throttle != nullptr &&
         api->set_page_cache_trimming != nullptr &&
         api->set_android_display_edges != nullptr;
}

NSError *makeBridgeError(NSInteger code, NSString *message) {
  return [NSError errorWithDomain:@"com.lightfoxinteractive.FoxVM.RuntimeBridge"
                             code:code
                         userInfo:@{NSLocalizedDescriptionKey : message}];
}

} // namespace

@implementation FoxRuntimeBridge

+ (BOOL)isNativeFrameworkBundled {
  return findAndroidRuntimeFramework() != nil;
}

+ (nullable NSString *)bundledFrameworkName {
  return findAndroidRuntimeFramework().lastPathComponent;
}

+ (BOOL)selectAndroidRuntimeWithError:(NSError **)error {
  std::lock_guard<std::mutex> lock(gSelectionMutex);
  if (gSelectedAPI.load(std::memory_order_seq_cst) != nullptr) {
    return YES;
  }
  if (gSelectionAttempted) {
    if (error != nullptr) {
      *error =
          makeBridgeError(1, @"Previous native runtime load attempt failed.");
    }
    return NO;
  }
  gSelectionAttempted = true;
  installStderrTeeOnce();

  NSURL *frameworkURL = findAndroidRuntimeFramework();
  NSBundle *bundle = frameworkURL ? [NSBundle bundleWithURL:frameworkURL] : nil;
  NSString *executable = bundle.executablePath;
  if (executable == nil) {
    if (error != nullptr) {
      *error = makeBridgeError(
          2, @"KRuntime_Android_*_4K.framework is not embedded in this build.");
    }
    return NO;
  }

  dlerror();
  void *handle =
      dlopen(executable.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
  if (handle == nullptr) {
    const char *dlErr = dlerror();
    if (error != nullptr) {
      *error = makeBridgeError(
          3, [NSString stringWithFormat:@"dlopen failed: %s",
                                        dlErr ? dlErr : "unknown error"]);
    }
    return NO;
  }

  dlerror();
  void *sym = dlsym(handle, "kernarium_runtime_get_api_v28");
  const char *symErr = dlerror();
  if (sym == nullptr || symErr != nullptr) {
    (void)dlclose(handle);
    if (error != nullptr) {
      *error = makeBridgeError(
          4, [NSString
                 stringWithFormat:@"Missing kernarium_runtime_get_api_v28: %s",
                                  symErr ? symErr : "unknown error"]);
    }
    return NO;
  }

  const auto getter =
      reinterpret_cast<const kernarium_runtime_api *(*)(void)>(sym);
  const kernarium_runtime_api *api = getter();
  if (!isValidAndroidAPI(api)) {
    (void)dlclose(handle);
    if (error != nullptr) {
      *error = makeBridgeError(
          5,
          [NSString
              stringWithFormat:@"Runtime ABI mismatch (expected v%u, got v%u).",
                               KERNARIUM_RUNTIME_API_VERSION,
                               api ? api->abi_version : 0U]);
    }
    return NO;
  }

  {
    std::lock_guard<std::mutex> cLock(gConsoleState.mutex);
    api->set_console_output_callback(
        gConsoleState.handler ? forwardConsoleOutput : nullptr, nullptr);
  }
  {
    std::lock_guard<std::mutex> rLock(gRestartState.mutex);
    api->set_restart_callback(
        gRestartState.handler ? forwardRestartEvent : nullptr, nullptr);
  }
  gSelectedAPI.store(api, std::memory_order_seq_cst);
  return YES;
}

+ (void)setConsoleOutputHandler:(nullable FoxConsoleOutputBlock)handler {
  std::lock_guard<std::mutex> lock(gConsoleState.mutex);
  gConsoleState.handler = [handler copy];
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->set_console_output_callback(
        gConsoleState.handler ? forwardConsoleOutput : nullptr, nullptr);
  }
}

+ (void)setRestartHandler:(nullable FoxRestartEventBlock)handler {
  std::lock_guard<std::mutex> lock(gRestartState.mutex);
  gRestartState.handler = [handler copy];
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->set_restart_callback(
        gRestartState.handler ? forwardRestartEvent : nullptr, nullptr);
  }
}

+ (int32_t)runAndroidWithMetalView:(MTKView *)view
                            config:(FoxRuntimeBootConfig *)config {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }

  kernarium_runtime_boot boot{};
  boot.struct_size = static_cast<uint32_t>(sizeof(kernarium_runtime_boot));
  boot.width = config.width;
  boot.height = config.height;
  boot.dots_per_inch = config.dotsPerInch;
  boot.guest_memory_mib = config.guestMemoryMiB;
  boot.guest_processor_count = config.guestProcessorCount;
  boot.android_boot_mode = KERNARIUM_RUNTIME_ANDROID_BOOT_NORMAL;
  boot.auto_resize_guest = 1U;
  boot.android_data_disk_path = config.dataDiskPath.fileSystemRepresentation;
  boot.android_release_path =
      config.releaseDirectoryPath.fileSystemRepresentation;
  boot.android_data_gib = config.androidDataGiB;
  boot.gpu_budget_application_mib = config.gpuBudgetApplicationMiB;
  boot.gpu_budget_engine_mib = config.gpuBudgetEngineMiB;
  boot.gpu_budget_headroom_mib = config.gpuBudgetHeadroomMiB;
  boot.android_time_zone = config.timeZoneIdentifier.UTF8String;
  boot.session_record_path = config.sessionRecordPath.fileSystemRepresentation;
  boot.use_jit = config.engineMode;
  boot.android_camera_mode = KERNARIUM_RUNTIME_ANDROID_CAMERA_BLOCKED;
  boot.android_aot_disabled = config.disableAOT ? 1U : 0U;
  boot.android_display_edges = config.androidDisplayEdges.UTF8String;

  return static_cast<int32_t>(api->run(view, &boot));
}

+ (void)startAndroidAsyncWithMetalView:(MTKView *)view
                                config:(FoxRuntimeBootConfig *)config
                            completion:(FoxRuntimeExitBlock)completion {
  FoxRuntimeExitBlock copiedCompletion = [completion copy];
  NSThread *thread = [[NSThread alloc] initWithBlock:^{
    int32_t exitCode = [self runAndroidWithMetalView:view config:config];
    if (copiedCompletion != nil) {
      dispatch_async(dispatch_get_main_queue(), ^{
        copiedCompletion(exitCode);
      });
    }
  }];
  thread.name = @"com.lightfoxinteractive.FoxVM.runtime";
  thread.qualityOfService = NSQualityOfServiceUserInitiated;
  [thread start];
}

+ (void)requestStop {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->request_stop();
  }
}

+ (int32_t)syncGuest {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(api->sync(nullptr));
}

+ (int32_t)quiesceResident {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(api->quiesce_resident(nullptr));
}

+ (void)resume {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->resume();
  }
}

+ (int32_t)setGPUHold:(int32_t)held {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(api->set_gpu_hold(held));
}

+ (int32_t)holdGPUWhenIdleQuietMs:(uint32_t)quietMs limitMs:(uint32_t)limitMs {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  kernarium_runtime_gpu_idle_hold report{};
  report.struct_size = static_cast<uint32_t>(sizeof(report));
  return static_cast<int32_t>(api->hold_gpu_when_idle(quietMs, limitMs, &report));
}

+ (int32_t)setBackgroundThrottle:(BOOL)enabled {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(api->set_background_throttle(enabled ? 1 : 0));
}

+ (int32_t)setPageCacheTrimming:(BOOL)enabled {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(api->set_page_cache_trimming(enabled ? 1 : 0));
}

+ (int32_t)setAndroidDisplayEdges:(nullable NSString *)edges {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return -1;
  }
  return static_cast<int32_t>(
      api->set_android_display_edges(edges ? edges.UTF8String : nullptr));
}

+ (void)sendTouchSlot:(uint32_t)slot
                    x:(uint32_t)x
                    y:(uint32_t)y
              pressed:(BOOL)pressed {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->send_touch(slot, x, y, pressed ? 1 : 0);
  }
}

+ (void)cancelTouchSlot:(uint32_t)slot {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->cancel_touch(slot);
  }
}

+ (void)sendKeyCode:(uint16_t)code pressed:(BOOL)pressed {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api != nullptr) {
    api->send_key(code, pressed ? 1 : 0);
  }
}

+ (nullable FoxRuntimeStatisticsSnapshot *)readStatistics {
  const kernarium_runtime_api *api =
      gSelectedAPI.load(std::memory_order_seq_cst);
  if (api == nullptr) {
    return nil;
  }
  kernarium_runtime_statistics stats{};
  stats.struct_size =
      static_cast<uint32_t>(sizeof(kernarium_runtime_statistics));
  if (api->read_statistics(&stats) != 0) {
    return nil;
  }
  FoxRuntimeStatisticsSnapshot *snapshot =
      [[FoxRuntimeStatisticsSnapshot alloc] init];
  snapshot.processorCount = stats.processor_count;
  snapshot.bootIndex = stats.boot_index;
  snapshot.displayActive = stats.display_active;
  snapshot.timestampNs = stats.timestamp_ns;
  snapshot.processorTimeNs = stats.processor_time_ns;
  snapshot.presentedFrames = stats.presented_frames;
  snapshot.offeredFrames = stats.offered_frames;
  snapshot.memoryBytes = stats.memory_bytes;
  snapshot.memoryHeldBytes = stats.memory_held_bytes;
  snapshot.gpuMemoryBudgetBytes = stats.gpu_memory_budget_bytes;
  snapshot.gpuMemoryUsedBytes = stats.gpu_memory_used_bytes;
  snapshot.displayRefreshHz = stats.display_refresh_hz;
  return snapshot;
}

@end
