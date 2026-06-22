// tb_z80.v
`timescale 1ns/1ps

module tb_z80;

    reg clk;
    reg rst_n;
    
    // Core inputs
    reg exx;
    reg ex_af;
    reg [2:0] reg_sel;
    reg reg_write_en;
    reg [7:0] reg_write_data;
    reg [2:0] alu_op;
    reg alu_start;
    reg [1:0] alu_in_sel_a;
    reg [1:0] alu_in_sel_b;
    reg [7:0] immediate_data;
    
    // Core outputs
    wire [7:0] reg_read_data;
    wire alu_busy;
    wire alu_done;
    wire [7:0] alu_out;
    
    // Active registers
    wire [7:0] reg_A, reg_F;
    wire [7:0] reg_B, reg_C;
    wire [7:0] reg_D, reg_E;
    wire [7:0] reg_H, reg_L;
    
    // Shadow registers
    wire [7:0] reg_A_prime, reg_F_prime;
    wire [7:0] reg_B_prime, reg_C_prime;
    wire [7:0] reg_D_prime, reg_E_prime;
    wire [7:0] reg_H_prime, reg_L_prime;

    // Instantiate the Z80 Core under test
    z80_core uut (
        .clk(clk),
        .rst_n(rst_n),
        .exx(exx),
        .ex_af(ex_af),
        .reg_sel(reg_sel),
        .reg_write_en(reg_write_en),
        .reg_write_data(reg_write_data),
        .reg_read_data(reg_read_data),
        .alu_op(alu_op),
        .alu_start(alu_start),
        .alu_in_sel_a(alu_in_sel_a),
        .alu_in_sel_b(alu_in_sel_b),
        .immediate_data(immediate_data),
        .alu_busy(alu_busy),
        .alu_done(alu_done),
        .alu_out(alu_out),
        .reg_A(reg_A), .reg_F(reg_F),
        .reg_B(reg_B), .reg_C(reg_C),
        .reg_D(reg_D), .reg_E(reg_E),
        .reg_H(reg_H), .reg_L(reg_L),
        .reg_A_prime(reg_A_prime), .reg_F_prime(reg_F_prime),
        .reg_B_prime(reg_B_prime), .reg_C_prime(reg_C_prime),
        .reg_D_prime(reg_D_prime), .reg_E_prime(reg_E_prime),
        .reg_H_prime(reg_H_prime), .reg_L_prime(reg_L_prime)
    );

    // Clock generation (50 MHz)
    always #10 clk = ~clk;

    // Helper task to write a register using non-blocking assignments
    task write_register(input [2:0] select, input [7:0] data);
        begin
            @(posedge clk);
            reg_sel <= select;
            reg_write_data <= data;
            reg_write_en <= 1'b1;
            @(posedge clk);
            reg_write_en <= 1'b0;
        end
    endtask

    initial begin
        // Set up VCD dumping
        $dumpfile("simulation.vcd");
        $dumpvars(0, tb_z80);
        
        // Initialize signals
        clk = 1'b0;
        rst_n = 1'b0;
        exx = 1'b0;
        ex_af = 1'b0;
        reg_sel = 3'd0;
        reg_write_en = 1'b0;
        reg_write_data = 8'd0;
        alu_op = 3'd0;
        alu_start = 1'b0;
        alu_in_sel_a = 2'd0;
        alu_in_sel_b = 2'd0;
        immediate_data = 8'd0;

        #40;
        rst_n = 1'b1;
        #20;
        
        $display("[Time %0t] --- STEP 1: Load Main Registers ---", $time);
        write_register(3'd0, 8'hAA); // A
        write_register(3'd7, 8'hC0); // F (flags)
        write_register(3'd1, 8'h11); // B
        write_register(3'd2, 8'h22); // C
        write_register(3'd3, 8'h33); // D
        write_register(3'd4, 8'h44); // E
        write_register(3'd5, 8'h55); // H
        write_register(3'd6, 8'h66); // L
        
        #20;
        // Verify values are loaded
        if (reg_A == 8'hAA && reg_B == 8'h11 && reg_C == 8'h22 && reg_D == 8'h33 && reg_E == 8'h44 && reg_H == 8'h55 && reg_L == 8'h66 && reg_F == 8'hC0) begin
            $display("SUCCESS: Main registers loaded correctly!");
        end else begin
            $display("FAIL: Main registers did not load correctly! A=%h, B=%h, C=%h, D=%h, E=%h, H=%h, L=%h, F=%h", reg_A, reg_B, reg_C, reg_D, reg_E, reg_H, reg_L, reg_F);
            $finish;
        end

        $display("[Time %0t] --- STEP 2: Fire EXX Instruction ---", $time);
        @(posedge clk);
        exx <= 1'b1;
        @(posedge clk);
        exx <= 1'b0;
        #20;

        // Verify general purpose registers are swapped (should be 8'h00)
        // Accumulator and flags should NOT be swapped
        if (reg_A == 8'hAA && reg_F == 8'hC0 && reg_B == 8'h00 && reg_C == 8'h00 && reg_D == 8'h00 && reg_E == 8'h00 && reg_H == 8'h00 && reg_L == 8'h00) begin
            $display("SUCCESS: EXX register exchange completed! Active registers cleared to shadow defaults.");
        end else begin
            $display("FAIL: EXX register exchange failed! A=%h, F=%h, B=%h, C=%h, D=%h, E=%h, H=%h, L=%h", reg_A, reg_F, reg_B, reg_C, reg_D, reg_E, reg_H, reg_L);
            $finish;
        end

        // Verify inactive (shadow) registers hold the main set
        if (reg_B_prime == 8'h11 && reg_C_prime == 8'h22 && reg_D_prime == 8'h33 && reg_E_prime == 8'h44 && reg_H_prime == 8'h55 && reg_L_prime == 8'h66) begin
            $display("SUCCESS: Inactive shadow registers hold primary values correctly!");
        end else begin
            $display("FAIL: Shadow registers corrupted! B'=%h, C'=%h, D'=%h, E'=%h, H'=%h, L'=%h", reg_B_prime, reg_C_prime, reg_D_prime, reg_E_prime, reg_H_prime, reg_L_prime);
            $finish;
        end

        $display("[Time %0t] --- STEP 3: Modify Shadow General Purpose Registers ---", $time);
        write_register(3'd1, 8'h88); // B (shadow)
        write_register(3'd2, 8'h99); // C (shadow)
        write_register(3'd3, 8'hBB); // D (shadow)
        write_register(3'd4, 8'hCC); // E (shadow)
        write_register(3'd5, 8'hDD); // H (shadow)
        write_register(3'd6, 8'hEE); // L (shadow)
        #20;

        // Verify modifications inside shadow registers
        if (reg_B == 8'h88 && reg_C == 8'h99 && reg_D == 8'hBB && reg_E == 8'hCC && reg_H == 8'hDD && reg_L == 8'hEE) begin
            $display("SUCCESS: Shadow general purpose registers written successfully!");
        end else begin
            $display("FAIL: Shadow register write failed!");
            $finish;
        end

        // Verify primary registers (in shadow outputs) remain untouched (isolated)
        if (reg_B_prime == 8'h11 && reg_C_prime == 8'h22 && reg_D_prime == 8'h33 && reg_E_prime == 8'h44 && reg_H_prime == 8'h55 && reg_L_prime == 8'h66) begin
            $display("SUCCESS: Isolation verified! Primary register bank is safe and glitch-free.");
        end else begin
            $display("FAIL: Leakage! Primary registers corrupted during shadow modifications.");
            $finish;
        end

        $display("[Time %0t] --- STEP 4: Fire EX_AF Instruction ---", $time);
        @(posedge clk);
        ex_af <= 1'b1;
        @(posedge clk);
        ex_af <= 1'b0;
        #20;

        // Verify AF are swapped (A, F should be 00)
        // GP registers should not change (should remain shadow set)
        if (reg_A == 8'h00 && reg_F == 8'h00 && reg_B == 8'h88 && reg_C == 8'h99 && reg_D == 8'hBB && reg_E == 8'hCC && reg_H == 8'hDD && reg_L == 8'hEE) begin
            $display("SUCCESS: EX_AF register exchange completed! Active A & F cleared to defaults.");
        end else begin
            $display("FAIL: EX_AF register exchange failed! A=%h, F=%h", reg_A, reg_F);
            $finish;
        end

        // Verify shadow A, F hold primary values
        if (reg_A_prime == 8'hAA && reg_F_prime == 8'hC0) begin
            $display("SUCCESS: Inactive shadow AF registers hold primary AF values correctly!");
        end else begin
            $display("FAIL: Shadow AF values corrupted! A'=%h, F'=%h", reg_A_prime, reg_F_prime);
            $finish;
        end

        $display("[Time %0t] --- STEP 5: Run 8-bit Addition on 4-bit Cycling ALU ---", $time);
        // Load test operands: A = 0x35, B = 0x26
        // Output should be A = 0x5B (no carry, positive)
        write_register(3'd0, 8'h35); // A (active)
        write_register(3'd1, 8'h26); // B (active)
        #20;
        
        // Select ADD operation (alu_op = 0)
        // Sel_a = 0 (use A register)
        // Sel_b = 0 (use register selected by reg_sel = 1 (B))
        alu_op <= 3'd0; 
        alu_in_sel_a <= 2'd0;
        alu_in_sel_b <= 2'd0;
        reg_sel <= 3'd1; // select B
        
        @(posedge clk);
        alu_start <= 1'b1;
        @(posedge clk);
        alu_start <= 1'b0;
        
        // Wait for ALU cycling to complete (takes 2 cycles + writeback)
        @(negedge alu_busy);
        #10;
        
        // Verify final results
        if (reg_A == 8'h5B) begin
            $display("SUCCESS: 8-bit Addition on 4-bit physical core succeeded! A=%h (Expected: 5B)", reg_A);
            $display("ALU Flags output: S=%b, Z=%b, H=%b, V=%b, N=%b, C=%b (F=%h)", reg_F[7], reg_F[6], reg_F[4], reg_F[2], reg_F[1], reg_F[0], reg_F);
        end else begin
            $display("FAIL: ALU addition failed! A=%h (Expected: 5B)", reg_A);
            $finish;
        end

        $display("[Time %0t] --- STEP 6: Restore Original Registers ---", $time);
        @(posedge clk);
        exx <= 1'b1;
        ex_af <= 1'b1;
        @(posedge clk);
        exx <= 1'b0;
        ex_af <= 1'b0;
        #20;

        // Verify primary registers are restored
        if (reg_A == 8'hAA && reg_F == 8'hC0 && reg_B == 8'h11 && reg_C == 8'h22 && reg_D == 8'h33 && reg_E == 8'h44 && reg_H == 8'h55 && reg_L == 8'h66) begin
            $display("SUCCESS: Original primary registers successfully restored and fully isolated!");
            $display("==================================================================");
            $display("  ALL REGISTER BANKING & PHYSICAL ALU VERIFICATION TESTS PASSED!");
            $display("==================================================================");
        end else begin
            $display("FAIL: Restoration failed! A=%h, F=%h, B=%h, C=%h, D=%h, E=%h, H=%h, L=%h", reg_A, reg_F, reg_B, reg_C, reg_D, reg_E, reg_H, reg_L);
            $finish;
        end

        #40;
        $finish;
    end

endmodule
