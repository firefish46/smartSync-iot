#include <dummy.h>
#include <WiFi.h>
#include <Firebase_ESP_Client.h>
#include <ESP32Servo.h>
#include <DHT.h>

// WiFi credentials
#define WIFI_SSID ""
#define WIFI_PASSWORD ""

// Firebase credentials
#define FIREBASE_HOST ""
#define FIREBASE_AUTH ""

// Sensor and actuator pins
#define SERVO_PIN 13       // Servo for door lock
#define DHT_PIN 14         // DHT11 temperature sensor
#define WATER_LEVEL_PIN 34 // Analog pin for water level sensor
#define TRIG_PIN 25        // HC-SR04 trigger pin
#define ECHO_PIN 26        // HC-SR04 echo pin
#define BELL_SWITCH_PIN 27 // Corning bell switch pin
#define LIGHT_PIN 32       // Light control pin
#define DC_MOTOR_PIN 33    // DC motor control pin
#define FAN_PIN 15         // Fan control pin

// Servo positions
#define LOCK_POSITION 0
#define UNLOCK_POSITION 90

// Sensor thresholds and timing
#define DISTANCE_THRESHOLD 50 // Distance in cm (50cm threshold)
#define TIME_THRESHOLD 5000   // 5 seconds in milliseconds
#define DHT_TYPE DHT11        // DHT11 sensor type

Servo servo;
FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;
DHT dht(DHT_PIN, DHT_TYPE);

unsigned long personDetectedTime = 0;
bool personNearDoor = false;

void setup() {
  Serial.begin(115200);

  // Initialize servo
  servo.attach(SERVO_PIN);
  servo.write(LOCK_POSITION);

  // Initialize sensors
  dht.begin();
  pinMode(WATER_LEVEL_PIN, INPUT);
  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);` nbb`
  pinMode(BELL_SWITCH_PIN, INPUT_PULLUP); // Pull-up for switch

  // Initialize actuators
  pinMode(LIGHT_PIN, OUTPUT);
  pinMode(DC_MOTOR_PIN, OUTPUT);
  pinMode(FAN_PIN, OUTPUT);
  digitalWrite(LIGHT_PIN, LOW);    // Start with light off
  digitalWrite(DC_MOTOR_PIN, LOW); // Start with motor off
  digitalWrite(FAN_PIN, LOW);      // Start with fan off

  // Connect to Wi-Fi
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Connecting to Wi-Fi");
  while (WiFi.status() != WL_CONNECTED) {
    Serial.print(".");
    delay(500);
  }
  Serial.println();
  Serial.println("Connected to Wi-Fi");

  // Initialize Firebase
  config.host = FIREBASE_HOST;
  config.signer.tokens.legacy_token = FIREBASE_AUTH;
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);
}

float readDistance() {
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);
  
  long duration = pulseIn(ECHO_PIN, HIGH);
  float distance = duration * 0.034 / 2; // Convert to cm
  return distance;
}

void logBellPress() {
  if (Firebase.RTDB.pushTimestamp(&fbdo, "/bell/presses")) {
    String path = fbdo.pushName();
    Firebase.RTDB.setBool(&fbdo, path + "/pressed", true);
    Serial.println("Bell press logged to Firebase");
  } else {
    Serial.println("Failed to log bell press: " + fbdo.errorReason());
  }
}

void loop() {
  // Read lock status from Firebase
  if (Firebase.RTDB.getBool(&fbdo, "/door/lockStatus")) {
    if (fbdo.dataType() == "boolean") {
      bool isLocked = fbdo.boolData();
      Serial.print("Door status: ");
      Serial.println(isLocked ? "Locked" : "Unlocked");
      servo.write(isLocked ? LOCK_POSITION : UNLOCK_POSITION);
    }
  } else {
    Serial.println("Failed to read lock status: " + fbdo.errorReason());
  }

  // Read light status from Firebase
  if (Firebase.RTDB.getBool(&fbdo, "/actuators/light")) {
    if (fbdo.dataType() == "boolean") {
      bool lightState = fbdo.boolData();
      digitalWrite(LIGHT_PIN, lightState ? HIGH : LOW);
      Serial.print("Light status: ");
      Serial.println(lightState ? "On" : "Off");
    }
  } else {
    Serial.println("Failed to read light status: " + fbdo.errorReason());
  }

  // Read DC motor status from Firebase
  if (Firebase.RTDB.getBool(&fbdo, "/actuators/dcMotor")) {
    if (fbdo.dataType() == "boolean") {
      bool motorState = fbdo.boolData();
      digitalWrite(DC_MOTOR_PIN, motorState ? HIGH : LOW);
      Serial.print("DC Motor status: ");
      Serial.println(motorState ? "On" : "Off");
    }
  } else {
    Serial.println("Failed to read DC motor status: " + fbdo.errorReason());
  }

  // Read fan status from Firebase
  if (Firebase.RTDB.getBool(&fbdo, "/actuators/fan")) {
    if (fbdo.dataType() == "boolean") {
      bool fanState = fbdo.boolData();
      digitalWrite(FAN_PIN, fanState ? HIGH : LOW);
      Serial.print("Fan status: ");
      Serial.println(fanState ? "On" : "Off");
    }
  } else {
    Serial.println("Failed to read fan status: " + fbdo.errorReason());
  }

  // Read temperature and humidity
  float temperature = dht.readTemperature();
  float humidity = dht.readHumidity();
  if (!isnan(temperature) && !isnan(humidity)) {
    Firebase.RTDB.setFloat(&fbdo, "/sensors/temperature", temperature);
    Firebase.RTDB.setFloat(&fbdo, "/sensors/humidity", humidity);
    Serial.printf("Temperature: %.1f°C, Humidity: %.1f%%\n", temperature, humidity);
  } else {
    Serial.println("Failed to read DHT11 sensor");
  }

  // Read water level
  int waterLevel = analogRead(WATER_LEVEL_PIN);
  Firebase.RTDB.setInt(&fbdo, "/sensors/waterLevel", waterLevel);
  Serial.printf("Water Level: %d\n", waterLevel);

  // Read distance from sonar
  float distance = readDistance();
  Firebase.RTDB.setFloat(&fbdo, "/sensors/distance", distance);
  Serial.printf("Distance: %.1f cm\n", distance);

  // Check for person near door
  if (distance < DISTANCE_THRESHOLD && !personNearDoor) {
    personDetectedTime = millis();
    personNearDoor = true;
  } else if (distance >= DISTANCE_THRESHOLD) {
    personNearDoor = false;
  }

  // Log bell press if person is near door for over 5 seconds
  if (personNearDoor && (millis() - personDetectedTime >= TIME_THRESHOLD)) {
    logBellPress();
    personNearDoor = false; // Reset to avoid multiple logs
  }

  // Check corning bell switch
  if (digitalRead(BELL_SWITCH_PIN) == LOW) { // Active low switch
    logBellPress();
    delay(200); // Debounce
  }

  delay(1000); // Check every second
}