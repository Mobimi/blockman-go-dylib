#pragma once

#include <atomic>

namespace bk {

enum class Feature : int {
  InfiniteJump = 0,
  Speed,
  HighJump,
  AutoSprint,
  Reach,
  Fov,
  AntiKnockback,
  NoHurtCamera,
  ShowFps,
  Haptics,
  Count
};

enum class Value : int {
  Speed = 0,
  HighJump,
  Reach,
  Fov,
  Count
};

struct Settings {
  std::atomic<bool> infiniteJump{false};
  std::atomic<bool> speedEnabled{false};
  std::atomic<bool> highJumpEnabled{false};
  std::atomic<bool> autoSprint{false};
  std::atomic<bool> reachEnabled{false};
  std::atomic<bool> fovEnabled{false};
  std::atomic<bool> antiKnockback{false};
  std::atomic<bool> noHurtCamera{false};
  std::atomic<bool> showFps{false};
  std::atomic<bool> haptics{true};
  std::atomic<float> speedMultiplier{1.5f};
  std::atomic<float> highJumpMultiplier{1.6f};
  std::atomic<float> reachDistance{7.0f};
  std::atomic<float> fovTarget{90.0f};
};

struct RuntimeStatus {
  std::atomic<bool> versionOK{false};
  std::atomic<bool> coreReady{false};
  std::atomic<bool> fallbackMode{false};
  std::atomic<bool> fallbackPatched{false};
  std::atomic<int> hookCount{0};
  std::atomic<int> hookTotal{6};
};

extern Settings gSettings;
extern RuntimeStatus gStatus;
extern char gStatusMessage[160];

bool Flag(Feature feature);
void SetFlag(Feature feature, bool enabled);
float Number(Value value);
void SetNumber(Value value, float number);
float DefaultNumber(Value value);
bool FeatureNeedsHooks(Feature feature);
bool FeatureAvailable(Feature feature);
bool Ready();
const char *StatusMessage();
const char *Diagnostics();

void DisableGameplayFeatures();
void ResetValueDefaults();

}  // namespace bk

extern "C" void BKClientInstall(void);
extern "C" void BKEnsureFallbackPolling(void);
