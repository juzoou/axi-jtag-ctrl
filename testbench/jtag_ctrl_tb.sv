`timescale 1ns / 1ps

module jtag_ctrl_tb();

    localparam int DATA_WIDTH   = 32;
    localparam int MAX_BYTES    = 1500;
    localparam int MAX_CLK_DIV  = 100;
    localparam real CLK_PERIOD = 10;

    logic s_axi_aclk;
    logic s_axi_aresetn;

    axi4lite_if #(
        .ADDR_WIDTH(12),
        .DATA_WIDTH(32)
    ) s_axi (s_axi_aclk);

    logic tdi, tms, tck;
    logic tdo;

    typedef logic [11:0] laddr_t;
    enum laddr_t {
        C_CTRL_REG = 'h000,
        C_STAT_REG = 'h004,
        C_CMD_REG = 'h008,
        C_DATA_REG = 'h100
    } Regs_t;

    typedef struct packed {
        logic [$clog2(MAX_CLK_DIV) - 1: 0] scaler;
        logic enable;
        logic reset;
    } reg_ctrl_t;

    typedef struct packed {
        logic cmd_ready;
        logic tx_ready;
        logic transmit;
        logic done;
        logic instant_tdo;
        logic tdo_valid;
    } reg_stat_t;

    logic irq;

    axi_jtag_mst #(
    ) DUT (
        .s_axi_aclk   (s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .s_axi        (s_axi),
        .irq          (irq),
        .tck          (tck),
        .tms          (tms),
        .tdi          (tdi),
        .tdo          (tdo)
    );

    // packets & mailboxes
    localparam MAX_WORD_CNT = MAX_BYTES / (DATA_WIDTH / 8);

    class packet;
        rand jtag_pkg::jtag_cmd cmd;
        logic [MAX_WORD_CNT - 1: 0] [DATA_WIDTH - 1:0] data;  
        logic [MAX_WORD_CNT - 1: 0] [DATA_WIDTH - 1:0] tdo_exp;

        constraint c_cmd_dist {
            cmd.cmd dist {
                jtag_pkg::TMS         := 4,
                jtag_pkg::TMS_TDI     := 4,
                jtag_pkg::TDI         := 3,
                jtag_pkg::CLOCK       := 1,
                jtag_pkg::SET_TDI_TMS := 1
            };
        }

        constraint c_size {
            if (cmd.cmd == jtag_pkg::SET_TDI_TMS){
                cmd.size == 0;
            }
            else{
                cmd.size inside {[1 : MAX_BYTES * 8 / 4]};
                cmd.size dist {
                      1                            := 2
                    , 32                           := 3
                    , 33                           := 2
                    , [2:31]                       := 4
                    , [34: MAX_BYTES * 8 / 4]      := 3
                };
            }
        }

        constraint c_en_tdo {
            if (cmd.cmd inside {jtag_pkg::TDI, jtag_pkg::TMS_TDI}) {
                cmd.en_tdo == 1;
            } else {
                cmd.en_tdo == 0;
            }
        }

        function void post_randomize();
            for (int i = 0; i < MAX_WORD_CNT; i++) begin
                data[i]    = $urandom();
                tdo_exp[i] = $urandom();
            end            
        endfunction
    
    endclass

    class packet_out;
        logic [MAX_BYTES * 8 - 1: 0] tdi;
        logic [MAX_BYTES * 8 - 1: 0] tms;
        logic [MAX_WORD_CNT - 1: 0] [DATA_WIDTH - 1:0] tdo;  
    endclass

    class tdo_task;
        packet_out pkt;
        int tdo_word_cnt;
        bit mon_done = 0;
    endclass

    mailbox#(packet) gen2drv = new(1);
    mailbox#(packet) in_mbx = new();
    mailbox#(packet_out) out_mbx = new();

    mailbox#(tdo_task) tdo_q_mbx = new();


    mailbox#(packet) slv_active_mbx = new();


    mailbox#(packet) gen2slv = new(); 

    //common 

    task automatic write32(input logic [11:0] addr, input logic [31:0] data);
        @(posedge s_axi_aclk);
        s_axi.awaddr  <= addr;
        s_axi.awvalid <= 1;
        s_axi.wdata   <= data;
        s_axi.wvalid  <= 1;
        s_axi.bready  <= 1;
        @(posedge s_axi_aclk);
        while (!s_axi.awready) @(posedge s_axi_aclk);
        while (!s_axi.wready)  @(posedge s_axi_aclk);
        s_axi.awvalid <= 0;
        s_axi.wvalid  <= 0;
        while (!s_axi.bvalid)  @(posedge s_axi_aclk);
        s_axi.bready <= 0;
    endtask

    semaphore axi_rd_sem = new(1);

    task automatic read32(input logic [11:0] addr, output logic [31:0] data);
        axi_rd_sem.get(1);
        @(posedge s_axi_aclk);
        s_axi.araddr  <= addr;
        s_axi.arvalid <= 1;
        s_axi.rready  <= 1;
        @(posedge s_axi_aclk);
        while (!s_axi.arready) @(posedge s_axi_aclk);
        s_axi.arvalid <= 0;
        while (!s_axi.rvalid)  @(posedge s_axi_aclk);
        data = s_axi.rdata;
        s_axi.rready <= 0;
        axi_rd_sem.put(1);
    endtask

    task reset();
        s_axi_aresetn <= 0;
        #(10 * CLK_PERIOD); 
        s_axi_aresetn <= 1;
    endtask

    task timeout(int timeout_cycles = 100000);
        repeat(timeout_cycles) @(posedge s_axi_aclk);
        $error("Test timeout!");
        $stop();
    endtask

    /// classes 
    class master_gen #(int DATA_WIDTH = 32);
        int pkt_amount = 7;

        virtual task run();
            repeat(pkt_amount) begin
                gen_master();
            end
        endtask

        virtual task gen_master();
            packet p = create_packet();
            if (!p.randomize()) begin
                $fatal(1, "Packet randomization failed!");
            end

            gen2drv.put(p);
            in_mbx.put(p);
            gen2slv.put(p);
        endtask

        virtual function packet create_packet();
            packet p;
            p = new();
            return p;
        endfunction


    endclass


    class master;
        int gen_pkt_amount;
        int gen_size_min;
        int gen_size_max;

        int scaler;
        
        master_gen gen;
        reg_ctrl_t ctrl;

        function new();
            gen = new();
        endfunction

        virtual function void build();
            gen.pkt_amount = gen_pkt_amount;
        endfunction

        virtual task run();
            set_scaler(scaler);
            dut_enable();
            fork
                gen.run();
                do_master_drive();
            join_none
            // dut_disable();
        endtask

        virtual task set_scaler(int scaler);
            ctrl.scaler = scaler;       
        endtask

        virtual task dut_enable();
            ctrl.enable = 1;
            ctrl.reset = 0;

            write32(C_CTRL_REG,  ctrl);
            repeat(10) @(posedge s_axi_aclk);
        endtask

        virtual task dut_disable();
            ctrl.enable = 0;

            write32(C_CTRL_REG, ctrl);
        endtask

        virtual task wait_tx_ready();
            reg_stat_t st;
            do begin
                read32(C_STAT_REG, st);
            end while (!st.tx_ready);
        endtask

        virtual task wait_cmd_ready();
            reg_stat_t st;
            do begin
                read32(C_STAT_REG, st);
            end while (!st.cmd_ready);           
        endtask

        virtual task drive_master(packet p);
            int word_cnt;
            
            int data_size = p.cmd.size;
            jtag_pkg::jtag_cmd cmd_to_send = p.cmd;

            if(p.cmd.cmd == jtag_pkg::TMS_TDI)begin
                data_size = p.cmd.size * 2;
            end

            if (p.cmd.cmd != jtag_pkg::SET_TDI_TMS) begin
                cmd_to_send.size = p.cmd.size - 1;
            end

            word_cnt = (data_size + DATA_WIDTH - 1) / DATA_WIDTH;

            if(p.cmd.cmd != jtag_pkg::CLOCK && p.cmd.cmd != jtag_pkg::SET_TDI_TMS) begin
                for (int i = 0; i < word_cnt; i++) begin
                    wait_tx_ready();
                    write32(C_DATA_REG, p.data[i]);
                end
            end

            wait_cmd_ready();
            write32(C_CMD_REG, cmd_to_send);

        endtask


        virtual task do_master_drive();
            packet p;
            forever begin
                @(posedge s_axi_aclk);

                fork
                    forever begin
                        gen2drv.get(p);
                        drive_master(p);
                    end
                join_none

                wait(~s_axi_aresetn);
                disable fork;
                wait(s_axi_aresetn);
            end

        endtask

    endclass

    task automatic jtag_slave_driver();
        packet p;

        forever begin
                slv_active_mbx.get(p);

            if (!p.cmd.en_tdo || p.cmd.cmd inside {jtag_pkg::CLOCK, jtag_pkg::SET_TDI_TMS}) begin
                tdo <= 1'b0;
                continue;
            end

            tdo <= p.tdo_exp[0] [DATA_WIDTH - 1];
            for (int i = 1; i < p.cmd.size; i++) begin
                automatic int word_idx = i / DATA_WIDTH;
                automatic int bit_idx  = DATA_WIDTH - 1 - (i % DATA_WIDTH);
                @(negedge tck);
                tdo <= p.tdo_exp[word_idx][bit_idx];
            end
            @(negedge tck);
            tdo <= 1'b0;
        end
        
    endtask
    

    //monitor

    task automatic cmd_sniffer();
        packet slv_p;
        forever begin
            @(posedge s_axi_aclk);
            if (DUT.jtag_mst.cmd_fifo_dout.tvalid && DUT.jtag_mst.cmd_fifo_dout.tready) begin
                jtag_pkg::jtag_cmd cmd_local = DUT.jtag_mst.fifo_cmd;
                packet_out out_p = new();
                tdo_task task_item = new();

                out_p.tdo = '0;
                task_item.pkt = out_p;

                if (gen2slv.try_get(slv_p)) begin
                    slv_active_mbx.put(slv_p);
                end

                if (cmd_local.en_tdo && !(cmd_local.cmd inside {jtag_pkg::CLOCK, jtag_pkg::SET_TDI_TMS})) begin
                    int real_size = cmd_local.size + 1;
                    task_item.tdo_word_cnt = (real_size + DATA_WIDTH - 1) / DATA_WIDTH;
                end else begin
                    task_item.tdo_word_cnt = 0;
                end
                tdo_q_mbx.put(task_item);

                if (cmd_local.cmd == jtag_pkg::SET_TDI_TMS) begin
                    #1step;
                    out_p.tdi[0] = tdi;
                    out_p.tms[0] = tms;
                end else begin
                    int real_size = cmd_local.size + 1;
                    for (int i = 0; i < real_size; i++) begin
                        @(posedge tck);
                        out_p.tdi[i] = tdi;
                        out_p.tms[i] = tms;
                    end
                end
                task_item.mon_done = 1;
            end
        end
    endtask

    task automatic tdo_reader();
        tdo_task task_item;
        reg_stat_t st;


        forever begin
            tdo_q_mbx.get(task_item);
            for (int i = 0; i < task_item.tdo_word_cnt; i++) begin
                do begin
                    read32(C_STAT_REG, st);
                end while (!st.tdo_valid);

                read32(C_DATA_REG, task_item.pkt.tdo[i]);
            end
                wait (task_item.mon_done == 1);
                out_mbx.put(task_item.pkt);
        end

    endtask

    task do_slave_monitor();
        forever begin
            wait(s_axi_aresetn);
            fork
                tdo_reader();
                cmd_sniffer();
            join_none
            wait(~s_axi_aresetn);
            disable fork;

            begin
                tdo_task dummy;
                while (tdo_q_mbx.try_get(dummy));
            end

        end
    endtask

    task do_slave_driver();
        packet p;
        forever begin
            tdo <= 1'b0;
            wait(s_axi_aresetn);
            fork
                jtag_slave_driver();
            join_none
            wait(~s_axi_aresetn);
            disable fork;

            while (gen2slv.try_get(p));
        end
    endtask


    task slave();
        fork
            do_slave_monitor();
            do_slave_driver();
        join
    endtask


    class test;
        int gen_pkt_amount = 200;
        int timeout_cycles = 5_000_000;
        int err_cnt = 0;

        master m;

        function new();
            m = new();
        endfunction

        virtual function void build();
            m.gen_pkt_amount = gen_pkt_amount;
            m.build();
        endfunction


        virtual task run();
            bit done;
            fork
                m.run();
                slave();   
                error_check(done, gen_pkt_amount);
                timeout(timeout_cycles);      
            join_none
            wait (done);

            $display("\n========================================");
            $display("          SIMULATION SUMMARY            ");
            $display("========================================");
            $display("  Total packets checked : %0d", gen_pkt_amount);
            $display("  Total errors found    : %0d", err_cnt);
            if (err_cnt == 0) begin
                $display("  STATUS                : TEST PASSED!");
            end else begin
                $display("  STATUS                : TEST FAILED!");
            end
            $display("========================================\n");

            $finish();
        endtask

        virtual task error_check(ref bit done, input int pkt_amount = 1);
            do_check(done, pkt_amount);
        endtask

        task automatic do_check(ref bit done, input int pkt_amount = 1);
            int cnt = 0;
            packet in;
            packet_out out;

            forever begin
                wait(s_axi_aresetn);

                fork
                    forever begin
                        in_mbx.get(in);
                        out_mbx.get(out);
                        check(in, out);
                        cnt = cnt + 1;

                        if (cnt == pkt_amount) begin
                            break;
                        end
                    end
                    begin
                        wait(~s_axi_aresetn);
                    end
                join_any

                disable fork;


                if (cnt == pkt_amount) begin
                    done = 1;
                    break;
                end

                while(in_mbx.try_get(in)) cnt = cnt + 1;
            end
        endtask

        task check(packet in, packet_out out);
            int size = in.cmd.size;

            bit ok = 1;

            $display("Packet: cmd = %s, size = %0d, enable_tdo = %0b", in.cmd.cmd.name(), size, in.cmd.en_tdo);

            case (in.cmd.cmd)
                jtag_pkg::TDI: begin
                    for (int i = 0; i < size; i++) begin
                        automatic int word_idx = i / DATA_WIDTH;
                        automatic int bit_idx  = DATA_WIDTH - 1 - (i % DATA_WIDTH);
                        if (in.data[word_idx][bit_idx] !== out.tdi[i]) begin
                            $error("[%0t] TDI mismatch at bit %0d: exp %b, got %b",
                                $time, i, in.data[word_idx][bit_idx], out.tdi[i]);
                            
                            ok = 0;
                            err_cnt++;
                        end
                    end
                end
                jtag_pkg::TMS: begin
                    for (int i = 0; i < size; i++) begin
                        automatic int word_idx = i / DATA_WIDTH;
                        automatic int bit_idx  = DATA_WIDTH - 1 - (i % DATA_WIDTH);
                        if (in.data[word_idx][bit_idx] !== out.tms[i]) begin
                            $error("[%0t] TMS mismatch at bit %0d: exp %b, got %b",
                                $time, i, in.data[word_idx][bit_idx], out.tms[i]);
                            ok = 0;
                            err_cnt++;
                        end
                    end
                end
                jtag_pkg::CLOCK: begin
                    for (int i = 0; i < size; i++) begin
                        if (in.cmd.set_tms !== out.tms[i]) begin
                            $error("[%0t] CLOCK TMS mismatch at bit %0d: exp %b, got %b",
                                $time, i, in.cmd.set_tms, out.tms[i]);
                            ok = 0;
                            err_cnt++;
                        end
                        if (in.cmd.set_tdi !== out.tdi[i]) begin
                            $error("[%0t] CLOCK TDI mismatch at bit %0d: exp %b, got %b",
                                $time, i, in.cmd.set_tdi, out.tdi[i]);
                            ok = 0;
                            err_cnt++;
                        end
                    end
                    
                end

                jtag_pkg::TMS_TDI: begin
                   for (int i = 0; i < size; i++) begin
                        automatic int word_idx_tms = (i * 2) / DATA_WIDTH;
                        automatic int bit_idx_tms  = DATA_WIDTH - 1 - ((i * 2) % DATA_WIDTH);
                        
                        automatic int word_idx_tdi = (i * 2 + 1) / DATA_WIDTH;
                        automatic int bit_idx_tdi  = DATA_WIDTH - 1 - ((i * 2 + 1) % DATA_WIDTH);

                        if (in.data[word_idx_tms][bit_idx_tms] !== out.tms[i]) begin
                            $error("[%0t] TMS_TDI TMS mismatch at cycle %0d: exp %b, got %b",
                                $time, i, in.data[word_idx_tms][bit_idx_tms], out.tms[i]);
                            ok = 0;
                            err_cnt++;
                        end
                        if (in.data[word_idx_tdi][bit_idx_tdi] !== out.tdi[i]) begin
                            $error("[%0t] TMS_TDI TDI mismatch at cycle %0d: exp %b, got %b",
                                $time, i, in.data[word_idx_tdi][bit_idx_tdi], out.tdi[i]);
                            ok = 0;
                            err_cnt++;
                        end 
                   end
                end

                jtag_pkg::SET_TDI_TMS: begin
                    if (out.tms[0] !== in.cmd.set_tms) begin
                        $error("[%0t] SET_TDI_TMS TMS mismatch: exp %b, got %b",
                            $time, in.cmd.set_tms, out.tms[0]);
                        ok = 0;
                        err_cnt++;
                    end
                    if (out.tdi[0] !== in.cmd.set_tdi) begin
                        $error("[%0t] SET_TDI_TMS TDI mismatch: exp %b, got %b",
                            $time, in.cmd.set_tdi, out.tdi[0]);
                        ok = 0;
                        err_cnt++;
                    end
                end

                default:begin
                    $error("Unknown command: %s", in.cmd.cmd.name());
                end
            endcase

            if (in.cmd.en_tdo && !(in.cmd.cmd inside {jtag_pkg::CLOCK, jtag_pkg::SET_TDI_TMS})) begin
                bit tdo_ok = 1;
                int full_words = size / DATA_WIDTH;
                int rem = size % DATA_WIDTH;
                int bit_pos = 0;

                for (int i = 0; i < full_words; i++) begin
                    for (int b = 0; b < DATA_WIDTH; b++) begin
                        if (in.tdo_exp[i][DATA_WIDTH - 1 - b] !== out.tdo[i][b]) begin
                            int global_bit = i * DATA_WIDTH + b;
                            $error("[%0t] %s TDO mismatch bit %0d: exp %b, got %b",
                                $time, in.cmd.cmd.name(), global_bit,
                                in.tdo_exp[i][DATA_WIDTH - 1 - b],
                                out.tdo[i][b]);
                            $error("exp_word: %8h, got_word: %8h", in.tdo_exp[i], out.tdo[i]);
                            tdo_ok = 0;
                            err_cnt++;
                        end
                    end
                end

                if (rem != 0) begin
                    int i = full_words;
                    int start_bit = DATA_WIDTH - rem;

                    for (int b = start_bit; b < DATA_WIDTH; b++) begin
                        int global_bit = i * DATA_WIDTH + bit_pos;

                        if (in.tdo_exp[i][DATA_WIDTH - 1 - bit_pos] !== out.tdo[i][b]) begin
                            $error("[%0t] %s TDO mismatch bit %0d: exp %b, got %b",
                                $time, in.cmd.cmd.name(), global_bit,
                                in.tdo_exp[i][DATA_WIDTH - 1 - bit_pos],
                                out.tdo[i][b]);
                            $error("exp_word: %8h, got_word: %8h", in.tdo_exp[i], out.tdo[i]);
                            tdo_ok = 0;
                            err_cnt++;
                        end
                        bit_pos++;
                    end
                end

                if (tdo_ok) begin
                    $display("[%0t] %s TDO check PASSED", $time, in.cmd.cmd.name());
                end else begin
                    $display("[%0t] %s TDO check FAILED", $time, in.cmd.cmd.name());
                end
            end


            if (ok) begin
                $display("[%0t] %s check PASSED", $time, in.cmd.cmd.name());
            end
            else begin
                $display("[%0t] %s check FAILED", $time, in.cmd.cmd.name());
            end
            
        endtask

    endclass

    // clk gen
    initial begin
        s_axi_aclk <= 0;
        forever #(CLK_PERIOD/2) s_axi_aclk <= ~s_axi_aclk;
    end

    test t;
    initial begin
        t = new();

        s_axi.awaddr  = '0;
        s_axi.awvalid = 0;
        s_axi.wdata   = '0;
        s_axi.wvalid  = 0;
        s_axi.bready  = 0;
        s_axi.araddr  = '0;
        s_axi.arvalid = 0;
        s_axi.rready  = 0;


        fork
            reset();
            begin
                t.build();
                t.run();
            end
        join_none
        
    end


endmodule
