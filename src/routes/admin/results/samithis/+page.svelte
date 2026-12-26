<script lang="ts">
	import { enhance } from '$app/forms';
	import { withProgress } from '#lib/progress.svelte.ts';
	import Download from '@lucide/svelte/icons/download';
	import Send from '@lucide/svelte/icons/send';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as Table from '#lib/components/ui/table/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data, form } = $props();
	const pdf = (id: string, file: 'results' | 'feedback') =>
		`/admin/results/samithis/pdf?samithi=${id}&file=${file}`;
	const canSend = $derived(data.allFinal && data.emailReady);
	const unsent = $derived(data.rows.filter((r) => r.email && r.status !== 'sent').length);
	const badge = (s: string | null) =>
		s === 'sent'
			? { variant: 'success' as const, key: 'certmail.status_sent' }
			: s === 'failed'
				? { variant: 'destructive' as const, key: 'certmail.status_failed' }
				: s === 'sending'
					? { variant: 'info' as const, key: 'certmail.status_pending' }
					: { variant: 'neutral' as const, key: 'samres.not_sent' };
</script>

<svelte:head><title>{t('samres.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<PageHeader title={t('samres.title')} description={t('samres.help')}>
		{#snippet actions()}
			<Button href="/admin/results" variant="outline">{t('admin.results.title')}</Button>
		{/snippet}
	</PageHeader>
	<FormFeedback {form} />

	{#if !data.allFinal}
		<Alert.Root variant="warning"
			><Alert.Description class="text-base"
				>{t('samres.not_final_count', { n: data.pendingEvents })}</Alert.Description
			></Alert.Root
		>
	{/if}
	{#if !data.emailReady}
		<Alert.Root
			><Alert.Description class="text-base">{t('samres.not_configured')}</Alert.Description
			></Alert.Root
		>
	{/if}

	{#if canSend && unsent > 0}
		<form method="POST" action="?/sendAll" use:enhance={withProgress()}>
			<Button type="submit"><Send />{t('samres.send_all', { n: unsent })}</Button>
		</form>
	{/if}

	<Card.Root class="py-0">
		<Table.Root>
			<Table.Header>
				<Table.Row>
					<Table.Head>{t('samithis.name')}</Table.Head>
					<Table.Head class="hidden text-right sm:table-cell">{t('samres.entries')}</Table.Head>
					<Table.Head>{t('samres.email')}</Table.Head>
					<Table.Head class="text-right">{t('samres.pdfs')}</Table.Head>
				</Table.Row>
			</Table.Header>
			<Table.Body>
				{#each data.rows as s (s.id)}
					{@const b = badge(s.status)}
					<Table.Row>
						<Table.Cell class="py-3 font-semibold whitespace-normal">{s.name}</Table.Cell>
						<Table.Cell class="hidden text-right tabular-nums sm:table-cell">{s.entries}</Table.Cell
						>
						<Table.Cell class="py-3 whitespace-normal">
							{#if s.email}
								<div class="flex flex-wrap items-center gap-2">
									<Badge variant={b.variant} title={s.error ?? undefined}>{t(b.key)}</Badge>
									{#if canSend && s.status !== 'sending'}
										<form method="POST" action="?/send" use:enhance={withProgress()}>
											<input type="hidden" name="id" value={s.id} />
											<Button type="submit" size="sm" variant="ghost"
												><Send />{s.status === 'sent'
													? t('certmail.resend')
													: t('samres.send')}<span class="sr-only">: {s.name}</span></Button
											>
										</form>
									{/if}
								</div>
								<div class="text-muted-foreground mt-0.5 text-xs">{s.email}</div>
								{#if s.status === 'failed' && s.error}
									<div class="text-destructive mt-0.5 text-xs">{s.error}</div>
								{/if}
							{:else}
								<a href="/admin/samithis" class="text-muted-foreground text-sm hover:underline"
									>{t('samres.no_email')}</a
								>
							{/if}
						</Table.Cell>
						<Table.Cell class="text-right">
							<div class="flex flex-wrap justify-end gap-2">
								<Button href={pdf(s.id, 'results')} size="sm" variant="outline" download
									><Download />{t('samres.results_pdf')}<span class="sr-only">: {s.name}</span
									></Button
								>
								<Button href={pdf(s.id, 'feedback')} size="sm" variant="outline" download
									><Download />{t('samres.feedback_pdf')}<span class="sr-only">: {s.name}</span
									></Button
								>
							</div>
						</Table.Cell>
					</Table.Row>
				{:else}
					<Table.Row
						><Table.Cell colspan={4} class="text-muted-foreground p-6"
							>{t('samithis.none')}</Table.Cell
						></Table.Row
					>
				{/each}
			</Table.Body>
		</Table.Root>
	</Card.Root>
</div>
