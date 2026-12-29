// One child per segment. FFmpeg opens the named pipe as its audio input.
// Capture starts on connection, and stops when FFmpeg closes its end.
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <algorithm>
#include <cstdio>
#include <string>

namespace {
using Microsoft::WRL::ComPtr;
constexpr DWORD kRate = 48000;
constexpr DWORD kFrameBytes = 4;  // Two signed 16-bit samples.
constexpr UINT64 kSecond = 10000000;  // WASAPI timestamps use 100 ns units.

UINT64 Now() {
  LARGE_INTEGER counter, frequency;
  QueryPerformanceCounter(&counter);
  QueryPerformanceFrequency(&frequency);
  const auto ticks = static_cast<UINT64>(counter.QuadPart);
  return ticks / frequency.QuadPart * kSecond +
         ticks % frequency.QuadPart * kSecond / frequency.QuadPart;
}

bool WriteFrames(HANDLE pipe, const BYTE* data, UINT64 frames) {
  static const BYTE silence[480 * kFrameBytes] = {};
  while (frames > 0) {
    const DWORD count = static_cast<DWORD>(std::min<UINT64>(frames, 480));
    const DWORD bytes = count * kFrameBytes;
    DWORD sent = 0;
    if (!WriteFile(pipe, data ? data : silence, bytes, &sent, nullptr) ||
        sent != bytes) {
      return false;
    }
    if (data) data += bytes;
    frames -= count;
  }
  return true;
}

HRESULT Stream(HANDLE pipe, IAudioClient* client, IAudioCaptureClient* input) {
  if (!ConnectNamedPipe(pipe, nullptr) && GetLastError() != ERROR_PIPE_CONNECTED) {
    return HRESULT_FROM_WIN32(GetLastError());
  }
  const UINT64 origin = Now();
  HRESULT hr = client->Start();
  if (FAILED(hr)) return hr;
  UINT64 written = 0;
  for (;;) {
    BYTE* data = nullptr;
    UINT32 frames = 0;
    DWORD flags = 0;
    UINT64 timestamp = 0;
    hr = input->GetBuffer(&data, &frames, &flags, nullptr, &timestamp);
    if (FAILED(hr)) return hr;
    if (hr == AUDCLNT_S_BUFFER_EMPTY) {
      // Idle playback devices may deliver no packets at all. Keep FFmpeg
      // moving while allowing 30 ms for the next real packet to arrive.
      const UINT64 elapsed = (Now() - origin) * kRate / kSecond;
      constexpr UINT64 grace = kRate * 30 / 1000;
      if (elapsed > written + grace) {
        const UINT64 gap = elapsed - written - grace;
        if (!WriteFrames(pipe, nullptr, gap)) return S_OK;
        written += gap;
      }
      Sleep(5);
      continue;
    }

    // Use the device's packet time to bridge silent gaps and prevent drift.
    // Ignore small timestamp jitter instead of modifying every packet.
    UINT32 skip = 0;
    if (!(flags & AUDCLNT_BUFFERFLAGS_TIMESTAMP_ERROR) && timestamp >= origin) {
      const UINT64 position = (timestamp - origin) * kRate / kSecond;
      constexpr UINT64 tolerance = kRate / 200;
      if (position > written + tolerance) {
        if (!WriteFrames(pipe, nullptr, position - written)) {
          input->ReleaseBuffer(frames);
          return S_OK;
        }
        written = position;
      } else if (written > position + tolerance) {
        skip = static_cast<UINT32>(std::min<UINT64>(written - position, frames));
      }
    }
    if (flags & AUDCLNT_BUFFERFLAGS_SILENT) data = nullptr;
    if (data) data += skip * kFrameBytes;
    const bool ok = WriteFrames(pipe, data, frames - skip);
    hr = input->ReleaseBuffer(frames);
    if (!ok) return S_OK;
    if (FAILED(hr)) return hr;
    written += frames - skip;
  }
}

HRESULT Capture() {
  ComPtr<IMMDeviceEnumerator> devices;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&devices));
  if (FAILED(hr)) return hr;
  ComPtr<IMMDevice> speaker;
  hr = devices->GetDefaultAudioEndpoint(eRender, eMultimedia, &speaker);
  if (FAILED(hr)) return hr;
  ComPtr<IAudioClient> client;
  hr = speaker->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                         reinterpret_cast<void**>(client.GetAddressOf()));
  if (FAILED(hr)) return hr;
  WAVEFORMATEX format = {WAVE_FORMAT_PCM, 2, kRate, kRate * kFrameBytes,
                         kFrameBytes, 16, 0};
  const DWORD flags = AUDCLNT_STREAMFLAGS_LOOPBACK |
                      AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                      AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
  hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, kSecond / 5, 0,
                          &format, nullptr);
  if (FAILED(hr)) return hr;
  ComPtr<IAudioCaptureClient> input;
  hr = client->GetService(IID_PPV_ARGS(&input));
  if (FAILED(hr)) return hr;

  GUID id;
  hr = CoCreateGuid(&id);
  if (FAILED(hr)) return hr;
  wchar_t guid[40];
  StringFromGUID2(id, guid, 40);
  const std::wstring name = std::wstring(L"\\\\.\\pipe\\rec-") + guid;
  HANDLE pipe = CreateNamedPipeW(
      name.c_str(), PIPE_ACCESS_OUTBOUND | FILE_FLAG_FIRST_PIPE_INSTANCE,
      PIPE_TYPE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
      1, kRate * kFrameBytes, 0, 0, nullptr);
  if (pipe == INVALID_HANDLE_VALUE) return HRESULT_FROM_WIN32(GetLastError());
  std::printf("%ls\n", name.c_str());
  std::fflush(stdout);
  hr = Stream(pipe, client.Get(), input.Get());
  client->Stop();
  CloseHandle(pipe);
  return hr;
}
}  // namespace

int main() {
  HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  if (SUCCEEDED(hr)) {
    hr = Capture();
    CoUninitialize();
  }
  if (FAILED(hr)) {
    std::fprintf(stderr, "Windows loopback failed (0x%08lX).\n",
                 static_cast<unsigned long>(hr));
    return 1;
  }
  return 0;
}
