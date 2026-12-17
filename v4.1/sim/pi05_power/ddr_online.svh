// Count settled intervals only. Accumulate with 100 fs time units, outside DUT.
bit io_active=0, io_valid=0;
longint io_start, io_time, io_pairs_bad, io_intervals;
logic [87:0] io_value, io_t, io_r, io_prior, io_prior_t, io_prior_r;
longint io_counts [0:87][0:16];
task automatic io_update;
    longint t, dt;
    integer i, m;
    bit known;
    begin
        t = longint'($realtime*10.0);
        dt = t-io_time;
        if (io_active && dt>0) begin
            io_intervals++;
            for (i=64;i<72;i++) begin
                if (io_t[i]!==io_t[i+8] || io_r[i]!==io_r[i+8] ||
                    !((io_value[i]===1'bz && io_value[i+8]===1'bz) ||
                      (io_value[i]^io_value[i+8])===1'b1)) io_pairs_bad++;
            end
            for(i=0;i<88;i++) begin
                case(io_value[i])
                    1'b0: io_counts[i][0]+=dt;
                    1'b1: io_counts[i][1]+=dt;
                    1'bx: io_counts[i][2]+=dt;
                    1'bz: io_counts[i][3]+=dt;
                endcase
                case({io_t[i],io_r[i]})
                    2'b11,2'b00: begin
                        m = io_r[i] ? 0 : 1;
                        io_counts[i][4+m]+=dt;
                        known = (io_value[i]===1'b0 || io_value[i]===1'b1);
                        if (known) begin
                            io_counts[i][7+2*m+io_value[i]]+=dt;
                            if (io_valid && io_prior_t[i]==io_t[i] && io_prior_r[i]==io_r[i]
                                && (io_prior[i]^io_value[i])) io_counts[i][11+m]++;
                        end else io_counts[i][15]+=dt;
                    end
                    2'b10: if (io_value[i]===1'bz) io_counts[i][6]+=dt;
                           else io_counts[i][16]+=dt;
                    2'b01: io_counts[i][13]+=dt;
                    default: io_counts[i][14]+=dt;
                endcase
                if (io_valid && (io_t[i]^io_prior_t[i])) io_counts[i][12]++;
            end
            io_prior=io_value; io_prior_t=io_t; io_prior_r=io_r; io_valid=1;
        end
        io_value=io_pad; io_t=io_tristate; io_r=io_rd; io_time=t;
    end
endtask
always @(io_pad or io_tristate or io_rd) if (io_active) io_update();
task automatic io_begin;
    integer i,j;
    begin
        io_active=0; io_valid=0; io_pairs_bad=0; io_intervals=0;
        for (i=0;i<88;i++) for(j=0;j<17;j++) io_counts[i][j]=0;
        io_update(); io_start=io_time; io_active=1;
    end
endtask
task automatic io_flush(input string path);
    integer i,j,f;
    begin
        io_update(); io_active=0;
        f=$fopen(path,"w");
        if (!f) $fatal(1,"cannot open %s",path);
        $fdisplay(f,"%0d %0d %0d",io_time-io_start,io_intervals,io_pairs_bad);
        for(i=0;i<88;i++) begin
            for(j=0;j<17;j++) $fwrite(f,"%0d ",io_counts[i][j]);
            $fdisplay(f,"");
        end
        $fclose(f);
    end
endtask
