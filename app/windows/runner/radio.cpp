#include "radio.h"

#include <winrt/Windows.Devices.Bluetooth.Advertisement.h>
#include <winrt/Windows.Devices.WiFiDirect.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Storage.Streams.h>

#include <cstdint>
#include <cstdio>
#include <random>
#include <string>
#include <vector>

using namespace winrt::Windows::Devices::Bluetooth::Advertisement;
using namespace winrt::Windows::Devices::WiFiDirect;

namespace {

BluetoothLEAdvertisementPublisher ble{nullptr};
WiFiDirectAdvertisementPublisher wifi{nullptr};

// The phone makes the network's name and password from this number.
uint32_t Seed() {
  static const uint32_t seed = std::random_device{}();
  return seed;
}

bool BleWorks() {
  if (!ble) return false;
  const auto status = ble.Status();
  return status == BluetoothLEAdvertisementPublisherStatus::Waiting ||
         status == BluetoothLEAdvertisementPublisherStatus::Started;
}

bool WifiWorks() {
  if (!wifi) return false;
  const auto status = wifi.Status();
  return status == WiFiDirectAdvertisementPublisherStatus::Created ||
         status == WiFiDirectAdvertisementPublisherStatus::Started;
}

void StartBle(const char* name, int port) {
  const uint32_t seed = Seed();
  std::vector<uint8_t> data = {'F', 'L'};
  for (int shift = 24; shift >= 0; shift -= 8) {
    data.push_back(static_cast<uint8_t>(seed >> shift));
  }
  data.push_back(static_cast<uint8_t>(port >> 8));
  data.push_back(static_cast<uint8_t>(port & 255));
  // An advertisement is small: 16 bytes are left for the name.
  const std::string text = std::string(name).substr(0, 16);
  data.insert(data.end(), text.begin(), text.end());

  winrt::Windows::Storage::Streams::DataWriter writer;
  writer.WriteBytes(data);
  BluetoothLEManufacturerData entry;
  entry.CompanyId(0xFFFF);
  entry.Data(writer.DetachBuffer());
  ble = BluetoothLEAdvertisementPublisher();
  ble.Advertisement().ManufacturerData().Append(entry);
  ble.Start();
}

void StartWifi() {
  wchar_t ssid[32];
  wchar_t password[32];
  swprintf_s(ssid, L"DIRECT-FL-%08x", Seed());
  swprintf_s(password, L"flawless%08x", Seed());
  wifi = WiFiDirectAdvertisementPublisher();
  auto advertisement = wifi.Advertisement();
  advertisement.IsAutonomousGroupOwnerEnabled(true);
  auto legacy = advertisement.LegacySettings();
  legacy.IsEnabled(true);
  legacy.Ssid(ssid);
  winrt::Windows::Security::Credentials::PasswordCredential credential;
  credential.Password(password);
  legacy.Passphrase(credential);
  wifi.Start();
}

}  // namespace

void RadioStart(const char* name, int port) {
  // Each alone: one can work without the other.
  try {
    if (!BleWorks()) StartBle(name, port);
  } catch (...) {
    ble = nullptr;
  }
  try {
    if (!WifiWorks()) StartWifi();
  } catch (...) {
    wifi = nullptr;
  }
}

void RadioStop() {
  try {
    if (ble) ble.Stop();
    if (wifi) wifi.Stop();
  } catch (...) {
  }
  ble = nullptr;
  wifi = nullptr;
}

int RadioStatus() {
  try {
    return (BleWorks() ? 1 : 0) | (WifiWorks() ? 2 : 0);
  } catch (...) {
    return 0;
  }
}
