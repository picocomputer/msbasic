// Makes src/fpconst.s, the maths functions' series and constants, for singles
// (4 mantissa bytes, the last a guard byte) and doubles (8). Run by hand, and
// only when a series changes:
//   g++ -O2 -std=gnu++17 -w fpconst.cc remez.cc -lquadmath -o fpconst
//   ./fpconst 4 5 5 3 4 4  8 8 11 7 9 8  3 3 4 3 3 4 > ../../src/fpconst.s
// The terms of SIN COS TAN ATN LOG EXP: in a single, in a double, and how many
// of a double's, the highest powers, are kept and summed as singles.
#include "fp.h"
#include <string>
#include <cstring>
Knobs K;Cnt C;
static Q one(Q){return 1;} static Q sq(Q u){return u<=0?0:sqrtq(u);}
static Q h=M_PI_2q;
static Q s_(Q u){Q x=sq(u);return x<1e-12Q?h:sinq(h*x)/x;} static Q ws(Q u){return 1/s_(u);}
static Q c_(Q u){return cosq(h*sq(u));}
static Q t_(Q u){Q x=sq(u);return x<1e-12Q?1/h:x/tanq(h*x);}
static Q a_(Q u){Q x=sq(u);return x<1e-12Q?1:atanq(x)/x;}
static Q l_(Q u){Q s=sq(u);return s<1e-12Q?2*M_LOG2Eq:(log1pq(s)-log1pq(-s))/s*M_LOG2Eq;}
static Q e_(Q f){return fabsq(f)<1e-12Q?M_LN2q*(1+f*M_LN2q/2):expm1q(f*M_LN2q)/f;}
static void pk(Q x,int N){F a=fq(x,8*N);int e=a.m?a.e+128:0;printf("        .byte $%02X",e);for(int i=0;i<N;i++){int b=a.m>>(8*(N-1-i))&255;if(!i)b=(b&127)|a.s<<7;printf(",$%02X",b);}puts("");}
int main(int c,char**v){ struct P{const char*n;fn f,w;Q a,b;}; Q tl=.1251Q,sl=.17165Q; P ps[]={{"sin",s_,ws,0,.25Q},{"cos",c_,one,0,.25Q},{"tan",t_,one,0,.25Q},{"atn",a_,one,0,tl*tl},{"log",l_,one,0,sl*sl},{"exp",e_,one,-.0625Q,.0625Q}};
  struct Kc{const char*n;Q v;}; std::vector<Kc> ks; static char nm[30][8];int z=0;
  for(int i=0;i<8;i++){sprintf(nm[z],"ex%d",i);ks.push_back({nm[z++],exp2q(i/8.Q)});} for(int i=1;i<=4;i++){sprintf(nm[z],"at%d",i);ks.push_back({nm[z++],atanq(i/4.Q)});} ks.push_back({"2pi",2/M_PIq});ks.push_back({"ln2",M_LN2q});ks.push_back({"l2e",M_LOG2Eq}); for(int i=0;i<6;i++){sprintf(nm[z],"e%d",1<<i);ks.push_back({nm[z++],powq(10,1<<i)});}
  puts("; Made by tools/fpconst (see there); not edited by hand.\n; A number: the exponent, then the mantissa with the sign for its top bit. A series:\n; the count of terms less one, then its coefficients, the highest power first; a\n; double's is two, the first in singles (fparith.s poly).\nk_one = 0"); for(int i=0;i<(int)ks.size();i++)printf("k_%s = %d\n",ks[i].n,i);
  const char*hl[]={"ktl","kth"}; for(int q=0;q<2;q++){printf("%s:\n",hl[q]);for(auto&p:ps){if(!q)printf("p_%s:",p.n);printf(" .byte %cps_%s,%cpd_%s\n",q?'>':'<',p.n,q?'>':'<',p.n);}}
  puts("; The series and the constants are in XRAM, the asset dialect-<label>y (fparith.s\n; ldb reads them through portal 1).\n.pushseg\n.segment \"FPX\"");
  // COS's last term is 1, and so is the first constant: shared
  auto tab=[&](int d,bool cs){int N=d?8:4;K.P=8*N-8;K.G=8;int i=0;for(auto&p:ps){if(!strcmp(p.n,"cos")!=cs){i++;continue;}int n=atoi(v[1+i+6*d]);i++;Poly r=remez(p.f,p.w,p.a,p.b,n);if(!strcmp(p.n,"log"))r.c[0]+=ldexpq(1,3-8*N);/* every cut on the way makes LOG2 a little small: 2 more in the guard byte */if(!strcmp(p.n,"cos"))r.c[0]=1;int m=d&&c>13?atoi(v[13+i-1]):0;printf("p%c_%s: .byte %d ; error 2^%.1f\n",d?'d':'s',p.n,m?m-1:n-1,log2((double)r.err));for(int j=n-1;j>=cs;j--){if(m&&j==n-1-m)printf("        .byte %d\n",n-m);if(m&&j>=n-m){K.P=24;pk(r.c[j],4);K.P=56;}else pk(r.c[j],N);}}
    if(cs){printf("k_%c:\n",d?'d':'s');for(auto&k:ks)pk(k.v,N);}};
  tab(0,false);tab(0,true);tab(1,true);tab(1,false);
  puts(".popseg");
   }
