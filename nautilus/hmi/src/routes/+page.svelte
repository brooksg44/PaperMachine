<script lang="ts">
	// PM-1 operator screen. The two top trends are the lesson: the dashed line is the setpoint, the stairs are what
	// the gauge posted (all the controller ever sees), and the smooth line is the sheet itself.
	import '@joyautomation/nautilus-hmi/theme.css';
	import { onMount } from 'svelte';
	import { RealtimeClient, Trend, TrendBuffer, StatusPill, NumberField, ThemeSwitch, theme } from '@joyautomation/nautilus-hmi';

	const WINDOW_S = 180;
	const buf: Record<string, TrendBuffer> = {};
	const TRENDED = ['WeightSP', 'QT401_BasisWeight', 'True_BasisWeight', 'MoistSP', 'QT401_Moisture', 'True_Moisture',
		'StockCmd', 'PressSP', 'PT301_Dryer', 'SCV301_Cmd'];
	for (const t of TRENDED) buf[t] = new TrendBuffer(WINDOW_S);

	const rt = new RealtimeClient<any>({
		onFrame: (f: any) => {
			const web = f.tags?.XS402_SheetAtReel;
			for (const t of TRENDED) {
				const v = f.tags?.[t];
				if (typeof v !== 'number') continue;
				// with no web at the frame there is no sheet to draw, and a gauge that has never read shows 0
				if (t.startsWith('True_') && !web) continue;
				if (t.startsWith('QT401_') && !(f.tags.QT401_ScanCount > 0)) continue;
				buf[t].push(f.ts, v);
			}
		}
	});
	onMount(() => { theme.init(); rt.start(); return () => rt.stop(); });

	const tags = $derived((rt.frame?.tags ?? {}) as Record<string, any>);
	let refused = $state('');
	async function put(name: string, value: number | boolean) {
		const err = await rt.writeTag(name, value);
		refused = err ? `${name}: ${err}` : '';
	}
	const n = (k: string, d = 1) => (typeof tags[k] === 'number' ? tags[k].toFixed(d) : '--');
	const err = (pv: string, sp: string) => {
		if (!(tags.QT401_ScanCount > 0)) return '--';
		const e = tags[pv] - tags[sp];
		return (e >= 0 ? '+' : '−') + Math.abs(e).toFixed(2);
	};
	const line = (tag: string, name: string, color: string, dashed = false) => ({ name, color, dashed, points: buf[tag].points });
	const STEPS = ['Stopped', 'Starting', 'Threading', 'Making paper', 'Sheet break'];
	const stepKind = $derived(tags.MachineTrip || tags.SeqStep === 4 ? 'critical' : tags.SeqStep === 3 ? 'good' : 'warning');
	const alarms = $derived(([['MachineTrip', 'Machine tripped: clear the cause, then Reset'], ['SheetBreakAlm', 'Sheet break: press Thread'],
		['SheetTooWet', 'Sheet too wet to run'], ['SheetTooDry', 'Sheet dry and brittle'], ['WeightOffSpec', 'Basis weight off specification'],
		['MoistOffSpec', 'Moisture off specification'], ['SteamAtLimit', 'Steam valve near wide open'], ['HeaderLow', 'Steam header low'],
		['ShellHot', 'Dryer shells hot enough to pick']] as const).filter(([k]) => tags[k]));

	const LOOPS = [
		{ id: 'WIC-401', name: 'Basis weight', auto: 'WIC_Auto', on: ['WIC_Active', 'WICS_Active'], out: 'StockManual', label: 'Stock valve', unit: '%', step: 0.5, kc: 'WIC_Kc', ti: 'WIC_Ti', kstep: 0.01, held: 'StockAuto' },
		{ id: 'MIC-401', name: 'Moisture', auto: 'MIC_Auto', on: ['MIC_Active', 'MICS_Active'], out: 'PressManual', label: 'Dryer pressure SP', unit: 'kPa', step: 2, kc: 'MIC_Kc', ti: 'MIC_Ti', kstep: 1, held: 'PressAuto' },
		{ id: 'PIC-301', name: 'Dryer pressure', auto: 'PIC_Auto', on: ['PIC_Auto'], out: 'SteamManual', label: 'Steam valve', unit: '%', step: 1, kc: 'PIC_Kc', ti: 'PIC_Ti', kstep: 0.05, held: 'PIC_Auto' },
		{ id: 'SIC-401', name: 'Production', auto: 'ProdAuto', on: ['SIC_Active'], out: 'SpeedManual', label: 'Speed', unit: 'm/min', step: 10, kc: 'SIC_Kc', ti: 'SIC_Ti', kstep: 1, held: 'ProdAuto' }
	];
	const UPSETS = [
		{ tag: 'Dist_Consistency', label: 'Stock consistency', unit: '%', step: 0.05, min: -1, max: 1 },
		{ tag: 'Dist_PressDryness', label: 'Press dryness', unit: 'points', step: 0.5, min: -10, max: 10 },
		{ tag: 'Dist_Header', label: 'Steam header', unit: 'kPa', step: 10, min: -300, max: 300 },
		{ tag: 'Dist_Hood', label: 'Hood humidity', unit: 'g/kg', step: 10, min: -80, max: 120 }
	];
	function clearUpsets() { for (const u of UPSETS) put(u.tag, 0); }
</script>

<svelte:head><title>PM-1 quality control</title></svelte:head>

<header>
	<h1>Paper machine PM-1</h1>
	<StatusPill kind={rt.connected ? stepKind : 'critical'} label={rt.connected ? (tags.MachineTrip ? 'Tripped' : (STEPS[tags.SeqStep] ?? '--')) : 'Controller offline'} />
	<div class="cmds">
		<button onclick={() => put('HMI_Start', true)} disabled={tags.SeqStep !== 0}>Start</button>
		<button onclick={() => put('HMI_Stop', true)} disabled={tags.SeqStep === 0}>Stop</button>
		<button onclick={() => put('HMI_Thread', true)} disabled={tags.SeqStep !== 4}>Thread</button>
		<button onclick={() => put('HMI_Reset', true)}>Reset</button>
	</div>
	<ThemeSwitch />
</header>
{#if refused}<p class="refused" role="alert">The controller refused a change. {refused}</p>{/if}

<main>
	<section class="trends">
		<div class="panel">
			<h2>Basis weight <small>g/m²</small><span class="now">Error on the gauge <b>{err('QT401_BasisWeight', 'WeightSP')}</b></span></h2>
			<Trend series={[line('True_BasisWeight', 'Sheet now', 'var(--s1)'), line('QT401_BasisWeight', 'Gauge posted', 'var(--s2)'), line('WeightSP', 'Setpoint', 'var(--muted)', true)]} height={190} windowS={WINDOW_S} />
		</div>
		<div class="panel">
			<h2>Moisture <small>%</small><span class="now">Error on the gauge <b>{err('QT401_Moisture', 'MoistSP')}</b></span></h2>
			<Trend series={[line('True_Moisture', 'Sheet now', 'var(--s1)'), line('QT401_Moisture', 'Gauge posted', 'var(--s2)'), line('MoistSP', 'Setpoint', 'var(--muted)', true)]} height={190} windowS={WINDOW_S} />
		</div>
		<div class="pair">
			<div class="panel">
				<h2>Valves <small>%</small></h2>
				<Trend series={[line('StockCmd', 'Stock', 'var(--s3)'), line('SCV301_Cmd', 'Steam', 'var(--s2)')]} height={150} windowS={WINDOW_S} />
			</div>
			<div class="panel">
				<h2>Dryer pressure <small>kPa</small></h2>
				<Trend series={[line('PT301_Dryer', 'Pressure', 'var(--s1)'), line('PressSP', 'Setpoint', 'var(--muted)', true)]} height={150} windowS={WINDOW_S} />
			</div>
		</div>
		<div class="panel">
			<h2>Upsets and simulation</h2>
			<div class="fields wide">
				{#each UPSETS as u (u.tag)}
					<NumberField label={u.label} unit={u.unit} value={Number((tags[u.tag] ?? 0).toFixed(3))} min={u.min} max={u.max} step={u.step} onsubmit={(v) => put(u.tag, v)} />
				{/each}
				<NumberField label="Speed" unit="× real time" value={tags.SimSpeedSP ?? 1} min={1} max={20} step={1} onsubmit={(v) => put('SimSpeedSP', Math.round(v))} />
			</div>
			<div class="cmds">
				<button onclick={clearUpsets}>Clear upsets</button>
				<button onclick={() => put('HMI_Break', true)} disabled={tags.SeqStep !== 3}>Break the web</button>
				<button onclick={() => put('HMI_LineUp', true)}>Jump to line-up</button>
			</div>
		</div>
		<p class="note">“Sheet now” exists only in a simulation. The controller never uses it. Trends show {WINDOW_S} s of clock time, which is {WINDOW_S * (tags.Sim_Speed ?? 1)} s of papermaking at {tags.Sim_Speed ?? 1}×.</p>
	</section>

	<section class="side">
		<div class="panel">
			<h2>Grade</h2>
			<div class="fields">
				<NumberField label="Basis weight" unit="g/m²" value={tags.WeightSP ?? 0} min={45} max={130} step={1} onsubmit={(v) => put('WeightSP', v)} />
				<NumberField label="Moisture" unit="%" value={tags.MoistSP ?? 0} min={3.5} max={9} step={0.1} onsubmit={(v) => put('MoistSP', v)} />
				<NumberField label="Production" unit="t/h" value={tags.ProdSP ?? 0} min={16} max={50} step={0.1} onsubmit={(v) => put('ProdSP', v)} />
			</div>
			<dl>
				<div><dt>Speed</dt><dd>{n('ST401_Speed', 0)} m/min</dd></div>
				<div><dt>Production</dt><dd>{n('Production')} t/h</dd></div>
				<div><dt>Off-spec paper</dt><dd>{n('OffSpecTonnes', 2)} of {n('TonnesMade', 2)} t</dd></div>
			</dl>
			<ul class="alarms">
				{#each alarms as [k, text] (k)}<li>{text}</li>{:else}<li class="none">No alarms</li>{/each}
			</ul>
		</div>

		<div class="panel">
			<h2>Loops</h2>
			<div class="switches">
				<label><input type="checkbox" checked={tags.QcsAuto} onchange={(e) => put('QcsAuto', e.currentTarget.checked)} /> Quality loops in automatic</label>
				<label><input type="checkbox" checked={tags.Decouple} onchange={(e) => put('Decouple', e.currentTarget.checked)} /> Decoupler</label>
				<label><input type="checkbox" checked={tags.SwapPairing} onchange={(e) => put('SwapPairing', e.currentTarget.checked)} /> Swap the pairing (lesson 6)</label>
			</div>
			{#each LOOPS as l (l.id)}
				<div class="loop">
					<div class="loophead">
						<b>{l.id}</b> {l.name}
						<label class="auto"><input type="checkbox" checked={tags[l.auto]} onchange={(e) => put(l.auto, e.currentTarget.checked)} /> Auto</label>
						<span class="state">{l.on.some((k) => tags[k]) ? 'controlling' : 'holding'}</span>
					</div>
					<div class="fields">
						{#if tags[l.held]}
							<div class="readonly"><span>{l.label} ({l.unit})</span><b>{n(l.out)}</b></div>
						{:else}
							<NumberField label={l.label} unit={l.unit} value={Number((tags[l.out] ?? 0).toFixed(2))} step={l.step} onsubmit={(v) => put(l.out, v)} />
						{/if}
						<NumberField label="Gain" value={tags[l.kc] ?? 0} step={l.kstep} min={0} onsubmit={(v) => put(l.kc, v)} />
						<NumberField label="Integral" unit="s" value={tags[l.ti] ?? 0} step={5} min={5} onsubmit={(v) => put(l.ti, v)} />
					</div>
				</div>
			{/each}
		</div>

		<div class="panel">
			<h2>Scanning gauge QT-401</h2>
			<div class="fields">
				<NumberField label="One pass" unit="s" value={tags.ScanPeriodSP ?? 0} min={4} max={40} step={1} onsubmit={(v) => put('ScanPeriodSP', v)} />
				<NumberField label="Noise" unit="%" value={tags.NoiseSP ?? 0} min={0} max={500} step={50} onsubmit={(v) => put('NoiseSP', Math.round(v))} />
			</div>
			<dl>
				<div><dt>Dead time, weight loop</dt><dd>{n('DeadTimeWeight')} s</dd></div>
				<div><dt>Dead time, moisture loop</dt><dd>{n('DeadTimeMoist')} s</dd></div>
			</dl>
		</div>
	</section>
</main>

<style>
	:global(body) { margin: 0; background: var(--page, var(--bg)); color: var(--ink); font-family: var(--font); }
	header { display: flex; flex-wrap: wrap; align-items: center; gap: 10px 16px; padding: 10px 16px; border-bottom: 1px solid var(--border); background: var(--surface); }
	h1 { font-size: 1.15rem; margin: 0; }
	h2 { font-size: 0.95rem; margin: 0 0 6px; }
	.now { float: right; font-weight: 400; color: var(--muted); text-transform: none; letter-spacing: 0; }
	.now b { color: var(--ink); font-variant-numeric: tabular-nums; }
	small, .note, dt, .state, .none { color: var(--muted); }
	main { display: grid; grid-template-columns: minmax(0, 1fr) 420px; gap: 12px; padding: 12px 16px; align-items: start; }
	.trends, .side { display: grid; gap: 12px; min-width: 0; }
	.pair { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
	.panel { background: var(--surface); border: 1px solid var(--border); border-radius: var(--radius); padding: 10px 14px; min-width: 0; }
	.fields { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; }
	.fields :global(input) { width: 100%; min-width: 0; box-sizing: border-box; }
	.readonly { display: grid; align-content: space-between; font-size: var(--font-sm); }
	.readonly b { padding: 6px 0; font-variant-numeric: tabular-nums; }
	.cmds { display: flex; flex-wrap: wrap; gap: 8px; }
	.fields.wide { grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); }
	.panel .cmds { margin-top: 10px; }
	button { font: inherit; padding: 6px 12px; border-radius: var(--radius-sm); border: 1px solid var(--border); background: transparent; color: var(--ink); cursor: pointer; }
	button:hover:not(:disabled) { border-color: var(--ink); }
	button:disabled { opacity: 0.45; cursor: default; }
	.switches { display: grid; gap: 4px; margin-bottom: 8px; }
	.loop { border-top: 1px solid var(--border); padding: 8px 0; }
	.loophead { display: flex; align-items: center; gap: 8px; margin-bottom: 4px; }
	.auto { margin-left: auto; }
	.state { width: 5.5rem; text-align: right; font-size: var(--font-sm); }
	dl { margin: 8px 0 0; }
	dl div { display: flex; justify-content: space-between; padding: 2px 0; }
	dd { margin: 0; font-variant-numeric: tabular-nums; }
	.alarms { margin: 8px 0 0; padding: 8px 0 0; border-top: 1px solid var(--border); list-style: none; }
	.alarms li:not(.none) { color: var(--crit); font-weight: 600; }
	.note { font-size: var(--font-sm); margin: 0; }
	.refused { margin: 8px 16px 0; color: var(--crit); }
	@media (max-width: 1000px) { main, .pair { grid-template-columns: minmax(0, 1fr); } }
</style>
