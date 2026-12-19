/*
 * tang_bridge.ino - transparent binary UART bridge ESP32 <-> Tang Primer 20K
 *
 * USB Serial (115200)  <->  Serial2 (115200) on TANG_RX / TANG_TX.
 * Every byte is forwarded unchanged in both directions (no line buffering,
 * no String, no NUL truncation), so NIPU binary packets pass through.
 */

#define TANG_RX 26   // ESP32 RX  <- Tang Primer TX
#define TANG_TX 25   // ESP32 TX  -> Tang Primer RX

void setup() {
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, TANG_RX, TANG_TX);
    Serial.setTimeout(0);
}

void loop() {
    while (Serial.available())  Serial2.write((uint8_t)Serial.read());   // PC -> Tang
    while (Serial2.available()) Serial.write((uint8_t)Serial2.read());   // Tang -> PC
}
