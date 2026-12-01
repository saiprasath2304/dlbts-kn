<script lang="ts">
	import { invalidateAll } from '$app/navigation';
	import ArrowLeft from '@lucide/svelte/icons/arrow-left';
	import Plus from '@lucide/svelte/icons/plus';
	import * as Dialog from '#lib/components/ui/dialog/index.js';
	import { Button } from '#lib/components/ui/button/index.js';
	import RegistrationForm from '#lib/components/app/RegistrationForm.svelte';
	import RegistrationList from '#lib/components/app/RegistrationList.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data } = $props();
	let adding = $state(false);
</script>

<svelte:head><title>{data.samithi.name} – {t('samithis.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-6">
	<div>
		<Button href="/admin/samithis" variant="ghost" size="sm" class="-ml-2"
			><ArrowLeft />{t('samithis.title')}</Button
		>
		<div class="mt-1 flex flex-wrap items-end justify-between gap-3">
			<div>
				<h1 class="text-2xl font-bold tracking-tight">{data.samithi.name}</h1>
				<p class="text-muted-foreground font-mono text-sm">
					{data.samithi.username} / pwd-{data.samithi.username}
				</p>
			</div>
			<Button onclick={() => (adding = true)}><Plus />{t('reg.title')}</Button>
		</div>
	</div>

	<RegistrationList
		registrations={data.registrations}
		form={data.form}
		samithiId={data.samithi.id}
		canEdit
		certificates={data.certificatesReady ? `/admin/samithis/${data.samithi.id}/certificates` : ''}
	/>
</div>

<Dialog.Root bind:open={adding} onOpenChange={(o) => !o && void invalidateAll()}>
	<Dialog.Content class="max-h-[90svh] overflow-y-auto sm:max-w-2xl">
		<Dialog.Header>
			<Dialog.Title>{t('reg.title')} · {data.samithi.name}</Dialog.Title>
		</Dialog.Header>
		{#if adding}
			<RegistrationForm form={data.form} samithiId={data.samithi.id} />
		{/if}
	</Dialog.Content>
</Dialog.Root>
