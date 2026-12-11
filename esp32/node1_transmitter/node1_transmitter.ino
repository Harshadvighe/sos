/*
 * NODE 1 - VEHICLE ACCIDENT TRANSMITTER (ESP32 + LoRa SX1278 + NEO-6M GPS + Button)
 *
 * Libraries required (Arduino Library Manager):
 *   1. LoRa by Sandeep Mistry
 *   2. TinyGPSPlus by Mikal Hart
 *
 * Controls:
 *   - Short press on GPIO 27 (< 2.5s): Sends ACCIDENT alert (repeated 3x with same ID)
 *   - Long press on GPIO 27 (>= 2.5s): Sends CANCEL for the last active alert ID
 */

#include <SPI.h>
#include <LoRa.h>
#include <TinyGPSPlus.h>

// ================= VEHICLE CONFIG =================
#define NODE_ID       "N1"
#define VEHICLE_NO    "MH20AB1234"

// Set to true ONLY for indoor desk testing when NEO-6M has no satellite fix
#define USE_DEMO_FALLBACK_GPS false
#define DEMO_LAT      19.876543
#define DEMO_LNG      75.343210

// ================= LORA PINS ======================
#define LORA_SCK      18
#define LORA_MISO     19
#define LORA_MOSI     23
#define LORA_SS       5
#define LORA_RST      14
#define LORA_DIO0     26

// ================= GPS PINS =======================
#define GPS_RX        32
#define GPS_TX        33
#define GPS_BAUD      9600

// ================= BUTTON =========================
#define BUTTON_PIN    27

TinyGPSPlus gps;

// Cached last valid GPS fix
bool hasValidFix = false;
double lastLat = 0.0;
double lastLng = 0.0;
float lastSpeed = 0.0;

// Alert state & deduplication ID
unsigned long alertSeq = 100000;
String activeAlertId = "";
int remainingRepeats = 0;
unsigned long lastRepeatMs = 0;
const unsigned long repeatIntervalMs = 1500;

// Periodic GPS log/beacon interval (optional monitoring on Node 2 Serial)
unsigned long lastGpsBeaconMs = 0;
const unsigned long gpsBeaconIntervalMs = 5000;

// Button debounce & short/long press tracking
bool lastReading = HIGH;
bool stableState = HIGH;
unsigned long lastDebounceTime = 0;
unsigned long pressStartTime = 0;
bool longPressHandled = false;
const unsigned long debounceDelayMs = 50;
const unsigned long longPressMs = 2500;

void sendLoRaPacket(const String& payload) {
  Serial.print("[LORA TX] ");
  Serial.println(payload);

  LoRa.beginPacket();
  LoRa.print(payload);
  int result = LoRa.endPacket();

  if (result == 1) {
    Serial.println("[SUCCESS] LoRa packet sent");
  } else {
    Serial.println("[ERROR] LoRa transmission failed");
  }
}

void triggerAccident() {
  double lat = lastLat;
  double lng = lastLng;
  float speed = lastSpeed;

  if (!hasValidFix) {
    if (USE_DEMO_FALLBACK_GPS) {
      lat = DEMO_LAT;
      lng = DEMO_LNG;
      speed = 0.0;
      Serial.println("[WARN] No GPS fix; using DEMO fallback coordinates");
    } else {
      Serial.println("[ERROR] Cannot send ACCIDENT: No valid GPS fix yet!");
      return;
    }
  }

  alertSeq++;
  uint32_t randSuffix = esp_random() % 900 + 100;
  activeAlertId = String(NODE_ID) + "-" + String(alertSeq) + String(randSuffix);

  char packet[160];
  snprintf(
    packet,
    sizeof(packet),
    "ACCIDENT,%s,%s,%.6f,%.6f,%.2f,%s",
    activeAlertId.c_str(),
    VEHICLE_NO,
    lat,
    lng,
    speed,
    NODE_ID
  );

  Serial.println("\n========== ACCIDENT TRIGGERED ==========");
  sendLoRaPacket(String(packet));

  // Repeat 2 more times (total 3x) for LoRa reliability; app deduplicates by ID
  remainingRepeats = 2;
  lastRepeatMs = millis();
}

void triggerCancel() {
  if (activeAlertId.length() == 0) {
    Serial.println("[INFO] No active alert to cancel.");
    return;
  }

  String packet = "CANCEL," + activeAlertId;
  Serial.println("\n========== ACCIDENT CANCELLED ==========");
  sendLoRaPacket(packet);
  delay(300);
  sendLoRaPacket(packet);

  activeAlertId = "";
  remainingRepeats = 0;
}

void setup() {
  Serial.begin(115200);
  delay(1000);

  Serial.println("\n================================");
  Serial.println(" NODE 1 - ACCIDENT TRANSMITTER");
  Serial.println("================================");

  pinMode(BUTTON_PIN, INPUT_PULLUP);

  Serial2.begin(GPS_BAUD, SERIAL_8N1, GPS_RX, GPS_TX);
  Serial.println("[GPS] NEO-6M Initialized (RX=32, TX=33)");

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_SS);
  LoRa.setPins(LORA_SS, LORA_RST, LORA_DIO0);

  if (!LoRa.begin(433E6)) {
    Serial.println("[ERROR] LoRa initialization FAILED!");
    while (true) {
      delay(1000);
    }
  }

  LoRa.setSyncWord(0x12);
  LoRa.setSpreadingFactor(7);
  LoRa.setSignalBandwidth(125E3);
  LoRa.setTxPower(17);

  Serial.println("[SUCCESS] LoRa Initialized (433 MHz, SyncWord 0x12)");
  Serial.println("[READY] Short press GPIO27 = ACCIDENT | Long press (2.5s) = CANCEL");
}

void loop() {
  // 1. Continuously feed GPS parser
  while (Serial2.available()) {
    gps.encode(Serial2.read());
  }

  if (gps.location.isValid() && gps.location.age() < 3000) {
    double lat = gps.location.lat();
    double lng = gps.location.lng();
    if (!(lat == 0.0 && lng == 0.0)) {
      hasValidFix = true;
      lastLat = lat;
      lastLng = lng;
      lastSpeed = gps.speed.isValid() ? gps.speed.kmph() : 0.0;
    }
  }

  // 2. Optional periodic GPS status beacon (every 5s)
  if (millis() - lastGpsBeaconMs >= gpsBeaconIntervalMs) {
    lastGpsBeaconMs = millis();
    if (hasValidFix) {
      char gpsPacket[120];
      snprintf(
        gpsPacket,
        sizeof(gpsPacket),
        "GPS,%.6f,%.6f,%.2f,%.2f,%d",
        lastLat,
        lastLng,
        gps.altitude.meters(),
        lastSpeed,
        gps.satellites.value()
      );
      sendLoRaPacket(String(gpsPacket));
    } else {
      Serial.println("[GPS] Waiting for valid satellite fix...");
    }
  }

  // 3. Repeat active ACCIDENT packet if queued
  if (remainingRepeats > 0 && activeAlertId.length() > 0 &&
      (millis() - lastRepeatMs >= repeatIntervalMs)) {
    lastRepeatMs = millis();
    remainingRepeats--;

    char packet[160];
    snprintf(
      packet,
      sizeof(packet),
      "ACCIDENT,%s,%s,%.6f,%.6f,%.2f,%s",
      activeAlertId.c_str(),
      VEHICLE_NO,
      lastLat,
      lastLng,
      lastSpeed,
      NODE_ID
    );
    sendLoRaPacket(String(packet));
  }

  // 4. Button debounce + short/long press handling
  bool reading = digitalRead(BUTTON_PIN);
  if (reading != lastReading) {
    lastDebounceTime = millis();
  }

  if ((millis() - lastDebounceTime) > debounceDelayMs) {
    if (reading != stableState) {
      stableState = reading;
      if (stableState == LOW) {
        pressStartTime = millis();
        longPressHandled = false;
      } else {
        // Released before longPressMs => Short press = ACCIDENT
        if (!longPressHandled) {
          triggerAccident();
        }
      }
    }

    if (stableState == LOW && !longPressHandled &&
        (millis() - pressStartTime >= longPressMs)) {
      longPressHandled = true;
      triggerCancel();
    }
  }

  lastReading = reading;
}
