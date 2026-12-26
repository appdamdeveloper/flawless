#ifndef RUNNER_DROP_FOLDER_H_
#define RUNNER_DROP_FOLDER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Channel "flawless/drop": "folder" returns the folder under the mouse. Null
// means our own window, an empty string means there is no folder there.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateDropChannel(flutter::BinaryMessenger* messenger, HWND own_window);

#endif  // RUNNER_DROP_FOLDER_H_
