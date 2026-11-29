/*
 * XeDap Guard v4.1 - Báo mất xe đạp qua Bluetooth LE (ESP32-C3) - bật/tắt bằng công tắc
 *
 * Phần cứng (mọi dây nằm ở MỘT hàng chân của ESP32-C3 SuperMini: 5V GND 3V3 4 3 2 1 0)
 *   4 viên pin sạc NiMH 1.2V : (+) → CÔNG TẮC → 5V, (−) → GND
 *   Cầu chia đo pin 1/3       : 5V (sau công tắc) ─ 220k ─ 220k ─ GPIO0 ─ 220k ─ GND
 *                               (nối SAU công tắc: tắt công tắc thì cầu chia cũng hết điện)
 *   MPU-6050 (GY-521/SY-151)  : VCC→3V3, GND→GND, SCL→GPIO4, SDA→GPIO3
 *                               INT, XDA, XCL, AD0 bỏ trống. GPIO1, GPIO2 bỏ trống.
 *                               (bản v3 nối INT→GPIO1 để lắc dậy; dây đó còn nối cũng không sao)
 *                               (lỡ đảo SDA/SCL hoặc AD0 lên 3V3 thì firmware vẫn tự nhận ra)
 *   Hoặc pin 5V (sạc dự phòng, pin bơm xe) cắm cáp vào cổng USB-C, app gửi "SRC:USB":
 *     chân 5V chỉ ~4.5-4.7V (đi-ốt trên mạch), không đo được % -> bỏ cờ pin yếu và ngưỡng tắt 4.2V
 *     (cục pin tự có mạch bảo vệ).
 *   Không đèn, không còi: mọi báo động nằm trên điện thoại (xedap.html).
 * Board    : ESP32C3 Dev Module, Arduino-ESP32 core >= 3.0, USB CDC On Boot: Enabled
 * Thư viện  : NimBLE-Arduino >= 2.1 (h2zero)
 *
 * Bật công tắc: mạch khởi động ở trạng thái KHÔNG canh, phát Bluetooth chờ điện thoại.
 * Ngủ (Bluetooth tắt, chỉ chạy lại khi TẮT công tắc rồi BẬT lại):
 *   - Lệnh SLEEP từ app (nút "Tắt xe từ xa").
 *   - Lưới an toàn khi quên tắt công tắc: không ai kết nối & không canh 5 phút,
 *     hoặc đang canh mà mất kết nối 10 phút. Còn điện thoại kết nối thì không tự ngủ.
 *   - Pin cạn (< 4.2V, chỉ khi dùng 4 pin NiMH).
 *
 * Gói trạng thái (notify, 1 giây/lần): "<pin %>,<pin mV>,<rssi>,<cờ>,<rung>,<canh>"
 *   vd "87,5400,-62,-,12,A"   pin % = -1 khi không lắp cầu chia
 *   cờ: '-' bình thường, 'L' pin yếu, 'S' pin cạn -> ngủ, 'Z' sắp ngủ,
 *       'N' không thấy cảm biến rung -> không phát hiện được rung
 *   rung: độ rung mạnh nhất trong giây vừa qua, đơn vị 10 mg (0-99), 0 = xe đứng yên
 *   canh: 'D' không canh, 'A' đang canh
 * Lệnh (write): "ARM", "DISARM", "SLEEP", "VIB:5", "PIN:654321", "UNPAIR",
 *               "SRC:USB" / "SRC:NIMH" (loại nguồn, lưu NVS)
 */
#include <Arduino.h>
#include <Wire.h>
#include <Preferences.h>
#include <NimBLEDevice.h>
#include <esp_sleep.h>

// ---------- Chân (cùng một hàng) ----------
constexpr int PIN_VBAT = 0;  // giữa cầu chia (220k+220k) / 220k  (ADC1)
constexpr int PIN_SDA = 3;   // MPU-6050 SDA
constexpr int PIN_SCL = 4;   // MPU-6050 SCL
// GPIO1 bỏ trống (bản v3 dùng cho INT), GPIO2 bỏ trống (chân khởi động)
constexpr int PIN_LED = 8;   // LED trên mạch: không dùng, để tắt hẳn

// ---------- Cấu hình ----------
constexpr float VBAT_RATIO = 3.0f;
constexpr uint32_t DEFAULT_PIN = 123456;  // mã PIN ghép đôi Bluetooth (6 số)

constexpr uint16_t VBAT_NONE_MV = 3000;   // thấp hơn = không lắp cầu chia
constexpr uint16_t VBAT_LOW_MV = 4600;    // 1.15V/viên (~20%) -> báo pin yếu
constexpr uint16_t VBAT_EMPTY_MV = 4200;  // 1.05V/viên -> ngủ hẳn, tránh xả hỏng pin NiMH

constexpr uint32_t IDLE_SLEEP_MS = 5UL * 60 * 1000;         // không kết nối & không canh -> tự ngủ
constexpr uint32_t ARMED_LOST_SLEEP_MS = 10UL * 60 * 1000;  // đang canh mà mất kết nối -> vẫn ngủ

constexpr float VIB_MG_PER_LEVEL = 10.0f;  // 1 mức rung = 10 mg

constexpr char DEVICE_NAME[] = "XeDap";

#define SVC_UUID "6e7a1001-3c2b-4b8e-9a1f-58c5e1a0b001"
#define ST_UUID  "6e7a1002-3c2b-4b8e-9a1f-58c5e1a0b001"  // trạng thái (notify)
#define CMD_UUID "6e7a1003-3c2b-4b8e-9a1f-58c5e1a0b001"  // lệnh (write)

// ---------- Biến toàn cục ----------
Preferences prefs;
uint32_t pairPin = DEFAULT_PIN;

NimBLEServer* server = nullptr;
NimBLECharacteristic* chStatus = nullptr;
volatile bool bleAuthed = false;
volatile bool evAuthed = false;
volatile uint16_t connHandle = BLE_HS_CONN_HANDLE_NONE;
volatile uint32_t connectedAt = 0;

struct Cmd { char s[24]; };
QueueHandle_t cmdQueue;

uint16_t vbatMv = 0;
int8_t rssiNow = 0;
uint8_t emptyCount = 0;

// Cảm biến
bool mpuOk = false;
bool mpu6500 = false;    // chip họ MPU-6500 (hay bị bán thay MPU-6050): thanh ghi lọc khác
uint8_t mpuAddr = 0x68;
uint8_t mpuWho = 0;
bool i2cSwapped = false; // dây SDA/SCL bị đảo
float refX = 0, refY = 0, refZ = 0;  // gia tốc trung bình (mg), để tính độ rung
bool refInit = false;
float vibPeak = 0;                   // rung mạnh nhất trong giây hiện tại (mg)
uint8_t vibLevel = 0;

bool armed = false;         // đang canh (không lưu: bật công tắc luôn bắt đầu không canh)
uint8_t vibTh = 5;          // ngưỡng rung do app đặt (chỉ lưu lại, app tự báo động)
bool usbPower = false;      // nguồn 5V qua USB (app gửi SRC:USB, lưu NVS): không báo pin yếu / pin cạn
uint32_t idleSince = 0;     // lần cuối có kết nối (để tự ngủ)

// =====================================================================
//  MPU-6050 / MPU-6500 (I2C, không cần thư viện)
// =====================================================================
bool mpuWrite(uint8_t reg, uint8_t v) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(reg);
  Wire.write(v);
  return Wire.endTransmission() == 0;
}

uint8_t mpuRead8(uint8_t reg) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return 0;
  if (Wire.requestFrom(mpuAddr, (uint8_t)1) != 1) return 0;
  return Wire.read();
}

// Gia tốc 3 trục, đơn vị mg (thang ±2g)
bool mpuAccel(float& x, float& y, float& z) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(0x3B);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(mpuAddr, (uint8_t)6) != 6) return false;
  int16_t v[3];
  for (int i = 0; i < 3; i++) {
    uint8_t hi = Wire.read();
    uint8_t lo = Wire.read();
    v[i] = (int16_t)((hi << 8) | lo);
  }
  x = v[0] / 16.384f;
  y = v[1] / 16.384f;
  z = v[2] / 16.384f;
  return true;
}

// Dò cảm biến: thử 2 địa chỉ (AD0 thấp/cao) và cả trường hợp đảo SDA/SCL
bool mpuFind() {
  const int pins[2][2] = {{PIN_SDA, PIN_SCL}, {PIN_SCL, PIN_SDA}};
  for (int p = 0; p < 2; p++) {
    Wire.end();
    Wire.begin(pins[p][0], pins[p][1], 100000);  // 100 kHz: chắc ăn với dây dupont dài
    for (uint8_t a = 0x68; a <= 0x69; a++) {
      Wire.beginTransmission(a);
      if (Wire.endTransmission() == 0) {
        mpuAddr = a;
        i2cSwapped = (p == 1);
        return true;
      }
    }
  }
  Wire.end();
  Wire.begin(PIN_SDA, PIN_SCL, 100000);
  return false;
}

const char* mpuName() {
  if (!mpuOk) return "KHONG THAY";
  return mpu6500 ? "MPU-6500" : "MPU-6050";
}

// Chỉ bật gia tốc kế, tắt con quay để đỡ tốn điện
bool mpuStartActive() {
  if (!mpuWrite(0x6B, 0x80)) return false;  // reset
  delay(100);
  mpuWho = mpuRead8(0x75);  // WHO_AM_I: 0x68 = MPU-6050, 0x70/0x71/0x73... = họ MPU-6500
  mpu6500 = (mpuWho >= 0x70 && mpuWho <= 0x7F);
  mpuWrite(0x6B, mpu6500 ? 0x01 : 0x08);  // thức (6050: tắt cảm biến nhiệt)
  mpuWrite(0x6C, 0x07);  // con quay 3 trục: tắt
  mpuWrite(0x1A, 0x03);  // lọc 44 Hz
  if (mpu6500) mpuWrite(0x1D, 0x03);  // 6500: lọc riêng cho gia tốc 44 Hz
  mpuWrite(0x19, 19);    // 50 mẫu/giây
  mpuWrite(0x1C, 0x00);  // ±2g
  mpuWrite(0x38, 0x00);  // không dùng ngắt
  delay(20);
  return true;
}

// Gọi mỗi 20 ms
void sampleVibration() {
  static uint8_t fails = 0;
  float x, y, z;
  if (!mpuOk) return;
  if (!mpuAccel(x, y, z)) {
    // Đọc lỗi liên tục ~1 giây (50 lần) -> coi như mất cảm biến (lỏng dây), slowTasks sẽ dò lại
    if (++fails >= 50) {
      fails = 0;
      mpuOk = false;
      Serial.println("Mat ket noi cam bien rung (long day?) -> se tu do lai moi 5 giay");
    }
    return;
  }
  fails = 0;
  if (!refInit) {
    refX = x; refY = y; refZ = z;
    refInit = true;
  }
  float dx = x - refX, dy = y - refY, dz = z - refZ;
  float d = sqrtf(dx * dx + dy * dy + dz * dz);
  if (d > vibPeak) vibPeak = d;
  // Mốc trôi chậm (~1 giây) theo tư thế xe: nghiêng hẳn vẫn báo rung vài giây
  refX += dx * 0.02f;
  refY += dy * 0.02f;
  refZ += dz * 0.02f;
}

// =====================================================================
//  Pin
// =====================================================================
uint16_t readVbatMv() {
  uint32_t sum = 0;
  for (int i = 0; i < 32; i++) sum += analogReadMilliVolts(PIN_VBAT);  // trở kháng cao -> lấy trung bình
  return (uint16_t)(sum / 32 * VBAT_RATIO);
}

int batteryPercent(uint16_t mv) {
  if (mv < VBAT_NONE_MV) return -1;
  // Đường xả NiMH (4 viên): 1.05V/viên = 0% ... 1.40V/viên = 100%
  static const uint16_t V[] = {4200, 4400, 4560, 4680, 4800, 4880, 4960, 5080, 5240, 5600};
  static const uint8_t P[] = {0, 5, 10, 20, 35, 50, 65, 80, 90, 100};
  if (mv <= V[0]) return 0;
  for (int i = 1; i < 10; i++) {
    if (mv <= V[i]) return P[i - 1] + (P[i] - P[i - 1]) * (mv - V[i - 1]) / (V[i] - V[i - 1]);
  }
  return 100;
}

// =====================================================================
//  BLE
// =====================================================================
void sendStatus(char flag) {
  if (!bleAuthed || !chStatus) return;
  char buf[24];
  int n = snprintf(buf, sizeof(buf), "%d,%u,%d,%c,%u,%c", batteryPercent(vbatMv), vbatMv, rssiNow,
                   flag, vibLevel, armed ? 'A' : 'D');
  chStatus->setValue((uint8_t*)buf, n);
  chStatus->notify();
}

class ServerCB : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* s, NimBLEConnInfo& ci) override {
    connHandle = ci.getConnHandle();
    bleAuthed = false;
    connectedAt = millis();
    // Không tự gọi startSecurity: điện thoại sẽ tự hỏi PIN khi đọc đặc tính đã mã hoá.
    // Gọi ở đây làm Android báo "GATT operation already in progress".
  }
  void onDisconnect(NimBLEServer* s, NimBLEConnInfo& ci, int reason) override {
    bleAuthed = false;
    connHandle = BLE_HS_CONN_HANDLE_NONE;
    NimBLEDevice::startAdvertising();
  }
  uint32_t onPassKeyDisplay() override { return pairPin; }
  void onAuthenticationComplete(NimBLEConnInfo& ci) override {
    if (ci.isEncrypted() && ci.isAuthenticated()) {
      bleAuthed = true;
      evAuthed = true;
    } else {
      NimBLEDevice::getServer()->disconnect(ci.getConnHandle());
    }
  }
};

class CmdCB : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo& ci) override {
    if (!ci.isEncrypted()) return;
    NimBLEAttValue v = c->getValue();
    Cmd cmd{};
    memcpy(cmd.s, v.data(), min((size_t)v.length(), sizeof(cmd.s) - 1));
    xQueueSend(cmdQueue, &cmd, 0);  // xử lý trong loop()
  }
};

void setupBle() {
  NimBLEDevice::init(DEVICE_NAME);
  NimBLEDevice::setPower(9);
  NimBLEDevice::setSecurityAuth(true, true, true);  // bonding + MITM + secure connections
  NimBLEDevice::setSecurityPasskey(pairPin);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);

  server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCB());

  NimBLEService* svc = server->createService(SVC_UUID);
  chStatus = svc->createCharacteristic(
      ST_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC |
                   NIMBLE_PROPERTY::READ_AUTHEN | NIMBLE_PROPERTY::NOTIFY);
  NimBLECharacteristic* chCmd = svc->createCharacteristic(
      CMD_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC |
                    NIMBLE_PROPERTY::WRITE_AUTHEN);
  chCmd->setCallbacks(new CmdCB());
  svc->start();

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->setName(DEVICE_NAME);
  adv->addServiceUUID(SVC_UUID);
  adv->setMinInterval(800);   // 500 ms
  adv->setMaxInterval(1600);  // 1 s - tiết kiệm pin
  adv->start();
}

// =====================================================================
//  Ngủ: không có nguồn đánh thức -> chỉ chạy lại khi tắt rồi bật công tắc
// =====================================================================
void sleepUntilPowerCycle() {
  if (mpuOk) mpuWrite(0x6B, 0x40);  // MPU ngủ hẳn
  Serial.flush();
  esp_deep_sleep_start();
}

// Pin cạn: tắt hẳn, chỉ chạy lại khi thay pin đã sạc
void deepSleepForever() {
  Serial.println("Pin can -> ngu han. Thay pin da sac de chay lai.");
  sleepUntilPowerCycle();
}

void goSleep(const char* why) {
  Serial.printf("Ngu (%s). Tat cong tac roi bat lai de chay tiep.\n", why);
  if (bleAuthed) {
    sendStatus('Z');  // báo điện thoại: sắp ngủ, đừng báo động mất kết nối
    delay(500);
  }
  if (server && connHandle != BLE_HS_CONN_HANDLE_NONE) {
    server->disconnect(connHandle);
    delay(300);
  }
  if (server) NimBLEDevice::getAdvertising()->stop();
  armed = false;
  sleepUntilPowerCycle();
}

// =====================================================================
//  Lệnh từ điện thoại
// =====================================================================
void handleCommand(char* c) {
  for (char* p = c; *p; p++) *p = toupper(*p);
  Serial.printf("[CMD] %s\n", c);

  if (!strcmp(c, "ARM")) {
    armed = true;
    sendStatus('-');
  } else if (!strcmp(c, "DISARM")) {
    armed = false;
    sendStatus('-');
  } else if (!strcmp(c, "SLEEP")) {
    goSleep("lenh tu dien thoai");
  } else if (!strncmp(c, "VIB:", 4)) {
    vibTh = constrain(atoi(c + 4), 1, 30);
    prefs.begin("xedap", false);
    prefs.putUChar("vibTh", vibTh);
    prefs.end();
  } else if (!strncmp(c, "PIN:", 4)) {
    long v = atol(c + 4);
    if (v >= 100000 && v <= 999999) {
      pairPin = v;
      prefs.begin("xedap", false);
      prefs.putUInt("pin", pairPin);
      prefs.end();
      NimBLEDevice::setSecurityPasskey(pairPin);
    }
  } else if (!strncmp(c, "SRC:", 4)) {
    bool usb = !strcmp(c + 4, "USB");
    if (usb != usbPower) {
      usbPower = usb;
      emptyCount = 0;
      prefs.begin("xedap", false);
      prefs.putBool("usb", usbPower);
      prefs.end();
      Serial.printf("Loai nguon: %s\n", usbPower ? "pin 5V qua USB" : "4 pin NiMH");
    }
  } else if (!strcmp(c, "UNPAIR")) {
    // Xoá mọi thiết bị đã ghép, điện thoại hiện tại cũng phải ghép lại
    NimBLEDevice::deleteAllBonds();
    if (connHandle != BLE_HS_CONN_HANDLE_NONE) server->disconnect(connHandle);
  }
  // TEST, SILENCE, FIND của bản có còi: bỏ qua
}

// =====================================================================
//  Tác vụ 1 giây/lần
// =====================================================================
// Thời gian không kết nối tối đa trước khi tự ngủ (đang canh thì chờ lâu hơn)
uint32_t idleLimitMs() { return armed ? ARMED_LOST_SLEEP_MS : IDLE_SLEEP_MS; }

void printStatusLine(uint32_t now, bool connected) {
  long left = ((long)idleLimitMs() - (long)(now - idleSince)) / 1000;
  if (usbPower) Serial.printf("[TT] Nguon USB %u mV", vbatMv);
  else Serial.printf("[TT] Pin %u mV (%d%%)", vbatMv, batteryPercent(vbatMv));
  Serial.printf(" | cam bien: %s (0x%02X, WHO=0x%02X%s) | canh: %s | "
                "ket noi: %s | rung: %u",
                mpuName(), mpuAddr, mpuWho,
                i2cSwapped ? ", SDA/SCL bi dao" : "", armed ? "BAT" : "tat",
                connected ? (bleAuthed ? "co" : "chua ghep doi") : "khong", vibLevel);
  if (connected) Serial.print(" | khong tu ngu");
  else if (armed) Serial.printf(" | dang canh, mat ket noi -> tu ngu sau %ld s", max(left, 0L));
  else Serial.printf(" | tu ngu sau %ld s", max(left, 0L));
  if (!mpuOk) Serial.print(" | KHONG THAY CAM BIEN RUNG: kiem tra day MPU");
  Serial.println();
}

void slowTasks() {
  uint32_t now = millis();

  vibLevel = (uint8_t)min(vibPeak / VIB_MG_PER_LEVEL, 99.0f);
  vibPeak = 0;
  if (vibLevel) Serial.printf("[RUNG] %u\n", vibLevel);

  // Chưa thấy cảm biến (dây lỏng lúc khởi động / vừa tuột) -> 5 giây dò lại 1 lần
  static uint32_t tRetry = 0;
  if (!mpuOk && now - tRetry >= 5000) {
    tRetry = now;
    mpuOk = mpuFind() && mpuStartActive();
    if (mpuOk) {
      refInit = false;  // lấy lại mốc tư thế, tránh báo rung giả
      Serial.printf("Da tim lai cam bien: %s (0x%02X, WHO=0x%02X%s)\n", mpuName(), mpuAddr, mpuWho,
                    i2cSwapped ? ", SDA/SCL bi dao" : "");
    }
  }

  vbatMv = readVbatMv();
  bool wired = vbatMv >= VBAT_NONE_MV;
  // Nguồn USB: luôn ra ~5V tới lúc cục pin tự ngắt -> không có pin yếu / pin cạn để báo
  bool nimh = wired && !usbPower;
  char flag = (nimh && vbatMv < VBAT_LOW_MV) ? 'L' : (mpuOk ? '-' : 'N');

  // 4 pin NiMH dưới 4.2V liên tục 10 giây -> báo điện thoại rồi ngủ hẳn (chống xả hỏng pin)
  if (nimh && vbatMv < VBAT_EMPTY_MV) {
    if (++emptyCount >= 10) {
      sendStatus('S');
      delay(1000);
      deepSleepForever();
    }
  } else {
    emptyCount = 0;
  }

  bool connected = connHandle != BLE_HS_CONN_HANDLE_NONE;
  if (bleAuthed && connected) {
    int8_t r;
    if (ble_gap_conn_rssi(connHandle, &r) == 0) rssiNow = r;
  } else {
    rssiNow = 0;
  }

  // Ngắt kết nối lạ không ghép đôi sau 60 giây (đủ thời gian nhập PIN)
  if (!bleAuthed && connected && now - connectedAt > 60000) {
    server->disconnect(connHandle);
  }

  static uint32_t tPrint = 0;
  if (now - tPrint >= 5000) {
    tPrint = now;
    printStatusLine(now, connected);
  }

  // Tự ngủ (lưới an toàn khi quên tắt công tắc): tính từ lần cuối có kết nối.
  // Không canh: 5 phút. Đang canh: 10 phút (đủ để điện thoại kết nối lại khi chủ quay về)
  if (connected) idleSince = now;
  if (now - idleSince > idleLimitMs()) {
    goSleep(armed ? "dang canh nhung mat ket noi qua 10 phut" : "khong ai ket noi trong 5 phut");
  }

  sendStatus(flag);
}

// =====================================================================
void setup() {
  Serial.begin(115200);
  setCpuFrequencyMhz(80);  // giảm dòng tiêu thụ

  // LED xanh trên mạch (GPIO8, sáng ở mức LOW): giữ cứng mức HIGH cho tắt hẳn.
  // Để chân thả nổi (INPUT) thì nhiễu lúc phát Bluetooth làm LED nháy lấp loé.
  pinMode(PIN_LED, OUTPUT);
  digitalWrite(PIN_LED, HIGH);
  analogReadResolution(12);

  // Vừa bật công tắc / cắm USB: chờ tối đa 2 giây cho Serial Monitor kịp kết nối, khỏi mất chữ
  uint32_t t = millis();
  while (!Serial && millis() - t < 2000) delay(10);

  mpuOk = mpuFind() && mpuStartActive();

  prefs.begin("xedap", true);
  pairPin = prefs.getUInt("pin", DEFAULT_PIN);
  vibTh = prefs.getUChar("vibTh", 5);
  usbPower = prefs.getBool("usb", false);
  prefs.end();

  // 4 pin NiMH: không khởi động khi pin đã cạn, tránh xả pin quá mức
  vbatMv = readVbatMv();
  if (!usbPower && vbatMv >= VBAT_NONE_MV && vbatMv < VBAT_EMPTY_MV) deepSleepForever();

  cmdQueue = xQueueCreate(4, sizeof(Cmd));
  setupBle();
  idleSince = millis();

  Serial.printf("XeDap v4.1 san sang. %s %u mV, cam bien: %s, PIN ghep doi: %06lu\n",
                usbPower ? "Nguon USB" : "Pin NiMH", vbatMv, mpuName(), (unsigned long)pairPin);
  if (mpuOk) {
    Serial.printf("  dia chi I2C 0x%02X, WHO_AM_I 0x%02X%s\n", mpuAddr, mpuWho,
                  i2cSwapped ? " - SDA/SCL dang bi DAO (van chay duoc)" : "");
  } else {
    Serial.println("  KHONG THAY cam bien rung: kiem tra VCC->3V3, GND, SCL->IO4, SDA->IO3, moi han.");
  }
}

void loop() {
  static uint32_t tSlow = 0, tVib = 0;

  Cmd cmd;
  while (xQueueReceive(cmdQueue, &cmd, 0) == pdTRUE) handleCommand(cmd.s);

  if (evAuthed) {
    evAuthed = false;
    Serial.println("Dien thoai da ket noi");
    // Khoảng kết nối 200-400 ms, mất tín hiệu 4 s thì coi là rớt kết nối
    server->updateConnParams(connHandle, 160, 320, 0, 400);
    sendStatus(mpuOk ? '-' : 'N');
  }

  if (millis() - tVib >= 20) {
    tVib = millis();
    sampleVibration();
  }

  if (millis() - tSlow >= 1000) {
    tSlow = millis();
    slowTasks();
  }

  delay(5);
}
