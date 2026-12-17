#import "BKState.h"

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/machine.h>

#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>

#include "dobby.h"

namespace bk {

Settings gSettings;
RuntimeStatus gStatus;
char gStatusMessage[160] = "Chưa khởi tạo";
char gDiagnostics[512] = "Chưa có chẩn đoán";

bool Flag(Feature feature) {
  switch (feature) {
    case Feature::InfiniteJump:
      return gSettings.infiniteJump.load(std::memory_order_relaxed);
    case Feature::Speed:
      return gSettings.speedEnabled.load(std::memory_order_relaxed);
    case Feature::HighJump:
      return gSettings.highJumpEnabled.load(std::memory_order_relaxed);
    case Feature::AutoSprint:
      return gSettings.autoSprint.load(std::memory_order_relaxed);
    case Feature::Reach:
      return gSettings.reachEnabled.load(std::memory_order_relaxed);
    case Feature::Fov:
      return gSettings.fovEnabled.load(std::memory_order_relaxed);
    case Feature::AntiKnockback:
      return gSettings.antiKnockback.load(std::memory_order_relaxed);
    case Feature::NoHurtCamera:
      return gSettings.noHurtCamera.load(std::memory_order_relaxed);
    case Feature::ShowFps:
      return gSettings.showFps.load(std::memory_order_relaxed);
    case Feature::Haptics:
      return gSettings.haptics.load(std::memory_order_relaxed);
    default:
      return false;
  }
}

void SetFlag(Feature feature, bool enabled) {
  switch (feature) {
    case Feature::InfiniteJump:
      gSettings.infiniteJump.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::Speed:
      gSettings.speedEnabled.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::HighJump:
      gSettings.highJumpEnabled.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::AutoSprint:
      gSettings.autoSprint.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::Reach:
      gSettings.reachEnabled.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::Fov:
      gSettings.fovEnabled.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::AntiKnockback:
      gSettings.antiKnockback.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::NoHurtCamera:
      gSettings.noHurtCamera.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::ShowFps:
      gSettings.showFps.store(enabled, std::memory_order_relaxed);
      break;
    case Feature::Haptics:
      gSettings.haptics.store(enabled, std::memory_order_relaxed);
      break;
    default:
      break;
  }
}

float DefaultNumber(Value value) {
  switch (value) {
    case Value::Speed:
      return 1.5f;
    case Value::HighJump:
      return 1.6f;
    case Value::Reach:
      return 7.0f;
    case Value::Fov:
      return 90.0f;
    default:
      return 0.0f;
  }
}

float Number(Value value) {
  switch (value) {
    case Value::Speed:
      return gSettings.speedMultiplier.load(std::memory_order_relaxed);
    case Value::HighJump:
      return gSettings.highJumpMultiplier.load(std::memory_order_relaxed);
    case Value::Reach:
      return gSettings.reachDistance.load(std::memory_order_relaxed);
    case Value::Fov:
      return gSettings.fovTarget.load(std::memory_order_relaxed);
    default:
      return 0.0f;
  }
}

void SetNumber(Value value, float number) {
  if (!std::isfinite(number)) return;
  switch (value) {
    case Value::Speed: {
      if (number < 1.0f) number = 1.0f;
      if (number > 3.0f) number = 3.0f;
      gSettings.speedMultiplier.store(number, std::memory_order_relaxed);
      break;
    }
    case Value::HighJump: {
      if (number < 1.0f) number = 1.0f;
      if (number > 2.5f) number = 2.5f;
      gSettings.highJumpMultiplier.store(number, std::memory_order_relaxed);
      break;
    }
    case Value::Reach: {
      if (number < 3.0f) number = 3.0f;
      if (number > 12.0f) number = 12.0f;
      gSettings.reachDistance.store(number, std::memory_order_relaxed);
      break;
    }
    case Value::Fov: {
      if (number < 70.0f) number = 70.0f;
      if (number > 110.0f) number = 110.0f;
      gSettings.fovTarget.store(number, std::memory_order_relaxed);
      break;
    }
    default:
      break;
  }
}

bool FeatureNeedsHooks(Feature feature) {
  return feature != Feature::ShowFps && feature != Feature::Haptics;
}

bool Ready() {
  return gStatus.coreReady.load(std::memory_order_relaxed) ||
         gStatus.fallbackMode.load(std::memory_order_relaxed);
}

bool FeatureAvailable(Feature feature) {
  if (feature == Feature::ShowFps || feature == Feature::Haptics) return true;
  if (gStatus.coreReady.load(std::memory_order_relaxed)) return true;
  if (!gStatus.fallbackMode.load(std::memory_order_relaxed)) return false;
  switch (feature) {
    case Feature::InfiniteJump:
    case Feature::Speed:
    case Feature::HighJump:
    case Feature::AutoSprint:
    case Feature::Reach:
      return true;
    default:
      return false;
  }
}

const char *StatusMessage() { return gStatusMessage; }

const char *Diagnostics() { return gDiagnostics; }

void DisableGameplayFeatures() {
  for (int i = 0; i < static_cast<int>(Feature::Haptics); ++i) {
    SetFlag(static_cast<Feature>(i), false);
  }
}

void ResetValueDefaults() {
  SetNumber(Value::Speed, DefaultNumber(Value::Speed));
  SetNumber(Value::HighJump, DefaultNumber(Value::HighJump));
  SetNumber(Value::Reach, DefaultNumber(Value::Reach));
  SetNumber(Value::Fov, DefaultNumber(Value::Fov));
}

}  // namespace bk

namespace {

// Blockman GO 3.34.1, BlockModsGameNewKit.framework (arm64).
constexpr uintptr_t kPlayerTickRVA = 0x15d46c;
constexpr uintptr_t kPlayerJumpRVA = 0x15f024;
constexpr uintptr_t kMainPlayerJumpRVA = 0x157cf0;
constexpr uintptr_t kTryMoveRVA = 0x12f5b0;
constexpr uintptr_t kDoHurtRVA = 0x90a1f4;
constexpr uintptr_t kFovModifierRVA = 0xcbbf0;
constexpr uintptr_t kHurtCameraRVA = 0xcbd6c;
constexpr uintptr_t kBlockmanInstanceRVA = 0x1c854;
constexpr uintptr_t kSetReachRVA = 0x6c7be8;
constexpr uintptr_t kMainPlayerVtableRVA = 0x1cf73a8;

constexpr size_t kPlayerControlEntityOffset = 72;
constexpr size_t kBlockmanMainPlayerOffset = 128;
constexpr size_t kPlayerControlInMainPlayerOffset = 3120;
constexpr size_t kEntityMotionXOffset = 1384;
constexpr size_t kEntityMotionYOffset = 1388;
constexpr size_t kEntityMotionZOffset = 1392;
constexpr size_t kBlockmanReachOffset = 448;
constexpr size_t kJumpVtableSlot = 106;
constexpr size_t kTryMoveVtableSlot = 109;
constexpr size_t kMainPlayerVtableBytes = 0x420;
constexpr size_t kMainPlayerVtableAddressPointOffset = 0x10;

constexpr uint8_t kTargetUUID[16] = {
    0x8c, 0x42, 0x47, 0xdf, 0x5d, 0x54, 0x3c, 0xe2,
    0x8f, 0x5c, 0xb7, 0xb8, 0xfa, 0xf8, 0x83, 0xf5};

constexpr int kHookTotal = 6;
constexpr double kAutoJumpIntervalSeconds = 0.10;
constexpr double kReachSyncIntervalSeconds = 0.25;
constexpr float kMaxBoostedJumpVelocity = 4.0f;
constexpr float kMaxMoveSpeedArgument = 6.0f;

using PlayerTickFn = void (*)(void *);
using PlayerJumpFn = bool (*)(void *);
using TryMoveFn = void (*)(void *, const void *, const void *, bool, float);
using PlayerControlJumpFn = bool (*)(void *);
using DoHurtFn = float (*)(void *, const void *, int);
using FovModifierFn = float (*)(void *, float, int);
using HurtCameraFn = void (*)(void *, float, void *);
using BlockmanInstanceFn = void *(*)(void);
using SetReachFn = void (*)(void *, float);

PlayerTickFn g_origPlayerTick = nullptr;
PlayerJumpFn g_origPlayerJump = nullptr;
TryMoveFn g_origTryMove = nullptr;
DoHurtFn g_origDoHurt = nullptr;
FovModifierFn g_origFovModifier = nullptr;
HurtCameraFn g_origHurtCamera = nullptr;
BlockmanInstanceFn g_blockmanInstance = nullptr;
SetReachFn g_setReachDistance = nullptr;

std::atomic<void *> g_mainEntity{nullptr};
std::atomic<bool> g_installAttempted{false};
std::atomic<bool> g_reachWasApplied{false};
std::mutex g_reachMutex;
float g_savedReach = 0.0f;
double g_lastReachApply = 0.0;
void *g_reachBlockman = nullptr;
std::atomic<double> g_lastAutoJump{0.0};

uintptr_t g_frameworkBase = 0;
TryMoveFn g_tryMoveDirect = nullptr;
PlayerControlJumpFn g_pcJumpDirect = nullptr;
void *g_fbShadowVtable = nullptr;
float g_fbLastVy = 0.0f;
std::atomic<bool> g_fbPollStarted{false};

bool bk_coreReady() {
  return bk::gStatus.coreReady.load(std::memory_order_relaxed);
}

uintptr_t bk_findNewKitImage() {
  const uint32_t count = _dyld_image_count();
  for (uint32_t i = 0; i < count; ++i) {
    const char *name = _dyld_get_image_name(i);
    if (name && std::strstr(name, "BlockModsGameNewKit.framework/BlockModsGameNewKit")) {
      return reinterpret_cast<uintptr_t>(_dyld_get_image_header(i));
    }
  }
  return 0;
}

bool bk_uuidMatches(uintptr_t base) {
  const auto *header = reinterpret_cast<const struct mach_header_64 *>(base);
  if (!header || header->magic != MH_MAGIC_64) return false;
  if (header->cputype != CPU_TYPE_ARM64) return false;

  const uint8_t *cursor = reinterpret_cast<const uint8_t *>(header + 1);
  for (uint32_t i = 0; i < header->ncmds; ++i) {
    const auto *command = reinterpret_cast<const struct load_command *>(cursor);
    if (command->cmdsize < sizeof(struct load_command)) return false;
    if (command->cmd == LC_UUID &&
        command->cmdsize >= sizeof(struct uuid_command)) {
      const auto *uuid = reinterpret_cast<const struct uuid_command *>(command);
      return std::memcmp(uuid->uuid, kTargetUUID, sizeof(kTargetUUID)) == 0;
    }
    cursor += command->cmdsize;
  }
  return false;
}

template <typename Fn>
bool bk_hook(void *target, void *replacement, Fn *originalOut) {
  void *origin = nullptr;
  if (DobbyHook(target, replacement, &origin) != 0 || origin == nullptr) {
    return false;
  }
  *originalOut = reinterpret_cast<Fn>(origin);
  return true;
}

// A canary on our own dylib page distinguishes "no permission to write code"
// from a relocation/trampoline problem on the game framework.
__attribute__((noinline)) int bk_canary(int value) {
  volatile int a = value;
  volatile int b = a * 3;
  volatile int c = b + 7;
  volatile int d = c ^ 0x55;
  volatile int e = d - a;
  volatile int f = e + b;
  volatile int g = f ^ c;
  volatile int h = g + d;
  return h;
}

__attribute__((noinline)) int bk_canary_replacement(int value) {
  asm volatile("" : "+r"(value));
  return value ^ 0x7ff;
}

__attribute__((noinline)) int bk_call_canary(int (*fn)(int), int value) {
  asm volatile("" : "+r"(fn));
  return fn(value);
}

void bk_boostJumpForEntity(void *entity) {
  if (!entity || !bk::Flag(bk::Feature::HighJump)) return;
  float *velocityY =
      reinterpret_cast<float *>(reinterpret_cast<uint8_t *>(entity) +
                                kEntityMotionYOffset);
  const float current = *velocityY;
  if (!std::isfinite(current) || current <= 0.0f) return;

  float multiplier = bk::Number(bk::Value::HighJump);
  if (!std::isfinite(multiplier) || multiplier < 1.0f) multiplier = 1.0f;
  if (multiplier > 2.5f) multiplier = 2.5f;

  float boosted = current * multiplier;
  if (!std::isfinite(boosted)) return;
  if (boosted > kMaxBoostedJumpVelocity) boosted = kMaxBoostedJumpVelocity;
  *velocityY = boosted;
}

void bk_applyJumpBoost(void *control, bool jumpResult) {
  if (!jumpResult || !control) return;
  void *entity =
      *reinterpret_cast<void **>(reinterpret_cast<uint8_t *>(control) +
                                 kPlayerControlEntityOffset);
  bk_boostJumpForEntity(entity);
}

bool bk_takeAutoJumpSlot(double now) {
  double previous = g_lastAutoJump.load(std::memory_order_relaxed);
  for (;;) {
    if (previous > 0.0 && now - previous < kAutoJumpIntervalSeconds) {
      return false;
    }
    if (g_lastAutoJump.compare_exchange_weak(previous, now,
                                             std::memory_order_relaxed)) {
      return true;
    }
  }
}

void bk_maybeAutoJump(void *control) {
  if (!bk::Flag(bk::Feature::InfiniteJump) || !g_origPlayerJump) return;
  if (!bk_takeAutoJumpSlot(CACurrentMediaTime())) return;
  const bool result = g_origPlayerJump(control);
  bk_applyJumpBoost(control, result);
}

void bk_applyReach() {
  if (!g_blockmanInstance || !g_setReachDistance) return;
  const bool enabled = bk::Flag(bk::Feature::Reach);
  if (!enabled && !g_reachWasApplied.load(std::memory_order_relaxed)) return;

  std::lock_guard<std::mutex> guard(g_reachMutex);
  void *blockman = g_blockmanInstance();
  if (!blockman) return;
  if (g_reachBlockman != blockman) {
    g_reachBlockman = blockman;
    g_reachWasApplied.store(false, std::memory_order_relaxed);
    g_savedReach = 0.0f;
    g_lastReachApply = 0.0;
  }

  if (enabled) {
    if (!g_reachWasApplied.load(std::memory_order_relaxed)) {
      g_reachWasApplied.store(true, std::memory_order_relaxed);
      g_savedReach = *reinterpret_cast<float *>(
          reinterpret_cast<uint8_t *>(blockman) + kBlockmanReachOffset);
      g_lastReachApply = 0.0;
    }
    const double now = CACurrentMediaTime();
    if (g_lastReachApply == 0.0 ||
        now - g_lastReachApply >= kReachSyncIntervalSeconds) {
      g_setReachDistance(blockman, bk::Number(bk::Value::Reach));
      g_lastReachApply = now;
    }
  } else {
    g_setReachDistance(blockman, g_savedReach);
    g_reachWasApplied.store(false, std::memory_order_relaxed);
    g_lastReachApply = 0.0;
  }
}

void *bk_resolveMainPlayer(void *fallbackEntity) {
  if (g_blockmanInstance) {
    void *blockman = g_blockmanInstance();
    if (blockman) {
      void *mainPlayer = *reinterpret_cast<void **>(
          reinterpret_cast<uint8_t *>(blockman) + kBlockmanMainPlayerOffset);
      if (mainPlayer) return mainPlayer;
    }
  }
  return fallbackEntity;
}

// Fallback for installations where inline code patching is blocked by code
// signing. Only the main player's writable vptr is redirected; all other
// entries (including the RTTI header) are copied verbatim.
void bk_fallbackTryMove(void *self, const void *direction,
                        const void *direction2, bool sprint, float speed) {
  if (self) {
    float *velocityY =
        reinterpret_cast<float *>(reinterpret_cast<uint8_t *>(self) +
                                  kEntityMotionYOffset);
    void *control = *reinterpret_cast<void **>(
        reinterpret_cast<uint8_t *>(self) + kPlayerControlInMainPlayerOffset);

    bool autoJumped = false;
    if (control && g_pcJumpDirect && bk::Flag(bk::Feature::InfiniteJump) &&
        bk_takeAutoJumpSlot(CACurrentMediaTime())) {
      const bool jumped = g_pcJumpDirect(control);
      if (jumped) {
        bk_boostJumpForEntity(self);
        autoJumped = true;
      }
    }
    if (!autoJumped && bk::Flag(bk::Feature::HighJump)) {
      const float current = *velocityY;
      if (std::isfinite(current) && current > 0.02f && g_fbLastVy <= 0.02f) {
        bk_boostJumpForEntity(self);
      }
    }
    g_fbLastVy = *velocityY;

    bk_applyReach();
    if (bk::Flag(bk::Feature::AutoSprint)) sprint = true;
    if (bk::Flag(bk::Feature::Speed) && std::isfinite(speed) && speed > 0.0f) {
      float scaled = speed * bk::Number(bk::Value::Speed);
      if (std::isfinite(scaled)) {
        if (scaled > kMaxMoveSpeedArgument) scaled = kMaxMoveSpeedArgument;
        speed = scaled;
      }
    }
  }
  if (g_tryMoveDirect) {
    g_tryMoveDirect(self, direction, direction2, sprint, speed);
  }
}

void bk_fallbackPoll(void) {
  if (!g_blockmanInstance || g_frameworkBase == 0) return;
  void *blockman = g_blockmanInstance();
  if (!blockman) return;
  void *mainPlayer = *reinterpret_cast<void **>(
      reinterpret_cast<uint8_t *>(blockman) + kBlockmanMainPlayerOffset);
  if (!mainPlayer) return;
  g_mainEntity.store(mainPlayer, std::memory_order_relaxed);

  void *currentVptr = *reinterpret_cast<void **>(mainPlayer);
  if (g_fbShadowVtable && currentVptr == g_fbShadowVtable) return;
  const uintptr_t expectedVptr = g_frameworkBase + kMainPlayerVtableRVA;
  if (reinterpret_cast<uintptr_t>(currentVptr) != expectedVptr) return;

  const auto *entries = reinterpret_cast<const uintptr_t *>(currentVptr);
  if (entries[kJumpVtableSlot] != g_frameworkBase + kMainPlayerJumpRVA) return;
  if (entries[kTryMoveVtableSlot] != g_frameworkBase + kTryMoveRVA) return;

  auto *block = static_cast<uintptr_t *>(std::malloc(kMainPlayerVtableBytes));
  if (!block) return;
  std::memcpy(block,
              reinterpret_cast<const void *>(expectedVptr -
                                             kMainPlayerVtableAddressPointOffset),
              kMainPlayerVtableBytes);
  auto *shadow = reinterpret_cast<uintptr_t *>(
      reinterpret_cast<uint8_t *>(block) + kMainPlayerVtableAddressPointOffset);
  shadow[kTryMoveVtableSlot] =
      reinterpret_cast<uintptr_t>(&bk_fallbackTryMove);

  g_fbShadowVtable = shadow;
  g_fbLastVy = 0.0f;
  __atomic_store_n(reinterpret_cast<uintptr_t *>(mainPlayer),
                   reinterpret_cast<uintptr_t>(shadow), __ATOMIC_RELEASE);
  bk::gStatus.fallbackPatched.store(true, std::memory_order_relaxed);
  NSLog(@"[BlockmanMenu] fallback player vtable installed");
}

void bk_startFallbackPolling(void) {
  if (g_fbPollStarted.exchange(true)) return;
  NSTimer *timer =
      [NSTimer timerWithTimeInterval:0.2
                              repeats:YES
                                block:^(NSTimer *timer) {
                                  (void)timer;
                                  bk_fallbackPoll();
                                }];
  [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
  bk_fallbackPoll();
}

void bk_playerTickHook(void *control) {
  if (!control || !g_origPlayerTick) return;

  void *entity =
      *reinterpret_cast<void **>(reinterpret_cast<uint8_t *>(control) +
                                 kPlayerControlEntityOffset);
  void *localEntity = bk_resolveMainPlayer(entity);
  g_mainEntity.store(localEntity, std::memory_order_relaxed);

  if (entity && entity == localEntity && bk_coreReady()) {
    bk_applyReach();
    bk_maybeAutoJump(control);
  }

  g_origPlayerTick(control);
}

bool bk_playerJumpHook(void *control) {
  if (!control || !g_origPlayerJump) return false;
  const bool result = g_origPlayerJump(control);
  if (bk_coreReady()) bk_applyJumpBoost(control, result);
  return result;
}

void bk_tryMoveHook(void *self, const void *direction, const void *direction2,
                    bool sprint, float speed) {
  void *mainEntity = g_mainEntity.load(std::memory_order_relaxed);
  if (self && self == mainEntity && bk_coreReady()) {
    if (bk::Flag(bk::Feature::AutoSprint)) sprint = true;
    if (bk::Flag(bk::Feature::Speed) && std::isfinite(speed) && speed > 0.0f) {
      float scaled = speed * bk::Number(bk::Value::Speed);
      if (std::isfinite(scaled)) {
        if (scaled > kMaxMoveSpeedArgument) scaled = kMaxMoveSpeedArgument;
        speed = scaled;
      }
    }
  }
  if (g_origTryMove) g_origTryMove(self, direction, direction2, sprint, speed);
}

float bk_doHurtHook(void *self, const void *direction, int hurtTicks) {
  if (!self || !g_origDoHurt) return 0.0f;

  const bool protect = self == g_mainEntity.load(std::memory_order_relaxed) &&
                       bk_coreReady() &&
                       bk::Flag(bk::Feature::AntiKnockback);
  float savedX = 0.0f;
  float savedY = 0.0f;
  float savedZ = 0.0f;
  if (protect) {
    auto *base = reinterpret_cast<uint8_t *>(self);
    savedX = *reinterpret_cast<float *>(base + kEntityMotionXOffset);
    savedY = *reinterpret_cast<float *>(base + kEntityMotionYOffset);
    savedZ = *reinterpret_cast<float *>(base + kEntityMotionZOffset);
  }

  const float result = g_origDoHurt(self, direction, hurtTicks);
  if (protect) {
    // Preserve hurt timing, invulnerability and other state; only undo the
    // knockback velocity that doHurt wrote.
    auto *base = reinterpret_cast<uint8_t *>(self);
    *reinterpret_cast<float *>(base + kEntityMotionXOffset) = savedX;
    *reinterpret_cast<float *>(base + kEntityMotionYOffset) = savedY;
    *reinterpret_cast<float *>(base + kEntityMotionZOffset) = savedZ;
  }
  return result;
}

float bk_fovModifierHook(void *self, float partial, int flag) {
  if (bk_coreReady() && bk::Flag(bk::Feature::Fov)) {
    const float target = bk::Number(bk::Value::Fov);
    if (target >= 70.0f && target <= 110.0f) return target;
  }
  if (!g_origFovModifier) return 70.0f;
  return g_origFovModifier(self, partial, flag);
}

void bk_hurtCameraHook(void *self, float partial, void *matrix) {
  if (bk_coreReady() && bk::Flag(bk::Feature::NoHurtCamera)) return;
  if (g_origHurtCamera) g_origHurtCamera(self, partial, matrix);
}

void bk_setMessage(const char *text) {
  std::snprintf(bk::gStatusMessage, sizeof(bk::gStatusMessage), "%s", text);
}

int bk_probeCodeWrite(uintptr_t address) {
  vm_size_t pageSize = 0;
  if (host_page_size(mach_host_self(), &pageSize) != KERN_SUCCESS ||
      pageSize == 0) {
    pageSize = 4096;
  }
  const vm_address_t page = static_cast<vm_address_t>(
      address & ~(static_cast<uintptr_t>(pageSize) - 1));
  kern_return_t kr = vm_protect(mach_task_self(), page, pageSize, false,
                                VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
  if (kr == KERN_SUCCESS) {
    vm_protect(mach_task_self(), page, pageSize, false,
               VM_PROT_READ | VM_PROT_EXECUTE);
  }
  return static_cast<int>(kr);
}

void bk_setDiagnostics(const char *stage, int hookOk, int probeKr,
                       int canaryRc, int canaryCallOk) {
  NSString *osVersion =
      [[NSProcessInfo processInfo] operatingSystemVersionString];
  const char *os = osVersion ? osVersion.UTF8String : "?";
  const char *reason = probeKr >= 0 ? mach_error_string(probeKr) : "?";
  std::snprintf(
      bk::gDiagnostics, sizeof(bk::gDiagnostics),
      "Kết quả: %d/6 hook · %s\n"
      "iOS: %s\n"
      "vm_protect RW|COPY: %d (%s)\n"
      "Dobby self-test: return=%d · hook_ok=%d",
      hookOk, stage, os, probeKr, reason, canaryRc, canaryCallOk);
}

}  // namespace

extern "C" void BKClientInstall(void) {
  if (g_installAttempted.exchange(true)) return;

  const uintptr_t base = bk_findNewKitImage();
  if (!base) {
    bk_setMessage("Không tìm thấy BlockModsGameNewKit");
    bk_setDiagnostics("không tìm thấy framework", 0, -1, -1, 0);
    NSLog(@"[BlockmanMenu] BlockModsGameNewKit is not loaded");
    return;
  }

  if (!bk_uuidMatches(base)) {
    bk_setMessage("Chưa hỗ trợ bản game này (cần 3.34.1)");
    bk_setDiagnostics("sai UUID framework", 0, -1, -1, 0);
    NSLog(@"[BlockmanMenu] BlockModsGameNewKit build mismatch; hooks skipped");
    return;
  }

  bk::gStatus.versionOK.store(true, std::memory_order_relaxed);
  bk::gStatus.hookTotal.store(kHookTotal, std::memory_order_relaxed);
  g_blockmanInstance =
      reinterpret_cast<BlockmanInstanceFn>(base + kBlockmanInstanceRVA);
  g_setReachDistance =
      reinterpret_cast<SetReachFn>(base + kSetReachRVA);
  g_frameworkBase = base;
  g_tryMoveDirect = reinterpret_cast<TryMoveFn>(base + kTryMoveRVA);
  g_pcJumpDirect = reinterpret_cast<PlayerControlJumpFn>(base + kPlayerJumpRVA);

  const int probeKr = bk_probeCodeWrite(base + kPlayerTickRVA);
  void *canaryOrigin = nullptr;
  const int canaryRc =
      DobbyHook(reinterpret_cast<void *>(&bk_canary),
                reinterpret_cast<void *>(&bk_canary_replacement),
                &canaryOrigin);
  const int canaryCallOk =
      canaryRc == 0 &&
              bk_call_canary(&bk_canary, 0x1234) == (0x1234 ^ 0x7ff)
          ? 1
          : 0;

  int ok = 0;
  const char *firstMissing = nullptr;
  if (bk_hook(reinterpret_cast<void *>(base + kPlayerTickRVA),
              reinterpret_cast<void *>(&bk_playerTickHook),
              &g_origPlayerTick)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "PlayerControl::tick";
  }
  if (bk_hook(reinterpret_cast<void *>(base + kPlayerJumpRVA),
              reinterpret_cast<void *>(&bk_playerJumpHook),
              &g_origPlayerJump)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "PlayerControl::jump";
  }
  if (bk_hook(reinterpret_cast<void *>(base + kTryMoveRVA),
              reinterpret_cast<void *>(&bk_tryMoveHook), &g_origTryMove)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "EntityClient::tryMove";
  }
  if (bk_hook(reinterpret_cast<void *>(base + kDoHurtRVA),
              reinterpret_cast<void *>(&bk_doHurtHook), &g_origDoHurt)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "Entity::doHurt";
  }
  if (bk_hook(reinterpret_cast<void *>(base + kFovModifierRVA),
              reinterpret_cast<void *>(&bk_fovModifierHook),
              &g_origFovModifier)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "RenderWorld::getFOVModifier";
  }
  if (bk_hook(reinterpret_cast<void *>(base + kHurtCameraRVA),
              reinterpret_cast<void *>(&bk_hurtCameraHook),
              &g_origHurtCamera)) {
    ++ok;
  } else if (!firstMissing) {
    firstMissing = "RenderWorld::hurtCemaraEffect";
  }

  bk::gStatus.hookCount.store(ok, std::memory_order_relaxed);
  const bool ready = ok == kHookTotal;
  bk::gStatus.coreReady.store(ready, std::memory_order_relaxed);
  if (!ready) {
    bk::gStatus.fallbackMode.store(true, std::memory_order_relaxed);
    bk_startFallbackPolling();
  }
  if (ready) {
    bk_setMessage("Sẵn sàng");
  } else if (firstMissing) {
    std::snprintf(bk::gStatusMessage, sizeof(bk::gStatusMessage),
                  "Không hook được: %s", firstMissing);
  } else {
    bk_setMessage("Không hook được engine game");
  }
  bk_setDiagnostics(ready ? "sẵn sàng" : "chế độ dự phòng", ok, probeKr,
                    canaryRc, canaryCallOk);

  NSLog(@"[BlockmanMenu] hooks %d/%d, core=%@, message=%s", ok, kHookTotal,
        ready ? @"ready" : @"blocked", bk::gStatusMessage);
}
