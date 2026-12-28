PROGRAM Operator
(* The operator's side: panel and screen buttons, manual stations, simulation settings, the off-specification
   total, and the panel displays.

   A command comes from a panel button (PB_...) or the screen (HMI_...). Either gives a 0.3 s Cmd_... pulse, long
   enough for every task to see. A screen command clears itself once taken. *)
VAR
    startEdge, stopEdge, threadEdge, resetEdge, breakEdge, lineUpEdge : R_TRIG;
    startTp, stopTp, threadTp, resetTp, breakTp, lineUpTp : TP;
    lineUpDelay : TON;
    autoEdge, decEdge, wtUp, wtDn, moUp, moDn, simEdge, startingEdge : R_TRIG;
    hours, dtp : REAL;
END_VAR
VAR CONSTANT
    PULSE : TIME := T#300MS;
    STEP_STARTING : INT := 1;
    GREEN : INT := 1;
    AMBER : INT := 2;
    RED : INT := 4;
END_VAR

(* ---- commands ---- *)
startEdge(CLK := PB_Start OR HMI_Start);
stopEdge(CLK := NOT PB_Stop_NC OR HMI_Stop);
threadEdge(CLK := PB_Thread OR HMI_Thread);
resetEdge(CLK := PB_Reset OR HMI_Reset);
breakEdge(CLK := PB_Break OR HMI_Break);
lineUpEdge(CLK := PB_LineUp OR HMI_LineUp);
HMI_Start := FALSE;
HMI_Stop := FALSE;
HMI_Thread := FALSE;
HMI_Reset := FALSE;
HMI_Break := FALSE;
HMI_LineUp := FALSE;
startTp(IN := startEdge.Q, PT := PULSE, Q => Cmd_Start);
stopTp(IN := stopEdge.Q, PT := PULSE, Q => Cmd_Stop);
threadTp(IN := threadEdge.Q, PT := PULSE, Q => Cmd_Thread);
resetTp(IN := resetEdge.Q, PT := PULSE, Q => Cmd_Reset);
breakTp(IN := breakEdge.Q, PT := PULSE, Q => Sim_BreakCmd);

(* The line-up: LineUpActive presets every loop and starts the drive, and half a second later, with those commands
   already at the machine, the simulation jumps. *)
lineUpTp(IN := lineUpEdge.Q AND NOT MachineTrip, PT := T#1500MS, Q => LineUpActive);
lineUpDelay(IN := LineUpActive, PT := T#500MS, Q => Sim_LineUpCmd);

(* ---- changeover buttons ---- *)
autoEdge(CLK := PB_QcsAuto);
decEdge(CLK := PB_Decouple);
simEdge(CLK := PB_SimSpeed);
IF autoEdge.Q THEN QcsAuto := NOT QcsAuto; END_IF;
IF decEdge.Q THEN Decouple := NOT Decouple; END_IF;
IF simEdge.Q THEN
    IF SimSpeedSP < 5 THEN SimSpeedSP := 5;
    ELSIF SimSpeedSP < 10 THEN SimSpeedSP := 10;
    ELSE SimSpeedSP := 1;
    END_IF;
END_IF;
wtUp(CLK := PB_WeightUp);
wtDn(CLK := PB_WeightDown);
moUp(CLK := PB_MoistUp);
moDn(CLK := PB_MoistDown);
IF wtUp.Q THEN WeightSP := WeightSP + 1.0; END_IF;
IF wtDn.Q THEN WeightSP := WeightSP - 1.0; END_IF;
IF moUp.Q THEN MoistSP := MoistSP + 0.1; END_IF;
IF moDn.Q THEN MoistSP := MoistSP - 0.1; END_IF;
WeightSP := LIMIT(45.0, WeightSP, 130.0);
MoistSP := LIMIT(3.5, MoistSP, 9.0);
ProdSP := LIMIT(16.0, ProdSP, 50.0);

(* ---- manual stations: a start or a line-up presets them, and in automatic each follows its loop, so a change to
   manual holds what is there ---- *)
startingEdge(CLK := SeqStep = STEP_STARTING);
IF LineUpActive OR startingEdge.Q THEN
    StockManual := RefStock;
    PressManual := RefPress;
    SteamManual := RefSteam;
    SpeedManual := RefSpeed;
ELSE
    IF StockAuto THEN StockManual := StockCmd; END_IF;
    IF PressAuto THEN PressManual := PressSP; END_IF;
    IF PIC_Auto THEN SteamManual := SCV301_Cmd; ELSE PressManual := PT301_Dryer; END_IF;
    IF ProdAuto AND QcsPermissive THEN SpeedManual := SpeedCmd; END_IF;
END_IF;

(* ---- the simulated machine's settings ---- *)
Sim_Speed := LIMIT(1, SimSpeedSP, 20);
QT401_ScanPeriod := LIMIT(4.0, ScanPeriodSP, 40.0);
Sim_NoisePct := LIMIT(0, NoiseSP, 500);
Sim_dConsistency := LIMIT(-1.0, Dist_Consistency, 1.0);
Sim_dDryness := LIMIT(-10.0, Dist_PressDryness, 10.0);
Sim_dHeader := LIMIT(-300.0, Dist_Header, 300.0);
Sim_dHood := LIMIT(-80.0, Dist_Hood, 120.0);

(* ---- paper made, and paper made outside the tolerances. Judged on the true sheet, which only a simulation can
   read; a mill would judge it on the reel in the laboratory ---- *)
dtp := OperatorDtS * INT_TO_REAL(Sim_Speed);
hours := dtp / 3600.0;
IF Cmd_Reset OR LineUpActive THEN
    TonnesMade := 0.0;
    OffSpecTonnes := 0.0;
    RunSeconds := 0.0;
ELSE
    RunSeconds := RunSeconds + dtp;
    IF XS402_SheetAtReel THEN
        TonnesMade := TonnesMade + True_BasisWeight * ST401_Speed * TrimWidth * 60.0 / 1000000.0 * hours;
        IF ABS(True_BasisWeight - WeightSP) > WeightTol OR ABS(True_Moisture - MoistSP) > MoistTol THEN
            OffSpecTonnes := OffSpecTonnes + True_BasisWeight * ST401_Speed * TrimWidth * 60.0 / 1000000.0 * hours;
        END_IF;
    END_IF;
END_IF;

(* ---- panel ---- *)
D_WeightSP := WeightSP;
D_Weight := QT401_BasisWeight;
D_MoistSP := MoistSP;
D_Moist := QT401_Moisture;
D_OffSpec := OffSpecTonnes;
D_Stock := StockCmd;
D_PressSP := PressSP;
D_Press := PT301_Dryer;
D_Speed := ST401_Speed;
D_Production := Production;
D_Step := SeqStep;
StackLight := 0;
IF L_Running THEN StackLight := StackLight + GREEN; END_IF;
IF QualityAlarm OR MachineAlarm THEN StackLight := StackLight + AMBER; END_IF;
IF MachineTrip OR SheetBreakAlm THEN StackLight := StackLight + RED; END_IF;
END_PROGRAM
