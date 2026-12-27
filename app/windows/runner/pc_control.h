#ifndef RUNNER_PC_CONTROL_H_
#define RUNNER_PC_CONTROL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Channel "flawless/pc": "video" and "key" return the
// main screen as H.264, "input"
// moves the mouse or presses keys.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreatePcChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_PC_CONTROL_H_
