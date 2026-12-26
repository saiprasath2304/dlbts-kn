<script lang="ts">
	import { enhance } from '$app/forms';
	import ArrowLeft from '@lucide/svelte/icons/arrow-left';
	import ArrowRight from '@lucide/svelte/icons/arrow-right';
	import CircleCheck from '@lucide/svelte/icons/circle-check';
	import LoaderCircle from '@lucide/svelte/icons/loader-circle';
	import TriangleAlert from '@lucide/svelte/icons/triangle-alert';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as RadioGroup from '#lib/components/ui/radio-group/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import AppSelect from './AppSelect.svelte';
	import { progress } from '#lib/progress.svelte.ts';
	import {
		PRIZES,
		childGroups,
		eventsFor,
		groupEventGroup,
		teamGroup,
		type FormData as RegFormData,
		type Gender,
		type Registration
	} from '#lib/registration.ts';
	import { t } from '#lib/i18n/t.svelte.ts';

	let {
		form,
		samithiId = '',
		initial = null,
		onSaved
	}: {
		form: RegFormData;
		/** Admins register for a chosen Samithi; Samithi logins always use their own. */
		samithiId?: string;
		initial?: Registration | null;
		onSaved?: () => void;
	} = $props();

	const uid = $props.id();
	const start = () => ({
		name: initial?.name ?? '',
		group_id: initial?.group_id ?? '',
		gender: (initial?.gender ?? '') as Gender | '',
		dob: initial?.dob ?? '',
		doj: initial?.doj ?? '',
		email: initial?.email ?? '',
		group2_exam: initial ? (initial.group2_exam ? 'yes' : 'no') : '',
		event1_id: initial?.event1_id ?? '',
		event1_prize: initial?.event1_prize ?? '',
		event2_id: initial?.event2_id ?? '',
		event2_prize: initial?.event2_prize ?? '',
		team_event_id: initial?.team_event_id ?? '',
		team_prize: initial?.team_prize ?? '',
		group_event_id: initial?.group_event_id ?? '',
		group_event_prize: initial?.group_event_prize ?? ''
	});
	let v = $state(start());
	let step = $state<1 | 2>(1);
	let busy = $state(false);
	let error = $state('');
	let added = $state<{ name: string; code: string } | null>(null);
	let missing = $state(false);

	const groups = $derived(childGroups(form.groups));
	const group = $derived(form.groups.find((g) => g.id === v.group_id));
	const none = $derived({ value: '', label: t('reg.none') });
	const opts = (list: { id: string; name: string }[]) => [
		none,
		...list.map((e) => ({ value: e.id, label: e.name }))
	];
	const individual = $derived(eventsFor(group, v.gender));
	const event1Options = $derived(opts(individual));
	const event2Options = $derived(opts(individual.filter((e) => e.id !== v.event1_id)));
	const teamOptions = $derived(opts(eventsFor(teamGroup(form.groups), v.gender)));
	const groupEventOptions = $derived(opts(eventsFor(groupEventGroup(form.groups), v.gender)));
	const prizeOptions = $derived([
		{ value: '', label: t('reg.prize_none') },
		...PRIZES.map((p) => ({ value: p, label: t(`reg.prize_${p}`) }))
	]);

	// Drop choices that no longer fit after the group or gender changes.
	$effect(() => {
		const ok = (id: string, list: { value: string }[]) => list.some((o) => o.value === id);
		if (!ok(v.event1_id, event1Options)) v.event1_id = '';
		if (!ok(v.event2_id, event2Options)) v.event2_id = '';
		if (!ok(v.team_event_id, teamOptions)) v.team_event_id = '';
		if (!ok(v.group_event_id, groupEventOptions)) v.group_event_id = '';
	});

	const step1Done = $derived(!!(v.name.trim() && v.group_id && v.gender && v.dob && v.group2_exam));
	const anyEvent = $derived(!!(v.event1_id || v.event2_id || v.team_event_id || v.group_event_id));

	function next() {
		missing = !step1Done;
		if (!missing) step = 2;
	}
</script>

{#if added}
	<Alert.Root variant="success" class="mb-4" role="status">
		<CircleCheck />
		<Alert.Title>{t('reg.added_title', { name: added.name })}</Alert.Title>
		<Alert.Description>
			{t('reg.added_code')}
			<span class="text-foreground font-mono text-lg font-bold">{added.code}</span>
		</Alert.Description>
	</Alert.Root>
{/if}

<form
	method="POST"
	action="?/save"
	class="grid gap-5"
	use:enhance={() => {
		busy = true;
		error = '';
		progress.forms++;
		return async ({ result, update }) => {
			try {
				if (result.type === 'success') {
					const d = result.data as { code: string; name: string };
					if (initial) onSaved?.();
					else {
						added = { name: d.name, code: d.code };
						v = start();
						step = 1;
					}
					await update({ reset: false });
				} else if (result.type === 'failure') {
					error = String((result.data as { error?: string })?.error ?? t('error.generic'));
				} else {
					await update();
				}
			} finally {
				busy = false;
				progress.forms--;
			}
		};
	}}
>
	<input type="hidden" name="id" value={initial?.id ?? ''} />
	<input type="hidden" name="samithi_id" value={samithiId} />
	<!-- Step 1 fields stay in the form while step 2 is shown. -->
	<input type="hidden" name="name" value={v.name} />
	<input type="hidden" name="group_id" value={v.group_id} />
	<input type="hidden" name="gender" value={v.gender} />
	<input type="hidden" name="dob" value={v.dob} />
	<input type="hidden" name="doj" value={v.doj} />
	<input type="hidden" name="email" value={v.email} />
	<input type="hidden" name="group2_exam" value={v.group2_exam} />

	<ol class="text-muted-foreground flex items-center gap-2 text-sm font-medium">
		<li class={step === 1 ? 'text-primary' : ''}>1. {t('reg.step_details')}</li>
		<li aria-hidden="true">›</li>
		<li class={step === 2 ? 'text-primary' : ''}>2. {t('reg.step_events')}</li>
	</ol>

	{#if step === 1}
		<div class="grid gap-4 sm:grid-cols-2">
			<div class="grid gap-2 sm:col-span-2">
				<Label for="{uid}-name">{t('reg.name')}</Label>
				<Input id="{uid}-name" bind:value={v.name} maxlength={200} autocomplete="off" />
			</div>
			<div class="grid gap-2">
				<Label for="{uid}-group">{t('common.group')}</Label>
				<AppSelect
					id="{uid}-group"
					bind:value={v.group_id}
					placeholder={t('reg.choose')}
					searchable={false}
					options={groups.map((g) => ({ value: g.id, label: g.name }))}
				/>
			</div>
			<div class="grid gap-2">
				<Label>{t('reg.gender')}</Label>
				<RadioGroup.Root bind:value={v.gender} class="grid grid-cols-2 gap-2">
					{#each [['M', 'reg.boy'], ['F', 'reg.girl']] as [value, key] (value)}
						<Label
							for="{uid}-g{value}"
							class="has-[[data-state=checked]]:border-primary has-[[data-state=checked]]:bg-primary/5 flex h-10 cursor-pointer items-center gap-2 rounded-md border px-3 font-normal"
						>
							<RadioGroup.Item {value} id="{uid}-g{value}" />{t(key)}
						</Label>
					{/each}
				</RadioGroup.Root>
			</div>
			<div class="grid gap-2">
				<Label for="{uid}-dob">{t('admin.participants.dob')}</Label>
				<Input id="{uid}-dob" type="date" bind:value={v.dob} class="text-base" />
			</div>
			<div class="grid gap-2">
				<Label for="{uid}-doj">{t('reg.doj')} ({t('common.optional')})</Label>
				<Input id="{uid}-doj" type="date" bind:value={v.doj} class="text-base" />
			</div>
			<div class="grid gap-2 sm:col-span-2">
				<Label for="{uid}-email">{t('reg.email')} ({t('common.optional')})</Label>
				<Input
					id="{uid}-email"
					type="email"
					inputmode="email"
					autocomplete="off"
					maxlength={200}
					bind:value={v.email}
					placeholder="name@example.com"
				/>
				<p class="text-muted-foreground text-sm">{t('reg.email_help')}</p>
			</div>
			<div class="grid gap-2 sm:col-span-2">
				<Label>{t('reg.group2_exam')}</Label>
				<RadioGroup.Root bind:value={v.group2_exam} class="grid grid-cols-2 gap-2 sm:max-w-sm">
					{#each [['yes', 'common.yes'], ['no', 'common.no']] as [value, key] (value)}
						<Label
							for="{uid}-x{value}"
							class="has-[[data-state=checked]]:border-primary has-[[data-state=checked]]:bg-primary/5 flex h-10 cursor-pointer items-center gap-2 rounded-md border px-3 font-normal"
						>
							<RadioGroup.Item {value} id="{uid}-x{value}" />{t(key)}
						</Label>
					{/each}
				</RadioGroup.Root>
			</div>
			<div class="grid gap-2 sm:col-span-2">
				<Label>{t('admin.participants.affiliation')}</Label>
				<p class="bg-muted rounded-md px-3 py-2 font-medium">{form.samithi?.name ?? '–'}</p>
			</div>
		</div>
		{#if missing}
			<p class="text-destructive text-sm font-semibold" role="alert">{t('reg.fill_all')}</p>
		{/if}
		<div class="flex justify-end">
			<Button type="button" size="lg" onclick={next}>{t('reg.continue')}<ArrowRight /></Button>
		</div>
	{:else}
		<p class="text-muted-foreground text-sm">
			<strong class="text-foreground">{v.name}</strong> · {group?.name} · {v.gender === 'M'
				? t('reg.boy')
				: t('reg.girl')}
		</p>
		<div class="grid gap-4">
			{#each [{ key: 'event1', label: 'reg.event1', options: event1Options, prize: 'event1_prize' }, { key: 'event2', label: 'reg.event2', options: event2Options, prize: 'event2_prize' }, { key: 'team_event', label: 'reg.team_event', options: teamOptions, prize: 'team_prize' }, { key: 'group_event', label: 'reg.group_event', options: groupEventOptions, prize: 'group_event_prize' }] as row (row.key)}
				{@const idKey = `${row.key}_id` as 'event1_id'}
				{@const prizeKey = row.prize as 'event1_prize'}
				<div class="grid gap-2 rounded-lg border p-3 sm:grid-cols-[2fr_1fr] sm:items-end">
					<div class="grid gap-2">
						<Label for="{uid}-{row.key}">{t(row.label)}</Label>
						<AppSelect
							id="{uid}-{row.key}"
							name={idKey}
							bind:value={v[idKey]}
							options={row.options}
							placeholder={t('reg.none')}
						/>
					</div>
					<div class="grid gap-2">
						<Label for="{uid}-{row.key}-prize">{t('reg.prize')}</Label>
						<AppSelect
							id="{uid}-{row.key}-prize"
							name={prizeKey}
							bind:value={v[prizeKey]}
							options={prizeOptions}
							searchable={false}
							disabled={!v[idKey]}
						/>
					</div>
				</div>
			{/each}
		</div>
		{#if !anyEvent}
			<p class="text-muted-foreground text-sm">{t('reg.pick_one_event')}</p>
		{/if}
		{#if error}
			<Alert.Root variant="destructive" role="alert">
				<TriangleAlert /><Alert.Title>{error}</Alert.Title>
			</Alert.Root>
		{/if}
		<div class="flex flex-wrap justify-between gap-2">
			<Button type="button" variant="outline" size="lg" onclick={() => (step = 1)}
				><ArrowLeft />{t('reg.back')}</Button
			>
			<Button type="submit" size="lg" disabled={busy || !anyEvent}>
				{#if busy}<LoaderCircle class="animate-spin" />{/if}
				{initial ? t('common.save') : t('reg.submit')}
			</Button>
		</div>
	{/if}
</form>
