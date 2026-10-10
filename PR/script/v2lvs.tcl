# generate files for global timing debug
module load mentor/calibre/2018.2_52.40
v2lvs -v ./post_result/FOCUS_post.v -s0 CVSS -s1 CVDD -l ../rtl/ts1n28hpcuhdhvtb512x64m4sb_170b_ff0p99v0c.v -l ../rtl/ts1n28hpcuhdhvtb512x128m4sb_170b_ff0p99v0c.v -l ../rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v -lsp /home/zhyzhao/Desktop/lib/tcbn28hpcbwp12t30p140_100a_lpe.spi -o ./post_result/FOCUS_Feb4.spi
