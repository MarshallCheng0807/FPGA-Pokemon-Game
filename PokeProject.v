`default_nettype none

module PokeProject (
	CLOCK_50, KEY, PS2_CLK, PS2_DAT, HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, LEDR, SW, VGA_R, VGA_G, VGA_B,
                VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK
);
	input  wire CLOCK_50;
    input  wire [3:0] KEY;
    input  wire  PS2_CLK, PS2_DAT;
	input wire [9:0] SW;
    output wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    output wire [9:0] LEDR;
    output wire [7:0] VGA_R;
    output wire [7:0] VGA_G;
    output wire [7:0] VGA_B;
    output wire VGA_HS;
    output wire VGA_VS;
    output wire VGA_BLANK_N;
    output wire VGA_SYNC_N;
    output wire VGA_CLK;
    wire reset = ~KEY[0];
    reg [2:0] ps2_clock;
    reg [1:0] ps2_data;
    wire rx_clk = ps2_clock[1];
    wire rx_dat = ps2_data[1];
    wire falling_edge = ps2_clock[2] && !rx_clk;
    wire [7:0] receiver_data;
    reg [7:0] frame_data;
    wire [7:0] scan_code = (receiver_data == 8'h00) ? frame_data : receiver_data; // If key released
    reg [3:0] bit_count;
    reg parity, byte_valid;
    wire [5:0] key_pressed;
    wire [5:0] key_held;

    PS2_Keyboard PS2 (
        .clk(CLOCK_50), .KEY(KEY[0]), .PS2_CLK(rx_clk), .PS2_DAT(rx_dat),
        .parser_data(receiver_data)
    );
    keyparser KP0 (
        .clk(CLOCK_50), .reset(reset), .data(scan_code), .byte_valid(byte_valid),
        .key_pressed(key_pressed), .key_held(key_held)
    );
    always @(posedge CLOCK_50) begin
        if (reset) begin
			parity		 <= 1'b0;
            ps2_clock    <= 3'b111;
            ps2_data     <= 2'b11;
            bit_count    <= 4'd0;
            byte_valid   <= 1'b0;
            frame_data   <= 8'd0;
        end else begin
            ps2_clock    <= {ps2_clock[1:0], PS2_CLK};
            ps2_data     <= {ps2_data[0], PS2_DAT};
            byte_valid   <= 1'b0;
            if (falling_edge) begin
                case (bit_count)
                    0: if (!rx_dat) begin
                        bit_count <= 4'd1;
                        parity <= 1'b0;
                    end
                    10: begin
                        byte_valid <= rx_dat && parity;
                        bit_count <= 4'd0;
                    end
                    default: begin
                        if (bit_count <= 4'd8)
                            frame_data <= {rx_dat, frame_data[7:1]};
                        parity <= parity ^ rx_dat;
                        bit_count <= bit_count + 1'b1;
                    end
                endcase
            end
        end
    end

    wire [4:0] state;
    wire idle, start_battle;
    assign LEDR [4:0] = state;
    wire attack_screen, switch_screen, bag_screen, send_pokemon, player_move, bot_move;
    wire start_calc, apply_changes, replace_bot, player_first, valid_switch;
    wire voluntary_switch, calc_done, fainted, pokemon_left, player_moved, turn_done;
    wire in_battle, player_attacking, use_potion, show_move, show_result;
    wire [5:0] active_move;
    wire [3:0] player_species, bot_species, preview_species;
    wire [8:0] player_hp, opponent_hp, player_max_hp, opponent_max_hp;
    wire [1:0] move_choice;
    wire [23:0] menu_moves;
    
    wire [1:0] last_player_slot, last_bot_slot;
    wire [8:0] last_player_damage, last_bot_damage;
    // Active-low segments a..f show W, A, S, D, Enter, Esc while held. Segment g is off.
    assign HEX0 = {1'b1, ~key_held};
    assign HEX1 = 7'b1111111;

    hex7seg H0 (
        .show_moves(SW[9]),
        .player_slot(last_player_slot), .bot_slot(last_bot_slot),
        .player_damage(last_player_damage), .bot_damage(last_bot_damage),
        .player_tens(HEX5), .player_ones(HEX4), .bot_tens(HEX3), .bot_ones(HEX2)
    );

    wire confirm = key_pressed[4]; // Enter
    wire back    = key_pressed[5]; // Esc

    // Main menu selection: 00 Fight, 01 Pokemon, 10 Bag, 11 Run.
    reg button_row = 1'b0;
    reg button_col = 1'b0;
    wire [1:0] selected_button = {button_row, button_col};

    always @(posedge CLOCK_50) begin
        if (reset || start_battle) begin
            button_row <= 1'b0;
            button_col <= 1'b0;
        end else if (idle) begin
            if (key_pressed[0])
                button_row <= 1'b0; // W: top
            else if (key_pressed[2])
                button_row <= 1'b1; // S: bottom
            if (key_pressed[1])
                button_col <= 1'b0; // A: left
            else if (key_pressed[3])
                button_col <= 1'b1; // D: right
        end
    end

    wire [1:0] cursor = attack_screen ? move_choice : selected_button;
    assign LEDR[9:5] = {bot_species[1:0], player_species[1:0], in_battle};

    VGA_board v_board (
        .CLOCK_50(CLOCK_50), .KEY(KEY), .in_battle(in_battle), .idle(idle),
        .attack_screen(attack_screen), .switch_screen(switch_screen), .bag_screen(bag_screen),
        .cursor(cursor), .active_pkmn(player_species), .active_opp_pkmn(bot_species),
        .pkmn_sel_pkmn(preview_species), .menu_moves(menu_moves),
        .show_move(show_move), .show_result(show_result),
        .player_attacking(player_attacking), .active_move(active_move),
        .active_hp(player_hp), .active_max_hp(player_max_hp),
        .active_opp_hp(opponent_hp), .opp_max_hp(opponent_max_hp),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
        .VGA_BLANK_N(VGA_BLANK_N), .VGA_SYNC_N(VGA_SYNC_N), .VGA_CLK(VGA_CLK)
    );

    battleLogic Battle (
        .clk(CLOCK_50), .reset(reset), .in_battle(in_battle), .idle(idle), .start_battle(start_battle),
        .directions(key_pressed[3:0]), .commit_choice(confirm || back), .use_potion(use_potion),
        .player_species(player_species), .bot_species(bot_species), .preview_species(preview_species),
        .player_current_hp(player_hp), .bot_current_hp(opponent_hp),
        .player_max_hp(player_max_hp), .bot_max_hp(opponent_max_hp),
        .move_choice(move_choice), .menu_moves(menu_moves), .active_move(active_move),
        .last_player_slot(last_player_slot), .last_bot_slot(last_bot_slot),
        .last_player_damage(last_player_damage), .last_bot_damage(last_bot_damage),
        .attack_screen(attack_screen), .switch_screen(switch_screen),
        .send_pokemon(send_pokemon), .player_move(player_move), .bot_move(bot_move),
        .start_calc(start_calc), .apply_changes(apply_changes), .replace_bot(replace_bot),
        .player_first(player_first), .valid_switch(valid_switch),
        .voluntary_switch(voluntary_switch), .player_attacking(player_attacking),
        .calc_done(calc_done), .fainted(fainted), .pokemon_left(pokemon_left),
        .player_moved(player_moved), .turn_done(turn_done)
    );

    gameFSM GFSM (
        .clk(CLOCK_50), .reset(reset), .confirm(confirm), .back(back),
        .selected_button(selected_button), .in_battle(in_battle),
        .confirm_move(confirm), .confirm_switch(confirm && valid_switch),
        .confirm_bag(confirm && player_hp != 0 && player_hp < player_max_hp),
        .bag_screen(bag_screen), .use_potion(use_potion),
        .calc_done(calc_done), .fainted(fainted), .pokemon_left(pokemon_left),
        .player_moved(player_moved), .turn_done(turn_done), .player_first(player_first),
        .voluntary_switch(voluntary_switch), .player_attacking(player_attacking),
        .state(state), .idle(idle), .start_battle(start_battle),
        .show_move(show_move), .show_result(show_result),
        .attack_screen(attack_screen), .switch_screen(switch_screen),
        .send_pokemon(send_pokemon), .player_move(player_move), .bot_move(bot_move),
        .start_calc(start_calc), .apply_changes(apply_changes), .replace_bot(replace_bot)
    );
endmodule

module gameFSM (
    input  wire clk, reset, confirm, back,
    input  wire [1:0] selected_button,
    input  wire confirm_move, confirm_switch, confirm_bag,
    input  wire calc_done, fainted, pokemon_left, player_moved, turn_done,
    input  wire player_first, voluntary_switch, player_attacking,
    output reg  [4:0] state,
    output wire idle, start_battle, attack_screen, switch_screen, send_pokemon,
    output wire player_move, bot_move, start_calc, apply_changes, replace_bot,
    output wire in_battle, bag_screen, use_potion, show_move, show_result
);
    localparam [1:0] Fight_Button = 2'b00, Pokemon_Button = 2'b01,
                     Bag_Button   = 2'b10, Run_Button     = 2'b11;

    localparam Title           = 5'd0;
    localparam Start_Battle    = 5'd1;
    localparam Send_Pokemon    = 5'd2;
    localparam Idle            = 5'd3;
    localparam Attack_Screen   = 5'd4;
    localparam Switch_Screen   = 5'd5;
    localparam Bag_Screen      = 5'd6;
    localparam Player_Move     = 5'd7;
    localparam Bot_Move        = 5'd8;
    localparam Print_Move      = 5'd9;
    localparam Calculate_Move  = 5'd10;
    localparam Apply_Changes   = 5'd11;
    localparam Check_HP        = 5'd12;
    localparam Continue_Turn   = 5'd13;
    localparam Game_Over       = 5'd14;
    localparam Replace_Bot     = 5'd15;
    localparam Show_Move       = 5'd16;

    assign in_battle    = (state != Title);
    assign idle         = (state == Idle);
    assign start_battle = (state == Start_Battle);

    assign bag_screen    = (state == Bag_Screen);
    assign use_potion    = bag_screen && confirm_bag && !back;
    assign attack_screen = (state == Attack_Screen);
    assign switch_screen = (state == Switch_Screen);
    assign send_pokemon  = (state == Send_Pokemon);
    assign player_move   = (state == Player_Move);
    assign bot_move      = (state == Bot_Move);
    assign show_move     = (state == Show_Move);
    assign show_result   = (state == Game_Over);
    assign start_calc    = (state == Print_Move);
    assign apply_changes = (state == Apply_Changes);
    assign replace_bot   = (state == Replace_Bot);

    reg [4:0] next_state;
    always @(posedge clk) begin
        if (reset)
            state <= Title;
        else
            state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)

            Title: begin
                if (confirm) 
                    next_state = Start_Battle;
            end

            Start_Battle: begin
                next_state = Send_Pokemon;
            end

            Send_Pokemon: begin
                next_state = voluntary_switch ? Bot_Move : Idle;
            end

            Idle: begin
                if (confirm) begin
                    case (selected_button)
                        Fight_Button:   next_state = Attack_Screen;
                        Pokemon_Button: next_state = Switch_Screen;
                        Bag_Button:     next_state = Bag_Screen;
                        Run_Button:     next_state = Title;
                    endcase
                end
            end

            Attack_Screen: begin
                if (back)
                    next_state = Idle;
                else if (confirm_move)
                    next_state = player_first ? Player_Move : Bot_Move;
            end

            Switch_Screen: begin
                if (back && voluntary_switch)
                    next_state = Idle;
                else if (confirm_switch)
                    next_state = Send_Pokemon;
            end

            Bag_Screen: begin 
                if (back)
                    next_state = Idle;
                else if (use_potion)
                    next_state = Bot_Move;
            end

            Player_Move: begin
                next_state = Print_Move;
            end

            Bot_Move: begin
                next_state = Print_Move;
            end

            Print_Move: begin
                next_state = Calculate_Move;
            end

            Calculate_Move: begin
                if (calc_done) 
                    next_state = Apply_Changes;
            end

            Apply_Changes: begin
                next_state = Show_Move;
            end

            Show_Move: begin
                if (confirm)
                next_state = Check_HP;
            end

            Check_HP: begin
                if (fainted && !pokemon_left)
                    next_state = Game_Over;
                else if (fainted)
                    next_state = player_attacking ? Replace_Bot : Switch_Screen;
                else if (!turn_done)
                    next_state = Continue_Turn;
                else
                    next_state = Idle;
            end

            Replace_Bot: begin
                next_state = Idle;
            end

            Continue_Turn: begin
                next_state = player_moved ? Bot_Move : Player_Move;
            end

            Game_Over: begin
                if (confirm)
                    next_state = Title;
            end

            default: begin
                next_state = Title;
            end
        endcase
    end
endmodule

module battleLogic (
    input  wire clk, reset, in_battle, idle, start_battle, use_potion, commit_choice,
    input  wire [3:0] directions,
    output wire [3:0] player_species, bot_species, preview_species,
    output wire [8:0] player_current_hp, bot_current_hp, player_max_hp, bot_max_hp,
    output reg  [1:0] move_choice,
    output wire [23:0] menu_moves,
    input  wire attack_screen, switch_screen, send_pokemon, player_move, bot_move,
    input  wire start_calc, apply_changes, replace_bot,
    output wire player_first, valid_switch, voluntary_switch,
    output reg  player_attacking, player_moved,
    output wire calc_done, fainted, pokemon_left, turn_done,
    output reg [1:0] last_player_slot, last_bot_slot,
    output reg [8:0] last_player_damage, last_bot_damage,
    output reg [5:0] active_move
);
    // Pokemon
    localparam [3:0] Charmander = 0, Bulbasaur = 1, Squirtle = 2, Pikachu = 3,
                     Axew = 4, Mew = 5;
    localparam [3:0] Blank_Pokemon = 4'd15;
    localparam [2:0] PARTY_SIZE = 3'd6, LAST_SLOT = PARTY_SIZE - 3'd1;

    // Types
    localparam [3:0] None = 0, Normal = 1, Fire = 2, Water = 3,
                     Grass = 4, Poison = 5, Ground = 6, Electric = 7,
                     Fighting = 8, Dragon = 9, Psychic_Type = 10;

    // Moves
    localparam [5:0] Ember = 0, Scratch = 1, Tackle = 2, Vine_Whip = 3,
                     Razor_Leaf = 4, Water_Gun = 5, Mud_Shot = 6, Growl = 7,
                     Swords_Dance = 8, Tail_Whip = 9, Scary_Face = 10,
                     Thunderbolt = 11, Slam = 12, Psychic = 13, Surf = 14,
                     Dragon_Claw = 15, Slash = 16, Leer = 17, Aura_Sphere = 18, Blank_Move = 19;

    // Stats
    localparam [2:0] Attack_Stat = 0, Defense_Stat = 1, Sp_Attack_Stat = 2,
                     Sp_Defense_Stat = 3, Speed_Stat = 4, Blank_Stat = 5;

    // Define Pokemon Max HP
    function [8:0] max_hp;
        input [3:0] species;
        begin
            case (species)
                Charmander: max_hp = 9'd99;
                Bulbasaur:  max_hp = 9'd105;
                Squirtle:   max_hp = 9'd104;
                Pikachu:    max_hp = 9'd95;
                Axew:       max_hp = 9'd106;
                Mew:        max_hp = 9'd160;
                default:    max_hp = 9'd0;
            endcase
        end
    endfunction

    // Define Pokemon Stats: Attack, Defense, Sp. Attack, Sp. Defense, Speed, Types
    // Stats are BST + 5 (Stats at LV 50, No IV, EV, Natures)
    function [52:0] stats;
        input [3:0] species;
        begin
            case (species)
                Charmander: stats = {9'd57, 9'd48,  9'd65, 9'd55, 9'd70, Fire,   None};
                Bulbasaur:  stats = {9'd54, 9'd54,  9'd70, 9'd70, 9'd50, Grass,  Poison};
                Squirtle:   stats = {9'd53, 9'd70,  9'd55, 9'd69, 9'd48, Water,  None};
                Pikachu:    stats = {9'd60, 9'd45, 9'd55, 9'd55, 9'd95, Electric, None};
                Axew:       stats = {9'd92, 9'd65, 9'd35, 9'd45, 9'd62, Dragon, None};
                Mew:        stats = {9'd105, 9'd105, 9'd105, 9'd105, 9'd105, Psychic_Type, None};
                default:    stats = 53'd0;
            endcase
        end
    endfunction

    // Define the moves each Pokemon has in a specific move slot
    function [5:0] move_at;
        input [3:0] species;
        input [1:0] slot;
        reg [5:0] move0, move1, move2, move3;
        begin
            case (species)
                Charmander: {move0, move1, move2, move3} = {Ember, Scratch, Growl, Swords_Dance};
                Bulbasaur:  {move0, move1, move2, move3} = {Tackle, Vine_Whip, Razor_Leaf, Growl};
                Squirtle:   {move0, move1, move2, move3} = {Water_Gun, Scary_Face, Mud_Shot, Tail_Whip};
                Pikachu:    {move0, move1, move2, move3} = {Thunderbolt, Slam, Growl, Tail_Whip};
                Axew:       {move0, move1, move2, move3} = {Dragon_Claw, Slash, Leer, Swords_Dance};
                Mew:        {move0, move1, move2, move3} = {Psychic, Aura_Sphere, Surf, Swords_Dance};
                default:    {move0, move1, move2, move3} = {Blank_Move, Blank_Move, Blank_Move, Blank_Move};
            endcase
            case (slot)
                0:       move_at = move0;
                1:       move_at = move1;
                2:       move_at = move2;
                3:       move_at = move3;
                default: move_at = Blank_Move;
            endcase
        end
    endfunction

    // Define the data for each move. {Type, Is Special, Power}
    function [12:0] move_data;
        input [5:0] move_id;
        begin
            case (move_id)
                Ember:        move_data = {Fire,   1'b1, 8'd40};
                Scratch:      move_data = {Normal, 1'b0, 8'd40};
                Tackle:       move_data = {Normal, 1'b0, 8'd40};
                Vine_Whip:    move_data = {Grass,  1'b0, 8'd45};
                Razor_Leaf:   move_data = {Grass,  1'b0, 8'd55};
                Water_Gun:    move_data = {Water,  1'b1, 8'd40};
                Mud_Shot:     move_data = {Ground, 1'b1, 8'd55};
                Thunderbolt:     move_data = {Electric, 1'b1, 8'd90};
                Slam:            move_data = {Normal, 1'b0, 8'd80};
                Psychic:         move_data = {Psychic_Type, 1'b1, 8'd90};
                Surf:            move_data = {Water, 1'b1, 8'd90};
                Dragon_Claw:     move_data = {Dragon, 1'b0, 8'd80};
                Slash:           move_data = {Normal, 1'b0, 8'd70};
                Aura_Sphere:     move_data = {Fighting, 1'b1, 8'd80};
                Leer, Growl, Swords_Dance, Tail_Whip,
                Scary_Face:   move_data = {Normal, 1'b0, 8'd0};
                default:      move_data = {None,   1'b0, 8'd0};
            endcase
        end
    endfunction

    // Calculate the appropriate damage multiplier. 1 = half (x0.5), 2 = normal (x1), 4 = double (x2)
    // Note that for multi-type pokemon like Bulbasaur, this function is called for grass and poison.
    function [2:0] type_factor;
        input [3:0] move_type, target_type;
        begin
            case ({move_type, target_type})
                {Fire, Grass},
                {Water, Fire},
                {Grass, Water},
                {Ground, Fire}, {Ground, Electric}, {Ground, Poison},
                {Electric, Water},
                {Dragon, Dragon},
                {Psychic_Type, Poison}: type_factor = 3'd4;

                {Fire, Fire}, {Fire, Water}, {Fire, Dragon},
                {Water, Water}, {Water, Grass}, {Water, Dragon},
                {Grass, Fire}, {Grass, Grass}, {Grass, Poison}, {Grass, Dragon},
                {Ground, Grass},
                {Electric, Electric}, {Electric, Grass}, {Electric, Dragon},
                {Fighting, Poison}, {Fighting, Psychic_Type},
                {Psychic_Type, Psychic_Type}: type_factor = 3'd1;

                // Includes Normal moves and the empty second type on single-type defenders.
                default: type_factor = 3'd2;
            endcase
        end
    endfunction

    // Stat drop stages go from 0 (six drops) to 6 (neutral) then to 12 (six boosts)
    localparam [3:0] Neutral_Stage = 4'd6, Max_Stage = 4'd12;

    // Increments the current stage without going past -6 or +6
    function [3:0] change_stage;
        input [3:0] stage;
        input [1:0] amount;
        input raise_stage;
        begin
            if (raise_stage)
                change_stage = (stage > (Max_Stage - amount)) ? Max_Stage : stage + amount;
            else
                change_stage = (stage < amount) ? 4'd0 : stage - amount;
        end
    endfunction

    // Calculating the damage multiplier after boosts / drops
    function [9:0] staged_stat;
        input [8:0] normal_stat;
        input [3:0] stage;
        reg [11:0] value;
        begin
            case (stage)
                 4'd0: value = normal_stat / 4;         // 2/8
                 4'd1: value = normal_stat * 2 / 7;     // 2/7
                 4'd2: value = normal_stat / 3;         // 2/6
                 4'd3: value = normal_stat * 2 / 5;     // 2/5
                 4'd4: value = normal_stat / 2;         // 2/4
                 4'd5: value = normal_stat * 2 / 3;     // 2/3
                 4'd6: value = normal_stat;             // 2/2, Drops increment the denom., Boosts increment the num.
                 4'd7: value = normal_stat * 3 / 2;     // 3/2
                 4'd8: value = normal_stat * 2;         // 4/2
                 4'd9: value = normal_stat * 5 / 2;     // 5/2
                4'd10: value = normal_stat * 3;         // 6/2
                4'd11: value = normal_stat * 7 / 2;     // 7/2
                4'd12: value = normal_stat * 4;         // 8/2
                default: value = 12'd0;
            endcase
            if (value == 0 && normal_stat != 0 && stage <= Max_Stage)
                staged_stat = 9'd1;     // Ensures stats cannot be zero after division
            else
                staged_stat = value[9:0];
        end
    endfunction

    // Tracks Pokemon stats
    reg [3:0] player_stage [0:4];
    reg [3:0] bot_stage [0:4];

    // Both teams have six fixed members. Their first three slots use the original starter orders.
    function [3:0] team_member;
        input player_side;
        input [2:0] slot;
        begin
            case (slot)
                3'd0: team_member = player_side ? Charmander : Bulbasaur;
                3'd1: team_member = player_side ? Squirtle : Charmander;
                3'd2: team_member = player_side ? Bulbasaur : Squirtle;
                3'd3: team_member = Pikachu;
                3'd4: team_member = Axew;
                3'd5: team_member = Mew;
                default: team_member = Blank_Pokemon;
            endcase
        end
    endfunction

    reg [8:0] player_hp [0:PARTY_SIZE-1];
    reg [8:0] bot_hp [0:PARTY_SIZE-1];
    reg [2:0] player_active, bot_active, team_choice;
    reg lead_chosen, bot_moved;

    // Title-screen timing sets the starting point. In battle, consume one value per bot move.
    localparam [15:0] pseudorandom_seed = 16'hABC1;
    reg [15:0] bot_lfsr = pseudorandom_seed;
    wire bot_feedback = bot_lfsr[15] ^ bot_lfsr[13] ^ bot_lfsr[12] ^ bot_lfsr[10];
    always @(posedge clk) begin
        if (reset || bot_lfsr == 16'd0)
            bot_lfsr <= pseudorandom_seed;
        else if (!in_battle || bot_move)
            bot_lfsr <= {bot_lfsr[14:0], bot_feedback};
    end

    wire [1:0] acting_slot = player_move ? move_choice : bot_lfsr[1:0];

    wire player_in_party = player_active < PARTY_SIZE;
    wire bot_in_party    = bot_active < PARTY_SIZE;
    wire choice_in_party = team_choice < PARTY_SIZE;
    assign player_species  = team_member(1'b1, player_active);
    assign bot_species     = team_member(1'b0, bot_active);
    assign preview_species = team_member(1'b1, team_choice);
    assign player_current_hp = player_in_party ? player_hp[player_active] : 9'd0;
    assign bot_current_hp    = bot_in_party ? bot_hp[bot_active] : 9'd0;
    assign player_max_hp = max_hp(player_species);
    assign bot_max_hp = max_hp(bot_species);
    assign menu_moves = {move_at(player_species, 2'd3), move_at(player_species, 2'd2),
                         move_at(player_species, 2'd1), move_at(player_species, 2'd0)};

    wire [9:0] healed_hp = {1'b0, player_current_hp} + 10'd20;

    wire [8:0] player_atk, player_def, player_sp_atk, player_sp_def, player_speed;
    wire [8:0] bot_atk, bot_def, bot_sp_atk, bot_sp_def, bot_speed;
    wire [3:0] player_type1, player_type2, bot_type1, bot_type2;

    // Assign the stats of the active pokemon to the wires
    assign {player_atk, player_def, player_sp_atk, player_sp_def, player_speed,
            player_type1, player_type2} = stats(player_species);
    assign {bot_atk, bot_def, bot_sp_atk, bot_sp_def, bot_speed,
            bot_type1, bot_type2} = stats(bot_species);

    // Get the speed of both active pokemon to determine who moves first
    wire [9:0] player_battle_speed = staged_stat(player_speed, player_stage[Speed_Stat]);
    wire [8:0] bot_battle_speed    = staged_stat(bot_speed, bot_stage[Speed_Stat]);
    assign player_first = (player_battle_speed >= bot_battle_speed);

    // Checks if the requested pokemon switch is valid and voluntary
    assign valid_switch = choice_in_party && (player_hp[team_choice] != 0) &&
                          (!lead_chosen || team_choice != player_active);
    assign voluntary_switch = lead_chosen && (player_current_hp != 0);

    // Determine if the player or the bot has any pokemon left
    assign turn_done = player_moved && bot_moved;
    assign fainted = player_attacking ? (bot_current_hp == 0) : (player_current_hp == 0);
    wire player_alive = (player_hp[0] != 0) || (player_hp[1] != 0) || (player_hp[2] != 0) ||
                        (player_hp[3] != 0) || (player_hp[4] != 0) || (player_hp[5] != 0);
    wire bot_alive = (bot_hp[0] != 0) || (bot_hp[1] != 0) || (bot_hp[2] != 0) ||
                     (bot_hp[3] != 0) || (bot_hp[4] != 0) || (bot_hp[5] != 0);
    assign pokemon_left = player_attacking ? bot_alive : player_alive;

    wire [3:0] move_type;
    wire [7:0] power;
    wire special;

    // Get the move's data and the relevant offense and defense stat (physical vs special)
    assign {move_type, special, power} = move_data(active_move);
    wire [2:0] offense_stat = special ? Sp_Attack_Stat : Attack_Stat;
    wire [2:0] defense_stat = special ? Sp_Defense_Stat : Defense_Stat;

    // Gets the base unmodified offense and defense stat
    wire [8:0] normal_offense = player_attacking ? (special ? player_sp_atk : player_atk)
                                                 : (special ? bot_sp_atk : bot_atk);
    wire [8:0] normal_defense = player_attacking ? (special ? bot_sp_def : bot_def)
                                                 : (special ? player_sp_def : player_def);
    
    // Applies any stat changes to the offense and defense stats
    wire [9:0] offense = staged_stat(normal_offense, player_attacking ? player_stage[offense_stat]
                                                                      : bot_stage[offense_stat]);
    wire [9:0] defense = staged_stat(normal_defense, player_attacking ? bot_stage[defense_stat]
                                                                      : player_stage[defense_stat]);
                                                    
    // Get the target pokemon's types
    wire [3:0] target_type1 = player_attacking ? bot_type1 : player_type1;
    wire [3:0] target_type2 = player_attacking ? bot_type2 : player_type2;

    // Check if the used move has STAB (x1.5)
    wire same_type = (move_type != None) &&
                     (player_attacking ? (move_type == player_type1 || move_type == player_type2)
                                       : (move_type == bot_type1 || move_type == bot_type2));
    
    wire [4:0] effectiveness = type_factor(move_type, target_type1) * type_factor(move_type, target_type2);

    // Calculate the target pokemon's HP after the attack
    wire [31:0] damage;
    wire [8:0] target_hp = player_attacking ? bot_current_hp : player_current_hp;
    wire [8:0] hp_after_hit = (damage >= target_hp) ? 9'd0 : target_hp - damage;

    // 
    damage_calculator Calc (
        .clk(clk), .reset(reset), .start(start_calc), .power(power),
        .offense(offense), .defense(defense), .same_type(same_type),
        .effectiveness(effectiveness), .damage(damage), .done(calc_done)
    );

    // Define status moves (affected stat, stages changed)
    reg [2:0] effect_stat;
    reg [1:0] stage_change;
    always @(*) begin
        case (active_move)
            Growl: begin 
                effect_stat = Attack_Stat;
                stage_change = 2'd1;
            end

            Swords_Dance: begin 
                effect_stat = Attack_Stat;
                stage_change = 2'd2; 
            end

            Leer, Tail_Whip: begin 
                effect_stat = Defense_Stat;
                stage_change = 2'd1; 
            end

            Scary_Face: begin 
                effect_stat = Speed_Stat;
                stage_change = 2'd2; 
            end

            default: begin 
                effect_stat = Blank_Stat;
                stage_change = 2'd0; 
            end
        endcase
    end

    // Since Swords Dance is the only boosting move, we can just check for SD
    wire raise_stage = (active_move == Swords_Dance);
    wire effect_on_player = raise_stage ? player_attacking : !player_attacking;
    wire apply_stage = apply_changes && (stage_change != 0);


    always @(posedge clk) begin
        if (reset || start_battle || send_pokemon) begin
            player_stage[0] <= Neutral_Stage;
            player_stage[1] <= Neutral_Stage;
            player_stage[2] <= Neutral_Stage;
            player_stage[3] <= Neutral_Stage;
            player_stage[4] <= Neutral_Stage;
        end else if (apply_stage && effect_on_player)
            // Changes only the affected stat by the number of stages according to the move
            player_stage[effect_stat] <= change_stage(player_stage[effect_stat], stage_change, raise_stage);

        if (reset || start_battle || replace_bot) begin
            bot_stage[0] <= Neutral_Stage;
            bot_stage[1] <= Neutral_Stage;
            bot_stage[2] <= Neutral_Stage;
            bot_stage[3] <= Neutral_Stage;
            bot_stage[4] <= Neutral_Stage;
        end else if (apply_stage && !effect_on_player)
            bot_stage[effect_stat] <= change_stage(bot_stage[effect_stat], stage_change, raise_stage);
    end

    // Record HP actually lost on the incoming move, including zero for status moves.
    wire [8:0] hp_lost = (power == 0) ? 9'd0 : target_hp - hp_after_hit;
    always @(posedge clk) begin
        if (reset || start_battle) begin
            last_player_damage <= 9'd0;
            last_bot_damage    <= 9'd0;
        end else if (apply_changes) begin
            if (player_attacking)
                last_bot_damage    <= hp_lost;
            else
                last_player_damage <= hp_lost;
        end
    end

    always @(posedge clk) begin
        if (reset || start_battle) begin
            player_hp[0] <= max_hp(team_member(1'b1, 3'd0));
            player_hp[1] <= max_hp(team_member(1'b1, 3'd1));
            player_hp[2] <= max_hp(team_member(1'b1, 3'd2));
            player_hp[3] <= max_hp(team_member(1'b1, 3'd3));
            player_hp[4] <= max_hp(team_member(1'b1, 3'd4));
            player_hp[5] <= max_hp(team_member(1'b1, 3'd5));

            bot_hp[0] <= max_hp(team_member(1'b0, 3'd0));
            bot_hp[1] <= max_hp(team_member(1'b0, 3'd1));
            bot_hp[2] <= max_hp(team_member(1'b0, 3'd2));
            bot_hp[3] <= max_hp(team_member(1'b0, 3'd3));
            bot_hp[4] <= max_hp(team_member(1'b0, 3'd4));
            bot_hp[5] <= max_hp(team_member(1'b0, 3'd5));
        end else if (use_potion) begin
            if (player_in_party && player_current_hp != 0)
                player_hp[player_active] <= (healed_hp > player_max_hp) ? player_max_hp : healed_hp[8:0];
        end else if (apply_changes && power != 0) begin
            if (player_attacking && bot_in_party)
                bot_hp[bot_active] <= hp_after_hit;
            else if (!player_attacking && player_in_party)
                player_hp[player_active] <= hp_after_hit;
        end
    end

    always @(posedge clk) begin
        if (reset || start_battle) begin
            player_active    <= 3'd0;
            bot_active       <= 3'd0;
            move_choice      <= 2'd0;
            team_choice      <= 3'd0;
            lead_chosen      <= 1'b0;
            player_moved     <= 1'b0;
            bot_moved        <= 1'b0;
            player_attacking <= 1'b0;
            active_move      <= Blank_Move;
            last_player_slot <= 2'd0;
            last_bot_slot    <= 2'd0;
        end else begin
            if (idle) begin
                player_moved <= 1'b0;
                bot_moved    <= 1'b0;
                move_choice  <= 2'd0;
                team_choice  <= player_active;
            end
            if (attack_screen && !commit_choice) begin
                if (directions[0]) move_choice[1] <= 1'b0;
                else if (directions[2]) move_choice[1] <= 1'b1;
                if (directions[1]) move_choice[0] <= 1'b0;
                else if (directions[3]) move_choice[0] <= 1'b1;
            end
            if (switch_screen && !commit_choice) begin
                if (directions[0] || directions[1])
                    team_choice <= (team_choice == 0) ? LAST_SLOT : team_choice - 3'd1;
                else if (directions[2] || directions[3])
                    team_choice <= (team_choice == LAST_SLOT) ? 3'd0 : team_choice + 3'd1;
            end
            if (use_potion) begin
                player_moved <= 1'b1;
                bot_moved <= 1'b0;
            end
            if (send_pokemon && valid_switch) begin
                player_active <= team_choice;
                lead_chosen   <= 1'b1;
                player_moved  <= voluntary_switch;
                bot_moved     <= 1'b0;
            end
            if (player_move || bot_move) begin
                player_attacking <= player_move;
                active_move <= move_at(player_move ? player_species : bot_species, acting_slot);
                if (player_move)
                    last_player_slot <= acting_slot;
                else
                    last_bot_slot <= acting_slot;
            end
            if (apply_changes) begin
                if (player_attacking)
                    player_moved <= 1'b1;
                else
                    bot_moved    <= 1'b1;
            end
            if (replace_bot) begin
                // Give the first living opponent in party order priority.
                if (bot_hp[0] != 0) bot_active <= 3'd0;
                else if (bot_hp[1] != 0) bot_active <= 3'd1;
                else if (bot_hp[2] != 0) bot_active <= 3'd2;
                else if (bot_hp[3] != 0) bot_active <= 3'd3;
                else if (bot_hp[4] != 0) bot_active <= 3'd4;
                else if (bot_hp[5] != 0) bot_active <= 3'd5;
            end
        end
    end
endmodule

module damage_calculator (
    input  wire clk, reset, start,
    input  wire [7:0] power,
    input  wire [9:0] offense, defense,
    input  wire same_type,
    input  wire [4:0] effectiveness,  // 4 = neutral, 8 = double, 16 = quadruple
    output reg [31:0] damage,
    output reg done
);
    reg busy, stab;
    reg [4:0] factor;
    reg [22:0] remainder;
    reg [15:0] divisor;
    reg [16:0] base_damage;

    // Stab boosts the damage by x1.5, so we can add the base damage to a right-shifted version 
    // of the base damage (divided by 2) to get boosted = 1.5 * (base_damage)
    wire [31:0] boosted = stab ? base_damage + (base_damage >> 1) : base_damage;

    // We divide the dmg multiplier by 4 since normal dmg (x1) against type 1 returns a multiplier of 2,
    // so the multiplier for normal dmg is 2*2=4
    wire [31:0] scaled  = (boosted * factor) >> 2;


    // At Lv 50: Base Dmg = 2 + (22 * power * offense / (50 * defense)).
    always @(posedge clk) begin
        if (reset) begin
            busy        <= 1'b0;
            done        <= 1'b0;
            damage      <= 32'd0;
            remainder   <= 23'd0;
            divisor     <= 16'd0;
            base_damage <= 17'd0;
            stab        <= 1'b0;
            factor      <= 5'd0;
        end else begin
            done <= 1'b0;
            if (start && !busy) begin
                factor <= effectiveness;
                // Status moves and temporary zero-stat entries with zero damage
                if (power == 0 || offense == 0 || defense == 0 || effectiveness == 0) begin
                    base_damage <= 17'd0;
                    damage      <= 32'd0;
                    done        <= 1'b1;
                end else begin
                    remainder   <= 23'd22 * power * offense;
                    divisor     <= 16'd50 * defense;
                    base_damage <= 17'd2;
                    stab        <= same_type;
                    busy        <= 1'b1;
                end
            end else if (busy) begin
                // Repeatedly subtract divisor from the remainder, adding 1 to the base damage each time
                if (remainder >= divisor) begin
                    remainder   <= remainder - divisor;
                    base_damage <= base_damage + 17'd1;
                end else begin
                    damage <= (scaled == 0) ? 32'd1 : scaled; // Ensure no rounding to 0 dmg
                    done   <= 1'b1;
                    busy   <= 1'b0;
                end
            end
        end
    end
endmodule

module PS2_Keyboard (clk, KEY, PS2_CLK, PS2_DAT, parser_data);
    input wire clk;
    input wire [0:0] KEY;
    inout wire PS2_CLK, PS2_DAT;
    output wire [7:0] parser_data;

    wire Resetn, negedge_ps2_clk;
    reg [32:0] Serial;              // each PS/2 data packet has 11 bits:
                                    // STOP (1) PARITY d7 d6 d5 d4 d3 d2 d1 d0 START (0)
    reg prev_ps2_clk;               // ps2_clk value in the previous clock cycle

    assign Resetn = KEY[0];

    always @(posedge clk)
        prev_ps2_clk <= PS2_CLK;

    // check when ps2_clk has changed from 1 to 0
    assign negedge_ps2_clk = (prev_ps2_clk & !PS2_CLK);

    always @(posedge clk) begin    // specify a 33-bit shift register
        if (Resetn == 0)
            Serial <= 33'b0;
        else if (negedge_ps2_clk) begin
            Serial[31:0] <= Serial[32:1];
            Serial[32] <= PS2_DAT;
        end
    end

    // A scan code following F0 releases the key.
    assign parser_data = (Serial[19:12] == 8'hF0) ? 8'h00 : Serial[30:23];
endmodule

module keyparser (clk, reset, data, byte_valid, key_pressed, key_held);
	input wire clk, reset, byte_valid;
	input wire [7:0] data;
	output wire [5:0] key_pressed;
    output reg [5:0] key_held;
	
	localparam w_key        = 8'h1D;
	localparam a_key 		= 8'h1C;
	localparam s_key 		= 8'h1B;
	localparam d_key 		= 8'h23;
	localparam enter_key    = 8'h5A;
	localparam esc_key 	    = 8'h76;

    reg [5:0] decoded_key;
    reg break_pending, extended_pending;
	always @(*) begin
        case (data)
            w_key:     decoded_key = 6'b000001;
            a_key:     decoded_key = 6'b000010;
            s_key:     decoded_key = 6'b000100;
            d_key:     decoded_key = 6'b001000;
            enter_key: decoded_key = 6'b010000;
            esc_key:   decoded_key = 6'b100000;
            default:   decoded_key = 6'd0;
        endcase
    end

    // Pulse once on a new press. HEX displays use the held bits instead.
    assign key_pressed = (!reset && byte_valid && !break_pending && !extended_pending) ?
                         (decoded_key & ~key_held) : 6'd0;

    always @(posedge clk) begin
        if (reset) begin
            key_held         <= 6'd0;
            break_pending    <= 1'b0;
            extended_pending <= 1'b0;
        end
        else if (byte_valid) begin
            case (data)
                8'hE0: extended_pending <= 1'b1;
                8'hF0: break_pending    <= 1'b1;
                default: begin
                    if (!extended_pending) begin
                        if (break_pending)
                            key_held <= key_held & ~decoded_key;
                        else
                            key_held <= key_held | decoded_key;
                    end
                    break_pending    <= 1'b0;
                    extended_pending <= 1'b0;
                end
            endcase
        end
    end
endmodule

module hex7seg (
    input  wire show_moves,
    input  wire [1:0] player_slot, bot_slot,
    input  wire [8:0] player_damage, bot_damage,
    output wire [6:0] player_tens, player_ones, bot_tens, bot_ones
);
    function [6:0] decimal_digit;
        input [3:0] digit;
        begin
            case (digit) // active-low gfedcba
                4'd0: decimal_digit = 7'b1000000;
                4'd1: decimal_digit = 7'b1111001;
                4'd2: decimal_digit = 7'b0100100;
                4'd3: decimal_digit = 7'b0110000;
                4'd4: decimal_digit = 7'b0011001;
                4'd5: decimal_digit = 7'b0010010;
                4'd6: decimal_digit = 7'b0000010;
                4'd7: decimal_digit = 7'b1111000;
                4'd8: decimal_digit = 7'b0000000;
                4'd9: decimal_digit = 7'b0010000;
                default: decimal_digit = 7'b1111111;
            endcase
        end
    endfunction

    function [13:0] decimal_pair;
        input [8:0] value;
        reg [6:0] capped_value;
        reg [3:0] tens, ones;
        begin
            capped_value = (value > 9'd99) ? 7'd99 : value[6:0];
            tens = capped_value / 7'd10;
            ones = capped_value % 7'd10;
                decimal_pair = {decimal_digit(tens), decimal_digit(ones)};
        end
    endfunction

    wire [8:0] player_value = show_moves ? {7'd0, player_slot} : player_damage;
    wire [8:0] bot_value    = show_moves ? {7'd0, bot_slot} : bot_damage;
    assign {player_tens, player_ones} = decimal_pair(player_value);
    assign {bot_tens, bot_ones} = decimal_pair(bot_value);
endmodule

// Battle screen renderer

module VGA_board(CLOCK_50, SW, KEY, LEDR, in_battle, idle, attack_screen, switch_screen, bag_screen,
                 cursor, active_pkmn, active_opp_pkmn, pkmn_sel_pkmn, menu_moves,
                 show_move, show_result, player_attacking, active_move,
                 active_hp, active_max_hp, active_opp_hp, opp_max_hp, 
                VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK);

    localparam [5:0] Ember = 0, Scratch = 1, Tackle = 2, Vine_Whip = 3,
                     Razor_Leaf = 4, Water_Gun = 5, Mud_Shot = 6, Growl = 7,
                     Swords_Dance = 8, Tail_Whip = 9, Scary_Face = 10,
                     Thunderbolt = 11, Slam = 12, Psychic = 13, Surf = 14,
                     Dragon_Claw = 15, Slash = 16, Leer = 17, Aura_Sphere = 18, Blank_Move = 19;

    // specify the number of bits needed for an X (column) pixel coordinate on the VGA display
    parameter nX = 9;
    // specify the number of bits needed for a Y (row) pixel coordinate on the VGA display
    parameter nY = 8;


    // Player main sprite parameters
    localparam sprite_w = 9'd64;
    localparam sprite_h = 8'd64;
    localparam x_start  = 9'd50;
    localparam y_start  = 8'd176;
    localparam addr_w   = 12;

    // Opponent sprite parameters
    localparam opp_sprite_w = 9'd64;
    localparam opp_sprite_h = 8'd64;
    localparam opp_x_start  = 9'd210;
    localparam opp_y_start  = 8'd85;
    localparam opp_addr_w   = 12;

    // Sixty interior pixels show the fraction of the active species' max HP.
    localparam [8:0] HP_BAR_W      = 9'd62;
    localparam [7:0] HP_BAR_H      = 8'd6;
    localparam [8:0] HP_FILL_W     = 9'd60;

    localparam [8:0] PLR_HP_BAR_X0 = x_start + 9'd1;      // 51
    localparam [7:0] PLR_HP_BAR_Y0 = y_start - 8'd10;     // 166
    localparam [8:0] PLR_HP_TXT_X0 = x_start + 9'd4;
    localparam [7:0] PLR_HP_TXT_Y0 = PLR_HP_BAR_Y0 - 8'd10; // 156

    localparam [8:0] OPP_HP_BAR_X0 = opp_x_start + 9'd1;      // 211
    localparam [7:0] OPP_HP_BAR_Y0 = opp_y_start - 8'd10;     // 75
    localparam [8:0] OPP_HP_TXT_X0 = opp_x_start + 9'd4;
    localparam [7:0] OPP_HP_TXT_Y0 = OPP_HP_BAR_Y0 - 8'd10; // 65

    // 4 Button parameters 
    localparam btn_w      = 9'd80;
    localparam btn_h      = 8'd24;
    localparam btn_addr_w = 11;

    localparam btn0_x = 9'd136, btn0_y = 8'd182;
    localparam btn1_x = 9'd216, btn1_y = 8'd182;
    localparam btn2_x = 9'd136, btn2_y = 8'd206;
    localparam btn3_x = 9'd216, btn3_y = 8'd206;

    // Attack / Bag panel overlay parameters 
    localparam [8:0] PANEL_X0     = 9'd115;
    localparam [7:0] PANEL_Y0     = 8'd150;
    localparam [8:0] PANEL_W      = 9'd200;
    localparam [7:0] PANEL_H      = 8'd80;
    localparam integer PANEL_ADDR_W = 14;

    // Pokedex button-area overlay parameters 
    localparam [8:0] PKMN_OVL_X0     = 9'd160;
    localparam [7:0] PKMN_OVL_Y0     = 8'd110;
    localparam [8:0] PKMN_OVL_W      = 9'd145;
    localparam [7:0] PKMN_OVL_H      = 8'd120;
    localparam integer PKMN_OVL_ADDR_W = 15;

    // Centered 64x64 opponent sprite preview inside Pokedex overlay box:
    // X: 160 + ((145 - 64) / 2) = 160 + 40 = 200
    // Y: 110 + ((120 - 64) / 2) = 110 + 28 = 138
    localparam [8:0] PKMN_PREV_X0 = PKMN_OVL_X0 + ((PKMN_OVL_W - opp_sprite_w) >> 1);
    localparam [7:0] PKMN_PREV_Y0 = PKMN_OVL_Y0 + ((PKMN_OVL_H - opp_sprite_h) >> 1);

    // 8x8 Text Box overlay parameters 
    localparam [8:0] TXT_X0 = 9'd123;
    localparam [7:0] TXT_Y0 = 8'd170;
    localparam [8:0] TXT_W  = 9'd192; // 24 * 8
    localparam [7:0] TXT_H  = 8'd48;  // 2 rows * 24 px

    // Selector arrow ROM parameters
    localparam [8:0] ARROW_W      = 9'd13;
    localparam [7:0] ARROW_H      = 8'd16;
    localparam integer ARROW_ADDR_W = 8;

    // Pokemon selection state encoding
    localparam [3:0] PKMN_CHARMANDER = 0, PKMN_BULBASAUR = 1, PKMN_SQUIRTLE = 2, PKMN_PIKACHU = 3,
                     PKMN_AXEW = 4, PKMN_MEW = 5;

    // Render mode decoded from the game FSM
    localparam [1:0] SUB_NONE   = 2'd0, // Main battle screen
                     SUB_ATTACK = 2'd1, // Attack screen (battle bg + Attack_buttons overlay)
                     SUB_PKMN   = 2'd2, // Choose Pokemon screen (battle bg + pokedex overlay)
                     SUB_BAG    = 2'd3; // Bag screen (battle bg + Attack_buttons overlay)

    // Frame scan FSM state encoding
    localparam [1:0] S_IDLE       = 2'd0, //Hold state x_counter and y_counter = 0
                     S_DRAW_START = 2'd1, //sweep 320x240 screen and draws 
                     S_RESTORE_BG = 2'd2, //restores background before drawing new images
                     S_DRAW_UI    = 2'd3; //draws new images after background restores

    input wire CLOCK_50;
    input wire [3:0] KEY;
    input wire [9:0] SW;
    input wire in_battle, idle, attack_screen, switch_screen, bag_screen;
    input wire [1:0] cursor;
    input wire [3:0] active_pkmn, active_opp_pkmn, pkmn_sel_pkmn;
    input wire [8:0] active_hp, active_max_hp, active_opp_hp, opp_max_hp;
    input wire [23:0] menu_moves;
    input wire show_move, show_result, player_attacking;
    input wire [5:0] active_move;
    output wire [9:5] LEDR;
    output wire [7:0] VGA_R;
    output wire [7:0] VGA_G;
    output wire [7:0] VGA_B;
    output wire VGA_HS;
    output wire VGA_VS;
    output wire VGA_BLANK_N;
    output wire VGA_SYNC_N;
    output wire VGA_CLK;
    
    wire [1:0] sub_screen = attack_screen ? SUB_ATTACK : switch_screen ? SUB_PKMN :
                            bag_screen ? SUB_BAG : SUB_NONE;
    wire cursor_col = cursor[0], cursor_row = cursor[1];
    reg [8:0] x_counter = 9'd0;
    reg [7:0] y_counter = 8'd0;
    reg [1:0] scan_state = S_DRAW_START;

    reg [8:0] x_q                  = 9'd0;
    reg [7:0] y_q                  = 8'd0;
    reg draw_start_q               = 1'b0;
    reg restoring_bg_q             = 1'b0;
    reg draw_ui_q                  = 1'b0;
    reg inside_sprite_q            = 1'b0;
    reg inside_opp_sprite_q        = 1'b0;
    reg inside_pkmn_preview_q      = 1'b0;
    reg [3:0] inside_btn_q         = 4'd0;
    reg inside_attack_panel_q      = 1'b0;
    reg inside_pkmn_ovl_q          = 1'b0;
    reg inside_arrow_q             = 1'b0;
    reg inside_result_q            = 1'b0;

    // HP bar pipeline registers
    reg       inside_hp_bar_q      = 1'b0;
    reg [8:0] hp_bar_color_q       = 9'd0;

    // Text overlay pipeline registers (aligned with the registered glyph row and x_q / y_q)
    reg       glyph_active_d1      = 1'b0;
    reg [2:0] glyph_x_d1           = 3'd0;
    reg [1:0] sub_screen_d1        = SUB_NONE;
    reg       hp_text_sel_d1       = 1'b0; 
    wire in_sub_screen = (sub_screen != SUB_NONE) || show_move || show_result;
    wire uses_attack_panel = attack_screen || bag_screen || show_move;
    wire uses_pkmn_ovl = switch_screen;
    wire uses_arrow = idle || (sub_screen != SUB_NONE);

    // 10-bit outputs from player sprite ROMs: [9] = transparency bit, [8:0] = RGB color
    wire [9:0] rom_data1;
    wire [9:0] rom_data2;
    wire [9:0] rom_data3;
    wire [9:0] rom_data4;
    wire [9:0] rom_data5;
    wire [9:0] rom_data6;

    reg active_pkmn_trans;
    reg [8:0] active_pkmn_color;
    always @(*) begin
        case (active_pkmn)
            PKMN_CHARMANDER: {active_pkmn_trans, active_pkmn_color} = rom_data1;
            PKMN_BULBASAUR:  {active_pkmn_trans, active_pkmn_color} = rom_data2;
            PKMN_SQUIRTLE:   {active_pkmn_trans, active_pkmn_color} = rom_data3;
            PKMN_PIKACHU:    {active_pkmn_trans, active_pkmn_color} = rom_data4;
            PKMN_AXEW:       {active_pkmn_trans, active_pkmn_color} = rom_data5;
            PKMN_MEW:        {active_pkmn_trans, active_pkmn_color} = rom_data6;
            default:         {active_pkmn_trans, active_pkmn_color} = 10'd0;
        endcase
    end

    // 10-bit outputs from opponent sprite ROMs
    wire [9:0] opp_rom_data1;
    wire [9:0] opp_rom_data2;
    wire [9:0] opp_rom_data3;
    wire [9:0] opp_rom_data4;
    wire [9:0] opp_rom_data5;
    wire [9:0] opp_rom_data6;

    reg active_opp_trans;
    reg [8:0] active_opp_color;
    always @(*) begin
        case (active_opp_pkmn)
            PKMN_CHARMANDER: {active_opp_trans, active_opp_color} = opp_rom_data1;
            PKMN_BULBASAUR:  {active_opp_trans, active_opp_color} = opp_rom_data2;
            PKMN_SQUIRTLE:   {active_opp_trans, active_opp_color} = opp_rom_data3;
            PKMN_PIKACHU:    {active_opp_trans, active_opp_color} = opp_rom_data4;
            PKMN_AXEW:       {active_opp_trans, active_opp_color} = opp_rom_data5;
            PKMN_MEW:        {active_opp_trans, active_opp_color} = opp_rom_data6;
            default:         {active_opp_trans, active_opp_color} = 10'd0;
        endcase
    end

    reg pkmn_sel_trans;
    reg [8:0] pkmn_sel_color;
    always @(*) begin
        case (pkmn_sel_pkmn)
            PKMN_CHARMANDER: {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data1;
            PKMN_BULBASAUR:  {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data2;
            PKMN_SQUIRTLE:   {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data3;
            PKMN_PIKACHU:    {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data4;
            PKMN_AXEW:       {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data5;
            PKMN_MEW:        {pkmn_sel_trans, pkmn_sel_color} = opp_rom_data6;
            default:         {pkmn_sel_trans, pkmn_sel_color} = 10'd0;
        endcase
    end

    // 10-bit outputs from the 4 button ROMs
    wire [9:0] btn0_data, btn1_data, btn2_data, btn3_data;

    // Attack/Bag panel ROM output (10-bit: [9] = opaque bit, [8:0] = RGB)
    wire [9:0] attack_panel_data;
    wire       panel_trans = attack_panel_data[9];
    wire [8:0] panel_color = attack_panel_data[8:0];

    // Pokedex overlay ROM output
    wire [9:0] pokedex_ovl_data;
    wire       pkmn_ovl_trans = pokedex_ovl_data[9];
    wire [8:0] pkmn_ovl_color = pokedex_ovl_data[8:0];

    // Selector arrow ROM output (10-bit: [9] = opaque bit, [8:0] = RGB)
    wire [9:0] arrow_data;
    wire       arrow_trans = arrow_data[9];
    wire [8:0] arrow_color = arrow_data[8:0];

    // 9-bit RGB outputs from full-screen Start and Battle background ROMs
    wire [8:0] start_rgb;
    wire [8:0] bg_rgb;
    wire [16:0] full_screen_addr = ({{9{1'b0}}, y_counter} * 17'd320) + {{8{1'b0}}, x_counter};

    // Keep battle background visible across main battle and sub-screens
    wire [8:0] active_bg_rgb = bg_rgb;

    // Player sprite hit test & ROM address
    wire inside_sprite = (x_counter >= x_start) && (x_counter < (x_start + sprite_w)) &&
                         (y_counter >= y_start) && (y_counter < (y_start + sprite_h));

    wire [nX-1:0] local_x = inside_sprite ? (x_counter - x_start) : 9'd0;
    wire [nY-1:0] local_y = inside_sprite ? (y_counter - y_start) : 8'd0;
    wire [addr_w-1:0] sprite_rom_address = (local_y * sprite_w) + local_x;

    // Opponent sprite hit test & centered Pokedex preview hit test
    wire inside_opp_sprite = (!uses_pkmn_ovl) &&
                             (x_counter >= opp_x_start) && (x_counter < (opp_x_start + opp_sprite_w)) &&
                             (y_counter >= opp_y_start) && (y_counter < (opp_y_start + opp_sprite_h));

    wire inside_pkmn_preview = uses_pkmn_ovl &&
                               (x_counter >= PKMN_PREV_X0) && (x_counter < (PKMN_PREV_X0 + opp_sprite_w)) &&
                               (y_counter >= PKMN_PREV_Y0) && (y_counter < (PKMN_PREV_Y0 + opp_sprite_h));

    wire [nX-1:0] opp_local_x = inside_pkmn_preview ? (x_counter - PKMN_PREV_X0) :
                                inside_opp_sprite   ? (x_counter - opp_x_start)  : 9'd0;
    wire [nY-1:0] opp_local_y = inside_pkmn_preview ? (y_counter - PKMN_PREV_Y0) :
                                inside_opp_sprite   ? (y_counter - opp_y_start)  : 8'd0;
    wire [opp_addr_w-1:0] opp_sprite_rom_address = (opp_local_y * opp_sprite_w) + opp_local_x;

    // Player & Opponent HP Bars (above each sprite)
    wire inside_plr_hp_bar = in_battle &&
                             (x_counter >= PLR_HP_BAR_X0) && (x_counter < (PLR_HP_BAR_X0 + HP_BAR_W)) &&
                             (y_counter >= PLR_HP_BAR_Y0) && (y_counter < (PLR_HP_BAR_Y0 + HP_BAR_H));

    wire inside_opp_hp_bar = in_battle && (!uses_pkmn_ovl) &&
                             (x_counter >= OPP_HP_BAR_X0) && (x_counter < (OPP_HP_BAR_X0 + HP_BAR_W)) &&
                             (y_counter >= OPP_HP_BAR_Y0) && (y_counter < (OPP_HP_BAR_Y0 + HP_BAR_H));

    wire inside_hp_bar = inside_plr_hp_bar || inside_opp_hp_bar;

    wire [8:0] hp_bar_val   = inside_plr_hp_bar ? active_hp : active_opp_hp;
    wire [8:0] hp_bar_x0    = inside_plr_hp_bar ? PLR_HP_BAR_X0 : OPP_HP_BAR_X0;
    wire [7:0] hp_bar_y0    = inside_plr_hp_bar ? PLR_HP_BAR_Y0 : OPP_HP_BAR_Y0;

    wire [8:0] hp_bar_dx    = x_counter - hp_bar_x0;
    wire [7:0] hp_bar_dy    = y_counter - hp_bar_y0;
    wire       hp_is_border = (hp_bar_dx == 9'd0) || (hp_bar_dx == (HP_BAR_W - 9'd1)) ||
                              (hp_bar_dy == 8'd0) || (hp_bar_dy == (HP_BAR_H - 8'd1));

    wire [8:0] hp_inner_dx  = hp_bar_dx - 9'd1; // 0..59 inside border
    wire [8:0] bar_max = inside_plr_hp_bar ? active_max_hp : opp_max_hp;
    wire [17:0] pixel_fraction = hp_inner_dx * bar_max;
    wire [17:0] health_fraction = hp_bar_val * HP_FILL_W;
    wire filled = (bar_max != 0) && (pixel_fraction < health_fraction);
    wire [8:0] hp_active_rgb = (hp_bar_val * 10'd2 > bar_max) ? 9'b000_111_000 :
                               (hp_bar_val * 12'd5 > bar_max) ? 9'b111_111_000 :
                                                               9'b111_000_000;

    wire [8:0] hp_bar_color_comb = hp_is_border                ? 9'b000_000_000 : 
                                   filled  ? hp_active_rgb    :
                                                                 9'b111_111_111;  

    // 4 Button hit tests & ROM addresses 
    wire inside_btn0 = (!in_sub_screen) &&
                       (x_counter >= btn0_x) && (x_counter < (btn0_x + btn_w)) &&
                       (y_counter >= btn0_y) && (y_counter < (btn0_y + btn_h));
    wire [btn_addr_w-1:0] btn0_addr = inside_btn0 ?
        (((y_counter - btn0_y) * btn_w) + (x_counter - btn0_x)) : {btn_addr_w{1'b0}};

    wire inside_btn1 = (!in_sub_screen) &&
                       (x_counter >= btn1_x) && (x_counter < (btn1_x + btn_w)) &&
                       (y_counter >= btn1_y) && (y_counter < (btn1_y + btn_h));
    wire [btn_addr_w-1:0] btn1_addr = inside_btn1 ?
        (((y_counter - btn1_y) * btn_w) + (x_counter - btn1_x)) : {btn_addr_w{1'b0}};

    wire inside_btn2 = (!in_sub_screen) &&
                       (x_counter >= btn2_x) && (x_counter < (btn2_x + btn_w)) &&
                       (y_counter >= btn2_y) && (y_counter < (btn2_y + btn_h));
    wire [btn_addr_w-1:0] btn2_addr = inside_btn2 ?
        (((y_counter - btn2_y) * btn_w) + (x_counter - btn2_x)) : {btn_addr_w{1'b0}};

    wire inside_btn3 = (!in_sub_screen) &&
                       (x_counter >= btn3_x) && (x_counter < (btn3_x + btn_w)) &&
                       (y_counter >= btn3_y) && (y_counter < (btn3_y + btn_h));
    wire [btn_addr_w-1:0] btn3_addr = inside_btn3 ?
        (((y_counter - btn3_y) * btn_w) + (x_counter - btn3_x)) : {btn_addr_w{1'b0}};

    // Attack / Bag panel overlay hit test & ROM address 
    wire inside_attack_panel = uses_attack_panel &&
                               (x_counter >= PANEL_X0) && (x_counter < (PANEL_X0 + PANEL_W)) &&
                               (y_counter >= PANEL_Y0) && (y_counter < (PANEL_Y0 + PANEL_H));

    wire [17:0] attack_panel_linear = ((y_counter - PANEL_Y0) * PANEL_W) + (x_counter - PANEL_X0);
    wire [PANEL_ADDR_W-1:0] attack_panel_addr = inside_attack_panel ?
        attack_panel_linear[PANEL_ADDR_W-1:0] : {PANEL_ADDR_W{1'b0}};

    // Pokedex overlay hit test & ROM address 
    wire inside_pkmn_ovl = uses_pkmn_ovl &&
                           (x_counter >= PKMN_OVL_X0) && (x_counter < (PKMN_OVL_X0 + PKMN_OVL_W)) &&
                           (y_counter >= PKMN_OVL_Y0) && (y_counter < (PKMN_OVL_Y0 + PKMN_OVL_H));

    wire [17:0] pokedex_ovl_linear = ((y_counter - PKMN_OVL_Y0) * PKMN_OVL_W) + (x_counter - PKMN_OVL_X0);
    wire [PKMN_OVL_ADDR_W-1:0] pokedex_ovl_addr = inside_pkmn_ovl ?
        pokedex_ovl_linear[PKMN_OVL_ADDR_W-1:0] : {PKMN_OVL_ADDR_W{1'b0}};

    // Selector Arrow Position 
    localparam [8:0] ATK_COL0_X = TXT_X0 + 9'd8;
    function [4:0] second_column;
        input [3:0] species;
        input lower_row;
        begin
            case (species)
                PKMN_BULBASAUR: second_column = 5'd13;
                PKMN_PIKACHU: second_column = lower_row ? 5'd10 : 5'd14;
                PKMN_AXEW: second_column = lower_row ? 5'd10 : 5'd14;
                PKMN_MEW: second_column = 5'd10;
                default: second_column = 5'd11;
            endcase
        end
    endfunction
    wire [8:0] ATK_COL1_X = TXT_X0 + 9'd8 * second_column(active_pkmn, cursor_row);
    localparam [7:0] ATK_ROW0_Y = TXT_Y0 - 8'd4;   // vertically centered on 8px text row
    localparam [7:0] ATK_ROW1_Y = TXT_Y0 + 8'd20;  // vertically centered on second 8px text row

    localparam [8:0] BAG_COL0_X = TXT_X0 + 9'd16;  // 139 ("POTION")
    localparam [7:0] BAG_ROW0_Y = TXT_Y0 - 8'd4;

    localparam [8:0] NONE_COL0_X = btn0_x - ARROW_W - 9'd1; // 136 - 13 - 1 = 122
    localparam [8:0] NONE_COL1_X = btn1_x - ARROW_W - 9'd1; // 216 - 13 - 1 = 202
    localparam [7:0] NONE_ROW0_Y = btn0_y + ((btn_h - ARROW_H) >> 1); // 182 + 4 = 186
    localparam [7:0] NONE_ROW1_Y = btn2_y + ((btn_h - ARROW_H) >> 1); // 206 + 4 = 210

    localparam [8:0] ATK_ARROW_COL0_X = ATK_COL0_X - ARROW_W - 9'd1;
    wire [8:0] ATK_ARROW_COL1_X = ATK_COL1_X - ARROW_W - 9'd1;
    localparam [8:0] BAG_ARROW_COL0_X = BAG_COL0_X - ARROW_W - 9'd1; // 139 - 13 - 1 = 125

    localparam [8:0] PKMN_ARROW_X0 = PKMN_PREV_X0 + opp_sprite_w + 9'd1;
    localparam [7:0] PKMN_ARROW_Y0 = PKMN_PREV_Y0 + ((opp_sprite_h - ARROW_H) >> 1);

    reg [8:0] arrow_x0;
    reg [7:0] arrow_y0;
    always @(*) begin
        arrow_x0 = NONE_COL0_X;
        arrow_y0 = NONE_ROW0_Y;

        case (sub_screen)
            SUB_NONE: begin
                arrow_x0 = cursor_col ? NONE_COL1_X : NONE_COL0_X;
                arrow_y0 = cursor_row ? NONE_ROW1_Y : NONE_ROW0_Y;
            end
            SUB_ATTACK: begin
                arrow_x0 = cursor_col ? ATK_ARROW_COL1_X : ATK_ARROW_COL0_X;
                arrow_y0 = cursor_row ? ATK_ROW1_Y : ATK_ROW0_Y;
            end
            SUB_BAG: begin
                arrow_x0 = BAG_ARROW_COL0_X;
                arrow_y0 = BAG_ROW0_Y;
            end
            SUB_PKMN: begin
                arrow_x0 = PKMN_ARROW_X0;
                arrow_y0 = PKMN_ARROW_Y0;
            end
            default: begin
                arrow_x0 = NONE_COL0_X;
                arrow_y0 = NONE_ROW0_Y;
            end
        endcase
    end

    wire inside_arrow = uses_arrow &&
                        (x_counter >= arrow_x0) && (x_counter < (arrow_x0 + ARROW_W)) &&
                        (y_counter >= arrow_y0) && (y_counter < (arrow_y0 + ARROW_H));

    wire [17:0] arrow_linear = ((y_counter - arrow_y0) * ARROW_W) + (x_counter - arrow_x0);
    wire [ARROW_ADDR_W-1:0] arrow_addr = inside_arrow ?
        arrow_linear[ARROW_ADDR_W-1:0] : {ARROW_ADDR_W{1'b0}};

    // 8x8 Text Overlay: current/max HP + Active-Pokemon Moves in SUB_ATTACK
    wire inside_plr_hp_txt = in_battle &&
                             (x_counter >= PLR_HP_TXT_X0) && (x_counter < (PLR_HP_TXT_X0 + 9'd56)) &&
                             (y_counter >= PLR_HP_TXT_Y0) && (y_counter < (PLR_HP_TXT_Y0 + 8'd8));

    wire inside_opp_hp_txt = in_battle && (!uses_pkmn_ovl) &&
                             (x_counter >= OPP_HP_TXT_X0) && (x_counter < (OPP_HP_TXT_X0 + 9'd56)) &&
                             (y_counter >= OPP_HP_TXT_Y0) && (y_counter < (OPP_HP_TXT_Y0 + 8'd8));

    wire inside_hp_txt = inside_plr_hp_txt || inside_opp_hp_txt;

    wire [8:0] hp_txt_val = inside_plr_hp_txt ? active_hp : active_opp_hp;
    wire [8:0] hp_txt_x0  = inside_plr_hp_txt ? PLR_HP_TXT_X0 : OPP_HP_TXT_X0;
    wire [7:0] hp_txt_y0  = inside_plr_hp_txt ? PLR_HP_TXT_Y0 : OPP_HP_TXT_Y0;

    wire [8:0] hp_txt_dx  = x_counter - hp_txt_x0;
    wire [2:0] hp_char_idx = hp_txt_dx[5:3]; 
    wire [2:0] hp_glyph_x  = hp_txt_dx[2:0]; 
    wire [2:0] hp_glyph_y  = y_counter - hp_txt_y0; 

    wire [8:0] hp_txt_max = inside_plr_hp_txt ? active_max_hp : opp_max_hp;
    // Right-align the numerator and left-align the denominator at the slash.
    wire [8:0] hp_number = hp_char_idx < 3'd3 ? hp_txt_val : hp_txt_max;
    wire [7:0] hp_hundreds = "0" + hp_number / 9'd100;
    wire [7:0] hp_tens     = "0" + (hp_number / 9'd10) % 9'd10;
    wire [7:0] hp_ones     = "0" + hp_number % 9'd10;
    wire has_hundreds = hp_number >= 9'd100;
    wire has_tens     = hp_number >= 9'd10;

    reg [7:0] hp_char_code;
    always @(*) begin
        case (hp_char_idx)
            3'd0: hp_char_code = has_hundreds ? hp_hundreds : " ";
            3'd1: hp_char_code = has_tens ? hp_tens : " ";
            3'd2: hp_char_code = hp_ones;
            3'd3: hp_char_code = "/";
            3'd4: hp_char_code = has_hundreds ? hp_hundreds : (has_tens ? hp_tens : hp_ones);
            3'd5: hp_char_code = has_hundreds ? hp_tens : (has_tens ? hp_ones : " ");
            3'd6: hp_char_code = has_hundreds ? hp_ones : " ";
            default: hp_char_code = " ";
        endcase
    end

    wire inside_menu_text = in_battle && in_sub_screen &&
                            (x_counter >= TXT_X0) && (x_counter < (TXT_X0 + TXT_W)) &&
                            (y_counter >= TXT_Y0) && (y_counter < (TXT_Y0 + TXT_H));

    wire [8:0] txt_dx = x_counter - TXT_X0;
    wire [7:0] txt_dy = y_counter - TXT_Y0;

    reg [2:0] txt_row;
    reg [7:0] line_y;
    always @(*) begin
        if (sub_screen == SUB_ATTACK) begin
            if (txt_dy < 8'd24) begin
                txt_row = 3'd0;
                line_y  = txt_dy;
            end
            else begin
                txt_row = 3'd1;
                line_y  = txt_dy - 8'd24;
            end
        end
        else begin
            if (txt_dy < 8'd12) begin
                txt_row = 3'd0;
                line_y  = txt_dy;
            end
            else if (txt_dy < 8'd24) begin
                txt_row = 3'd1;
                line_y  = txt_dy - 8'd12;
            end
            else begin
                txt_row = 3'd2;
                line_y  = txt_dy - 8'd24;
            end
        end
    end

    wire       menu_glyph_active = inside_menu_text && (line_y < 8'd8);
    wire [4:0] txt_col           = txt_dx[7:3]; 
    wire [2:0] menu_glyph_x      = txt_dx[2:0]; 
    wire [2:0] menu_glyph_y      = line_y[2:0]; 

    function [7:0] move_char;
        input [5:0] id;
        input [4:0] col;
        begin
            case (id)
                Ember: begin // EMBER
                    case (col)
                        5'd0: move_char = "E";
                        5'd1: move_char = "M";
                        5'd2: move_char = "B";
                        5'd3: move_char = "E";
                        5'd4: move_char = "R";
                        default: move_char = " ";
                    endcase
                end
                Scratch: begin // SCRATCH
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "C";
                        5'd2: move_char = "R";
                        5'd3: move_char = "A";
                        5'd4: move_char = "T";
                        5'd5: move_char = "C";
                        5'd6: move_char = "H";
                        default: move_char = " ";
                    endcase
                end
                Tackle: begin // TACKLE
                    case (col)
                        5'd0: move_char = "T";
                        5'd1: move_char = "A";
                        5'd2: move_char = "C";
                        5'd3: move_char = "K";
                        5'd4: move_char = "L";
                        5'd5: move_char = "E";
                        default: move_char = " ";
                    endcase
                end
                Vine_Whip: begin // VINE WHIP
                    case (col)
                        5'd0: move_char = "V";
                        5'd1: move_char = "I";
                        5'd2: move_char = "N";
                        5'd3: move_char = "E";
                        5'd5: move_char = "W";
                        5'd6: move_char = "H";
                        5'd7: move_char = "I";
                        5'd8: move_char = "P";
                        default: move_char = " ";
                    endcase
                end
                Razor_Leaf: begin // RAZOR LEAF
                    case (col)
                        5'd0: move_char = "R";
                        5'd1: move_char = "A";
                        5'd2: move_char = "Z";
                        5'd3: move_char = "O";
                        5'd4: move_char = "R";
                        5'd6: move_char = "L";
                        5'd7: move_char = "E";
                        5'd8: move_char = "A";
                        5'd9: move_char = "F";
                        default: move_char = " ";
                    endcase
                end
                Water_Gun: begin // WATER GUN
                    case (col)
                        5'd0: move_char = "W";
                        5'd1: move_char = "A";
                        5'd2: move_char = "T";
                        5'd3: move_char = "E";
                        5'd4: move_char = "R";
                        5'd6: move_char = "G";
                        5'd7: move_char = "U";
                        5'd8: move_char = "N";
                        default: move_char = " ";
                    endcase
                end
                Mud_Shot: begin // MUD SHOT
                    case (col)
                        5'd0: move_char = "M";
                        5'd1: move_char = "U";
                        5'd2: move_char = "D";
                        5'd4: move_char = "S";
                        5'd5: move_char = "H";
                        5'd6: move_char = "O";
                        5'd7: move_char = "T";
                        default: move_char = " ";
                    endcase
                end
                Growl: begin // GROWL
                    case (col)
                        5'd0: move_char = "G";
                        5'd1: move_char = "R";
                        5'd2: move_char = "O";
                        5'd3: move_char = "W";
                        5'd4: move_char = "L";
                        default: move_char = " ";
                    endcase
                end
                Swords_Dance: begin // SWORDS DANCE
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "W";
                        5'd2: move_char = "O";
                        5'd3: move_char = "R";
                        5'd4: move_char = "D";
                        5'd5: move_char = "S";
                        5'd7: move_char = "D";
                        5'd8: move_char = "A";
                        5'd9: move_char = "N";
                        5'd10: move_char = "C";
                        5'd11: move_char = "E";
                        default: move_char = " ";
                    endcase
                end
                Tail_Whip: begin // TAIL WHIP
                    case (col)
                        5'd0: move_char = "T";
                        5'd1: move_char = "A";
                        5'd2: move_char = "I";
                        5'd3: move_char = "L";
                        5'd5: move_char = "W";
                        5'd6: move_char = "H";
                        5'd7: move_char = "I";
                        5'd8: move_char = "P";
                        default: move_char = " ";
                    endcase
                end
                Scary_Face: begin // SCARY FACE
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "C";
                        5'd2: move_char = "A";
                        5'd3: move_char = "R";
                        5'd4: move_char = "Y";
                        5'd6: move_char = "F";
                        5'd7: move_char = "A";
                        5'd8: move_char = "C";
                        5'd9: move_char = "E";
                        default: move_char = " ";
                    endcase
                end
                Thunderbolt: begin // THUNDERBOLT
                    case (col)
                        5'd0: move_char = "T";
                        5'd1: move_char = "H";
                        5'd2: move_char = "U";
                        5'd3: move_char = "N";
                        5'd4: move_char = "D";
                        5'd5: move_char = "E";
                        5'd6: move_char = "R";
                        5'd7: move_char = "B";
                        5'd8: move_char = "O";
                        5'd9: move_char = "L";
                        5'd10: move_char = "T";
                        default: move_char = " ";
                    endcase
                end
                Slam: begin // SLAM
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "L";
                        5'd2: move_char = "A";
                        5'd3: move_char = "M";
                        default: move_char = " ";
                    endcase
                end
                Psychic: begin // PSYCHIC
                    case (col)
                        5'd0: move_char = "P";
                        5'd1: move_char = "S";
                        5'd2: move_char = "Y";
                        5'd3: move_char = "C";
                        5'd4: move_char = "H";
                        5'd5: move_char = "I";
                        5'd6: move_char = "C";
                        default: move_char = " ";
                    endcase
                end
                Surf: begin // SURF
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "U";
                        5'd2: move_char = "R";
                        5'd3: move_char = "F";
                        default: move_char = " ";
                    endcase
                end
                Dragon_Claw: begin // DRAGON CLAW
                    case (col)
                        5'd0: move_char = "D";
                        5'd1: move_char = "R";
                        5'd2: move_char = "A";
                        5'd3: move_char = "G";
                        5'd4: move_char = "O";
                        5'd5: move_char = "N";
                        5'd7: move_char = "C";
                        5'd8: move_char = "L";
                        5'd9: move_char = "A";
                        5'd10: move_char = "W";
                        default: move_char = " ";
                    endcase
                end
                Slash: begin // SLASH
                    case (col)
                        5'd0: move_char = "S";
                        5'd1: move_char = "L";
                        5'd2: move_char = "A";
                        5'd3: move_char = "S";
                        5'd4: move_char = "H";
                        default: move_char = " ";
                    endcase
                end
                Leer: begin // LEER
                    case (col)
                        5'd0: move_char = "L";
                        5'd1: move_char = "E";
                        5'd2: move_char = "E";
                        5'd3: move_char = "R";
                        default: move_char = " ";
                    endcase
                end
                Aura_Sphere: begin // AURA SPHERE
                    case (col)
                        5'd0: move_char = "A";
                        5'd1: move_char = "U";
                        5'd2: move_char = "R";
                        5'd3: move_char = "A";
                        5'd5: move_char = "S";
                        5'd6: move_char = "P";
                        5'd7: move_char = "H";
                        5'd8: move_char = "E";
                        5'd9: move_char = "R";
                        5'd10: move_char = "E";
                        default: move_char = " ";
                    endcase
                end
                default: move_char = " ";
            endcase
        end
    endfunction

    wire [4:0] right_text_col = second_column(active_pkmn, txt_row[0]);
    wire right_column = txt_col >= right_text_col;
    wire [1:0] text_slot = {txt_row[0], right_column};
    wire [5:0] move_id = menu_moves[6 * text_slot +: 6];
    wire [4:0] label_index = txt_col - (right_column ? right_text_col : 5'd1);
    wire [7:0] move_char_code = move_char(show_move ? active_move : move_id,
                                          show_move ? txt_col : label_index);

    // First message line reads YOUR or FOE, followed by the species and USED.
    wire [3:0] attacker = player_attacking ? active_pkmn : active_opp_pkmn;
    wire [4:0] species_start_col = player_attacking ? 5'd5 : 5'd4;
    function [7:0] species_used_char;
        input [3:0] species;
        input [4:0] col;
        begin
            case (species)
                PKMN_CHARMANDER: begin // CHARMANDER USED
                    case (col)
                        5'd0: species_used_char = "C";
                        5'd1: species_used_char = "H";
                        5'd2: species_used_char = "A";
                        5'd3: species_used_char = "R";
                        5'd4: species_used_char = "M";
                        5'd5: species_used_char = "A";
                        5'd6: species_used_char = "N";
                        5'd7: species_used_char = "D";
                        5'd8: species_used_char = "E";
                        5'd9: species_used_char = "R";
                        5'd11: species_used_char = "U";
                        5'd12: species_used_char = "S";
                        5'd13: species_used_char = "E";
                        5'd14: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                PKMN_BULBASAUR: begin // BULBASAUR USED
                    case (col)
                        5'd0: species_used_char = "B";
                        5'd1: species_used_char = "U";
                        5'd2: species_used_char = "L";
                        5'd3: species_used_char = "B";
                        5'd4: species_used_char = "A";
                        5'd5: species_used_char = "S";
                        5'd6: species_used_char = "A";
                        5'd7: species_used_char = "U";
                        5'd8: species_used_char = "R";
                        5'd10: species_used_char = "U";
                        5'd11: species_used_char = "S";
                        5'd12: species_used_char = "E";
                        5'd13: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                PKMN_SQUIRTLE: begin // SQUIRTLE USED
                    case (col)
                        5'd0: species_used_char = "S";
                        5'd1: species_used_char = "Q";
                        5'd2: species_used_char = "U";
                        5'd3: species_used_char = "I";
                        5'd4: species_used_char = "R";
                        5'd5: species_used_char = "T";
                        5'd6: species_used_char = "L";
                        5'd7: species_used_char = "E";
                        5'd9: species_used_char = "U";
                        5'd10: species_used_char = "S";
                        5'd11: species_used_char = "E";
                        5'd12: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                PKMN_PIKACHU: begin // PIKACHU USED
                    case (col)
                        5'd0: species_used_char = "P";
                        5'd1: species_used_char = "I";
                        5'd2: species_used_char = "K";
                        5'd3: species_used_char = "A";
                        5'd4: species_used_char = "C";
                        5'd5: species_used_char = "H";
                        5'd6: species_used_char = "U";
                        5'd8: species_used_char = "U";
                        5'd9: species_used_char = "S";
                        5'd10: species_used_char = "E";
                        5'd11: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                PKMN_AXEW: begin // AXEW USED
                    case (col)
                        5'd0: species_used_char = "A";
                        5'd1: species_used_char = "X";
                        5'd2: species_used_char = "E";
                        5'd3: species_used_char = "W";
                        5'd5: species_used_char = "U";
                        5'd6: species_used_char = "S";
                        5'd7: species_used_char = "E";
                        5'd8: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                PKMN_MEW: begin // MEW USED
                    case (col)
                        5'd0: species_used_char = "M";
                        5'd1: species_used_char = "E";
                        5'd2: species_used_char = "W";
                        5'd4: species_used_char = "U";
                        5'd5: species_used_char = "S";
                        5'd6: species_used_char = "E";
                        5'd7: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
                default: begin // POKEMON USED
                    case (col)
                        5'd0: species_used_char = "P";
                        5'd1: species_used_char = "O";
                        5'd2: species_used_char = "K";
                        5'd3: species_used_char = "E";
                        5'd4: species_used_char = "M";
                        5'd5: species_used_char = "O";
                        5'd6: species_used_char = "N";
                        5'd8: species_used_char = "U";
                        5'd9: species_used_char = "S";
                        5'd10: species_used_char = "E";
                        5'd11: species_used_char = "D";
                        default: species_used_char = " ";
                    endcase
                end
            endcase
        end
    endfunction

    // Both prompts start with ENTER. Their remaining columns depend on the screen.
    function [7:0] prompt_char;
        input title_prompt;
        input [4:0] col;
        begin
            case (col)
                5'd0: prompt_char = "E";
                5'd1: prompt_char = "N";
                5'd2: prompt_char = "T";
                5'd3: prompt_char = "E";
                5'd4: prompt_char = "R";
                default: begin
                    if (title_prompt) begin // ENTER FOR TITLE
                        case (col)
                            5'd6: prompt_char = "F";
                            5'd7: prompt_char = "O";
                            5'd8: prompt_char = "R";
                            5'd10: prompt_char = "T";
                            5'd11: prompt_char = "I";
                            5'd12: prompt_char = "T";
                            5'd13: prompt_char = "L";
                            5'd14: prompt_char = "E";
                            default: prompt_char = " ";
                        endcase
                    end else begin // ENTER TO CONTINUE
                        case (col)
                            5'd6: prompt_char = "T";
                            5'd7: prompt_char = "O";
                            5'd9: prompt_char = "C";
                            5'd10: prompt_char = "O";
                            5'd11: prompt_char = "N";
                            5'd12: prompt_char = "T";
                            5'd13: prompt_char = "I";
                            5'd14: prompt_char = "N";
                            5'd15: prompt_char = "U";
                            5'd16: prompt_char = "E";
                            default: prompt_char = " ";
                        endcase
                    end
                end
            endcase
        end
    endfunction

    reg [7:0] menu_char_code;
    always @(*) begin
        menu_char_code = " ";
        if (menu_glyph_active) begin
            if (show_move) begin
                case (txt_row)
                    3'd0: begin
                        if (txt_col >= species_start_col)
                            menu_char_code = species_used_char(attacker, txt_col - species_start_col);
                        else begin
                            case (txt_col)
                                5'd0: menu_char_code = player_attacking ? "Y" : "F";
                                5'd1: menu_char_code = "O";
                                5'd2: menu_char_code = player_attacking ? "U" : "E";
                                5'd3: menu_char_code = player_attacking ? "R" : " ";
                                default: menu_char_code = " ";
                            endcase
                        end
                    end
                    3'd1: menu_char_code = move_char_code;
                    3'd2: menu_char_code = prompt_char(1'b0, txt_col);
                    default: menu_char_code = " ";
                endcase
            end else if (attack_screen) begin
                menu_char_code = move_char_code;
            end else if (bag_screen && txt_row == 3'd0) begin // POTION
                case (txt_col)
                    5'd2: menu_char_code = "P";
                    5'd3: menu_char_code = "O";
                    5'd4: menu_char_code = "T";
                    5'd5: menu_char_code = "I";
                    5'd6: menu_char_code = "O";
                    5'd7: menu_char_code = "N";
                    default: menu_char_code = " ";
                endcase
            end
        end
    end

    // A 200 x 150 opaque rectangle centered in the 320 x 240 framebuffer.
    localparam [8:0] RESULT_X = 9'd60, RESULT_W = 9'd200;
    localparam [7:0] RESULT_Y = 8'd45, RESULT_H = 8'd150;
    wire inside_result = show_result &&
                         x_counter >= RESULT_X && x_counter < RESULT_X + RESULT_W &&
                         y_counter >= RESULT_Y && y_counter < RESULT_Y + RESULT_H;

    // Game_Over follows a final knockout. The last attacker remains latched
    // until a new battle starts, so it also identifies the winning side.
    // Center a 16 x 16 heading and an 8 x 8 prompt using the same font.
    wire [8:0] heading_dx = x_counter - (player_attacking ? 9'd104 : 9'd96);
    wire [7:0] heading_dy = y_counter - 8'd100;
    wire [8:0] prompt_dx = x_counter - 9'd100;
    wire [7:0] prompt_dy = y_counter - 8'd132;
    wire in_heading = heading_dx < 9'd128 && heading_dy < 8'd16;
    wire in_prompt  = prompt_dx < 9'd120 && prompt_dy < 8'd8;
    reg [7:0] result_char;
    always @(*) begin
        if (in_heading) begin // YOU WIN or YOU LOSE
            case (heading_dx[6:4])
                3'd0: result_char = "Y";
                3'd1: result_char = "O";
                3'd2: result_char = "U";
                3'd4: result_char = player_attacking ? "W" : "L";
                3'd5: result_char = player_attacking ? "I" : "O";
                3'd6: result_char = player_attacking ? "N" : "S";
                3'd7: result_char = player_attacking ? " " : "E";
                default: result_char = " ";
            endcase
        end else begin
            result_char = prompt_char(1'b1, {1'b0, prompt_dx[6:3]});
        end
    end

    wire       any_glyph_active = inside_result ? (in_heading || in_prompt) :
                                                  (inside_hp_txt || menu_glyph_active);
    wire [7:0] active_char_code = inside_result ? result_char :
                                                  (inside_hp_txt ? hp_char_code : menu_char_code);
    wire [2:0] active_glyph_x   = inside_result ? (in_heading ? heading_dx[3:1] : prompt_dx[2:0]) :
                                                  (inside_hp_txt ? hp_glyph_x : menu_glyph_x);
    wire [2:0] active_glyph_y   = inside_result ? (in_heading ? heading_dy[3:1] : prompt_dy[2:0]) :
                                                  (inside_hp_txt ? hp_glyph_y : menu_glyph_y);
    
    reg [7:0] font_row_bits;
    always @(posedge CLOCK_50)
        font_row_bits <= glyph_row(active_char_code, active_glyph_y);

    // 1-cycle alignment fix: font_row_bits arrives 1 cycle after char_code/glyph_y
    wire       text_lit_comb = glyph_active_d1 && font_row_bits[3'd7 - glyph_x_d1];
    wire [8:0] text_rgb_comb = hp_text_sel_d1 ? 9'b000_000_000 :
                               (sub_screen_d1 == SUB_PKMN) ? 9'b000_000_000 : 9'b111_111_111;

    wire inside_btn0_q = inside_btn_q[0];
    wire inside_btn1_q = inside_btn_q[1];
    wire inside_btn2_q = inside_btn_q[2];
    wire inside_btn3_q = inside_btn_q[3];
    wire any_region_q  = inside_sprite_q || inside_opp_sprite_q || inside_pkmn_preview_q ||
                         (|inside_btn_q) || inside_attack_panel_q || inside_pkmn_ovl_q ||
                         inside_arrow_q || inside_hp_bar_q || inside_result_q;

    // Priority mux for UI elements:
    // text > arrow > pokedex preview sprite > sub-screen overlays > buttons > hp bars > opponent sprite > player sprite
    reg active_trans;
    reg [8:0] active_color;
    always @(*) begin
        if (inside_result_q) begin
            active_trans = 1'b1;
            active_color = text_lit_comb ? 9'h1FF : 9'h000;
        end
        else if (hp_text_sel_d1) begin
            active_trans = 1'b1;
            active_color = text_lit_comb ? 9'h000 : 9'h1FF;
        end
        else if (text_lit_comb) begin
            active_trans = 1'b1;
            active_color = text_rgb_comb;
        end
        else if (inside_arrow_q && (arrow_trans == 1'b1)) begin
            active_trans = 1'b1;
            active_color = arrow_color;
        end
        else if (inside_pkmn_preview_q && (pkmn_sel_trans == 1'b1)) begin
            active_trans = 1'b1;
            active_color = pkmn_sel_color;
        end
        else if (inside_attack_panel_q) begin
            active_trans = panel_trans;
            active_color = panel_color;
        end
        else if (inside_pkmn_ovl_q) begin
            active_trans = pkmn_ovl_trans;
            active_color = pkmn_ovl_color;
        end
        else if (inside_btn0_q) begin
            active_trans = btn0_data[9];
            active_color = btn0_data[8:0];
        end
        else if (inside_btn1_q) begin
            active_trans = btn1_data[9];
            active_color = btn1_data[8:0];
        end
        else if (inside_btn2_q) begin
            active_trans = btn2_data[9];
            active_color = btn2_data[8:0];
        end
        else if (inside_btn3_q) begin
            active_trans = btn3_data[9];
            active_color = btn3_data[8:0];
        end
        else if (inside_hp_bar_q) begin
            active_trans = 1'b1;
            active_color = hp_bar_color_q;
        end
        else if (inside_opp_sprite_q) begin
            active_trans = active_opp_trans;
            active_color = active_opp_color;
        end
        else begin
            active_trans = active_pkmn_trans;
            active_color = active_pkmn_color;
        end
    end

    // Bit [9] == 1'b1 indicates opaque
    wire pixel_is_opaque = (any_region_q && (active_trans == 1'b1)) || text_lit_comb || hp_text_sel_d1;

    wire [8:0] color;
    wire [nX-1:0] X;
    wire [nY-1:0] Y;
    wire write;

    wire draw_start   = (scan_state == S_DRAW_START);
    wire restoring_bg = (scan_state == S_RESTORE_BG);
    wire draw_ui      = (scan_state == S_DRAW_UI);

    assign LEDR[9:8] = active_opp_pkmn[1:0]; // Opponent state debug (0=Charmander, 1=Bulbasaur, 2=Squirtle)
    assign LEDR[7:6] = active_pkmn[1:0];     // Player state debug (0=Charmander, 1=Bulbasaur, 2=Squirtle)
    assign LEDR[5]   = in_battle;

    // A change during either drawing pass restarts at pixel (0,0). Once the
    // game settles, both passes finish with a consistent view of the latest state.
    wire [55:0] view = {show_result, show_move, in_battle, idle, sub_screen, cursor, active_pkmn, active_opp_pkmn,
                        pkmn_sel_pkmn, active_hp, active_max_hp, active_opp_hp, opp_max_hp};
    reg [55:0] last_view;
    always @(posedge CLOCK_50) begin
        last_view <= view;
        if (!KEY[0] || view != last_view) begin
            scan_state <= (KEY[0] && in_battle) ? S_RESTORE_BG : S_DRAW_START;
            x_counter <= 9'd0;
            y_counter <= 8'd0;
        end
        else begin
            case (scan_state)
                S_DRAW_START: begin
                    if (x_counter == 9'd319) begin
                        x_counter <= 9'd0;
                        if (y_counter == 8'd239) begin
                            scan_state <= S_IDLE;
                            y_counter  <= 8'd0;
                        end
                        else begin
                            y_counter <= y_counter + 8'd1;
                        end
                    end
                    else begin
                        x_counter <= x_counter + 9'd1;
                    end
                end

                S_RESTORE_BG: begin
                    if (x_counter == 9'd319) begin
                        x_counter <= 9'd0;
                        if (y_counter == 8'd239) begin
                            scan_state <= S_DRAW_UI;
                            y_counter  <= 8'd0;
                        end
                        else begin
                            y_counter <= y_counter + 8'd1;
                        end
                    end
                    else begin
                        x_counter <= x_counter + 9'd1;
                    end
                end

                S_DRAW_UI: begin
                    if (x_counter == 9'd319) begin
                        x_counter <= 9'd0;
                        if (y_counter == 8'd239) begin
                            scan_state <= S_IDLE;
                            y_counter  <= 8'd0;
                        end
                        else begin
                            y_counter <= y_counter + 8'd1;
                        end
                    end
                    else begin
                        x_counter <= x_counter + 9'd1;
                    end
                end

                S_IDLE: begin
                    x_counter <= 9'd0;
                    y_counter <= 8'd0;
                end

                default: begin
                    scan_state <= S_IDLE;
                    x_counter  <= 9'd0;
                    y_counter  <= 8'd0;
                end
            endcase
        end

        // 1-cycle alignment with synchronous ROM outputs
        x_q                   <= x_counter;
        y_q                   <= y_counter;
        draw_start_q          <= draw_start;
        restoring_bg_q        <= restoring_bg;
        draw_ui_q             <= draw_ui;
        inside_sprite_q       <= inside_sprite;
        inside_opp_sprite_q   <= inside_opp_sprite;
        inside_pkmn_preview_q <= inside_pkmn_preview;
        inside_btn_q          <= {inside_btn3, inside_btn2, inside_btn1, inside_btn0};
        inside_attack_panel_q <= inside_attack_panel;
        inside_pkmn_ovl_q     <= inside_pkmn_ovl;
        inside_arrow_q        <= inside_arrow;
        inside_result_q       <= inside_result;

        inside_hp_bar_q       <= inside_hp_bar;
        hp_bar_color_q        <= hp_bar_color_comb;

        glyph_active_d1       <= any_glyph_active;
        glyph_x_d1            <= active_glyph_x;
        sub_screen_d1         <= sub_screen;
        hp_text_sel_d1        <= inside_hp_txt;
    end

    assign color = draw_start_q   ? start_rgb     :
                   restoring_bg_q ? active_bg_rgb :
                                    active_color;
    assign X     = x_q;
    assign Y     = y_q;
    assign write = draw_start_q || restoring_bg_q || (draw_ui_q && pixel_is_opaque);

    // Full-screen Start Screen ROM (320x240, 9-bit RGB initialized with your start screen .mif)
    start_ROM rom_start (
        .address(full_screen_addr),
        .clock(CLOCK_50),
        .q(start_rgb)
    );

    // Full-screen Battle Background ROM (320x240, 9-bit RGB initialized with background.mif)
    background_ROM rom_bg (
        .address(full_screen_addr),
        .clock(CLOCK_50),
        .q(bg_rgb)
    );

    // Attack / Bag Panel Overlay ROM (initialized with Attack_buttons.mif)
    attack_ROM rom_attack_panel (
        .address(attack_panel_addr),
        .clock(CLOCK_50),
        .q(attack_panel_data)
    );

    // Pokedex Button-Area Overlay ROM (initialized with your pokedex overlay .mif)
    pokedex_ROM rom_pokedex_ovl (
        .address(pokedex_ovl_addr),
        .clock(CLOCK_50),
        .q(pokedex_ovl_data)
    );

    // Selector Arrow ROM 
    arrow_ROM rom_arrow (
        .address(arrow_addr),
        .clock(CLOCK_50),
        .q(arrow_data)
    );

    // Player sprite ROMs
    charmander_ROM rom_screen1 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data1)
    );

    bulbasaur_ROM rom_screen2 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data2)
    );

    squirtle_ROM rom_screen3 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data3)
    );

    pikachu_ROM rom_screen4 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data4)
    );

    axew_ROM rom_screen5 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data5)
    );

    mew_ROM rom_screen6 (
        .address(sprite_rom_address),
        .clock(CLOCK_50),
        .q(rom_data6)
    );

    // Opponent sprite ROMs
    charmander_opp_ROM rom_opp_screen1 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data1)
    );

    bulbasaur_opp_ROM rom_opp_screen2 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data2)
    );

    squirtle_opp_ROM rom_opp_screen3 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data3)
    );

    pikachu_opp_ROM rom_opp_screen4 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data4)
    );

    axew_opp_ROM rom_opp_screen5 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data5)
    );

    mew_opp_ROM rom_opp_screen6 (
        .address(opp_sprite_rom_address),
        .clock(CLOCK_50),
        .q(opp_rom_data6)
    );

    // 4 Button ROMs
    fight_ROM rom_btn0 (
        .address(btn0_addr),
        .clock(CLOCK_50),
        .q(btn0_data)
    );

    pokemon_ROM rom_btn1 (
        .address(btn1_addr),
        .clock(CLOCK_50),
        .q(btn1_data)
    );

    bag_ROM rom_btn2 (
        .address(btn2_addr),
        .clock(CLOCK_50),
        .q(btn2_data)
    );

    run_ROM rom_btn3 (
        .address(btn3_addr),
        .clock(CLOCK_50),
        .q(btn3_data)
    );

    // Instantiate the VGA adapter
    vga_adapter VGA (
        .resetn(KEY[0]),
        .clock(CLOCK_50),
        .color(color),
        .x(X),
        .y(Y),
        .write(write),
        .VGA_R(VGA_R),
        .VGA_G(VGA_G),
        .VGA_B(VGA_B),
        .VGA_HS(VGA_HS),
        .VGA_VS(VGA_VS),
        .VGA_BLANK_N(VGA_BLANK_N),
        .VGA_SYNC_N(VGA_SYNC_N),
        .VGA_CLK(VGA_CLK)
    );
    defparam VGA.BACKGROUND_IMAGE = "./MIF/start.mif";

    // Each lookup returns one horizontal row of an 8x8 character.
    function [7:0] glyph_row;
        input [7:0] char_code;
        input [2:0] row;
        reg [7:0] norm_char;
        begin
            norm_char = ((char_code >= "a") && (char_code <= "z")) ?
                        char_code - ("a" - "A") : char_code;
            case (norm_char)
                " ": glyph_row = 8'b0000_0000; // ' '
                ".": glyph_row = (row == 5 || row == 6) ? 8'b0001_1000 : 8'b0;
                "/": case (row)
                    3'd0: glyph_row = 8'b0000_0110;
                    3'd1: glyph_row = 8'b0000_1100;
                    3'd2: glyph_row = 8'b0001_1000;
                    3'd3: glyph_row = 8'b0011_0000;
                    3'd4: glyph_row = 8'b0110_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b0000_0000;
                    default: glyph_row = 8'b0000_0000;
                endcase

                // Digits '0' - '9'
                "0": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_1110;
                    3'd3: glyph_row = 8'b1101_0110;
                    3'd4: glyph_row = 8'b1110_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "1": case (row)
                    3'd0: glyph_row = 8'b0001_1000;
                    3'd1: glyph_row = 8'b0011_1000;
                    3'd2: glyph_row = 8'b0111_1000;
                    3'd3: glyph_row = 8'b0001_1000;
                    3'd4: glyph_row = 8'b0001_1000;
                    3'd5: glyph_row = 8'b0001_1000;
                    3'd6: glyph_row = 8'b0111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "2": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b0000_0110;
                    3'd3: glyph_row = 8'b0001_1100;
                    3'd4: glyph_row = 8'b0110_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "3": case (row)
                    3'd0: glyph_row = 8'b1111_1100;
                    3'd1: glyph_row = 8'b0000_0110;
                    3'd2: glyph_row = 8'b0000_0110;
                    3'd3: glyph_row = 8'b0011_1100;
                    3'd4: glyph_row = 8'b0000_0110;
                    3'd5: glyph_row = 8'b0000_0110;
                    3'd6: glyph_row = 8'b1111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "4": case (row)
                    3'd0: glyph_row = 8'b0000_1100;
                    3'd1: glyph_row = 8'b0001_1100;
                    3'd2: glyph_row = 8'b0011_1100;
                    3'd3: glyph_row = 8'b0110_1100;
                    3'd4: glyph_row = 8'b1111_1110;
                    3'd5: glyph_row = 8'b0000_1100;
                    3'd6: glyph_row = 8'b0000_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "5": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b1100_0000;
                    3'd2: glyph_row = 8'b1111_1100;
                    3'd3: glyph_row = 8'b0000_0110;
                    3'd4: glyph_row = 8'b0000_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "6": case (row)
                    3'd0: glyph_row = 8'b0011_1100;
                    3'd1: glyph_row = 8'b0110_0000;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "7": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b0000_1100;
                    3'd3: glyph_row = 8'b0001_1000;
                    3'd4: glyph_row = 8'b0011_0000;
                    3'd5: glyph_row = 8'b0011_0000;
                    3'd6: glyph_row = 8'b0011_0000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "8": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b0111_1100;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "9": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b0111_1110;
                    3'd4: glyph_row = 8'b0000_0110;
                    3'd5: glyph_row = 8'b0000_1100;
                    3'd6: glyph_row = 8'b0111_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase

                // Letters 'A' - 'Z'
                "A": case (row)
                    3'd0: glyph_row = 8'b0011_1000;
                    3'd1: glyph_row = 8'b0110_1100;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1111_1110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "B": case (row)
                    3'd0: glyph_row = 8'b1111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "C": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1100_0000;
                    3'd4: glyph_row = 8'b1100_0000;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "D": case (row)
                    3'd0: glyph_row = 8'b1111_1000;
                    3'd1: glyph_row = 8'b1100_1100;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1100_0110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_1100;
                    3'd6: glyph_row = 8'b1111_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "E": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b1100_0000;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1100_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "F": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b1100_0000;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1100_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1100_0000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "G": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1100_1110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "H": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1111_1110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "I": case (row)
                    3'd0: glyph_row = 8'b0111_1110;
                    3'd1: glyph_row = 8'b0001_1000;
                    3'd2: glyph_row = 8'b0001_1000;
                    3'd3: glyph_row = 8'b0001_1000;
                    3'd4: glyph_row = 8'b0001_1000;
                    3'd5: glyph_row = 8'b0001_1000;
                    3'd6: glyph_row = 8'b0111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "J": case (row)
                    3'd0: glyph_row = 8'b0011_1110;
                    3'd1: glyph_row = 8'b0000_1100;
                    3'd2: glyph_row = 8'b0000_1100;
                    3'd3: glyph_row = 8'b0000_1100;
                    3'd4: glyph_row = 8'b1100_1100;
                    3'd5: glyph_row = 8'b1100_1100;
                    3'd6: glyph_row = 8'b0111_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "K": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_1100;
                    3'd2: glyph_row = 8'b1101_1000;
                    3'd3: glyph_row = 8'b1111_0000;
                    3'd4: glyph_row = 8'b1101_1000;
                    3'd5: glyph_row = 8'b1100_1100;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "L": case (row)
                    3'd0: glyph_row = 8'b1100_0000;
                    3'd1: glyph_row = 8'b1100_0000;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b1100_0000;
                    3'd4: glyph_row = 8'b1100_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "M": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1110_1110;
                    3'd2: glyph_row = 8'b1111_1110;
                    3'd3: glyph_row = 8'b1101_0110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "N": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1110_0110;
                    3'd2: glyph_row = 8'b1111_0110;
                    3'd3: glyph_row = 8'b1101_1110;
                    3'd4: glyph_row = 8'b1100_1110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "O": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1100_0110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "P": case (row)
                    3'd0: glyph_row = 8'b1111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1100_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1100_0000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "Q": case (row)
                    3'd0: glyph_row = 8'b0111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1100_0110;
                    3'd4: glyph_row = 8'b1101_0110;
                    3'd5: glyph_row = 8'b1100_1100;
                    3'd6: glyph_row = 8'b0111_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "R": case (row)
                    3'd0: glyph_row = 8'b1111_1100;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1111_1100;
                    3'd4: glyph_row = 8'b1101_1000;
                    3'd5: glyph_row = 8'b1100_1100;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "S": case (row)
                    3'd0: glyph_row = 8'b0111_1110;
                    3'd1: glyph_row = 8'b1100_0000;
                    3'd2: glyph_row = 8'b1100_0000;
                    3'd3: glyph_row = 8'b0111_1100;
                    3'd4: glyph_row = 8'b0000_0110;
                    3'd5: glyph_row = 8'b0000_0110;
                    3'd6: glyph_row = 8'b1111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "T": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b0001_1000;
                    3'd2: glyph_row = 8'b0001_1000;
                    3'd3: glyph_row = 8'b0001_1000;
                    3'd4: glyph_row = 8'b0001_1000;
                    3'd5: glyph_row = 8'b0001_1000;
                    3'd6: glyph_row = 8'b0001_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "U": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1100_0110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b0111_1100;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "V": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1100_0110;
                    3'd4: glyph_row = 8'b1100_0110;
                    3'd5: glyph_row = 8'b0110_1100;
                    3'd6: glyph_row = 8'b0011_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "W": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b1100_0110;
                    3'd3: glyph_row = 8'b1101_0110;
                    3'd4: glyph_row = 8'b1111_1110;
                    3'd5: glyph_row = 8'b1110_1110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "X": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b0110_1100;
                    3'd3: glyph_row = 8'b0011_1000;
                    3'd4: glyph_row = 8'b0110_1100;
                    3'd5: glyph_row = 8'b1100_0110;
                    3'd6: glyph_row = 8'b1100_0110;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "Y": case (row)
                    3'd0: glyph_row = 8'b1100_0110;
                    3'd1: glyph_row = 8'b1100_0110;
                    3'd2: glyph_row = 8'b0110_1100;
                    3'd3: glyph_row = 8'b0011_1000;
                    3'd4: glyph_row = 8'b0001_1000;
                    3'd5: glyph_row = 8'b0001_1000;
                    3'd6: glyph_row = 8'b0001_1000;
                    default: glyph_row = 8'b0000_0000;
                endcase
                "Z": case (row)
                    3'd0: glyph_row = 8'b1111_1110;
                    3'd1: glyph_row = 8'b0000_1100;
                    3'd2: glyph_row = 8'b0001_1000;
                    3'd3: glyph_row = 8'b0011_0000;
                    3'd4: glyph_row = 8'b0110_0000;
                    3'd5: glyph_row = 8'b1100_0000;
                    3'd6: glyph_row = 8'b1111_1110;
                    default: glyph_row = 8'b0000_0000;
                endcase

                default: glyph_row = 8'b0000_0000;
            endcase
        end
    endfunction
endmodule
