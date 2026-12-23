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
    std::cout<<"Native tuning tests passed\n";
}
