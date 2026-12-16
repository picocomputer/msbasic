// Bit-exact model of binary floats with P mantissa bits and G guard bits.
// A working value has W = P+G bits. Values: (-1)^s * m * 2^(e-W), m's top bit set.
#pragma once
#include <quadmath.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cmath>
#include <vector>
typedef unsigned __int128 u128; typedef __int128 i128; typedef __float128 Q; typedef uint64_t u64;
struct Knobs { int P=24, G=8, RN=0 /*inner ops: 0 cut off, 1 nearest*/, FULL=1 /*1: temporaries and constants keep the guard bits; 0: only the accumulator does*/, R=0 /*reduction constant's bits; 0 = W*/; int W() const {return P+G;} int red() const {return R?R:W();} };
extern Knobs K;
struct Cnt { int mul=0, add=0, div=0, con=0, step=0, wide=0; }; extern Cnt C;
struct F { int s=0, e=0; u64 m=0; bool k=false; };   // k: something nonzero lies below m
static inline int blen(u128 x){ u64 h=x>>64; return h?128-__builtin_clzll(h):((u64)x?64-__builtin_clzll((u64)x):0); }
// x * 2^q (with sticky below) to w bits. rn: 0 cut, 1 nearest even
static inline F mk(int s,u128 x,int q,bool k,int w,int W,int rn){
  F r; if(!x) return r; int b=blen(x), d=b-w; r.s=s;
  u128 m; if(d>0){ u128 low=x&(((u128)1<<d)-1), half=(u128)1<<(d-1); m=x>>d; bool st=k||low;
     if(rn&&(low>half||(low==half&&(k||(m&1))))) { m++; if(m>>w){m>>=1;d++;} } r.k=st; }
  else { m=x<<-d; r.k=k; }
  r.m=(u64)(m<<(W-w)); r.e=q+d+w; return r; }
static inline F rnd(F a){ return mk(a.s,a.m,a.e-K.W(),a.k,K.P,K.W(),1); }          // to P bits, nearest even
static inline F st(F a){ if(K.FULL){a.k=false;return a;} a=rnd(a); a.k=false; return a; } // through memory
static inline F mul(F a,F b){ C.mul++; if(!a.m||!b.m) return F(); int W=K.W(); return mk(a.s^b.s,(u128)a.m*b.m,a.e+b.e-2*W,false,W,W,K.RN); }
static inline F divi(F a,F b){ C.div++; if(!a.m) return F(); int W=K.W(); int sh=128-blen(a.m)-0; u128 n=(u128)a.m<<(sh>64?64:sh); int s2=(sh>64?64:sh);
  u128 q=n/b.m; bool k=(n%b.m)!=0; return mk(a.s^b.s,q,a.e-b.e-s2,k,W,W,K.RN); }
static inline F add(F a,F b){ C.add++; if(!a.m) {b.k=false;return b;} if(!b.m) {a.k=false;return a;} if(a.e<b.e){F t=a;a=b;b=t;} int W=K.W();
  int d=a.e-b.e; const int up=60; u128 x=(u128)a.m<<up, y=(u128)b.m<<up; bool k=false;
  if(d>120){y=0;k=true;} else if(d){ k=(y&(((u128)1<<d)-1))!=0; y>>=d; }
  int s=a.s; if(a.s==b.s) x+=y; else { if(k) y+=1; if(x>=y) x-=y; else {x=y-x;s^=1;} }  // borrow for the lost bits, sticky stays
  return mk(s,x,a.e-W-up,k,W,W,K.RN); }
static inline F neg(F a){ a.s^=1; return a; }
static inline F sub(F a,F b){ return add(a,neg(b)); }
static inline F fq(Q x,int w){ F r; if(x==0) return r; int s=x<0; if(s) x=-x; int e; Q f=frexpq(x,&e); Q t=ldexpq(f,100); u128 m=(u128)t; return mk(s,m,e-100,t!=(Q)m,w,K.W(),1); }
static inline F con(Q x){ C.con++; return fq(x,K.FULL?K.W():K.P); }
static inline F inp(Q x){ return fq(x,K.P); }
static inline Q toq(F a){ Q x=ldexpq((Q)a.m,a.e-K.W()); return a.s?-x:x; }
static inline F scale(F a,int n){ if(a.m) a.e+=n; return a; }
static inline F ival(int i){ return i?mk(i<0,(u128)abs(i),0,false,K.W(),K.W(),1):F(); }
// Remez: f(u) on [a,b] as a polynomial of n coefficients, weight w; c[0] the constant term
typedef Q(*fn)(Q);
struct Poly { std::vector<Q> c; Q err; };
Poly remez(fn f, fn w, Q a, Q b, int n);
