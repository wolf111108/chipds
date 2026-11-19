"""Generate reproducible UART traffic and independent byte-exact results."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import random
import struct
from host.board_v1.protocol import Frame, PING, WRITE, READ, IMEM_WRITE, RUN, STATUS
from host.board_v1.isa import Instruction, gemm_command
from host.board_v1.reference import dense_gemm, softmax_base2, pack_operands, pad16

FULL_MASK=(1<<256)-1
class Suite:
    def __init__(self,p:int,c:int,seed:int):
        self.p=p;self.c=c;self.rng=random.Random(seed);self.seed=seed
        self.lines=[];self.seq=0;self.cases=[];self.computations=0
    def emit(self,kind:int,arg:int=0,request:bytes=bytes(32),expected:bytes=bytes(32),mask:int=FULL_MASK):
        self.lines.append(f"{kind} {arg} {int.from_bytes(request,'little'):064x} {int.from_bytes(expected,'little'):064x} {mask:064x}")
    def frame(self,op:int,address:int=0,data:bytes=bytes(16),aux:int=0,code:int=0,result:bytes=bytes(16),bad_crc:bool=False):
        self.seq=(self.seq+1)&65535
        frame=Frame(op,self.seq,address,data,auxiliary=aux)
        raw=bytearray(frame.encode())
        if bad_crc: raw[-1]^=1
        self.emit(0,request=bytes(raw),expected=frame.reply(code,result).encode())
    def ping(self):
        self.frame(PING,result=struct.pack('<4I',0x3155504e,2,self.p|(self.c<<16),512))
    def write(self,address:int,data:bytes):
        for off in range(0,len(data),16):
            chunk=data[off:off+16]
            self.frame(WRITE,address+off,pad16(chunk),(1<<len(chunk))-1)
    def check(self,address:int,expected:bytes):
        if len(expected)%16: raise ValueError('expected data must include sentinel tail')
        for off in range(0,len(expected),16):
            self.frame(READ,address+off,result=expected[off:off+16])
    def program(self,instructions:list[Instruction|bytes],*,reset:bool=False):
        if reset:self.emit(2,5)
        for i,ins in enumerate(instructions):
            raw=ins.encode() if isinstance(ins,Instruction) else ins
            for j in range(4):self.frame(IMEM_WRITE,64*i+16*j,raw[j*16:j*16+16],65535)
    def run(self):self.frame(RUN)
    def poll(self,error:int,retired:int,pc:int):
        self.seq=(self.seq+1)&65535
        frame=Frame(STATUS,self.seq)
        self.emit(1,10000,frame.encode(),frame.reply(data=struct.pack('<4I',6,error,pc,retired)).encode())
    def result(self,address:int,data:bytes,sentinel:int=0x6d):
        self.check(address,data+bytes([sentinel])*((-len(data))%16))
    def gemm(self,name:str,a:list[list[int]],w:list[list[int]],bias:list[int],exp:list[int],ab:int=8,wb:int=4,ob:int=8,chain:bool=False):
        prog=[];cursor=0x1000
        images=pack_operands(a,w,bias,exp,p=self.p,c=self.c,act_bits=ab,weight_bits=wb)
        for image in images:
            self.write(cursor,image.data)
            self.check(cursor,image.data) # UART->DDR input readback is part of every GEMM case.
            prog.append(Instruction.load(image.region,cursor,image.local_address,len(image.data)//16))
            cursor+=len(image.data)
        m,k,n=len(a),len(w),len(w[0])
        expected=[x for row in dense_gemm(a,w,bias,exp,ob) for x in row]
        encoded=bytes(x&255 for x in expected)
        for skip,address in ((True,0x80000),(False,0x82000)):
            self.write(address,bytes([0x6d])*((len(encoded)+15)//16*16))
            cmd=gemm_command(m,n,k,act_bits=ab,weight_bits=wb,out_bits=ob,skip=skip,job=self.computations+1,m_base=17,n_base=33)
            prog.append(Instruction.gemm(cmd,address));self.computations+=1
        if chain:
            soft=struct.pack(f'<{n}H',*softmax_base2(expected[:n]))
            self.write(0x84000,bytes([0x6d])*((len(soft)+15)//16*16))
            prog.append(Instruction.softmax(0x80000,0x84000,n));self.computations+=1
        prog.append(Instruction(0))
        self.program(prog);self.run();self.poll(0,len(prog)-1,(len(prog)-1)*64)
        self.result(0x80000,encoded);self.result(0x82000,encoded)
        if chain:self.result(0x84000,soft)
        self.cases.append({'name':name,'kind':'GEMM','shape':[m,k,n],'act_bits':ab,'weight_bits':wb,'out_bits':ob,'skip_modes':[True,False],'expected':expected})
    def softmax(self,name:str,row:list[int],*,busy_checks:bool=False,in_place:bool=False):
        source=0x88000;target=source if in_place else 0x89000
        result=struct.pack(f'<{len(row)}H',*softmax_base2(row))
        # In-place output image is seeded first, then input replaces its prefix.
        self.write(target,bytes([0x6d])*((len(result)+15)//16*16))
        self.write(source,bytes(x&255 for x in row))
        self.program([Instruction.softmax(source,target,len(row)),Instruction(0)])
        self.run()
        if busy_checks:
            self.frame(WRITE,0x90000,bytes(16),65535,code=4)
            self.frame(IMEM_WRITE,0,bytes(16),65535,code=4)
            self.frame(RUN,code=4)
        self.poll(0,1,64)
        self.result(target,result)
        self.computations+=1
        self.cases.append({'name':name,'kind':'SOFTMAX','length':len(row),'in_place':in_place,'expected':list(struct.unpack(f'<{len(row)}H',result))})


def build_suite(p:int,c:int,seed:int,full:bool=False,physical:bool=False) -> Suite:
    s=Suite(p,c,seed)
    s.ping()
    s.frame(STATUS,result=struct.pack('<4I',4,0,0,0))
    s.emit(4,0)
    s.frame(READ,0,code=5);s.frame(RUN,code=5)
    s.emit(4,1)
    s.frame(0x55,code=2)
    s.frame(WRITE,3,aux=65535,code=3)
    s.frame(READ,0xfffffff0,code=3)
    s.frame(IMEM_WRITE,4096,aux=65535,code=3)
    s.frame(RUN,16,code=3)
    s.frame(WRITE,0x90000,bytes([0xff])*16,65535,code=1,bad_crc=True)
    s.check(0x90000,bytes([0xa5])*16)
    # Every byte strobe, zero strobe, all four AXI 16-byte lanes and 4KiB boundary.
    for address in (0x90000,0x90010,0x90020,0x90030,0xff0,0x1000):
        expected=bytearray([0xa5]*16)
        s.frame(WRITE,address,bytes(16),0)
        for b in range(16):
            data=bytes([b+1])*16
            s.frame(WRITE,address,data,1<<b)
            expected[b]=b+1
        s.check(address,bytes(expected))
    if not physical:
        partial=Frame(PING,20).encode()
        s.emit(6,13,request=partial);s.emit(3,600);s.ping()
        s.emit(6,9,request=partial);s.emit(7);s.ping()
    s.gemm('walkthrough',[[0,-1,5,-8],[0,3,-2,4]],[[7,-2],[2,-3],[-4,1],[1,-2]],[2,-1],[-2,-1],ab=4,chain=True)
    s.softmax('all_equal_512',[127]*512,busy_checks=True)
    if not physical:
        s.softmax('negative_maximum',[-128,-127,-126,-125,-128])
        s.softmax('signed_extremes',[-128,127,-1,0,32,-32,127,126,95,94,93,63,62,61,0,1,2],in_place=True)
    if full:
        for ab in (4,6,8,10,12):
            wb=4
            m=max(1,p-1);n=min(c,17);k=17
            rng=s.rng
            a=[[rng.randrange(-(1<<(ab-1)),1<<(ab-1)) if rng.randrange(4) else 0 for _ in range(k)] for _ in range(m)]
            w=[[rng.randrange(-(1<<(wb-1)),1<<(wb-1)) for _ in range(n)] for _ in range(k)]
            s.gemm(f'random_A{ab}_W{wb}',a,w,[rng.randrange(-100,100) for _ in range(n)],[-(ab+wb-5)]*n,ab,wb,4 if wb==4 else 8)
        s.gemm('zero_skip_all',[[0]*17 for _ in range(p)],[[1]*c for _ in range(17)],list(range(c)),[-1]*c)
        s.gemm('negative_lsb_compensation',[[-1]*17 for _ in range(p)],[[(-1)**cc for cc in range(c)] for _ in range(17)],[0]*c,[-1]*c)
        s.gemm('K768',[[((kk+t)%7)-3 for kk in range(768)] for t in range(p)],[[((kk+cc)%5)-2 for cc in range(min(c,5))] for kk in range(768)],[0]*min(c,5),[-2]*min(c,5))
        s.gemm('exponent_extremes',[[1]],[[-8,7,1,1]],[0,0,2147483647,-2147483648],[31,31,-31,-31])
        for length in (1,2,12,16,255,256,511):
            row=[s.rng.randrange(-128,128) for _ in range(length)]
            s.softmax(f'random_N{length}',row)
    if not physical:
        # Reject uninitialized instructions after reset, then recover.
        s.emit(2,5);s.run();s.poll(2,0,0)
        invalid=bytearray(Instruction(0).encode());invalid[32]=1
        s.program([bytes(invalid)]);s.run();s.poll(1,0,0)
        s.program([Instruction.softmax(0x88000,0x89000,0)]);s.run();s.poll(3,0,0)
        s.program([Instruction.load(2,0xfffffff0,0,0xffffffff)]);s.run();s.poll(3,0,0)
        legacy = bytearray(Instruction.load(2,0,0,1).encode())
        legacy[1]=1
        s.program([bytes(legacy)]);s.run();s.poll(1,0,0)
        # Reject a byte-weight command on the fixed-W4 NPU.
        w8 = (gemm_command(1,1,1) & ~(15 << 115)) | (8 << 115)
        s.program([Instruction.gemm(w8,0x80000)]);s.run();s.poll(3,0,0)
        # Core invalid version is reported without output, after valid LOADs.
        s.program([Instruction.gemm(gemm_command(1,1,1)|2,0x80000)])
        s.run();s.poll(0x101,0,0)
        # No HALT: one legal operation retires, then unwritten instruction traps.
        s.program([Instruction.softmax(0x88000,0x89000,1)],reset=True)
        s.run();s.poll(2,1,64)
        # External memory error propagates through host and NPU paths.
        s.emit(5,1,request=(0x90000).to_bytes(32,'little'))
        s.frame(READ,0x90000,code=6)
        s.program([Instruction.softmax(0x90000,0x89000,1),Instruction(0)])
        s.run();s.poll(4,0,0)
        s.emit(5,0)
        # Reset an active long softmax; no old result/status may reappear.
        s.program([Instruction.softmax(0x88000,0x89000,512),Instruction(0)])
        s.run();s.emit(3,200);s.emit(2,5);s.emit(3,500)
        s.frame(STATUS,result=struct.pack('<4I',4,0,0,0))
        s.program([Instruction(0)]);s.run();s.poll(0,0,0)
    s.ping()
    return s


def generate(destination:Path,p:int=2,c:int=16,seed:int=1,full:bool=False,physical:bool=False):
    destination.mkdir(parents=True,exist_ok=True)
    s=build_suite(p,c,seed,full,physical)
    (destination/'traffic.txt').write_text('\n'.join(s.lines)+'\n')
    meta={'schema':1,'seed':seed,'p':p,'c':c,'suite':'full' if full else 'smoke','physical':physical,
          'script_steps':len(s.lines),'arithmetic_operations':s.computations,'cases':s.cases}
    (destination/'vectors.json').write_text(json.dumps(meta,indent=2)+'\n')
    rng=random.Random(seed)
    numbers=[(0,1),(1,1),(1,0),((1<<48)-1,1),((1<<48)-1,(1<<48)-1),(0,0),(1,(1<<48)-1)]
    numbers += [(rng.randrange(1<<48),rng.randrange(1<<48)) for _ in range(300)]
    (destination/'division.txt').write_text('\n'.join(f'{a:012x} {b:012x} {(a//b if b else (1<<48)-1):012x} {(a%b if b else a):012x} {int(b==0)}' for a,b in numbers)+'\n')
    return meta

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path);parser.add_argument('--p',type=int,default=2)
    parser.add_argument('--c',type=int,default=16);parser.add_argument('--seed',type=int,default=1)
    parser.add_argument('--full',action='store_true');parser.add_argument('--physical',action='store_true')
    a=parser.parse_args();print(json.dumps(generate(a.output,a.p,a.c,a.seed,a.full,a.physical)))
