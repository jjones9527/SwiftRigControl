#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "network_seqbuf.h"
static const char *nm(int r){ static const char *n[]={"NEW","RECOVERED","DUPLICATE","RESYNC"}; return n[r]; }
static struct icom_network_rxtrack rt;
static void obs(int s,int64_t t){ int r=icom_network_rxtrack_observe(&rt,(uint16_t)s,t); printf("obs %d@%lld -> %s (nmissing=%zu)\n",s,(long long)t,nm(r),rt.nmissing); }
static void due(int64_t t,int64_t p){ uint16_t o[300]; size_t n=icom_network_rxtrack_due(&rt,t,p,o,300); printf("due @%lld/%lld ->",(long long)t,(long long)p); for(size_t i=0;i<n;i++) printf(" %u",o[i]); printf(" (nmissing=%zu)\n",rt.nmissing); }
int main(void){
  printf("S1\n"); icom_network_rxtrack_init(&rt); obs(10,0);obs(11,0);obs(12,0);
  printf("S2\n"); icom_network_rxtrack_init(&rt); obs(10,0);obs(13,0);due(0,100);obs(11,5);obs(12,5);obs(12,6);obs(13,7);obs(11,8);
  printf("S3\n"); icom_network_rxtrack_init(&rt); obs(0xfffe,0);obs(1,0);due(0,100);
  printf("S4\n"); icom_network_rxtrack_init(&rt); obs(100,0);obs(200,0);obs(201,0);
  printf("S5\n"); icom_network_rxtrack_init(&rt); obs(1000,0);obs(1001,0);obs(5,0);obs(6,0);obs(7,0);
  printf("S6\n"); icom_network_rxtrack_init(&rt); obs(10,0);obs(12,0);due(0,100);due(50,100);due(100,100);due(200,100);due(300,100);due(400,100);due(500,100);
  printf("S7\n"); icom_network_rxtrack_init(&rt); icom_network_rxtrack_expect(&rt,0); obs(1,0);due(0,100);obs(0,1);
  printf("S8\n"); icom_network_rxtrack_init(&rt); obs(0,0);obs(51,0); icom_network_rxtrack_init(&rt); obs(0,0);obs(50,0);
  printf("S9 stragglers\n"); icom_network_rxtrack_init(&rt); obs(100,0);obs(90,0);obs(91,0);obs(92,0);obs(93,0);obs(94,0);
  printf("S10 late given up\n"); icom_network_rxtrack_init(&rt); obs(10,0);obs(12,0);due(0,100);due(100,100);due(200,100);due(300,100);due(400,100);obs(11,500);obs(11,501);
  printf("S11 seq0 after wrap\n"); icom_network_rxtrack_init(&rt); obs(0xffff,0);obs(0,0);obs(1,0);
  printf("S12 explicit mark\n"); icom_network_rxtrack_init(&rt); obs(10,0);obs(13,0); icom_network_rxtrack_received(&rt,11); due(0,100);
  /* txbuf */
  static struct icom_network_txbuf tb; icom_network_txbuf_init(&tb);
  for(int i=1;i<=5;i++){ uint8_t d[2]={i,i*2}; icom_network_txbuf_add(&tb,i,d,2,i*10); }
  size_t cur=0,len; const uint8_t *p; printf("T1 range 2..4:"); while((p=icom_network_txbuf_next_in_range(&tb,2,4,&cur,&len))) printf(" [%d,%zu]",p[0],len); printf("\n");
  icom_network_txbuf_init(&tb); { uint16_t ss[]={0xfffe,0xffff,0,1,2}; for(int i=0;i<5;i++){ uint8_t d[1]={i}; icom_network_txbuf_add(&tb,ss[i],d,1,0);} }
  cur=0; printf("T2 wrap range fffe..1:"); while((p=icom_network_txbuf_next_in_range(&tb,0xfffe,1,&cur,&len))) printf(" %d",p[0]); printf("\n");
  icom_network_txbuf_init(&tb); for(int i=0;i<300;i++){ uint8_t d[1]={i&0xff}; icom_network_txbuf_add(&tb,i,d,1,0);} 
  cur=0; printf("T3 overwrite range 0..299 first,count:"); int c=0,first=-1; while((p=icom_network_txbuf_next_in_range(&tb,0,299,&cur,&len))){ if(first<0) first=p[0]; c++; } printf(" %d %d\n",first,c);
  icom_network_txbuf_init(&tb); { uint8_t d[1]={9}; icom_network_txbuf_add(&tb,7,d,1,100); icom_network_txbuf_add(&tb,8,d,1,5000); }
  icom_network_txbuf_purge(&tb,10100,10000); cur=0; printf("T4 purge:"); while((p=icom_network_txbuf_next_in_range(&tb,0,100,&cur,&len))) printf(" found"); printf("\n"); 
  icom_network_txbuf_init(&tb); { uint8_t big[1501]={0}; printf("T5 oversize add=%d\n", icom_network_txbuf_add(&tb,1,big,1501,0)); printf("T5 exact add=%d\n", icom_network_txbuf_add(&tb,1,big,1500,0)); }
  return 0;}
