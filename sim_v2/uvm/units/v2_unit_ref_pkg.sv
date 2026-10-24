// Independent transaction-level arithmetic models. LSB-first packing follows spec 02.
`timescale 1ns/1ps
package v2_unit_ref_pkg;
  localparam int P=`V2_P, C=`V2_C, T=16, TM=`V2_TILE_META_W;
  typedef bit [TM-1:0] meta_t;
  typedef bit [`V2_DESC_W-1:0] desc_t;
  typedef struct packed { bit saturated; bit signed [7:0] q; } quant_result_t;
  typedef struct packed {
    bit [2*P*T-1:0] bg;
    bit [P*T-1:0] sign;
    bit [15:0] keep;
    bit [79:0] rank;
    bit [4:0] edn;
    bit [63:0] addresses;
  } mask_result_t;

  function automatic quant_result_t quantize(int signed acc, int signed bias,
                                            int signed exp, bit int4);
    longint signed x, z, mag, quotient, remn, divisor, lo, hi;
    quant_result_t ret;
    x=longint'(acc)+longint'(bias);
    if(exp>=0) z=x*(64'sd1<<exp);
    else begin
      // Magnitude division is intentionally independent of the RTL's
      // arithmetic-shift + guard/sticky implementation.
      mag=x<0 ? -x : x; divisor=64'sd1<<(-exp);
      quotient=mag/divisor; remn=mag%divisor;
      if(2*remn>divisor || (2*remn==divisor && (quotient%2)!=0)) quotient++;
      z=x<0 ? -quotient : quotient;
    end
    lo=int4 ? -8 : -128; hi=int4 ? 7 : 127;
    ret.saturated=(z<lo || z>hi);
    if(z<lo) z=lo; if(z>hi) z=hi;
    ret.q=z[7:0]; return ret;
  endfunction

  function automatic mask_result_t zero_mask(bit [2*P*T-1:0] raw,
       bit [P*T-1:0] signs, bit [P-1:0] tokens, bit [15:0] ks,
       int g, bit skip);
    mask_result_t r; int lane,d,count;
    r='0; count=0;
    for(int k=0;k<T;k++) begin
      r.rank[5*k+:5]=count;
      for(int t=0;t<P;t++) begin
        lane=t*T+k;
        if(tokens[t] && ks[k]) begin
          r.bg[2*lane+:2]=raw[2*lane+:2]^(signs[lane]?2'b11:2'b00);
          r.sign[lane]=signs[lane];
          d=int'(r.bg[2*lane+:2])+int'(signs[lane] && g==0);
          if(d!=0) r.keep[k]=1;
        end
      end
      if(!skip) r.keep[k]=ks[k];
      if(r.keep[k]) begin r.addresses[4*count+:4]=k; count++; end
    end
    r.edn=count; return r;
  endfunction

  function automatic bit [63:0] compact_addresses(bit [15:0] keep);
    bit [63:0] r; int n; r='0; n=0;
    for(int k=0;k<16;k++) if(keep[k]) begin r[4*n+:4]=k; n++; end
    return r;
  endfunction

  function automatic bit [127:0] command(int m=2,int n=3,int k=17,
       int act_bits=8,int weight_bits=8,int out_bits=8,bit skip=1,int job=16'h42);
    bit [127:0] r; r='0;
    r[7:0]=1; r[23:8]=job; r[55:24]=32'h1234; r[87:56]=32'h5678;
    r[91:88]=m; r[100:92]=n; r[110:101]=k;
    r[114:111]=act_bits; r[118:115]=weight_bits; r[122:119]=out_bits; r[123]=skip;
    return r;
  endfunction

  function automatic meta_t tile_meta(int seq=0,int bank_id=0,int g=0,
       int seg=0,bit [P-1:0] tokens='1,bit [15:0] ks='1,bit final_tile=0,
       int job=16'h42);
    meta_t r; r='0;
    r[15:0]=job; r[31:16]=seq; r[32]=bank_id; r[35:33]=g;
    r[41:36]=seg; r[51:42]=16*seg; r[52+:P]=tokens;
    r[52+P+:16]=ks; r[TM-1]=final_tile; return r;
  endfunction

  function automatic desc_t descriptor(meta_t meta,mask_result_t r);
    desc_t d; d='0; d[0+:TM]=meta; d[TM+:16]=r.keep;
    d[TM+16+:5]=r.edn; d[TM+21+:64]=r.addresses; return d;
  endfunction

  function automatic bit [81:0] result_meta(bit [127:0] ctx,int t,int c);
    bit [81:0] r; r='0; r[15:0]=ctx[23:8];
    r[47:16]=ctx[55:24]+t; r[79:48]=ctx[87:56]+c;
    r[80]=(t==0 && c==0); r[81]=(t==ctx[91:88]-1 && c==ctx[100:92]-1);
    return r;
  endfunction
endpackage
