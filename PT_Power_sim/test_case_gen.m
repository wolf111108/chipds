quantized_bit = 12;

A = randn(8, 768);
A = A*2;
A = floor(A);
A(A>(2^12-1)) = 2^12-1;
A(A<-2^12) = -2^12;

S = std(A, 0, 2);
A = int16(A);
formatSpec = '%d ';
fopen('/home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/alg/src/Art_test/std2.txt','w');


for n=1:8
    fid = fopen('/home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/alg/src/Art_test/std2.txt','a'); 
    fprintf(fid, 'Vector print: \n');
    for c=1:768
        a = A(n, c);
        fprintf(fid,formatSpec, a);
    end
    fprintf(fid, '\n');
    fclose(fid); 
end






% bit-level sparsify
% Empty_TS_ratio_l1 = 0.9339;
% Empty_TS_ratio_l2 = 0.8388;
% Empty_TS_ratio_l3 = 0.7975;
% Empty_TS_ratio_l4 = 0.4835;
% Empty_TS_ratio_l5 = 0.0661;
% Empty_TS_ratio_l6 = 0.0041;
% 
% Empty_TS_num_l1 = ceil(768/16*Empty_TS_ratio_l1);
% Empty_TS_num_l2 = ceil(768/16*Empty_TS_ratio_l2);
% Empty_TS_num_l3 = ceil(768/16*Empty_TS_ratio_l3);
% Empty_TS_num_l4 = ceil(768/16*Empty_TS_ratio_l4);
% Empty_TS_num_l5 = ceil(768/16*Empty_TS_ratio_l5);
% Empty_TS_num_l6 = ceil(768/16*Empty_TS_ratio_l6);
% 
% c_idx_l1 = randperm(48, Empty_TS_num_l1);
% c_idx_l2 = randperm(48, Empty_TS_num_l2);
% c_idx_l3 = randperm(48, Empty_TS_num_l3);
% c_idx_l4 = randperm(48, Empty_TS_num_l4);
% c_idx_l5 = randperm(48, Empty_TS_num_l5);
% c_idx_l6 = randperm(48, Empty_TS_num_l6);
% 
% 
% digit_sparsity_l6_to_set = 0.9892;
% digit_sparsity_l5_to_set = 0.9754;
% digit_sparsity_l4_to_set = 0.9307;
% digit_sparsity_l3_to_set = 0.8764;
% digit_sparsity_l2_to_set = 0.7603;
% digit_sparsity_l1_to_set = 0.2542;


