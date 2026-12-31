#include "elaraby_platform_channels.h"

#include <windows.h>
#include <dpapi.h>
#include <shlobj.h>
#include <wininet.h>

#include <cstdint>
#include <cstring>
#include <string>
#include <thread>
#include <vector>

namespace {

constexpr char kStorageChannelName[] = "com.elaraby.vpn/storage";
constexpr char kMethodGetAppStorageDir[] = "getAppStorageDir";
constexpr char kErrorStorageDirFailed[] = "STORAGE_DIR_FAILED";

constexpr char kDpapiChannelName[] = "com.elaraby.vpn/dpapi";
constexpr char kMethodWrapKey[] = "wrapKey";
constexpr char kMethodUnwrapKey[] = "unwrapKey";

constexpr char kErrorInvalidKeyLength[] = "INVALID_KEY_LENGTH";
constexpr char kErrorKeyWrapFailed[] = "KEY_WRAP_FAILED";
constexpr char kErrorKeyUnwrapFailed[] = "KEY_UNWRAP_FAILED";

constexpr char kSystemProxyChannelName[] = "com.elaraby.vpn/system_proxy";
constexpr char kMethodEnableProxy[] = "enableProxy";
constexpr char kMethodDisableProxy[] = "disableProxy";
constexpr char kArgHost[] = "host";
constexpr char kArgPort[] = "port";
constexpr char kErrorInvalidProxyArgs[] = "INVALID_PROXY_ARGS";
constexpr char kErrorSystemProxyFailed[] = "SYSTEM_PROXY_FAILED";

constexpr wchar_t kAppStorageFolderName[] = L"ELARABY VPN";
constexpr uint8_t kDpapiFormatVersion = 0x01;
constexpr size_t kExpectedKeyLengthBytes = 32;
constexpr char kDpapiEntropy[] = "com.elaraby.vpn.vault.master_key.v1";

constexpr wchar_t kInternetSettingsRegPath[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";
constexpr wchar_t kRegValueProxyEnable[] = L"ProxyEnable";
constexpr wchar_t kRegValueProxyServer[] = L"ProxyServer";
constexpr wchar_t kRegValueProxyOverride[] = L"ProxyOverride";
constexpr wchar_t kDefaultProxyOverride[] =
    L"localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;"
    L"172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;"
    L"172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>";

bool WideToUtf8(const std::wstring& wide, std::string* utf8_out) {
  if (wide.empty()) {
    return false;
  }
  const int required = WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, wide.data(),
      static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
  if (required <= 0) {
    return false;
  }
  std::string result(static_cast<size_t>(required), '\0');
  const int written = WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, wide.data(),
      static_cast<int>(wide.size()), result.data(), required, nullptr, nullptr);
  if (written != required) {
    return false;
  }
  *utf8_out = std::move(result);
  return true;
}

bool ResolveAppStorageDirUtf8(std::string* path_out) {
  PWSTR local_app_data = nullptr;
  const HRESULT hr = SHGetKnownFolderPath(
      FOLDERID_LocalAppData, KF_FLAG_CREATE, nullptr, &local_app_data);
  if (FAILED(hr) || local_app_data == nullptr) {
    if (local_app_data != nullptr) {
      CoTaskMemFree(local_app_data);
    }
    return false;
  }

  std::wstring dir_path(local_app_data);
  CoTaskMemFree(local_app_data);

  if (dir_path.empty()) {
    return false;
  }
  if (dir_path.back() != L'\\' && dir_path.back() != L'/') {
    dir_path.push_back(L'\\');
  }
  dir_path.append(kAppStorageFolderName);

  if (!CreateDirectoryW(dir_path.c_str(), nullptr)) {
    const DWORD last_error = GetLastError();
    if (last_error != ERROR_ALREADY_EXISTS) {
      return false;
    }
  }

  const DWORD attrs = GetFileAttributesW(dir_path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES ||
      (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    return false;
  }

  return WideToUtf8(dir_path, path_out);
}

bool WrapKeyWithDpapi(const std::vector<uint8_t>& raw_key,
                      std::vector<uint8_t>* wrapped_out) {
  if (raw_key.size() != kExpectedKeyLengthBytes) {
    return false;
  }

  // Copy raw key into a mutable buffer because DATA_BLOB requires non-const
  // BYTE*; wipe it immediately after CryptProtectData returns.
  std::vector<uint8_t> mutable_key(raw_key.begin(), raw_key.end());
  DATA_BLOB input_blob{};
  input_blob.pbData = mutable_key.data();
  input_blob.cbData = static_cast<DWORD>(mutable_key.size());

  std::vector<uint8_t> entropy_bytes(
      kDpapiEntropy, kDpapiEntropy + std::strlen(kDpapiEntropy));
  DATA_BLOB entropy_blob{};
  entropy_blob.pbData = entropy_bytes.data();
  entropy_blob.cbData = static_cast<DWORD>(entropy_bytes.size());

  DATA_BLOB output_blob{};
  const BOOL ok = CryptProtectData(
      &input_blob, nullptr, &entropy_blob, nullptr, nullptr,
      CRYPTPROTECT_UI_FORBIDDEN, &output_blob);

  SecureZeroMemory(mutable_key.data(), mutable_key.size());

  if (!ok || output_blob.pbData == nullptr || output_blob.cbData == 0) {
    if (output_blob.pbData != nullptr) {
      LocalFree(output_blob.pbData);
    }
    return false;
  }

  std::vector<uint8_t> wrapped;
  wrapped.reserve(1 + static_cast<size_t>(output_blob.cbData));
  wrapped.push_back(kDpapiFormatVersion);
  wrapped.insert(wrapped.end(), output_blob.pbData,
                 output_blob.pbData + output_blob.cbData);

  LocalFree(output_blob.pbData);
  *wrapped_out = std::move(wrapped);
  return true;
}

bool UnwrapKeyWithDpapi(const std::vector<uint8_t>& wrapped_key,
                        std::vector<uint8_t>* raw_out) {
  if (wrapped_key.size() <= 1 || wrapped_key[0] != kDpapiFormatVersion) {
    return false;
  }

  std::vector<uint8_t> ciphertext(wrapped_key.begin() + 1, wrapped_key.end());
  DATA_BLOB input_blob{};
  input_blob.pbData = ciphertext.data();
  input_blob.cbData = static_cast<DWORD>(ciphertext.size());

  std::vector<uint8_t> entropy_bytes(
      kDpapiEntropy, kDpapiEntropy + std::strlen(kDpapiEntropy));
  DATA_BLOB entropy_blob{};
  entropy_blob.pbData = entropy_bytes.data();
  entropy_blob.cbData = static_cast<DWORD>(entropy_bytes.size());

  DATA_BLOB output_blob{};
  const BOOL ok = CryptUnprotectData(
      &input_blob, nullptr, &entropy_blob, nullptr, nullptr,
      CRYPTPROTECT_UI_FORBIDDEN, &output_blob);

  if (!ok || output_blob.pbData == nullptr) {
    if (output_blob.pbData != nullptr) {
      LocalFree(output_blob.pbData);
    }
    return false;
  }

  bool valid = false;
  if (output_blob.cbData == kExpectedKeyLengthBytes) {
    raw_out->assign(output_blob.pbData,
                    output_blob.pbData + output_blob.cbData);
    valid = true;
  }

  SecureZeroMemory(output_blob.pbData, output_blob.cbData);
  LocalFree(output_blob.pbData);
  return valid;
}

bool ReadRegDword(HKEY key, const wchar_t* name, uint32_t* value_out) {
  DWORD type = 0;
  DWORD data = 0;
  DWORD size = sizeof(data);
  const LSTATUS status = RegQueryValueExW(
      key, name, nullptr, &type, reinterpret_cast<LPBYTE>(&data), &size);
  if (status != ERROR_SUCCESS || type != REG_DWORD) {
    return false;
  }
  *value_out = static_cast<uint32_t>(data);
  return true;
}

bool ReadRegString(HKEY key, const wchar_t* name, std::wstring* value_out) {
  DWORD type = 0;
  DWORD size = 0;
  LSTATUS status =
      RegQueryValueExW(key, name, nullptr, &type, nullptr, &size);
  if (status != ERROR_SUCCESS || (type != REG_SZ && type != REG_EXPAND_SZ) ||
      size < sizeof(wchar_t)) {
    return false;
  }

  std::wstring buffer(size / sizeof(wchar_t), L'\0');
  status = RegQueryValueExW(key, name, nullptr, &type,
                            reinterpret_cast<LPBYTE>(buffer.data()), &size);
  if (status != ERROR_SUCCESS) {
    return false;
  }

  while (!buffer.empty() && buffer.back() == L'\0') {
    buffer.pop_back();
  }
  *value_out = std::move(buffer);
  return true;
}

bool WriteRegDword(HKEY key, const wchar_t* name, uint32_t value) {
  const DWORD data = static_cast<DWORD>(value);
  return RegSetValueExW(key, name, 0, REG_DWORD,
                        reinterpret_cast<const BYTE*>(&data),
                        sizeof(data)) == ERROR_SUCCESS;
}

bool WriteRegString(HKEY key, const wchar_t* name, const std::wstring& value) {
  const DWORD byte_size =
      static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t));
  return RegSetValueExW(key, name, 0, REG_SZ,
                        reinterpret_cast<const BYTE*>(value.c_str()),
                        byte_size) == ERROR_SUCCESS;
}

void NotifySystemProxyChangedSync() {
  InternetSetOptionW(nullptr, INTERNET_OPTION_SETTINGS_CHANGED, nullptr, 0);
  InternetSetOptionW(nullptr, INTERNET_OPTION_REFRESH, nullptr, 0);
}

void NotifySystemProxyChangedAsync() {
  std::thread([]() { NotifySystemProxyChangedSync(); }).detach();
}

}  // namespace

ElarabyPlatformChannels::ElarabyPlatformChannels(
    flutter::FlutterEngine* engine) {
  if (engine == nullptr) {
    return;
  }

  storage_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          engine->messenger(), kStorageChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  storage_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleStorageCall(call, std::move(result));
      });

  dpapi_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          engine->messenger(), kDpapiChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  dpapi_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleDpapiCall(call, std::move(result));
      });

  system_proxy_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          engine->messenger(), kSystemProxyChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  system_proxy_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleSystemProxyCall(call, std::move(result));
      });
}

ElarabyPlatformChannels::~ElarabyPlatformChannels() {
  RestoreSystemProxyIfActive();
  if (system_proxy_channel_) {
    system_proxy_channel_->SetMethodCallHandler(nullptr);
  }
  if (storage_channel_) {
    storage_channel_->SetMethodCallHandler(nullptr);
  }
  if (dpapi_channel_) {
    dpapi_channel_->SetMethodCallHandler(nullptr);
  }
}

void ElarabyPlatformChannels::HandleStorageCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != kMethodGetAppStorageDir) {
    result->NotImplemented();
    return;
  }

  std::string path;
  if (!ResolveAppStorageDirUtf8(&path)) {
    result->Error(kErrorStorageDirFailed, "");
    return;
  }

  result->Success(flutter::EncodableValue(path));
}

void ElarabyPlatformChannels::HandleDpapiCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = call.arguments();
  if (call.method_name() == kMethodWrapKey) {
    if (args == nullptr) {
      result->Error(kErrorInvalidKeyLength, "");
      return;
    }
    const auto* raw_key = std::get_if<std::vector<uint8_t>>(args);
    if (raw_key == nullptr || raw_key->size() != kExpectedKeyLengthBytes) {
      result->Error(kErrorInvalidKeyLength, "");
      return;
    }

    std::vector<uint8_t> wrapped;
    if (!WrapKeyWithDpapi(*raw_key, &wrapped)) {
      result->Error(kErrorKeyWrapFailed, "");
      return;
    }
    result->Success(flutter::EncodableValue(wrapped));
    return;
  }

  if (call.method_name() == kMethodUnwrapKey) {
    if (args == nullptr) {
      result->Error(kErrorKeyUnwrapFailed, "");
      return;
    }
    const auto* wrapped_key = std::get_if<std::vector<uint8_t>>(args);
    if (wrapped_key == nullptr || wrapped_key->size() <= 1) {
      result->Error(kErrorKeyUnwrapFailed, "");
      return;
    }

    std::vector<uint8_t> unwrapped;
    if (!UnwrapKeyWithDpapi(*wrapped_key, &unwrapped)) {
      result->Error(kErrorKeyUnwrapFailed, "");
      return;
    }
    result->Success(flutter::EncodableValue(unwrapped));
    SecureZeroMemory(unwrapped.data(), unwrapped.size());
    return;
  }

  result->NotImplemented();
}

void ElarabyPlatformChannels::HandleSystemProxyCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == kMethodDisableProxy) {
    if (!RestoreSystemProxyIfActive()) {
      result->Error(kErrorSystemProxyFailed, "");
      return;
    }
    result->Success();
    return;
  }

  if (call.method_name() == kMethodEnableProxy) {
    const auto* args = call.arguments();
    if (args == nullptr) {
      result->Error(kErrorInvalidProxyArgs, "");
      return;
    }
    const auto* map = std::get_if<flutter::EncodableMap>(args);
    if (map == nullptr) {
      result->Error(kErrorInvalidProxyArgs, "");
      return;
    }

    const auto host_it = map->find(flutter::EncodableValue(kArgHost));
    const auto port_it = map->find(flutter::EncodableValue(kArgPort));
    if (host_it == map->end() || port_it == map->end()) {
      result->Error(kErrorInvalidProxyArgs, "");
      return;
    }

    const auto* host = std::get_if<std::string>(&host_it->second);
    const auto* port = std::get_if<int32_t>(&port_it->second);
    if (host == nullptr || port == nullptr || *port < 1 || *port > 65535) {
      result->Error(kErrorInvalidProxyArgs, "");
      return;
    }

    std::wstring proxy_server;
    if (*host == "127.0.0.1") {
      proxy_server = L"127.0.0.1:" + std::to_wstring(*port);
    } else if (*host == "::1") {
      proxy_server = L"[::1]:" + std::to_wstring(*port);
    } else {
      result->Error(kErrorInvalidProxyArgs, "");
      return;
    }

    if (!EnableSystemProxy(proxy_server)) {
      result->Error(kErrorSystemProxyFailed, "");
      return;
    }
    result->Success();
    return;
  }

  result->NotImplemented();
}

bool ElarabyPlatformChannels::EnableSystemProxy(
    const std::wstring& proxy_server) {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kInternetSettingsRegPath, 0,
                    KEY_QUERY_VALUE | KEY_SET_VALUE, &key) != ERROR_SUCCESS) {
    return false;
  }

  if (!proxy_applied_by_app_) {
    SavedProxyState snapshot{};
    snapshot.has_enable =
        ReadRegDword(key, kRegValueProxyEnable, &snapshot.enable_value);
    snapshot.has_server =
        ReadRegString(key, kRegValueProxyServer, &snapshot.server_value);
    snapshot.has_override =
        ReadRegString(key, kRegValueProxyOverride, &snapshot.override_value);
    saved_proxy_state_ = std::move(snapshot);
  }

  const bool wrote_server =
      WriteRegString(key, kRegValueProxyServer, proxy_server);
  const bool wrote_override =
      WriteRegString(key, kRegValueProxyOverride, kDefaultProxyOverride);
  const bool wrote_enable = WriteRegDword(key, kRegValueProxyEnable, 1);
  RegCloseKey(key);

  if (!wrote_server || !wrote_override || !wrote_enable) {
    return false;
  }

  proxy_applied_by_app_ = true;
  NotifySystemProxyChangedAsync();
  return true;
}

bool ElarabyPlatformChannels::RestoreSystemProxyIfActive() {
  if (!proxy_applied_by_app_) {
    return true;
  }

  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kInternetSettingsRegPath, 0,
                    KEY_SET_VALUE, &key) != ERROR_SUCCESS) {
    return false;
  }

  bool ok = true;
  if (saved_proxy_state_.has_enable) {
    ok = WriteRegDword(key, kRegValueProxyEnable,
                       saved_proxy_state_.enable_value) &&
         ok;
  } else {
    ok = WriteRegDword(key, kRegValueProxyEnable, 0) && ok;
  }

  if (saved_proxy_state_.has_server) {
    ok = WriteRegString(key, kRegValueProxyServer,
                        saved_proxy_state_.server_value) &&
         ok;
  } else {
    const LSTATUS del = RegDeleteValueW(key, kRegValueProxyServer);
    ok = (del == ERROR_SUCCESS || del == ERROR_FILE_NOT_FOUND) && ok;
  }

  if (saved_proxy_state_.has_override) {
    ok = WriteRegString(key, kRegValueProxyOverride,
                        saved_proxy_state_.override_value) &&
         ok;
  } else {
    const LSTATUS del = RegDeleteValueW(key, kRegValueProxyOverride);
    ok = (del == ERROR_SUCCESS || del == ERROR_FILE_NOT_FOUND) && ok;
  }

  RegCloseKey(key);

  proxy_applied_by_app_ = false;
  saved_proxy_state_ = SavedProxyState{};
  NotifySystemProxyChangedAsync();
  return ok;
}
