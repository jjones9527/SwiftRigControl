#include <stdio.h>
#include <string.h>
#include "network_proto.h"
static void hex(const char *name, const uint8_t *b, int n){ printf("%s=", name); for(int i=0;i<n;i++) printf("%02x", b[i]); printf("\n"); }
int main(void){
  uint8_t b[512]; int n;
  uint8_t out[16];
  const char *pw[] = {"", "a", "user", "Password123", "~~~~~~~~~~~~~~~~", "Zz!@#$%^&*()_+-=", "0123456789abcdef", " "};
  for (int i=0;i<8;i++){ icom_network_passcode_encode(out, pw[i]); char nm[32]; snprintf(nm,32,"passcode%d",i); hex(nm,out,16);}  
  n = icom_network_packet_build_control(b,sizeof b,ICOM_NETWORK_CTL_PROBE,0,0x12345678,0); hex("probe",b,n);
  n = icom_network_packet_build_control(b,sizeof b,ICOM_NETWORK_CTL_READY,1,0x12345678,0xA1A2A3A4); hex("ready",b,n);
  n = icom_network_packet_build_control(b,sizeof b,ICOM_NETWORK_CTL_IDLE,0x1234,0x12345678,0xA1A2A3A4); hex("idle",b,n);
  n = icom_network_packet_build_ping(b,sizeof b,0x00,0x01020304,0x0042,0x12345678,0xA1A2A3A4); hex("ping",b,n);
  n = icom_network_packet_build_ping(b,sizeof b,0x01,0xdeadbeef,0xffff,1,2); hex("pingreply",b,n);
  n = icom_network_packet_build_openclose(b,sizeof b,0x04,0x0001,0x0002,0x12345678,0xA1A2A3A4); hex("open",b,n);
  n = icom_network_packet_build_openclose(b,sizeof b,0x00,0xfffe,0x0003,0x12345678,0xA1A2A3A4); hex("close",b,n);
  uint16_t one[]={0x0102}; n = icom_network_packet_build_retransmit(b,sizeof b,one,1,0x12345678,0xA1A2A3A4); hex("retx1",b,n);
  uint16_t many[]={0x0102,0xfffe,0x0000}; n = icom_network_packet_build_retransmit(b,sizeof b,many,3,0x12345678,0xA1A2A3A4); hex("retx3",b,n);
  uint8_t civ[]={0xfe,0xfe,0xa2,0xe0,0x03,0xfd}; n = icom_network_packet_build_civ(b,sizeof b,civ,sizeof civ,0xc1,0x0007,0x0009,0x12345678,0xA1A2A3A4); hex("civ",b,n);
  n = icom_network_packet_build_login(b,sizeof b,"user","Password123","SwiftRigControl",0x30,0x1234,0,0x0005,0x12345678,0xA1A2A3A4); hex("login",b,n);
  n = icom_network_packet_build_login(b,sizeof b,"u","p","c",0x31,0x1234,0xCAFEBABE,0x0006,1,2); hex("login2",b,n);
  uint8_t auth[16]; for(int i=0;i<16;i++) auth[i]=0xA0+i;
  n = icom_network_packet_build_token(b,sizeof b,ICOM_NETWORK_TOKEN_CREATE,0x31,0x1234,0xCAFEBABE,NULL,0x0006,0x12345678,0xA1A2A3A4); hex("tokencreate",b,n);
  n = icom_network_packet_build_token(b,sizeof b,ICOM_NETWORK_TOKEN_RENEW,0x40,0x1234,0xCAFEBABE,auth,0x0010,0x12345678,0xA1A2A3A4); hex("tokenrenew",b,n);
  n = icom_network_packet_build_token(b,sizeof b,ICOM_NETWORK_TOKEN_REMOVE,0x41,0x1234,0xCAFEBABE,NULL,0x0011,0x12345678,0xA1A2A3A4); hex("tokenremove",b,n);
  struct icom_network_connection_info_request r; memset(&r,0,sizeof r);
  r.inner_sequence=0x32; r.token_request=0x1234; r.token=0xCAFEBABE; r.identity=auth; r.name="IC-9700"; r.username="user";
  r.rx_enable=1; r.tx_enable=1; r.rx_codec=0x04; r.tx_codec=0x04; r.rx_rate=48000; r.tx_rate=48000; r.civ_port=54321; r.audio_port=54322; r.txbuffer_ms=150; r.convert_audio=1;
  n = icom_network_packet_build_connection_info(b,sizeof b,&r,0x0007,0x12345678,0xA1A2A3A4); hex("conninfo",b,n);
  uint8_t aud[4]={1,2,3,4}; n = icom_network_packet_build_audio(b,sizeof b,aud,4,0x8010,0x0003,0x0004,0x12345678,0xA1A2A3A4); hex("audio",b,n);
  return 0; }
