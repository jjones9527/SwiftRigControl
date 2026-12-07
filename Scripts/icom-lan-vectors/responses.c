#include <stdio.h>
#include <string.h>
#include "network_proto.h"
static void hex(const char *name, const uint8_t *b, int n){ printf("%s=", name); for(int i=0;i<n;i++) printf("%02x", b[i]); printf("\n"); }
int main(void){
  uint8_t b[1024];
  /* login response, accepted */
  memset(b,0,0x60); icom_network_put_le32(b,0x60); icom_network_put_be16(b+0x1a,0x1234); icom_network_put_be32(b+0x1c,0xCAFEBABE); icom_network_put_be16(b+0x20,0x0031); icom_network_put_le32(b+0x30,0); memcpy(b+0x40,"FTTH",4);
  hex("loginresp_ok",b,0x60);
  struct icom_network_packet_login_response lr; icom_network_packet_parse_login_response(b,0x60,&lr);
  printf("  tr=%04x tok=%08x auth=%04x err=%08x conn=%s\n",lr.token_request,lr.token,lr.auth_start_id,lr.error,lr.connection);
  /* rejected: bytes ff ff ff fe at 0x30 */
  memset(b,0,0x60); icom_network_put_le32(b,0x60); b[0x30]=0xff;b[0x31]=0xff;b[0x32]=0xff;b[0x33]=0xfe;
  hex("loginresp_bad",b,0x60);
  icom_network_packet_parse_login_response(b,0x60,&lr); printf("  err=%08x\n",lr.error);
  /* status */
  memset(b,0,0x50); icom_network_put_le32(b,0x50); icom_network_put_le32(b+0x30,0); b[0x40]=0; icom_network_put_be16(b+0x42,50002); icom_network_put_be16(b+0x46,50003);
  hex("status_ok",b,0x50);
  struct icom_network_packet_status st; icom_network_packet_parse_status(b,0x50,&st); printf("  err=%08x disc=%d civ=%u audio=%u\n",st.error,st.disconnect,st.civ_port,st.audio_port);
  memset(b,0,0x50); icom_network_put_le32(b,0x50); b[0x30]=0xff;b[0x31]=0xff;b[0x32]=0xff;b[0x33]=0xff; b[0x40]=1;
  hex("status_bad",b,0x50);
  icom_network_packet_parse_status(b,0x50,&st); printf("  err=%08x disc=%d civ=%u audio=%u\n",st.error,st.disconnect,st.civ_port,st.audio_port);
  /* capabilities with 2 radios: MAC mode IC-9700 and GUID mode name */
  int total = 0x42 + 2*0x66; memset(b,0,total); icom_network_put_le32(b,total); icom_network_put_be16(b+0x40,2);
  for(int r=0;r<2;r++){ uint8_t *e=b+0x42+r*0x66;
    if(r==0){ for(int i=0;i<16;i++) e[i]=0x10+i; e[7]=0x10; e[8]=0x80; /* commoncap le16 at 7 = 0x8010 */ for(int i=0;i<6;i++) e[0x0a+i]=0xC0+i; }
    else { for(int i=0;i<16;i++) e[i]=0x70+i; }
    const char *nm = r==0?"IC-9700":"IC-7610"; memcpy(e+0x10,nm,strlen(nm)); const char *au = r==0?"ICOM_VAUDIO":"ICOM_VAUDIO2"; memcpy(e+0x30,au,strlen(au));
    icom_network_put_le16(e+0x50, r==0?0x073f:0x0707); e[0x52]= r==0?0xA2:0x98; icom_network_put_le16(e+0x53,0x8b01); icom_network_put_le16(e+0x55,r==0?0x8b01:0); icom_network_put_be32(e+0x5a, 115200);
  }
  hex("caps2",b,total);
  struct icom_network_packet_capabilities caps; icom_network_packet_parse_capabilities(b,total,&caps);
  printf("  count=%u parsed=%u\n",caps.radio_count,caps.radio_parsed);
  for(int r=0;r<caps.radio_parsed;r++){ struct icom_network_packet_radio_cap *c=&caps.radio[r];
    printf("  r%d name=%s audio=%s mac=%d commoncap=%04x macaddr=%02x%02x%02x%02x%02x%02x conn=%04x civ=%02x rx=%04x tx=%04x baud=%u\n",r,c->name,c->audio,c->use_mac,c->commoncap,c->mac_address[0],c->mac_address[1],c->mac_address[2],c->mac_address[3],c->mac_address[4],c->mac_address[5],c->connection_type,c->civ_addr,c->rx_rate,c->tx_rate,c->baudrate); }
  printf("  sel idx1=%d name ic-7610=%d missing=%d idx5=%d\n", icom_network_select_radio(&caps,1,NULL), icom_network_select_radio(&caps,-1,"ic-7610"), icom_network_select_radio(&caps,-1,"IC-705"), icom_network_select_radio(&caps,5,NULL));
  /* classification */
  uint8_t p[64]; memset(p,0,64);
  #define CL(nm,len,role) printf("class %s=%d\n",nm,icom_network_packet_classify(p,len,role))
  /* each: set length field = len */
  memset(p,0,64); icom_network_put_le32(p,0x10); CL("ctl",0x10,ICOM_NETWORK_ROLE_CONTROL); 
  memset(p,0,64); icom_network_put_le32(p,0x15); icom_network_put_le16(p+4,7); CL("ping",0x15,ICOM_NETWORK_ROLE_CIV);
  memset(p,0,64); icom_network_put_le32(p,0x10); icom_network_put_le16(p+4,1); CL("retx",0x10,ICOM_NETWORK_ROLE_AUDIO);
  memset(p,0,64); icom_network_put_le32(p,0x16); p[0x10]=1; p[0x11]=0xc0; CL("openclose_civ",0x16,ICOM_NETWORK_ROLE_CIV);
  memset(p,0,64); icom_network_put_le32(p,0x1b); p[0x10]=0xc0; icom_network_put_le16(p+0x11,6); CL("civ",0x1b,ICOM_NETWORK_ROLE_CIV);
  memset(p,0,64); icom_network_put_le32(p,0x1b); p[0x10]=0x00; icom_network_put_le16(p+0x11,6); CL("civ_badreply",0x1b,ICOM_NETWORK_ROLE_CIV);
  memset(p,0,64); icom_network_put_le32(p,0x1c); icom_network_put_be16(p+0x16,4); CL("audio",0x1c,ICOM_NETWORK_ROLE_AUDIO);
  memset(p,0,64); icom_network_put_le32(p,0x50); CL("status_ctrl",0x50,ICOM_NETWORK_ROLE_CONTROL);
  memset(p,0,64); icom_network_put_le32(p,0x50); CL("status_civ",0x50,ICOM_NETWORK_ROLE_CIV);
  { uint8_t q[0x42+0x66]; memset(q,0,sizeof q); icom_network_put_le32(q,0x42+0x66); printf("class caps1=%d\n",icom_network_packet_classify(q,sizeof q,ICOM_NETWORK_ROLE_CONTROL)); }
  { uint8_t q[0x42+0x66*2]; memset(q,0,sizeof q); icom_network_put_le32(q,0x42+0x66*2); printf("class caps2=%d\n",icom_network_packet_classify(q,sizeof q,ICOM_NETWORK_ROLE_CONTROL)); }
  { uint8_t q[0x42]; memset(q,0,sizeof q); icom_network_put_le32(q,0x42); printf("class caps0=%d\n",icom_network_packet_classify(q,sizeof q,ICOM_NETWORK_ROLE_CONTROL)); }
  { uint8_t q[0x10]; memset(q,0,sizeof q); icom_network_put_le32(q,0x40); printf("class claimslonger=%d\n",icom_network_packet_classify(q,0x10,ICOM_NETWORK_ROLE_CONTROL)); }
  memset(p,0,64); icom_network_put_le32(p,0x14); CL("watchdog",0x14,ICOM_NETWORK_ROLE_CONTROL);
  memset(p,0,64); icom_network_put_le32(p,0x40); CL("token",0x40,ICOM_NETWORK_ROLE_CONTROL);
  memset(p,0,64); icom_network_put_le32(p,0x60); CL("loginresp",0x60,ICOM_NETWORK_ROLE_CONTROL);
  memset(p,0,64); icom_network_put_le32(p,0x30); CL("unknown",0x30,ICOM_NETWORK_ROLE_CONTROL);
  char buf[64];
  printf("rate 48000 in8b01=%d 44100=%d 24000=%d 8000=%d 50000=%d\n", icom_network_rate_supported(0x8b01,48000), icom_network_rate_supported(0x8b01,44100), icom_network_rate_supported(0x8b01,24000), icom_network_rate_supported(0x8b01,8000), icom_network_rate_supported(0xffff,50000));
  printf("ratelist 8b01=%s 0=%s\n", icom_network_rate_list(0x8b01,buf,64), icom_network_rate_list(0,buf,64));
  uint8_t ip[4]={192,168,1,50}; printf("makeid=%08x\n", icom_network_make_id(ip,54321));
  return 0;}
