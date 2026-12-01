<script lang="ts">
	import { tick, untrack } from 'svelte';
	import { enhance } from '$app/forms';
	import ArrowDown from '@lucide/svelte/icons/arrow-down';
	import ArrowLeft from '@lucide/svelte/icons/arrow-left';
	import ArrowRight from '@lucide/svelte/icons/arrow-right';
	import ArrowUp from '@lucide/svelte/icons/arrow-up';
	import Eye from '@lucide/svelte/icons/eye';
	import RotateCcw from '@lucide/svelte/icons/rotate-ccw';
	import Save from '@lucide/svelte/icons/save';
	import Trash from '@lucide/svelte/icons/trash-2';
	import Upload from '@lucide/svelte/icons/upload';
	import * as Card from '#lib/components/ui/card/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Checkbox } from '#lib/components/ui/checkbox/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import AppSelect from '#lib/components/app/AppSelect.svelte';
	import { withProgress } from '#lib/progress.svelte.ts';
	import {
		DEFAULT_CONFIG,
		FIELDS,
		eventLabel,
		fieldValues,
		groupNumber,
		kindOf,
		type CertificateConfig,
		type FieldKey
	} from '#lib/certificate.ts';
	import { allowedFor } from '#lib/registration.ts';
	import { cn } from '#lib/utils.js';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data, form } = $props();

	// Editable copy of the saved layout.
	let config = $state<CertificateConfig>(untrack(() => structuredClone(data.setup.config)));
	let selected = $state<FieldKey>('name');
	let sample = $state({ name: 'Sai Krishna', gender: 'M', group: '2', event: '' });
	// Only events the sample child could enter: their group's events for their
	// gender, plus team and group events.
	const sampleEvents = $derived(
		data.events.filter(
			(e) =>
				(groupNumber(e.groupCode) === Number(sample.group) ||
					e.groupCode === 'team' ||
					e.groupCode === 'gevent') &&
				allowedFor({ ...e, participation: 'individual' }, sample.gender === 'F' ? 'F' : 'M')
		)
	);
	const sampleEvent = $derived(
		(sampleEvents.find((e) => e.id === sample.event) ?? sampleEvents[0])?.name ?? 'Sloka Chanting'
	);
	const values = $derived(
		fieldValues(
			{
				name: sample.name || 'Sai Krishna',
				gender: sample.gender === 'F' ? 'F' : 'M',
				group: Number(sample.group),
				event: eventLabel(sampleEvent, config.show_gender)
			},
			config.held_on
		)
	);
	const configJson = $derived(JSON.stringify(config));
	const assets = $derived(data.setup.assets);

	// ------------------------------------------------------------- dragging
	let cw = $state(0);
	let ch = $state(0);
	let drag: { key: FieldKey; px: number; py: number; x: number; y: number } | null = null;
	const round = (n: number) => Math.round(n * 10000) / 10000;
	function down(e: PointerEvent, key: FieldKey) {
		selected = key;
		const f = config.fields[key];
		drag = { key, px: e.clientX, py: e.clientY, x: f.x, y: f.y };
		(e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
		e.preventDefault();
	}
	function move(e: PointerEvent) {
		if (!drag || !cw || !ch) return;
		const f = config.fields[drag.key];
		f.x = round(Math.min(1, Math.max(0, drag.x + (e.clientX - drag.px) / cw)));
		f.y = round(Math.min(1, Math.max(0, drag.y + (e.clientY - drag.py) / ch)));
	}
	const up = () => (drag = null);
	function nudge(dx: number, dy: number) {
		const f = config.fields[selected];
		f.x = round(Math.min(1, Math.max(0, f.x + dx)));
		f.y = round(Math.min(1, Math.max(0, f.y + dy)));
	}
	function keydown(e: KeyboardEvent, key: FieldKey) {
		const step = e.shiftKey ? 0.01 : 0.002;
		const moves: Record<string, [number, number]> = {
			ArrowLeft: [-step, 0],
			ArrowRight: [step, 0],
			ArrowUp: [0, -step],
			ArrowDown: [0, step]
		};
		if (!moves[e.key]) return;
		e.preventDefault();
		selected = key;
		nudge(...moves[e.key]);
	}

	// ------------------------------------------------------------- images
	let assetForm = $state<HTMLFormElement>();
	let assetKey = $state('');
	let assetData = $state('');
	let resizing = $state(false);
	/** Shrinks the picture in the browser so it fits in the database comfortably. */
	async function shrink(file: File, max: number, type: 'image/jpeg' | 'image/png') {
		const bmp = await createImageBitmap(file);
		const scale = Math.min(1, max / Math.max(bmp.width, bmp.height));
		const canvas = document.createElement('canvas');
		canvas.width = Math.round(bmp.width * scale);
		canvas.height = Math.round(bmp.height * scale);
		canvas.getContext('2d')!.drawImage(bmp, 0, 0, canvas.width, canvas.height);
		return canvas.toDataURL(type, 0.9);
	}
	async function pick(e: Event, key: string) {
		const input = e.currentTarget as HTMLInputElement;
		const file = input.files?.[0];
		input.value = '';
		if (!file) return;
		resizing = true;
		try {
			assetKey = key;
			assetData =
				key === 'template'
					? await shrink(file, 2000, 'image/jpeg')
					: await shrink(file, 800, 'image/png');
			await tick();
			assetForm?.requestSubmit();
		} finally {
			resizing = false;
		}
	}
	async function remove(key: string) {
		assetKey = key;
		assetData = '';
		await tick();
		assetForm?.requestSubmit();
	}

	const IMAGES = [
		{ key: 'template', label: 'cert.template' },
		{ key: 'sign_dec', label: 'cert.field.sign_dec' },
		{ key: 'sign_dp', label: 'cert.field.sign_dp' }
	] as const;
	const fieldText = (key: FieldKey) => {
		const v = values[key];
		return typeof v === 'string' ? v : '';
	};
</script>

<svelte:head><title>{t('cert.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<div>
		<Button href="/admin/settings" variant="ghost" size="sm" class="-ml-2"
			><ArrowLeft />{t('admin.settings.title')}</Button
		>
		<PageHeader title={t('cert.title')} description={t('cert.help')} />
	</div>
	<FormFeedback {form} />

	<!-- 1. Images -->
	<Card.Root>
		<Card.Header>
			<Card.Title>1. {t('cert.images')}</Card.Title>
			<Card.Description>{t('cert.images_help')}</Card.Description>
		</Card.Header>
		<Card.Content class="grid gap-4 sm:grid-cols-3">
			{#each IMAGES as img (img.key)}
				{@const a = assets[img.key]}
				<div class="grid content-start gap-2 rounded-lg border p-3">
					<div class="flex items-center justify-between gap-2">
						<span class="text-sm font-semibold">{t(img.label)}</span>
						{#if a}
							<Badge variant={a.source === 'upload' ? 'success' : 'info'}
								>{a.source === 'upload' ? t('cert.uploaded') : t('cert.local')}</Badge
							>
						{:else}
							<Badge variant="neutral">{t('cert.missing')}</Badge>
						{/if}
					</div>
					<div class="bg-muted/40 grid h-28 place-items-center overflow-hidden rounded-md">
						{#if a?.dataUrl}
							<img src={a.dataUrl} alt={t(img.label)} class="max-h-28 object-contain" />
						{/if}
					</div>
					<div class="flex flex-wrap gap-2">
						<Label
							class="border-input hover:bg-muted inline-flex h-9 cursor-pointer items-center gap-2 rounded-md border px-3 text-sm font-medium"
						>
							<Upload class="size-4" />{a ? t('cert.replace') : t('cert.upload')}
							<input
								type="file"
								accept="image/png,image/jpeg"
								class="sr-only"
								disabled={resizing}
								onchange={(e) => pick(e, img.key)}
							/>
						</Label>
						{#if a?.source === 'upload'}
							<Button variant="ghost" size="sm" onclick={() => remove(img.key)}
								><Trash />{t('cert.remove')}</Button
							>
						{/if}
					</div>
				</div>
			{/each}
		</Card.Content>
	</Card.Root>
	<form
		method="POST"
		action="?/asset"
		bind:this={assetForm}
		class="hidden"
		use:enhance={withProgress()}
	>
		<input type="hidden" name="key" value={assetKey} />
		<input type="hidden" name="data" value={assetData} />
	</form>

	{#if assets.template?.dataUrl}
		<!-- 2. Layout -->
		<div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
			<Card.Root class="gap-3">
				<Card.Header>
					<Card.Title>2. {t('cert.layout')}</Card.Title>
					<Card.Description>{t('cert.layout_help')}</Card.Description>
				</Card.Header>
				<Card.Content>
					<div
						class="relative mx-auto w-full max-w-2xl touch-none select-none"
						bind:clientWidth={cw}
						bind:clientHeight={ch}
						onpointermove={move}
						onpointerup={up}
						onpointercancel={up}
						role="application"
						aria-label={t('cert.layout')}
					>
						<img src={assets.template.dataUrl} alt="" class="block w-full" draggable="false" />
						{#each FIELDS as { key, kind } (key)}
							{@const f = config.fields[key]}
							{@const applies = values[key] !== undefined}
							{#if !f.hidden}
								<button
									type="button"
									class={cn(
										'absolute cursor-move rounded-sm leading-none whitespace-nowrap outline-offset-2',
										selected === key
											? 'outline-primary outline-2 outline-dashed'
											: 'hover:outline-primary/50 hover:outline-1 hover:outline-dashed',
										!applies && 'opacity-30'
									)}
									style:left="{f.x * 100}%"
									style:top="{f.y * 100}%"
									style:transform="translate({kind === 'text' && f.align === 'left' ? '0' : '-50%'},
									-50%)"
									style:color={config.color}
									style:font-size="{f.size * cw}px"
									style:font-weight="700"
									onpointerdown={(e) => down(e, key)}
									onkeydown={(e) => keydown(e, key)}
									onfocus={() => (selected = key)}
									title={t(`cert.field.${key}`)}
								>
									{#if kind === 'text'}
										{fieldText(key) || t(`cert.field.${key}`)}
									{:else if kind === 'tick'}
										<svg
											viewBox="-0.5 -0.5 1 1"
											width={f.size * cw}
											height={f.size * cw}
											class="block overflow-visible"
											aria-hidden="true"
										>
											<path
												d="M-0.45 0 L-0.1 0.38 L0.5 -0.42"
												fill="none"
												stroke={config.color}
												stroke-width="0.14"
												stroke-linecap="round"
												stroke-linejoin="round"
											/>
										</svg>
									{:else if assets[key as 'sign_dp' | 'sign_dec']?.dataUrl}
										<img
											src={assets[key as 'sign_dp' | 'sign_dec']!.dataUrl}
											alt=""
											draggable="false"
											style:width="{f.size * cw}px"
											class="block"
										/>
									{:else}
										<span
											class="border-primary/60 bg-background/70 block rounded border border-dashed px-2 py-3 text-xs font-medium"
											style:width="{f.size * cw}px">{t(`cert.field.${key}`)}</span
										>
									{/if}
								</button>
							{/if}
						{/each}
					</div>
				</Card.Content>
			</Card.Root>

			<div class="grid content-start gap-4">
				<Card.Root class="gap-3">
					<Card.Header><Card.Title>{t('cert.selected')}</Card.Title></Card.Header>
					<Card.Content class="grid gap-3">
						<AppSelect
							bind:value={selected}
							searchable={false}
							options={FIELDS.map((f) => ({ value: f.key, label: t(`cert.field.${f.key}`) }))}
						/>
						{#if config.fields[selected]}
							{@const f = config.fields[selected]}
							<div class="grid gap-1">
								<Label for="c-size">{t('cert.size')}</Label>
								<input
									id="c-size"
									type="range"
									class="accent-primary w-full"
									min={kindOf(selected) === 'image' ? 0.04 : 0.008}
									max={kindOf(selected) === 'image' ? 0.4 : 0.08}
									step="0.001"
									bind:value={f.size}
								/>
							</div>
							{#if kindOf(selected) === 'text'}
								<AppSelect
									value={f.align ?? 'left'}
									onValueChange={(v) => (f.align = v === 'center' ? 'center' : 'left')}
									searchable={false}
									options={[
										{ value: 'left', label: t('cert.align_left') },
										{ value: 'center', label: t('cert.align_center') }
									]}
								/>
							{/if}
							<div class="flex items-center justify-between gap-2">
								<span class="text-muted-foreground text-sm">{t('cert.nudge')}</span>
								<div class="flex gap-1">
									<Button variant="outline" size="icon-sm" onclick={() => nudge(-0.002, 0)}
										><ArrowLeft /><span class="sr-only">←</span></Button
									>
									<Button variant="outline" size="icon-sm" onclick={() => nudge(0, -0.002)}
										><ArrowUp /><span class="sr-only">↑</span></Button
									>
									<Button variant="outline" size="icon-sm" onclick={() => nudge(0, 0.002)}
										><ArrowDown /><span class="sr-only">↓</span></Button
									>
									<Button variant="outline" size="icon-sm" onclick={() => nudge(0.002, 0)}
										><ArrowRight /><span class="sr-only">→</span></Button
									>
								</div>
							</div>
							<Label class="flex items-center gap-2 font-normal">
								<Checkbox bind:checked={() => !!f.hidden, (v) => (f.hidden = v)} />{t('cert.hide')}
							</Label>
						{/if}
					</Card.Content>
				</Card.Root>

				<Card.Root class="gap-3">
					<Card.Header><Card.Title>{t('cert.settings')}</Card.Title></Card.Header>
					<Card.Content class="grid gap-3">
						<div class="grid gap-1">
							<Label for="c-held">{t('cert.held_on')}</Label>
							<Input id="c-held" type="date" bind:value={config.held_on} class="text-base" />
							<p class="text-muted-foreground text-xs">{t('cert.held_on_help')}</p>
						</div>
						<div class="flex items-center justify-between gap-2">
							<Label for="c-color">{t('cert.color')}</Label>
							<input
								id="c-color"
								type="color"
								bind:value={config.color}
								class="h-9 w-14 cursor-pointer rounded border"
							/>
						</div>
						<Label class="flex items-start gap-2 leading-snug font-normal">
							<Checkbox bind:checked={config.show_gender} class="mt-0.5" />
							<span>
								{t('cert.show_gender')}
								<span class="text-muted-foreground block text-xs">{t('cert.show_gender_help')}</span
								>
							</span>
						</Label>
					</Card.Content>
				</Card.Root>

				<Card.Root class="gap-3">
					<Card.Header>
						<Card.Title>{t('cert.sample')}</Card.Title>
						<Card.Description>{t('cert.sample_help')}</Card.Description>
					</Card.Header>
					<Card.Content class="grid gap-3">
						<Input bind:value={sample.name} placeholder={t('reg.name')} />
						<div class="grid grid-cols-2 gap-2">
							<AppSelect
								bind:value={sample.gender}
								searchable={false}
								options={[
									{ value: 'M', label: t('reg.boy') },
									{ value: 'F', label: t('reg.girl') }
								]}
							/>
							<AppSelect
								bind:value={sample.group}
								searchable={false}
								options={['1', '2', '3'].map((g) => ({
									value: g,
									label: `${t('common.group')} ${g}`
								}))}
							/>
						</div>
						<AppSelect
							bind:value={sample.event}
							placeholder={sampleEvent}
							options={sampleEvents.map((e) => ({ value: e.id, label: e.name, group: e.group }))}
						/>
					</Card.Content>
				</Card.Root>

				<div class="grid gap-2">
					<form method="POST" action="?/save" use:enhance={withProgress({ reset: false })}>
						<input type="hidden" name="config" value={configJson} />
						<Button type="submit" size="lg" class="w-full"><Save />{t('cert.save')}</Button>
					</form>
					<form method="POST" action="/admin/settings/certificate/preview" target="_blank">
						<input type="hidden" name="config" value={configJson} />
						<input type="hidden" name="name" value={sample.name} />
						<input type="hidden" name="gender" value={sample.gender} />
						<input type="hidden" name="group" value={sample.group} />
						<input type="hidden" name="event" value={sampleEvent} />
						<Button type="submit" variant="outline" class="w-full"
							><Eye />{t('cert.preview_pdf')}</Button
						>
					</form>
					<Button
						variant="ghost"
						onclick={() =>
							(config = structuredClone({ ...DEFAULT_CONFIG, held_on: config.held_on }))}
						><RotateCcw />{t('cert.reset_positions')}</Button
					>
					<p class="text-muted-foreground text-xs">
						{data.setup.saved ? t('cert.status_ready') : t('cert.status_not_saved')}
					</p>
				</div>
			</div>
		</div>
	{:else}
		<Card.Root>
			<Card.Content class="text-muted-foreground">{t('cert.upload_first')}</Card.Content>
		</Card.Root>
	{/if}
</div>
