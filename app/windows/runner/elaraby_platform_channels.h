#ifndef RUNNER_ELARABY_PLATFORM_CHANNELS_H_
#define RUNNER_ELARABY_PLATFORM_CHANNELS_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <memory>
#include <string>

// Owns and registers ELARABY VPN's native Windows MethodChannels:
// - com.elaraby.vpn/storage: resolves %LOCALAPPDATA%\ELARABY VPN.
// - com.elaraby.vpn/dpapi: wraps/unwraps the 32-byte vault DEK using DPAPI
//   (CurrentUser scope, CRYPTPROTECT_UI_FORBIDDEN, domain-separated entropy).
// - com.elaraby.vpn/system_proxy: enables/restores per-user Windows System
//   Proxy settings (HKCU Internet Settings + WinINet refresh), automatically
//   restoring the previous settings when the window closes.
// - com.elaraby.vpn/windows_vpn: admin elevation checks/relaunch, Windows Job
//   Object (JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE) for xray.exe crash safety, and
//   real network adapter queries for TUN readiness and loop prevention.
//
// Security invariants:
// - Zero console/file logging and zero raw Win32 error text emission.
// - Sensitive key buffers are wiped with SecureZeroMemory before release.
class ElarabyPlatformChannels {
 public:
  explicit ElarabyPlatformChannels(flutter::FlutterEngine* engine);
  ~ElarabyPlatformChannels();

  ElarabyPlatformChannels(const ElarabyPlatformChannels&) = delete;
  ElarabyPlatformChannels& operator=(const ElarabyPlatformChannels&) = delete;

 private:
  struct SavedProxyState {
    bool has_enable = false;
    uint32_t enable_value = 0;
    bool has_server = false;
    std::wstring server_value;
    bool has_override = false;
    std::wstring override_value;
  };

  void HandleStorageCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void HandleDpapiCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void HandleSystemProxyCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void HandleWindowsVpnCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool EnableSystemProxy(const std::wstring& proxy_server);
  bool RestoreSystemProxyIfActive(bool sync_notify);
  bool EnsureJobObject();
  bool AttachProcessToJob(uint32_t pid);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      storage_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      dpapi_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_proxy_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      windows_vpn_channel_;

  HANDLE xray_job_handle_ = nullptr;
  bool proxy_applied_by_app_ = false;
  SavedProxyState saved_proxy_state_{};
};

#endif  // RUNNER_ELARABY_PLATFORM_CHANNELS_H_
