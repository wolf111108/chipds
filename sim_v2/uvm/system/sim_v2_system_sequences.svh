// Software image writer obeys the fixed P/C/SEG_MAX strides, including small profiles.
class v2_image_builder extends uvm_object;
  `uvm_object_utils(v2_image_builder)
  byte unsigned bytes[int unsigned];
  bit [127:0] words[int unsigned];
  bit [15:0] strobes[int unsigned];
  bit [127:0] command;
  function new(string name="v2_image_builder");super.new(name);endfunction
  function void put_byte(input int region,input int address,input byte unsigned value);
    bytes[(region<<24)|address]=value;
  endfunction
  function void put_bits(input int region,input int bit_address,input int width,input int value);
    int address,location;
    byte unsigned old_value;
    for(int b=0;b<width;b++) begin
      address=(bit_address+b)/8;location=(region<<24)|address;
      old_value=bytes.exists(location) ? bytes[location] : 0;
      old_value[(bit_address+b)%8]=(value >> b)&1;
      bytes[location]=old_value;
    end
  endfunction
  function void pack_words();
    int word_key,byte_index;
    words.delete();strobes.delete();
    foreach(bytes[address]) begin
      word_key=(address & 32'hff00_0000)|((address & 32'h00ff_ffff)/16);
      byte_index=address%16;
      if(!words.exists(word_key)) begin words[word_key]='0;strobes[word_key]='0;end
      words[word_key][8*byte_index+:8]=bytes[address];strobes[word_key][byte_index]=1;
    end
  endfunction
  function bit [161:0] load_payload(input int word_key,input bit [15:0] byte_mask=16'hffff);
    bit [161:0] p;
    p='0;p[1:0]=word_key>>24;p[17:2]=word_key & 16'hffff;
    p[145:18]=words[word_key];p[161:146]=strobes[word_key]&byte_mask;return p;
  endfunction
  function void build(input int id,input int m,input int n,input int k,
                      input int ab,input int wb,input int ob,input bit skip,
                      input int pattern=0);
    int a_value,raw,w_value,sign_value,bit_address,bias,exponent;
    bit [63:0] q;
    bytes.delete();words.delete();strobes.delete();
    command='0;command[7:0]=1;command[23:8]=id;command[55:24]=32'd101;command[87:56]=32'd203;
    command[91:88]=m;command[100:92]=n;command[110:101]=k;
    command[114:111]=ab;command[118:115]=wb;command[122:119]=ob;command[123]=skip;
    for(int t=0;t<`V2_P;t++) for(int kk=0;kk<((k+15)/16)*16;kk++) begin
      a_value=int'($urandom_range(0,(1<<ab)-1))-(1<<(ab-1));
      case(pattern)
        0: case(kk%5) 0:a_value=0;1:a_value=-1;2:a_value=(1<<(ab-1))-1;3:a_value=-(1<<(ab-1));default:a_value=2;endcase
        1: if(t<m && kk<k) a_value=0;
        2: if(t<m && kk>=((k-1)/16)*16 && kk<k) a_value=0;
        3: if(t<m && kk<k) a_value=(t==0 && kk==0)?-1:0;
        5: if(t<m && kk<k) a_value=-1;
        default: if($urandom_range(0,3)==0) a_value=0;
      endcase
      // Unused lanes deliberately stay nonzero to expose incomplete mask application.
      if(t>=m || kk>=k) a_value=-1;
      raw=a_value & ((1<<ab)-1);sign_value=(a_value<0);
      for(int g=0;g<ab/2;g++) begin
        bit_address=(g*`V2_SEG_MAX+kk/16)*(`V2_P*16*2)+2*(t*16+kk%16);
        put_bits(0,bit_address,2,(raw>>(2*g))&3);
      end
      bit_address=(kk/16)*(`V2_P*16)+t*16+kk%16;put_bits(1,bit_address,1,sign_value);
    end
    for(int kk=0;kk<k;kk++) for(int c=0;c<`V2_C;c++) begin
      w_value=int'($urandom_range(0,(1<<wb)-1))-(1<<(wb-1));
      if(pattern==5) w_value=(c==0)?3:-4;
      if(c>=n) w_value=-1;
      if(wb==4) raw=(w_value&15)|($urandom_range(0,15)<<4);else raw=w_value&255;
      put_byte(2,kk*`V2_C+c,raw[7:0]);
    end
    for(int c=0;c<`V2_C;c++) begin
      bias=(c%2)?5:-3;exponent=-(ab/2);
      if(pattern==1) begin bias=(c%2)?15:-15;exponent=-1;end
      if(pattern==4) begin
        bias=int'($urandom_range(0,1024))-512;
        case(c%5) 0:exponent=-31;1:exponent=31;2:exponent=0;default:exponent=-int'($urandom_range(1,10));endcase
      end
      if(pattern==5) begin bias=0;exponent=0;end
      q='0;q[31:0]=bias;q[38:32]=exponent;
      for(int b=0;b<8;b++) put_byte(3,8*c+b,q[b*8+:8]);
    end
    pack_words();
  endfunction
endclass

class v2_system_sequence extends uvm_sequence #(v2_host_item);
  `uvm_object_utils(v2_system_sequence)
  string scenario="smoke";
  int unsigned random_jobs=8;
  function new(string name="v2_system_sequence");super.new(name);endfunction
  task send(input v2_operation_e op,input bit [161:0] load='0,input bit [127:0] command='0,input int cycles=1);
    v2_host_item item;
    item=v2_host_item::type_id::create("item");start_item(item);
    item.operation=op;item.load_payload=load;item.cmd_payload=command;item.cycles=cycles;
    finish_item(item);
  endtask
  task program_image(input v2_image_builder image,input bit partial=0);
    bit [161:0] p;
    foreach(image.words[word_key]) begin
      if(partial) begin
        p=image.load_payload(word_key,16'h5555);send(V2_LOAD,p);
        p=image.load_payload(word_key,16'haaaa);send(V2_LOAD,p);
      end else begin p=image.load_payload(word_key);send(V2_LOAD,p);end
    end
  endtask
  task illegal_loads();
    bit [161:0] p;
    for(int region=0;region<4;region++) begin
      p='0;p[1:0]=region;p[17:2]=v2_region_bytes(region)/16;p[145:18]='1;p[161:146]='1;
      send(V2_LOAD,p);
      p[17:2]=0;p[161:146]=0;send(V2_LOAD,p); // Legal no-op, including uninitialized words.
    end
  endtask
  task do_job(input int id,input int m,input int n,input int k,input int ab,input int wb,input int ob,
              input bit skip,input int pattern,input bit partial=0);
    v2_image_builder image;
    image=v2_image_builder::type_id::create("image");image.build(id,m,n,k,ab,wb,ob,skip,pattern);
    program_image(image,partial);send(V2_CMD,'0,image.command);
  endtask
  task negative_commands();
    v2_image_builder image;
    bit [127:0] command;
    image=v2_image_builder::type_id::create("image");image.build(100,1,1,1,8,8,8,1,0);
    program_image(image);
    // Validate error priority by adding a bad mode to a bad-version command.
    command=image.command;command[7:0]=2;command[114:111]=5;send(V2_CMD,'0,command);
    command=image.command;command[127]=1;send(V2_CMD,'0,command);
    command=image.command;command[91:88]=0;send(V2_CMD,'0,command);
    command=image.command;command[110:101]=769;send(V2_CMD,'0,command);
    command=image.command;command[100:92]=`V2_C+1;send(V2_CMD,'0,command);
    command=image.command;command[55:24]=32'hffff_ffff;command[91:88]=2;send(V2_CMD,'0,command);
    command=image.command;command[87:56]=32'hffff_ffff;command[100:92]=2;send(V2_CMD,'0,command);
    command=image.command;command[114:111]=5;send(V2_CMD,'0,command);
    command=image.command;command[118:115]=7;send(V2_CMD,'0,command);
    command=image.command;command[122:119]=6;send(V2_CMD,'0,command);
    image.put_byte(3,4,8'd32);image.pack_words();program_image(image);send(V2_CMD,'0,image.command);
    image.put_byte(3,4,8'h80);image.pack_words();program_image(image);send(V2_CMD,'0,image.command);
    // Restore a valid image and complete a legal job after the errors.
    image.build(101,1,1,1,8,8,8,1,3);
    image.command[55:24]=32'hffff_ffff;image.command[87:56]=32'hffff_ffff;
    program_image(image);send(V2_CMD,'0,image.command);
  endtask
  task body();
    int m,n,k,ab,wb,ob;
    v2_image_builder image;
    send(V2_RESET,'0,'0,3);
    case(scenario)
      "negative": begin illegal_loads();negative_commands();end
      "random": begin
        for(int i=0;i<random_jobs;i++) begin
          m=$urandom_range(1,`V2_P);n=$urandom_range(1,`V2_C);
          case(i%6) 0:k=1;1:k=15;2:k=16;3:k=17;4:k=767;default:k=768;endcase
          ab=4+2*(i%5);wb=(i%2)?4:8;ob=(i%3)?8:4;
          do_job(200+i,m,n,k,ab,wb,ob,i%2,4);
        end
      end
      "reset": begin
        image=v2_image_builder::type_id::create("aborted_image");image.build(300,`V2_P,`V2_C,17,12,8,8,1,0);
        program_image(image);send(V2_CMD_ONLY,'0,image.command);
        send(V2_RESET,'0,'0,2);
        image.build(301,1,3,17,8,8,8,1,0);program_image(image);
        send(V2_CMD_RESET_OUT,'0,image.command);
        image.build(302,1,3,17,8,4,8,1,1);program_image(image);
        send(V2_CMD_RESET_STATUS,'0,image.command);
        do_job(303,1,1,1,4,4,4,1,3);
      end
      "arbitration": begin
        image=v2_image_builder::type_id::create("race_image");image.build(350,1,1,1,8,8,8,1,3);
        program_image(image);
        send(V2_LOAD_CMD_RACE,'0,image.command); // ACT_BG word0 strb=0: image unchanged.
      end
      "modes": begin
        for(int a=4;a<=12;a+=2) for(int w=4;w<=8;w+=4)
          for(int o=4;o<=8;o+=4) for(int sp=0;sp<2;sp++)
            do_job(500+(a-4)*8+w*2+o+sp,`V2_P,`V2_C,17,a,w,o,sp,0);
      end
      "backpressure": begin
        do_job(400,`V2_P,`V2_C,17,12,8,4,1,2,1);
        do_job(401,1,1,1,4,4,8,0,3);
        do_job(402,`V2_P,`V2_C,16,8,4,8,1,1);
      end
      default: begin
        do_job(1,1,1,1,4,4,4,1,3);
        do_job(2,`V2_P>1?2:1,`V2_C>3?3:1,17,8,8,8,1,0);
        do_job(3,1,`V2_C>3?3:1,16,12,4,8,1,1);
        do_job(4,1,1,15,6,8,4,0,3);
      end
    endcase
    send(V2_IDLE,'0,'0,8);
  endtask
endclass
