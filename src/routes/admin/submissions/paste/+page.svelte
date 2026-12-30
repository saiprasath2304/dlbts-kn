<script lang="ts">
	import { enhance } from '$app/forms';
	import { withProgress } from '#lib/progress.svelte.ts';
	import ClipboardPaste from '@lucide/svelte/icons/clipboard-paste';
	import Save from '@lucide/svelte/icons/save';
	import Send from '@lucide/svelte/icons/send';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as Table from '#lib/components/ui/table/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Checkbox } from '#lib/components/ui/checkbox/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Textarea } from '#lib/components/ui/textarea/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import ConfirmForm from '#lib/components/app/ConfirmForm.svelte';
	import StatusBadge from '#lib/components/app/StatusBadge.svelte';
	import { cn } from '#lib/utils.js';
	import { t } from '#lib/i18n/t.svelte.ts';
	import type { PasteSheet } from './+page.server.ts';

	let { form } = $props();

	type Row = PasteSheet['rows'][number];
	let sheet = $state<PasteSheet | null>(null);
	let rows = $state<Row[]>([]);
	let missingAfterSave = $state<number | null>(null);
	let submitted = $state(false);
	let text = $state('');

	// A new "Read" result replaces the table; save / submit results keep it.
	$effect(() => {
		const f = form as
			| { sheet?: PasteSheet; text?: string; saved?: { missing: number }; submitted?: boolean }
			| null
			| undefined;
		if (f?.text !== undefined) text = f.text;
		if (f?.sheet) {
			sheet = f.sheet;
			rows = structuredClone(f.sheet.rows);
			missingAfterSave = null;
			submitted = false;
		}
		if (f?.saved) missingAfterSave = f.saved.missing;
		if (f?.submitted) submitted = true;
	});

	const markProblem = (value: string, max: number) => {
		const v = value.trim();
		if (!v) return null;
		const n = Number(v);
		if (!Number.isFinite(n)) return t('paste.not_number');
		if (n < 0 || n > max) return t('paste.over_max', { max });
		return null;
	};
	const hasErrors = $derived(
		!!sheet &&
			rows.some((r) => sheet!.criteria.some((c) => markProblem(r.marks[c.id] ?? '', c.max_marks)))
	);
	// Every present child has every mark filled in: ready for final submit.
	const complete = $derived(
		!!sheet &&
			rows
				.filter((r) => r.present)
				.every((r) => sheet!.criteria.every((c) => (r.marks[c.id] ?? '').trim() !== ''))
	);
	const payload = $derived(
		JSON.stringify({
			marks: rows.flatMap((r) =>
				(sheet?.criteria ?? [])
					.filter((c) => (r.marks[c.id] ?? '').trim() !== '')
					.map((c) => ({
						participant_id: r.participant_id,
						criterion_id: c.id,
						value: Number(r.marks[c.id])
					}))
			),
			ticks: rows
				.filter((r) => r.dob || r.memento)
				.map((r) => ({
					participant_id: r.participant_id,
					dob_verified: r.dob,
					memento_given: r.memento
				})),
			remarks: rows
				.filter((r) => r.remark.trim())
				.map((r) => ({ participant_id: r.participant_id, remark: r.remark.trim() }))
		})
	);
</script>

<svelte:head><title>{t('paste.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<PageHeader title={t('paste.title')} description={t('paste.help')}>
		{#snippet actions()}
			<Button href="/admin/submissions" variant="outline">{t('admin.submissions.title')}</Button>
		{/snippet}
	</PageHeader>
	<FormFeedback {form} />

	<Card.Root>
		<Card.Content>
			<form method="POST" action="?/read" use:enhance={withProgress({ reset: false })}>
				<label for="paste-text" class="mb-2 block text-sm font-medium">{t('paste.box')}</label>
				<Textarea
					id="paste-text"
					name="text"
					rows={8}
					bind:value={text}
					placeholder={t('paste.placeholder')}
					class="font-mono text-sm"
				/>
				<Button type="submit" class="mt-3"><ClipboardPaste />{t('paste.read')}</Button>
			</form>
		</Card.Content>
	</Card.Root>

	{#if sheet}
		<Card.Root class="gap-0 py-0">
			<Card.Header class="flex flex-wrap items-center justify-between gap-2 border-b py-4">
				<div>
					<Card.Title class="text-lg">{sheet.event} · {sheet.group}</Card.Title>
					<p class="text-muted-foreground font-mono text-sm">{sheet.judge}</p>
				</div>
				<StatusBadge status={sheet.status as never} />
			</Card.Header>

			{#if !sheet.editable}
				<Alert.Root variant="warning" class="m-4 w-auto"
					><Alert.Description class="text-base">{t('paste.locked')}</Alert.Description></Alert.Root
				>
			{/if}
			{#if sheet.missing.length}
				<Alert.Root class="m-4 w-auto"
					><Alert.Description
						>{t('paste.missing', { codes: sheet.missing.join(', ') })}</Alert.Description
					></Alert.Root
				>
			{/if}

			<div class="overflow-x-auto">
				<Table.Root>
					<Table.Header>
						<Table.Row>
							<Table.Head>{t('report.code')}</Table.Head>
							{#each sheet.criteria as c (c.id)}
								<Table.Head class="text-center"
									>{c.name}<span class="text-muted-foreground block text-xs">/ {c.max_marks}</span
									></Table.Head
								>
							{/each}
							<Table.Head class="text-center">{t('sheet.dob')}</Table.Head>
							<Table.Head class="text-center">{t('sheet.memento')}</Table.Head>
							<Table.Head class="min-w-56">{t('sheet.remarks')}</Table.Head>
						</Table.Row>
					</Table.Header>
					<Table.Body>
						{#each rows as r, i (r.participant_id)}
							<Table.Row
								class={cn(
									!r.present && 'bg-muted/60',
									r.problems.length > 0 && 'bg-destructive/5',
									!r.found && 'opacity-70'
								)}
							>
								<Table.Cell class="py-2 align-top whitespace-normal">
									<div class="font-mono font-semibold">{r.code}</div>
									<div class="text-muted-foreground text-xs">
										{r.name}{#if !r.present}
											· <Badge variant="neutral">{t('paste.absent')}</Badge>{/if}
									</div>
									{#if !r.found}<div class="text-xs">{t('paste.not_in_text')}</div>{/if}
									{#each r.problems as p (p)}<div class="text-destructive text-xs">{p}</div>{/each}
								</Table.Cell>
								{#each sheet.criteria as c (c.id)}
									{@const problem = markProblem(rows[i].marks[c.id] ?? '', c.max_marks)}
									<Table.Cell class="align-top">
										<Input
											class={cn(
												'w-16 text-center tabular-nums',
												problem && 'border-destructive bg-destructive/10',
												!problem && !(rows[i].marks[c.id] ?? '') && r.present && 'bg-warning/15'
											)}
											inputmode="decimal"
											aria-label="{r.code} {c.name}"
											bind:value={rows[i].marks[c.id]}
										/>
										{#if problem}<div class="text-destructive mt-0.5 text-xs">{problem}</div>{/if}
									</Table.Cell>
								{/each}
								<Table.Cell class="text-center align-top">
									<Checkbox
										aria-label="{r.code} {t('sheet.dob')}"
										bind:checked={rows[i].dob}
										disabled={r.dobDone}
									/>
								</Table.Cell>
								<Table.Cell class="text-center align-top">
									<Checkbox
										aria-label="{r.code} {t('sheet.memento')}"
										bind:checked={rows[i].memento}
										disabled={r.mementoDone}
									/>
								</Table.Cell>
								<Table.Cell class="align-top">
									<Input
										aria-label="{r.code} {t('sheet.remarks')}"
										bind:value={rows[i].remark}
										maxlength={2000}
									/>
								</Table.Cell>
							</Table.Row>
						{/each}
					</Table.Body>
				</Table.Root>
			</div>

			<div class="flex flex-wrap items-center gap-3 border-t p-4">
				<form method="POST" action="?/save" use:enhance={withProgress({ reset: false })}>
					<input type="hidden" name="event_id" value={sheet.eventId} />
					<input type="hidden" name="judge_id" value={sheet.judgeId} />
					<input type="hidden" name="payload" value={payload} />
					<Button type="submit" disabled={!sheet.editable || hasErrors || submitted}
						><Save />{hasErrors ? t('paste.fix_red') : t('paste.save')}</Button
					>
				</form>
				{#if sheet.editable && !hasErrors && !submitted && (complete || missingAfterSave === 0)}
					<ConfirmForm
						action="?/saveSubmit"
						label={t('paste.save_submit')}
						title={t('paste.final_submit')}
						message={t('paste.final_confirm', { judge: sheet.judge, event: sheet.event })}
					>
						{#snippet fields()}
							<input type="hidden" name="event_id" value={sheet!.eventId} />
							<input type="hidden" name="judge_id" value={sheet!.judgeId} />
							<input type="hidden" name="payload" value={payload} />
						{/snippet}
					</ConfirmForm>
				{:else if !submitted && sheet.editable && !hasErrors}
					<span class="text-muted-foreground text-sm">{t('paste.fill_all')}</span>
				{/if}
				{#if missingAfterSave !== null && missingAfterSave > 0 && !submitted}
					<span class="text-muted-foreground text-sm"
						>{t('paste.still_missing', { n: missingAfterSave })}</span
					>
				{/if}
				{#if submitted}<Badge variant="success"><Send />{t('paste.submitted')}</Badge>{/if}
			</div>
		</Card.Root>
	{/if}
</div>
