# Blockman GO Mod Menu — thiết kế

## Tóm tắt yêu cầu

- Client dạng dylib cho Blockman GO iOS, có một nút nổi để bật/tắt menu.
- Menu luôn về chính giữa mỗi lần mở, kể cả sau khi người dùng đã kéo menu đi chỗ khác.
- Menu kéo được, không chặn cảm ứng ngoài vùng menu/nút và không làm kẹt loading vào BedWar/SkyWar.
- Có **Infinite Jump** (tự spam nhảy để bay), cùng bộ chức năng mod hữu ích khác.
- Mã nguồn đẩy lên GitHub và build ra dylib bằng GitHub Actions.

Người dùng đã giao quyền tự chọn thêm chức năng và yêu cầu không hỏi duyệt. Thiết kế này là
quyết định tự chủ, ghi lại giả định để có thể sửa khi test trên máy thật.

## Giả định

- Bản game đích: Blockman GO 3.34.1 (2612.11.1), `BlockModsGameNewKit.framework`, arm64,
  UUID `8C4247DF-5D54-3CE2-8F5C-B7B8FAF883F5`. Nếu UUID khác, client không cài hook.
- Môi trường cài đặt cho phép ghi vùng code của tiến trình (TrollStore/TrollFools, thiết bị
  jailbreak, hoặc bản ký có quyền phù hợp). Nếu Dobby không hook được, client báo lỗi thay vì
  giả vờ bật chức năng.
- Game có thể là server-authoritative; các mod phía client có thể bị server kéo về vị trí cũ
  hoặc từ chối. Client không giả vờ đảm bảo thắng game hoặc bypass server.
- Không có thiết bị iOS thật trong phiên này. Build, kiểm tra tĩnh, kiểm tra offset và test
  hình học là bằng chứng tự động; hành vi trong game phải được coi là chưa test runtime.

## Quyết định thiết kế

| Vấn đề | Quyết định | Lý do |
|---|---|---|
| Giao diện | `UIWindow` riêng ở level thấp hơn alert, **không** gọi `makeKeyAndVisible`; override `hitTest:withEvent:` để trả `nil` ngoài menu/nút | Không tranh key window/bàn phím với game; chạm ngoài rơi xuống cửa sổ game |
| Vị trí menu | Lưu tâm menu; mỗi lần mở tính lại từ tâm vùng an toàn; khi kéo thì clamp vào vùng an toàn | Thỏa yêu cầu luôn về giữa mỗi lần bật/tắt, không thể kéo mất menu |
| Căn giữa | Hàm thuần trong `src/BKGeometry.h`, có test | Tách logic dễ test khỏi UIKit |
| Hook | Dobby inline hook, offset cố định đã đối chiếu IDA, kiểm tra UUID framework trước khi cài | Tên C++ không được export nên không thể dùng `dlsym`; UUID chặn patch nhầm build |
| Lỗi hook | Tất cả hook lõi phải thành công mới bật tính năng game; UI hiển thị trạng thái | Fail closed, không để công tắc "ma" |
| UI an toàn | Các view xuyên thấu chỉ tham gia hit-test khi chạm vào nút/menu; không thêm gesture recognizer toàn màn hình | Không chặn cảm ứng hoặc loading screen |
| Dữ liệu | Không mạng, không telemetry, không lưu thông tin đăng nhập | Giảm bề mặt tấn công |
| Game binary | Không đưa IPA (bản quyền game) lên repo công khai; chỉ đưa source, workflow, dylib và script đóng gói cục bộ | Tránh phát tán binary game không phép |
| Feature flags | Atomic; hook chỉ đọc, UI chỉ ghi | Giao diện và luồng tick game chạy khác thread |
| Hành vi lỗi | Hook kiểm tra con trỏ, kiểm tra hạn chế vận tốc; tính năng mặc định tắt | Hạn chế crash và giảm tác động khi người dùng không bật |

## Kiến trúc

```
BlockmanMenu.dylib
  BlockmanMenu.mm   constructor: cài hook sớm, lên lịch gắn overlay trên main queue
  BKClient.mm       dò load base, kiểm tra UUID, Dobby hooks, đọc/ghi cờ atomic
  BKOverlay.mm      BKPassThroughWindow -> BKMenuController -> menu/nút
  BKState.h         cờ, giá trị số, trạng thái hook
  BKGeometry.h      căn giữa và clamp thuần C++
  BKOverlay.h
```

### Hook và ngữ nghĩa

Tất cả RVA dưới đây tính từ base của `BlockModsGameNewKit` (image base 0 trong IDA):

| RVA | Hàm | Dùng cho |
|---|---|---|
| `0x15d46c` | `PlayerControl::tick` | Lấy `PlayerControl*`, entity local; auto jump, sync reach |
| `0x15f024` | `PlayerControl::jump` | Nhân vận tốc Y sau cú nhảy thật (High Jump) |
| `0x12f5b0` | `EntityClient::tryMove(this, dir, dir2, sprint, speed)` | Nhân tham số `speed` khi đúng main entity; ép `sprint=true` |
| `0x90a1f4` | `Entity::doHurt` | Gọi gốc; khi bật Anti-Knockback thì khôi phục 3 thành phần vận tốc (giữ hurt timer) |
| `0xcbbf0` | `RenderWorld::getFOVModifier` | Nhân FOV trả về theo `target/70` |
| `0xcbd6c` | `RenderWorld::hurtCemaraEffect` | Bỏ qua khi bật tắt rung camera |
| `0x1c854` | `Singleton<Blockman>::Instance` | Gọi trực tiếp để lấy singleton |
| `0x6c7be8` | `Blockman::setReachDistance` | Gọi trực tiếp; lưu/khôi phục `Blockman+0x1c0` |

Offset field đã đối chiếu từ Hex-Rays:

- `PlayerControl+72` = entity local (`EntityClientMainPlayer*`).
- `Entity+1384`, `+1388`, `+1392` = vector vận tốc (x, y, z).
- `Entity+1784` = 0.5f khởi tạo (nguồn vận tốc nhảy mặc định), dùng làm mốc boost an toàn.
- `Entity+1368` = `EntityConfig*`.
- `Blockman+448` = reach distance.

### Infinite Jump

Trong hook `PlayerControl::tick`, nếu bật cờ và đã quá 100 ms kể từ lần gọi trước, gọi trampoline
gốc của `PlayerControl::jump(self)`. Hàm gốc đặt vận tốc Y và các cờ nhảy; gọi lặp lại đủ nhanh
tạo lực nâng liên tục. Sau khi gọi, High Jump nhân vận tốc Y dương (nếu bật). Mọi giá trị được
clamp; lỗi/NaN bị bỏ qua. Hook `PlayerControl::jump` cũng áp dụng boost cho cú nhảy do người
dùng bấm.

### Các chức năng

- **Infinite Jump** — bật/tắt; spam nhảy 10 Hz để bay.
- **Tốc độ** — bật/tắt + slider 1.0–3.0×; nhân đối số speed trong `tryMove` chỉ với main entity.
- **Siêu nhảy** — bật/tắt + slider 1.0–2.5×; nhân vận tốc Y của cú nhảy chính.
- **Tự chạy nước rút** — bật/tắt; ép cờ sprint trong `tryMove`.
- **Tầm với** — bật/tắt + slider 3–12 m; lưu giá trị gốc của game và khôi phục khi tắt.
- **Chống đẩy lùi** — bật/tắt; vẫn gọi `Entity::doHurt` để giữ hurt timer/invulnerability,
  nhưng khôi phục vận tốc X/Y/Z trước cú gọi cho main entity (client-side).
- **Tắt rung camera** — bật/tắt; bỏ qua `hurtCemaraEffect`.
- **FOV** — bật/tắt + slider 70–110; nhân FOV trả về với hệ số `target/70`.
- **Hiện FPS** — bật/tắt; FPS của CADisplayLink hiển thị ở footer menu.
- **Phản hồi rung** — bật/tắt haptic UI.
- **Tắt tất cả** — đưa toàn bộ cờ gameplay về false; việc khôi phục reach xảy ra ở tick kế tiếp.

Không đưa các chức năng chưa có bằng chứng (god mode, fly/noclip, teleport, auto-win) vào menu
chỉ để cho đầy; đó là công tắc giả và có thể gây crash.

### Giao diện

- Nền menu tối, blur material, màu nhấn mint `#78F5B5`; chữ tiếng Việt; 3 tab.
- Nút nổi 56 pt, icon SF Symbol, kéo được trong vùng an toàn; chạm để mở/đóng.
- Mỗi lần mở: `menu.center = tâm vùng an toàn`. Khi kéo: chỉ kéo phần header; clamp để toàn bộ
  menu nằm trong vùng an toàn. Xoay màn hình: cập nhật kích thước; nếu menu đang mở thì căn giữa.
- Window overlay: `windowLevel = UIWindowLevelNormal + 500`, không key window. Root view và
  window override `hitTest` trả `nil` ngoài nút/menu. Ẩn window khi app không active.
- Không thêm view full-screen nào có `userInteractionEnabled=YES`; các card/chữ trong menu chỉ
  nhận chạm khi menu đang mở.
- Khi hook chưa sẵn sàng: menu vẫn mở được, các toggle gameplay bị disable; hiển thị lý do.

### Xử lý lỗi

- Không tìm thấy framework hoặc UUID lệch → không cài hook, thông báo.
- `DobbyHook` lỗi → đếm hook thành công; nếu `< 6`, không bật chức năng gameplay.
- Con trỏ entity/blockman null → bỏ qua chu kỳ đó.
- Giá trị số từ slider bị clamp; giá trị FPS/policy clamp khi dùng.

## Thử nghiệm

- `tests/geometry_test.cpp`: tâm vùng an toàn, clamp 4 cạnh, item lớn hơn vùng, recenter sau khi
  kéo. Chạy trên macOS runner bằng clang++ (và local bằng compiler host nếu có).
- `scripts/verify_offsets.py <BlockModsGameNewKit>`: kiểm tra UUID và 8 symbol/RVA trong Mach-O
  thật (dùng LIEF, chạy local; game binary không nằm trong repo).
- CI: build Dobby arm64 iOS, build dylib, chạy geometry test, upload artifact/release nightly.
- Kiểm tra IPA sau khi đóng gói local: file dylib, `LC_LOAD_DYLIB`, kiến trúc arm64.
- Chưa có: test runtime trong game trên iPhone thật.
