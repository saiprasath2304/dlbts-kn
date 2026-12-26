<script lang="ts">
	import Search from '@lucide/svelte/icons/search';
	import Download from '@lucide/svelte/icons/download';
	import * as Card from '#lib/components/ui/card/index.js';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as Table from '#lib/components/ui/table/index.js';
	import { Badge } from '#lib/components/ui/badge/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import { Input } from '#lib/components/ui/input/index.js';
	import { Label } from '#lib/components/ui/label/index.js';
	import PageHeader from '#lib/components/app/PageHeader.svelte';
	import AppSelect from '#lib/components/app/AppSelect.svelte';
	import { all } from '#lib/options.ts';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data } = $props();
	let q = $state('');
	let samithi = $state('');

	const rows = $derived.by(() => {
		const needle = q.trim().toLowerCase();
		return data.children.filter(
			(c) =>
				(!samithi || c.samithiId === samithi) &&
				(!needle || c.name.toLowerCase().includes(needle) || c.code.toLowerCase().includes(needle))
		);
	});
	const presentInSamithi = $derived(rows.filter((c) => c.present).length);
	const pdf = (samithiId: string, registration?: string) =>
		`/desk/certificates/pdf?samithi=${samithiId}` +
		(registration ? `&registration=${registration}` : '');
</script>

<svelte:head><title>{t('cert.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-5">
	<PageHeader title={t('cert.title')} description={t('desk.cert_help')} />

	{#if !data.ready}
		<Alert.Root variant="warning"
			><Alert.Description class="text-base">{t('cert.not_ready')}</Alert.Description></Alert.Root
		>
	{/if}

	<Card.Root>
		<Card.Content class="grid items-end gap-4 sm:grid-cols-2">
			<div class="grid gap-2">
				<Label for="d-q">{t('common.search')}</Label>
				<div class="relative">
					<Search class="text-muted-foreground pointer-events-none absolute top-3 left-3 size-5" />
					<Input id="d-q" type="search" bind:value={q} class="pl-10" />
				</div>
			</div>
			<div class="grid gap-2">
				<Label for="d-samithi">{t('admin.participants.affiliation')}</Label>
				<AppSelect
					id="d-samithi"
					bind:value={samithi}
					options={[
						all(t('common.all')),
						...data.samithis.map((s) => ({ value: s.id, label: s.name }))
					]}
				/>
			</div>
		</Card.Content>
	</Card.Root>

	{#if samithi && data.ready && presentInSamithi > 0}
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
					<Table.Head class="w-32 text-right">{t('cert.title')}</Table.Head>
				</Table.Row>
			</Table.Header>
			<Table.Body>
				{#each rows as c (c.id)}
					<Table.Row>
						<Table.Cell class="py-3 whitespace-normal">
							<div class="font-semibold">{c.name}</div>
							<div class="text-muted-foreground flex flex-wrap gap-x-2 text-sm">
								{#if c.code}<span class="font-mono">{c.code}</span>{/if}
								<span>{c.samithi}</span>
							</div>
						</Table.Cell>
						<Table.Cell class="text-right">
							{#if c.present && data.ready}
								<Button href={pdf(c.samithiId, c.id)} size="sm" variant="outline" download
									><Download /><span class="sr-only">{t('cert.title')}: {c.name}</span></Button
								>
							{:else if c.present}
								<Badge variant="success">{t('attendance.present')}</Badge>
							{:else}
								<Badge variant="neutral">{t('desk.not_present')}</Badge>
							{/if}
						</Table.Cell>
					</Table.Row>
				{:else}
					<Table.Row
						><Table.Cell colspan={2} class="text-muted-foreground p-6"
							>{t('admin.participants.none')}</Table.Cell
						></Table.Row
					>
				{/each}
			</Table.Body>
		</Table.Root>
	</Card.Root>
</div>
