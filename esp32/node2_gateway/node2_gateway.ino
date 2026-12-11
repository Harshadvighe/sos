/*
 * NODE 2 - LORA TO WIFI/MQTT GATEWAY (ESP32 + LoRa SX1278 + WiFi)
 *
 * Libraries required (Arduino Library Manager):
 *   1. LoRa by Sandeep Mistry
 *   2. PubSubClient by Nick O'Leary
 *
 * Matches Flutter app config (lib/config/app_config.dart):
 *   - Broker: broker.emqx.io:1883
 *   - Topics:
 *       acc_k7x2m9qp4v/v1/alert      (publish JSON)
 *       acc_k7x2m9qp4v/v1/cancel     (publish JSON)
 *       acc_k7x2m9qp4v/v1/alert_ack  (subscribe for hospital ack)
 */

#include <SPI.h>
#include <LoRa.h>
#include <WiFi.h>
#include <PubSubClient.h>

// ================= WIFI CREDENTIALS =================
const char* WIFI_SSID     = "YOUR_WIFI_SSID";
const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";

// ================= MQTT BROKER CONFIG ===============
const char* MQTT_HOST     = "broker.emqx.io";
const int   MQTT_PORT     = 1883;
const char* MQTT_USER     = "";
const char* MQTT_PASS     = "";
const char* ROOT_TOPIC    = "acc_k7x2m9qp4v";

// ================= LORA PINS ========================
#define LORA_SCK      18
#define LORA_MISO     19
#define LORA_MOSI     23
#define LORA_SS       5
#define LORA_RST      14
#define LORA_DIO0     26

#define LED_PIN       25

WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);

String topicAlert;
String topicCancel;
String topicAck;
String mqttClientId;

unsigned long receivedCount = 0;
unsigned long lastMqttRetryMs = 0;

void mqttCallback(char* topic, byte* payload, unsigned int length) {
  String msg;
  msg.reserve(length);
  for (unsigned int i = 0; i < length; i++) {
    msg += (char)payload[i];
  }
  Serial.print("[MQTT RX] ");
  Serial.print(topic);
  Serial.print(" -> ");
  Serial.println(msg);

  if (String(topic) == topicAck) {
    Serial.println("[INFO] Hospital acknowledged alert!");
    digitalWrite(LED_PIN, LOW);
  }
}

void ensureWiFiConnected() {
  if (WiFi.status() == WL_CONNECTED) return;

  Serial.print("[WIFI] Connecting to ");
  Serial.println(WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 15000) {
    delay(300);
    Serial.print(".");
  }
  Serial.println();

  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("[WIFI] Connected! IP: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("[WIFI] Connection timeout, will retry.");
  }
}

void ensureMqttConnected() {
  if (WiFi.status() != WL_CONNECTED) return;
  if (mqtt.connected()) return;
  if (millis() - lastMqttRetryMs < 4000) return;
  lastMqttRetryMs = millis();

  Serial.print("[MQTT] Connecting to ");
  Serial.print(MQTT_HOST);
  Serial.print(" as ");
  Serial.println(mqttClientId);

  bool ok;
  if (strlen(MQTT_USER) > 0) {
    ok = mqtt.connect(mqttClientId.c_str(), MQTT_USER, MQTT_PASS);
  } else {
    ok = mqtt.connect(mqttClientId.c_str());
  }

  if (ok) {
    Serial.println("[MQTT] Connected!");
    mqtt.subscribe(topicAck.c_str(), 1);
    Serial.print("[MQTT] Subscribed: ");
    Serial.println(topicAck);
  } else {
    Serial.print("[MQTT] Connect failed, rc=");
    Serial.println(mqtt.state());
  }
}

void handleAccidentPacket(const String& raw) {
  // Expected: ACCIDENT,<id>,<vehicle>,<lat>,<lng>,<speed>,<node>
  int p1 = raw.indexOf(',');
  int p2 = raw.indexOf(',', p1 + 1);
  int p3 = raw.indexOf(',', p2 + 1);
  int p4 = raw.indexOf(',', p3 + 1);
  int p5 = raw.indexOf(',', p4 + 1);
  int p6 = raw.indexOf(',', p5 + 1);

  if (p1 < 0 || p2 < 0 || p3 < 0 || p4 < 0 || p5 < 0 || p6 < 0) {
    Serial.println("[ERROR] Malformed ACCIDENT LoRa packet");
    return;
  }

  String id      = raw.substring(p1 + 1, p2);
  String vehicle = raw.substring(p2 + 1, p3);
  double lat     = raw.substring(p3 + 1, p4).toDouble();
  double lng     = raw.substring(p4 + 1, p5).toDouble();
  double speed   = raw.substring(p5 + 1, p6).toDouble();
  String node    = raw.substring(p6 + 1);

  if (id.length() == 0 || (lat == 0.0 && lng == 0.0) ||
      lat < -90.0 || lat > 90.0 || lng < -180.0 || lng > 180.0) {
    Serial.println("[WARN] Invalid coordinates or ID, skipping MQTT publish");
    return;
  }

  char jsonBuf[256];
  snprintf(
    jsonBuf,
    sizeof(jsonBuf),
    "{\"id\":\"%s\",\"type\":\"ACCIDENT\",\"vehicle\":\"%s\","
    "\"lat\":%.6f,\"lng\":%.6f,\"speed\":%.2f,\"ts\":%lu,\"node\":\"%s\"}",
    id.c_str(),
    vehicle.c_str(),
    lat,
    lng,
    speed,
    (unsigned long)(millis() / 1000),
    node.c_str()
  );

  digitalWrite(LED_PIN, HIGH);
  ensureMqttConnected();

  if (mqtt.connected()) {
    bool sent = mqtt.publish(topicAlert.c_str(), jsonBuf, false);
    Serial.print("[MQTT TX] ");
    Serial.print(topicAlert);
    Serial.print(" -> ");
    Serial.println(jsonBuf);
    Serial.println(sent ? "[SUCCESS] Alert published!" : "[ERROR] Publish failed!");
  } else {
    Serial.println("[ERROR] MQTT offline; could not publish alert");
  }
}

void handleCancelPacket(const String& raw) {
  // Expected: CANCEL,<id>
  int comma = raw.indexOf(',');
  if (comma < 0) return;
  String id = raw.substring(comma + 1);
  id.trim();
  if (id.length() == 0) return;

  char jsonBuf[128];
  snprintf(jsonBuf, sizeof(jsonBuf), "{\"id\":\"%s\",\"type\":\"CANCEL\"}", id.c_str());

  digitalWrite(LED_PIN, LOW);
  ensureMqttConnected();

  if (mqtt.connected()) {
    bool sent = mqtt.publish(topicCancel.c_str(), jsonBuf, false);
    Serial.print("[MQTT TX] ");
    Serial.print(topicCancel);
    Serial.print(" -> ");
    Serial.println(jsonBuf);
    Serial.println(sent ? "[SUCCESS] Cancel published!" : "[ERROR] Cancel publish failed!");
  }
}

void handleGpsBeacon(const char* data) {
  float lat, lng, alt, speed;
  int sats;
  if (sscanf(data, "GPS,%f,%f,%f,%f,%d", &lat, &lng, &alt, &speed, &sats) == 5) {
    Serial.printf("[GPS BEACON] %.6f, %.6f | Speed: %.1f km/h | Sats: %d\n",
                  lat, lng, speed, sats);
  }
}

void setup() {
  Serial.begin(115200);
  delay(1000);

  Serial.println("\n================================");
  Serial.println(" NODE 2 - LORA TO MQTT GATEWAY");
  Serial.println("================================");

  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, LOW);

  topicAlert  = String(ROOT_TOPIC) + "/v1/alert";
  topicCancel = String(ROOT_TOPIC) + "/v1/cancel";
  topicAck    = String(ROOT_TOPIC) + "/v1/alert_ack";

  uint64_t chipId = ESP.getEfuseMac();
  mqttClientId = "acc_gw_" + String((uint32_t)(chipId >> 32), HEX) +
                 String((uint32_t)chipId, HEX);

  SPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_SS);
  LoRa.setPins(LORA_SS, LORA_RST, LORA_DIO0);

  if (!LoRa.begin(433E6)) {
    Serial.println("[ERROR] LoRa initialization failed!");
    while (true) delay(1000);
  }

  LoRa.setSyncWord(0x12);
  LoRa.setSpreadingFactor(7);
  LoRa.setSignalBandwidth(125E3);
  Serial.println("[SUCCESS] LoRa initialized (433 MHz, SyncWord 0x12)");

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setBufferSize(512);
  mqtt.setKeepAlive(30);
  mqtt.setCallback(mqttCallback);

  ensureWiFiConnected();
  ensureMqttConnected();
  Serial.println("[READY] Gateway listening for Node 1 LoRa packets...");
}

void loop() {
  ensureWiFiConnected();
  ensureMqttConnected();
  mqtt.loop();

  int packetSize = LoRa.parsePacket();
  if (packetSize) {
    char receivedMessage[256];
    int index = 0;
    while (LoRa.available() && index < (int)sizeof(receivedMessage) - 1) {
      receivedMessage[index++] = (char)LoRa.read();
    }
    receivedMessage[index] = '\0';
    receivedCount++;

    Serial.println("\n----------------------------------");
    Serial.print("[LORA RX #");
    Serial.print(receivedCount);
    Serial.print("] ");
    Serial.println(receivedMessage);
    Serial.printf("[INFO] RSSI: %d dBm | SNR: %.1f dB\n",
                  LoRa.packetRssi(), LoRa.packetSnr());

    if (strncmp(receivedMessage, "ACCIDENT,", 9) == 0) {
      handleAccidentPacket(String(receivedMessage));
    } else if (strncmp(receivedMessage, "CANCEL,", 7) == 0) {
      handleCancelPacket(String(receivedMessage));
    } else if (strncmp(receivedMessage, "GPS,", 4) == 0) {
      handleGpsBeacon(receivedMessage);
    } else {
      Serial.println("[WARN] Unknown LoRa packet ignored");
    }
    Serial.println("----------------------------------");
  }
}
