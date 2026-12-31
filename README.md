# XeDap Guard v4.1 – Báo mất xe đạp qua Bluetooth (ESP32-C3), bật/tắt bằng công tắc

ESP32-C3 gắn trên xe đạp phát Bluetooth. Điện thoại kết nối và **báo động khi xe bị rung, ra xa hoặc mất kết nối**.
Mạch **không có đèn, không có còi** (để trong hộp kín chống nước). Bật/tắt bằng **công tắc** ngắt điện hoàn toàn.

```
firmware/XeDap/XeDap.ino   Firmware (nạp bản này)
firmware/XeGuard/XeGuard.ino  Bản cũ XeGuard v1.0, chỉ để tham khảo (không nạp)
xedap.html                 Trang web điện thoại (GitHub Pages)
manifest.json, icon-*.png  Để cài trang web như ứng dụng trên điện thoại
diagrams/xedap-so-do-noi-day.svg (.png)  Sơ đồ nối dây
app/                       App Android "Hành Trình" (Flutter): ghi hành trình + canh xe
```

## Phần cứng

| Linh kiện | Ghi chú |
|---|---|
| ESP32-C3 SuperMini | Gỡ đèn đỏ trên mạch (gần cổng USB) để lúc ngủ đỡ tốn pin. Đèn xanh (IO8) firmware tự tắt |
| 4 viên pin sạc **NiMH 1.2V** (AA, nên loại ít tự xả như Eneloop) + đế 4 viên | Tháo ra sạc rời. **KHÔNG dùng pin kiềm 1.5V** (4 viên = 6.4V, hỏng mạch). Hoặc dùng **pin 5V qua cổng USB** – xem mục bên dưới |
| Công tắc bật/tắt (loại gạt nhỏ, chịu ≥ 0.5 A) | Nối tiếp dây Pin (+). **Giấu kín** (trong hộp, dưới yên) để kẻ trộm không tắt được; gắn ngoài hộp thì chọn loại **chống nước** (có nắp cao su) |
| 3 điện trở 220k | Đo % pin (cầu chia 1/3) |
| MPU-6050 (bo GY-521 / SY-151; chip MPU-6500 cũng được) | Cảm biến rung. Gỡ đèn LED trên bo. **Nhớ hàn hàng chân** |
| Hộp nhựa kín | Không dùng hộp kim loại (chặn Bluetooth). Gắn chặt hộp vào khung xe |

## Nối dây – mọi dây ở hàng chân trái (5V GND 3V3 IO4 IO3 IO2 IO1 IO0)

![Sơ đồ nối dây](diagrams/xedap-so-do-noi-day.svg)

Nhìn mặt có linh kiện, cổng USB hướng lên. **Hàng chân phải không hàn gì.**

| Từ | Đến chân ESP32-C3 |
|---|---|
| Pin (+) → **công tắc** → | **5V** |
| Pin (−) | **GND** |
| MPU VCC | **3V3** |
| MPU GND | **GND** |
| MPU SCL | **IO4** |
| MPU SDA | **IO3** |
| Điểm giữa cầu chia | **IO0** |
| MPU INT, XDA, XCL, AD0 – chân IO1, IO2 | Bỏ trống |

```
Pin (+) ── công tắc ──┬────────────── 5V
                    220k (R1)
                    220k (R2)
                      ├────────────── IO0
                    220k (R3)
Pin (−) ──────────────┴────────────── GND
```

- **Nối pin vào chân 5V, KHÔNG nối vào 3V3.**
- **Cầu chia nối SAU công tắc** (phía chân 5V). Nối trước công tắc thì tắt công tắc cầu chia vẫn hao pin và đẩy điện vào IO0 khi mạch tắt.
- **Tắt công tắc trước khi cắm USB** để nạp code (hoặc tháo pin).
- Ép chặt bo MPU-6050 vào đáy hộp để cảm nhận đúng rung của xe.
- Mạch bản v3 có dây **MPU INT → IO1** (để lắc xe đánh thức): từ bản v4.0 không dùng nữa, để nguyên cũng không sao.

### Dùng pin 5V (sạc dự phòng, pin bơm xe) thay cho 4 pin NiMH

- Cắm **cáp USB vào cổng USB-C của ESP32**. Công tắc ngắt một dây của pin. Không nối gì vào chân 5V nữa.
- **Chỉ dùng cổng USB 5V.** KHÔNG nối vào cổng 12V hay kẹp bình của bộ kích điện xe máy – cháy mạch ngay.
- Chọn loại pin **không tự tắt** khi dòng nhỏ: mạch chỉ dùng ~20 mA, nhiều sạc dự phòng tự ngắt ở dòng này → điện thoại báo "Mất kết nối" giả.
  Thử: bật canh, để yên 15–20 phút xem có mất kết nối không.
- Cầu chia đo pin không bắt buộc. Lắp thì trang đo được điện áp, nhưng chỉ **~4,5–4,8V dù pin đầy**: trên mạch SuperMini có đi-ốt giữa cổng USB và chân 5V, sụt ~0,2–0,5V (thay đổi theo dây cáp, lúc phát Bluetooth). Dưới 5V là bình thường.
- Trên trang web: **⚙️ Cài đặt → Loại nguồn trên xe → Pin 5V qua USB**. Pin này luôn ra 5V tới lúc gần hết nên mạch không đo được %:
  ô pin hiện **"Có điện ✓"** (dưới 4,3V: **"Điện yếu"**, cục pin sắp hết thật) kèm điện áp; % xem trên đèn của cục pin.
- Trang tự báo loại nguồn cho mạch mỗi lần kết nối (lệnh `SRC:USB`, mạch nhớ lại). Với nguồn USB, firmware v4.1 **bỏ ngưỡng tắt 4,2V**
  của pin NiMH – nếu không, sụt áp lúc phát Bluetooth có thể làm mạch tự tắt nhầm giữa lúc đang canh.
- Không cần tháo pin hay tắt công tắc khi nạp code: rút cáp pin, cắm cáp máy tính vào.

## Nạp firmware

1. Arduino IDE → Boards Manager → **esp32 by Espressif** (≥ 3.0). Library Manager → **NimBLE-Arduino** (≥ 2.1). Không cần thư viện MPU.
2. Board: *ESP32C3 Dev Module*, **USB CDC On Boot: Enabled**. Cổng: chọn cổng của ESP32 (không chọn cổng Bluetooth ảo).
   Để **Erase All Flash Before Sketch Upload: Disabled** thì mạch giữ mã PIN và điện thoại đã ghép.
3. Mở `XeDap.ino`, **đổi `DEFAULT_PIN = 123456`** thành mã của bạn, rồi nạp.
   Không thấy cổng / `Failed to connect` (mạch đang ngủ): giữ **BOOT**, bấm-thả **RST**, thả BOOT, nạp lại, xong bấm RST.
4. Serial Monitor 115200 (mạch chờ 2 giây cho Serial Monitor kết nối) in: `XeDap v4.1 san sang. ... cam bien: MPU-6050 ...`, rồi cứ 5 giây một dòng `[TT]` (pin, cảm biến, canh, kết nối, còn bao lâu tự ngủ).
   - `KHONG THAY`: mạch không thấy cảm biến → **không báo được khi xe bị rung** (vẫn báo ra xa, mất kết nối). Kiểm tra VCC→3V3, GND, SCL→IO4, SDA→IO3, mối hàn.
     Mạch tự dò lại mỗi 5 giây: dây tiếp xúc lại thì in `Da tim lai cam bien`, không cần rút điện.
   - `Mat ket noi cam bien rung (long day?)`: đang chạy thì cảm biến tuột → dây lỏng. **Hàn chết 4 dây**, đừng dùng dây cắm trên xe đạp.
   - `SDA/SCL bi dao`: hai dây bị đảo, mạch vẫn tự chạy được.
   - Khi cắm USB, % pin là điện USB chứ không phải pin.

## Dùng trên điện thoại

Link: https://hoangminhbmt-hub.github.io/xedap/xedap.html (Chrome trên Android; iPhone dùng ứng dụng **Bluefy**).
Trang web chạy từ các file `xedap.html`, `manifest.json`, `icon-192.png`, `icon-512.png` ở thư mục gốc của kho này.

Mạch không tự báo động được: **chỉ khi trang này đang mở và đã kết nối** thì mới có canh xe.

- **Để xe:** bật công tắc → mở trang, bấm **Kết nối với xe** → chọn *XeDap* → nhập PIN (lần đầu) → bật **Canh xe**. Để trang mở, màn hình sáng.
- **Đi xe / về nhà:** tắt **Canh xe** → tắt công tắc.
- Đi xa mà quên tắt công tắc: bấm **🔌 Tắt xe từ xa**, hoặc kệ nó – mạch tự ngủ sau 5 phút không ai kết nối.

| Tình huống | Kết quả |
|---|---|
| Bật công tắc | Mạch chạy, **không canh**, phát Bluetooth chờ điện thoại. Trang đang mở thì tự kết nối lại |
| Đang canh, tín hiệu yếu liên tục 3 giây | Điện thoại rung + bíp: "Xe đang ra xa" |
| Đang canh, mất kết nối / không nhận dữ liệu 6 giây (kể cả bị tắt công tắc) | **Hú còi, rung, màn hình đỏ** |
| Đang canh, xe bị rung, bạn ở xa | Lần 1: điện thoại rung nhẹ. Rung tiếp trong 15 giây: **hú còi** |
| Đang canh, xe bị rung, bạn ở gần (trong vùng an toàn) | Không báo, chỉ ghi nhật ký – đạp xe vẫn bật canh được |
| Bấm 🔇 Tắt âm thanh | Tắt tiếng, vẫn giữ canh |
| Bấm 🔌 Tắt xe từ xa | Mạch tắt canh, tắt Bluetooth, ngủ. Điện thoại **không** báo động |
| Không ai kết nối, không canh | Tự ngủ sau 5 phút (lưới an toàn khi quên tắt công tắc) |
| Đang canh, điện thoại còn kết nối | Không tự ngủ |
| Đang canh nhưng mất kết nối quá 10 phút (ra ngoài tầm, tắt trang) | Tự ngủ và **tắt canh** để khỏi hết pin. 10 phút đầu vẫn chờ điện thoại kết nối lại |
| Mạch đã ngủ | Chỉ chạy lại khi **tắt công tắc rồi bật lại** |
| Không thấy cảm biến rung | Trang hiện cảnh báo vàng: không báo được khi xe bị rung |
| 4 pin NiMH ≤ 20% | Báo "Pin yếu" |
| 4 pin NiMH < 4.2V | Báo "Pin cạn", ngủ hẳn – sạc pin rồi lắp lại |
| Pin 5V qua USB dưới 4,3V ở chân 5V | Trang báo "Điện yếu" (cục pin sắp hết). Mạch không tự tắt – cục pin tự ngắt khi cạn |

**Ngưỡng rung để báo** chỉnh trong **Cài đặt** (1 mức = 10 mg): số **càng lớn** thì xe **càng phải rung mạnh** mới báo. Thường đặt 5–8. Lắc thử xe, xem ô "Cảm biến rung" để chọn.

**Vùng an toàn** (Cài đặt → 📍, bật sẵn, mặc định −72 dBm ≈ 5 m): rung chỉ báo khi tín hiệu trung bình 5 giây yếu hơn ngưỡng, tức bạn đang ở xa xe. Chỉnh: đứng cách xe đúng khoảng muốn, chờ 5 giây, bấm **📍 Lấy vị trí hiện tại làm ranh giới**. Bluetooth không đo mét chính xác – túi quần, người chắn có thể sai vài mét. Chưa đo được tín hiệu thì coi như bạn ở xa (vẫn báo).

## App Android "Hành Trình" – ghi hành trình + canh xe trong một app

App **Hành Trình** (thư mục `app/`, viết bằng Flutter) gồm:
- **Chạy:** bản đồ, tốc độ, quãng đường, calo, leo dốc; thông báo **giọng nói tiếng Việt** qua tai nghe Bluetooth; cảnh báo vượt tốc độ; tự tạm dừng; SOS.
- **Canh xe:** toàn bộ phần XeDap Guard cũ (giữ nguyên mã Kotlin `GuardService`, còi kênh báo thức, màn hình đỏ khi khoá máy). Tắt màn hình, khoá máy vẫn canh và hú còi. Cách canh, ngưỡng, vùng an toàn giống hệt trang web.
- **Lịch sử + chia sẻ:** ảnh tổng kết (khổ vuông hoặc Story, nền tối hoặc bản đồ) gửi thẳng vào Facebook, Messenger, Zalo, Instagram, TikTok; lưu ảnh; xuất GPX cho Strava/Garmin.
- **Địa danh:** khi chạy hiện tên đường · phường/xã · tỉnh/thành, đọc "Bạn đang vào phường…" khi sang địa bàn mới (Tắt / Tỉnh-thành / Phường-xã, riêng xe đạp và xe máy). Chuyến đi lưu các mốc địa danh và tên đường; Tổng kết hiện lộ trình "A → B → C" và các đường đã đi; ảnh chia sẻ gắn nhãn tên lên bản đồ (không đè nhau). Chuyến cũ: bấm **Tra địa danh**.
- **Đi xe ↔ canh xe:** bấm Bắt đầu tự tắt canh; kết thúc thì hỏi *Bật canh ngay / Tự bật khi tôi đi xa / Không*; lưu chỗ đỗ xe; **Tìm xe** (bản đồ, khoảng cách, chỉ đường); lịch sử báo động; canh xe đọc cảnh báo bằng giọng nói ngay cả khi khoá máy.
- **Phát hiện té ngã:** va mạnh rồi dừng hẳn → đếm ngược 30 giây kèm còi; không bấm **TÔI ỔN** thì tự nhắn SMS vị trí cho tối đa 3 người thân (tuỳ chọn tự gọi người đầu tiên). Cài đặt → Phát hiện té ngã: độ nhạy, số người thân, **Thử cảnh báo**.
- **Bản đồ:** màn Chạy gắn tên đường/phường lên cung đường đã đi (nút 🏷 bật/tắt); Tìm xe hiện tên chỗ đỗ; Lịch sử → **Bản đồ**: mọi cung đường chồng lên nhau, lọc xe đạp/xe máy, 30 ngày/năm nay, đếm số phường/xã, tỉnh/thành, con đường đã đi.
- **Địa điểm dọc đường:** chợ, di tích, công viên, bệnh viện, trường, chùa/nhà thờ, cây xăng, bến xe, quán… (dữ liệu OpenStreetMap qua máy chủ Overpass) tự tìm khi mở Tổng kết/Chia sẻ, lưu vào chuyến; nhãn có biểu tượng, xếp đầy khung ảnh nhưng không đè nhau. Thiếu tên đường thì tự tra bù.
- **Học đường trước (đạp thử)** (màn Chạy, khi chọn xe đạp): đạp thử trên bản đồ nghiêng, chọn hướng ở từng ngã rẽ, hoặc đặt trước lộ trình (km, độ dốc, thời tiết, bụi mịn, hàng quán); sang số, calo; nhắc quay về theo calo hoặc thời gian; lưu để xem khi không có mạng. Lịch sử → **Đạp thử** giữ riêng, **không cộng** vào km, calo, bảo dưỡng và chưa đồng bộ giữa các máy. Nút **Đi thật** chuyển sang dẫn đường. Mã nguồn trang: `app/hocban/` (sửa xong chạy `build-web.sh`), khung chứa: `LearnView.kt`, `learn_screen.dart`.
- **Bảo dưỡng** (Cài đặt → Bảo dưỡng): mỗi hạng mục (thay nhớt máy, tra dầu sên…) đếm km đã đi kể từ lần **RESET**, riêng xe đạp và xe máy; có sẵn mốc km mặc định (sửa được, tắt mục không dùng). **Tự động nhắc** khi sắp đến hạn (còn 10%) và khi đến hạn – thông báo trên điện thoại + giọng nói, **Zalo tự gửi** qua bot Zalo trên Supabase (chạy `supabase/1-hanh-trinh-zalo.sql` một lần, nhập mã ghép nối 8 số vào app; mất sóng thì giữ tin gửi sau) và tuỳ chọn **SMS tự gửi**; chưa reset thì cứ quá 100 km báo lại. Thay xong bấm RESET để đếm lại từ 0.
- **Gửi việc của xe sang app Nhắc việc** (hai app đăng nhập đồng bộ cùng một email): mục bảo dưỡng tới mốc km thành một việc bên Nhắc việc (`app/lib/chores.dart`, bảng `app_sync`, `app = 'nhacviec'`, mã `xd:bd:<mục>:<lần đếm>-<mốc km>`). Bấm **Xong** bên đó thì lần mở Hành Trình kế tiếp hỏi: **Đếm lại từ 0** hoặc **Chưa làm**. RESET, tắt, xóa mục trong Hành Trình thì việc bên kia tự mất. Chỉ đọc và ghi các dòng `xd:bd:`, không đụng việc riêng.
- **Tắt hẳn (tiết kiệm pin):** dải màu trên thanh tab – 🟢 *Đang chạy nền: …* / ⚪ *Không chạy nền – không tốn pin*. Bấm dải màu, nút **⏻ Tắt hẳn** trên thông báo, hoặc nhấn giữ biểu tượng app → **Tắt hẳn**: lưu chuyến đang ghi, ngắt canh xe, đọc "Đã tắt hẳn Hành Trình", đóng app. Mở lại thì canh xe không tự bật.

Chạy trên Android 8 trở lên. **Gỡ app XeDap Guard cũ** trước khi dùng (mạch chỉ kết nối một thiết bị mỗi lúc).

**Cài đặt (lần đầu):**
1. Mở bằng Chrome trên điện thoại: https://github.com/hoangminhbmt-hub/xedap/releases/latest/download/xedap.apk → tải về → mở file.
2. Máy hỏi "Cài ứng dụng không rõ nguồn gốc": bấm **Cài đặt** → bật **Cho phép từ nguồn này** → quay lại bấm **Cài đặt**. (Play Protect cảnh báo thì bấm **Vẫn cài đặt** – app tự build, không qua CH Play.)
3. Mở app, cho phép **Vị trí** (ghi hành trình), **Thiết bị ở gần** (Bluetooth) và **Thông báo**.
4. Tab **Canh xe** → **Chọn xe** (công tắc xe đang bật) → chọn *XeDap* → nhập PIN của xe khi máy hỏi.
5. Bấm **Hướng dẫn cho máy …** → **Bỏ tối ưu pin** → Cho phép, rồi làm các bước riêng cho hãng máy của bạn. Thiếu bước này máy sẽ tắt app khi tắt màn hình.
6. Bấm **Thử còi** để chắc âm lượng đủ to. Tab **Cài đặt** → **Nghe thử** để kiểm tra giọng nói tiếng Việt.

**Dùng hằng ngày:** bật công tắc xe → app **tự kết nối** → tab Canh xe bật **🔒 Canh xe** → tắt màn hình, cất máy. Đi xe: tắt Canh xe, sang tab **Chạy** bấm **Bắt đầu**.

- Báo động: còi phát bằng kênh **báo thức** – máy để im lặng / rung vẫn kêu. Bấm **🔇 TẮT ÂM THANH** (màn hình đỏ, thông báo, hoặc tab Canh xe).
- **Không vuốt tắt app trong Đa nhiệm** khi đang canh (vuốt cũng không tắt phần chạy nền). Muốn dừng hẳn: **⏻ Tắt hẳn**.
- Dùng app thì **đóng trang web** – mạch chỉ kết nối một thiết bị mỗi lúc.

**Build:** push thay đổi trong `app/` lên GitHub → GitHub Actions build (xem tab *Actions*) → tải lại link ở bước 1, cài đè.
Khoá ký APK cố định lưu trong GitHub Secrets (`XEDAP_KEYSTORE_B64`, `XEDAP_STORE_PASSWORD`, `XEDAP_KEY_ALIAS`, `XEDAP_KEY_PASSWORD`); thiếu Secrets thì Actions vẫn build nhưng không tạo bản phát hành.
Build trên máy: `cd app` → `flutter build apk --release --split-per-abi --target-platform android-arm64` (cần `app/android/key.properties` trỏ tới khoá ký – file này không đưa lên GitHub). Kiểm tra: `flutter test`.
**Giữ kỹ khoá ký** (`hanhtrinh.keystore`): mất khoá thì bản mới không cài đè được, phải gỡ app và mất lịch sử chuyến đi.

**Bản đồ và địa danh:** bản đồ nền dùng **Esri World Street Map (dự phòng OpenStreetMap Đức)** (dữ liệu © OpenStreetMap) vì DNS của VNPT chặn tên miền `openstreetmap.org`. Tra địa danh dùng dịch vụ có sẵn của Android, dự phòng OpenStreetMap Nominatim (không dùng được trên mạng VNPT). Tên phường/xã, tỉnh/thành sau sáp nhập 2025 có thể chưa cập nhật hết.

**Phiên bản:** mỗi bản đánh mốc `vX.Y.Z` trên GitHub (tab *Tags*). 1.26.1 – Màn đạp thử gọn lại để thấy người và đường, số liệu đầy đủ nằm ở trang tổng kết; 1.26.0 – Mục bảo dưỡng tới mốc km tự sang app Nhắc việc; bấm Xong bên đó thì Hành Trình hỏi đếm lại km từ 0; nhãn "Đến hạn" không còn chui dưới nút SOS; 1.25.0 – Học đường trước: đạp thử trên bản đồ, đặt trước lộ trình, nhắc quay về theo calo hoặc thời gian; chữ to theo điện thoại; 1.24.0 – Chạm dòng nhịp tim ở màn chính là thấy bản đồ và mọi số liệu về tim; 1.23.0 – Đường đi tô màu theo nhịp tim, ô tích chọn mục hiện trên ảnh chia sẻ; 1.22.0 – Nhịp tim hiện sẵn trên màn Chạy, tự nối dây đeo khi mở app; 1.21.0 – Dùng chung chuyến đi, chỗ ở, bảo dưỡng giữa các máy; 1.20.3 – Mở Agoda, Traveloka không còn quảng cáo khách sạn khác ở đầu; 1.20.2 – Sửa đường dẫn sang Booking, Google, Agoda, Traveloka cho đúng khách sạn; 1.20.1 – Danh sách chỗ ở xếp gần trước theo đúng số km đường đi đang hiện; 1.20.0 – Thêm nút Traveloka khi đặt phòng; 1.19.0 – Nhắc tắt app khi quên kết thúc chuyến hoặc nối xe mà không canh, đỡ tốn pin; 1.18.1 – Sửa trang Cài đặt bị bóp chữ khi để chữ to; 1.18.0 – Bảng nhịp tim từng đoạn (theo phút hoặc km), xem lúc đang đi và trong Tổng kết; 1.17.0 – Nhịp tim từ dây đeo ngực Bluetooth (XOSS, Magene…), báo khi vượt mức; 1.16.1 – Danh sách chỗ ở gọn hơn, số km đường đi tự hỏi lại khi máy chủ bận; 1.16.0 – Đặt phòng và dẫn đường gom một chỗ, mở trang đặt phòng ngay trong app, ghim phòng đã đặt; 1.15.1 – Chỉ đường thêm đi bộ, nút Google Maps ngay dưới bản đồ, dòng ghi nguồn bản đồ nhỏ lại; 1.15.0 – Chỉ đường đến khách sạn bằng ô tô, xe máy, xe đạp: dẫn trong app có giọng đọc hoặc mở Google Maps; 1.14.0 – Tìm chỗ ở quanh nơi muốn đạp xe: khoảng cách, đường đạp xe, địa điểm dọc đường, mở Booking.com, Google, Agoda; 1.13.2 – Sửa lỗi: sau khi mở khoá app, nút Tắt hẳn và các bảng, màn khác không mở được; 1.13.1 – Nhật ký lỗi (Cài đặt → Thử nghiệm), nút Tắt hẳn báo lỗi lên màn hình và có hộp hỏi dự phòng; 1.13.0 – Khoá ứng dụng: mở bằng vân tay hoặc mã 4 số (lưu dạng băm), rời app là khoá ngay, sai 5 lần chờ 30 giây, quên mã thì mở bằng mã khoá điện thoại; nút SOS trên màn khoá; báo thức và đếm ngược té ngã hiện trên màn khoá; 1.12.1 – Ô tìm nơi có nút ✕ để xoá gõ lại; gõ kèm tên tỉnh (vd "Bù Đăng Bình Phước") vẫn tìm ra; 1.12.0 – Dự báo: chọn nơi xem (vị trí điện thoại, nơi đã lưu, tìm theo tên, chọn trên bản đồ) để xem trước khi đi du lịch; nút Đạp xe / Đi bộ chấm điểm riêng (đi bộ ít ngại gió, ngại nắng hơn); lời nhắc, báo thức theo nơi và môn đang chọn; 1.11.0 – chế độ Đi bộ (nút Đi bộ · Xe đạp · Xe máy): quãng đường và các đoạn đường tính bằng mét (đoạn ngắn hơn 50 m gộp lại), đoạn đang đi, nhịp đi, số bước ước tính, đọc to mỗi 200 m, lọc rung GPS khi đứng yên; 1.10.8 – sửa lỗi lời nhắc đặt sát giờ (dưới 12 phút) bị dời sang hôm sau; nhắc chạy đúng giờ đặt; 1.10.7 – danh sách lời nhắc: mỗi cái chọn ngày (mỗi ngày hoặc ngày cụ thể) + giờ + loại 🔔 nhắc hay ⏰ báo thức; báo thức kêu đúng giờ bằng chuông báo thức, sáng màn hình khoá, nút Tắt (đọc dự báo) / Báo lại 5 phút; 1.10.6 – lời nhắc dự báo bật lên có chuông và đọc to bằng giọng tiếng Việt (tắt được trong Cài đặt), nút "Thử nhắc ngay", dòng "Lần nhắc gần nhất"; câu Tắt hẳn nói rõ lời nhắc vẫn báo; 1.10.5 – lịch hằng ngày nhắc "Hôm trước" (giờ nào cũng được) hoặc "Cùng ngày" (trước giờ đạp); 1.10.4 – Lịch đạp: chọn ngày đạp (hằng ngày hoặc một ngày trong 16 ngày dự báo, có chấm màu), giờ đạp, ngày và giờ nhắc riêng (vd đạp thứ Sáu, nhắc tối thứ Năm); lời nhắc ghi rõ ngày đạp, buổi xấu thì gợi ý giờ hoặc ngày khác; đạp xong tự về nhắc hằng ngày; 1.10.3 – tự đặt giờ đạp (từ – đến) và giờ nhắc ngay trên màn Dự báo và trong Cài đặt; nhắc trước giờ đạp thì báo cho hôm đó, sau giờ đạp thì báo cho ngày mai; trong giờ đạp trời tối không bị trừ điểm (chỉ nhắc bật đèn); 1.10.2 – nút BẮT ĐẦU luôn một dòng, hai hàng số liệu ở màn Chạy không còn dính nhau khi chữ to; 1.10.1 – nút Dự báo (☀) chuyển xuống cạnh nút Chia sẻ, hết đè ô địa chỉ trên bản đồ; 1.10.0 – Dự báo đạp xe: giờ đẹp trời nhất sắp tới theo vị trí (mưa, nóng, gió, UV, bụi mịn, trời tối), điểm từng giờ, 7 ngày và xu hướng 16 ngày (Open-Meteo), ra-đa mưa RainViewer, nhắc 20:00 tối hôm trước, chọn giờ đạp quen trong Cài đặt; 1.9.6 – mũi tên chiều đi to hơn 1,3 lần, tên đường xuất phát / về đích ngang cỡ nhãn km; 1.9.5 – tên đường xuất phát / về đích luôn hiện (đặt trước, chấm to), đường kẻ nối không cắt hay chạy trùng cung đường, mũi tên chiều đi trên cung đường; 1.9.4 – sửa lỗi lần nào cũng chờ 8 giây rồi hỏi "Bản đồ chưa tải xong", tải ít ô bản đồ hơn, ô treo quá 4 giây tự lấy máy chủ dự phòng, hiện tiến độ tải; 1.9.3 – chấm km nằm giữa khúc thẳng dài nhất của đoạn (không rơi vào góc rẽ); 1.9.2 – tự tra bù tên đường khi dữ liệu thưa (km từng đoạn chính xác hơn), lúc đạp hỏi thêm Photon khi điện thoại không trả tên đường, nhãn km gọn khi chật; 1.9.1 – nhãn km đoạn đường nằm ngoài cung đường (có đường kẻ nối), ghi mọi đoạn từ 1 km (chuyến dài tự nâng mức, tối đa 8), chữ to hơn, thêm leo dốc; 1.9.0 – km từng đoạn đường dài trên ảnh (bỏ quán xá, địa điểm), thời tiết lúc đạp từ Open-Meteo (nhiệt độ, cảm giác, ẩm, mưa, gió, ngược gió %, UV, AQI), danh sách đoạn đường ở màn Tổng kết; 1.8.8 – sửa lỗi không mở được bàn phím ở khung lời nhắn; 1.8.7 – lời nhắn gửi kèm ảnh để trống (tự viết, chèn biểu tượng, nút ✨ gợi ý số liệu), bỏ chữ "Vừa đạp"; 1.8.6 – bản đồ trong app phóng to hiện dần tên đường, địa điểm (như Google Maps), ảnh chia sẻ 2160 px có tên đường, nút gửi link bản đồ (trang r.html); 1.8.5 – bật nhãn thì dùng nền bản đồ xám không chữ (hết chồng tên); 1.8.4 – nhãn địa danh đủ chữ dù máy đặt cỡ chữ lớn, nút tuỳ chọn cân đối; 1.8.3 – chia sẻ gọn một màn hình, nhãn không đè đường đi, bỏ quán ăn/cà phê/khách sạn trên ảnh, sửa lộ trình lặp tên; 1.8.2 – số liệu to, địa danh chữ nhỏ viền tối (phóng ảnh để đọc); 1.8.1 – bản đồ nền Esri (CARTO đòi khoá API), ảnh chia sẻ bản đồ to, số liệu một dòng; 1.8.0 – tra địa điểm nhanh (song song, Photon thay Nominatim bị VNPT chặn, nút Bỏ qua); 1.7.0 – nhắc bảo dưỡng qua Zalo; 1.6.0 – tự động nhắc bảo dưỡng; 1.5.0 – địa điểm dọc đường; 1.4.0 – nhãn trên bản đồ, bản đồ mọi cung đường, bảo dưỡng; 1.3.0 – Tắt hẳn; 1.2.x – địa danh, tên đường, ảnh chia sẻ chi tiết, leo dốc chính xác hơn; 1.1.0 – liên kết đi xe/canh xe, Tìm xe, té ngã; 1.0.0 – gộp ghi hành trình + canh xe.

## Thời gian dùng pin (4 pin AA 2.000 mAh, ước tính)

| Trạng thái | Dòng | Thời gian |
|---|---|---|
| Tắt công tắc | 0 | chỉ còn pin NiMH tự xả |
| Bật, có kết nối | ~20 mA | ~4 ngày liên tục |
| Quên tắt công tắc: tự ngủ, đã gỡ hết đèn | ~0.1–0.2 mA | vài tháng |
| Quên tắt công tắc: tự ngủ, còn đèn trên 2 bo | ~2–4 mA | ~1 tháng |
| Pin 5V qua USB (vd 4.000 mAh), bật, có kết nối | ~20 mA | ~5–6 ngày liên tục (tuỳ hiệu suất cục pin) |

## Giao thức BLE

Service `6e7a1001-3c2b-4b8e-9a1f-58c5e1a0b001` – yêu cầu ghép đôi PIN + mã hoá.

| Đặc tính | UUID | Kiểu | Nội dung |
|---|---|---|---|
| Trạng thái | `6e7a1002-…` | Notify 1 giây/lần | `pin%,mV,rssi,cờ,rung,canh` vd `87,5400,-62,-,12,A` (cờ: `-` bình thường, `L` pin yếu, `S` pin cạn, `Z` sắp ngủ, `N` không thấy cảm biến rung; rung: 0–99, đơn vị 10 mg; canh: `D`/`A`) |
| Lệnh | `6e7a1003-…` | Write | `ARM`, `DISARM`, `SLEEP`, `VIB:5`, `PIN:654321`, `UNPAIR`, `SRC:USB` / `SRC:NIMH` (loại nguồn, mạch nhớ lại) |

## Giới hạn

- Không có còi trên xe: điện thoại ngoài tầm Bluetooth (10–30 m) hoặc trang bị tắt thì **không có gì báo động**.
- Trang web: trình duyệt dừng khi tắt màn hình hoặc chuyển ứng dụng lâu, không tự mở, không chạy nền → dùng **app Hành Trình** để canh khi tắt màn hình.
- App Hành Trình: một số máy vẫn có thể tắt app nếu chưa làm đủ bước "Hướng dẫn chạy nền". iPhone chưa có app.
- Té ngã: chỉ phát hiện khi đang ghi chuyến; tự gọi chỉ được khi app đang mở trên màn hình (SMS thì vẫn gửi khi khoá máy). Leo dốc đo bằng GPS nên chỉ gần đúng.
- Kẻ trộm tắt công tắc: điện thoại báo "mất kết nối" nếu đang canh và còn trong tầm – vẫn nên giấu công tắc.
- Mạch chỉ kết nối **một thiết bị** mỗi lúc (điện thoại hoặc máy tính bảng).
