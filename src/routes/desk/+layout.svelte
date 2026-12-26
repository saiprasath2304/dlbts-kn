<script lang="ts">
	import { page } from '$app/state';
	import ListChecks from '@lucide/svelte/icons/list-checks';
	import Award from '@lucide/svelte/icons/award';
	import { Button } from '#lib/components/ui/button/index.js';
	import { t } from '#lib/i18n/t.svelte.ts';

	let { children } = $props();
	const links = [
		{ href: '/desk', label: () => t('attendance.title'), icon: ListChecks },
		{ href: '/desk/certificates', label: () => t('cert.title'), icon: Award }
	];
</script>

<div class="grid grid-cols-1 gap-5">
	<nav class="flex flex-wrap gap-2" aria-label={t('desk.title')}>
		{#each links as l (l.href)}
			{@const active = page.url.pathname === l.href}
			<Button
				href={l.href}
				variant={active ? 'default' : 'outline'}
				aria-current={active ? 'page' : undefined}><l.icon />{l.label()}</Button
			>
		{/each}
	</nav>
	{@render children()}
</div>
