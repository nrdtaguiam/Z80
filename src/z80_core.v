// z80_core.v
// 8-bit Vintage Microarchitecture Core with Z80 Register Banking and 4-bit Physical ALU

// 4-bit physical ALU core
module alu_4bit (
    input [3:0] a,
    input [3:0] b,
    input cin,
    input [2:0] op, // Operation: 0=ADD, 1=SUB, 2=AND, 3=OR, 4=XOR, 5=ADC, 6=SBC, 7=PASS_A
    output reg [3:0] out,
    output reg cout,
    output reg v_out // Overflow flag for 4-bit operation
);
    reg [4:0] temp_sum;
    always @(*) begin
        case (op)
            3'd0: begin // ADD
                temp_sum = a + b;
                out = temp_sum[3:0];
                cout = temp_sum[4];
                v_out = ((a[3] == b[3]) && (out[3] != a[3]));
            end
            3'd1: begin // SUB
                temp_sum = a - b;
                out = temp_sum[3:0];
                cout = temp_sum[4]; // Borrow out
                v_out = ((a[3] != b[3]) && (out[3] != a[3]));
            end
            3'd2: begin // AND
                out = a & b;
                cout = 1'b0;
                v_out = 1'b0;
            end
            3'd3: begin // OR
                out = a | b;
                cout = 1'b0;
                v_out = 1'b0;
            end
            3'd4: begin // XOR
                out = a ^ b;
                cout = 1'b0;
                v_out = 1'b0;
            end
            3'd5: begin // ADC (Add with Carry)
                temp_sum = a + b + cin;
                out = temp_sum[3:0];
                cout = temp_sum[4];
                v_out = ((a[3] == b[3]) && (out[3] != a[3]));
            end
            3'd6: begin // SBC (Subtract with Carry/Borrow)
                temp_sum = a - b - cin;
                out = temp_sum[3:0];
                cout = temp_sum[4];
                v_out = ((a[3] != b[3]) && (out[3] != a[3]));
            end
            default: begin // PASS A
                out = a;
                cout = 1'b0;
                v_out = 1'b0;
            end
        endcase
    end
endmodule

// Main Z80 core with dual-bank register file and 4-bit cycling ALU
module z80_core (
    input clk,
    input rst_n,
    
    // Instruction Strobes
    input exx,     // Exchange general-purpose register sets (BC, DE, HL)
    input ex_af,   // Exchange accumulator & flag register set (AF)
    
    // Register Read/Write Port Interface (for loading/inspecting states)
    input [2:0] reg_sel,       // 0=A, 1=B, 2=C, 3=D, 4=E, 5=H, 6=L, 7=F
    input reg_write_en,
    input [7:0] reg_write_data,
    output reg [7:0] reg_read_data,
    
    // ALU Interface
    input [2:0] alu_op,        // 0=ADD, 1=SUB, 2=AND, 3=OR, 4=XOR, 5=ADC, 6=SBC, 7=PASS_A
    input alu_start,
    input [1:0] alu_in_sel_a,  // 0=A register, 1=Immediate/Direct input
    input [1:0] alu_in_sel_b,  // 0=Register selected by reg_sel, 1=Immediate/Direct input
    input [7:0] immediate_data,
    
    output alu_busy,
    output alu_done,
    output [7:0] alu_out,
    
    // Monitored Active Outputs (for testbench & debug)
    output [7:0] reg_A, output [7:0] reg_F,
    output [7:0] reg_B, output [7:0] reg_C,
    output [7:0] reg_D, output [7:0] reg_E,
    output [7:0] reg_H, output [7:0] reg_L,
    
    // Monitored Shadow Outputs (for testbench validation)
    output [7:0] reg_A_prime, output [7:0] reg_F_prime,
    output [7:0] reg_B_prime, output [7:0] reg_C_prime,
    output [7:0] reg_D_prime, output [7:0] reg_E_prime,
    output [7:0] reg_H_prime, output [7:0] reg_L_prime
);

    // Physical flip-flop storage for Main Register Bank
    reg [7:0] r_A, r_F;
    reg [7:0] r_B, r_C;
    reg [7:0] r_D, r_E;
    reg [7:0] r_H, r_L;

    // Physical flip-flop storage for Shadow Register Bank
    reg [7:0] r_A_prime, r_F_prime;
    reg [7:0] r_B_prime, r_C_prime;
    reg [7:0] r_D_prime, r_E_prime;
    reg [7:0] r_H_prime, r_L_prime;

    // Bank Selection Signals (toggle status)
    reg sel_af; // 0 = Main AF, 1 = Shadow AF
    reg sel_gp; // 0 = Main BC/DE/HL, 1 = Shadow BC/DE/HL

    // Toggle logic for register sets (single-cycle exchange)
    always @(posedge clk) begin
        if (!rst_n) begin
            sel_af <= 1'b0;
            sel_gp <= 1'b0;
        end else begin
            if (ex_af) sel_af <= ~sel_af;
            if (exx)   sel_gp <= ~sel_gp;
        end
    end

    // Multiplexed Register Read Port
    always @(*) begin
        case (reg_sel)
            3'd0: reg_read_data = (!sel_af) ? r_A : r_A_prime;
            3'd1: reg_read_data = (!sel_gp) ? r_B : r_B_prime;
            3'd2: reg_read_data = (!sel_gp) ? r_C : r_C_prime;
            3'd3: reg_read_data = (!sel_gp) ? r_D : r_D_prime;
            3'd4: reg_read_data = (!sel_gp) ? r_E : r_E_prime;
            3'd5: reg_read_data = (!sel_gp) ? r_H : r_H_prime;
            3'd6: reg_read_data = (!sel_gp) ? r_L : r_L_prime;
            3'd7: reg_read_data = (!sel_af) ? r_F : r_F_prime;
            default: reg_read_data = 8'd0;
        endcase
    end

    // ALU Control FSM States
    reg [1:0] state;
    localparam STATE_IDLE   = 2'd0;
    localparam STATE_NIB_LO = 2'd1;
    localparam STATE_NIB_HI = 2'd2;
    localparam STATE_WRITE  = 2'd3;

    // Registers to capture operands and ALU operations
    reg [7:0] op_a;
    reg [7:0] op_b;
    reg [2:0] op_sel;
    
    // Outputs from ALU core
    reg [3:0] alu_in_a;
    reg [3:0] alu_in_b;
    reg alu_in_cin;
    wire [3:0] alu_out_nib;
    wire alu_out_cout;
    wire alu_out_vout;

    // Instantiate 4-bit ALU
    alu_4bit u_alu4 (
        .a(alu_in_a),
        .b(alu_in_b),
        .cin(alu_in_cin),
        .op(op_sel),
        .out(alu_out_nib),
        .cout(alu_out_cout),
        .v_out(alu_out_vout)
    );

    // Phase storage registers
    reg [3:0] res_lo;
    reg c4; // Lower carry output
    reg v4; // Lower overflow output (half-overflow)
    
    reg [7:0] alu_result;
    reg [7:0] alu_flags;
    reg alu_done_pulse;

    // Datapath Multiplexers for 4-bit ALU core
    always @(*) begin
        if (state == STATE_NIB_LO) begin
            alu_in_a = op_a[3:0];
            alu_in_b = op_b[3:0];
            // If ADC or SBC, feed the carry flag from current F register (bit 0)
            if (op_sel == 3'd5 || op_sel == 3'd6) begin
                alu_in_cin = (!sel_af) ? r_F[0] : r_F_prime[0];
            end else begin
                alu_in_cin = 1'b0;
            end
        end else begin
            alu_in_a = op_a[7:4];
            alu_in_b = op_b[7:4];
            alu_in_cin = c4; // Feed carry from lower nibble into upper nibble
        end
    end

    // ALU state machine (cycles twice to process 8 bits)
    always @(posedge clk) begin
        if (!rst_n) begin
            state <= STATE_IDLE;
            op_a <= 8'd0;
            op_b <= 8'd0;
            op_sel <= 3'd0;
            res_lo <= 4'd0;
            c4 <= 1'b0;
            v4 <= 1'b0;
            alu_result <= 8'd0;
            alu_flags <= 8'd0;
            alu_done_pulse <= 1'b0;
        end else begin
            alu_done_pulse <= 1'b0;
            case (state)
                STATE_IDLE: begin
                    if (alu_start) begin
                        op_a <= (alu_in_sel_a == 2'd0) ? ((!sel_af) ? r_A : r_A_prime) : immediate_data;
                        op_b <= (alu_in_sel_b == 2'd0) ? reg_read_data : immediate_data;
                        op_sel <= alu_op;
                        state <= STATE_NIB_LO;
                    end
                end
                
                STATE_NIB_LO: begin
                    // Store lower nibble ALU output and carry/overflow outputs
                    res_lo <= alu_out_nib;
                    c4 <= alu_out_cout;
                    v4 <= alu_out_vout;
                    state <= STATE_NIB_HI;
                end
                
                STATE_NIB_HI: begin
                    // Save combined results and flags
                    alu_result <= {alu_out_nib, res_lo};
                    
                    // Z80 Flag Format: [S, Z, 0, H, 0, V, N, C]
                    alu_flags <= {
                        alu_out_nib[3],                           // S (Sign of 8-bit result)
                        ({alu_out_nib, res_lo} == 8'd0),          // Z (Zero)
                        1'b0,                                     // Bit 5 (0)
                        c4,                                       // H (Half-carry from lower nibble)
                        1'b0,                                     // Bit 3 (0)
                        alu_out_vout,                             // V (Overflow from upper nibble)
                        (op_sel == 3'd1 || op_sel == 3'd6),       // N (Subtract flag)
                        alu_out_cout                              // C (Carry from upper nibble)
                    };
                    
                    state <= STATE_WRITE;
                end
                
                STATE_WRITE: begin
                    alu_done_pulse <= 1'b1;
                    state <= STATE_IDLE;
                end
            endcase
        end
    end

    // Register Write Logic (combines external load and ALU writeback)
    always @(posedge clk) begin
        if (!rst_n) begin
            r_A <= 8'd0; r_F <= 8'd0;
            r_B <= 8'd0; r_C <= 8'd0;
            r_D <= 8'd0; r_E <= 8'd0;
            r_H <= 8'd0; r_L <= 8'd0;
            
            r_A_prime <= 8'd0; r_F_prime <= 8'd0;
            r_B_prime <= 8'd0; r_C_prime <= 8'd0;
            r_D_prime <= 8'd0; r_E_prime <= 8'd0;
            r_H_prime <= 8'd0; r_L_prime <= 8'd0;
        end else begin
            // 1. External write interface (for register initialization)
            if (reg_write_en) begin
                case (reg_sel)
                    3'd0: begin
                        if (!sel_af) r_A <= reg_write_data;
                        else         r_A_prime <= reg_write_data;
                    end
                    3'd1: begin
                        if (!sel_gp) r_B <= reg_write_data;
                        else         r_B_prime <= reg_write_data;
                    end
                    3'd2: begin
                        if (!sel_gp) r_C <= reg_write_data;
                        else         r_C_prime <= reg_write_data;
                    end
                    3'd3: begin
                        if (!sel_gp) r_D <= reg_write_data;
                        else         r_D_prime <= reg_write_data;
                    end
                    3'd4: begin
                        if (!sel_gp) r_E <= reg_write_data;
                        else         r_E_prime <= reg_write_data;
                    end
                    3'd5: begin
                        if (!sel_gp) r_H <= reg_write_data;
                        else         r_H_prime <= reg_write_data;
                    end
                    3'd6: begin
                        if (!sel_gp) r_L <= reg_write_data;
                        else         r_L_prime <= reg_write_data;
                    end
                    3'd7: begin
                        if (!sel_af) r_F <= reg_write_data;
                        else         r_F_prime <= reg_write_data;
                    end
                endcase
            end
            
            // 2. ALU Writeback (runs when ALU FSM hits STATE_WRITE)
            if (state == STATE_WRITE) begin
                if (!sel_af) begin
                    r_A <= alu_result;
                    r_F <= alu_flags;
                end else begin
                    r_A_prime <= alu_result;
                    r_F_prime <= alu_flags;
                end
            end
        end
    end

    // ALU Outputs
    assign alu_busy = (state != STATE_IDLE);
    assign alu_done = alu_done_pulse;
    assign alu_out  = alu_result;

    // Active Register Bank Outputs (muxed mapping based on current select states)
    assign reg_A = (!sel_af) ? r_A : r_A_prime;
    assign reg_F = (!sel_af) ? r_F : r_F_prime;
    assign reg_B = (!sel_gp) ? r_B : r_B_prime;
    assign reg_C = (!sel_gp) ? r_C : r_C_prime;
    assign reg_D = (!sel_gp) ? r_D : r_D_prime;
    assign reg_E = (!sel_gp) ? r_E : r_E_prime;
    assign reg_H = (!sel_gp) ? r_H : r_H_prime;
    assign reg_L = (!sel_gp) ? r_L : r_L_prime;

    // Shadow Register Bank Outputs (muxed mapping to access inactive registers)
    assign reg_A_prime = (!sel_af) ? r_A_prime : r_A;
    assign reg_F_prime = (!sel_af) ? r_F_prime : r_F;
    assign reg_B_prime = (!sel_gp) ? r_B_prime : r_B;
    assign reg_C_prime = (!sel_gp) ? r_C_prime : r_C;
    assign reg_D_prime = (!sel_gp) ? r_D_prime : r_D;
    assign reg_E_prime = (!sel_gp) ? r_E_prime : r_E;
    assign reg_H_prime = (!sel_gp) ? r_H_prime : r_H;
    assign reg_L_prime = (!sel_gp) ? r_L_prime : r_L;

endmodule
