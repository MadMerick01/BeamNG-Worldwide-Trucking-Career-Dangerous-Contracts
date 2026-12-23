#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <shellapi.h>
#include <winhttp.h>
#include <mfplay.h>
#include <atomic>
#include <thread>
#include <future>
#include "tuner.hpp"

using std::wstring;
static const char licenseText[]=R"LICENSE(MIT License

Copyright (c) 2013-2022 Niels Lohmann

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
)LICENSE";
static HANDLE quit;
static constexpr wchar_t title[]=L"Trucking Radio";
static constexpr wchar_t runKey[]=L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

struct Internet {
    HINTERNET h;
    ~Internet(){ if(h) WinHttpCloseHandle(h); }
};

static Json get(const wstring& host,const string& path,bool game) {
    Internet session{WinHttpOpen(L"WorldwideTrucking/1.0",WINHTTP_ACCESS_TYPE_NO_PROXY,nullptr,nullptr,0)};
    int ms=game?600:5000;
    if (!session.h || !WinHttpSetTimeouts(session.h,ms,ms,ms,ms)) return {};
    Internet conn{WinHttpConnect(session.h,host.c_str(),game?47170:443,0)};
    if (!conn.h) return {};
    Internet req{WinHttpOpenRequest(conn.h,L"GET",wstring(path.begin(),path.end()).c_str(),
        nullptr,nullptr,nullptr,game?0:WINHTTP_FLAG_SECURE)};
    DWORD disable=WINHTTP_DISABLE_REDIRECTS|WINHTTP_DISABLE_COOKIES;
    if (!req.h || !WinHttpSetOption(req.h,WINHTTP_OPTION_DISABLE_FEATURE,&disable,sizeof(disable)) ||
        !WinHttpSendRequest(req.h,game?L"X-Cab-Radio: 1\r\n":nullptr,game?-1L:0,nullptr,0,0,0) ||
        !WinHttpReceiveResponse(req.h,nullptr)) return {};
    DWORD status=0,size=sizeof(status);
    if (!WinHttpQueryHeaders(req.h,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,nullptr,&status,&size,nullptr)
        || status!=200) return {};
    string body;
    char buf[8192];
    DWORD len;
    auto deadline=GetTickCount64()+ms;
    while (GetTickCount64()<deadline && WinHttpReadData(req.h,buf,sizeof(buf),&len)) {
        if (!len) return Json::parse(body,nullptr,false);
        body.append(buf,len);
        if(body.size()>(game?2048u:1048576u)) break;
    }
    return {};
}

static Stations search(Point here,const std::shared_ptr<std::atomic_bool>& cancelled) {
    Stations best;
    auto until=GetTickCount64()+22000;
    for(int radius:{50,150,400,1500}) {
        char query[256];
        snprintf(query,sizeof(query),"/json/stations/search?has_geo_info=true&hidebroken=true&order=clickcount&reverse=true&limit=100&geo_lat=%.3f&geo_long=%.3f&geo_distance=%d",here.lat,here.lon,radius*1000);
        bool answered=false;
        for(auto host:{L"de1",L"de2",L"fi1"}) {
            if (*cancelled || GetTickCount64()>until) return best;
            auto rows=get(wstring(host)+L".api.radio-browser.info",query,false);
            if(!rows.is_array()) continue;
            auto list=nearby(rows,here,radius);
            if(list.size()>best.size()) best=std::move(list);
            answered=true;
            break;
        }
        if(!answered || best.size()>=6) break;
    }
    return best;
}

// Station addresses come only from Radio Browser. Reject non-public destinations
// before handing the HTTP(S) URL to Windows for playback.
static bool publicHost(const wstring& url) {
    URL_COMPONENTS parts{};
    parts.dwStructSize=sizeof(parts);
    parts.dwHostNameLength=DWORD(-1);
    if(!WinHttpCrackUrl(url.c_str(),0,0,&parts) || !parts.dwHostNameLength ||
        (parts.nScheme!=INTERNET_SCHEME_HTTPS && parts.nScheme!=INTERNET_SCHEME_HTTP)) return false;
    wstring host(parts.lpszHostName,parts.dwHostNameLength);
    ADDRINFOW* result=nullptr;
    if(GetAddrInfoW(host.c_str(),nullptr,nullptr,&result)) return false;
    bool ok=result!=nullptr;
    for(auto a=result;a && ok;a=a->ai_next) {
        if(a->ai_family==AF_INET) {
            auto b=reinterpret_cast<unsigned char*>(&reinterpret_cast<sockaddr_in*>(a->ai_addr)->sin_addr);
            ok=b[0]!=0 && b[0]!=10 && b[0]!=127 && b[0]<224 &&
               !(b[0]==169 && b[1]==254) && !(b[0]==192 && b[1]==168) &&
               !(b[0]==172 && b[1]>=16 && b[1]<=31) && !(b[0]==100 && b[1]>=64 && b[1]<=127);
        } else if(a->ai_family==AF_INET6) {
            auto b=reinterpret_cast<sockaddr_in6*>(a->ai_addr)->sin6_addr.s6_addr;
            ok=(b[0]&0xe0)==0x20 && !(b[0]==32 && (b[1]==0 || b[1]==2));
        } else ok=false;
    }
    FreeAddrInfoW(result);
    return ok;
}

struct Events final : IMFPMediaPlayerCallback {
    std::atomic<ULONG> refs{1};
    std::atomic<bool> failed{false}, ready{false};
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) override {
        if(!out) return E_POINTER;
        *out=nullptr;
        if(id!=IID_IUnknown && id!=__uuidof(IMFPMediaPlayerCallback)) return E_NOINTERFACE;
        *out=this; AddRef(); return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override { auto n=--refs; if(!n) delete this; return n; }
    void STDMETHODCALLTYPE OnMediaPlayerEvent(MFP_EVENT_HEADER* e) override {
        if(e->eEventType==MFP_EVENT_TYPE_MEDIAITEM_SET) ready=true;
        if(FAILED(e->hrEvent) || e->eEventType==MFP_EVENT_TYPE_ERROR ||
           e->eEventType==MFP_EVENT_TYPE_PLAYBACK_ENDED) failed=true;
    }
};

struct Player {
    IMFPMediaPlayer* player=nullptr;
    Events* events=nullptr;
    string active;
    ULONGLONG started=0;
    int gain=-1;
    std::future<bool> check;
    void stop() {
        if(player) { player->Shutdown(); player->Release(); player=nullptr; }
        if(events) { events->Release(); events=nullptr; }
        check={}; active.clear(); gain=-1;
    }
    ~Player(){ stop(); }
    string status() const {
        if(active.empty()) return "off";
        if(events->failed) return "error";
        MFP_MEDIAPLAYER_STATE state{};
        if(player && SUCCEEDED(player->GetState(&state)) && state==MFP_MEDIAPLAYER_STATE_PLAYING)
            return "playing";
        return GetTickCount64()-started>20000?"error":"tuning";
    }
    void play(const string& url,int volume) {
        if(active!=url) {
            stop();
            active=url;
            started=GetTickCount64();
            events=new Events;
            std::packaged_task<bool()> task([url]{return publicHost(wstring(url.begin(),url.end()));});
            check=task.get_future();
            std::thread(std::move(task)).detach();
        }
        if(check.valid() && check.wait_for(std::chrono::milliseconds(0))==std::future_status::ready) {
            if(!check.get() || FAILED(MFPCreateMediaPlayer(wstring(url.begin(),url.end()).c_str(),FALSE,
                MFP_OPTION_FREE_THREADED_CALLBACK,events,nullptr,&player))) events->failed=true;
        }
        if(player && events->ready && gain!=volume && SUCCEEDED(player->SetVolume(volume/100.f))) {
            if(gain<0 && FAILED(player->Play())) events->failed=true;
            gain=volume;
        }
    }
};

// Per-user storage shared by single player and BeamMP. Never send stream URLs to the mod.
static constexpr wchar_t settingsKey[]=L"Software\\WorldwideTrucking\\Radio";
static bool saveFavourites(const Favourites& favourites) {
    auto bytes=favourites.encode();
    return RegSetKeyValueW(HKEY_CURRENT_USER,settingsKey,L"Favourites",REG_BINARY,
                           bytes.data(),DWORD(bytes.size()))==ERROR_SUCCESS;
}
static Favourites loadFavourites() {
    char bytes[32768];
    DWORD size=sizeof(bytes);
    if(RegGetValueW(HKEY_CURRENT_USER,settingsKey,L"Favourites",RRF_RT_REG_BINARY,
                    nullptr,bytes,&size)!=ERROR_SUCCESS) return {};
    return Favourites::decode(string(bytes,size));
}

struct Radio {
    Radio(){ tuner.favourites=loadFavourites(); }
    Player player;
    Tuner tuner;
    std::shared_ptr<std::atomic_bool> cancelled;
    std::future<Stations> pending;
    ULONGLONG nextSearch=0, nextGps=0, last=0;

    void reset(int serial=0) {
        if(cancelled) *cancelled=true;
        pending={};
        player.stop();
        tuner.reset(serial);
        nextSearch=nextGps=0;
    }
    ~Radio(){reset();}
    void apply(const Json& c) {
        int volume=c.at("volume").get<int>();
        if(c.at("version")!=1 || !c.at("power").is_boolean() || volume<0 || volume>100)
            throw std::runtime_error("Invalid controls");
        auto now=GetTickCount64();
        int id=c.value("serial",0);
        if(c.at("power")==false) { reset(id); last=now; return; }
        tuner.follow=c.value("follow",true);
        if(c.contains("latitude") && c.contains("longitude")) {
            Point p{c.at("latitude"),c.at("longitude")};
            if(p.valid()) { tuner.here=p; nextGps=now+5000; }
        }
        auto before=tuner.current.url;
        auto action=c.value("action","");
        tuner.command(id,action,player.status()=="playing" && player.active==before,saveFavourites);
        if(pending.valid() && pending.wait_for(std::chrono::milliseconds(0))==std::future_status::ready)
            tuner.refresh(pending.get());
        if(!pending.valid() && tuner.here && (tuner.scan || !tuner.searched ||
            (now>=nextSearch && (tuner.stations.empty() || tuner.here->km(*tuner.searched)>25)))) {
            tuner.scanning=true;
            tuner.searched=tuner.here;
            nextSearch=now+60000;
            cancelled=std::make_shared<std::atomic_bool>(false);
            std::packaged_task<Stations()> task([p=*tuner.here,token=cancelled]{return search(p,token);});
            pending=task.get_future();
            std::thread(std::move(task)).detach();
        }
        if(!tuner.fixed && tuner.scan && tuner.scanning && player.active.empty()) { last=now; return; }
        if(before==tuner.current.url && player.status()=="error") tuner.skip();
        if(player.status()=="playing") tuner.failures=0;
        player.play(tuner.current.url,volume);
        last=now;
    }
    void loop() {
        do {
            try {
                auto reply=get(L"127.0.0.1",tuner.report(player.status(),GetTickCount64()>=nextGps),true);
                apply(reply);
            } catch(const std::exception&) {
                if(GetTickCount64()-last>=4000) { reset(); last=0; }
            }
        } while(WaitForSingleObject(quit,last?300:1500)==WAIT_TIMEOUT);
    }
};

static bool startsWithWindows() {
    DWORD bytes=0;
    return RegGetValueW(HKEY_CURRENT_USER,runKey,title,RRF_RT_REG_SZ,nullptr,nullptr,&bytes)==ERROR_SUCCESS;
}

static void toggleStartup(HWND window) {
    LONG result;
    if(startsWithWindows()) result=RegDeleteKeyValueW(HKEY_CURRENT_USER,runKey,title);
    else {
        wchar_t path[MAX_PATH];
        auto length=GetModuleFileNameW(nullptr,path,MAX_PATH);
        if(!length || length>=MAX_PATH) result=ERROR_INVALID_NAME;
        else {
            wstring command=L"\""+wstring(path)+L"\"";
            result=RegSetKeyValueW(HKEY_CURRENT_USER,runKey,title,REG_SZ,command.c_str(),
                DWORD((command.size()+1)*sizeof(wchar_t)));
        }
    }
    if(result!=ERROR_SUCCESS) MessageBoxW(window,L"Could not change Windows startup.",title,MB_ICONWARNING);
}

static NOTIFYICONDATAW icon{};
static LRESULT CALLBACK messages(HWND window,UINT msg,WPARAM w,LPARAM l) {
    static const UINT restarted=RegisterWindowMessageW(L"TaskbarCreated");
    if(msg==restarted) Shell_NotifyIconW(NIM_ADD,&icon);
    if(msg==WM_APP+1 && (l==WM_RBUTTONUP || l==WM_LBUTTONUP)) {
        auto menu=CreatePopupMenu();
        AppendMenuW(menu,MF_GRAYED,0,L"Dispatch > Radio > Enable cab radio");
        AppendMenuW(menu,startsWithWindows()?MF_CHECKED:0,1,L"Start with Windows");
        AppendMenuW(menu,0,3,L"JSON library license");
        AppendMenuW(menu,0,2,L"Exit");
        POINT point;
        GetCursorPos(&point);
        SetForegroundWindow(window);
        int action=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,point.x,point.y,0,window,nullptr);
        DestroyMenu(menu);
        if(action==1) toggleStartup(window);
        if(action==3) MessageBoxA(window,licenseText,"JSON for Modern C++",MB_OK);
        if(action==2) DestroyWindow(window);
        return 0;
    }
    if(msg==WM_DESTROY) {
        Shell_NotifyIconW(NIM_DELETE,&icon);
        SetEvent(quit);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window,msg,w,l);
}

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR args,int) {
    HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\WorldwideTrucking.CabRadio");
    if(!mutex || GetLastError()==ERROR_ALREADY_EXISTS) return 0;
    WSADATA wsa{};
    if(WSAStartup(MAKEWORD(2,2),&wsa)) return 1;
    if(wcscmp(args,L"--self-test")==0) {
        if(FAILED(CoInitializeEx(nullptr,COINIT_MULTITHREADED))) return 2;
        IMFPMediaPlayer* player=nullptr;
        if(FAILED(MFPCreateMediaPlayer(nullptr,FALSE,MFP_OPTION_NONE,nullptr,nullptr,&player))) return 3;
        player->Shutdown();
        player->Release();
        if(publicHost(L"http://127.0.0.1/test") || publicHost(L"file:///test")) return 4;
        Radio radio;
        radio.apply(Json::parse(R"({"version":1,"power":false,"volume":35,"serial":42})"));
        if(radio.tuner.serial!=42 || radio.player.status()!="off") return 5;
        CoUninitialize();
        return 0;
    }
    quit=CreateEventW(nullptr,TRUE,FALSE,nullptr);
    WNDCLASSW cls{};
    cls.lpfnWndProc=messages;
    cls.lpszClassName=title;
    cls.hInstance=instance;
    if(!quit || !RegisterClassW(&cls)) return 1;
    HWND window=CreateWindowW(title,title,0,0,0,0,0,nullptr,nullptr,instance,nullptr);
    if(!window) return 1;
    icon.cbSize=sizeof(icon);
    icon.hWnd=window;
    icon.uID=1;
    icon.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;
    icon.uCallbackMessage=WM_APP+1;
    icon.hIcon=LoadIconW(nullptr,IDI_APPLICATION);
    wcscpy(icon.szTip,title);
    if(!Shell_NotifyIconW(NIM_ADD,&icon)) return 1;
    std::thread worker([]{
        if(SUCCEEDED(CoInitializeEx(nullptr,COINIT_MULTITHREADED))) {
            Radio{}.loop();
            CoUninitialize();
        }
    });
    MSG msg;
    while(GetMessageW(&msg,nullptr,0,0)>0) DispatchMessageW(&msg);
    SetEvent(quit);
    worker.join();
    CloseHandle(quit);
    CloseHandle(mutex);
    return 0;
}
