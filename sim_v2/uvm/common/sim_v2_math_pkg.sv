`timescale 1ns/1ps
`include "sim_v2_profile.svh"
// Independent integer oracle: no DSP packing or RTL helper is imported.
package sim_v2_math_pkg;
  typedef struct packed {
    logic signed [7:0] q;
    bit saturated;
  } v2_quant_t;

  function automatic v2_quant_t v2_quantize(
    input longint signed accumulator,
    input longint signed bias,
    input int exponent,
    input int out_bits
  );
    longint signed x, magnitude, divisor, quotient, remainder, rounded;
    longint signed lower, upper;
    v2_quant_t result;
    x = accumulator + bias;
    if (exponent < -31 || exponent > 31 || (out_bits!=4 && out_bits!=8))
      $fatal(1, "reference model: illegal quantizer configuration");
    if (exponent >= 0) rounded = x * (64'sd1 << exponent);
    else begin
      // Use absolute-value quotient/remainder, independently of RTL floor/guard/sticky.
      magnitude = x < 0 ? -x : x;
      divisor = 64'sd1 << (-exponent);
      quotient = magnitude / divisor;
      remainder = magnitude % divisor;
      if ((2*remainder > divisor) ||
          ((2*remainder == divisor) && (quotient % 2 != 0))) quotient++;
      rounded = x < 0 ? -quotient : quotient;
    end
    lower = -(64'sd1 << (out_bits-1));
    upper = (64'sd1 << (out_bits-1))-1;
    result.saturated = rounded < lower || rounded > upper;
    if (rounded < lower) rounded = lower;
    if (rounded > upper) rounded = upper;
    result.q = rounded[7:0];
    return result;
  endfunction

  function automatic int v2_signed(input int unsigned raw, input int width);
    int unsigned masked;
    masked = raw & ((1 << width)-1);
    return (masked & (1 << (width-1))) ? int'(masked)-(1 << width) : int'(masked);
  endfunction

  function automatic int unsigned v2_region_bytes(input int region);
    int n;
    case (region)
      0: n = 6*`V2_SEG_MAX*`V2_P*16*2/8;
      1: n = `V2_SEG_MAX*`V2_P*16/8;
      2: n = `V2_K_MAX*`V2_C;
      3: n = 8*`V2_C;
      default: n = 0;
    endcase
    return ((n+15)/16)*16;
  endfunction
endpackage
