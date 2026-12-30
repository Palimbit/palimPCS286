// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Avalon host/ratio oracle, no vendor IP.
`timescale 1ns/1ps
module mister_pll_control_tb;
 reg clk=0;always #10 clk=~clk;
 reg reset_n=0,select_28=0,force_busy=0,force_unlock=0;integer badc=0;
 wire write,ready,fault,active_28,recovery_reset,released;wire [5:0] address;wire [31:0] writedata;
 integer cycle=0,busy=4,word_index=0,transactions=0,all_transactions=0;
 wire waitrequest=force_busy||busy!=0||(cycle%5==1)||(cycle%5==2);
 wire pll_locked=busy==0&&!force_unlock;
 pcs286_mister_pll_control #(.TIMEOUT_CYCLES(2000)) dut(.*);
 reg expected_28=0,stalled=0;reg [37:0] stalled_word=0;
 reg [31:0] c=0;real frequency,expected;integer recoveries=0;reg was_recovering=0;
 always @(posedge clk)begin
  cycle<=cycle+1;
  was_recovering<=recovery_reset;
  if(recovery_reset&&!was_recovering)recoveries<=recoveries+1;
  if(recovery_reset&&ready)$fatal(1,"Ready during peripheral recovery reset");
  if(!reset_n||recovery_reset)begin busy<=4;word_index<=0;transactions<=0;stalled<=0;end
  else begin
   if(busy>0)busy<=busy-1;
   if(stalled&&write&&{address,writedata}!==stalled_word)$fatal(1,"Avalon word changed while stalled");
   stalled<=write&&waitrequest;stalled_word<={address,writedata};
   if(write&&!waitrequest)begin
    case(word_index)
     0:begin if(address!=0||writedata!=0)$fatal(1,"Expected waitrequest mode");expected_28=select_28;end
     1:begin if(address!=5)$fatal(1,"Expected output counter 0");c=writedata^(badc?32'h101:0);end
     2:begin
      if(address!=2)$fatal(1,"Expected START after complete tuple");
      // Counter 0, not bypassed, even division: the fixed loop is 50*145/8 MHz.
      if(c[31:16]!=0||c[15:8]!=c[7:0])$fatal(1,"C counter flags");
      frequency=50.0*145.0/8.0/real'(c[15:8]+c[7:0]);
      // 28.322 MHz crystal: /32 = 28.3203125 MHz; 25.175 MHz crystal: /36.
      expected=expected_28?28.3203125:50.0*145.0/(8.0*36.0);
      if(frequency-expected>0.000001||expected-frequency>0.000001)$fatal(1,"Wrong PLL frequency %f",frequency);
      busy<=20;transactions<=transactions+1;all_transactions<=all_transactions+1;
     end
     default:$fatal(1,"Too many management words");
    endcase
    word_index<=word_index==2?0:word_index+1;
   end
  end
 end
 task wait_ready(input bit mode);
  integer budget;
  budget=1000;
  while((!ready||active_28!=mode)&&budget>0)begin @(negedge clk);budget--;end
  if(budget==0||fault)$fatal(1,"Configuration did not complete");
 endtask
 initial begin
  if($value$plusargs("badc=%d",badc))begin end
  repeat(4)@(negedge clk);force_unlock=1;reset_n=1;
  repeat(2200)@(negedge clk);
  if(!fault||ready||recoveries<1)$fatal(1,"Late initial lock did not trigger bounded recovery");
  force_unlock=0;wait_ready(0);
  select_28=1;repeat(4)@(negedge clk);wait_ready(1);
  select_28=0;wait(write&&address==5);@(negedge clk);select_28=1;
  repeat(4)@(negedge clk);wait_ready(1);
  if(transactions!=4)$fatal(1,"Mid-transaction request was lost/cancelled");
  select_28=0;wait(write&&address==5);@(negedge clk);reset_n=0;
  repeat(4)@(negedge clk);select_28=1;reset_n=1;wait_ready(1);
  force_busy=1;select_28=0;
  repeat(4500)@(negedge clk);
  if(!fault||ready)$fatal(1,"Stuck interface did not fail boundedly");
  if(recoveries<3)$fatal(1,"Persistent fault did not cause repeated peripheral resets");
  force_busy=0;wait_ready(0);
  if(fault)$fatal(1,"Recovered interface still reports active fault");
  force_unlock=1;repeat(2200)@(negedge clk);
  if(!fault||ready||recoveries<4)$fatal(1,"Lost lock while idle did not trigger recovery");
  force_unlock=0;wait_ready(0);
  force_busy=1;select_28=1;wait(recovery_reset);@(negedge clk);
  reset_n=0;force_busy=0;select_28=0;repeat(4)@(negedge clk);reset_n=1;wait_ready(0);
  if(all_transactions<6)$fatal(1,"Insufficient configurations");
  $display("PASS PLL host: both rates, stalling, queued mode change, partial reset, late lock, persistent fault, automatic retry, lost-lock recovery; tuples=%0d resets=%0d",all_transactions,recoveries);$finish;
 end
 initial begin #500000;$fatal(1,"PLL host watchdog");end
endmodule
