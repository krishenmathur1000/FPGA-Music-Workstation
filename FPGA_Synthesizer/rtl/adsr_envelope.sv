module adsr_envelope #(
    parameter logic [15:0] ATTACK_STEP = 16'd64,
    parameter logic [15:0] DECAY_STEP = 16'd16,
    parameter logic [15:0] SUSTAIN_LEVEL = 16'd16384,
    parameter logic [15:0] RELEASE_STEP = 16'd16
)(
    input logic clk,
    input logic rst,
    input logic sample_en,
    input logic gate,
    output logic [15:0] gain
);

    localparam logic [15:0] UNITY = 16'd32768;

    typedef enum logic [2:0]{
        IDLE,
        ATTACK,
        DECAY,
        SUSTAIN,
        RELEASE
    } state_t;

    state_t state;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            gain <= 16'd0;
        end
        else if(sample_en) begin 
            case (state)

                IDLE: begin
                    gain <= 16'd0;
                    if(gate)
                        state <= ATTACK;
                end

                ATTACK: begin
                    if (!gate)
                        state <= RELEASE;
                        else if ({1'b0, gain} +
                        {1'b0, ATTACK_STEP} >= {1'b0, UNITY}) begin
                            gain <= UNITY;
                            state <= DECAY;
                        end
                        else begin
                            gain <= gain + ATTACK_STEP;
                        end
                end

                        DECAY: begin
                            if(!gate)
                                state <= RELEASE;
                                else if (gain <= SUSTAIN_LEVEL || gain - SUSTAIN_LEVEL <= DECAY_STEP) begin
                                    gain <= SUSTAIN_LEVEL;
                                    state <= SUSTAIN;
                                end
                                else
                                gain <= gain - DECAY_STEP;
                        end

                        SUSTAIN: begin
                            gain <= SUSTAIN_LEVEL;
                            if(!gate)
                                state <= RELEASE;
                        end

                        RELEASE: begin
                            if(gate)
                                state <= ATTACK;
                            else if (gain <= RELEASE_STEP) begin
                                gain <= 16'd0;
                                state <= IDLE;
                            end
                            else
                                gain <= gain - RELEASE_STEP;
                        end

                        default: begin
                            state <= IDLE;
                            gain <= 16'd0;
                        end
                    endcase
                end
            end
endmodule
                        