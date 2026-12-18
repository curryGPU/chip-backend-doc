module two_stage_x1_x1 (input a, output y);
  wire n1;
  INV_X1 u1 (.A(a), .ZN(n1));
  INV_X1 u2 (.A(n1), .ZN(y));
endmodule

module two_stage_x1_x8 (input a, output y);
  wire n1;
  INV_X1 u1 (.A(a), .ZN(n1));
  INV_X8 u2 (.A(n1), .ZN(y));
endmodule

module two_stage_x1_x16 (input a, output y);
  wire n1;
  INV_X1 u1 (.A(a), .ZN(n1));
  INV_X16 u2 (.A(n1), .ZN(y));
endmodule

module two_stage_x2_x8 (input a, output y);
  wire n1;
  INV_X2 u1 (.A(a), .ZN(n1));
  INV_X8 u2 (.A(n1), .ZN(y));
endmodule

module two_stage_x4_x8 (input a, output y);
  wire n1;
  INV_X4 u1 (.A(a), .ZN(n1));
  INV_X8 u2 (.A(n1), .ZN(y));
endmodule
