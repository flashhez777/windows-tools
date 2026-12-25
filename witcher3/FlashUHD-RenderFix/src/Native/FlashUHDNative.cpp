#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dxgi1_6.h>
#include <d3d12.h>
#include <wrl/client.h>
#include <iostream>
#include <fstream>
#include <string>

#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d3d12.lib")

using Microsoft::WRL::ComPtr;

static const D3D_FEATURE_LEVEL kLevels[] = {
    D3D_FEATURE_LEVEL_12_1,
    D3D_FEATURE_LEVEL_12_0,
    D3D_FEATURE_LEVEL_11_1,
    D3D_FEATURE_LEVEL_11_0
};

static const char* FeatureName(D3D_FEATURE_LEVEL level)
{
    switch (level) {
    case D3D_FEATURE_LEVEL_12_1: return "12_1";
    case D3D_FEATURE_LEVEL_12_0: return "12_0";
    case D3D_FEATURE_LEVEL_11_1: return "11_1";
    case D3D_FEATURE_LEVEL_11_0: return "11_0";
    default: return "unknown";
    }
}

static void WriteLine(std::ostream& out, const std::string& value)
{
    out << value << std::endl;
}

int main(int argc, char** argv)
{
    std::string reportPath;
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::string(argv[i]) == "--report")
            reportPath = argv[++i];
    }

    std::ofstream report;
    if (!reportPath.empty()) {
        report.open(reportPath.c_str(), std::ios::out | std::ios::trunc);
        if (!report) {
            std::cerr << "Cannot open report path: " << reportPath << std::endl;
            return 2;
        }
    }
    std::ostream& out = reportPath.empty() ? std::cout : report;
    WriteLine(out, "Flash UHD RenderFix — DXGI / D3D12 probe");
    WriteLine(out, "========================================");

    ComPtr<IDXGIFactory1> factory;
    HRESULT hr = CreateDXGIFactory1(IID_PPV_ARGS(&factory));
    if (FAILED(hr)) {
        WriteLine(out, "CreateDXGIFactory1 failed: HRESULT=" +
            std::to_string(static_cast<unsigned long>(hr)));
        return 10;
    }

    UINT index = 0;
    bool found = false;
    for (;;) {
        ComPtr<IDXGIAdapter1> adapter;
        hr = factory->EnumAdapters1(index++, &adapter);
        if (hr == DXGI_ERROR_NOT_FOUND)
            break;
        if (FAILED(hr)) {
            WriteLine(out, "EnumAdapters1 failed: HRESULT=" +
                std::to_string(static_cast<unsigned long>(hr)));
            continue;
        }

        DXGI_ADAPTER_DESC1 desc;
        adapter->GetDesc1(&desc);
        char name[256] = {};
        WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, name,
            static_cast<int>(sizeof(name)), nullptr, nullptr);

        found = true;
        WriteLine(out, "");
        WriteLine(out, "Adapter: " + std::string(name));
        WriteLine(out, "Vendor ID: " + std::to_string(desc.VendorId));
        WriteLine(out, "Dedicated video memory MiB: " +
            std::to_string(desc.DedicatedVideoMemory / (1024ull * 1024ull)));
        WriteLine(out, "Shared system memory MiB: " +
            std::to_string(desc.SharedSystemMemory / (1024ull * 1024ull)));

        bool deviceCreated = false;
        for (size_t i = 0; i < sizeof(kLevels) / sizeof(kLevels[0]); ++i) {
            ComPtr<ID3D12Device> device;
            HRESULT probe = D3D12CreateDevice(adapter.Get(), kLevels[i],
                IID_PPV_ARGS(&device));
            if (SUCCEEDED(probe)) {
                WriteLine(out, std::string("D3D12 device creation: PASS at feature level ") +
                    FeatureName(kLevels[i]));
                deviceCreated = true;
                break;
            }
        }
        if (!deviceCreated)
            WriteLine(out, "D3D12 device creation: FAILED for tested feature levels");
    }

    if (!found)
        WriteLine(out, "No DXGI adapters were enumerated.");

    WriteLine(out, "");
    WriteLine(out, "Feature-level success does not prove game compatibility.");
    WriteLine(out, "This probe does not create a swap chain or modify the game.");
    return found ? 0 : 11;
}
