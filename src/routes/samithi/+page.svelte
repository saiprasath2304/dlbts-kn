<script lang="ts">
	import Lock from '@lucide/svelte/icons/lock';
	import * as Alert from '#lib/components/ui/alert/index.js';
	import * as Card from '#lib/components/ui/card/index.js';
	import RegistrationForm from '#lib/components/app/RegistrationForm.svelte';
	import RegistrationList from '#lib/components/app/RegistrationList.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data } = $props();
	const open = $derived(data.form.registration_open);
</script>

<svelte:head><title>{t('reg.title')}</title></svelte:head>

<div class="grid grid-cols-1 gap-5">
	<div>
		<p class="text-muted-foreground text-sm font-medium">{data.form.samithi?.name}</p>
		<h1 class="text-2xl font-bold tracking-tight">{t('reg.title')}</h1>
	</div>

	{#if open}
		<Card.Root>
			<Card.Content>
				<RegistrationForm form={data.form} />
			</Card.Content>
		</Card.Root>
	{:else}
		<Alert.Root variant="warning" role="status">
			<Lock />
			<Alert.Title>{t('reg.closed_title')}</Alert.Title>
			<Alert.Description>{t('reg.closed_body')}</Alert.Description>
		</Alert.Root>
	{/if}

	<RegistrationList
		registrations={data.registrations}
		form={data.form}
		canEdit={open}
		certificates={data.certificatesReady ? '/samithi/certificates' : ''}
	/>
</div>
