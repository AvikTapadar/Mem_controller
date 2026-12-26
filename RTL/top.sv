`timescale 1ns / 1ps
import mem_ctrl_pkg::*;

module top #(  
    parameter ROW_WIDTH = 14,
    parameter COL_WIDTH = 8
)(
    input logic clk,
    input logic rst_n,

    input logic [ADDR_WIDTH-1:0] awaddr,
    input logic awvalid,
    output logic awready,
    input logic [DATA_WIDTH-1:0] wdata,
    input logic [STRB_WIDTH-1:0] wstrb,
    input logic wvalid,
    output logic wready,
    output logic [1:0] bresp,
    output logic bvalid,
    input logic bready,
    input logic [ADDR_WIDTH-1:0] araddr,
    input logic arvalid,
    output logic arready,
    output logic [DATA_WIDTH-1:0] rdata,
    output logic [1:0] rresp,
    output logic rvalid,
    input logic rready,

    output logic [2:0] o_dram_cmd,
    output logic [ROW_WIDTH-1:0] o_dram_addr,
    output logic [DATA_WIDTH-1:0] o_dram_wdata,
    input  logic [DATA_WIDTH-1:0] i_dram_rdata
);

    logic axi_rd_valid, axi_rd_ready;
    logic [ADDR_WIDTH-1:0] axi_rd_addr;
    logic axi_wr_valid, axi_wr_ready;
    logic [ADDR_WIDTH-1:0] axi_wr_addr;
    logic [DATA_WIDTH-1:0] axi_wr_data;

    logic pb_hit;
    logic [DATA_WIDTH-1:0] pb_data;
    logic pb_fill_valid;
    logic [ADDR_WIDTH-1:0] pb_fill_addr;

    logic pref_req_valid, pref_req_ready;
    logic [ADDR_WIDTH-1:0] pref_req_addr;

    logic fsm_req_valid, fsm_req_ready, fsm_req_is_write;
    logic [ADDR_WIDTH-1:0] fsm_req_addr;
    logic [DATA_WIDTH-1:0] fsm_req_data;

    logic fsm_resp_valid;
    logic [DATA_WIDTH-1:0] fsm_resp_data;

    logic arb_rd_ready, arb_wr_ready;

    logic in_flight_is_pref;
    logic [ADDR_WIDTH-1:0] in_flight_addr;

    logic rd_busy, r_vld;
    logic [DATA_WIDTH-1:0] r_data;
    logic wr_busy, b_vld;

    // Read pipeline: stage 1 = buffer lookup, stage 2 = hit response / arbiter
    logic ar_pend;
    logic [ADDR_WIDTH-1:0] ar_addr_q;
    logic s2_valid, s2_hit;
    logic [ADDR_WIDTH-1:0] s2_addr;
    logic [DATA_WIDTH-1:0] s2_data;

    // Write staging register
    logic wr_pend;
    logic [ADDR_WIDTH-1:0] wr_addr_q;
    logic [DATA_WIDTH-1:0] wr_data_q;

    // Ready signals depend only on registers
    assign axi_rd_ready = !rd_busy;
    assign axi_wr_ready = !wr_busy;

    wire ar_fire = axi_rd_valid && axi_rd_ready;
    wire s2_done = s2_valid && (s2_hit || arb_rd_ready);
    wire wr_fire = axi_wr_valid && axi_wr_ready;   // write accepted into staging reg
    wire wr_go   = wr_pend && arb_wr_ready;        // write dispatched to the DRAM FSM

    AXI_lite_slave u_axi_slave (
        .aclk               (clk),
        .aresetn            (rst_n),
        .awaddr             (awaddr),
        .awvalid            (awvalid),
        .awready            (awready),
        .wdata              (wdata),
        .wstrb              (wstrb),
        .wvalid             (wvalid),
        .wready             (wready),
        .bresp              (bresp),
        .bvalid             (bvalid),
        .bready             (bready),
        .araddr             (araddr),
        .arvalid            (arvalid),
        .arready            (arready),
        .rdata              (rdata),
        .rresp              (rresp),
        .rvalid             (rvalid),
        .rready             (rready),
        
        .o_read_req_valid   (axi_rd_valid),
        .o_read_req_addr    (axi_rd_addr),
        .i_read_req_ready   (axi_rd_ready),
        .i_read_resp_valid  (r_vld),
        .i_read_resp_data   (r_data),
        .o_read_resp_ready  (),
        
        .o_write_req_valid  (axi_wr_valid),
        .o_write_req_addr   (axi_wr_addr),
        .o_write_req_data   (axi_wr_data),
        .o_write_req_strb   (), 
        .i_write_req_ready  (axi_wr_ready),
        .i_write_resp_valid (b_vld),
        .o_write_resp_ready ()
    );

    stride_prefetcher u_stride_engine (
        .clk                (clk),
        .rst_n              (rst_n),
        .addr_in            (s2_addr),
        .valid_in           (s2_done), 
        .prefetch_addr_out  (pref_req_addr),
        .valid_out          (pref_req_valid),
        .prefetch_ready     (pref_req_ready)
    );

    prefetch_buffer u_pb (
        .clk                (clk),
        .rst_n              (rst_n),
        .i_lookup_valid     (ar_pend),
        .i_lookup_addr      (ar_addr_q),
        .o_lookup_hit       (pb_hit),
        .o_lookup_data      (pb_data),
        .i_fill_valid       (pb_fill_valid),
        .i_fill_addr        (pb_fill_addr),
        .i_fill_data        (fsm_resp_data),
        .i_inval_valid      (wr_go),
        .i_inval_addr       (wr_addr_q)
    );

    dram_fsm #(
        .TRCD(4), .TCAS(4), .TRP(4),
        .ROW_WIDTH(ROW_WIDTH), .COL_WIDTH(COL_WIDTH)
    ) u_dram_fsm (
        .clk                (clk),
        .rst_n              (rst_n),
        .i_req_valid        (fsm_req_valid),
        .i_req_is_write     (fsm_req_is_write),
        .i_req_addr         (fsm_req_addr),
        .i_req_data         (fsm_req_data),
        .o_req_ready        (fsm_req_ready),
        
        .o_dram_cmd         (o_dram_cmd),
        .o_dram_addr        (o_dram_addr),
        .o_dram_wdata       (o_dram_wdata),
        .i_dram_rdata       (i_dram_rdata),
        
        .o_resp_valid       (fsm_resp_valid),
        .o_resp_data        (fsm_resp_data)
    );

    fr_fcfs_arbiter #(
        .ROW_WIDTH(ROW_WIDTH), .COL_WIDTH(COL_WIDTH)
    ) u_arbiter (
        .clk                (clk),
        .rst_n              (rst_n),
        .i_read_valid       (s2_valid && !s2_hit), 
        .i_read_addr        (s2_addr),
        .o_read_ready       (arb_rd_ready),
        
        .i_write_valid      (wr_pend),
        .i_write_addr       (wr_addr_q),
        .i_write_data       (wr_data_q),
        .o_write_ready      (arb_wr_ready),
        
        .i_prefetch_valid   (pref_req_valid),
        .i_prefetch_addr    (pref_req_addr),
        .o_prefetch_ready   (pref_req_ready),
        
        .o_fsm_valid        (fsm_req_valid),
        .o_fsm_addr         (fsm_req_addr),
        .i_fsm_ready        (fsm_req_ready),
        .o_fsm_is_write     (fsm_req_is_write),
        .o_fsm_data         (fsm_req_data)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            in_flight_is_pref <= 1'b0;
            in_flight_addr    <= '0;
        end else if (fsm_req_valid && fsm_req_ready && !fsm_req_is_write) begin
            in_flight_is_pref <= pref_req_ready;
            in_flight_addr    <= fsm_req_addr;
        end
    end

    // Drop a prefetch fill if a demand write to the same address is dispatched in the same cycle
    wire pref_addr_written = wr_go && (wr_addr_q == in_flight_addr);
    assign pb_fill_valid = fsm_resp_valid && in_flight_is_pref && !pref_addr_written;
    assign pb_fill_addr  = in_flight_addr;

    // Read pipeline registers
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ar_pend   <= 1'b0;
            ar_addr_q <= '0;
            s2_valid  <= 1'b0;
            s2_hit    <= 1'b0;
            s2_addr   <= '0;
            s2_data   <= '0;
        end else begin
            // stage 1: one cycle for the buffer lookup
            if (ar_fire) begin
                ar_pend   <= 1'b1;
                ar_addr_q <= axi_rd_addr;
            end else begin
                ar_pend   <= 1'b0;
            end

            // stage 2: register lookup result, hold until response or dispatch
            if (ar_pend) begin
                s2_valid <= 1'b1;
                s2_hit   <= pb_hit;
                s2_data  <= pb_data;
                s2_addr  <= ar_addr_q;
            end else if (s2_done) begin
                s2_valid <= 1'b0;
            end
        end
    end

    // Write staging register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_pend   <= 1'b0;
            wr_addr_q <= '0;
            wr_data_q <= '0;
        end else begin
            if (wr_fire) begin
                wr_pend   <= 1'b1;
                wr_addr_q <= axi_wr_addr;
                wr_data_q <= axi_wr_data;
            end else if (wr_go) begin
                wr_pend   <= 1'b0;
            end
        end
    end

    // AXI R / B holding registers
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_busy <= 1'b0;
            r_vld   <= 1'b0;
            r_data  <= '0;
            wr_busy <= 1'b0;
            b_vld   <= 1'b0;
        end else begin
            if (ar_fire) rd_busy <= 1'b1;

            if (s2_done && s2_hit) begin
                r_vld  <= 1'b1;
                r_data <= s2_data;
            end else if (fsm_resp_valid && !in_flight_is_pref) begin
                r_vld  <= 1'b1;
                r_data <= fsm_resp_data;
            end

            if (r_vld && rready) begin
                r_vld   <= 1'b0;
                rd_busy <= 1'b0;
            end

            if (wr_fire) wr_busy <= 1'b1;
            if (wr_go)   b_vld   <= 1'b1;   // respond only once the write reached the DRAM FSM

            if (b_vld && bready) begin
                b_vld   <= 1'b0;
                wr_busy <= 1'b0;
            end
        end
    end
endmodule