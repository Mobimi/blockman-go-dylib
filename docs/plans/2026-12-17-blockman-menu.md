# Blockman GO Mod Menu Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Giao client dylib iOS cho Blockman GO 3.34.1 với nút nổi, menu kéo được luôn về giữa mỗi lần mở, Infinite Jump và bộ chức năng client-side, build được trên GitHub Actions.

**Architecture:** Dylib ObjC++ chạy constructor để xác minh `BlockModsGameNewKit` (UUID) và cài Dobby inline hook. Bộ điều khiển UIKit riêng nằm trong `UIWindow` xuyên thấu, không key, nên không chặn cảm ứng/loading. Logic căn giữa/clamp nằm trong header thuần C++ có test.

**Tech Stack:** arm64 iOS clang++ (Xcode SDK), Objective-C++/UIKit/QuartzCore, Dobby (git submodule), LIEF cho script offset/đóng gói, GitHub Actions `macos-15`.

---

### Task 1: Hình học menu (test trước)

**Files:**
- Test: `tests/geometry_test.cpp`
- Create: `src/BKGeometry.h`

**Step 1:** Viết test cho center, clamp 4 cạnh, item lớn hơn bounds, recenter sau khi kéo.

**Step 2:** Chạy test trước khi có `BKGeometry.h`; xác nhận fail.

Run: `clang++ -std=c++17 -Wall -Wextra -Werror -I src tests/geometry_test.cpp -o build/geometry_test && ./build/geometry_test`
Expected: FAIL do thiếu header.

**Step 3:** Viết `BKGeometry.h` với `CenteredRect`, `RectCenteredAt`, `CenterOf`, `ClampRect`.

**Step 4:** Chạy lại; expected PASS toàn bộ.

### Task 2: Trạng thái + hook runtime

**Files:**
- Create: `src/BKState.h`, `src/BKClient.mm`
- Read: `src/BKGeometry.h`

**Step 1:** Định nghĩa cờ atomic, giá trị số, trạng thái hook.
**Step 2:** Thêm dò base, kiểm tra `LC_UUID`, cài 6 hook Dobby với trampoline gốc; thêm gọi trực tiếp Instance/setReach.
**Step 3:** Cài logic: auto jump 10 Hz, jump boost, speed/sprint, anti-knockback, FOV, tắt rung camera, reach lưu/khôi phục.
**Step 4:** `scripts/verify_offsets.py` đối chiếu UUID + 8 RVA với Mach-O thật; chạy local.

### Task 3: Overlay UIKit xuyên thấu

**Files:**
- Create: `src/BKOverlay.h`, `src/BKOverlay.mm`, `src/BlockmanMenu.mm`

**Step 1:** `BKPassThroughWindow` + root view override hitTest; không key window, level 500.
**Step 2:** `BKOverlayManager` gắn vào scene active, theo dõi app active/background, không chặn cảm ứng.
**Step 3:** `BKMenuController` dựng nút nổi, menu 3 tab, công tắc/slider, footer FPS/hook, Tắt tất cả.
**Step 4:** Mỗi lần `showMenu` gọi recenter; header drag clamp; resize/xoay cập nhật; nút draggable.
**Step 5:** Trạng thái hook chưa sẵn sàng → disable gameplay controls + thông báo.

### Task 4: Build + CI + đóng gói

**Files:**
- Create: `.gitmodules`, `third_party/Dobby` (submodule)
- Create: `scripts/build.sh`, `scripts/verify_offsets.py`, `scripts/package_ipa.py`, `scripts/verify_ipa.py`
- Create: `.github/workflows/build.yml`
- Create: `.gitignore`, `README.md`

**Step 1:** Thêm Dobby submodule, build static lib iOS arm64 bằng CMake.
**Step 2:** `scripts/build.sh`: geometry test + build Dobby + build `dist/BlockmanMenu.dylib` + ad-hoc codesign.
**Step 3:** Workflow: checkout submodule, build, test, upload artifact; release `nightly` khi push main.
**Step 4:** Push commit; theo dõi Actions; sửa tới khi xanh; tải dylib và kiểm tra Mach-O arm64.
**Step 5:** Chạy `package_ipa.py` với IPA local; kiểm tra IPA bằng `verify_ipa.py`.

### Task 5: Kiểm chứng cuối

- Geometry test xanh trên CI.
- Build dylib xanh, artifact/release tải được, `file`/LIEF báo arm64 Mach-O dylib.
- `verify_offsets.py` xanh trên binary gốc.
- `verify_ipa.py` xanh trên IPA đã đóng gói.
- Ghi rõ chưa test runtime trên thiết bị; hướng dẫn checklist test tay trong README.
