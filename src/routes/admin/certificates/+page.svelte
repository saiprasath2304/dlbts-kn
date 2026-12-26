<script lang="ts">
	import CertificateDesk from '#lib/components/app/CertificateDesk.svelte';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { data, form } = $props();
</script>

<svelte:head><title>{t('cert.title')}</title></svelte:head>

<CertificateDesk {data} {form} base="/admin/certificates" />
