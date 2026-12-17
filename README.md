# Blockman GO Mod Menu (iOS dylib)

Client mod menu cho **Blockman GO 3.34.1 (2612.11.1)** trên iOS arm64. Repo chứa mã nguồn dylib,
workflow GitHub Actions để build, và script đóng gói IPA từ file game có sẵn trên máy bạn.
Không có file IPA của game trong repo.

- Build tự động: [GitHub Actions](https://github.com/Mobimi/blockman-go-dylib/actions)
- Tải bản mới nhất: [release nightly](https://github.com/Mobimi/blockman-go-dylib/releases/tag/nightly)
- Thiết kế & quyết định: [docs/DESIGN.md](docs/DESIGN.md)

## Chức năng

| Tab | Chức năng | Mô tả |
|---|---|---|
| Di chuyển | **Infinite Jump** | Bật là tự spam nhảy 10 lần/giây; giữ nhân vật bay lên liên tục |
| Di chuyển | Tốc độ | Nhân tốc độ di chuyển client (1.0–3.0×) |
| Di chuyển | Siêu nhảy | Nhân lực bật nhảy (1.0–2.5×), kết hợp Infinite Jump để bay cao |
| Di chuyển | Tự chạy nước rút | Ép cờ sprint trong `tryMove` |
| Hỗ trợ | Tầm với | Kéo dài reach (3–12 m), lưu và khôi phục giá trị gốc khi tắt |
| Hỗ trợ | Góc nhìn (FOV) | Đặt FOV 70–110° |
| Hỗ trợ | Chống đẩy lùi | Bỏ hiệu ứng/lực đẩy phía client khi trúng đòn |
| Hỗ trợ | Tắt rung camera | Không giật camera khi nhân vật bị thương |
| Khác | Hiện FPS | FPS hiển thị ở chân menu |
| Khác | Phản hồi rung | Haptic UI |

Thêm nút **Tắt tất cả** trong menu.

## Giao diện & an toàn cảm ứng

- Nút nổi 56 pt ở góc phải dưới; chạm để mở/đóng menu, kéo để dời nút.
- **Mỗi lần mở, menu luôn được căn giữa vùng an toàn**, kể cả trước đó bạn đã kéo nó đi đâu.
- Kéo phần tiêu đề để dời menu; menu luôn được clamp bên trong vùng an toàn.
- Overlay nằm trong `UIWindow` riêng ở level 500, **không bao giờ trở thành key window**.
- `hitTest:withEvent:` của window và root view trả `nil` ngoài nút/menu. Mọi cú chạm ngoài vùng
  menu rơi xuống cửa sổ game, nên không chặn cảm ứng khi loading hay lúc chơi.
- Các chức năng game mặc định tắt; hook chỉ được bật khi toàn bộ 6 hook lõi cài thành công.
- Không có mạng, không telemetry, không lưu tài khoản.

## Cài đặt

Client cần ghi được vùng code của tiến trình (TrollStore/TrollFools, jailbreak, hoặc bản ký có
quyền phù hợp). Nếu `DobbyHook` thất bại, menu vẫn mở nhưng báo *Chưa kết nối* và khoá các
công tắc game — không có công tắc giả.

### Cách A — dùng IPA đã chèn dylib

1. Tải/copy file IPA đã đóng gói (file local do script tạo, **không** nằm trong repo).
2. **Ký lại toàn bộ IPA** bằng Sideloadly/AltStore/Esign trên máy bạn. File xuất ra là bản
   unsigned vì dylib đã thêm `LC_LOAD_DYLIB` và chữ ký cũ đã bị bỏ.
3. Cài lên máy và mở menu bằng nút nổi.

### Cách B — tự đóng gói

```bash
python -m pip install lief
python scripts/package_ipa.py \
  --ipa "/duong/dan/BlockmanGO.ipa" \
  --dylib dist/BlockmanMenu.dylib \
  --out dist/BlockmanGO-3.34.1-ModMenu-unsigned.ipa

python scripts/verify_ipa.py dist/BlockmanGO-3.34.1-ModMenu-unsigned.ipa
```

Script kiểm tra đúng version 3.34.1 + UUID của `BlockModsGameNewKit`, chèn
`@executable_path/Frameworks/BlockmanMenu.dylib`, rồi xác nhận lại load command.

## Build

Yêu cầu: macOS có Xcode (iPhoneOS SDK), CMake, Python 3, `clang++`; hoặc chỉ cần push lên
GitHub để workflow `macos-15` làm hết.

```bash
git submodule update --init --recursive
bash scripts/build.sh
```

Script sẽ:

1. Chạy test hình học menu (`tests/geometry_test.cpp`).
2. Build Dobby static cho iOS arm64 (`third_party/Dobby`, commit `5dfc854`).
3. Build `dist/BlockmanMenu.dylib`, ad-hoc codesign và in SHA-256.

Workflow `.github/workflows/build.yml` upload artifact `BlockmanMenu-dylib`; mỗi push lên
`main` còn cập nhật asset ở release `nightly`. Đây là dylib ad-hoc, không phải bản ký để cài
trực tiếp.

## Kiểm tra offset trước khi dùng build mới

Offsets được khoá theo đúng binary. Script đọc UUID + 8 symbol từ Mach-O thật:

```bash
python -m pip install lief
python scripts/verify_offsets.py \
  "/duong/dan/BlockModsGameNewKit.framework/BlockModsGameNewKit"
```

Kỳ vọng `OK: 8 offsets match Blockman GO 3.34.1`. Nếu game cập nhật, script sẽ fail; cần cập
nhật lại RVA/UUID trong `src/BKClient.mm`, `scripts/verify_offsets.py` và `scripts/package_ipa.py`
(và đối chiếu lại bằng IDA trước khi phát hành).

## Trạng thái kiểm chứng

- Test căn giữa/clamp/recenter: pass trên host và trong GitHub Actions.
- Đối chiếu UUID + 8 RVA với binary game 3.34.1: pass (`scripts/verify_offsets.py`).
- GitHub Actions (`build`, macOS 15 / Xcode 16.4): **success** — build Dobby + dylib, test,
  upload artifact và cập nhật release `nightly`.
- Dylib tải về từ release: Mach-O 64-bit arm64 `MH_DYLIB`, đã ad-hoc codesign, link UIKit /
  Foundation / QuartzCore / CoreGraphics; `__init_offsets` có constructor `BKMenuEntry`.
- Đóng gói IPA thật + `scripts/verify_ipa.py`: pass toàn bộ (dylib, load command, version, UUID).
- **Chưa test runtime trong game trên iPhone thật** trong phiên này (không có quyền truy cập
  thiết bị trong phiên). Cần test checklist bên dưới trước khi coi là hoàn thiện runtime.

### Checklist test trên máy thật

- [ ] Mở app, thấy nút nổi; chạm nút → menu mở giữa màn hình.
- [ ] Kéo tiêu đề sang góc; tắt mở lại → menu vẫn về giữa.
- [ ] Xoay ngang/dọc → menu vẫn nằm trong màn hình và căn giữa khi đang mở.
- [ ] Chạm ra ngoài menu → game vẫn nhận cảm ứng (cử động, đánh, đặt block).
- [ ] Loading vào BedWar/SkyWar → vẫn qua được, không bị chặn cảm ứng.
- [ ] Vào trận, bật **Infinite Jump** → nhân vật tự nhảy liên tục và bay lên.
- [ ] Bật **Siêu nhảy** + Infinite Jump → độ cao tăng.
- [ ] Bật **Tốc độ** → di chuyển nhanh hơn; tắt → bình thường.
- [ ] Bật **Tầm với** → tương tác xa hơn; tắt → giá trị cũ quay lại.
- [ ] **Chống đẩy lùi** / **Tắt rung camera** / **FOV** phản hồi đúng.
- [ ] Nếu footer báo *Chưa kết nối*: kiểm tra build/UUID 3.34.1 và quyền ghi code khi ký.

## Lưu ý

- Game nhiều chế độ có server authoritative. Tốc độ, nhảy, reach, FOV… là thay đổi phía client;
  server có thể kéo vị trí về hoặc từ chối, và dùng mod có thể vi phạm điều khoản game / bị ban.
  Dùng tài khoản test và tự chịu rủi ro.
- Không có chức năng phá hoại server, đánh cắp tài khoản, hay fake “god mode/auto win”.
- Dobby là dự án bên thứ ba (Apache-2.0), được ghim ở `third_party/Dobby`.
