<script lang="ts">
	import { invalidateAll } from '$app/navigation';
	import Award from '@lucide/svelte/icons/award';
	import Pencil from '@lucide/svelte/icons/pencil';
	import Search from '@lucide/svelte/icons/search';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Dialog from '#lib/components/ui/dialog/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import ConfirmForm from './ConfirmForm.svelte';
	import RegistrationForm from './RegistrationForm.svelte';
	import type { FormData as RegFormData, Registration } from '#lib/registration.ts';
	import { formatDob } from '#lib/i18n/index.ts';
	import { t } from '#lib/i18n/t.svelte.ts';

	let {
		registrations,
		form,
		samithiId = '',
		canEdit,
		certificates = ''
	}: {
		registrations: Registration[];
		form: RegFormData;
		samithiId?: string;
		canEdit: boolean;
		/** Certificate download URL; empty until the admin has set certificates up. */
		certificates?: string;
	} = $props();

	let q = $state('');
	let editing = $state<Registration | null>(null);
	let editOpen = $state(false);
	const presentCount = $derived(registrations.filter((r) => r.attendance === 'present').length);
	const shown = $derived.by(() => {
		const n = q.trim().toLowerCase();
		return n
			? registrations.filter(
					(r) => r.name.toLowerCase().includes(n) || (r.code ?? '').toLowerCase().includes(n)
				)
			: registrations;
	});

	const prize = (p: string | null) => (p ? t(`reg.prize_${p}`) : '');
	const events = (r: Registration) =>
		[
			[r.event1, r.event1_prize],
			[r.event2, r.event2_prize],
			[r.team_event, r.team_prize],
			[r.group_event, r.group_event_prize]
		].filter(([name]) => name) as [string, string | null][];

	function edit(r: Registration) {
		editing = r;
		editOpen = true;
	}
</script>

<Card.Root class="gap-0 py-0">
	<Card.Header class="flex flex-row flex-wrap items-center justify-between gap-3 border-b py-4">
		<Card.Title>{t('reg.list_title')} · {registrations.length}</Card.Title>
		{#if certificates && presentCount}
			<Button href={certificates} variant="outline" size="sm" download data-sveltekit-reload
				><Award />{t('cert.download_all')}</Button
			>
		{/if}
		{#if registrations.length > 5}
			<div class="relative w-full sm:w-64">
				<Search class="text-muted-foreground pointer-events-none absolute top-2.5 left-3 size-4" />
				<Input
					type="search"
					bind:value={q}
					placeholder={t('attendance.search_help')}
					class="pl-9"
				/>
			</div>
		{/if}
	</Card.Header>
	<ul class="divide-y">
		{#each shown as r (r.id)}
			<li class="flex flex-wrap items-start justify-between gap-3 px-4 py-3">
				<div class="min-w-0 flex-1">
					<div class="font-semibold">{r.name}</div>
					<div class="text-sm">
						<span class="font-mono font-bold">{r.code ?? '–'}</span>
						{#if r.attendance}
							<Badge variant={r.attendance === 'present' ? 'success' : 'destructive'} class="ml-1"
								>{t(`attendance.${r.attendance}`)}</Badge
							>
						{/if}
						<span class="text-muted-foreground">
							· {r.group} · {r.gender === 'M' ? t('reg.boy') : t('reg.girl')}
							{#if r.dob}· {formatDob(r.dob)}{/if}
						</span>
					</div>
					<div class="mt-1 flex flex-wrap gap-1">
						{#each events(r) as [name, p] (name)}
							<Badge variant="secondary">{name}{p ? ` · ${prize(p)}` : ''}</Badge>
						{/each}
					</div>
				</div>
				{#if canEdit || certificates}
					<div class="flex shrink-0 flex-wrap gap-1">
						{#if certificates && r.attendance === 'present'}
							<Button
								href="{certificates}?registration={r.id}"
								variant="outline"
								size="sm"
								download
								data-sveltekit-reload><Award />{t('cert.download_one')}</Button
							>
						{/if}
						{#if canEdit}
							<Button variant="ghost" size="sm" onclick={() => edit(r)}
								><Pencil /><span class="sr-only sm:not-sr-only">{t('common.edit')}</span></Button
							>
							<ConfirmForm
								action="?/delete"
								label={t('common.delete')}
								title={t('reg.delete_title', { name: r.name })}
								message={t('reg.delete_body')}
								danger
								variant="ghost"
								size="sm"
							>
								{#snippet fields()}<input type="hidden" name="id" value={r.id} />{/snippet}
							</ConfirmForm>
						{/if}
					</div>
				{/if}
			</li>
		{:else}
			<li class="text-muted-foreground p-6">{t('reg.none_yet')}</li>
		{/each}
	</ul>
</Card.Root>

<Dialog.Root bind:open={editOpen}>
	<Dialog.Content class="max-h-[90svh] overflow-y-auto sm:max-w-2xl">
		<Dialog.Header>
			<Dialog.Title>{t('reg.edit_title')}</Dialog.Title>
		</Dialog.Header>
		{#if editing}
			{#key editing.id}
				<RegistrationForm
					{form}
					{samithiId}
					initial={editing}
					onSaved={() => {
						editOpen = false;
						void invalidateAll();
					}}
				/>
			{/key}
		{/if}
	</Dialog.Content>
</Dialog.Root>
