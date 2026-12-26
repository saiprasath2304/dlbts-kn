<script lang="ts">
	import { enhance } from '$app/forms';
	import { withProgress } from '#lib/progress.svelte.ts';
	import Search from '@lucide/svelte/icons/search';
	import Download from '@lucide/svelte/icons/download';
	import Send from '@lucide/svelte/icons/send';
	import RotateCcw from '@lucide/svelte/icons/rotate-ccw';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as Table from '#lib/components/ui/table/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import AppSelect from '#lib/components/app/AppSelect.svelte';
	import { all } from '#lib/options.ts';
	import { t } from '#lib/i18n/t.svelte.ts';

	type EmailStatus = 'pending' | 'sending' | 'sent' | 'failed' | null;
	interface Child {
		id: string;
		name: string;
		samithiId: string;
		samithi: string;
		code: string;
		present: boolean;
		email: string | null;
		emailStatus: EmailStatus;
		emailError: string | null;
	}
	interface DeskData {
		ready: boolean;
		emailReady: boolean;
		samithis: { id: string; name: string }[];
		children: Child[];
		pending: number;
		failed: number;
	}

	let {
		data,
		form,
		base
	}: {
		data: DeskData;
		form: { error?: string; success?: string } | null | undefined;
		base: '/desk/certificates' | '/admin/certificates';
	} = $props();

	let q = $state('');
	let samithi = $state('');
	let mailFilter = $state('');

	const mailState = (c: Child) =>
		!c.email ? 'none' : c.emailStatus === 'sending' ? 'pending' : (c.emailStatus ?? 'waiting');

	const rows = $derived.by(() => {
		const needle = q.trim().toLowerCase();
		return data.children.filter(
			(c) =>
				(!samithi || c.samithiId === samithi) &&
				(!mailFilter || mailState(c) === mailFilter) &&
				(!needle ||
					c.name.toLowerCase().includes(needle) ||
					c.code.toLowerCase().includes(needle) ||
					(c.email ?? '').includes(needle))
		);
	});
	const presentInView = $derived(rows.filter((c) => c.present).length);
	const pdf = (samithiId: string, registration?: string) =>
		`${base}/pdf?samithi=${samithiId}` + (registration ? `&registration=${registration}` : '');

	const badge = {
		sent: { variant: 'success', key: 'certmail.status_sent' },
		pending: { variant: 'warning', key: 'certmail.status_pending' },
		failed: { variant: 'destructive', key: 'certmail.status_failed' },
		waiting: { variant: 'neutral', key: 'certmail.status_waiting' },
		none: { variant: 'neutral', key: 'certmail.status_none' }
	} as const;
</script>

<div class="grid grid-cols-1 gap-5">
	<PageHeader title={t('cert.title')} description={t('desk.cert_help')} />
	<FormFeedback {form} />

	{#if !data.ready}
		<Alert.Root variant="warning"
			><Alert.Description class="text-base">{t('cert.not_ready')}</Alert.Description></Alert.Root
		>
	{/if}

	{#if data.emailReady}
		<div class="flex flex-wrap items-center gap-2">
			<Badge variant="warning">{t('certmail.status_pending')}: {data.pending}</Badge>
			<Badge variant="destructive">{t('certmail.status_failed')}: {data.failed}</Badge>
			{#if data.pending > 0}
				<form method="POST" action="?/sendPending" use:enhance={withProgress()}>
					<Button type="submit" size="sm" variant="outline"
						><Send />{t('certmail.send_pending')}</Button
					>
				</form>
			{/if}
			{#if data.failed > 0}
				<form method="POST" action="?/retryFailed" use:enhance={withProgress()}>
					<Button type="submit" size="sm" variant="outline"
						><RotateCcw />{t('certmail.retry_failed')}</Button
					>
				</form>
			{/if}
		</div>
	{:else}
		<Alert.Root
			><Alert.Description class="text-base">{t('certmail.not_configured')}</Alert.Description
			></Alert.Root
		>
	{/if}

	<Card.Root>
		<Card.Content class="grid items-end gap-4 sm:grid-cols-3">
			<div class="grid gap-2">
				<Label for="cd-q">{t('common.search')}</Label>
				<div class="relative">
					<Search class="text-muted-foreground pointer-events-none absolute top-3 left-3 size-5" />
					<Input id="cd-q" type="search" bind:value={q} class="pl-10" />
				</div>
			</div>
			<div class="grid gap-2">
				<Label for="cd-samithi">{t('admin.participants.affiliation')}</Label>
				<AppSelect
					id="cd-samithi"
					bind:value={samithi}
					options={[
						all(t('common.all')),
						...data.samithis.map((s) => ({ value: s.id, label: s.name }))
					]}
				/>
			</div>
			<div class="grid gap-2">
				<Label for="cd-mail">{t('certmail.email_status')}</Label>
				<AppSelect
					id="cd-mail"
					bind:value={mailFilter}
					options={[
						all(t('common.all')),
						...Object.entries(badge).map(([value, b]) => ({ value, label: t(b.key) }))
					]}
				/>
			</div>
		</Card.Content>
	</Card.Root>

	{#if samithi && data.ready && presentInView > 0}
		<div>
			<Button href={pdf(samithi)} variant="outline" download
				><Download />{t('cert.download_all')}</Button
			>
		</div>
	{/if}

	<Card.Root class="py-0">
		<Table.Root>
			<Table.Header>
				<Table.Row>
					<Table.Head>{t('common.participant')}</Table.Head>
					<Table.Head>{t('certmail.email_status')}</Table.Head>
					<Table.Head class="w-28 text-right">{t('cert.title')}</Table.Head>
				</Table.Row>
			</Table.Header>
			<Table.Body>
				{#each rows as c (c.id)}
					{@const m = badge[mailState(c)]}
					<Table.Row>
						<Table.Cell class="py-3 whitespace-normal">
							<div class="font-semibold">{c.name}</div>
							<div class="text-muted-foreground flex flex-wrap gap-x-2 text-sm">
								{#if c.code}<span class="font-mono">{c.code}</span>{/if}
								<span>{c.samithi}</span>
							</div>
						</Table.Cell>
						<Table.Cell class="py-3 whitespace-normal">
							<div class="flex flex-wrap items-center gap-2">
								<Badge variant={m.variant} title={c.emailError ?? undefined}>{t(m.key)}</Badge>
								{#if c.email && c.present && data.emailReady && c.emailStatus !== 'sending'}
									<form method="POST" action="?/resend" use:enhance={withProgress()}>
										<input type="hidden" name="registration_id" value={c.id} />
										<Button type="submit" size="sm" variant="ghost"
											><Send /><span class="sr-only">{t('certmail.resend')}: </span>{t(
												'certmail.resend'
											)}</Button
										>
									</form>
								{/if}
							</div>
							{#if c.email}<div class="text-muted-foreground mt-0.5 text-xs">{c.email}</div>{/if}
						</Table.Cell>
						<Table.Cell class="text-right">
							{#if c.present && data.ready}
								<Button href={pdf(c.samithiId, c.id)} size="sm" variant="outline" download
									><Download /><span class="sr-only">{t('cert.title')}: {c.name}</span></Button
								>
							{:else if !c.present}
								<Badge variant="neutral">{t('desk.not_present')}</Badge>
							{/if}
						</Table.Cell>
					</Table.Row>
				{:else}
					<Table.Row
						><Table.Cell colspan={3} class="text-muted-foreground p-6"
							>{t('admin.participants.none')}</Table.Cell
						></Table.Row
					>
				{/each}
			</Table.Body>
		</Table.Root>
	</Card.Root>
</div>
