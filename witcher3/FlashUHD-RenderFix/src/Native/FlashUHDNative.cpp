#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dxgi1_6.h>
#include <d3d12.h>
#include <wrl/client.h>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#pragma comment(lib,"dxgi.lib")
#pragma comment(lib,"d3d12.lib")
#pragma comment(lib,"user32.lib")
using Microsoft::WRL::ComPtr;
static std::ostream* O=&std::cout;
static void L(const std::string&s){*O<<s<<std::endl;}
static std::string H(HRESULT h){std::ostringstream s;s<<"0x"<<std::hex<<std::uppercase<<std::setw(8)<<std::setfill('0')<<(unsigned long)h;return s.str();}
static void R(const char*n,HRESULT h){L(std::string(n)+(SUCCEEDED(h)?" PASS ":" FAIL ")+H(h));}
static std::string U(const wchar_t*w){if(!w||!*w)return "";int n=WideCharToMultiByte(CP_UTF8,0,w,-1,nullptr,0,nullptr,nullptr);if(n<=1)return "";std::string s(n,'\0');WideCharToMultiByte(CP_UTF8,0,w,-1,&s[0],n,nullptr,nullptr);s.pop_back();return s;}
static LRESULT CALLBACK WndProc(HWND h,UINT m,WPARAM w,LPARAM l){if(m==WM_CLOSE){DestroyWindow(h);return 0;}if(m==WM_DESTROY){PostQuitMessage(0);return 0;}return DefWindowProcW(h,m,w,l);}
static HWND MakeWindow(){WNDCLASSEXW c={};c.cbSize=sizeof(c);c.lpfnWndProc=WndProc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"FlashUHD_D3D12_Test";c.hCursor=LoadCursor(nullptr,IDC_ARROW);RegisterClassExW(&c);HWND h=CreateWindowExW(0,c.lpszClassName,L"Flash UHD - D3D12 Presentation Test",WS_OVERLAPPEDWINDOW,CW_USEDEFAULT,CW_USEDEFAULT,800,500,nullptr,nullptr,c.hInstance,nullptr);if(h){ShowWindow(h,SW_SHOW);UpdateWindow(h);}return h;}
static bool WaitGpu(ID3D12CommandQueue*q,ID3D12Fence*f,UINT64&v,HANDLE e){HRESULT h=q->Signal(f,++v);if(FAILED(h)){R("Queue Signal",h);return false;}if(f->GetCompletedValue()<v){h=f->SetEventOnCompletion(v,e);if(FAILED(h)){R("Fence event",h);return false;}if(WaitForSingleObject(e,10000)!=WAIT_OBJECT_0){L("GPU fence wait timeout");return false;}}return true;}
static void Features(ID3D12Device*d,IDXGIAdapter3*a){
 D3D12_FEATURE_DATA_D3D12_OPTIONS x={};HRESULT h=d->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS,&x,sizeof(x));R("D3D12_OPTIONS",h);
 if(SUCCEEDED(h)){L("ResourceBindingTier="+std::to_string(x.ResourceBindingTier));L("TiledResourcesTier="+std::to_string(x.TiledResourcesTier));L("TypedUAVLoadAdditionalFormats="+std::to_string(x.TypedUAVLoadAdditionalFormats));L("ROVsSupported="+std::to_string(x.ROVsSupported));}
 D3D12_FEATURE_DATA_D3D12_OPTIONS1 x1={};h=d->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS1,&x1,sizeof(x1));R("D3D12_OPTIONS1",h);if(SUCCEEDED(h))L("WaveOps="+std::to_string(x1.WaveOps)+" WaveLaneMin="+std::to_string(x1.WaveLaneCountMin)+" WaveLaneMax="+std::to_string(x1.WaveLaneCountMax)+" Int64ShaderOps="+std::to_string(x1.Int64ShaderOps));
 D3D12_FEATURE_DATA_D3D12_OPTIONS5 x5={};h=d->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS5,&x5,sizeof(x5));R("D3D12_OPTIONS5",h);if(SUCCEEDED(h))L("RaytracingTier="+std::to_string(x5.RaytracingTier));
 D3D12_FEATURE_DATA_D3D12_OPTIONS6 x6={};h=d->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS6,&x6,sizeof(x6));R("D3D12_OPTIONS6",h);if(SUCCEEDED(h))L("VariableShadingRateTier="+std::to_string(x6.VariableShadingRateTier));
 D3D_SHADER_MODEL models[]={D3D_SHADER_MODEL_6_7,D3D_SHADER_MODEL_6_6,D3D_SHADER_MODEL_6_5,D3D_SHADER_MODEL_6_4,D3D_SHADER_MODEL_6_3,D3D_SHADER_MODEL_6_2,D3D_SHADER_MODEL_6_1,D3D_SHADER_MODEL_6_0,D3D_SHADER_MODEL_5_1};
 bool got=false;for(auto m:models){D3D12_FEATURE_DATA_SHADER_MODEL sm={};sm.HighestShaderModel=m;h=d->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL,&sm,sizeof(sm));if(SUCCEEDED(h)){L("HighestShaderModel enum="+std::to_string(sm.HighestShaderModel));got=true;break;}}if(!got)L("Shader model query failed for tested values");
 D3D12_FEATURE_DATA_ROOT_SIGNATURE rs={};rs.HighestVersion=D3D_ROOT_SIGNATURE_VERSION_1_1;h=d->CheckFeatureSupport(D3D12_FEATURE_ROOT_SIGNATURE,&rs,sizeof(rs));if(FAILED(h)){rs.HighestVersion=D3D_ROOT_SIGNATURE_VERSION_1_0;h=d->CheckFeatureSupport(D3D12_FEATURE_ROOT_SIGNATURE,&rs,sizeof(rs));}R("ROOT_SIGNATURE",h);if(SUCCEEDED(h))L("HighestRootSignatureVersion="+std::to_string(rs.HighestVersion));
 DXGI_FORMAT fmts[]={DXGI_FORMAT_R8G8B8A8_UNORM,DXGI_FORMAT_B8G8R8A8_UNORM,DXGI_FORMAT_R16G16B16A16_FLOAT,DXGI_FORMAT_D32_FLOAT,DXGI_FORMAT_D24_UNORM_S8_UINT};const char*names[]={"RGBA8","BGRA8","RGBA16F","D32","D24S8"};
 for(int i=0;i<5;i++){D3D12_FEATURE_DATA_FORMAT_SUPPORT f={};f.Format=fmts[i];h=d->CheckFeatureSupport(D3D12_FEATURE_FORMAT_SUPPORT,&f,sizeof(f));std::string s=std::string("Format ")+names[i]+(SUCCEEDED(h)?" query PASS":" query FAIL "+H(h));if(SUCCEEDED(h)){s+=(f.Support1&D3D12_FORMAT_SUPPORT1_TEXTURE2D)?" TEXTURE2D":" NO_TEXTURE2D";s+=(f.Support1&D3D12_FORMAT_SUPPORT1_RENDER_TARGET)?" RENDER_TARGET":" NO_RENDER_TARGET";s+=(f.Support1&D3D12_FORMAT_SUPPORT1_DEPTH_STENCIL)?" DEPTH":" NO_DEPTH";}L(s);}
 if(a){DXGI_QUERY_VIDEO_MEMORY_INFO m={};h=a->QueryVideoMemoryInfo(0,DXGI_MEMORY_SEGMENT_GROUP_LOCAL,&m);R("Local video memory budget",h);if(SUCCEEDED(h))L("BudgetMiB="+std::to_string(m.Budget/1048576)+" UsageMiB="+std::to_string(m.CurrentUsage/1048576));}
}
static bool PresentTest(ID3D12Device*d,IDXGIFactory2*f,ID3D12CommandQueue*q){
 L("[PRESENTATION] Creating visible test window and DXGI swap chain");HWND hwnd=MakeWindow();if(!hwnd){L("CreateWindowEx failed "+H(HRESULT_FROM_WIN32(GetLastError())));return false;}
 DXGI_SWAP_CHAIN_DESC1 sd={};sd.Width=800;sd.Height=500;sd.Format=DXGI_FORMAT_R8G8B8A8_UNORM;sd.SampleDesc.Count=1;sd.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;sd.BufferCount=2;sd.SwapEffect=DXGI_SWAP_EFFECT_FLIP_DISCARD;sd.AlphaMode=DXGI_ALPHA_MODE_IGNORE;
 ComPtr<IDXGISwapChain1>s1;HRESULT h=f->CreateSwapChainForHwnd(q,hwnd,&sd,nullptr,nullptr,&s1);if(FAILED(h)){R("SwapChain FLIP_DISCARD",h);sd.SwapEffect=DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;h=f->CreateSwapChainForHwnd(q,hwnd,&sd,nullptr,nullptr,&s1);R("SwapChain FLIP_SEQUENTIAL fallback",h);}if(FAILED(h)){DestroyWindow(hwnd);return false;}
 ComPtr<IDXGISwapChain3>s;h=s1.As(&s);if(FAILED(h)){R("Query SwapChain3",h);DestroyWindow(hwnd);return false;}f->MakeWindowAssociation(hwnd,DXGI_MWA_NO_ALT_ENTER);
 D3D12_DESCRIPTOR_HEAP_DESC hd={};hd.NumDescriptors=2;hd.Type=D3D12_DESCRIPTOR_HEAP_TYPE_RTV;ComPtr<ID3D12DescriptorHeap>heap;h=d->CreateDescriptorHeap(&hd,IID_PPV_ARGS(&heap));if(FAILED(h)){R("Create RTV heap",h);DestroyWindow(hwnd);return false;}
 UINT inc=d->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);auto cpu=heap->GetCPUDescriptorHandleForHeapStart();ComPtr<ID3D12Resource>b[2];
 for(UINT i=0;i<2;i++){h=s->GetBuffer(i,IID_PPV_ARGS(&b[i]));if(FAILED(h)){R("GetBuffer",h);DestroyWindow(hwnd);return false;}d->CreateRenderTargetView(b[i].Get(),nullptr,cpu);cpu.ptr+=inc;}
 ComPtr<ID3D12CommandAllocator>alloc;h=d->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT,IID_PPV_ARGS(&alloc));if(FAILED(h)){R("Create allocator",h);DestroyWindow(hwnd);return false;}
 ComPtr<ID3D12GraphicsCommandList>list;h=d->CreateCommandList(0,D3D12_COMMAND_LIST_TYPE_DIRECT,alloc.Get(),nullptr,IID_PPV_ARGS(&list));if(FAILED(h)){R("Create command list",h);DestroyWindow(hwnd);return false;}list->Close();
 ComPtr<ID3D12Fence>fence;h=d->CreateFence(0,D3D12_FENCE_FLAG_NONE,IID_PPV_ARGS(&fence));if(FAILED(h)){R("Create fence",h);DestroyWindow(hwnd);return false;}HANDLE ev=CreateEventW(nullptr,FALSE,FALSE,nullptr);if(!ev){L("CreateEvent failed");DestroyWindow(hwnd);return false;}
 const float colors[3][4]={{.05f,.35f,.85f,1},{.05f,.65f,.25f,1},{.65f,.15f,.45f,1}};UINT64 fv=0;bool ok=true;UINT frames=0;
 for(UINT n=0;n<90&&ok;n++){if(n&&!WaitGpu(q,fence.Get(),fv,ev)){ok=false;break;}h=alloc->Reset();if(FAILED(h)){R("Allocator Reset",h);ok=false;break;}h=list->Reset(alloc.Get(),nullptr);if(FAILED(h)){R("CommandList Reset",h);ok=false;break;}
  UINT ix=s->GetCurrentBackBufferIndex();D3D12_RESOURCE_BARRIER bar={};bar.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;bar.Transition.pResource=b[ix].Get();bar.Transition.Subresource=D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;bar.Transition.StateBefore=D3D12_RESOURCE_STATE_PRESENT;bar.Transition.StateAfter=D3D12_RESOURCE_STATE_RENDER_TARGET;list->ResourceBarrier(1,&bar);
  auto rtv=heap->GetCPUDescriptorHandleForHeapStart();rtv.ptr+=(SIZE_T)ix*inc;list->OMSetRenderTargets(1,&rtv,FALSE,nullptr);list->ClearRenderTargetView(rtv,colors[(n/30)%3],0,nullptr);std::swap(bar.Transition.StateBefore,bar.Transition.StateAfter);list->ResourceBarrier(1,&bar);
  h=list->Close();if(FAILED(h)){R("CommandList Close",h);ok=false;break;}ID3D12CommandList*ls[]={list.Get()};q->ExecuteCommandLists(1,ls);h=s->Present(1,0);if(FAILED(h)){R("SwapChain Present",h);ok=false;break;}frames++;
  MSG msg;while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){TranslateMessage(&msg);DispatchMessageW(&msg);}if(!WaitGpu(q,fence.Get(),fv,ev)){ok=false;break;}Sleep(16);
 }
 if(ok)L("D3D12 clear/execute/fence/Present PASS; frames="+std::to_string(frames));R("GetDeviceRemovedReason",d->GetDeviceRemovedReason());bool removed=SUCCEEDED(d->GetDeviceRemovedReason());CloseHandle(ev);if(IsWindow(hwnd))DestroyWindow(hwnd);return ok&&removed;
}
int main(int argc,char**argv){
 std::string report;bool warp=false,noPresent=false;for(int i=1;i<argc;i++){std::string a=argv[i];if(a=="--report"&&i+1<argc)report=argv[++i];else if(a=="--warp")warp=true;else if(a=="--no-present")noPresent=true;else if(a=="--help"){std::cout<<"FlashUHDNative [--report path] [--warp] [--no-present]\n";return 0;}}
 std::ofstream file;if(!report.empty()){file.open(report.c_str(),std::ios::out|std::ios::trunc);if(!file){std::cerr<<"Cannot open report "<<report<<std::endl;return 2;}O=&file;}
 L("Flash UHD RenderFix 2.0 - D3D12 capability + presentation diagnostics");
 ComPtr<ID3D12DeviceRemovedExtendedDataSettings>dred;HRESULT dh=D3D12GetDebugInterface(IID_PPV_ARGS(&dred));if(SUCCEEDED(dh)){dred->SetAutoBreadcrumbsEnablement(D3D12_DRED_ENABLEMENT_FORCED_ON);dred->SetPageFaultEnablement(D3D12_DRED_ENABLEMENT_FORCED_ON);L("DRED enabled before this process creates its device");}else L("DRED settings unavailable "+H(dh));
 ComPtr<IDXGIFactory6>f6;HRESULT h=CreateDXGIFactory2(0,IID_PPV_ARGS(&f6));if(FAILED(h)){R("CreateDXGIFactory2",h);return 10;}ComPtr<IDXGIFactory2>f2;h=f6.As(&f2);if(FAILED(h)){R("Query Factory2",h);return 11;}
 ComPtr<IDXGIAdapter1>a;if(warp){h=f6->EnumWarpAdapter(IID_PPV_ARGS(&a));R("EnumWarpAdapter",h);}else{h=f6->EnumAdapterByGpuPreference(0,DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE,IID_PPV_ARGS(&a));if(FAILED(h))h=f6->EnumAdapters1(0,&a);R("Select adapter",h);}if(FAILED(h)||!a)return 12;
 DXGI_ADAPTER_DESC1 ad={};a->GetDesc1(&ad);L("Adapter="+U(ad.Description));L("VendorId="+std::to_string(ad.VendorId)+" DeviceId="+std::to_string(ad.DeviceId));L("DedicatedMiB="+std::to_string(ad.DedicatedVideoMemory/1048576)+" SharedMiB="+std::to_string(ad.SharedSystemMemory/1048576));
 UINT outs=0;for(UINT i=0;;i++){ComPtr<IDXGIOutput>o;HRESULT oh=a->EnumOutputs(i,&o);if(oh==DXGI_ERROR_NOT_FOUND)break;if(FAILED(oh)){R("EnumOutputs",oh);break;}DXGI_OUTPUT_DESC od={};o->GetDesc(&od);L("Output "+U(od.DeviceName)+(od.AttachedToDesktop?" attached":" detached"));outs++;}L("OutputCount="+std::to_string(outs));
 D3D_FEATURE_LEVEL lvls[]={D3D_FEATURE_LEVEL_12_1,D3D_FEATURE_LEVEL_12_0,D3D_FEATURE_LEVEL_11_1,D3D_FEATURE_LEVEL_11_0};ComPtr<ID3D12Device>d;D3D_FEATURE_LEVEL chosen=D3D_FEATURE_LEVEL_11_0;for(auto lvl:lvls){h=D3D12CreateDevice(a.Get(),lvl,IID_PPV_ARGS(&d));if(SUCCEEDED(h)){chosen=lvl;break;}}R("D3D12CreateDevice",h);if(FAILED(h))return 13;L(std::string("FeatureLevel=")+(chosen==D3D_FEATURE_LEVEL_12_1?"12_1":chosen==D3D_FEATURE_LEVEL_12_0?"12_0":chosen==D3D_FEATURE_LEVEL_11_1?"11_1":"11_0"));
 ComPtr<IDXGIAdapter3>a3;a.As(&a3);Features(d.Get(),a3.Get());D3D12_COMMAND_QUEUE_DESC qd={};qd.Type=D3D12_COMMAND_LIST_TYPE_DIRECT;ComPtr<ID3D12CommandQueue>q;h=d->CreateCommandQueue(&qd,IID_PPV_ARGS(&q));R("CreateCommandQueue",h);if(FAILED(h))return 14;if(noPresent){L("Presentation skipped by option");return 0;}
 bool pass=PresentTest(d.Get(),f2.Get(),q.Get());L(std::string("FINAL_RESULT=")+(pass?"PASS":"FAIL"));return pass?0:20;
}
