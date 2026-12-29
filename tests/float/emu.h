// A 65C02 with exact cycle counts (W65C02S; decimal mode for ADC only). BRK or an unknown opcode stops it.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <map>
#include <string>
struct Cpu { uint8_t m[65536]; uint8_t xr[65536]; uint8_t a=0,x=0,y=0,s=0xff; bool c=0,z=0,n=0,v=0,d=0; uint16_t pc=0; uint64_t cy=0; bool bad=false, stopped=false; int stop=-1;
  std::map<std::string,int> L;
  // a built dialect: B.rp6502, whose assets begin with the address to load them at, and its names in B.sym
  bool load(const std::string&b){ memset(m,0,sizeof m); memset(xr,0,sizeof xr); static char l[65536]; FILE*f=fopen((b+".rp6502").c_str(),"rb"); if(!f)return false;
    while(fgets(l,sizeof l,f)){ unsigned n; char k[80]=""; if(sscanf(l,"#>$%x %*s %79s",&n,k)<1)continue; std::string d(n,0); if(fread(&d[0],1,n,f)!=n)break;
      uint8_t*to=!strcmp(k,"dialect-4")?m:!strcmp(k,"dialect-4y")?xr:0; if(to)memcpy(to+((uint8_t)d[0]|(uint8_t)d[1]<<8),&d[2],n-2); }
    fclose(f); f=fopen((b+".sym").c_str(),"r"); if(!f)return false; char k[256]; int v; while(fgets(l,sizeof l,f))if(sscanf(l,"%255s %*s %i",k,&v)==2)L[k]=v; fclose(f); return true; }
  int at(const char*l){ auto i=L.find(l); if(i==L.end()){fprintf(stderr,"no label %s\n",l);exit(1);} return i->second; }
  void nz(uint8_t q){z=!q;n=q>>7;}
  uint8_t f(){return m[pc++];} uint16_t f2(){uint16_t q=m[pc]|m[(uint16_t)(pc+1)]<<8;pc+=2;return q;}
  uint16_t zpw(uint8_t q){return m[q]|m[(uint8_t)(q+1)]<<8;}
  // returns the address, adds cycles; pen: a page crossed costs one
  uint16_t ea(int md,bool pen){ uint16_t b,r; switch(md){ case 0:r=pc++;cy+=2;return r; case 1:cy+=3;return f(); case 2:cy+=4;return (uint8_t)(f()+x); case 3:cy+=4;return (uint8_t)(f()+y);
    case 4:cy+=4;return f2(); case 5:b=f2();r=b+x;cy+=4+(!pen||(b^r)>>8);return r; case 6:b=f2();r=b+y;cy+=4+(!pen||(b^r)>>8);return r;
    case 7:cy+=6;return zpw(f()+x); case 8:b=zpw(f());r=b+y;cy+=5+(!pen||(b^r)>>8);return r; case 9:cy+=5;return zpw(f()); } return 0; }
  void adc(uint8_t q,bool dec=false){if(dec&&d){int l=(a&15)+(q&15)+c,h=(a>>4)+(q>>4);if(l>9){l-=10;h++;}c=h>9;if(c)h-=10;a=h<<4|l;nz(a);cy++;return;}int t=a+q+c;v=(~(a^q)&(a^t))>>7&1;c=t>255;a=t;nz(a);}
  void cmp(uint8_t r,uint8_t q){c=r>=q;nz(r-q);}
  void br(bool t){int8_t d=f();cy+=2;if(t){uint16_t o=pc;pc+=d;cy+=1+((o^pc)>>8?1:0);}}
  void push(uint8_t q){m[0x100+s--]=q;} uint8_t pull(){return m[0x100+ ++s];}
  uint8_t sh(int k,uint8_t q){bool o=c; switch(k){case 0:c=q>>7;q<<=1;break;case 1:c=q>>7;q=q<<1|o;break;case 2:c=q&1;q>>=1;break;default:c=q&1;q=q>>1|o<<7;} nz(q);return q;}
  // the RIA's XRAM portals (RW0/STEP0/ADDR0 at $FFE4, RW1/STEP1/ADDR1 at $FFE8): an absolute
  // access to RW reads or writes XRAM at ADDR, then ADDR steps by STEP
  bool step(){ uint8_t o=m[pc]; uint16_t t=m[(uint16_t)(pc+1)]|m[(uint16_t)(pc+2)]<<8; int pt=(t==0xFFE4||t==0xFFE8)&&(((o&0x0C)==0x0C&&!(o&0x10))||o==0x9C)?t:0;
    uint16_t a0=m[0xFFE6]|m[0xFFE7]<<8,a1=m[0xFFEA]|m[0xFFEB]<<8; m[0xFFE4]=xr[a0]; m[0xFFE8]=xr[a1];
    bool r=step0(); if(pt){ uint16_t&ad=pt==0xFFE4?a0:a1; bool w=o==0x8C||o==0x8D||o==0x8E||o==0x9C||o==0x0E||o==0x2E||o==0x4E||o==0x6E||o==0xCE||o==0xEE||o==0x0C;
      if(w) xr[ad]=m[pt]; ad+=(int8_t)m[pt+1]; m[pt+2]=ad; m[pt+3]=ad>>8; } return r; }
  bool step0(){ uint8_t o=f(); int aaa=o>>5,bbb=(o>>2)&7,cc=o&3;
    static const int M1[8]={7,1,0,4,8,2,6,5};
    if(cc==1||(cc==2&&(o&0x1f)==0x12)){ int md=cc==2?9:M1[bbb]; if(o==0x89){uint8_t q=f();cy+=2;z=!(a&q);return true;}
      if(aaa==4){uint16_t e=ea(md,false);m[e]=a;return true;} uint8_t q=m[ea(md,true)]; switch(aaa){case 0:a|=q;nz(a);break;case 1:a&=q;nz(a);break;case 2:a^=q;nz(a);break;case 3:adc(q,true);break;case 5:a=q;nz(a);break;case 6:cmp(a,q);break;case 7:adc(~q);break;} return true; }
    if(cc==2&&aaa<4&&(bbb==1||bbb==3||bbb==5||bbb==7)){ int md=bbb==1?1:bbb==3?4:bbb==5?2:5; uint16_t e=ea(md,true); cy+=2; m[e]=sh(aaa,m[e]); return true; }
    if(cc==2&&aaa<4&&bbb==2){cy+=2;a=sh(aaa,a);return true;}
    uint16_t e; uint8_t q; switch(o){
      case 0xa2:case 0xa6:case 0xb6:case 0xae:case 0xbe: x=m[ea(o==0xa2?0:o==0xa6?1:o==0xb6?3:o==0xae?4:6,true)];nz(x);break;
      case 0xa0:case 0xa4:case 0xb4:case 0xac:case 0xbc: y=m[ea(o==0xa0?0:o==0xa4?1:o==0xb4?2:o==0xac?4:5,true)];nz(y);break;
      case 0x86:case 0x96:case 0x8e: m[ea(o==0x86?1:o==0x96?3:4,false)]=x;break; case 0x84:case 0x94:case 0x8c: m[ea(o==0x84?1:o==0x94?2:4,false)]=y;break;
      case 0x64:case 0x74:case 0x9c:case 0x9e: m[ea(o==0x64?1:o==0x74?2:o==0x9c?4:5,false)]=0;break;
      case 0xe0:case 0xe4:case 0xec: cmp(x,m[ea(o==0xe0?0:o==0xe4?1:4,true)]);break; case 0xc0:case 0xc4:case 0xcc: cmp(y,m[ea(o==0xc0?0:o==0xc4?1:4,true)]);break;
      case 0xe6:case 0xf6:case 0xee:case 0xfe: e=ea(o==0xe6?1:o==0xf6?2:o==0xee?4:5,false);cy+=2;nz(++m[e]);break; case 0xc6:case 0xd6:case 0xce:case 0xde: e=ea(o==0xc6?1:o==0xd6?2:o==0xce?4:5,false);cy+=2;nz(--m[e]);break;
      case 0x24:case 0x34:case 0x2c:case 0x3c: q=m[ea(o==0x24?1:o==0x34?2:o==0x2c?4:5,true)];z=!(a&q);n=q>>7;v=q>>6&1;break;
      case 0x04:case 0x0c: e=ea(o==4?1:4,false);cy+=2;z=!(a&m[e]);m[e]|=a;break; case 0x14:case 0x1c: e=ea(o==0x14?1:4,false);cy+=2;z=!(a&m[e]);m[e]&=~a;break;
      case 0x1a:cy+=2;nz(++a);break;case 0x3a:cy+=2;nz(--a);break; case 0xe8:cy+=2;nz(++x);break;case 0xca:cy+=2;nz(--x);break;case 0xc8:cy+=2;nz(++y);break;case 0x88:cy+=2;nz(--y);break;
      case 0xaa:cy+=2;nz(x=a);break;case 0x8a:cy+=2;nz(a=x);break;case 0xa8:cy+=2;nz(y=a);break;case 0x98:cy+=2;nz(a=y);break;
      case 0x18:cy+=2;c=0;break;case 0x38:cy+=2;c=1;break;case 0xb8:cy+=2;v=0;break;case 0xf8:cy+=2;d=1;break;case 0xd8:cy+=2;d=0;break;case 0xea:cy+=2;break;
      case 0x48:cy+=3;push(a);break;case 0xda:cy+=3;push(x);break;case 0x5a:cy+=3;push(y);break;case 0x68:cy+=4;nz(a=pull());break;case 0xfa:cy+=4;nz(x=pull());break;case 0x7a:cy+=4;nz(y=pull());break;
      case 0x08:cy+=3;push(c|z<<1|0x30|v<<6|n<<7);break;case 0x28:cy+=4;q=pull();c=q&1;z=q>>1&1;v=q>>6&1;n=q>>7;break;
      case 0x10:br(!n);break;case 0x30:br(n);break;case 0x50:br(!v);break;case 0x70:br(v);break;case 0x90:br(!c);break;case 0xb0:br(c);break;case 0xd0:br(!z);break;case 0xf0:br(z);break;case 0x80:br(true);break;
      case 0x20:e=f2();cy+=6;push((pc-1)>>8);push(pc-1);pc=e;break; case 0x60:cy+=6;e=pull();e|=pull()<<8;pc=e+1;break; case 0x4c:cy+=3;pc=f2();break;
      case 0x6c:cy+=6;e=f2();pc=m[e]|m[e+1]<<8;break; case 0x7c:cy+=6;e=f2()+x;pc=m[e]|m[e+1]<<8;break;
      default: bad=true;return false; } return true; }
  // cycles from the first instruction to the RTS, its 6 included; or it gets to stop
  uint64_t call(int ad){ s=0xff;push(0xff);push(0xfe);pc=ad;bad=false;uint64_t c0=cy;long lim=5000000;stopped=false;while(pc!=0xffff&&lim--){if(pc==stop){stopped=true;break;}if(!step())break;}if(lim<=0)bad=true;return cy-c0;}
};
