#include "fp.h"
#include <map>
#include <tuple>
static Q ev(const std::vector<Q>&c,Q t){Q s=0;for(int i=(int)c.size()-1;i>=0;i--)s=s*t+c[i];return s;}
static Poly go(fn f,fn w,Q a,Q b,int n){
  // in t = u/b' to keep the system well scaled
  Q sc=fabsq(a)>fabsq(b)?fabsq(a):fabsq(b); int N=n+1; std::vector<Q> x(N);
  for(int i=0;i<N;i++) x[i]=(a+b)/2-(b-a)/2*cosq(M_PIq*i/(N-1));
  Poly p;
  for(int it=0;it<40;it++){
    std::vector<std::vector<Q>> A(N,std::vector<Q>(N+1));
    for(int i=0;i<N;i++){Q t=x[i]/sc,q=1;for(int j=0;j<n;j++){A[i][j]=q;q*=t;}A[i][n]=((i&1)?-1:1)/w(x[i]);A[i][N]=f(x[i]);}
    for(int c=0;c<N;c++){int pi=c;for(int r=c+1;r<N;r++)if(fabsq(A[r][c])>fabsq(A[pi][c]))pi=r;std::swap(A[c],A[pi]);
      for(int r=0;r<N;r++)if(r!=c){Q m=A[r][c]/A[c][c];for(int k=c;k<=N;k++)A[r][k]-=m*A[c][k];}}
    std::vector<Q> c(n);for(int j=0;j<n;j++)c[j]=A[j][N]/A[j][j];Q E=fabsq(A[n][N]/A[n][n]);
    const int M=1500;std::vector<Q> nx;std::vector<Q> ne;Q mx=0;
    for(int i=0;i<=M;i++){Q u=(a+b)/2-(b-a)/2*cosq(M_PIq*i/M);Q e=(ev(c,u/sc)-f(u))*w(u);if(fabsq(e)>mx)mx=fabsq(e);
      if(nx.empty()||(e>0)!=(ne.back()>0)){nx.push_back(u);ne.push_back(e);}else if(fabsq(e)>fabsq(ne.back())){nx.back()=u;ne.back()=e;}}
    while((int)nx.size()>N){ if(fabsq(ne.front())<fabsq(ne.back())){nx.erase(nx.begin());ne.erase(ne.begin());}else{nx.pop_back();ne.pop_back();}}
    p.c=c;p.err=mx;Q q=1;for(int j=0;j<n;j++){p.c[j]/=q;q*=sc;}
    if((int)nx.size()<N||mx<E*1.001Q)break; x=nx;
  }
  return p;}
Poly remez(fn f,fn w,Q a,Q b,int n){ static std::map<std::tuple<fn,fn,double,double,int>,Poly> m; auto k=std::make_tuple(f,w,(double)a,(double)b,n);
  auto i=m.find(k); if(i!=m.end())return i->second; return m[k]=go(f,w,a,b,n);}
