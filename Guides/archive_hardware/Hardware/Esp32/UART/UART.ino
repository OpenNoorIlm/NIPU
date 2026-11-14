void setup() {
  Serial.begin(115200);
  Serial2.begin(115200, SERIAL_8N1, 26, 25); 

  // Serial.write("[relay] ready GPIO26=RX GPIO25=TX @115200\nBismillah, Beginning UART process");
}
void loop() {
  while (Serial2.available()) Serial.write(Serial2.read());
  while (Serial.available())  Serial2.write(Serial.read());
}