// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Host model of the board's microcontroller: the order of commands is that of
// its firmware (start-up, mounts, sector polls, keys, mouse, menu picture).
// The menu goes as the firmware sends it: cleared in one frame of eight lines,
// shown with 43h, drawn by lines; no key reaches the core while it is shown.
// Arguments name=value: rom fd hd nv (files), status (menu bits), end, keys,
// mouse, keyend, osd, shot, save, swap (ms), fd2 (the floppy after swap),
// menu (ms; status2: menu bits it leaves, treset=1: its Reset PC, reload=1:
// its Load BIOS), button (ms, held 100 ms), loadbios (ms: Load BIOS
// with no menu shown), snap and load (state files), late
// (half periods of the 96 MHz clock to wait after the BIOS is sent). Writes
// io.txt (guest I/O), dma.txt, log.txt (host), ram.bin and changed images.
// av=1: the steps of tests/sidi_av_boot.asm (words Fxxxh on port 2F0h, which come as two bytes). For a
// picture step the pins are written to av_MM_a.bin and, with an empty menu
// shown, av_MM_b.bin, one byte for each dot clock: bit 0 HSYNC, bit 1 VSYNC,
// bits 3:2 the colour (0 black, 1 the menu's ground, 3 white, 2 any other).
// For a sound step the audio pin is taken for 40 ms: its mean and its parts
// at 500 Hz and at the speaker's 1193182/1193 Hz, as fractions of the pin's
// range, then the same three for the right pin. At the end the same two
// files with the reset button held (av_own). dac.txt: each change of what the
// Sound Blaster's DAC channels take (ms, left, right), when there is one.
// When the core's features ask for a CD-ROM on the second IDE channel, the
// firmware's IDE service: a poll on the data select in every round, and the
// commands of the unit answered in its order. cd: a disc image of 2,048-byte
// sectors, put in at cdat ms (default: at once) as the menu does it, with the
// file index of the menu entry and the commands of an image in slot 1, and
// taken out at cdout ms as the menu does it. cdraw=1: the image has sectors of
// 2,352 bytes, the data after 16 bytes (one MODE1/2352 track of a CUE sheet).
// hdout: the fixed disk's image removed from the menu at that time; hdin: put
// in, also in place of the one there. Both stop the machine and start it again.
// until: the run ends 200 ms after this text is on the text screen.
// cd.txt: every command block read and every block sent.
// sync.txt: each change of the period of HSYNC (10 %) or VSYNC (2 %) on the pins,
// in ms from rising edge to rising edge, and each change of the dot clock.
#include "Vfull.h"
#include "Vfull_sidi_full_tb.h"
#include "verilated.h"
#include "verilated_save.h"
#include <cstdio>
#include <cmath>
#include <fcntl.h>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <map>
#include <string>
#include <vector>
#include <algorithm>
typedef std::vector<unsigned char> Bytes;
static Vfull*t;static FILE*fio,*fdma,*flog;
struct State{uint64_t n;double vph;int poll,key,mouse;double nextkey,nextmouse;unsigned long long rd[4],wr[4];}S;
double sc_time_stamp(){return S.n*5.208;}
static double ms(){return S.n/192000.0;}
static bool capture=false;static int cx=0,cy=0,maxx=0,maxy=0;static Bytes frame(1100*600*3);static bool phs=false,pvs=false;static int vsyncs=0;
static uint64_t failn=0;static int ports_skip=1;static unsigned lastp=0,lastd=0,lastw=0;static long same=0;
static std::vector<unsigned> steps;static unsigned steplow=0;static FILE*pins=0;static bool listen=false;
static double tone[10];static long toned=0;static FILE*fdac=0;static unsigned lastdac=0x8080;static const double TONES[2]={500.0,1193182.0/1193};
#ifdef CPU_16
// A half() is four ticks; clk turns every 8, cpu_clk every 3, cpu_mark every 48,
// after the edge as the register it is.
static void processor(){uint64_t u=4*(S.n-1);t->cpu_clk=u%6<3;}
static void processor_rest(){uint64_t u=4*(S.n-1);if(u%48==0)t->cpu_mark=!t->cpu_mark;for(int i=1;i<4;i++)if((u+i)%3==0){t->cpu_clk=(u+i)%6<3;t->eval();}}
#else
static void processor(){t->cpu_clk=S.n&1;}
static void processor_rest(){}
#endif
static void half(){S.n++;processor();bool pos=false;if(S.n&1){bool c=((S.n>>1)&1)^1;pos=c&&!t->clk;t->clk=c;}
 S.vph+=(t->sel25?25.2:28.35)/192.0;bool vp=false;if(S.vph>=.5){S.vph-=.5;t->video_clk=!t->video_clk;vp=t->video_clk;}
 t->eval();
 processor_rest();
 if(pos){
  if(t->io_ev){unsigned w=t->io_w|t->io_wd<<1;if(t->io_p==lastp&&t->io_d==lastd&&w==lastw&&!t->io_w)same++;else{
    if(same)fprintf(fio,"  repeated %ld\n",same);same=0;lastp=t->io_p;lastd=t->io_d;lastw=w;
    fprintf(fio,"%.4f %s%s %04x %04x\n",ms(),t->io_w?"W":"R",t->io_wd?"w":"b",t->io_p,t->io_d);}}
  if(t->io_ev&&t->io_w&&t->io_p==0x2f0)steplow=t->io_d&255;if(t->io_ev&&t->io_w&&t->io_p==0x2f1&&(t->io_d&255)>=0xf0)steps.push_back((t->io_d&255)<<8|steplow);
  if(listen){double w=6.283185307179586*toned/48e6,b=t->speaker,r=t->right;toned++;tone[4]+=b;tone[9]+=r;for(int i=0;i<2;i++){double c=cos(w*TONES[i]),s=sin(w*TONES[i]);tone[2*i]+=b*c;tone[2*i+1]+=b*s;tone[5+2*i]+=r*c;tone[6+2*i]+=r*s;}}
  if((unsigned)(t->dac_l<<8|t->dac_r)!=lastdac){lastdac=t->dac_l<<8|t->dac_r;if(!fdac)fdac=fopen("dac.txt","w");fprintf(fdac,"%.4f %02x %02x\n",ms(),t->dac_l,t->dac_r);}
  if(t->dma_ev)fprintf(fdma,"%.4f %06x %d %04x\n",ms(),t->dma_a,t->dma_wd,t->dma_d);
  if((t->failed||t->cpu_failed)&&!failn){failn=S.n;fprintf(flog,"FAILED storage %d machine %d at %.3f ms pc %06x\n",t->failed,t->cpu_failed,ms(),t->pc);fflush(flog);}
 }
 if(pins&&vp){unsigned r=t->vr,g=t->vg,b=t->vb;fputc(t->hs|t->vs<<1|(!(r|g|b)?0:(r==0&&g==0&&b==16)?4:(r&g&b)==63?12:8),pins);}
 if(vp){static bool h=0,v=0,q=0;static double lh=0,lv=0,ph=0,pv=0;static FILE*f=0;if(!f)f=fopen("sync.txt","w");double n=ms();
  if(t->sel25!=q){q=t->sel25;fprintf(f,"%.4f clock %s\n",n,q?"25":"28");}
  if(t->hs&&!h){double d=n-lh;if(d>ph*1.1||d<ph*.9)fprintf(f,"%.4f hs period %.5f was %.5f\n",n,d,ph);ph=d;lh=n;}h=t->hs;
  if(t->vs&&!v){double d=n-lv;if(d>pv*1.02||d<pv*.98){fprintf(f,"%.4f VS period %.4f was %.4f\n",n,d,pv);fflush(f);}pv=d;lv=n;}v=t->vs;}
 if(capture&&vp){if(t->hs!=phs){if(!t->hs){cx=0;cy++;}phs=t->hs;}if(t->vs!=pvs){if(!t->vs){vsyncs++;cy=0;}pvs=t->vs;}
  if(vsyncs==1&&cx<1100&&cy<600){unsigned char*p=&frame[(cy*1100+cx)*3];p[0]=t->vr<<2;p[1]=t->vg<<2;p[2]=t->vb<<2;}cx++;}
}
static void adv(long h){while(h--)half();}
static void us(double u){adv((long)(u*192));}
static int H=4;
static unsigned spi(unsigned o){unsigned in=0;for(int k=7;k>=0;k--){t->sck=0;t->mosi=o>>k&1;adv(H);in=in<<1|t->miso;t->sck=1;adv(H);}us(.2);return in;}
static void sel(int c){us(.3);if(c==2)t->conf=0;else if(c==1)t->ss3=0;else t->ss2=0;us(.1);}
static void rel(){us(.1);t->conf=t->ss2=t->ss3=1;us(.5);}
static Bytes img[4];static std::string name[4];static int ackerr=0;static Bytes rom;static bool slow=true;
static void cmd(int c,std::initializer_list<unsigned> b){sel(c);for(unsigned x:b)spi(x);rel();}
static uint64_t status=0;
static void set_status(uint64_t v,uint64_t m){status=(status&~m)|(v&m);cmd(2,{0x15,(unsigned)(status&255)});sel(2);spi(0x1e);for(int i=0;i<8;i++)spi(status>>(8*i)&255);rel();}
static void mount(int u){uint64_t z=img[u].size();sel(2);spi(0x1d);for(int i=0;i<16;i++)spi(i<8?z>>(8*i)&255:0);rel();cmd(2,{0x1c,(unsigned)u});fprintf(flog,"%.3f mount %d, %llu bytes\n",ms(),u,(unsigned long long)z);}
static void load_rom(const Bytes&r,int index){
 cmd(0,{0x55,(unsigned)index});sel(0);spi(0x56);for(int i=0;i<32;i++)spi(i<28?0x20:(r.size()>>(8*(i-28)))&255);rel();cmd(0,{0x53,0xff});
 for(size_t p=0;p<r.size();p+=4096){sel(0);spi(0x54);for(size_t i=p;i<p+4096&&i<r.size();i++)spi(r[i]);rel();us(20);}
 cmd(0,{0x53,0x00});}
static std::string conf;
static bool poll(){ // sector request
 unsigned c,u;uint32_t l=0;sel(2);spi(0x16);c=spi(0);u=spi(0)&3;for(int i=0;i<4;i++)l=l<<8|spi(0);rel();S.poll++;
 if((c&0xf0)!=0x60){fprintf(flog,"%.3f BAD status %02x\n",ms(),c);ackerr++;return false;}
 if(!(c&3))return false;
 Bytes&f=img[u];bool wr=(c&3)==2;fprintf(flog,"%.3f %s unit %u lba %u%s\n",ms(),wr?"WRITE":"read",u,l,(l+1)*512ull>f.size()?" OUTSIDE":"");
 if(wr){cmd(2,{0x23,u});sel(2);spi(0x18);Bytes b(512);for(auto&x:b)x=spi(0);rel();if((l+1)*512ull<=f.size())memcpy(&f[l*512],b.data(),512);S.wr[u]++;us(300);}
 else{us(300);cmd(2,{0x23,u});sel(2);spi(0x17);for(int i=0;i<512;i++)spi(l*512ull+i<f.size()?f[l*512+i]:0);rel();S.rd[u]++;}
 return true;}
// The other questions of the firmware's loop: none is answered by this core.
static void idle(){unsigned a,b,k,m;sel(2);spi(0x1b);a=spi(0);rel();sel(2);spi(0x1f);b=spi(0);rel();sel(2);spi(0x0e);k=spi(0);spi(0);rel();sel(2);spi(0x0f);m=spi(0);spi(0);rel();
 if((a&0x81)==0x81||b||k==0x0e||m==0x0f){fprintf(flog,"%.3f BAD answers %02x %02x %02x %02x\n",ms(),a,b,k,m);ackerr++;}}
// ---- The IDE service.
static uint32_t features=0;static Bytes cd;static bool cdin=false;static size_t cdsize=2048,cdskip=0;static uint32_t cdlba=0;static FILE*fcd=0;static unsigned sense[3]={0,0,0};static bool cdplay=false;static int cdsectors=0;static int idecmds=0,ideblocks=0,idelate=0;
static unsigned ide_poll(){sel(0);unsigned c=spi(0);for(int i=0;i<5;i++)spi(0);rel();return c;}
static void ide_regs(unsigned e,unsigned n,unsigned s,unsigned l,unsigned h,unsigned d){sel(0);spi(0x90);for(int i=0;i<8;i++)spi(0);
 spi(e);spi(0);spi(n);spi(0);spi(s);spi(0);spi(l);spi(0);spi(h);spi(0);spi(d);rel();}
static void ide_status(unsigned x){sel(0);spi(0xf0);spi(x);for(int i=0;i<4;i++)spi(0);rel();}
static void ide_error(unsigned k,unsigned a){sense[0]=k;sense[1]=a;sense[2]=0;ide_regs(k<<4|4,3,0,0,0,0xa0);ide_status(0x91);fprintf(fcd,"%.3f error %x/%02x\n",ms(),k,a);}
static bool ide_wait(unsigned bit,double limit){double t0=ms();while(!(ide_poll()&bit)){if(limit&&ms()-t0>limit)return false;us(50);}return true;}
// Blocks no longer than the host's limit; before each one the firmware waits,
// with no limit of time, until the block before is read.
static void ide_packet(const unsigned char*d,size_t size,unsigned limit,bool last){
 while(size){size_t n=size<limit?size:limit;ide_wait(4,0);ide_regs(0,2,0,n&255,n>>8,0xa0);
  sel(0);spi(0xa0);for(int i=0;i<5;i++)spi(0);for(size_t i=0;i<n;i++)spi(d[i]);rel();ideblocks++;
  fprintf(fcd,"%.3f block of %zu\n",ms(),n);d+=n;size-=n;ide_status(last&&!size?0x90:0x10);}}
static void ide(unsigned c){
 if(!(c&4))return;
 unsigned tfr[8],cs1=0;sel(0);spi(0x80);for(int i=0;i<5;i++)spi(0);for(int i=0;i<8;i++){unsigned x=spi(0);if(i==6)cs1=x&1;tfr[i]=spi(0);}rel();idecmds++;
 fprintf(fcd,"%.3f command %02x, channel %u, registers %02x %02x %02x %02x %02x %02x\n",ms(),tfr[7],cs1,tfr[1],tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);
 if(!cs1||(tfr[6]&0x10)){ide_status(0x91);ackerr++;return;}
 if(tfr[7]==0xa1){unsigned char id[512];memset(id,0,512);id[0]=0x80;id[1]=0x85;id[99]=0x01;memcpy(id+54,"iMTSC  DORDMvi e",16);
  ide_regs(0,tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);ide_status(0x08);sel(0);spi(0xa0);for(int i=0;i<5;i++)spi(0);for(int i=0;i<512;i++)spi(id[i]);rel();ide_status(0x90);ideblocks++;return;}
 if(tfr[7]!=0xa0){ide_regs(4,tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);ide_status(0x91);ackerr++;return;}
 unsigned limit=tfr[4]|tfr[5]<<8;if(limit==0||limit==0xffff)limit=0xfffe;
 ide_regs(0,1,tfr[3],tfr[4],tfr[5],tfr[6]);ide_status(0x24);
 if(!ide_wait(8,20)){idelate++;ide_error(2,4);return;}
 unsigned char p[12];sel(0);spi(0xb0);for(int i=0;i<5;i++)spi(0);for(int i=0;i<12;i++)p[i]=spi(0xff);rel();
 fprintf(fcd,"%.3f packet",ms());for(int i=0;i<12;i++)fprintf(fcd," %02x",p[i]);fprintf(fcd,", limit %u\n",limit);
 unsigned char b[64];memset(b,0,sizeof b);size_t n;uint32_t last=cd.size()/cdsize;bool msf=p[1]&2;
 auto at=[&](unsigned char*q,uint32_t l){if(msf){l+=150;q[0]=0;q[1]=l/4500;q[2]=l/75%60;q[3]=l%75;}else{q[0]=l>>24;q[1]=l>>16;q[2]=l>>8;q[3]=l;}};
 auto ok=[&](){sense[0]=sense[1]=0;ide_regs(0,3,0,0,0,0xa0);ide_status(0x90);};
 switch(p[0]){
  case 0x00:if(cdin)ok();else ide_error(2,0x3a);break;
  case 0x1b:if(cdin||!(p[4]&1))ok();else ide_error(2,0x3a);break;
  case 0x4e:if(cdin)ok();else ide_error(2,0x3a);break;
  case 0x4b:if(cdin)ide_error(5,0x2c);else ide_error(2,0x3a);break;
  case 0x03:n=p[4]?p[4]:4;if(n>16)n=16;b[0]=0xf0;b[2]=sense[0];b[12]=sense[1];b[13]=sense[2];ide_status(0x28);ide_packet(b,n,limit,true);break;
  case 0x12:n=p[3]<<8|p[4];if(n>36)n=36;b[0]=5;b[1]=0x80;b[2]=b[3]=2;memcpy(b+8,"MiST    CDROM           ",24);sense[0]=sense[1]=0;ide_status(0x28);ide_packet(b,n,limit,true);break;
  case 0x25:if(!cdin){ide_error(2,0x3a);break;}b[0]=last>>24;b[1]=last>>16;b[2]=last>>8;b[3]=last;b[6]=8;sense[0]=sense[1]=0;ide_status(0x28);ide_packet(b,8,limit,true);break;
  case 0x43:{if(!cdin){ide_error(2,0x3a);break;}
   n=p[7]<<8|p[8];size_t z;
   if((p[2]&15)==0){if(p[6]>1&&p[6]!=0xaa){ide_error(5,0x26);break;}
    z=4;b[2]=b[3]=1;if(p[6]<=1){b[5]=0x14;b[6]=1;at(b+8,0);z=12;}b[z+1]=0x14;b[z+2]=0xaa;at(b+z+4,last);z+=8;}
   else if((p[2]&15)==1){z=12;b[2]=b[3]=1;b[5]=0x14;b[6]=1;at(b+8,0);}
   else{ide_error(5,0x26);break;}
   b[0]=(z-2)>>8;b[1]=z-2;if(n>z)n=z;sense[0]=sense[1]=0;ide_status(0x28);ide_packet(b,n,limit,true);break;}
  case 0x42:{if(!cdin){ide_error(2,0x3a);break;}
   n=p[7]<<8|p[8];size_t z=0;
   if(p[3]==1){z=(p[2]&0x40)?16:4;b[4]=1;b[5]=0x14;b[6]=1;b[7]=1;at(b+8,cdlba);at(b+12,msf?cdlba-150:cdlba);}
   else if(p[3]==2||p[3]==3){z=24;b[4]=2;}
   b[3]=z-4;if(n>z)n=z;sense[0]=sense[1]=0;ide_status(0x28);ide_packet(b,n,limit,true);break;}
  case 0x45:case 0x47:case 0x48:cdplay=true;ok();break;
  case 0x1a:case 0x5a:ide_error(5,0x20);break;
  case 0x15:case 0x55:{
   n=p[0]==0x15?p[4]:p[7]<<8|p[8];if(n>limit)n=limit;if(n>512)n=512;
   ide_regs(0,0,0,n&255,n>>8,0xa0);ide_status(0x34);
   if(!ide_wait(8,100)){idelate++;ide_error(2,4);break;}
   sel(0);spi(0xb0);for(int i=0;i<5;i++)spi(0);for(size_t i=0;i<n;i++)spi(0xff);rel();ok();break;}
  case 0x28:case 0xa8:{if(!cdin){ide_error(2,0x3a);break;}
   uint32_t lba=p[2]<<24|p[3]<<16|p[4]<<8|p[5];unsigned len=p[0]==0x28?p[7]<<8|p[8]:p[6]<<24|p[7]<<16|p[8]<<8|p[9];
   if((uint64_t)lba+len>last){fprintf(fcd,"%.3f read past the end\n",ms());ackerr++;ide_error(5,0x21);break;}
   sense[0]=sense[1]=0;ide_status(0x28);
   while(len--){cdlba=lba;ide_packet(&cd[(size_t)lba*cdsize+cdskip],2048,limit,!len);lba++;}
   break;}
  default:ide_error(5,0x3a);
 }}
// Audio of the disc as the firmware sends it: a sector when the device has
// room. The disc is two tones, 500 Hz on the left, 1193182/1193 Hz on the right.
static void cd_audio(){static uint64_t n=0;sel(0);spi(0xc0);for(int i=0;i<6;i++)spi(0);unsigned q=spi(0);rel();if(!(q&1))return;
 sel(0);spi(0xd0);for(int i=0;i<5;i++)spi(0);
 for(int i=0;i<588;i++,n++){int s[2];for(int k=0;k<2;k++)s[k]=(int)lrint(16000*sin(6.283185307179586*TONES[k]*n/44100));spi(s[0]&255);spi(s[0]>>8&255);spi(s[1]&255);spi(s[1]>>8&255);}
 rel();cdsectors++;}
static void cd_insert(){uint64_t z=cd.size();cmd(0,{0x55,3});sel(2);spi(0x1d);for(int i=0;i<16;i++)spi(i<8?z>>(8*i)&255:0);rel();cmd(2,{0x1c,1});cdin=true;fprintf(flog,"%.3f disc put in, %llu bytes\n",ms(),(unsigned long long)z);}
static void removed(const char*what){sel(2);spi(0x1d);for(int i=0;i<16;i++)spi(0);rel();cmd(2,{0x1c,1});fprintf(flog,"%.3f %s taken out\n",ms(),what);}
static unsigned pix(int l,int i,int v){return (i*37+l*91+(i>>3)+v*53)&255;}
static void line(int l,int v){sel(1);spi(0x20|l);for(int i=0;i<256;i++)spi(pix(l,i,v));rel();}
static void menu_open(){sel(1);spi(0x38);for(int i=0;i<2048;i++)spi(0);rel();cmd(1,{0x43});for(int l=0;l<8;l++)line(l,0);}
static void take(const char*n,char k){char f[40];snprintf(f,sizeof f,"av_%s_%c.bin",n,k);pins=fopen(f,"wb");us(36000);fclose(pins);pins=0;}
static void picture(const char*n){us(20000);take(n,'a');sel(1);spi(0x38);for(int i=0;i<2048;i++)spi(0);rel();cmd(1,{0x43});us(1000);take(n,'b');cmd(1,{0x40});us(500);
 printf("AV picture %s sel25 %d\n",n,t->sel25);fflush(stdout);}
static void sound(unsigned n){us(8000);for(double&x:tone)x=0;toned=0;listen=true;us(40000);listen=false;double m=toned;
 printf("AV sound %02x mean %.5f",n,tone[4]/m);for(int i=0;i<2;i++)printf(" %.5f",2*sqrt(tone[2*i]*tone[2*i]+tone[2*i+1]*tone[2*i+1])/m);
 printf(" right %.5f",tone[9]/m);for(int i=0;i<2;i++)printf(" %.5f",2*sqrt(tone[5+2*i]*tone[5+2*i]+tone[6+2*i]*tone[6+2*i])/m);printf("\n");fflush(stdout);}
static bool rd(const char*n,Bytes&b){FILE*f=fopen(n,"rb");if(!f)return false;fseek(f,0,SEEK_END);b.resize(ftell(f));fseek(f,0,SEEK_SET);bool ok=fread(b.data(),1,b.size(),f)==b.size();fclose(f);return ok;}
static void wrf(const char*n,const Bytes&b){FILE*f=fopen(n,"wb");fwrite(b.data(),1,b.size(),f);fclose(f);}
static void shot(const char*n){capture=true;vsyncs=0;std::fill(frame.begin(),frame.end(),0);while(vsyncs<2)us(100);capture=false;FILE*f=fopen(n,"wb");fprintf(f,"P6 1100 600 255\n");fwrite(frame.data(),1,frame.size(),f);fclose(f);}
static bool on_screen(const std::string&w){std::string s;for(unsigned a=0;a<2000;a++){char ch=t->sidi_full_tb->mem[0x800000+4*a]&255;s+=ch;}return s.find(w)!=std::string::npos;}
static void screen(FILE*o){for(int r=0;r<25;r++){std::string s;for(int x=0;x<80;x++){unsigned a=r*80+x;char ch=t->sidi_full_tb->mem[0x800000+4*a]&255;s+=ch>=32&&ch<127?ch:' ';}while(s.size()&&s.back()==' ')s.pop_back();if(s.size())fprintf(o,"|%s\n",s.c_str());}fflush(o);}
int main(int c,char**v){

#ifdef _WIN32
 _fmode=_O_BINARY;
#endif
 std::map<std::string,std::string>A;for(int i=1;i<c;i++){char*e=strchr(v[i],'=');if(e)A[std::string(v[i],e)]=e+1;}
 auto num=[&](const char*k,double d){return A.count(k)?atof(A[k].c_str()):d;};
 t=new Vfull;fio=fopen("io.txt","w");fdma=fopen("dma.txt","w");flog=fopen("log.txt","w");fcd=fopen("cd.txt","w");
 if(A.count("cd")&&!rd(A["cd"].c_str(),cd)){printf("no cd\n");return 2;}
 const char*un[4]={"fd","hd","nv","x3"};for(int i=0;i<4;i++)if(A.count(un[i])&&!rd(A[un[i]].c_str(),img[i])){printf("no %s\n",un[i]);return 2;}
 if(!rd(A["rom"].c_str(),rom))return 2;
 H=(int)num("half",4);slow=true;
 if(A.count("load")){VerilatedRestore o;o.open(A["load"].c_str());o.read(&S,sizeof S);o.read(&status,sizeof status);o>>*t;o.close();fprintf(flog,"%.3f restored\n",ms());
  S.nextkey=S.nextmouse=0;}
 else{
  t->sck=1;t->ss2=t->ss3=t->conf=1;t->locked=0;adv(200);t->locked=1;us(300);
  // Start-up in the firmware's order.
  cmd(2,{0x01,0});
  sel(2);unsigned id=spi(0xff);rel();fprintf(flog,"core type %02x\n",id);if(id!=0xa4)ackerr++;
  cmd(2,{0x21,0});sel(2);spi(0x25);for(int i=0;i<8;i++)spi(0);rel();
  sel(2);spi(0x19);for(int i=0;i<33;i++)spi(0x55);rel();
  sel(2);spi(0x24);unsigned e=spi(0);rel();if(e==0xaa)ackerr++;
  sel(2);spi(0x14);for(;;){unsigned x=spi(0);if(!x||x==255||conf.size()>700)break;conf+=(char)x;}rel();fprintf(flog,"config: %s\n",conf.c_str());
  sel(2);spi(0x80);if(spi(0)==0x80)for(int i=0;i<4;i++)features=features<<8|spi(0);rel();fprintf(flog,"features %08x\n",features);
  set_status(1,~0ull);set_status((uint64_t)num("status",0),~1ull);
  load_rom(rom,0);adv((long)num("late",0));fprintf(flog,"%.3f BIOS sent, run %d\n",ms(),t->run);if(t->run)ackerr++;
  for(int i=0;i<4;i++)if(img[i].size())mount(i);
  if(features&0xff0)cmd(0,{0xfa,(features&0x300)==0x200?4u:0u});
  set_status(0,1);for(int i=0;i<10&&!t->run;i++){poll();us(100);}
  fprintf(flog,"%.3f released, run %d init %d\n",ms(),t->run,t->initialized);if(!t->run)ackerr++;
  S.nextkey=S.nextmouse=0;
 }
 double end=num("end",1000),keys=num("keys",1e9),keyend=num("keyend",1e9),mice=num("mouse",1e9),save=num("save",1e9),osd=num("osd",1e9),rep=ms();time_t t0=time(0);
 double kper=num("kper",20),mper=num("mper",17);double f1=num("f1",1e9);static const unsigned char set2[]={0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d};
 double wait=num("wait",120);double shots=num("shot",1e9),swap=num("swap",1e9),menu=num("menu",1e9),button=num("button",1e9),loadbios=num("loadbios",1e9);bool held=false;
 if(S.nextkey<keys)S.nextkey=keys;if(S.nextmouse<mice)S.nextmouse=mice;bool f1b=false;
 bool av=num("av",0)!=0;double cdtone=num("cdtone",1e9),cdat=num("cdat",0),cdout=num("cdout",1e9),hdout=num("hdout",1e9),hdin=num("hdin",1e9);if(num("cdraw",0)){cdsize=2352;cdskip=16;}
 while(ms()<end&&!(num("stop",0)&&failn)){
  while(poll());if(S.poll%50==0)idle();
  if(features&0xff0)ide(ide_poll());
  if(cdplay){cd_audio();if(ms()>=cdtone){cdtone=1e9;sound(0xcd);printf("CD sectors %d\n",cdsectors);}}
  if(cd.size()&&!cdin&&ms()>=cdat){cdat=1e9;if(!(features&0x200))ackerr++;cd_insert();}
  if(cdin&&ms()>=cdout){cdout=1e9;cdin=false;removed("disc");}
  if(ms()>=hdout||ms()>=hdin){bool in=ms()>=hdin;(in?hdin:hdout)=1e9;if(in){cmd(0,{0x55,1});mount(1);}else removed("fixed disk");
   us(20);bool r=t->run;us(100);fprintf(flog,"%.3f fixed disk changed, run %d then %d\n",ms(),r,t->run);if(r||!t->run)ackerr++;}
  if(av&&steps.size()){unsigned w=steps[0];steps.erase(steps.begin());fprintf(flog,"%.3f step %04x\n",ms(),w);
   if(w==0xf0ff){cmd(2,{0x01,0x02});us(20);picture("own");break;}
   if(w>>8==0xf1){char n[8];snprintf(n,sizeof n,"%02x",w&255);picture(n);}
   if(w>>8==0xf2)sound(w&255);
   cmd(2,{0x05,0x1c});us(5000);cmd(2,{0x05,0xf0,0x1c});}
  if(ms()>=S.nextkey&&ms()<keyend){unsigned k=set2[(S.key/2)%16];if(S.key&1)cmd(2,{0x05,0xf0,k});else cmd(2,{0x05,k});fprintf(flog,"%.3f key %d %02x\n",ms(),S.key,k);S.key++;S.nextkey+=kper;}
  if(ms()>=S.nextmouse&&ms()<keyend){int i=S.mouse++;int dx=(i%7)-3,dy=5-(i%11);unsigned b=i%5==0;cmd(2,{0x04,8u|b|(dx<0?16u:0)|(dy<0?32u:0),(unsigned)dx&255,(unsigned)dy&255});
   cmd(2,{0x70,8u|b|(dx<0?16u:0)|(dy<0?32u:0),(unsigned)dx&255,(unsigned)dy&255,0});fprintf(flog,"%.3f mouse %d %d %d %u\n",ms(),i,dx,dy,b);S.nextmouse+=mper;}
  if(ms()>=f1){cmd(2,{0x05,f1b?0xf0u:0x05u});if(f1b)cmd(2,{0x05,0x05});f1=f1b?1e9:f1+60;f1b=true;}
  if(ms()>=shots){shots=1e9;shot("screen.ppm");}
  if(ms()>=osd){osd=1e9;shot("osd0.ppm");
   menu_open();us(100);shot("osd1.ppm");cmd(1,{0x40});us(100);shot("osd2.ppm");}
  if(ms()>=swap){swap=1e9;if(S.wr[0]){wrf("fd.out",img[0]);S.wr[0]=0;}if(!rd(A["fd2"].c_str(),img[0]))return 2;fprintf(flog,"%.3f swap\n",ms());menu_open();while(poll());cmd(0,{0x55,0});mount(0);cmd(1,{0x40});}
  if(ms()>=menu){menu=1e9;shot("menu0.ppm");menu_open();us(100);shot("menu1.ppm");
   // Down the menu and through the options: WP FD, WP HD, RAM four times.
   uint64_t v=status;int row=1;for(int k=0;k<6;k++){line(row%8,1);line((row+1)%8,1);row++;while(poll());
    if(k<2)v^=2<<k;else v=(v&~0x18ull)|((((v>>3)+1)&3)<<3);set_status(v,~0ull);us(1000);if(t->run!=1)ackerr++;}
   set_status((uint64_t)num("status2",v),~0ull);us(100);shot("menu2.ppm");
   if(num("reload",0)){load_rom(rom,0);fprintf(flog,"%.3f BIOS loaded again, run %d\n",ms(),t->run);}
   if(num("treset",0)){uint64_t q=status;set_status(q^1,1);bool r=t->run;set_status(q,1);us(5);fprintf(flog,"%.3f Reset PC, run %d then %d\n",ms(),r,t->run);if(r||!t->run)ackerr++;}
   cmd(1,{0x40});us(100);shot("menu3.ppm");fprintf(flog,"%.3f menu closed, status %02x\n",ms(),(unsigned)status);
   S.nextkey=std::max(S.nextkey,ms());S.nextmouse=std::max(S.nextmouse,ms());}
  if(ms()>=loadbios){loadbios=1e9;fprintf(flog,"%.3f Load BIOS\n",ms());load_rom(rom,0);us(20);fprintf(flog,"%.3f BIOS loaded again, run %d\n",ms(),t->run);if(!t->run)ackerr++;}
  if(ms()>=button){if(!held){held=true;cmd(2,{0x01,0x02});us(20);fprintf(flog,"%.3f reset button, run %d\n",ms(),t->run);if(t->run)ackerr++;button=ms()+100;}
   else{button=1e9;if(t->run)ackerr++;cmd(2,{0x01,0x00});us(20);fprintf(flog,"%.3f button released, run %d\n",ms(),t->run);if(!t->run)ackerr++;}}

  if(ms()>=save){save=1e9;VerilatedSave o;o.open(A["snap"].c_str());o.write(&S,sizeof S);o.write(&status,sizeof status);o<<*t;o.close();fprintf(flog,"%.3f saved\n",ms());}
  us(wait);
  if(ms()>=rep&&A.count("until")&&end>ms()+200&&on_screen(A["until"])){end=ms()+200;fprintf(flog,"%.3f text found\n",ms());}
  if(ms()>=rep){rep=ms()+100;printf("%.0f ms pc %06x run %d fail %d polls %d rd %llu/%llu/%llu wr %llu/%llu/%llu %lds\n",ms(),t->pc,t->run,t->failed|t->cpu_failed<<1,S.poll,S.rd[0],S.rd[1],S.rd[2],S.wr[0],S.wr[1],S.wr[2],(long)(time(0)-t0));fflush(stdout);fflush(fio);fflush(fdma);fflush(flog);}
 }
 {unsigned bad=0;for(size_t i=0;i<rom.size()&&i<131072;i++){unsigned m=t->sidi_full_tb->mem[0xff0000+(i>>1)]>>(8*(i&1))&255;if(m!=rom[i]&&bad++<4)printf("BIOS %05zx %02x want %02x\n",i,m,rom[i]);}printf("BIOS bytes different %u\n",bad);}
 screen(stdout);printf("host errors %d\n",ackerr);if(features&0xff0)printf("IDE commands %d, blocks %d, packets not written in time %d\n",idecmds,ideblocks,idelate);fclose(fcd);
 {Bytes m(0x400000);for(size_t i=0;i<m.size();i++)m[i]=t->sidi_full_tb->mem[i>>1]>>(8*(i&1));wrf("ram.bin",m);}
 for(int i=0;i<3;i++)if(img[i].size()&&S.wr[i])wrf((std::string(un[i])+".out").c_str(),img[i]);
 fclose(fio);fclose(fdma);fclose(flog);if(fdac)fclose(fdac);t->final();return 0;}
