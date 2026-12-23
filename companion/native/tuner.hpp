#pragma once
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <vector>

using Json = nlohmann::json;
using std::string;

struct Point {
    double lat, lon;
    bool valid() const { return std::abs(lat)<=90 && std::abs(lon)<=180; }
    double km(Point p) const {
        constexpr double r = 3.141592653589793 / 180;
        auto sq = [](double v){return v*v;};
        double a = sq(sin((lat-p.lat)*r/2)) + cos(lat*r)*cos(p.lat*r)*sq(sin((lon-p.lon)*r/2));
        return 12742*asin(sqrt(std::clamp(a,0.,1.)));
    }
};

struct Station { string name, url; Point at; };
using Stations = std::vector<Station>;
inline const Station paradise{"Radio Paradise","https://stream.radioparadise.com/mp3-128",{}};

inline string escape(const string& s) {
    constexpr char hex[]="0123456789ABCDEF";
    string out;
    for (unsigned char c : s) {
        if (isalnum(c)) out+=c;
        else { out+='%'; out+=hex[c>>4]; out+=hex[c&15]; }
    }
    return out;
}

inline Stations nearby(const Json& rows, Point here, int radius) {
    Stations found, list;
    for (const auto& row : rows) {
        try {
            auto name=row.at("name").get<string>();
            auto url=row.value("url_resolved","");
            if (url.empty()) url=row.at("url").get<string>();
            Point p{row.at("geo_lat"),row.at("geo_long")};
            if (!p.valid() || here.km(p)>radius || name.empty() || name.size()>60 ||
                name.find_first_of("\r\n<>")!=string::npos || row.value("hls",0)!=0 ||
                url.size()>2048 || (url.rfind("https://",0) && url.rfind("http://",0)) ||
                url.find_first_of("\\@\r\n\t ")!=string::npos || url.find('\0')!=string::npos ||
                url.find(".m3u")!=string::npos) continue;
            found.push_back({name,url,p});
        } catch(const Json::exception&) { continue; }
    }
    std::sort(found.begin(),found.end(),[&](auto& a,auto& b){return here.km(a.at)<here.km(b.at);});
    for (auto& s:found) {
        if (std::none_of(list.begin(),list.end(),[&](auto& v){return v.name==s.name || v.url==s.url;}))
            list.push_back(s);
        if (list.size()==20) break;
    }
    return list;
}

struct Tuner {
    Station current=paradise;
    Stations stations;
    std::optional<Point> here, searched;
    bool fixed=false, scan=true, scanning=false, follow=true;
    int failures=0, serial=0;

    int index() const {
        for (int i=0;i<(int)stations.size();++i)
            if (stations[i].url==current.url) return i;
        return -1;
    }
    void refresh(Stations list) {
        stations=std::move(list);
        if (!fixed && !stations.empty() && (scan || current.url==paradise.url ||
            (follow && here && here->km(current.at)>150))) current=stations.front();
        scan=scanning=false;
        failures=0;
    }
    void command(int id, const string& action) {
        if (serial==id) return;
        serial=id;
        failures=0;
        if (action=="main") { current=paradise; fixed=true; scan=false; return; }
        if (action=="scan") { scan=true; fixed=false; return; }
        int n=(int)stations.size(), i=index();
        if (!n) return;
        if (action=="next") i=(i+1)%n;
        else if (action=="prev") i=(std::max(0,i)+n-1)%n;
        else if (action.size()==7 && action.rfind("preset",0)==0 && action[6]>='1' && action[6]<='6')
            i=action[6]-'1';
        else return;
        if (i>=0 && i<n) { current=stations[i]; fixed=scan=false; }
    }
    void skip() {
        if (current.url==paradise.url) return;
        if (++failures >= (int)stations.size()) current=paradise;
        else current=stations[(index()+1)%stations.size()];
    }
    string report(string status,bool locate) const {
        string info;
        if (scanning) info="Scanning...";
        else if (here && current.url!=paradise.url) info=std::to_string(lround(here->km(current.at)))+" km";
        else if (searched && stations.empty()) info="No local stations";
        string path="/cab-radio/v1/"+status+"?local=1&loc="+(locate?"1":"0")+
            "&station="+escape(current.name)+"&info="+escape(info)+"&selected="+std::to_string(index()+1);
        for (size_t i=0;i<stations.size() && i<6;++i)
            path+="&p"+std::to_string(i+1)+"="+escape(stations[i].name);
        return path;
    }
};
