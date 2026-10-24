// Image-based oracle is driven only by accepted host writes, not sequence-side A/W.
class v2_system_reference extends uvm_object;
  `uvm_object_utils(v2_system_reference)
  byte unsigned image[int unsigned];
  bit initialized[int unsigned];
  bit [90:0] expected_outputs[$];
  int unsigned expected_code, issued_packs, skipped_packs;
  bit [127:0] job;
  int unsigned m_count, n_count, k_count, act_bits, weight_bits, out_bits;
  int signed a[`V2_P][`V2_K_MAX];
  int signed w[`V2_K_MAX][`V2_C];

  function new(string name="v2_system_reference"); super.new(name); endfunction
  function void invalidate();
    initialized.delete(); expected_outputs.delete();
    issued_packs=0; skipped_packs=0; expected_code=0;
  endfunction
  function int unsigned key(input int unsigned region, input int unsigned address);
    return (region << 24) | address;
  endfunction
  function int unsigned load(input bit [161:0] payload);
    int unsigned region, address, location;
    region=payload[1:0]; address=int'(payload[17:2])*16;
    if(address >= v2_region_bytes(region)) return 1;
    for(int b=0;b<16;b++) if(payload[146+b]) begin
      location=key(region,address+b);
      image[location]=payload[18+b*8+:8]; initialized[location]=1;
    end
    return 0;
  endfunction
  function byte unsigned get_byte(input int unsigned region, input int unsigned address);
    int unsigned location;
    location=key(region,address);
    if(!initialized.exists(location) || !initialized[location])
      `uvm_fatal("UNINITIALIZED",$sformatf("region=%0d byte=%0d read before initialization",region,address))
    return image[location];
  endfunction
  function bit [63:0] qparam(input int unsigned c);
    bit [63:0] p;
    p='0;
    for(int b=0;b<8;b++) p[b*8+:8]=get_byte(3,8*c+b);
    return p;
  endfunction
  function int signed decode_a(input int t, input int k);
    int unsigned raw, bit_address, tile_base;
    bit s;
    raw=0;
    for(int g=0;g<act_bits/2;g++) begin
      tile_base=(g*`V2_SEG_MAX+k/16)*(`V2_P*16*2/8);
      bit_address=2*(t*16+k%16);
      raw |= ((int'(get_byte(0,tile_base+bit_address/8)) >> (bit_address%8)) & 3) << (2*g);
    end
    bit_address=t*16+k%16;
    s=(get_byte(1,(k/16)*(`V2_P*16/8)+bit_address/8) >> (bit_address%8)) & 1;
    if(s != ((raw >> (act_bits-1)) & 1))
      `uvm_fatal("SIGN_IMAGE",$sformatf("A[%0d,%0d] raw sign and ACT_SIGN disagree",t,k))
    return v2_signed(raw,act_bits);
  endfunction

  function int unsigned validate(input bit [127:0] command);
    longint unsigned m_end,n_end;
    bit [63:0] p;
    int e;
    if(command[7:0]!=1 || command[127:124]!=0) return 1;
    m_end={32'd0,command[55:24]}+command[91:88];
    n_end={32'd0,command[87:56]}+command[100:92];
    if(command[91:88]<1 || command[91:88]>`V2_P ||
       command[100:92]<1 || command[100:92]>`V2_C ||
       command[110:101]<1 || command[110:101]>`V2_K_MAX ||
       m_end>64'h1_0000_0000 || n_end>64'h1_0000_0000) return 2;
    if(!(command[114:111] inside {4,6,8,10,12}) ||
       !(command[118:115] inside {4,8}) || !(command[122:119] inside {4,8})) return 3;
    for(int c=0;c<command[100:92];c++) begin
      p=qparam(c); e=v2_signed(int'(p[38:32]),7);
      if(e < -31 || e > 31 || p[63:39]!=0) return 4;
    end
    return 0;
  endfunction

  function void predict(input bit [127:0] command);
    bit [63:0] p;
    bit [90:0] result;
    v2_quant_t q;
    longint signed accumulator,bias;
    int exponent, raw, digit;
    bit keep_k, sign_a;
    job=command; expected_outputs.delete(); issued_packs=0; skipped_packs=0;
    expected_code=validate(command);
    if(expected_code!=0) return;
    m_count=command[91:88]; n_count=command[100:92]; k_count=command[110:101];
    act_bits=command[114:111];weight_bits=command[118:115];out_bits=command[122:119];
    for(int t=0;t<m_count;t++) for(int k=0;k<k_count;k++) a[t][k]=decode_a(t,k);
    for(int k=0;k<k_count;k++) for(int c=0;c<n_count;c++)
      w[k][c]=v2_signed(int'(get_byte(2,k*`V2_C+c)),weight_bits);
    // Dense arithmetic and sparse statistics are deliberately independent loops.
    for(int t=0;t<m_count;t++) for(int c=0;c<n_count;c++) begin
      accumulator=0;
      for(int k=0;k<k_count;k++) accumulator+=longint'(a[t][k])*longint'(w[k][c]);
      if(accumulator < -64'sd2147483648 || accumulator > 64'sd2147483647)
        `uvm_fatal("ACC_RANGE","legal job exceeded signed32 contract")
      p=qparam(c); bias=longint'($signed(p[31:0])); exponent=v2_signed(int'(p[38:32]),7);
      q=v2_quantize(accumulator,bias,exponent,out_bits);
      result='0;result[15:0]=command[23:8];
      result[47:16]=command[55:24]+t;result[79:48]=command[87:56]+c;
      result[80]=(t==0 && c==0);result[81]=(t==m_count-1 && c==n_count-1);
      result[89:82]=q.q;result[90]=q.saturated;
      expected_outputs.push_back(result);
    end
    for(int g=act_bits/2-1;g>=0;g--) for(int k=0;k<k_count;k++) begin
      keep_k=!command[123];
      for(int t=0;t<m_count;t++) begin
        sign_a=(a[t][k]<0); raw=(a[t][k] >> (2*g)) & 3;
        digit=(raw ^ (sign_a ? 3 : 0)) + (sign_a && g==0);
        if(digit!=0) keep_k=1;
      end
      if(keep_k) issued_packs++; else skipped_packs++;
    end
  endfunction
endclass
