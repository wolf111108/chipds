#include <bits/stdc++.h>
using namespace std;
using sums=array<long long,5>;
struct entry {sums total[2]{};};
void need(bool x,string m){if(!x)throw runtime_error(m);}
int main(int argc,char**argv){
 string n=argv[1],name,line;
 int id,ia,b,e,count=0,end=0;
 long long ns[2]={};
 vector<entry> data;
 vector<string> form;
 ifstream rows("segments.txt");
 while(rows>>name>>id>>ia>>b>>e)if(name==n){
   need(id==count && b==end && e>b && ia==id%2,"seg");
   end=e;
   ifstream f(n+"."+to_string(id)+".saif");
   size_t k=0,j=0; bool dur=false,scale=false;
   while(getline(f,line)){
     if(!id)form.push_back(line);
     need(k<form.size(),"size");
     auto &ref=form[k++];
     if(line.find("(T0 ")!=string::npos){
        if(!id)data.emplace_back();
        need(ref.find("(T0 ")!=string::npos && j<data.size(),"layout");
        sums a;
        need(sscanf(line.c_str()," (T0 %lld) (T1 %lld) (TX %lld)",&a[0],&a[1],&a[2])==3,"times");
        need(bool(getline(f,line)) && sscanf(line.c_str()," (TC %lld) (IG %lld)",&a[3],&a[4])==2,"transitions");
        for(int h=0;h<2-ia;h++)for(int i=0;i<5;i++)data[j].total[h][i]+=a[i];
        j++;
     } else if(line.find("(DURATION ")==0){
        need(stod(line.substr(10))==(e-b)*5,"duration "+line);
        dur=true;
     } else if(line.find("(DATE ")!=0){
        need(line==ref,"different nets "+line);
        if(line=="(TIMESCALE 1 ns)")scale=true;
     }
   }
   need(dur && scale && k==form.size() && j==data.size() && j>0,"file");
   for(int h=0;h<2-ia;h++)ns[h]+=(e-b)*5;
   cout<<name<<" "<<id<<" "<<j<<" "<<ns[0]<<" "<<ns[1]<<endl;
   count++;
 }
 need(count>=3 && count%2==1,"count");
 for(int h=0;h<2;h++){
   ofstream f(n+(h?"/resident/":"/board/")+"dut.saif");
   size_t j=0;
   for(auto &l:form){
     if(l.find("(T0 ")!=string::npos){
       auto &a=data[j++].total[h];
       string sp(l.find('('),' ');
       f<<sp<<"(T0 "<<a[0]<<") (T1 "<<a[1]<<") (TX "<<a[2]<<")\n"<<sp<<"(TC "<<a[3]<<") (IG "<<a[4]<<")\n";
     }else if(l.find("(DURATION ")==0)f<<"(DURATION "<<ns[h]<<".00)\n";
     else f<<l<<"\n";
   }
   f.close();need(bool(f),"write");
 }
}
