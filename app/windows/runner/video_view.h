#ifndef RUNNER_VIDEO_VIEW_H_
#define RUNNER_VIDEO_VIEW_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter_plugin_registrar.h>

#include <memory>

// Channel "flawless/video": decodes H.264 into a Flutter texture.
// "open" returns the texture id, then "keyFrame" and "frame" take the bytes,
// "status" returns {ms, error} and "close" ends it.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateVideoChannel(flutter::BinaryMessenger* messenger,
                   FlutterDesktopPluginRegistrarRef registrar);

#endif  // RUNNER_VIDEO_VIEW_H_
