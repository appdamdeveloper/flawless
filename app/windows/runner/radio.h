// Lets a phone that shares no network find this computer (Bluetooth LE) and
// reach it (Wi-Fi Direct). Built apart, because C++/WinRT needs exceptions.
#ifndef RUNNER_RADIO_H_
#define RUNNER_RADIO_H_

// [name] is UTF-8. Starts again what stopped.
void RadioStart(const char* name, int port);
void RadioStop();
// 1: Bluetooth works. 2: Wi-Fi works.
int RadioStatus();

#endif  // RUNNER_RADIO_H_
