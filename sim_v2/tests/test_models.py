"""Meaningful contract checks for all M00--M11 reference models.

These are model tests, not claims that skeleton RTL is functional. Directed
cases are tied to independent spec JSON or arithmetic oracles; state tests
exercise violations and backpressure, not just construction/accessors.
"""
import json
from dataclasses import replace
from fractions import Fraction
from pathlib import Path
import random
import unittest

from sim_v2.models import (Profile, Command, QParam, ProtocolError, signed,
    pot_quantize, dense_gemm, sparse_gemm, planned_tiles, zero_mask, addr_compact,
    OperandStore, PrepareBank, Frontend, SparseIssue, OperandJoin, MacArray,
    IssuePack, MacPack, Descriptor, TileMeta, ResultReader, QuantInput,
    QuantOutput, QuantizerPipeline, JobController, ReferenceModel)


ROOT = Path(__file__).resolve().parents[2]
SMALL = Profile(2, 16)


def tile(bg=0, seq=0, bank=0, k_mask=15, final=False):
    return TileMeta(7, seq, bank, bg, 0, 0, 3, k_mask, final)


def lane_tile(value=0):
    return tuple(tuple(value for _ in range(16)) for _ in range(2))


def issue_pack(k=0, seq=0, g=0, bg=(1, 2), signs=(0, 1)):
    return IssuePack(tile(bg=g, seq=seq), k, tuple(bg), tuple(signs))


class NumericModelsTests(unittest.TestCase):
    def test_M11_spec_quantizer_vectors(self):
        cases = json.loads((ROOT / 'docs/spec_v2/quantizer_vectors.json').read_text())['cases']
        for case in cases:
            with self.subTest(case=case['id']):
                actual = pot_quantize(case['acc'], case['bias'], case['scale_exp'], 4 if case['out_int4'] else 8)
                self.assertEqual(actual, (int(case['expected_z']), case['expected_q'], case['expected_saturated']))

    def test_M11_all_exponents_against_fraction(self):
        rng = random.Random(20261024)
        corners = [-2**31, -2**31 + 1, -259, -19, -5, -1, 0, 1, 3, 15, 255, 2**31 - 1]
        for exponent in range(-31, 32):
            for width in (4, 8):
                pairs = [(a, b) for a in corners for b in corners]
                pairs += [(rng.randrange(-2**31, 2**31), rng.randrange(-2**31, 2**31)) for _ in range(20)]
                for acc, bias in pairs:
                    ratio = Fraction(1 << exponent) if exponent >= 0 else Fraction(1, 1 << -exponent)
                    expected_z = round(Fraction(acc + bias) * ratio)
                    lo, hi = -(1 << (width - 1)), (1 << (width - 1)) - 1
                    self.assertEqual(pot_quantize(acc, bias, exponent, width),
                                     (expected_z, min(hi, max(lo, expected_z)), int(expected_z < lo or expected_z > hi)))

    def test_M11_illegal_numeric_configuration_rejected(self):
        for args in [(2**31, 0, 0, 8), (0, -2**31 - 1, 0, 8), (0, 0, 32, 8),
                     (0, 0, -32, 8), (0, 0, 0, 6)]:
            with self.assertRaises(ProtocolError):
                pot_quantize(*args)

    def test_M00_independent_dense_and_sparse_all_modes(self):
        rng = random.Random(42)
        for ab in (4, 6, 8, 10, 12):
            for wb in (4, 8):
                for k in (1, 15, 16, 17, 35):
                    activation = [[rng.randrange(-2**(ab-1), 2**(ab-1)) if rng.randrange(3) else 0
                                   for _ in range(k)] for _ in range(2)]
                    weights = [[rng.randrange(256) for _ in range(3)] for _ in range(k)]
                    dense = dense_gemm(activation, weights, wb)
                    on, issued, skipped, _ = sparse_gemm(activation, weights, ab, wb, True)
                    off, full, zero, _ = sparse_gemm(activation, weights, ab, wb, False)
                    self.assertEqual(on, dense)
                    self.assertEqual(off, dense)
                    self.assertEqual(issued + skipped, k * (ab // 2))
                    self.assertEqual(full, k * (ab // 2))
                    self.assertEqual(zero, 0)

    def test_M00_spec_walkthrough_trace_not_only_final_answer(self):
        vector = json.loads((ROOT / 'docs/spec_v2/walkthrough_vectors.json').read_text())
        acc, issued, skipped, trace = sparse_gemm(vector['A'], vector['W'], vector['act_bits'], vector['weight_bits'])
        self.assertEqual(acc, vector['expected_acc'])
        self.assertEqual(dense_gemm(vector['A'], vector['W']), vector['expected_acc'])
        self.assertEqual((issued, skipped), (vector['issued_packs'], vector['skipped_packs']))
        self.assertEqual(trace, vector['trace'])

    def test_M05_all_activation_values_reconstruct(self):
        # Exhaust the legal raw encoding domains and both signs. This exposes
        # double normalization and missed negative LSB compensation directly.
        for bits in (4, 6, 8, 10, 12):
            # Batch sixteen K lanes so all legal scalar values exercise M05.
            for start in range(-2**(bits-1), 2**(bits-1), 16):
                values = list(range(start, start+16))
                rebuilt = [0] * 16
                for g in range(bits // 2):
                    raw = [tuple((value >> (2*g)) & 3 for value in values), (0,) * 16]
                    signs = [tuple(int(value < 0) for value in values), (0,) * 16]
                    result = zero_mask(raw, signs, 1, 0xffff, g)
                    for k in range(16):
                        magnitude = result.bg[0][k] + int(result.sign[0][k] and g == 0)
                        rebuilt[k] += (-magnitude if result.sign[0][k] else magnitude) * (1 << (2*g))
                self.assertEqual(rebuilt, values)

    def test_M05_low_group_negative_zero_and_padding_sign(self):
        raw = [list(r) for r in lane_tile(3)]
        signs = lane_tile(1)
        high = zero_mask(raw, signs, 1, 1, 1)
        low = zero_mask(raw, signs, 1, 1, 0)
        self.assertEqual((high.keep, low.keep), (0, 1))
        self.assertEqual((low.bg[0][0], low.sign[0][0]), (0, 1))
        self.assertEqual(low.sign[1], (0,) * 16)
        self.assertEqual(low.bg[1], (0,) * 16)
        self.assertEqual(low.sign[0][1:], (0,) * 15)
        bypass = zero_mask(lane_tile(), lane_tile(), 1, 0x8001, 1, False)
        self.assertEqual((bypass.keep, bypass.edn), (0x8001, 2))

    def test_M06_exhaustive_all_keep_masks(self):
        for keep in range(1 << 16):
            addresses = addr_compact(keep)
            count = keep.bit_count()
            expected = tuple(k for k in range(16) if keep & (1 << k))
            self.assertEqual(addresses[:count], expected)
            self.assertEqual(addresses[count:], (0,) * (16-count))
        with self.assertRaises(ProtocolError):
            addr_compact(3, (0,) * 16)


class ImageModelsTests(unittest.TestCase):
    def test_command_physical_roundtrip_and_error_priority(self):
        command = Command(job_id=65535, m_base=0xfffffff8, n_base=0xffffff00,
                          m_count=8, n_count=256, k_count=768, act_bits=12, weight_bits=4)
        self.assertEqual(Command.unpack(command.pack()), command)
        self.assertEqual(command.validate(), 0)
        self.assertEqual(replace(command, version=2, m_count=0, act_bits=3).validate(), 1)
        self.assertEqual(replace(command, m_count=0, act_bits=3).validate(), 2)
        self.assertEqual(replace(command, act_bits=3).validate(), 3)
        self.assertEqual(replace(command, n_base=0xffffffff).validate(), 2)
        self.assertEqual(Command().validate(qparams=[QParam(0, 32)]), 4)
        self.assertEqual(Command().validate(qparams=[QParam(0, 0, 1)]), 4)
        self.assertEqual(QParam.unpack(QParam(-2**31, -64, 2**25-1).pack()), QParam(-2**31, -64, 2**25-1))

    def test_M02_byte_strobes_noop_out_of_bounds_and_response_ownership(self):
        store = OperandStore(SMALL)
        original = int.from_bytes(bytes(range(16)), 'little')
        self.assertEqual(store.load(2, 0, original), (2, 0, 0))
        with self.assertRaises(ProtocolError):
            store.load(2, 1, 0)
        self.assertEqual(store.accept_load_response(), (2, 0, 0))
        store.load(2, 0, (1 << 128) - 1, 0x8001)
        store.accept_load_response()
        expected = bytes([255] + list(range(1, 15)) + [255])
        self.assertEqual(store.read_bytes(2, 0, 16), expected)
        store.load(2, 0, 0, 0)
        store.accept_load_response()
        self.assertEqual(store.read_bytes(2, 0, 16), expected)
        self.assertEqual(store.load(2, len(store.memory[2]) // 16, 0), (2, len(store.memory[2]) // 16, 1))
        store.accept_load_response()
        self.assertEqual(store.read_bytes(2, 0, 16), expected)

    def test_M02_fixed_stride_adjacent_small_sign_tiles(self):
        store = OperandStore(SMALL)
        # P=2 sign tile occupies 4 bytes. Four segments share one load word.
        store.load(1, 0, 0x112233445566778899aabbccddeeff00)
        store.accept_load_response()
        store.load(1, 0, 0x12345678 << 32, 0x00f0)
        store.accept_load_response()
        self.assertEqual(store.read_bytes(1, 0, 4), bytes.fromhex('00ffeedd'))
        self.assertEqual(store.read_bytes(1, 4, 4), bytes.fromhex('78563412'))
        self.assertEqual(store.read_bytes(1, 8, 8), bytes.fromhex('8877665544332211'))

    def test_M02_uninitialized_read_and_reset_retained_ram(self):
        store = OperandStore(SMALL)
        with self.assertRaises(ProtocolError):
            store.read_qparam(0)
        store.load(3, 0, 12, 1)
        store.accept_load_response()
        with self.assertRaises(ProtocolError):
            store.read_qparam(0)
        before = bytes(store.memory[3])
        store.reset()
        self.assertEqual(bytes(store.memory[3]), before)
        self.assertTrue(store.load_idle)
        with self.assertRaises(ProtocolError):
            store.read_bytes(3, 0, 1)

    def test_M02_independent_read_response_credits_and_latency(self):
        store = OperandStore(SMALL)
        store.load_image([[1, -1]], [[1], [2]], [QParam()], 4)
        metas = list(planned_tiles(Command(m_count=1, k_count=2, act_bits=4), SMALL))
        for meta in metas:
            store.request_activation(meta)
        self.assertFalse(store.act_port.ready)
        with self.assertRaises(ProtocolError):
            store.request_activation(metas[0])
        self.assertIsNone(store.act_port.step())
        self.assertIsNone(store.act_port.step(False))
        self.assertEqual(store.act_port.reserved, 2)
        self.assertTrue(store.weight_port.ready)
        self.assertEqual(store.act_port.step()[0], metas[0])
        self.assertEqual(store.act_port.step()[0], metas[1])
        self.assertTrue(store.act_port.ready)

    def test_M00_loaded_system_spec_vector_and_allzero(self):
        vector = json.loads((ROOT / 'docs/spec_v2/walkthrough_vectors.json').read_text())
        model = ReferenceModel(SMALL)
        params = [QParam(b, e) for b, e in zip(vector['bias'], vector['scale_exp'])]
        model.store.load_image(vector['A'], vector['W'], params, 4)
        cmd = Command(job_id=7, m_count=2, n_count=2, k_count=4, act_bits=4, m_base=100, n_base=200)
        result = model.run(cmd)
        self.assertEqual(result['accumulators'], vector['expected_acc'])
        self.assertEqual([o.q for o in result['outputs']], sum(vector['expected_output'], []))
        self.assertEqual((result['issued_packs'], result['skipped_packs'], result['output_count']), (5, 3, 4))
        self.assertEqual(result['outputs'][0].meta & 65535, 7)
        self.assertEqual((result['outputs'][0].meta >> 16) & 0xffffffff, 100)
        self.assertEqual((result['outputs'][-1].meta >> 48) & 0xffffffff, 201)
        model.store.load_image([[0] * 17, [0] * 17], [[127]] * 17, [QParam(5, -1)], 12)
        result = model.run(Command(m_count=2, n_count=1, k_count=17, act_bits=12))
        self.assertEqual([out.q for out in result['outputs']], [2, 2])
        self.assertEqual((result['issued_packs'], result['skipped_packs']), (0, 102))

    def test_M00_bad_command_reads_no_operands_and_bad_qparam_reads_no_AW(self):
        model = ReferenceModel(SMALL)
        rejected = model.run(Command(version=2))
        self.assertEqual(rejected['code'], 1)
        self.assertEqual((rejected['retired_packs'], rejected['output_count'], rejected['accumulators'], rejected['trace']),
                         (0, 0, [], []))
        # First invalid active channel must stop CHECK before uninitialized c1.
        model.store.load(3, 0, QParam(0, 32).pack(), 0x00ff)
        model.store.accept_load_response()
        self.assertEqual(model.run(Command(n_count=2))['code'], 4)

    def test_M00_sign_consistency_violation_detected(self):
        model = ReferenceModel(SMALL)
        model.store.load_image([[-1]], [[1]], [QParam()], 4)
        model.store.load(1, 0, 0, 1)
        model.store.accept_load_response()
        with self.assertRaises(ProtocolError):
            model.run(Command(act_bits=4))


class SchedulingModelsTests(unittest.TestCase):
    def test_M03_plan_order_masks_and_maximum_tile_count(self):
        plan = list(planned_tiles(Command(m_count=3, k_count=17, act_bits=6)))
        self.assertEqual([(m.bg_index, m.seg_id) for m in plan], [(2,0),(2,1),(1,0),(1,1),(0,0),(0,1)])
        self.assertEqual([m.tile_seq for m in plan], list(range(6)))
        self.assertEqual([m.k_mask for m in plan], [65535, 1] * 3)
        self.assertTrue(all(m.token_mask == 7 for m in plan))
        self.assertEqual([m.final_tile for m in plan], [False] * 5 + [True])
        self.assertEqual(len(list(planned_tiles(Command(k_count=768, act_bits=12)))), 288)

    def test_M04_bank_pipeline_tag_lookup_and_release_ownership(self):
        bank = PrepareBank(0)
        meta = tile(k_mask=1)
        bank.reserve(meta, True)
        with self.assertRaises(ProtocolError):
            bank.reserve(meta, True)
        with self.assertRaises(ProtocolError):
            bank.receive(replace(meta, tile_seq=1), lane_tile(1), lane_tile())
        bank.receive(meta, lane_tile(1), lane_tile())
        self.assertEqual(bank.state, 'DETECT')
        bank.step()
        self.assertEqual(bank.state, 'COMPACT')
        bank.step()
        self.assertEqual(bank.state, 'READY')
        with self.assertRaises(ProtocolError):
            bank.release(0)
        desc = bank.accept_descriptor()
        self.assertEqual((desc.edn, desc.addresses[0]), (1, 0))
        self.assertEqual(bank.lookup(0), ((1, 1), (0, 0)))
        with self.assertRaises(ProtocolError):
            bank.lookup(1)
        with self.assertRaises(ProtocolError):
            bank.release(1)
        bank.release(0)
        self.assertEqual(bank.state, 'FREE')

    def test_M03_two_bank_candidate_stability_and_ordered_descriptors(self):
        front = Frontend(Command(job_id=7, m_count=2, k_count=17, act_bits=4), SMALL)
        first = front.request()
        self.assertIs(front.request(), first)
        front.accept_request()
        second = front.accept_request()
        self.assertNotEqual(first.bank_id, second.bank_id)
        self.assertIsNone(front.request())
        # Defensive model stress: second preparation finishes before first.
        front.receive(second, lane_tile(1), lane_tile())
        front.step(); front.step()
        self.assertIsNone(front.descriptor())
        front.receive(first, lane_tile(1), lane_tile())
        front.step(); front.step()
        self.assertEqual(front.accept_descriptor().meta.tile_seq, 0)
        self.assertEqual(front.accept_descriptor().meta.tile_seq, 1)
        front.release(first.bank_id, 0)
        candidate = front.request()
        front.release(second.bank_id, 1)
        self.assertEqual(front.request(), candidate)
        self.assertEqual(candidate.bank_id, first.bank_id)
        self.assertFalse(front.idle)

    def test_M07_issue_hold_address_zero_and_empty_descriptor_close_once(self):
        issue = SparseIssue()
        meta = tile(k_mask=0x8001)
        desc = Descriptor(meta, 0x8001, 2, addr_compact(0x8001))
        issue.accept_descriptor(desc)
        lookup = lambda k: ((k & 3, 0), (0, 0))
        self.assertEqual(issue.peek(lookup), issue.peek(lookup))
        self.assertIsNone(issue.peek(lookup, False))
        self.assertEqual(issue.accept_issue(lookup).k_local, 0)
        self.assertEqual(issue.accept_issue(lookup).k_local, 15)
        release, closed = issue.close()
        self.assertEqual(release, (0, 0))
        self.assertEqual(closed, (0, 2, 2, False))
        with self.assertRaises(ProtocolError):
            issue.close()
        issue.accept_descriptor(Descriptor(replace(meta, tile_seq=1, final_tile=True), 0, 0, (0,) * 16))
        self.assertIsNone(issue.peek(lookup))
        self.assertEqual(issue.close()[1], (1, 0, 2, True))

    def test_M08_join_credit_ooo_responses_inorder_output_and_reuse(self):
        join = OperandJoin(Command(job_id=7, m_count=2, n_count=3, k_count=4, act_bits=4), SMALL)
        self.assertIsNone(join.accept_issue(issue_pack(), False))
        self.assertTrue(join.empty)
        requests = [join.accept_issue(issue_pack(k=k)) for k in range(4)]
        self.assertEqual([r.req_id for r in requests], [0, 1, 2, 3])
        self.assertIsNone(join.request(issue_pack()))
        for r in reversed(requests[1:]):
            join.accept_weight(r, [r.k_abs + 1] * 16)
        self.assertIsNone(join.peek())
        with self.assertRaises(ProtocolError):
            join.accept_weight(requests[3], [4] * 16)
        with self.assertRaises(ProtocolError):
            join.accept_weight(replace(requests[0], tile_seq=99), [0] * 16)
        join.accept_weight(requests[0], [1] * 16)
        for k in range(4):
            packet = join.accept_mac()
            self.assertEqual(packet.issue.k_abs, k)
            self.assertEqual(packet.weights[:3], (k+1,) * 3)
            self.assertEqual(packet.weights[3:], (0,) * 13)
        self.assertTrue(join.empty)
        self.assertEqual(join.accept_issue(issue_pack(seq=1)).req_id, 0)
        join.reset()
        self.assertTrue(join.empty)
        with self.assertRaises(ProtocolError):
            join.accept_weight(requests[0], [1] * 16)

    def test_M09_exact_E1_E4_retirement_bubbles_and_padding(self):
        command = Command(job_id=7, m_count=1, n_count=1, k_count=4, act_bits=4, weight_bits=4)
        array = MacArray(command, SMALL)
        # High nibble is intentionally nonzero: 0xF2 is signed4 +2.
        a = MacPack(issue_pack(k=0, bg=(3, 3), signs=(1, 1)), (0xf2,) * 16)
        b = MacPack(issue_pack(k=1, bg=(2, 3), signs=(0, 1)), (0xff,) * 16)
        self.assertIsNone(array.step(a))  # E1
        self.assertIsNone(array.step(b))  # E2
        self.assertIsNone(array.step())   # E3 bubble
        self.assertEqual(array.step(), a) # E4 commits -(3+1)*2
        self.assertEqual(array.acc[0][0], -8)
        self.assertEqual(array.step(), b) # E5 commits 2*(-1)
        self.assertEqual(array.acc[0][0], -10)
        self.assertTrue(array.pipe_empty)
        self.assertEqual(array.acc[1], [0]*16)
        self.assertEqual(array.acc[0][1:], [0]*15)
        with self.assertRaises(ProtocolError):
            array.step(a)
        array.step(reset=True)
        self.assertEqual(array.acc, [[0]*16, [0]*16])
        self.assertTrue(array.pipe_empty)

    def test_M10_reader_advances_on_qin_only_and_full_2048_elements(self):
        command = Command(job_id=65535, m_count=8, n_count=256, k_count=1, m_base=12, n_base=34)
        acc = [[t*256+c for c in range(256)] for t in range(8)]
        params = [QParam(c, -3) for c in range(256)]
        reader = ResultReader(command, acc, params)
        self.assertIsNone(reader.peek(False))
        self.assertEqual(reader.peek(), reader.peek())
        outputs = [reader.accept() for _ in range(2048)]
        self.assertTrue(reader.empty)
        self.assertEqual([o.acc for o in outputs], list(range(2048)))
        self.assertEqual([o.bias for o in outputs], list(range(256)) * 8)
        self.assertEqual((outputs[0].meta >> 80) & 3, 1)
        self.assertEqual((outputs[-1].meta >> 80) & 3, 2)
        self.assertEqual((outputs[-1].meta >> 16) & 0xffffffff, 19)
        self.assertEqual((outputs[-1].meta >> 48) & 0xffffffff, 289)
        self.assertIsNone(reader.peek())


class PipelineAndControllerTests(unittest.TestCase):
    def test_M00_composed_modules_match_dense_with_bubbles(self):
        # This composes the actual module reference APIs. It is intentionally
        # an event-level harness, not a cycle-count golden for unfinished RTL.
        rng = random.Random(93)
        for skip, allzero in ((1, False), (0, False), (1, True)):
            command = Command(job_id=7, m_count=2, n_count=3, k_count=17,
                              act_bits=8, weight_bits=4, out_bits=4, skip_enable=skip)
            activation = [[0 if allzero else rng.randint(-128, 127) for _ in range(17)] for _ in range(2)]
            weights = [[rng.randrange(256) for _ in range(3)] for _ in range(17)]
            params = [QParam(5, -3), QParam(-19, -4), QParam(3, -8)]
            store = OperandStore(SMALL)
            store.load_image(activation, weights, params, 8, 4)
            front, issuer = Frontend(command, SMALL), SparseIssue()
            join, array = OperandJoin(command, SMALL), MacArray(command, SMALL)
            quantizer = QuantizerPipeline()
            controller = self.controller_in_run(command)
            reader, consumed, cycle = None, [], 0
            while controller.state != 'STATUS':
                cycle += 1
                self.assertLess(cycle, 5000)
                front.step()
                packet = join.accept_mac() if join.peek() is not None and rng.randrange(4) else None
                retired = array.step(packet)
                response = store.weight_port.step(rng.randrange(3) != 0)
                if response is not None:
                    join.accept_weight(*response)
                response = store.act_port.step(rng.randrange(3) != 0)
                if response is not None:
                    meta, (raw, signs) = response
                    front.receive(meta, raw, signs)
                closed = None
                if issuer.state == 'CLOSE':
                    release, closed = issuer.close()
                    front.release(*release)
                issued = False
                if controller.state == 'RUN' and closed is None:
                    if issuer.state == 'WAIT_DESC' and front.descriptor() is not None:
                        issuer.accept_descriptor(front.accept_descriptor())
                    if issuer.state == 'ISSUE':
                        lookup = front.banks[issuer.desc.meta.bank_id].lookup
                        candidate = issuer.peek(lookup)
                        request = join.accept_issue(candidate, store.weight_port.ready and rng.randrange(3) != 0)
                        if request is not None:
                            self.assertEqual(issuer.accept_issue(lookup), candidate)
                            store.request_weight(request)
                            issued = True
                    if front.request() is not None and store.act_port.ready and rng.randrange(3) != 0:
                        store.request_activation(front.accept_request())
                output_fire = output_last = stalled = False
                if controller.state == 'EMIT':
                    if reader is None:
                        reader = ResultReader(command, array.acc, params)
                    ready = rng.randrange(4) == 0
                    stalled = quantizer.output is not None and not ready
                    accepted, output = quantizer.step(reader.peek(), ready)
                    if accepted:
                        reader.accept()
                    if output is not None:
                        consumed.append(output)
                        output_fire, output_last = True, bool((output.meta >> 81) & 1)
                controller.step(issue_fire=issued, mac_retire=retired is not None, tile_issued=closed,
                                join_empty=join.empty, pipe_empty=array.pipe_empty, frontend_idle=front.idle,
                                out_fire=output_fire, out_last=output_last, out_stall=stalled)
            expected = dense_gemm(activation, weights, 4)
            self.assertEqual([row[:3] for row in array.acc], expected)
            expected_outputs = [pot_quantize(expected[t][c], params[c].bias, params[c].exponent, 4)[1:]
                                for t in range(2) for c in range(3)]
            self.assertEqual([(o.q, o.saturated) for o in consumed], expected_outputs)
            self.assertEqual(controller.status['output_count'], 6)
            self.assertEqual(controller.status['issued_packs'], controller.status['retired_packs'])
            self.assertEqual(controller.status['issued_packs'] + controller.status['skipped_packs'], 4*17)
            self.assertTrue(reader.empty and quantizer.empty and front.idle and join.empty and array.pipe_empty)

    def test_M11_three_slots_hold_and_resume_without_loss(self):
        pipeline = QuantizerPipeline()
        values = [QuantInput(v, 0, -1, 8, v) for v in (1,3,5,7)]
        self.assertEqual(pipeline.step(values[0]), (True, None))
        self.assertEqual(pipeline.step(values[1]), (True, None))
        self.assertEqual(pipeline.step(values[2], False), (True, None))
        held = pipeline.stages[:]
        self.assertEqual(pipeline.step(values[3], False), (False, None))
        self.assertEqual(pipeline.stages, held)
        fired, first = pipeline.step(values[3], True)
        self.assertTrue(fired)
        self.assertEqual(first, QuantOutput(0, 0, 1))
        rest = [pipeline.step()[1] for _ in range(3)]
        self.assertEqual([o.q for o in rest], [2,2,4])
        self.assertEqual([o.meta for o in rest], [3,5,7])
        self.assertTrue(pipeline.empty)

    def test_M11_random_backpressure_metadata_and_reset_at_every_occupancy(self):
        rng = random.Random(7)
        pipeline = QuantizerPipeline()
        items = [QuantInput(rng.randint(-10000,10000), rng.randint(-100,100), rng.randint(-10,10),
                            rng.choice((4,8)), rng.getrandbits(82)) for _ in range(400)]
        sent, received, cycles = 0, [], 0
        while sent < len(items) or not pipeline.empty:
            cycles += 1
            self.assertLess(cycles, 10000)
            ready = rng.randrange(4) == 0
            item = items[sent] if sent < len(items) else None
            before = pipeline.output
            fire, output = pipeline.step(item, ready)
            if before is not None and not ready:
                self.assertEqual(pipeline.output, before)
            sent += int(fire)
            if output is not None:
                received.append(output)
        expected = [QuantOutput(*pot_quantize(i.acc,i.bias,i.exponent,i.qbits)[1:], i.meta) for i in items]
        self.assertEqual(received, expected)
        for occupancy in (1,2,3):
            for i in range(occupancy):
                pipeline.step(items[i], False)
            self.assertEqual(pipeline.step(items[0], True, reset=True), (False, None))
            self.assertTrue(pipeline.empty)
            self.assertIsNone(pipeline.step()[1])

    def controller_in_run(self, command=None):
        command = command or Command(job_id=7, act_bits=4)
        controller = JobController(SMALL)
        controller.accept_command(command, [QParam()] * command.n_count)
        for _ in range(command.n_count):
            controller.step()
        self.assertEqual(controller.state, 'START')
        controller.step()
        self.assertEqual(controller.state, 'RUN')
        return controller

    def test_M01_arbitration_error_no_start_and_context_frozen(self):
        controller = JobController(SMALL)
        self.assertFalse(controller.command_ready(load_valid=True))
        self.assertFalse(controller.command_ready(load_idle=False))
        with self.assertRaises(ProtocolError):
            controller.accept_command(Command(), [QParam()], load_valid=True)
        command = Command(job_id=7, version=2, m_count=0, act_bits=3)
        controller.accept_command(command, [])
        controller.step()
        self.assertEqual(controller.state, 'STATUS')
        self.assertEqual(controller.status['code'], 1)
        saved = dict(controller.status)
        for _ in range(20):
            controller.step()
            self.assertEqual(controller.context, command)
            self.assertEqual(controller.status, saved)
            self.assertFalse(controller.command_ready())
        self.assertEqual(controller.step(status_ready=True), saved)
        self.assertTrue(controller.command_ready())

    def test_M01_pending_simultaneous_issue_retire_and_all_drain_guards(self):
        controller = self.controller_in_run()
        controller.step(issue_fire=True)
        controller.step(tile_issued=(0,1,1,False))
        controller.step(issue_fire=True, mac_retire=True)
        self.assertEqual((controller.issued,controller.retired,controller.pending),(2,1,1))
        controller.step(tile_issued=(1,1,1,True), join_empty=True, pipe_empty=True, frontend_idle=True)
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(join_empty=True, pipe_empty=True, frontend_idle=True)
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(mac_retire=True, join_empty=False, pipe_empty=True, frontend_idle=True)
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(join_empty=True, pipe_empty=False, frontend_idle=True)
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(join_empty=True, pipe_empty=True, frontend_idle=False)
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(join_empty=True, pipe_empty=True, frontend_idle=True)
        self.assertEqual(controller.state, 'EMIT')
        for _ in range(9):
            controller.step(out_stall=True, out_last=True)
        self.assertEqual(controller.state, 'EMIT')
        controller.step(out_fire=True, out_last=True)
        self.assertEqual(controller.status['output_count'], 1)
        self.assertEqual(controller.status['output_stall_cycles'], 9)
        self.assertEqual(controller.status['issued_packs'], controller.status['retired_packs'])
        self.assertEqual(controller.status['busy_cycles'], controller.busy_cycles)

    def test_M01_zero_work_still_outputs_bias_and_last_handshake(self):
        controller = self.controller_in_run(Command(job_id=7, act_bits=4, n_count=2))
        controller.step(tile_issued=(0,0,1,False))
        controller.step(tile_issued=(1,0,1,True))
        self.assertEqual(controller.state, 'DRAIN')
        controller.step(join_empty=True, pipe_empty=True, frontend_idle=True)
        self.assertEqual(controller.state, 'EMIT')
        controller.step(out_fire=True)
        controller.step(out_last=True, out_stall=True)
        self.assertEqual(controller.state, 'EMIT')
        controller.step(out_fire=True, out_last=True)
        self.assertEqual(controller.status['skipped_packs'], 2)
        self.assertEqual(controller.status['output_count'], 2)
        self.assertEqual(controller.status['issued_packs'], 0)

    def test_M01_reset_aborts_without_status_and_protocol_faults_fail(self):
        controller = self.controller_in_run()
        with self.assertRaises(ProtocolError):
            controller.step(mac_retire=True)
        controller.step(reset=True)
        self.assertEqual(controller.state, 'IDLE')
        self.assertIsNone(controller.status)
        controller = self.controller_in_run()
        for _ in range(7):
            controller.step(issue_fire=True)
        with self.assertRaises(ProtocolError):
            controller.step(issue_fire=True)
        controller.step(reset=True)
        self.assertTrue(controller.command_ready())

    def test_M01_early_final_bad_kvalid_and_events_in_disabled_states(self):
        controller = self.controller_in_run()
        with self.assertRaises(ProtocolError):
            controller.step(tile_issued=(0, 0, 1, True))
        controller = self.controller_in_run()
        with self.assertRaises(ProtocolError):
            controller.step(tile_issued=(0, 0, 2, False))
        controller = self.controller_in_run()
        with self.assertRaises(ProtocolError):
            controller.step(issue_fire=True, mac_retire=True)
        controller = self.controller_in_run()
        with self.assertRaises(ProtocolError):
            controller.step(tile_issued=(0, 1, 1, False))
        for state in ('IDLE', 'CHECK', 'START', 'STATUS'):
            for event in ({'issue_fire': True}, {'mac_retire': True}, {'out_fire': True},
                          {'tile_issued': (0, 0, 1, False)}, {'out_stall': True}):
                controller = JobController(SMALL)
                controller.state = state
                with self.subTest(state=state, event=event), self.assertRaises(ProtocolError):
                    controller.step(**event)


if __name__ == '__main__':
    unittest.main()
