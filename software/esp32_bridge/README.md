# ESP32 UART bridge for NIPU

Transparent byte bridge between the host (USB serial, CP2102) and the Tang
Primer 20K UART:

- Serial  (USB)     115200
- Serial2 (Tang)    115200, RX = GPIO26 <- Tang TX, TX = GPIO25 -> Tang RX

Build/upload with the Arduino ESP32 core, board **ESP32 Dev Module**:

    arduino-cli compile --fqbn esp32:esp32:esp32 software/esp32_bridge
    arduino-cli upload -p /dev/ttyUSB0 --fqbn esp32:esp32:esp32 software/esp32_bridge

Every byte is forwarded unchanged in both directions (no line buffering),
so NIPU binary packets pass through.
