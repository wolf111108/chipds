"""UART board client. pyserial is imported only for real hardware use."""
from __future__ import annotations
import argparse
import json
import struct
import time
from pathlib import Path
from .protocol import Frame, PING, WRITE, READ, IMEM_WRITE, RUN, STATUS
from .isa import Instruction, gemm_command
from .reference import pack_operands, dense_gemm, softmax_base2, pad16

class BoardError(RuntimeError):
    pass

class BoardClient:
    def __init__(self, serial, timeout: float = 5.0):
        self.serial=serial
        self.timeout=timeout
        self.sequence=0

    def transact(self, op: int, address: int=0, data: bytes=bytes(16), auxiliary: int=0) -> Frame:
        self.sequence=(self.sequence+1)&65535
        request=Frame(op,self.sequence,address,data,auxiliary=auxiliary)
        raw=request.encode()
        sent=self.serial.write(raw)
        if sent != len(raw):
            raise BoardError(f"partial serial write {sent}/32; reset/reload, do not retry RUN")
        self.serial.flush()
        deadline=time.monotonic()+self.timeout
        received=bytearray()
        while len(received)<32:
            if time.monotonic()>deadline:
                raise TimeoutError(f"UART timeout op={op}, seq={self.sequence}, bytes={len(received)}; no automatic replay")
            received.extend(self.serial.read(32-len(received)))
        response=Frame.decode(bytes(received))
        if (response.sequence,response.op,response.address)!=(request.sequence,op|128,address):
            raise BoardError("stale or mismatched reply identity")
        if response.code:
            raise BoardError(f"board status={response.code}, op={op}, address=0x{address:x}")
        return response

    def capabilities(self) -> dict:
        magic, version, profile, maximum=struct.unpack("<4I",self.transact(PING).data)
        if magic!=0x3155504e or version!=1:
            raise BoardError("board/protocol version mismatch")
        return {"p":profile&65535,"c":profile>>16,"softmax_max":maximum}

    def write(self,address:int,data:bytes) -> None:
        if address%16:
            raise ValueError("write address must be aligned to 16 bytes")
        for off in range(0,len(data),16):
            chunk=data[off:off+16]
            self.transact(WRITE,address+off,pad16(chunk),(1<<len(chunk))-1)

    def read(self,address:int,length:int) -> bytes:
        if address%16 or length<0:
            raise ValueError("read requires aligned address and nonnegative length")
        return b"".join(self.transact(READ,address+off).data for off in range(0,length,16))[:length]

    def program(self,instructions:list[Instruction],address:int=0) -> None:
        if address%64 or address+64*len(instructions)>4096:
            raise ValueError("program does not fit instruction BRAM")
        for off in range(len(instructions)):
            raw=instructions[off].encode()
            for word in range(4):
                self.transact(IMEM_WRITE,address+64*off+16*word,raw[16*word:16*word+16],65535)

    def status(self) -> dict:
        flags,error,pc,retired=struct.unpack("<4I",self.transact(STATUS).data)
        return {"busy":bool(flags&1),"done":bool(flags&2),"calibrated":bool(flags&4),
                "error":error,"pc":pc,"retired":retired}

    def execute(self,address:int=0,timeout:float=60.0) -> dict:
        self.transact(RUN,address)
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            status=self.status()
            if not status["busy"]:
                if not status["done"] or status["error"]:
                    raise BoardError(f"NPU execution failed: {status}")
                return status
            time.sleep(0.01)
        raise TimeoutError("NPU execution deadline exceeded; assert board reset before reloading")


def run_demo(client:BoardClient) -> dict:
    capabilities=client.capabilities()
    status=client.status()
    if status["busy"] or not status["calibrated"]:
        raise BoardError(f"board not ready: {status}")
    a=[[0,-1,5,-8],[0,3,-2,4]]
    w=[[9,-2],[2,-3],[-4,1],[1,-2]]
    bias=[2,-1]; exp=[-2,-1]
    program=[]; cursor=0x1000
    images=pack_operands(a,w,bias,exp,p=capabilities["p"],c=capabilities["c"],act_bits=4)
    for image in images:
        client.write(cursor,image.data)
        if client.read(cursor,len(image.data))!=image.data:
            raise BoardError(f"DDR input readback mismatch at 0x{cursor:x}")
        program.append(Instruction.load(image.region,cursor,image.local_address,len(image.data)//16))
        cursor+=len(image.data)
    result_addr=0x80000; soft_addr=0x81000
    program.extend([Instruction.gemm(gemm_command(2,2,4,act_bits=4),result_addr),
                    Instruction.softmax(result_addr,soft_addr,2),Instruction(0)])
    client.program(program)
    status=client.execute()
    actual=[x if x<128 else x-256 for x in client.read(result_addr,4)]
    expected=[x for row in dense_gemm(a,w,bias,exp) for x in row]
    actual_soft=list(struct.unpack("<2H",client.read(soft_addr,4)))
    expected_soft=softmax_base2(expected[:2])
    if actual!=expected or actual_soft!=expected_soft:
        raise BoardError(f"comparison failed GEMM={actual}/{expected}, softmax={actual_soft}/{expected_soft}")
    return {"capabilities":capabilities,"status":status,"gemm":actual,"gemm_expected":expected,
            "softmax":actual_soft,"softmax_expected":expected_soft,"pass":True}


def main() -> int:
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port",required=True)
    parser.add_argument("--baud",type=int,default=115200)
    parser.add_argument("--status-only",action="store_true")
    parser.add_argument("--report",type=Path,default=Path("board_result.json"))
    args=parser.parse_args()
    try:
        import serial
    except ImportError:
        parser.error("real board access requires: python -m pip install pyserial==3.5")
    with serial.Serial(args.port,args.baud,timeout=0.1,write_timeout=5,rtscts=False,dsrdtr=False) as port:
        client=BoardClient(port)
        result={"capabilities":client.capabilities(),"status":client.status()} if args.status_only else run_demo(client)
    args.report.write_text(json.dumps(result,indent=2)+"\n")
    print(json.dumps(result,indent=2))
    return 0

if __name__=="__main__":
    raise SystemExit(main())
