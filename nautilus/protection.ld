PROGRAM Protection
(* Trips, permissives, alarms and lamps. The sequence asks (..._Req); these rungs decide.

   Every output is de-energize-to-safe: with no command the drive coasts down, the stock pump stops and the steam
   block valve closes. If this controller stops, OIP drops the outputs and the machine does the same by itself. *)
VAR CONSTANT
    FO_NONE : INT := 0;
    FO_ESTOP : INT := 1;
    FO_DRIVE : INT := 2;
    FO_PUMP : INT := 3;
    STEP_STOPPED : INT := 0;
    STEP_STARTING : INT := 1;
    STEP_MAKING_PAPER : INT := 3;
    STEP_SHEET_BREAK : INT := 4;
END_VAR
LD
  // ================= trips =================
  RUNG drive_fail (* the drive was told to run and has not answered in 10 s *)
    M401_DriveRunCmd /M401_Running /LineUpActive driveTmr:TON(PT := T#10S) ( DriveFail )

  RUNG pump_fail (* the stock pump was told to run and has not answered in 5 s *)
    P101_StockPumpCmd /P101_Running /LineUpActive pumpTmr:TON(PT := T#5S) ( PumpFail )

  RUNG trip_cause (* the E-stop is normally closed, so a press or a broken wire reads FALSE *)
    [ /PB_EStop_NC | DriveFail | PumpFail ] ( TripCause )

  RUNG fo_estop (* first-out: emergency stop *)
    /PB_EStop_NC EQ(FirstOut, FO_NONE) { FirstOut := FO_ESTOP }
  RUNG fo_drive (* first-out: drive failed to run *)
    DriveFail EQ(FirstOut, FO_NONE) { FirstOut := FO_DRIVE }
  RUNG fo_pump (* first-out: stock pump failed to run *)
    PumpFail EQ(FirstOut, FO_NONE) { FirstOut := FO_PUMP }

  RUNG trip_set (* any cause latches the trip *)
    TripCause ( S MachineTrip )
  RUNG trip_reset (* RESET releases it once every cause has cleared *)
    Cmd_Reset /TripCause ( R MachineTrip )
  RUNG fo_clear (* and empties the first-out *)
    Cmd_Reset /TripCause { FirstOut := FO_NONE }

  // ================= permissives =================
  RUNG drive_cmd (* the drive runs while the sequence asks and nothing has tripped *)
    RunReq /MachineTrip ( M401_DriveRunCmd )

  RUNG stock_cmd (* no stock onto a stopped wire; the line-up jump starts both together *)
    RunReq /MachineTrip [ M401_Running | LineUpActive ] ( P101_StockPumpCmd )

  RUNG steam_cmd (* no steam into cylinders that are not turning: they would heat on one side and bow *)
    RunReq /MachineTrip [ M401_Running | LineUpActive ] ( XV301_SteamOpenCmd )

  RUNG thread_cmd (* thread only with stock on the wire and the drive turning *)
    ThreadReq /MachineTrip M401_Running P101_Running ( ThreadCmd )

  RUNG qcs_set (* the quality loops may run once the machine has made paper *)
    EQ(SeqStep, STEP_MAKING_PAPER) ( S QcsPermissive )
  RUNG qcs_reset (* through a break they stay in service and hold; a stop takes them out *)
    [ EQ(SeqStep, STEP_STOPPED) | EQ(SeqStep, STEP_STARTING) ] ( R QcsPermissive )

  // ================= alarms =================
  RUNG making_paper (* the gauge has sheet under it, so its readings mean something *)
    EQ(SeqStep, STEP_MAKING_PAPER) XS402_SheetAtReel paperTmr:TON(PT := T#2S) ( GaugeValid )

  RUNG weight_off (* posted basis weight outside its tolerance *)
    GaugeValid GT(ABS(SUB(QT401_BasisWeight, WeightSP)), WeightTol) ( WeightOffSpec )

  RUNG moist_off (* posted moisture outside its tolerance *)
    GaugeValid GT(ABS(SUB(QT401_Moisture, MoistSP)), MoistTol) ( MoistOffSpec )

  RUNG too_wet (* above this the sheet will not run through the calender *)
    GaugeValid GE(QT401_Moisture, WetLimitSP) ( SheetTooWet )

  RUNG too_dry (* below this the sheet is brittle and breaks *)
    GaugeValid LE(QT401_Moisture, DryLimitSP) ( SheetTooDry )

  RUNG shell_hot (* hot shells pick fibers off the sheet *)
    GE(TT312_Shell2, ShellHighSP) ( ShellHot )

  RUNG steam_limit (* nearly wide open: PIC-301 has nothing left to give, and moisture is about to be lost *)
    GE(SCV301_Cmd, SteamLimitSP) limTmr:TON(PT := T#2S) ( SteamAtLimit )

  RUNG header_low (* the mill header has sagged *)
    LE(PT300_Header, HeaderLowSP) XV301_SteamOpenCmd ( HeaderLow )

  RUNG sheet_break (* the web has parted; press THREAD *)
    EQ(SeqStep, STEP_SHEET_BREAK) ( SheetBreakAlm )

  RUNG any_quality (* the sheet itself is in trouble *)
    [ WeightOffSpec | MoistOffSpec | SheetTooWet | SheetTooDry ] ( QualityAlarm )

  RUNG any_machine (* the machine is in trouble *)
    [ ShellHot | SteamAtLimit | HeaderLow ] ( MachineAlarm )

  // ================= panel lamps =================
  RUNG l_running (* making paper *)
    EQ(SeqStep, STEP_MAKING_PAPER) ( L_Running )
  RUNG l_break (* sheet break *)
    SheetBreakAlm ( L_Break )
  RUNG l_auto (* the operator has the quality loops in automatic *)
    QcsAuto ( L_QcsAuto )
  RUNG l_decoupled (* the decoupler has no effect on the swapped pairing *)
    Decouple /SwapPairing ( L_Decoupled )
  RUNG l_weight (* basis weight off specification *)
    WeightOffSpec ( L_WeightOff )
  RUNG l_moist (* moisture off specification *)
    MoistOffSpec ( L_MoistOff )
  RUNG l_steam (* steam valve near its limit *)
    SteamAtLimit ( L_SteamLimit )
  RUNG l_trip (* tripped *)
    MachineTrip ( L_Trip )
END_LD
END_PROGRAM
