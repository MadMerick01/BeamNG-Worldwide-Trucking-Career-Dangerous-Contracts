#include "tuner.hpp"
#include <cassert>
#include <iostream>
int main() {
    Tuner t;
    t.here=Point{0,0};
    auto rows=Json::parse(R"([
        {"name":"Far","geo_lat":25,"geo_long":0,"url":"https://far.test"},
        {"name":"Two","geo_lat":0.2,"geo_long":0,"url_resolved":"http://two.test"},
        {"name":"R&B","geo_lat":0.1,"geo_long":0,"url":"https://one.test"},
        {"name":"Bad","geo_lat":0,"geo_long":0,"url":"file:///x"},
        {"name":"dup","geo_lat":0.3,"geo_long":0,"url":"https://one.test"},
        {"name":"Missing"}
    ])");
    auto stations=nearby(rows,*t.here,50);
    assert(stations.size()==2);
    t.refresh(stations);
    assert(t.index()==0 && t.current.name=="R&B");
    assert(t.report("playing",true).find("p1=R%26B&p2=Two")!=string::npos);
    t.command(1,"prev");
    t.command(1,"prev");
    assert(t.index()==1);
    t.command(2,"next");
    assert(t.index()==0);
    t.command(3,"preset2");
    assert(t.index()==1);
    t.skip();
    assert(t.index()==0);
    t.skip();
    assert(t.current.url==paradise.url);
    t.command(4,"scan");
    t.refresh(stations);
    t.here=Point{5,0};
    Stations remote{{"New","https://new.test",*t.here}};
    t.follow=false;
    t.refresh(remote);
    assert(t.current.name=="R&B");
    t.follow=true;
    t.refresh(remote);
    assert(t.current.name=="New");
    t.command(5,"main");
    t.refresh(stations);
    assert(t.current.url==paradise.url);
    static string disk;
    auto store=[](const Favourites& f){disk=f.encode(); return true;};
    t.command(6,"save1",false,store);
    assert(disk.empty());
    t.command(7,"save1",true,store);
    t.command(8,"preset2");
    t.command(9,"save3",true,store);
    t.command(10,"save1",true,store);
    Tuner restored;
    restored.favourites=Favourites::decode(disk);
    assert(restored.favourites.slots[0]->url==paradise.url);
    assert(!restored.favourites.slots[1] && restored.favourites.slots[2]->name=="Two");
    restored.here=Point{5,0};
    restored.command(1,"recall3");
    restored.refresh(remote);
    assert(restored.current.name=="Two" && restored.recalled==3 && restored.fixed);
    assert(restored.report("playing",false).find("&active=3")!=string::npos);
    restored.command(2,"scan");
    restored.refresh(remote);
    assert(restored.current.name=="New" && !restored.fixed);
    restored.command(3,"recall3");
    restored.command(4,"preset1");
    assert(!restored.recalled && restored.current.name=="New");
    restored.command(5,"clear3",true,[](const Favourites&){return false;});
    assert(restored.saveError && restored.favourites.slots[2]);
    restored.command(6,"clear3",true,store);
    restored.reset(6);
    assert(!Favourites::decode(disk).slots[2] && restored.favourites.slots[0]);
    assert(!Favourites::decode("bad").slots[0]);
    assert(!Favourites::decode(R"([{"url":"file:///bad","name":"x","geo_lat":0,"geo_long":0},null,null])").slots[0]);
    std::cout<<"Native tuning tests passed\n";
}
