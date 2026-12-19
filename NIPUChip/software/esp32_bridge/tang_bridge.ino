/*
 * tang_bridge.ino - transparent binary UART bridge ESP32 <-> Tang Primer 20K
 *                   with bit-level counters.
 *
 * USB Serial (115200)  <->  Serial2 (115200) on TANG_RX / TANG_TX.
 * Every byte is forwarded unchanged in both directions (no line buffering,
 * no String, no NUL truncation), so NIPU binary packets pass through.
 *
 * Diagnostics: send A5 5A 01 from the host. The ESP answers
 *   A5 5A 01 <host->tang u32 LE> <tang->host u32 LE>
 * and does not forward the query to the Tang. Any other A5 5A is forwarded
 * (the Tang parser ignores non-0xAA bytes anyway).
 */

#define TANG_RX 26   // ESP32 RX  <- Tang Primer TX
#define TANG_TX 25   // ESP32 TX  -> Tang Primer RX

static uint32_t n_to_tang = 0, n_from_tang = 0;
static uint8_t  held[2];
static int      nheld = 0;

static void flush_held() {
    for (int k = 0; k < nheld; k++) { Serial2.write(held[k]); n_to_tang++; }
    nheld = 0;
}

void setup() {
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, TANG_RX, TANG_TX);
    Serial.setTimeout(0);
}

void loop() {
    // Tang -> PC
    while (Serial2.available()) {
        int c = Serial2.read();
        if (c < 0) break;
        n_from_tang++;
        Serial.write((uint8_t)c);
    }

    // PC -> Tang, watching for the A5 5A 01 query
    while (Serial.available()) {
        uint8_t c = Serial.read();
        if (nheld == 0 && c == 0xA5) { held[nheld++] = c; continue; }
        if (nheld == 1 && c == 0x5A) { held[nheld++] = c; continue; }
        if (nheld == 2 && c == 0x01) {
            nheld = 0;
            uint8_t rsp[12] = {0xA5, 0x5A, 0x01};
            for (int k = 0; k < 4; k++) rsp[3 + k] = (n_to_tang  >> (8 * k)) & 0xFF;
            for (int k = 0; k < 4; k++) rsp[7 + k] = (n_from_tang >> (8 * k)) & 0xFF;
            Serial.write(rsp, sizeof(rsp));
            continue;
        }
        flush_held();
        if (c == 0xA5) { held[nheld++] = c; }
        else           { Serial2.write(c); n_to_tang++; }
    }
}
