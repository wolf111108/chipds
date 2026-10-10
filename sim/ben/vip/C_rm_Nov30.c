#include <stdio.h>
#include <math.h>
#include <stdlib.h>

// check the result of matrix multiplication of the dataflow
#define MATRIX_MULTIPLICATION_REF 1

// check if input tokens 
#define INPUT_TOKENS_CHECK 0

// check if input digit is divided correctly
#define INPUT_DIGIT_CHECK 0

// check the multiplication result of two elements after divided them into digits
#define CHECK_POSITION_VERIFY 1

// check if the weight is divided correctly
#define WEIGHT_DIGIT_CHECK 1

// check if dw_partial is calculated correctly
#define DW_PARTIAL_CHECK 1

// check if all dw_partial is calculated correctly
#define ALL_DW_PARTIAL_CHECK 0

// check if accumulation is carried out correctly
#define ACCUMULATION_CHECK 0

// check the maximum width of the PE output line
#define PE_OUT_WIDTH_CHECK 0

// based on the CHECK_POSITION_VERIFY, only check the result in a specific input_seg specified by check_input_seg



// This code is a reference model to accomplish the operation of a vector multiplied by a matrix with shape : [1,768] * [768, 256] => [1, 256]


struct ITSB_input
{
    int digit[32];
    int ITS_sign[32];
};

struct token
{
    int element[768];
};

struct EDA
{
    int ZC[32];
    int D_reg[32];
    int Effective_address[32];
    int Effective_digit_num;
};

struct EDA Effective_Digit_Decoder(struct ITSB_input ITSB_in, struct EDA Address, int last_significance);
struct token input_vector_SRAM(void);
struct ITSB_input digit_divider(struct token token_in, int segment_idx, int significance);

void digit_divider_verify(void);

//add by gxli {
struct token input_vector_from_file ( char * strFileName );
int set_weight_from_file ( char * strFileName , int (* iAryPtr)[256] );
int weight_divider(int weight_element, int D_w);
int set_bias_from_file ( char * strFileName , int * iAryPtr);
struct token token_out_ref_from_file ( char * strFileName );
//}

int main(void)
{

    // digit_divider_verify();
    int i;
    int j;
    int d;
    // weight initialization
    int weight[768][256];
    int weight_d[768][256];
    int bias[256];

    printf("start weight setting \n");

    // token input from SRAM
    // mod by gxli {
    //struct token token_in = input_vector_SRAM();

    set_weight_from_file( "F:/Project_UM/FOCUS/C_ref/alg/alg/src/256_weight_columns.txt", weight );
    set_bias_from_file("F:/Project_UM/FOCUS/C_ref/alg/alg/src/768_bias.txt", bias );
    struct token token_in = input_vector_from_file("F:/Project_UM/FOCUS/C_ref/alg/alg/src/8_input_tokens.txt");
    //}
    #if INPUT_TOKENS_CHECK
    for (i = 0; i < 768; i++) {
        printf("%d ", token_in.element[i]);
    }
    #endif
    // reference output token initialization
    

    #if MATRIX_MULTIPLICATION_REF
    // reference result
    struct token token_out_ref = {
        .element = {0}};

    for (i = 0; i < 256; i++)
    {
        token_out_ref.element[i] = 0;
        for (d = 0; d < 768; d++)
        {
            token_out_ref.element[i] += token_in.element[d] * weight[d][i];
        }
    }
    #else
    struct token token_out_ref = token_out_ref_from_file("F:/Project_UM/FOCUS/C_ref/alg/alg/src/8_256_out_quant.txt");
    #endif
    // output token initialization
    struct token token_out = {
        .element = {0}};

    printf("This is the EDD reference model\n");
    struct ITSB_input ITSB_in = {
        .digit = {0},
        .ITS_sign={0}
        };

    int segment_idx;
    int significance;
    int EDA_idx;
    int broadcast_digit;
    int b;
    int shift_value;
    int weight_shift;
    int partial_sum;
    int shifted_partial_sum;
    int weight_value;
    int multiplication_res;
    int Check_Dw_multiplication_res = 0;
    #if ALL_DW_PARTIAL_CHECK
    struct token all_Check_Dw_multiplication_res = {
                .element = {0}};
    #endif

    int check_position = 29;
    int check_input_seg = 23;
    #if DW_PARTIAL_CHECK
        int dw_check_pos = 7;
    #endif
    
    #if ALL_DW_PARTIAL_CHECK
        int all_dw_check_pos = dw_check_pos;
    #endif

    int pass_num;
    int verify_num;
    int M;
    int last_significance;

    int biggest_partial;
    biggest_partial = 0;
    // Divide the input tokens into digits
    pass_num=0;
    verify_num=0;
    int shift_back_value = (int)pow(2, 16);

    struct token accumulation_ref = {
    .element = {0}};

    #if PE_OUT_WIDTH_CHECK
        struct token PE_out = {
        .element = {0}};
        struct token PE_out_pre = {
        .element = {0}};
    #endif

    #if WEIGHT_DIGIT_CHECK
        int weight_check_posi = 32 * check_input_seg + check_position;
        int weight_check_posj = dw_check_pos;
    #endif
    int D_w;
    for (D_w = 2; D_w >= 0; D_w--) {
        // token_Dw_partial initialization
        struct token token_Dw_partial = {
        .element = {0}};

        #if ALL_DW_PARTIAL_CHECK
            struct token all_multiplication_res = {
            .element = {0}};
        #endif

        weight_shift = (int)pow(16, D_w);
        #if WEIGHT_DIGIT_CHECK
            printf("weight = %d \n", weight[weight_check_posi][weight_check_posj]);
        #endif
        for (i = 0; i < 768; i++) {
            for (j = 0; j < 256; j++) {
                weight_d[i][j] = weight_divider(weight[i][j], D_w);
                #if WEIGHT_DIGIT_CHECK
                    if(i==weight_check_posi && j==weight_check_posj) {
                    printf("weight_d%d = %d \n", D_w, weight_d[weight_check_posi][weight_check_posj]);
                    // printf("weight = %d \n", weight[i][j]);
                    // printf("weight_d%d = %d \n", D_w, weight_d[i][j]);
                    }
                #endif
                
            }
        }
        for(b=0; b<256; b++) {
            #if CHECK_POSITION_VERIFY
                multiplication_res = 0;
                // printf("check multiplication %d and %d on b= %d\n", token_in.element[32 * check_input_seg + check_position], weight_d[32 * check_input_seg + check_position][b], b);
            #endif
            for(significance = 5; significance>=0; significance--) {
                #if PE_OUT_WIDTH_CHECK
                    for(i=0; i<768; i++) {
                        PE_out.element[i] = 0;
                    }
                #endif
                for(segment_idx = 0; segment_idx<24; segment_idx++) {
                    #if CHECK_POSITION_VERIFY
                        // check all input segment
                        // check_input_seg = segment_idx;
                    #endif
                    ITSB_in = digit_divider(token_in, segment_idx, significance);
                    #if INPUT_DIGIT_CHECK
                    printf("segment_idx is %d, significance is %d\n", segment_idx, significance);
                    printf("Corresponding input segment is\n");
                    for (i = 0; i < 32; i++)
                    {
                        printf("%d ",  token_in.element[32 * segment_idx + i]);
                    }
                    printf("ITSB input is\n");
                    for (i = 0; i < 32; i++)
                    {
                        printf("%d ", ITSB_in.digit[i]);
                    }
                    printf("\n");
                    printf("ITSB print done\n");
                    #endif

                    struct EDA EDA = {
                        .ZC = {0},
                        .D_reg = {0},
                        .Effective_address = {0},
                    };

                    if(significance == 0) {
                        last_significance = 1;
                    }
                    else {
                        last_significance = 0;
                    }
                    EDA = Effective_Digit_Decoder(ITSB_in, EDA, last_significance);

                    // printf("Effective Digit Address is: \n");
                    // for (i = 0; i < 32; i++)
                    // {
                    //     printf("%d ", EDA.Effective_address[i]);
                    // }
                    // printf("\n");
                    // printf("Effective Digit number is: %d \n", EDA.Effective_digit_num);

                    for(i = 0; i < EDA.Effective_digit_num; i++) {
                        EDA_idx = EDA.Effective_address[i];
                        broadcast_digit = ITSB_in.digit[EDA_idx];
                        shift_value = (int)pow(4, significance);
                        weight_value = weight_d[32 * segment_idx + EDA_idx][b];
                        // #if CHECK_POSITION_VERIFY
                        #if 0
                        if(segment_idx == check_input_seg) {
                            if(EDA_idx == check_position) {
                                printf("\n"); 
                                printf("EDA_idx = %d\n", EDA_idx); 
                                printf("sign = %d\n", ITSB_in.ITS_sign[EDA_idx]);       
                                printf("significance = %d\n", significance);
                                printf("broadcast_digit = %d\n", broadcast_digit);
                                printf("weight_value = %d\n", weight_value);
                            }
                            else if(i==check_position) {
                                printf("\n"); 
                                printf("sign = %d\n", ITSB_in.ITS_sign[check_position]);       
                                printf("digit at significance %d is skipped\n", significance);
                                printf("broadcast_digit = %d\n", ITSB_in.digit[check_position]);
                            }
                        }
                        #endif
                        if(ITSB_in.ITS_sign[EDA_idx] == 1 && last_significance) {
                            partial_sum = -(broadcast_digit * weight_value  + weight_value);
                        }
                        else if(ITSB_in.ITS_sign[EDA_idx] == 1){
                            partial_sum = -(broadcast_digit * weight_value);
                        }
                        else {
                            partial_sum = broadcast_digit * weight_value;
                        }
                        
                        // if(abs(partial_sum) > abs(biggest_partial)) {
                        //     biggest_partial = partial_sum;
                        //     printf("most biggest partial sum %d \n", biggest_partial);
                        // }
                        shifted_partial_sum = partial_sum * shift_value;
                        
                        #if CHECK_POSITION_VERIFY
                        if(b==dw_check_pos && segment_idx == check_input_seg) {
                            if(EDA_idx == check_position) {
                                // printf("shifted_partial_sum = %d\n", shifted_partial_sum);     
                                multiplication_res = multiplication_res + shifted_partial_sum;
                            }
                        }
                        #endif
                        #if ALL_DW_PARTIAL_CHECK
                            if(b==dw_check_pos) {    
                                all_multiplication_res.element[segment_idx*32+EDA_idx] = all_multiplication_res.element[segment_idx*32+EDA_idx] + shifted_partial_sum;
                            }
                        #endif

                        token_Dw_partial.element[b] = token_Dw_partial.element[b] + shifted_partial_sum;
                        #if PE_OUT_WIDTH_CHECK
                            PE_out.element[b] = PE_out.element[b] + partial_sum;
                        #endif

                        #if ACCUMULATION_CHECK
                        if(b==dw_check_pos && D_w==0 && significance==0) {
                            accumulation_ref.element[b] = accumulation_ref.element[b] + token_in.element[32 * segment_idx + EDA_idx] * weight[32 * segment_idx + EDA_idx][b];
                            printf("referenced accumulation result is %d\n", accumulation_ref.element[b]);
                        }
                        #endif
                    }
                    #if CHECK_POSITION_VERIFY
                        #if DW_PARTIAL_CHECK
                            if(segment_idx == check_input_seg && b==dw_check_pos && significance==0) {
                                Check_Dw_multiplication_res = Check_Dw_multiplication_res + multiplication_res * weight_shift;
                                printf("The multiplication_res at Dw %d is %d \n", D_w, multiplication_res);  
                            }
                        #else 
                            printf("multiply %d and %d \n", token_in.element[32 * segment_idx + check_position], weight_d[32 * segment_idx + check_position][b]);  
                            if(multiplication_res == token_in.element[32 * segment_idx + check_position] * weight_d[32 * segment_idx + check_position][b]) {
                                printf("%d = %d, pass! \n", multiplication_res, token_in.element[32 * segment_idx + check_position] * weight_d[32 * segment_idx + check_position][b]);   
                                verify_num++;  
                                pass_num++;
                            }
                            else {
                                // printf("multiply %d and %d \n", token_in.element[32 * segment_idx + check_position], weight_d[32 * segment_idx + check_position][b]);  
                                printf("%d != %d, wrong! \n", multiplication_res, token_in.element[32 * segment_idx + check_position] * weight_d[32 * segment_idx + check_position][b]);     
                                verify_num++;  
                            }
                        #endif
                        #if ALL_DW_PARTIAL_CHECK
                            if(b==dw_check_pos && significance==0) {
                                for(i=0; i<32; i++) {
                                    all_Check_Dw_multiplication_res.element[segment_idx*32+i] = all_Check_Dw_multiplication_res.element[segment_idx*32+i] + all_multiplication_res.element[segment_idx*32+i] * weight_shift; 
                                }
                            }
                        #endif
                    
                    #endif
                }

                #if PE_OUT_WIDTH_CHECK
                    for(i=0; i<768; i++) {
                        if(abs(PE_out.element[i]) > abs(PE_out_pre.element[i])) {
                            PE_out_pre.element[i] = PE_out.element[i];
                        }
                    }
                #endif
            }

            #if DW_PARTIAL_CHECK
                if(b==dw_check_pos) {
                    printf("token_Dw_partial at Dw %d is %d \n", D_w, token_Dw_partial.element[dw_check_pos]);  
                }
            #endif
            token_out.element[b] = token_out.element[b] + token_Dw_partial.element[b] * weight_shift;            
        }
    }
    #if CHECK_POSITION_VERIFY
        printf("verify %d, pass %d \n", verify_num, pass_num);
    #endif

    #if PE_OUT_WIDTH_CHECK
        printf("\n");
        printf("--------------- PRINT PE OUT WIDTH ----------\n");
        for(i=0; i<256; i++) {
            printf("%d ", PE_out_pre.element[i]);
        }
        printf("--------------- PRINT PE OUT WIDTH ----------\n");
        printf("\n");
    #endif

    #if DW_PARTIAL_CHECK
        printf("\n");
        printf("------------ DW_PARTIAL VERIFY -----------\n");
        printf("check_input_seg %d, check_position %d and dw_check_pos %d\n", check_input_seg, check_position, dw_check_pos);
        printf("input is %d, weight is %d\n", token_in.element[32 * check_input_seg + check_position], weight[32 * check_input_seg + check_position][dw_check_pos]);
        if(Check_Dw_multiplication_res == token_in.element[32 * check_input_seg + check_position] * weight[32 * check_input_seg + check_position][dw_check_pos]) {
            printf("%d == %d, Check Dw pass! \n", Check_Dw_multiplication_res, token_in.element[32 * check_input_seg + check_position] * weight[32 * check_input_seg + check_position][dw_check_pos]); 
        }
        else {
            printf("%d != %d, Check Dw wrong! \n", Check_Dw_multiplication_res, token_in.element[32 * check_input_seg + check_position] * weight[32 * check_input_seg + check_position][dw_check_pos]); 
        }
        printf("\n");
    #endif

    #if ALL_DW_PARTIAL_CHECK
        printf("\n");
        printf("------------ DW_PARTIAL VERIFY -----------\n");
        for(i=0; i<768; i++) {
            printf("check_position %d at dw_check_pos %d\n", i, dw_check_pos);
            printf("input is %d, weight is %d\n", token_in.element[i], weight[i][dw_check_pos]);
            if(all_Check_Dw_multiplication_res.element[i] == token_in.element[i] * weight[i][dw_check_pos]) {
                printf("%d == %d, Check Dw pass! \n", all_Check_Dw_multiplication_res.element[i], token_in.element[i] * weight[i][dw_check_pos]); 
            }
            else {
                printf("%d != %d, Check Dw wrong! \n", all_Check_Dw_multiplication_res.element[i], token_in.element[i] * weight[i][dw_check_pos]); 
            }
        }
        printf("\n");
    #endif

    #if MATRIX_MULTIPLICATION_REF
    for (i = 0; i < 256; i++)
    {
        if(token_out.element[i] == token_out_ref.element[i])
            printf("%d = %d, pass! \n", token_out.element[i], token_out_ref.element[i]);
        else
            printf("%d != %d, wrong! \n", token_out.element[i], token_out_ref.element[i]);
    }
    #else    
    M = 6;
    for (i = 0; i < 256; i++)
    {
        token_out.element[i] = token_out.element[i]* M + bias[i];
        if(token_out.element[i] == token_out_ref.element[i])
            printf("%d = %d, bias = %d, pass! \n", token_out.element[i], token_out_ref.element[i], bias[i]);
        else
            printf("%d != %d, bias = %d, wrong! \n", token_out.element[i], token_out_ref.element[i], bias[i]);
    }
    #endif

    return 0;

}

struct EDA Effective_Digit_Decoder(struct ITSB_input ITSB_in, struct EDA Address, int last_significance)
{
    int i;
    int j;
    // NOR gate array detect the zero digit
    for (i = 0; i < 32; i = i + 1)
        Address.Effective_address[i] = 0;
    for (i = 0; i < 32; i = i + 1)
        if (ITSB_in.digit[i] == 0)
            Address.D_reg[i] = 0;
        else
            Address.D_reg[i] = 1;

    // printf("D reg is ");
    //     for (i = 0; i < 32; i++)
    //     {
    //         printf("%d ", Address.D_reg[i]);
    //     }
    //     printf("\n");

    // Zero Counter 
    //
    if (Address.D_reg[0] == 0)
        Address.ZC[0] = 1;
    else
        Address.ZC[0] = 0;

    for (i = 0; i < 32 - 1; i = i + 1)
    {
        if (Address.D_reg[i + 1] == 0)
            Address.ZC[i + 1] = Address.ZC[i] + 1;
        else
            Address.ZC[i + 1] = Address.ZC[i];
    }

    // printf("Zero_Counter: \n");
    // for (i = 0; i < 32; i++)
    // {
    //     printf("%d ", Address.ZC[i]);
    // }
    // printf("\n");

    // Address_Router
    int left_most;
    int ZC_binary [31][5];
    int level;

    int sub_addr[32] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31};
    int routed_addr[32] = {0};
    int routed_D[32] = {0};
    int route_idx;

    if(last_significance==0) {
        // Convert number in the ZC to the binary format
        for (i = 0; i < 31; i++) {
            // printf("%d-th value\n", i);
            for (j=0; j<5; j++) {
                ZC_binary[i][j] = Address.ZC[i]%2;
                Address.ZC[i] = Address.ZC[i]/2;
                // printf("%d ", ZC_binary[i][j]);
            }
        }

        for (level = 0; level < 5; level = level + 1)
        {
            if (level == 0)
                if (Address.D_reg[31] == 0)
                    sub_addr[31] = 0;

            left_most = (int)32 - pow(2, level);
            for (i = 0; i < 32; i = i + 1)
            {
                if (i >= left_most)
                {
                    if (ZC_binary[i-1][level] == 1)
                    {
                        routed_addr[i] = 0;
                        routed_D[i] = 0;
                    }
                    else
                    {
                        if(Address.D_reg[i] == 0){
                            routed_addr[i] = 0;
                            routed_D[i] = 0;
                        }
                        else {
                            routed_addr[i] = sub_addr[i];
                            routed_D[i] = Address.D_reg[i];
                        }
                    }
                }
                else
                {
                    route_idx = (int)i + pow(2, level) - 1;
                    if (ZC_binary[route_idx][level] == 1)
                    {
                        routed_addr[i] = sub_addr[route_idx + 1];
                        routed_D[i] = Address.D_reg[route_idx + 1];
                    }
                    else {
                        routed_addr[i] = sub_addr[i];
                        routed_D[i] = Address.D_reg[i];
                    }
                }
            }
            for (i = 0; i < 32; i = i + 1) {
                sub_addr[i] = routed_addr[i];
                Address.D_reg[i] = routed_D[i];
            }

            // printf("layer %d routed\n", level);
            // for (i = 0; i < 32; i++)
            // {
            //     printf("%d ", routed_addr[i]);
            // }
            // printf("\n");
            // printf("routed D is ");
            // for (i = 0; i < 32; i++)
            // {
            //     printf("%d ", Address.D_reg[i]);
            // }
            // printf("\n");
            // printf("routed D ref is ");
            // for (i = 0; i < 32; i++)
            // {
            //     printf("%d ", routed_D[i]);
            // }
            // printf("\n");
        }
        for (i = 0; i < 32; i = i + 1)
            Address.Effective_address[i] = routed_addr[i];
        Address.Effective_digit_num = 32 - Address.ZC[31];
    }
    else {
        for (i = 0; i < 32; i = i + 1)
            Address.Effective_address[i] = sub_addr[i];
        Address.Effective_digit_num = 32;
    }
    return Address;
}

//add by gxli {

int set_weight_from_file ( char * strFileName , int (* iAryPtr)[256] )
{
	int i,j;
	FILE *oFile ;
	char cBuffer [32] ;

	oFile = fopen(strFileName,"r");

	for(i=0;i<256;i++)
	{
		if( fgets( cBuffer , sizeof( cBuffer ) , oFile ) != NULL )
		{
			//printf("[BUF] %s",cBuffer);
			for(j=0;j<768;j++)
			{
				fscanf(oFile, "%d ",&iAryPtr[j][i]);
			}
		}	
	}
	fclose(oFile);

	#if 0
	for(j=0;j<768;j++)
	{
		printf("%d ",iAryPtr[j][255]);
		if(j%32==31) printf("\n");
	}
	#endif
	

}

int set_bias_from_file ( char * strFileName , int * iAryPtr )
{
	int i,j;
	FILE *oFile ;
	char cBuffer [32] ;

	oFile = fopen(strFileName,"r");
    if( fgets( cBuffer , sizeof( cBuffer ) , oFile ) != NULL )  {
        // printf("[BUF] %s",cBuffer);
        for(i=0;i<256;i++)  {
            fscanf(oFile, "%d ",&iAryPtr[i]);
		}	
	}
	fclose(oFile);

	#if 0
	for(j=0;j<256;j++)
	{
		printf("%d ",iAryPtr[j]);
		if(j%32==31) printf("\n");
	}
	#endif
	

}


struct token input_vector_from_file ( char * strFileName )
{
	int i,j;
	FILE *oFile ;
	char cBuffer [32] ;
	int iTmp ;
    	struct token token_in = {
        .element = {0}
	};

	oFile = fopen(strFileName,"r");

    i=0;
	if( fgets( cBuffer , sizeof( cBuffer ) , oFile ) != NULL )
		{
			// printf("[BUF] %s",cBuffer);
			for(j=0;j<768;j++)
			{
				fscanf(oFile, "%d ",&token_in.element[j]);
			}
    }	
	fclose(oFile);

	#if 0
	for(j=0;j<768;j++)
	{
		printf("%d ",token_in.element[j]);
		if(j%32==31) printf("\n");
	}
	#endif
	
	return token_in ;
}


struct token token_out_ref_from_file ( char * strFileName )
{
	int i,j;
	FILE *oFile ;
	char cBuffer [64] ;
	int iTmp ;
    	struct token token_out_ref = {
        .element = {0}
	};

	oFile = fopen(strFileName,"r");

	i=0;
	if( fgets( cBuffer , sizeof( cBuffer ) , oFile ) != NULL )
		{
			// printf("[BUF] %s",cBuffer);
			for(j=0;j<256;j++)
			{
				fscanf(oFile, "%d ",&token_out_ref.element[j]);
			}
	}	
	fclose(oFile);

	#if 0
	for(j=0;j<768;j++)
	{
		printf("%d ",token_out_ref.element[j]);
		if(j%32==31) printf("\n");
	}
	#endif
	
	return token_out_ref ;
}

struct token input_vector_SRAM(void)
{
    // generate random number between -2048 to 2047
    int i;
    struct token token_in = {
        .element = {0}};
    for (i = 0; i < 768; i++)
        token_in.element[i] = rand() % 4092 - 2048;
    return token_in;
}

int weight_divider(int weight_element, int D_w) {
    int weight_d = 0;
    int significance_bit = 0;
    if (D_w == 2) {
        if(weight_element < 0 && weight_element%256 != 0) {
            weight_d = weight_element/256-1;
        }
        else {
            weight_d = weight_element/256;
        }
    }
    else if (D_w == 1) {
        if(weight_element<0 && (weight_element%256!=0)) {
            significance_bit = weight_element % 256 + 256;
        }
        else{
            significance_bit = weight_element % 256;
        }

        if (significance_bit < 16)
        {
            weight_d = 0;
        }
        else {
            weight_d = significance_bit/16;
        }
    }
    else if (D_w == 0) {
        if(weight_element<0 && (weight_element%16!=0)) {
            significance_bit = weight_element % 16 + 16;
        }
        else{
            significance_bit = weight_element % 16;
        }
        if (((weight_element % 16) == 0) == 1)
        {
            weight_d = 0;
        }
        else {
            weight_d = significance_bit;
        }
    }
    else{
        printf("wrong significance input value");
    }
    return weight_d;
}


struct ITSB_input digit_divider(struct token token_in, int segment_idx, int significance)
{
    struct ITSB_input ITS = {
        .digit = {0},
        .ITS_sign = {0}
        };
    int i;

    #if 0
    printf("ITSB_input at seg %d on significance %d\n", segment_idx, significance);
    for (i = 0; i < 32; i++)
    {
        printf("%d ", token_in.element[i]);
    }
    #endif

    int token_segment[32];
    int significance_bit;
    for (i = 0; i < 32; i++)
    {
        token_segment[i] = token_in.element[32 * segment_idx + i];
        if(token_segment[i] < 0) {
            ITS.ITS_sign[i] = 1;
        }
        else{
            ITS.ITS_sign[i] = 0;
        }
        if (significance == 5) {
            if(ITS.ITS_sign[i] == 1 && token_segment[i]%1024!=0) {
                ITS.digit[i] = token_segment[i]/1024-1;
            }
            else {
                ITS.digit[i] = token_segment[i]/1024;
            }
        }
        else if (significance == 4) {
            if(token_segment[i]<0 && (token_segment[i]%1024!=0)) {
                significance_bit = token_segment[i] % 1024 + 1024;
            }
            else{
                significance_bit = token_segment[i] % 1024;
            }

            // if 
            // ((significance_bit < 64) == 1)
            // {
            //     ITS.digit[i] = 0;
            // }
            // else {
            ITS.digit[i] = significance_bit/256;
            // }
        }
        else if (significance == 3) {
            if(token_segment[i]<0 && (token_segment[i]%256!=0)) {
                significance_bit = token_segment[i] % 256 + 256;
            }
            else{
                significance_bit = token_segment[i] % 256;
            }

            if ((significance_bit < 64) == 1)
            {
                ITS.digit[i] = 0;
            }
            else {
                ITS.digit[i] = significance_bit/64;
            }
        }
        else if (significance == 2) {
            if(token_segment[i]<0 && (token_segment[i]%64!=0)) {
                significance_bit = token_segment[i] % 64 + 64;
            }
            else{
                significance_bit = token_segment[i] % 64;
            }

            if ((significance_bit < 16) == 1)
            {
                ITS.digit[i] = 0;
            }
            else {
                ITS.digit[i] = significance_bit/16;
            }
        }
        else if (significance == 1) {
            if(token_segment[i]<0 && (token_segment[i]%16!=0)) {
                significance_bit = token_segment[i] % 16 + 16;
            }
            else{
                significance_bit = token_segment[i] % 16;
            }

            if ((significance_bit < 4) == 1)
            {
                ITS.digit[i] = 0;
            }
            else {
                ITS.digit[i] = significance_bit/4;
            }
        }
        else if (significance == 0) {
            if(token_segment[i]<0 && (token_segment[i]%4!=0)) {
                significance_bit = token_segment[i] % 4 + 4;
            }
            else{
                significance_bit = token_segment[i] % 4;
            }
            if (((token_segment[i] % 4) == 0) == 1)
            {
                ITS.digit[i] = 0;
            }
            else {
                ITS.digit[i] = significance_bit;
            }
        }
        else{
            printf("wrong significance input value");
        }
    }
    // printf("\n before flip ITS is\n");
    // for (i = 0; i < 32; i++)
    // {
    //     printf("%d ", ITS.digit[i]);
    // }  

    // flip the digit when the value is negetive
    for (i = 0; i < 32; i++) {
        if(ITS.ITS_sign[i]==1) {
            if(significance==5) {
                ITS.digit[i] = -ITS.digit[i]-1;
            }
            else {
                ITS.digit[i] = 3-ITS.digit[i];
            }
        }
    }
    // printf("\n ITS is\n");
    // for (i = 0; i < 32; i++)
    // {
    //     printf("%d ", ITS.digit[i]);
    // }   
    return ITS;
}


void digit_divider_verify(void)
{
    printf("Verify the digit divider\n");
    struct token token_in = input_vector_SRAM();
    struct ITSB_input ITSB_in = {
        .digit = {0},
        .ITS_sign = {0}
        };
    int segment_idx;
    int significance;
    int EDA_idx;
    int broadcast_digit;
    int i;
    int shift_value;
    int partial_sum;

    
    for(segment_idx = 0; segment_idx<24; segment_idx++) {
        struct ITSB_input ITS_ref = {
        .digit = {0},
        .ITS_sign = {0}
        };
        for (i = 0; i < 32; i++) {
            printf("%d ", token_in.element[32 * segment_idx + i]);
        }
        printf("\n");
        for(significance = 0; significance<6; significance++) {
            printf("ITS on significance %d is \n", significance);
            shift_value = (int)pow(4, significance);
            ITSB_in = digit_divider(token_in, segment_idx, significance);

            for (i = 0; i < 32; i++)  {
                ITS_ref.digit[i] = ITS_ref.digit[i] + ITSB_in.digit[i] * shift_value;
            }
        }

        // for (i = 0; i < 32; i++)  {
        //     if(ITS_ref.digit[i] == token_in.element[32 * segment_idx + i]) {
        //         printf("%d == %d, pass! \n", ITS_ref.digit[i], token_in.element[32 * segment_idx + i]);
        //     }
        //     else {
        //         printf("%d != %d, wrong! \n", ITS_ref.digit[i], token_in.element[32 * segment_idx + i]);
        //     }
        // }


        for (i = 0; i < 32; i++)  {
            if(ITS_ref.ITS_sign[i] == 1) {
                ITS_ref.digit[i] = -ITS_ref.digit[i];
            }
            if(ITS_ref.digit[i] == token_in.element[32 * segment_idx + i]) {
                printf("%d == %d, pass! \n", ITS_ref.digit[i], token_in.element[32 * segment_idx + i]);
            }
            else {
                printf("%d != %d, wrong! \n", ITS_ref.digit[i], token_in.element[32 * segment_idx + i]);
            }
        }
    }
}
