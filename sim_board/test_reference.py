import binascii
import unittest
from host.board_v1.protocol import Frame
from host.board_v1.reference import dense_gemm, softmax_base2, rne_ratio, pack_operands
from host.board_v1.isa import Instruction, gemm_command

class ReferenceTests(unittest.TestCase):
    def test_crc_standard(self):
        self.assertEqual(binascii.crc_hqx(b"123456789",65535),0x29b1)
    def test_roundtrip(self):
        f=Frame(2,65234,0x12340,bytes(range(16)),auxiliary=0xf0ff)
        self.assertEqual(Frame.decode(f.encode(),response=False),f)
        bad=bytearray(f.encode());bad[14]^=1
        with self.assertRaises(ValueError): Frame.decode(bytes(bad),response=False)
    def test_walkthrough(self):
        self.assertEqual(dense_gemm([[0,-1,5,-8],[0,3,-2,4]],[[9,-2],[2,-3],[-4,1],[1,-2]],[2,-1],[-2,-1]),[[-7,12],[5,-10]])
    def test_ties(self):
        self.assertEqual([rne_ratio(x,2) for x in [1,3,5,-1,-3,-5]],[0,2,2,0,-2,-2])
    def test_softmax(self):
        self.assertEqual(softmax_base2([-128]),[4095])
        self.assertEqual(softmax_base2([-128,-128]),[2048,2048])
        self.assertEqual(softmax_base2([-128,127]),[0,4095])
        self.assertEqual(softmax_base2([127]*512),[8]*512)
    def test_packing_raw(self):
        images=pack_operands([[-1]],[[1]],[0],[0],p=2,c=16,act_bits=4)
        self.assertEqual(images[0].data[0]&3,3)
        self.assertEqual(images[1].data[0]&3,3)
        self.assertEqual(images[2].data[0]&1,1)
        self.assertTrue(all(len(x.data)%16==0 for x in images))
    def test_isa(self):
        self.assertEqual(len(Instruction.gemm(gemm_command(1,1,1),0x100).encode()),64)
        with self.assertRaises(ValueError): gemm_command(0,1,1)

if __name__=='__main__': unittest.main()
