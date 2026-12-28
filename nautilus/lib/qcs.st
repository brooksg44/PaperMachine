(* Blocks for quality control through a scanning gauge. Equation numbers refer to "Interactive Control
   Engineering", vol. 6, chapter 3. *)

FUNCTION_BLOCK ScanClock
(* Tells the loops WHEN to run. The quality loops run once per posted pass, the regulatory loops every REG_S.
   Times are process seconds: SCALE is how many times faster than real time the simulated machine runs. *)
VAR_INPUT
    COUNT : INT;          (* passes posted by the gauge *)
    DT : REAL;            (* this task's scan time, s *)
    SCALE : INT;
    PERIOD : REAL;        (* scan period, s *)
    REG_S : REAL := 0.5;  (* regulatory interval, s *)
END_VAR
VAR_OUTPUT
    NEWPASS : BOOL;       (* one scan: a new reading has just arrived *)
    PASS_DT : REAL;       (* time since the reading before it, held to two periods (3.32) *)
    REGTICK : BOOL;
    REG_DT : REAL;
END_VAR
VAR
    started : BOOL;
    lastCount : INT;
    sincePass, sinceReg, dtp : REAL;
END_VAR
dtp := DT * INT_TO_REAL(SCALE);
sincePass := sincePass + dtp;
sinceReg := sinceReg + dtp;
NEWPASS := started AND COUNT <> lastCount;
IF NEWPASS THEN
    (* after a sheet break this could be minutes; one huge integral step would throw the valve to its stop *)
    PASS_DT := MIN(sincePass, 2.0 * PERIOD);
    sincePass := 0.0;
END_IF;
lastCount := COUNT;
started := TRUE;
REGTICK := sinceReg >= REG_S - 0.001;
IF REGTICK THEN
    REG_DT := MIN(sinceReg, 2.0);
    sinceReg := 0.0;
END_IF;
END_FUNCTION_BLOCK

FUNCTION_BLOCK EventPI
(* A velocity-form PI that acts only when EXEC is TRUE (3.28 to 3.31), and holds its output between. Windup is
   prevented by back-calculation. Not in AUTO, the output follows TRACK, so the change to AUTO is bumpless.
   The gain is absolute, in output units per input unit. *)
VAR_INPUT
    AUTO, EXEC : BOOL;
    PV, SP, KC, TI, DT : REAL;
    TRACK, CV_MIN, CV_MAX : REAL;
    DIRECT : BOOL;        (* TRUE: a PV above setpoint raises the output *)
END_VAR
VAR_OUTPUT
    CV, ERR : REAL;
END_VAR
VAR
    base, sumP, lastP, integ, p, raw : REAL;
    primed : BOOL;        (* it has acted at least once since the change to AUTO *)
END_VAR
IF DIRECT THEN ERR := PV - SP; ELSE ERR := SP - PV; END_IF;
IF NOT AUTO THEN
    CV := LIMIT(CV_MIN, TRACK, CV_MAX);
    base := CV;
    sumP := 0.0;
    integ := 0.0;
    primed := FALSE;
ELSIF EXEC AND TI > 0.0 THEN
    p := KC * ERR;
    (* Start from the first fresh reading. What the gauge held before it can be minutes old, or the 0 it shows
       before the first sheet, and the difference would kick the valve. *)
    IF NOT primed THEN
        lastP := p;
        primed := TRUE;
    END_IF;
    sumP := sumP + (p - lastP);
    lastP := p;
    raw := base + sumP + integ;
    CV := LIMIT(CV_MIN, raw, CV_MAX);
    integ := integ + (KC * ERR + (CV - raw)) / TI * DT;
END_IF;
END_FUNCTION_BLOCK

FUNCTION_BLOCK QualityOutputs
(* From the two controllers' outputs to the two handles, through the static decoupler (3.26):
       stock    = cB + D12 * (cM - RefPress)
       pressure = cM + D21 * (cB - RefStock)
   A loop in manual passes its operator value instead. TRACK_B and TRACK_M are the controller outputs that would
   give the handles their present values, so loops, decoupler and pairing can change over without a bump: on
   such a change REBASE goes TRUE for one scan while the handles hold. *)
VAR_INPUT
    STOCK_AUTO, PRESS_AUTO : BOOL;
    CB, CM : REAL;
    STOCK_MAN, PRESS_MAN : REAL;
    DECOUPLE, SWAPPED : BOOL;
    D12, D21, REF_STOCK, REF_PRESS : REAL;
    PRESET : BOOL;        (* take the manual values now *)
END_VAR
VAR_OUTPUT
    STOCK, PRESS : REAL;
    TRACK_B, TRACK_M : REAL;
    REBASE : BOOL;
END_VAR
VAR
    wasSwapped : BOOL;
    a12, a21, last12, last21, k1, k2 : REAL;
END_VAR
VAR CONSTANT
    STOCK_MIN : REAL := 15.0;
    STOCK_MAX : REAL := 95.0;
    PRESS_MIN : REAL := 60.0;
    PRESS_MAX : REAL := 480.0;
END_VAR
IF DECOUPLE AND NOT SWAPPED THEN
    a12 := D12;
    a21 := D21;
ELSE
    a12 := 0.0;
    a21 := 0.0;
END_IF;
(* the solution below needs a decoupler that can be inverted *)
IF a12 * a21 > 0.9 THEN a12 := 0.9 / a21; END_IF;
REBASE := a12 <> last12 OR a21 <> last21 OR SWAPPED <> wasSwapped;
last12 := a12;
last21 := a21;
wasSwapped := SWAPPED;
IF PRESET OR NOT STOCK_AUTO THEN
    STOCK := LIMIT(STOCK_MIN, STOCK_MAN, STOCK_MAX);
ELSIF NOT REBASE THEN
    STOCK := LIMIT(STOCK_MIN, CB + a12 * (CM - REF_PRESS), STOCK_MAX);
END_IF;
IF PRESET OR NOT PRESS_AUTO THEN
    PRESS := LIMIT(PRESS_MIN, PRESS_MAN, PRESS_MAX);
ELSIF NOT REBASE THEN
    PRESS := LIMIT(PRESS_MIN, CM + a21 * (CB - REF_STOCK), PRESS_MAX);
END_IF;
k1 := STOCK + a12 * REF_PRESS;
k2 := PRESS + a21 * REF_STOCK;
TRACK_B := (k1 - a12 * k2) / (1.0 - a12 * a21);
TRACK_M := k2 - a21 * TRACK_B;
END_FUNCTION_BLOCK
