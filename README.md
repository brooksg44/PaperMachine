# Paper Machine PM-1: Open Industry Project + Nautilus

A paper machine simulated in **Open Industry Project (OIP)** and controlled by a **Nautilus** soft PLC over Modbus TCP,
built for learning how basis weight and moisture are controlled.

**Start with [docs/LEARN.md](docs/LEARN.md)**: nine short lessons you run on the machine, each with the numbers to expect.

The process, the control scheme and the tuning are those of *Interactive Control Engineering*, volume 6, chapter 3.

![The operator screen: trends of basis weight, moisture, valves and dryer pressure, with the grade, loop tuning and gauge settings](docs/operator_screen.png)

The operator screen during lesson 5: the weight setpoint goes from 80 to 88 g/m² with the decoupler on, at 10x speed.

## The machine

```text
             NCV-101                                                 steam header, 550 kPa
 stock chest --><--+                                                      |
        P-101      |                                                  [SCV-301] <--- PIC-301 <--+
                HEADBOX                                                   |          PT-301     |
                   |                                        +-------------+------------+        |
                   v                                        v             v            v        |
                 WIRE ========> PRESS ========> DRYER GROUP 1 ==> GROUP 2 ==> GROUP 3 ==> [ QT-401 ] ==> REEL
              0.5 % fiber       43 % dry          4 cylinders    8 cylinders  4 cylinders  scanner      |
                   ^                                                                       |    |       |
                   |                                                          basis weight |    | moisture
                   +------------------------------ WIC-401 <-------------------------------+    |
                                                                                MIC-401 <-------+
                                                                                   |
                                                                                   +--> setpoint of PIC-301
```

| Loop | Measures | Moves | Runs |
|---|---|---|---|
| WIC-401 basis weight | QT-401, g/m² | NCV-101 thick stock valve | once per scanner pass |
| MIC-401 moisture | QT-401, % | the setpoint of PIC-301 | once per scanner pass |
| PIC-301 dryer pressure | PT-301, kPa | SCV-301 steam valve | every 0.5 s |
| SIC-401 production | weight × speed × width, t/h | machine speed | every 0.5 s |

**Drawings**: [process flow diagram](docs/pfd/paper_machine_pfd.html) with a stream table, and
[SAMA diagrams](docs/sama/paper_machine_sama.html) of the control. They are drawn by `docs/pfd/gen_pfd.py` and
`docs/sama/gen_sama.py`; when the control logic changes, edit those to match.

**The math**: [docs/paper_machine_math.wxmx](docs/paper_machine_math.wxmx), a wxMaxima worksheet that derives the machine model, the
gains, the decoupler and the control loops, and checks the results against this project. It is a hand copy of the equations and tuning,
so when those change, edit it to match. A second worksheet, [docs/wic_mic_decoupler_math.wxmx](docs/wic_mic_decoupler_math.wxmx),
covers the WIC-401 and MIC-401 gains and shows where the decoupler's `D21` and `D12` come from. It is a hand copy too.

## Run it

**With OIP** on a Mac. OIP 2026.12.13 crashes in the Windows VM, so use a Mac build of the version before it: commit
[`ef32eec`](https://github.com/Open-Industry-Project/Open-Industry-Project/tree/ef32eec1419438179186339dbce8854528c7a867) of the
Open Industry Project. Its desktop build puts the app in `apps/desktop/release/mac-arm64/`. Then:

1. Open the `oip` folder as a project in OIP. In *Simulation > PLC Controllers*, PLC1 should be the Modbus TCP server on
   port 5020. Press Play.
2. `naut run nautilus`
3. Open the operator screen at <http://127.0.0.1:8082>.
4. Press **START** on the panel to watch a full start-up (about 45 s at 5x), or **LINE-UP** to jump straight to
   making 80 g/m² paper at 5.5 % moisture.

If OIP is on another computer, change `host:` in `nautilus/modbus_manifest.yaml`. Rebuilding keeps the change.

**Without OIP**, a stand-in runs the same machine model on this computer:

```sh
node tools/oip_server.js &
naut run -m bench.yaml nautilus
```

## The control panel

| Control | What it does |
|---|---|
| START, STOP | Start-up is automatic: drive, stock and steam, 90 s to settle, then the web is threaded |
| THREAD | Threads the web again after a break |
| RESET | Clears a trip and the off-spec total |
| AUTO/MAN, DECOUPLE | Switch the quality loops and the decoupler. Changes are bumpless |
| WT ±1, MO ±0.1 | Setpoints |
| LINE-UP, BREAK WEB, SIM SPEED | Training controls. SIM SPEED steps 1x, 5x, 10x |

The operator screen has all of this plus tuning, manual stations, the scan period, gauge noise and the upsets.

The board above the scanner shows two readings. **GAUGE** is the average of the last pass, which is all the controller ever
gets. **SHEET** is the paper at the frame right now, which only a simulation can know.

## The program

| File | Language | What it does |
|---|---|---|
| `nautilus/control.fbd` | FBD | the four loops and the decoupler |
| `nautilus/lib/qcs.st` | ST | the blocks they use: `ScanClock`, `EventPI`, `QualityOutputs` |
| `nautilus/sequence.sfc` | SFC | start, thread, make paper, sheet break |
| `nautilus/protection.ld` | LD | trips with first-out, permissives, alarms, lamps |
| `nautilus/operator.st` | ST | buttons, manual stations, simulation settings, off-spec total |
| `nautilus/tags/machine.yaml` | | every setpoint and tuning constant, with units |

If Nautilus stops, OIP drops every output within 1 s: the drive coasts down, stock and steam shut, and the web parts.

## Checks

| Command | What it checks |
|---|---|
| `naut check nautilus` | the programs compile, and the operator screen renders |
| `naut test nautilus` | 13 acceptance tests of the loops, the sequence and the trips |
| `node tools/test_model.js` | the machine model against the chapter's published numbers |
| `node tools/test_part.js` | the OIP part: every joint, lamp, readout and scene parameter |
| `node tools/lesson.js <name>` | a lesson on the running controller, with measurements |
| `node tools/closed_loop.js` | the control law and the model with no network between them |
| `node tools/explain.js [1 to 9]` | the offline figures in LEARN.md, with no controller needed |

## Changing it

- **I/O or panel**: edit the map in `tools/build_project.py` and run it. It writes the scene, the Modbus manifests, the I/O tags
  and `oip/oip_io_map.csv`. Don't edit those by hand. `bench.yaml` is generated from `nautilus.yaml`, so re-run it after
  changing that too.
- **3D machine**: edit and run `tools/build_machine_part.py`.
- **Machine physics**: `oip/parts/user.paper-machine/behavior.js`.

**About simulation speed.** Communication lag is multiplied by it. The round trip is about 50 ms, which is half a second to a
process running at 10x. The normal tuning doesn't notice. The deliberately bad tuning of lesson 3 does, so that lesson
runs at 5x. Nautilus exchanges I/O on its main task's scan, so keep that task at 20 ms.

## License

MIT; see [LICENSE](LICENSE). The Open Industry Project parts in `oip/parts/` carry their own MIT notice; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
