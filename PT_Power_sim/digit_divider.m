% function digit = digit_divider(mat, idx)
% 
%     
% end

A = randn(8, 768);
A = A*64;
A = floor(A);
A(A>(2^12-1)) = 2^12-1;
A(A<-2^12) = -2^12;

A = int16(A);
sign = (A<0);

effective_digit_l6 = 0;
effective_digit_l5 = 0;
effective_digit_l4 = 0;
effective_digit_l3 = 0;
effective_digit_l2 = 0;
effective_digit_l1 = 0;

digit_l6 = int16(zeros(8, 768));
digit_l5 = int16(zeros(8, 768));
digit_l4 = int16(zeros(8, 768));
digit_l3 = int16(zeros(8, 768));
digit_l2 = int16(zeros(8, 768));
digit_l1 = int16(zeros(8, 768));
significance_bit = zeros(8, 768);
for i=1:8
   for j=1:768
        if and((sign(i,j) == 1 ), (mod(A(i,j), 1024)~=0) )
            digit_l6(i,j) = A(i,j)/1024-1;
        else 
            digit_l6(i,j) = A(i,j)/1024;
        end
        if(and(sign(i,j) == 1, digit_l6(i,j)==-1))
            effective_digit_l6 = effective_digit_l6 +1;
        elseif (and(sign(i,j) == 0, digit_l6(i,j)==0))
            effective_digit_l6 = effective_digit_l6 +1;
        end
   end
end
for i=1:8
   for j=1:768
        significance_bit(i,j) = mod(A(i,j), 1024);
        digit_l5(i,j) = floor(significance_bit(i,j) / 256);
        if(and(sign(i,j) == 1, digit_l5(i,j)==3))
            effective_digit_l5 = effective_digit_l5 +1;
        elseif (and(sign(i,j) == 0, digit_l5(i,j)==0))
            effective_digit_l5 = effective_digit_l5 +1;
        end
   end
end
for i=1:8
   for j=1:768
        significance_bit(i,j) = mod(A(i,j), 256);
        digit_l4(i,j) = floor(significance_bit(i,j) / 64);
        if(and(sign(i,j) == 1, digit_l4(i,j)==3))
            effective_digit_l4 = effective_digit_l4 +1;
        elseif (and(sign(i,j) == 0, digit_l4(i,j)==0))
            effective_digit_l4 = effective_digit_l4 +1;
        end
   end
end
for i=1:8
   for j=1:768
        significance_bit(i,j) = mod(A(i,j), 64);
        digit_l3(i,j) = floor(significance_bit(i,j) / 16);
        if(and(sign(i,j) == 1, digit_l3(i,j)==3))
            effective_digit_l3 = effective_digit_l3 +1;
        elseif (and(sign(i,j) == 0, digit_l3(i,j)==0))
            effective_digit_l3 = effective_digit_l3 +1;
        end
   end
end
for i=1:8
   for j=1:768
        significance_bit(i,j) = mod(A(i,j), 16);
        digit_l2(i,j) = floor(significance_bit(i,j) / 4);
        if(and(sign(i,j) == 1, digit_l2(i,j)==3))
            effective_digit_l2 = effective_digit_l2 +1;
        elseif (and(sign(i,j) == 0, digit_l2(i,j)==0))
            effective_digit_l2 = effective_digit_l2 +1;
        end
   end
end
for i=1:8
   for j=1:768
        digit_l1(i,j) = mod(A(i,j), 4);
        if(and(sign(i,j) == 1, digit_l2(i,j)==3))
            effective_digit_l1 = effective_digit_l1 +1;
        elseif (and(sign(i,j) == 0, digit_l2(i,j)==0))
            effective_digit_l1 = effective_digit_l1 +1;
        end
   end
end

digit_sparsity_l6_to_set = 0.9892;
digit_sparsity_l5_to_set = 0.9754;
digit_sparsity_l4_to_set = 0.9307;
digit_sparsity_l3_to_set = 0.8764;
digit_sparsity_l2_to_set = 0.7603;
digit_sparsity_l1_to_set = 0.2542;

digit_sparsity_average = (digit_sparsity_l6_to_set + digit_sparsity_l5_to_set + digit_sparsity_l4_to_set + digit_sparsity_l3_to_set + digit_sparsity_l2_to_set + digit_sparsity_l1_to_set) / 6;
effective_number_l6 = floor(768*8*(1-digit_sparsity_l6_to_set));
dis_l6 = effective_number_l6-effective_digit_l6;

effective_number_l5 = floor(768*8*(1-digit_sparsity_l5_to_set));
dis_l5 = effective_number_l5-effective_digit_l5;

effective_number_l4 = floor(768*8*(1-digit_sparsity_l4_to_set));
dis_l4 = effective_number_l4-effective_digit_l4;

effective_number_l3 = floor(768*8*(1-digit_sparsity_l3_to_set));
dis_l3 = effective_number_l3-effective_digit_l3;

effective_number_l2 = floor(768*8*(1-digit_sparsity_l2_to_set));
dis_l2 = effective_number_l2-effective_digit_l2;

effective_number_l1 = floor(768*8*(1-digit_sparsity_l1_to_set));
dis_l1 = effective_number_l1-effective_digit_l1;


% for i=1:effective_number_l6
%     c_idx = randi([0,768])
%     n_idx = randi([0,8])
%     if and(digit_l6(n_idx, c_idx) == -1, sign(n_idx, c_idx) == 1 )
%         if sign(n_idx, c_idx) == 1
%             
%         end
%         
%     else 
%     end
% end
