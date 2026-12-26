<script lang="ts">
	import Lock from '@lucide/svelte/icons/lock';
	import LockOpen from '@lucide/svelte/icons/lock-open';
	import Plus from '@lucide/svelte/icons/plus';
	import Mail from '@lucide/svelte/icons/mail';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Table from '#lib/components/ui/table/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import FormFeedback from '#lib/components/app/FormFeedback.svelte';
	import FormDialog from '#lib/components/app/FormDialog.svelte';
	import ConfirmForm from '#lib/components/app/ConfirmForm.svelte';
	import { cn } from '#lib/utils.js';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data, form } = $props();
	const total = $derived(data.rows.reduce((n, r) => n + r.total, 0));
	const groupTotal = (id: string) => data.rows.reduce((n, r) => n + (r.byGroup[id] ?? 0), 0);
</script>

<svelte:head><title>{t('samithis.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<PageHeader title={t('samithis.title')} description={t('samithis.help')}>
		{#snippet actions()}
			<FormDialog action="?/add" title={t('samithis.add')} description={t('samithis.add_help')}>
				{#snippet trigger()}<Plus />{t('samithis.add')}{/snippet}
				<div class="grid gap-2">
					<Label for="s-name">{t('samithis.name')}</Label>
					<Input id="s-name" name="name" required maxlength={120} />
				</div>
			</FormDialog>
		{/snippet}
	</PageHeader>
	<FormFeedback {form} />

	<section
		class={cn(
			'flex flex-wrap items-center justify-between gap-3 rounded-xl border p-4',
			data.registrationOpen ? 'border-success/40 bg-success/5' : 'border-warning/60 bg-warning/10'
		)}
	>
		<div class="flex items-center gap-3">
			<span
				class={cn(
					'grid size-10 place-items-center rounded-full',
					data.registrationOpen
						? 'bg-success text-success-foreground'
						: 'bg-warning text-warning-foreground'
				)}
			>
				{#if data.registrationOpen}<LockOpen class="size-5" />{:else}<Lock class="size-5" />{/if}
			</span>
			<div>
				<p class="font-semibold">{t('samithis.reg_title')}</p>
				<p class="text-muted-foreground text-sm">
					{data.registrationOpen ? t('samithis.reg_open') : t('samithis.reg_closed')}
				</p>
			</div>
		</div>
		<ConfirmForm
			action="?/registration"
			label={data.registrationOpen ? t('samithis.reg_close') : t('samithis.reg_reopen')}
			title={data.registrationOpen ? t('samithis.reg_close') : t('samithis.reg_reopen')}
			message={data.registrationOpen ? t('samithis.reg_closed') : t('samithis.reg_open')}
			variant={data.registrationOpen ? 'outline' : 'default'}
			danger={data.registrationOpen}
		>
			{#snippet fields()}<input
					type="hidden"
					name="open"
					value={data.registrationOpen ? 'false' : 'true'}
				/>{/snippet}
		</ConfirmForm>
	</section>

	<Card.Root class="py-0">
		<Table.Root>
			<Table.Header>
				<Table.Row>
					<Table.Head>{t('samithis.name')}</Table.Head>
					<Table.Head class="hidden md:table-cell">{t('samithis.login')}</Table.Head>
					<Table.Head>{t('samres.email')}</Table.Head>
					{#each data.groups as g (g.id)}
						<Table.Head class="hidden text-right sm:table-cell">{g.name}</Table.Head>
					{/each}
					<Table.Head class="text-right">{t('samithis.total')}</Table.Head>
				</Table.Row>
			</Table.Header>
			<Table.Body>
				{#each data.rows as s (s.id)}
					<Table.Row>
						<Table.Cell class="py-3 whitespace-normal">
							<a href="/admin/samithis/{s.id}" class="font-semibold hover:underline">{s.name}</a>
							<div class="text-muted-foreground font-mono text-xs md:hidden">{s.username}</div>
						</Table.Cell>
						<Table.Cell class="hidden md:table-cell">
							<span class="font-mono text-sm">{s.username}</span>
							<span class="text-muted-foreground font-mono text-xs"> / pwd-{s.username}</span>
						</Table.Cell>
						<Table.Cell class="whitespace-normal">
							<FormDialog
								action="?/email"
								title={t('samithis.email_title', { name: s.name })}
								description={t('samithis.email_help')}
								variant="ghost"
								size="sm"
							>
								{#snippet trigger()}<Mail />{s.email ?? t('samithis.email_add')}<span
										class="sr-only">: {s.name}</span
									>{/snippet}
								<input type="hidden" name="id" value={s.id} />
								<div class="grid gap-2">
									<Label for="e-{s.id}">{t('samres.email')}</Label>
									<Input
										id="e-{s.id}"
										name="email"
										type="email"
										value={s.email ?? ''}
										maxlength={200}
									/>
								</div>
							</FormDialog>
						</Table.Cell>
						{#each data.groups as g (g.id)}
							<Table.Cell class="hidden text-right tabular-nums sm:table-cell"
								>{s.byGroup[g.id] ?? 0}</Table.Cell
							>
						{/each}
						<Table.Cell class="text-right text-base font-bold tabular-nums">{s.total}</Table.Cell>
					</Table.Row>
				{:else}
					<Table.Row
						><Table.Cell colspan={data.groups.length + 4} class="text-muted-foreground p-6"
							>{t('samithis.none')}</Table.Cell
						></Table.Row
					>
				{/each}
			</Table.Body>
			{#if data.rows.length}
				<Table.Footer>
					<Table.Row>
						<Table.Cell class="font-semibold">{t('samithis.total')}</Table.Cell>
						<Table.Cell class="hidden md:table-cell"></Table.Cell>
						<Table.Cell></Table.Cell>
						{#each data.groups as g (g.id)}
							<Table.Cell class="hidden text-right font-semibold tabular-nums sm:table-cell"
								>{groupTotal(g.id)}</Table.Cell
							>
						{/each}
						<Table.Cell class="text-right text-base font-bold tabular-nums">{total}</Table.Cell>
					</Table.Row>
				</Table.Footer>
			{/if}
		</Table.Root>
	</Card.Root>
</div>
